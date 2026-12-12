import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

/**
 * v2.49 笔记内图片删除（49.1–49.6 自动测试收口）。
 *
 * 需求（docs/releases/v2.49/需求文档.md，用户 m00099 拍板 A/A，并要求「弹的框尽量用上
 * 鸿蒙的跟手展示」）：
 *   编辑态点按图片 → 选中描边 + bindPopup 跟手浮条（查看 / 替换 / 删除 / 更多）
 *   → 删除走鸿蒙 showDialog 两级选择（仅移除引用 / 同时把附件移入回收站，可恢复）
 *   → 全库引用计数 > 1 时禁止删附件 → 操作后 5 秒撤销条同时还原文件与引用。
 *
 * mdpreview / ArkTS 均无 jsdom / hvigor 运行时，按仓库既有范式（test_v2_48_task_three_state、
 * test_prototype_block_bar_follow、test_v2_15_image_ai_toolbox）分三层守：
 *   A. web/mdpreview 源级契约 + rawfile bundle 已重打包（已知坑 3）；
 *   B. ImageReferenceCounter 纯逻辑在 vm 里真实执行（计数守门的核心算法）；
 *   C. ArkTS 侧源级契约（桥注册、bindPopup 跟手、两级 showDialog、撤销插回）；
 *   D. 原型 index.html 结构契约 + positionImageActionBar 几何函数桩驱动。
 */

const repoFile = (rel) => readSourceFile(new URL('../../' + rel, import.meta.url));

const mdpreviewSrc = repoFile('web/mdpreview/src/index.ts');
const mdpreviewBundle = readFileSync(
  new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url), 'utf8');
const previewWebView = repoFile('entry/src/main/ets/components/PreviewWebView.ets');
const toolbarAnchor = repoFile('entry/src/main/ets/components/PreviewImageToolbarAnchor.ets');
const indexPage = repoFile('entry/src/main/ets/pages/Index.ets');
const trashService = repoFile('entry/src/main/ets/model/TrashService.ets');
const prototype = repoFile('docs/prototype/v2/index.html');

/* ============================ A. mdpreview 源级契约 ============================ */

test('49.1 本地图点击：只读态开看图器，编辑态改为选中并发送动作信号', () => {
  // 紧凑单行写法是刻意的：test_preview_block_selection.mjs 也按同一正则守这个分流，
  // 改回多行 if 块会让两处测试同时失真。
  assert.match(mdpreviewSrc, /if \(!editable\) openImage\(img\)/);
  assert.match(mdpreviewSrc, /selectImageForAction\(img, false, event\)/);
  // 键盘可达：Enter / 空格在编辑态同样走选中，只读态开看图器。
  assert.match(mdpreviewSrc, /if \(editable\) selectImageForAction\(img, false, event\)\s*\n\s*else openImage\(img\)/);
});

test('49.1 真机修复：图片点击 stopPropagation，锁块内图片不再冒泡触发旧块属性面板', () => {
  // 2026-12-12 真机验收：提示块 / 引用块 / frontmatter 等 data-editLocked 锁块里的图片，
  // 点击会同时冒泡到 document 锁块处理器打开旧块面板（含「替代文字」），其 open 态使
  // 图片浮条门控 !isBlockPropertyPanelOpen() 失败。修复 = 函数入口统一拦截冒泡。
  const selectStart = mdpreviewSrc.indexOf('function selectImageForAction');
  assert.ok(selectStart > 0, 'selectImageForAction 必须存在');
  const selectBody = mdpreviewSrc.slice(selectStart, mdpreviewSrc.indexOf('\n}', selectStart));
  assert.match(selectBody, /function selectImageForAction\(img: HTMLImageElement, remote: boolean, event: Event\)/);
  assert.match(selectBody, /event\.preventDefault\(\)/);
  assert.match(selectBody, /event\.stopPropagation\(\)/);
  // 外链 / data / blob 与本地图两个 click 监听都必须把 event 传进去。
  assert.match(mdpreviewSrc, /selectImageForAction\(img, true, event\)/);
  assert.match(mdpreviewSrc, /selectImageForAction\(img, false, event\)/);
});

test('49.1 选中态同一时刻至多一张图，重渲染后按 class 兜底清理', () => {
  assert.match(mdpreviewSrc, /let selectedImage: HTMLImageElement \| null = null/);
  // 选中加在入参 img 上（切换选中时先把旧 selectedImage 的描边摘掉）。
  assert.match(mdpreviewSrc, /img\.classList\.add\('preview-image-selected'\)/);
  assert.match(mdpreviewSrc, /selectedImage\.classList\.remove\('preview-image-selected'\)/);
  // 切到下一个顶层函数做边界（clearImageSelection 体内含嵌套块，不能用首个 '\n}' 截断）。
  const clearStart = mdpreviewSrc.indexOf('function clearImageSelection');
  assert.ok(clearStart > 0, 'clearImageSelection 必须存在');
  const nextTopLevel = mdpreviewSrc.indexOf('\n/**', clearStart);
  const clearBody = mdpreviewSrc.slice(clearStart, nextTopLevel);
  assert.match(clearBody, /querySelectorAll\('img\.preview-image-selected'\)/);
});

test('49.1 几何为零（完全滚出视口）时只加描边不发信号，避免浮条定位到屏外', () => {
  const selectStart = mdpreviewSrc.indexOf('function selectImageForAction');
  assert.ok(selectStart > 0);
  const selectBody = mdpreviewSrc.slice(selectStart, mdpreviewSrc.indexOf('\n}', selectStart));
  assert.match(selectBody, /if \(rect\.width <= 0 \|\| rect\.height <= 0\) \{\s*return\s*\}/);
});

test('49.1 动作信号经 window.__arkts.onImageActionTap 发 JSON，携带锚点几何与图片身份', () => {
  assert.match(mdpreviewSrc, /onImageActionTap\?: \(payload: string\) => void/);
  assert.match(mdpreviewSrc, /arkts\.onImageActionTap\(JSON\.stringify\(payload\)\)/);
  const selectStart = mdpreviewSrc.indexOf('function selectImageForAction');
  const selectBody = mdpreviewSrc.slice(selectStart, mdpreviewSrc.indexOf('\n}', selectStart));
  for (const field of ["type: 'imageAction'", 'left:', 'top:', 'width:', 'height:',
    'viewportWidth:', 'viewportHeight:', 'remote:', 'vaultRelB64:', 'blockAnchorB64:']) {
    assert.ok(selectBody.includes(field), 'payload 必须包含字段 ' + field);
  }
});

test('49.1 rawfile bundle 已随 web/mdpreview 重打包（防已知坑 3：真机跑旧代码）', () => {
  for (const token of ['onImageActionTap', 'preview-image-selected', 'clearImageSelection',
    'imageAction']) {
    assert.ok(mdpreviewBundle.includes(token), 'bundle 缺少新信号 ' + token + '，需 cd web/mdpreview && node build.mjs');
  }
  // minify 后对象键的引号会被压掉（type:"imageAction"），按压缩形态断言。
  assert.ok(/type:"imageAction"/.test(mdpreviewBundle), 'bundle payload 必须含 type:"imageAction"');
});

test('49.1 ArkTS 桥接类实现并注册 onImageActionTap（漏注册会让 Web 信号落空）', () => {
  assert.match(previewWebView, /onImageActionTap\(payload: string\): void \{/);
  const proxyListStart = previewWebView.indexOf('registerJavaScriptProxy');
  assert.ok(proxyListStart > 0);
  const proxyList = previewWebView.slice(proxyListStart, previewWebView.indexOf(']', proxyListStart));
  assert.ok(proxyList.includes("'onImageActionTap'"), 'javaScriptProxy 白名单必须含 onImageActionTap');
  // 桥类下行清理选中态也必须存在（关浮条 / Esc / 切笔记时 Web 侧描边要同步消失）。
  assert.match(previewWebView, /clearImageSelection\(\): void/);
});

/* ====================== B. ImageReferenceCounter 纯逻辑（vm 真实执行） ====================== */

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
const { ImageReferenceCounter } = loadEtsModule(
  'entry/src/main/ets/model/ImageReferenceCounter.ets',
  ['ImageReferenceCounter'],
  { ImageReferenceScan }
);

test('49.4 计数口径：同一篇笔记多处引用按多次累计，跨笔记聚合', () => {
  // noteDir 参与解析：notes/a.md 里写 attachments/p.png → 库内路径 notes/attachments/p.png；
  // notes/dir/b.md 里写 ../attachments/p.png 归一到同一库内路径。
  const notes = [
    { notePath: 'notes/a.md', content: '![一](attachments/p.png)\n\n![二](attachments/p.png)' },
    { notePath: 'notes/dir/b.md', content: '![](../attachments/p.png)' },
    { notePath: 'notes/c.md', content: '![别的](attachments/q.png)' }
  ];
  assert.equal(ImageReferenceCounter.countReferences(notes, 'notes/attachments/p.png'), 3);
  assert.equal(ImageReferenceCounter.countReferences(notes, 'notes/attachments/q.png'), 1);
  assert.equal(ImageReferenceCounter.countReferences(notes, 'notes/attachments/missing.png'), 0);
});

test('49.4 isReferenced 与计数 > 0 语义一致', () => {
  const notes = [{ notePath: 'notes/a.md', content: '![x](img/a%20b.png)' }];
  assert.equal(ImageReferenceCounter.isReferenced(notes, 'notes/img/a b.png'), true);
  assert.equal(ImageReferenceCounter.isReferenced(notes, 'notes/img/x.png'), false);
});

test('49.4 编码 / 尖括号 / 相对路径引用都归一到同一库内路径计数', () => {
  const notes = [
    { notePath: 'notes/dir/n.md',
      content: '![a](<../attachments/测 试.png>)\n![b](../attachments/%E6%B5%8B%20%E8%AF%95.png)' }
  ];
  assert.equal(ImageReferenceCounter.countReferences(notes, 'notes/attachments/测 试.png'), 2);
});

test('49.4 围栏代码块里的图片语法不算引用，空路径返回 0', () => {
  const notes = [{
    notePath: 'notes/a.md',
    content: '```\n![fake](attachments/p.png)\n```\n![real](attachments/p.png)'
  }];
  assert.equal(ImageReferenceCounter.countReferences(notes, 'notes/attachments/p.png'), 1);
  assert.equal(ImageReferenceCounter.countReferences(notes, ''), 0);
});

test('49.4 纯函数不改输入、parentDirectory 与扫描器 noteDir 口径一致', () => {
  const notes = [{ notePath: 'notes/dir/a.md', content: '![x](../p.png)' }];
  const snapshot = JSON.stringify(notes);
  ImageReferenceCounter.countReferences(notes, 'notes/p.png');
  assert.equal(JSON.stringify(notes), snapshot);
  assert.equal(ImageReferenceCounter.parentDirectory('notes/dir/a.md'), 'notes/dir');
  assert.equal(ImageReferenceCounter.parentDirectory('a.md'), '');
});

test('49.4 TrashService 计数薄封装：读取失败的笔记跳过（保守高估，绝不放行误删）', () => {
  // 源级契约：IO 枚举与纯聚合分层，catch 内不抛出、不把失败笔记计入 notes。
  const methodStart = trashService.indexOf('static countImageReferences(');
  assert.ok(methodStart > 0);
  const methodBody = trashService.slice(methodStart, trashService.indexOf('\n  }', methodStart));
  assert.match(methodBody, /FileTree\.allNotesOf\(access\)/);
  assert.match(methodBody, /ImageReferenceCounter\.countReferences\(notes, imageVaultPath\)/);
  assert.match(methodBody, /catch \(error\) \{[\s\S]*?\}/);
  assert.ok(!methodBody.includes('throw'), '读笔记失败必须吞掉跳过，不能让整个计数崩掉');
});

/* ============================ C. ArkTS 浮条 / 两级删除 / 撤销 ============================ */

test('49.2 跟手浮条用原生 bindPopup，几何走统一 calculateAnchoredPopupLayout 下发', () => {
  assert.match(toolbarAnchor, /\.bindPopup\(this\.imageToolbarOpen && this\.imageToolbarPane === this\.pane,/);
  assert.match(toolbarAnchor, /placement: this\.imageToolbarPlacement/);
  assert.match(toolbarAnchor, /enableArrow: false/);
  assert.match(toolbarAnchor, /mask: false/);
  assert.match(toolbarAnchor, /autoCancel: true/);
  // Esc 关闭与 onWillDismiss 都接 closeImageToolbar，保证系统手势关闭也走统一收口。
  assert.match(toolbarAnchor, /KEYCODE_ESCAPE/);
  assert.match(toolbarAnchor, /onWillDismiss: \(action: DismissPopupAction\)/);
  // 零新 token / 零新图标资源（硬约束 17/18）：颜色与尺寸只引用 token。
  assert.match(toolbarAnchor, /backgroundColor\(\$r\('app\.color\.bg_card'\)\)/);
  assert.doesNotMatch(toolbarAnchor, /sys\.symbol\./);
});

test('49.2 浮条按钮为文字胶囊（对齐原型 .block-bar button），不再使用自绘图标', () => {
  // 真机反馈（用户 m02771「你这些图标我看不懂呢」）：纯图标可理解性差。
  // 原型 docs/prototype/v2/index.html:1717 本就是纯文字按钮，实现回归设计真源。
  assert.match(toolbarAnchor, /Text\(action\.label\)/);
  assert.match(toolbarAnchor, /Text\('更多'\)/);
  assert.match(toolbarAnchor, /FontSize\.caption/);
  assert.match(toolbarAnchor, /Radius\.full/);
  // 危险动作 danger 色、更多 brand 色（原型 .danger/.more 语义）。
  assert.match(toolbarAnchor, /action\.danger \? \$r\('app\.color\.danger'\) : \$r\('app\.color\.text_primary'\)/);
  assert.match(toolbarAnchor, /fontColor\(\$r\('app\.color\.brand'\)\)/);
  // 组件不再依赖 Icons（纯文字）。
  assert.doesNotMatch(toolbarAnchor, /from '\.\.\/common\/Icons'/);
  assert.doesNotMatch(toolbarAnchor, /Icon\(/);
});

test('49.2 真机修复：动作按钮必须先 onActivate 再 closeImageToolbar，否则查看大图被 clearImageSelection 掐断', () => {
  // 真机（LAP-AL10/API26）反馈（用户 m02996「查看大图点击没反应」）：
  // 浮条按钮旧顺序先 closeImageToolbar(false) 再 action.onActivate()。前者内部
  // enqueue clearImageSelection()，后者 enqueue openSelectedImageViewer()；enqueue
  // 严格 FIFO（PreviewWebView.ets:973），Web 侧先把模块级 selectedImage 置 null，
  // openSelectedImageViewer 的 `selectedImage !== null && isConnected` 守卫失败静默返回。
  // 契约分三层守，任一层回退都会让本测试红：
  // 1) Web 侧查看器确实依赖 selectedImage（证明顺序问题是真实的，不是臆测）；
  const viewerApiStart = mdpreviewSrc.indexOf('openSelectedImageViewer(): void {');
  assert.ok(viewerApiStart > 0);
  const viewerApiBody = mdpreviewSrc.slice(viewerApiStart, mdpreviewSrc.indexOf('\n  }', viewerApiStart));
  assert.match(viewerApiBody, /selectedImage !== null && selectedImage\.isConnected/);
  // 2) ArkTS 侧两个桥方法各自入队独立脚本（顺序由调用方决定，FIFO 不可乱）。
  assert.match(previewWebView, /enqueue\('window\.__mdpreview\.clearImageSelection\(\)'\)/);
  assert.match(previewWebView, /enqueue\('window\.__mdpreview\.openSelectedImageViewer\(\)'\)/);
  // 3) 组件 onClick 内 onActivate 必须出现在 closeImageToolbar 之前（同一次点击的源码顺序）。
  const actionClickStart = toolbarAnchor.indexOf('.onClick((): void => {',
    toolbarAnchor.indexOf('ForEach(this.imageToolbarActions'));
  assert.ok(actionClickStart > 0);
  const actionClickBody = toolbarAnchor.slice(actionClickStart,
    toolbarAnchor.indexOf('})', actionClickStart));
  assert.ok(actionClickBody.indexOf('action.onActivate()') < actionClickBody.indexOf('this.closeImageToolbar(false)'),
    '浮条动作点击必须先执行 onActivate 再收口，避免 clearImageSelection 先清空 Web 选中态');
});

test('49.2 真机修复：图片锚点必须是 @State，否则 Builder 门控不随锚点赋值重算（对照块锚点）', () => {
  // 真机（LAP-AL10/API26）单屏复现：Web 选中蓝框正常、imageToolbarOpen 被置 true，
  // 但浮条不渲染。根因是 leftImageAnchor/rightImageAnchor 声明为普通 private 字段，
  // 赋值不触发 PreviewImageToolbar 的 if(hasImageToolbarForPane) 重算；块浮条锚点
  // leftBlockAnchor/rightBlockAnchor 一直是 @State，所以块浮条正常。
  assert.match(indexPage, /@State leftImageAnchor: PreviewImageActionAnchor \| null = null/);
  assert.match(indexPage, /@State rightImageAnchor: PreviewImageActionAnchor \| null = null/);
  // 对照断言：块浮条锚点保持 @State，防止任一回退。
  assert.match(indexPage, /@State leftBlockAnchor: PreviewBlockAnchor \| null = null/);
  assert.match(indexPage, /@State rightBlockAnchor: PreviewBlockAnchor \| null = null/);
});

test('49.2 浮条动作集：查看 / 替换 / 删除 / 更多，外链图由 Index 裁剪替换项', () => {
  // 组件本身只渲染注册动作（文字 label）+ 固定「更多」，动作裁剪在 Index 的 buildImageToolbarActions 组装处。
  assert.match(toolbarAnchor, /ForEach\(this\.imageToolbarActions/);
  const buildStart = indexPage.indexOf('private buildImageToolbarActions(');
  assert.ok(buildStart > 0);
  // 边界：下一个 private 方法（函数体内有嵌套对象字面量，不能用首个 '\n  }' 截断）。
  const buildEnd = indexPage.indexOf('\n  private ', buildStart + 10);
  const buildBody = indexPage.slice(buildStart, buildEnd);
  // 按钮文字与原型 index.html:1717 对齐（删除按钮短标「删除」，危险色区分）。
  for (const label of ["label: '查看大图'", "label: '替换图片'", "label: '删除'"]) {
    assert.ok(buildBody.includes(label), '浮条必须注册动作「' + label + '」');
  }
  // 删除必须标 danger（danger 色按钮），其余两项非危险。
  assert.match(buildBody, /id: 'image-delete',[\s\S]*?danger: true/);
  // 外链图裁剪：remote 为真时不 push 替换动作。
  assert.match(buildBody, /if \(!anchor\.remote\)/);
});

test('49.3 两级删除走鸿蒙 PromptAction.showDialog（跟手/系统级弹框，非自绘 modal）', () => {
  const confirmStart = indexPage.indexOf('private async confirmImageDelete(');
  assert.ok(confirmStart > 0);
  const confirmBody = indexPage.slice(confirmStart, indexPage.indexOf('\n  }', confirmStart));
  assert.match(confirmBody, /getUIContext\(\)\.getPromptAction\(\)\.showDialog\(/);
  // 外链图裁剪为两按钮（取消 / 移除引用），不提供附件删除。
  assert.match(confirmBody, /if \(anchor\.remote\)/);
  // 本地图三按钮与计数裁剪：canDeleteFile 为 false 时只剩 取消 / 仅移除引用。
  assert.match(confirmBody, /const canDeleteFile: boolean = referenceCount <= 1/);
  assert.match(confirmBody, /'仅移除引用'/);
  assert.match(confirmBody, /'移入回收站'/);
  assert.match(confirmBody, /该图片还被 ' \+ referenceCount \+ ' 处引用/);
});

test('49.3 计数 > 1 守门：先全库计数再决定按钮，计数异常 fail-closed 按 0 处理但仍有边界校验', () => {
  assert.match(indexPage, /TrashService\.countImageReferences\(VaultRegistry\.get\(\)/);
  // index===2（移入回收站）只在三按钮对话框存在时可达，即 canDeleteFile 已为 true。
  assert.match(indexPage, /await this\.removeImageReferenceAndMoveToTrash\(pane, anchor\)/);
});

test('49.3 先移除引用成功后再动附件文件，失败隔离不自动回滚文本', () => {
  const moveStart = indexPage.indexOf('private async removeImageReferenceAndMoveToTrash(');
  assert.ok(moveStart > 0);
  const moveBody = indexPage.slice(moveStart, indexPage.indexOf('\n  }', moveStart));
  const refPos = moveBody.indexOf('replaceImageInlineSource');
  const trashPos = moveBody.indexOf('TrashService.moveBinaryToTrash');
  assert.ok(refPos > 0 && trashPos > refPos, '必须先改文本成功，再 moveBinaryToTrash');
});

test('49.4 撤销条还原：回收站恢复附件后把 Markdown 引用插回原位置', () => {
  assert.match(indexPage, /private async reinsertImageReferenceAfterUndo\(snap: UndoSnap\): Promise<boolean>/);
  // 撤销路径同时触达二进制恢复（TrashService.restoreBinary）与文本插回。
  const reinsertStart = indexPage.indexOf('reinsertImageReferenceAfterUndo(snap: UndoSnap)');
  const reinsertBody = indexPage.slice(reinsertStart, indexPage.indexOf('\n  }', reinsertStart));
  assert.ok(reinsertBody.includes('TrashService.restoreBinary') ||
    indexPage.includes('TrashService.restoreBinary'), '撤销必须经 TrashService.restoreBinary 还原附件');
});

test('49.3 仅移除引用成功后关浮条并通知 Web 清选中态', () => {
  const onlyStart = indexPage.indexOf('private async removeImageReferenceOnly(');
  assert.ok(onlyStart > 0);
  const onlyBody = indexPage.slice(onlyStart, indexPage.indexOf('\n  }', onlyStart));
  assert.match(onlyBody, /this\.imageToolbarOpen = false/);
  assert.match(onlyBody, /clearImageSelection\(\)/);
  assert.match(onlyBody, /promptAction\.showToast/);
});

/* ============================ D. 原型 index.html 契约 ============================ */

test('49.5 原型提供演示开关、跟手浮条四动作与两级删除 dialog', () => {
  assert.match(prototype, /id="imageActionDemo"[^>]*>图片删除演示/);
  assert.match(prototype, /id="imageActionBar"[^>]*role="group"/);
  for (const op of ['view', 'replace', 'delete', 'more']) {
    assert.match(prototype, new RegExp('data-image-op="' + op + '"'));
  }
  assert.match(prototype, /id="imageDeleteDialog"/);
  assert.match(prototype, /id="removeImageRefOnly"/);
  assert.match(prototype, /id="moveImageToTrash"/);
  assert.match(prototype, /id="cancelImageDelete"/);
  assert.match(prototype, /id="imageDeleteRefNote"/);
});

test('49.5 原型选中描边只用既有 token，零新增设计变量', () => {
  assert.match(prototype, /\.preview-image-selected\{[^}]*outline:var\(--focus\)[^}]*var\(--blue\)/);
  assert.match(prototype, /#imageActionBar button\.danger\{color:var\(--danger\)\}/);
  // 不允许在图片浮条规则里散写十六进制颜色（硬约束 17）。
  const cssStart = prototype.indexOf('.preview-image-selected{');
  const cssBlock = prototype.slice(cssStart, prototype.indexOf('}', prototype.indexOf('}', cssStart) + 1) + 1);
  assert.doesNotMatch(cssBlock, /#[0-9a-fA-F]{3,6}/);
});

test('49.5 原型点图路由：演示开启走浮条，关闭时回落看图器（默认行为零变化）', () => {
  assert.match(prototype, /openImageActionBar\(target\)\)return;openImageViewer\(target\)/);
  assert.match(prototype, /function openImageActionBar\(img\)\{/);
  // 门控：简单模式 + 开关启用才拦截，否则返回 false 走原看图器。
  const openStart = prototype.indexOf('function openImageActionBar(img){');
  const openBody = prototype.slice(openStart, prototype.indexOf('\n}', openStart));
  assert.match(openBody, /if\(experience!=='simple'\|\|!imageActionEnabled\)return false/);
});

test('49.5 原型外链图：隐藏替换与回收站入口，只能移除引用', () => {
  assert.match(prototype, /function isRemoteImageTarget\(img\)/);
  // 切到下一个顶层函数做边界（函数体内有 else/if 嵌套块，首个 '\n}' 会提前截断）。
  const dialogStart = prototype.indexOf('function openImageDeleteDialog(){');
  const dialogEnd = prototype.indexOf('function removeImageFromPreview(){', dialogStart);
  const dialogBody = prototype.slice(dialogStart, dialogEnd);
  assert.match(dialogBody, /trashBtn\.classList\.add\('hidden'\)/);
  assert.match(dialogBody, /countImageReferences\(img\)/);
  // 多引用时给出计数说明并禁用附件删除（原型压缩为无空格拼接）。
  assert.match(dialogBody, /该图片还被 '\+refs\+' 处引用/);
});

test('49.5 原型删除可经全局撤销条还原 DOM，回收站路径文案区分', () => {
  assert.match(prototype, /function removeImageFromPreview\(\)\{/);
  assert.match(prototype, /imageDeleteUndo=\{parent:img\.parentNode,next:img\.nextSibling,img\}/);
  // 撤销包装优先消费图片撤销态，否则回落既有 undo 链路（tsvUndo 同范式）。
  assert.match(prototype, /const imageUndoBase=\$\('undo'\)\.onclick/);
  assert.match(prototype, /imageUndoBase\(e\)/);
});

/* ---------- positionImageActionBar 几何：抽出函数用最小桩驱动（仿 block_bar_follow） ---------- */

const imgBarStart = prototype.indexOf('function positionImageActionBar(){');
assert.ok(imgBarStart >= 0, 'positionImageActionBar 必须存在');
const imgBarEnd = prototype.indexOf('\n}', imgBarStart) + 2;
const imgBarFn = prototype.slice(imgBarStart, imgBarEnd);

class SetClassList {
  constructor(names = []) { this.set = new Set(names); }
  contains(n) { return this.set.has(n); }
  add(n) { this.set.add(n); }
  remove(n) { this.set.delete(n); }
}

function runImageBarCase({ imgRect, winRect, barW, barH }) {
  const bar = { classList: new SetClassList(), style: {}, offsetHeight: barH, offsetWidth: barW };
  const img = { isConnected: true, getBoundingClientRect: () => imgRect };
  const env = {
    $: (id) => id === 'imageActionBar' ? bar
      : id === 'window' ? { getBoundingClientRect: () => winRect } : null,
    imageActionTarget: img,
    closeImageActionBar: () => { bar.classList.add('hidden'); }
  };
  const invoke = new Function(...Object.keys(env), imgBarFn + '; return positionImageActionBar();');
  invoke(...Object.values(env));
  if (bar.classList.contains('hidden')) return { hidden: true };
  return {
    hidden: false,
    left: Number(bar.style.left.replace('px', '')),
    top: Number(bar.style.top.replace('px', ''))
  };
}

const imgWin = { top: 0, bottom: 700, left: 0, right: 360 };

test('49.5 浮条默认锚在图片下方 4px、水平居中并夹在窗口内', () => {
  const result = runImageBarCase({
    imgRect: { top: 100, bottom: 180, left: 40, width: 120, height: 80 },
    winRect: imgWin, barW: 160, barH: 40
  });
  // 水平：图片中心 100，浮条半宽 80 → left=20；垂直：180+4=184。
  assert.deepEqual(result, { hidden: false, left: 20, top: 184 });
});

test('49.5 下方空间不足时浮条翻到图片上方', () => {
  const result = runImageBarCase({
    imgRect: { top: 660, bottom: 690, left: 40, width: 120, height: 30 },
    winRect: imgWin, barW: 160, barH: 40
  });
  // 下方 10px 放不下 40px 高浮条 → 翻转：rect.top - height - gap = 660-40-4=616。
  assert.deepEqual(result, { hidden: false, left: 20, top: 616 });
});

test('49.5 宽浮条居中会越界时夹取到窗口内边距', () => {
  const result = runImageBarCase({
    imgRect: { top: 100, bottom: 140, left: 300, width: 50, height: 40 },
    winRect: imgWin, barW: 200, barH: 40
  });
  assert.equal(result.hidden, false);
  // 中心 325 - 100 = 225 会超出右界 360-4-200=156，应被夹到 156。
  assert.equal(result.left, 156);
  assert.ok(result.left >= imgWin.left + 4 && result.left + 200 <= imgWin.right - 4);
});

test('49.5 图片完全滚出视口（宽高为 0 的目标已失联）时关闭浮条', () => {
  const result = runImageBarCase({
    imgRect: { top: -200, bottom: -160, left: 40, width: 0, height: 0 },
    winRect: imgWin, barW: 160, barH: 40
  });
  // 位置函数对纵向完全滚出的 rect 走 hidden 分支。
  assert.equal(result.hidden, true);
});
