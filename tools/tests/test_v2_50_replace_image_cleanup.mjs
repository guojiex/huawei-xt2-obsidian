import assert from 'node:assert/strict';
import test from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

/**
 * v2.50 替换图片自动清理旧附件（50.1–50.4 自动测试收口）。
 *
 * 需求（docs/releases/v2.50/需求文档.md，用户 m03213 拍板 A/A）：
 *   替换图片成功后自动对旧图全库引用计数 → 零引用（count <= 1）旧附件入回收站 +
 *   5 秒撤销条（撤销还原旧文件、引用换回旧图、新图对称入回收站）；多引用保留 + toast；
 *   外链 / data / blob 跳过；两个替换入口（图片浮条、块属性面板）汇流同一管线。
 *
 * 无 hvigor 运行时，按仓库既有范式（test_v2_49_image_delete）分层守：
 *   A. TrashService UndoSnap 新字段源级契约；
 *   B. ImageReferenceScan.resolveReference 在 vm 里真实执行（旧图路径解析核心）；
 *   C. Index.ets 主管线源级契约（计数时序、守门、先文本后文件、撤销分流、单清理点）；
 *   D. 原型 index.html 替换清理演示结构契约。
 */

const repoFile = (rel) => readSourceFile(new URL('../../' + rel, import.meta.url));

const indexPage = repoFile('entry/src/main/ets/pages/Index.ets');
const trashService = repoFile('entry/src/main/ets/model/TrashService.ets');
const prototype = repoFile('docs/prototype/v2/index.html');

/* ====================== A. UndoSnap 替换专用字段 ====================== */

test('50.2 UndoSnap 新增三个可选字段且均为可选（旧快照语义零变化）', () => {
  const interfaceStart = trashService.indexOf('export interface UndoSnap {');
  assert.ok(interfaceStart > 0);
  const interfaceBody = trashService.slice(interfaceStart,
    trashService.indexOf('\n}', interfaceStart));
  assert.match(interfaceBody, /imageReplace\?: boolean/);
  assert.match(interfaceBody, /imageReplacementRaw\?: string/);
  assert.match(interfaceBody, /imageNewAssetPath\?: string/);
  // 三个字段都必须是可选（带 ?），不允许变成必填而拖垮既有删除 / 文本快照构造点。
  assert.doesNotMatch(interfaceBody, /imageReplace: boolean/);
});

/* ============== B. ImageReferenceScan.resolveReference vm 真实执行 ============== */

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadEtsModule(relativePath, exportNames, extraContext = {}) {
  const source = repoFile(relativePath);
  const code = transformSync(
    source.replace(/^import .*;\n/gm, '') + `\nmodule.exports = { ${exportNames.join(', ')} };`,
    { loader: 'ts', format: 'cjs' }
  ).code;
  const context = vm.createContext(Object.assign({ module: { exports: {} } }, extraContext));
  vm.runInContext(code, context);
  return context.module.exports;
}

const { ImageReferenceScan } =
  loadEtsModule('entry/src/main/ets/model/ImageReferenceScan.ets', ['ImageReferenceScan']);

test('50.1 旧图 destination 经 resolveReference 归一到库内相对路径（相对 / 编码 / 父目录回退）', () => {
  // notes/a.md 里写 attachments/p.png → notes/attachments/p.png
  assert.equal(
    ImageReferenceScan.resolveReference('notes', 'attachments/p.png'),
    'notes/attachments/p.png');
  // 子目录笔记的 ../ 回退 + encodeURIComponent 文件名解码。
  assert.equal(
    ImageReferenceScan.resolveReference('notes/dir', '../attachments/a%20b.png'),
    'notes/attachments/a b.png');
  // 尖括号目标的解码同口径（MarkdownInlineParser 已剥尖括号，这里只验解析器）。
  assert.equal(
    ImageReferenceScan.resolveReference('notes/dir', '../attachments/%E6%B5%8B.png'),
    'notes/attachments/测.png');
});

test('50.1 resolveReference 对残缺百分号编码不抛错（保守原样保留，不崩替换链路）', () => {
  assert.doesNotThrow(() => {
    const out = ImageReferenceScan.resolveReference('notes', 'attachments/bad%2.png');
    assert.equal(typeof out, 'string');
    assert.ok(out.length > 0);
  });
});

/* ====================== C. Index.ets 主管线源级契约 ====================== */

// 替换清理主管线段落：从 50.1 标记到该 replace 分支 return 结束。
const cleanupStart = indexPage.indexOf('v2.50 50.1：引用改写前先对旧图做全库引用计数');
assert.ok(cleanupStart > 0, '50.1 清理段落必须存在于 pickImageForCurrentNote replace 分支');
const cleanupSection = indexPage.slice(cleanupStart,
  indexPage.indexOf("VisionIndexSync.indexImageSilently(registry, vaultId, imported.assetPath);\n        return;",
    cleanupStart));

test('50.1 远程 / data / blob 图先经 isRemoteImage 判定并跳过整段清理', () => {
  assert.match(cleanupSection, /NoteShareService\.isRemoteImage\(oldDestination\)/);
  assert.match(cleanupSection, /if \(!oldIsRemote\) \{/);
  // 远程图不计数、不解析库内路径（解析与计数都在 !oldIsRemote 守卫内）。
  const guardStart = cleanupSection.indexOf('if (!oldIsRemote) {');
  const guardBody = cleanupSection.slice(guardStart, cleanupSection.indexOf('revisionBeforeReplace', guardStart));
  assert.match(guardBody, /TrashService\.countImageReferences\(registry, vaultId, oldVaultPath\)/);
  assert.match(guardBody, /ImageReferenceScan\.resolveReference\(/);
});

test('50.1 引用计数必须在 replaceInlineSource 之前（防抖未落盘，改写后计数必误判）', () => {
  const countPos = cleanupSection.indexOf('TrashService.countImageReferences(');
  const replacePos = cleanupSection.indexOf('context.replaceInlineSource(');
  assert.ok(countPos > 0 && replacePos > 0, '计数与替换调用都必须存在');
  assert.ok(countPos < replacePos, '全库计数必须先于引用改写，测试守护时序回退');
});

test('50.1 清理守门判据 count <= 1，与 v2.49 删除链路 canDeleteFile 同口径', () => {
  assert.match(cleanupSection, /canCleanupOld = oldReferenceCount <= 1/);
  // 计数异常 catch 回落不可清理（宁可留孤儿，不可无撤销兜底地误删）。
  assert.match(cleanupSection, /catch \{\s*\/\/ 计数异常[\s\S]*?canCleanupOld = false;/);
});

test('50.1 先文本后文件：applied 失败只回滚新图，绝不调用 moveBinaryToTrash', () => {
  const appliedFail = cleanupSection.indexOf('if (!applied) {');
  assert.ok(appliedFail > 0);
  const failBody = cleanupSection.slice(appliedFail, cleanupSection.indexOf('}', appliedFail) + 1);
  assert.match(failBody, /NoteImageService\.removeImportedImage\(registry, vaultId, imported\.assetPath\)/);
  assert.ok(!failBody.includes('moveBinaryToTrash'), '引用改写失败时不得触碰旧附件');
});

test('50.1 旧图入回收站在 applied 成功之后，失败只 toast 不回滚文本', () => {
  const appliedPos = cleanupSection.indexOf('await context.replaceInlineSource(');
  const trashPos = cleanupSection.indexOf('TrashService.moveBinaryToTrash(registry, vaultId, oldVaultPath)');
  assert.ok(appliedPos > 0 && trashPos > appliedPos, '入回收站必须晚于引用替换成功');
  assert.match(cleanupSection, /this\.toastRegistryError\('旧附件移入回收站失败（图片已替换）', error\)/);
});

test('50.1 替换快照携带 imageReplace 与新旧引用 / 新图路径，撤销条文案含旧文件名', () => {
  assert.match(cleanupSection, /imageReplace: true/);
  assert.match(cleanupSection, /imageRaw: imageRaw/);
  assert.match(cleanupSection, /imageReplacementRaw: replacement/);
  assert.match(cleanupSection, /imageNewAssetPath: imported\.assetPath/);
  assert.match(cleanupSection, /imageRevision: revisionBeforeReplace/);
  assert.match(cleanupSection, /this\.showUndo\('已移入回收站：「' \+ oldName \+ '」', snap\)/);
});

test('50.1 多引用（count > 1）保留文件并 toast 引用数，不弹撤销条', () => {
  assert.match(cleanupSection, /else if \(oldReferenceCount > 1\)/);
  assert.match(cleanupSection, /'该图片还被 ' \+ oldReferenceCount \+ ' 处引用，已保留附件文件'/);
  const retainedBranch = cleanupSection.slice(cleanupSection.indexOf('else if (oldReferenceCount > 1)'));
  assert.ok(!retainedBranch.includes('moveBinaryToTrash'), '多引用分支不得移动任何文件');
  assert.ok(!retainedBranch.includes('showUndo'), '多引用保留不产生撤销条');
});

test('50.1 两个替换入口汇流同一清理点：全文件仅一处替换清理 moveBinaryToTrash 调用', () => {
  // 主管线内针对 oldVaultPath 的清理调用只允许出现一次；块面板与浮条都经 pickImageForCurrentNote。
  const occurrences = cleanupSection
    .split('TrashService.moveBinaryToTrash(registry, vaultId, oldVaultPath)').length - 1;
  assert.equal(occurrences, 1, '替换清理只能有一个实现点，禁止两入口各写一套');
  // 块面板入口仍经同一函数（context 接口未改）。
  assert.match(indexPage, /private async pickImageForCurrentNote\(/);
  assert.match(indexPage, /await this\.pickImageForCurrentNote\(pane, true, context\)/);
});

test('50.2 undoTrashRestore 按 imageReplace 分流，且分流点在 v2.49 删除快照分支之前', () => {
  const undoStart = indexPage.indexOf('private async undoTrashRestore()');
  assert.ok(undoStart > 0);
  const undoBody = indexPage.slice(undoStart, indexPage.indexOf('\n  }', undoStart));
  const replaceBranch = undoBody.indexOf('snap.imageReplace === true');
  const deleteBranch = undoBody.indexOf('reinsertImageReferenceAfterUndo(snap)');
  assert.ok(replaceBranch > 0 && deleteBranch > 0);
  assert.ok(replaceBranch < deleteBranch, '替换分流必须先于删除分支判断，互不污染');
  assert.match(undoBody, /const reverted: boolean = await this\.revertImageReplacementAfterUndo\(snap\)/);
  assert.match(undoBody, /'图片文件已恢复，但笔记内容已变化，未自动换回引用'/);
});

test('50.2 revertImageReplacementAfterUndo 五条结构校验齐备，任一不满足返回 false', () => {
  const methodStart = indexPage.indexOf('private async revertImageReplacementAfterUndo(');
  assert.ok(methodStart > 0);
  const methodBody = indexPage.slice(methodStart, indexPage.indexOf('\n  }\n', methodStart));
  // 1) 同库 / 同笔记 / 同会话
  assert.match(methodBody, /this\.isCurrentSimplePreviewTarget\(pane, notePath, snap\.vaultId, requestId\)/);
  // 2) 同栏可编辑且简单模式
  assert.match(methodBody, /this\.isPaneEditable\(pane\) \|\| this\.experienceMode !== 'simple'/);
  // 3) revision 未变
  assert.match(methodBody, /editor\.currentDocumentRevision !== revisionBefore/);
  // 4) 新引用仍在且旧引用未被手动换回
  assert.match(methodBody, /const hitFrom: number = source\.indexOf\(newRaw\)/);
  assert.match(methodBody, /if \(hitFrom < 0 \|\| source\.includes\(oldRaw\)\)/);
  // 5) 区间整体替换为旧引用
  assert.match(methodBody,
    /editor\.replaceBlockSource\(hitFrom, hitTo, newRaw, oldRaw,\s*revisionBefore, 'input', false\)/);
  // 每个失败守卫都 return false。
  const falseReturns = (methodBody.match(/return false;/g) || []).length;
  assert.ok(falseReturns >= 5, '至少五个结构守卫各自返回 false，实际 ' + falseReturns);
});

test('50.2 撤销换回成功后新图最佳努力对称入回收站，失败不影响旧图恢复主结果', () => {
  const methodStart = indexPage.indexOf('private async revertImageReplacementAfterUndo(');
  const methodBody = indexPage.slice(methodStart, indexPage.indexOf('\n  }\n', methodStart));
  assert.match(methodBody, /if \(newAssetPath\.length > 0\) \{/);
  assert.match(methodBody,
    /await TrashService\.moveBinaryToTrash\(VaultRegistry\.get\(\), snap\.vaultId, newAssetPath\)/);
  assert.match(methodBody, /this\.toastRegistryError\('新附件移入回收站失败（原图片已恢复）', error\)/);
  assert.match(methodBody, /promptAction\.showToast\(\{ message: '已恢复原图片' \}\)/);
});

test('50.4 零新权限 / 零新埋点：本版改动不出现 module.json5 权限与 hiAppEvent 调用', () => {
  // 源级红线：清理链路只复用既有 TrashService / promptAction / showUndo，不引系统权限与埋点。
  assert.ok(!cleanupSection.includes('hiAppEvent'), '图片内容 / 文件名禁止进埋点（硬约束 16）');
  assert.ok(!cleanupSection.includes('requestPermissions'), '清理链路不得声明新权限');
});

test('50.4 不碰 web/mdpreview：本版无新增 Web 桥方法（纯 ArkTS + 模型层改动）', () => {
  // v2.50 不修改 mdpreview，Index 清理段落不得出现新的 window.__mdpreview 调用。
  assert.ok(!cleanupSection.includes('window.__mdpreview'), '替换清理应纯走 ArkTS 既有管线');
});

/* ====================== D. 原型替换清理演示 ====================== */

test('50.3 原型替换按钮接 simulateImageReplace（不再是纯示意 toast）', () => {
  assert.match(prototype, /else if\(op==='replace'\)simulateImageReplace\(\);/);
  assert.match(prototype, /function simulateImageReplace\(\)\{/);
  assert.match(prototype, /function undoImageReplace\(\)\{/);
});

test('50.3 原型替换演示含远程跳过、多引用保留、单引用入回收站三分支', () => {
  const fnStart = prototype.indexOf('function simulateImageReplace(){');
  assert.ok(fnStart > 0);
  const fnBody = prototype.slice(fnStart, prototype.indexOf('\n}', fnStart));
  assert.match(fnBody, /isRemoteImageTarget\(img\)/);
  assert.match(fnBody, /外链 \/ data 图片不涉及库内附件，替换不清理文件/);
  assert.match(fnBody, /if\(refs>1\)\{/);
  assert.match(fnBody, /已保留附件文件/);
  assert.match(fnBody, /preview-image-replaced/);
  assert.match(fnBody, /已移入回收站：「/);
});

test('50.3 原型撤销条优先处理替换撤销，再回落 v2.49 删除撤销链路', () => {
  const undoHook = prototype.indexOf("if(typeof imageDeleteUndo!=='undefined')");
  assert.ok(undoHook > 0);
  const hookBody = prototype.slice(undoHook, prototype.indexOf('};}', undoHook));
  const replaceUndoPos = hookBody.indexOf("typeof undoImageReplace==='function'&&imageReplaceUndo&&undoImageReplace()");
  const deleteUndoPos = hookBody.indexOf('imageDeleteUndo&&imageDeleteUndo.img');
  assert.ok(replaceUndoPos > 0 && deleteUndoPos > 0);
  assert.ok(replaceUndoPos < deleteUndoPos, '替换撤销必须优先于删除撤销判断');
});

test('50.3 原型撤销换回旧图并移除替换占位节点，文案对齐原生行为', () => {
  const fnStart = prototype.indexOf('function undoImageReplace(){');
  assert.ok(fnStart > 0);
  const fnBody = prototype.slice(fnStart, prototype.indexOf('\n}', fnStart));
  assert.match(fnBody, /u\.parent\.insertBefore\(u\.img,u\.next\)/);
  assert.match(fnBody, /img\.preview-image-replaced/);
  assert.match(fnBody, /已恢复原图片；替换引入的新附件已移入回收站/);
});
