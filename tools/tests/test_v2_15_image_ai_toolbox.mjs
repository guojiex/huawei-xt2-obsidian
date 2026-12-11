import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule(relativePath, exportNames) {
  const source = readSourceFile(new URL(relativePath, import.meta.url));
  const code = transformSync(
    source.replace(/^import .*;\n/gm, '') + `\nmodule.exports = { ${exportNames.join(', ')} };`,
    { loader: 'ts', format: 'cjs' }
  ).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

function loadVisionIndexSync({ fileTree, coreVisionService }) {
  const source = readSourceFile(new URL('../../entry/src/main/ets/model/VisionIndexSync.ets', import.meta.url));
  const code = transformSync(
    source.replace(/^import .*;\n/gm, '') + '\nmodule.exports = { VisionIndexSync };',
    { loader: 'ts', format: 'cjs' }
  ).code;
  const context = vm.createContext({
    module: { exports: {} },
    hilog: { info() {}, warn() {} },
    FileTree: fileTree,
    CoreVisionService: coreVisionService,
    ImageReferenceScan
  });
  vm.runInContext(code, context);
  return context.module.exports.VisionIndexSync;
}

const { CoreVisionLogic, SerialTaskQueue, VisionInputError, VISION_INPUT_KIND_SR_SIZE } =
  loadModule('../../entry/src/main/ets/model/CoreVisionLogic.ets',
    ['CoreVisionLogic', 'SerialTaskQueue', 'VisionInputError', 'VISION_INPUT_KIND_SR_SIZE']);
const { ImageReferenceScan } =
  loadModule('../../entry/src/main/ets/model/ImageReferenceScan.ets', ['ImageReferenceScan']);

test('vision scope strips non-alphanumerics and rejects empty or oversized vault ids', () => {
  assert.equal(CoreVisionLogic.visionScopeForVault('vault-1733000000-1'), 'vault17330000001');
  assert.throws(() => CoreVisionLogic.visionScopeForVault('---'), /INVALID_VISION_SCOPE/);
  assert.throws(() => CoreVisionLogic.visionScopeForVault('a'.repeat(33)), /INVALID_VISION_SCOPE/);
});

test('ocr text assembles from text lines while skipping empty values', () => {
  const blocks = [
    { lines: [{ value: '第一行' }, { value: '' }, { value: '第二行' }] },
    { lines: [{ value: '第三行' }] }
  ];
  assert.equal(CoreVisionLogic.assembleOcrText(blocks), '第一行\n第二行\n第三行');
});

test('ocr and super resolution size gates follow AQ1/AQ3 bounds', () => {
  assert.equal(CoreVisionLogic.isOcrEligible(800, 600), true);
  assert.equal(CoreVisionLogic.isOcrEligible(100, 600), false);
  assert.equal(CoreVisionLogic.isOcrEligible(800, 15210), false);
  assert.equal(CoreVisionLogic.isOcrEligible(2000, 100), false); // 20:1 aspect
  assert.equal(CoreVisionLogic.isSuperResEligible(1024, 768), true);
  assert.equal(CoreVisionLogic.isSuperResEligible(2048, 768), false);
  assert.equal(CoreVisionLogic.isSuperResEligible(16, 768), false);
});

test('super resolution failure message distinguishes deterministic size rejection from retryable failures', () => {
  const sizeError = new VisionInputError(VISION_INPUT_KIND_SR_SIZE, '图片尺寸超出增强范围');
  assert.equal(sizeError instanceof VisionInputError, true);
  assert.equal(sizeError.kind, VISION_INPUT_KIND_SR_SIZE);
  const sizeMessage = CoreVisionLogic.superResFailureMessage(sizeError);
  assert.match(sizeMessage, /2048/);
  assert.doesNotMatch(sizeMessage, /重试/);
  // 普通系统失败（1018700001 引擎异常等，无 VisionInputError 分类）保留可重试文案。
  assert.equal(CoreVisionLogic.superResFailureMessage(new Error('boom')), '增强失败，请重试');
  // 其他 kind 的 VisionInputError 也不误判为尺寸问题。
  const other = new VisionInputError('other_kind', 'x');
  assert.equal(CoreVisionLogic.superResFailureMessage(other), '增强失败，请重试');
});

test('serial queue keeps feature calls in order and survives failures', async () => {
  const queue = new SerialTaskQueue();
  const order = [];
  const results = await Promise.all([
    queue.run(async () => { order.push(1); return 'a'; }),
    queue.run(async () => { order.push(2); throw new Error('boom'); }).catch(() => 'failed'),
    queue.run(async () => { order.push(3); return 'c'; })
  ]);
  assert.deepEqual(order, [1, 2, 3]);
  assert.deepEqual(results, ['a', 'failed', 'c']);
});

test('image reference scan resolves encoded and relative references and skips fences', () => {
  const noteDir = '10_写作';
  const content = [
    '![图片](<attachments/%E6%B5%8B%E8%AF%95.png>)',
    '![alt](./attachments/测试.png)',
    '```',
    '![图片](<attachments/测试.png>)',
    '```',
    '![另](<other/图标.svg>)'
  ].join('\n');
  assert.equal(ImageReferenceScan.resolveReference(noteDir, 'attachments/%E6%B5%8B%E8%AF%95.png'),
    '10_写作/attachments/测试.png');
  const hits = ImageReferenceScan.scan(content, noteDir);
  assert.equal(hits.length, 3); // fenced copy must not count
  assert.equal(ImageReferenceScan.isReferenced(content, noteDir, '10_写作/attachments/测试.png'), true);
  assert.equal(ImageReferenceScan.isReferenced(content, noteDir, '10_写作/other/图标.svg'), true);
  assert.equal(ImageReferenceScan.isReferenced(content, noteDir, 'missing.png'), false);
});

test('updateReferences rewrites every reference while preserving angle and plain styles', () => {
  const noteDir = 'notes';
  const content = '![a](<attachments/旧图.png>) 与 ![b](attachments/旧图.png)';
  const updated = ImageReferenceScan.updateReferences(content, noteDir,
    'notes/attachments/旧图.png', 'notes/attachments/新图.png');
  const expected = '![a](<attachments/%E6%96%B0%E5%9B%BE.png>) 与 ![b](attachments/%E6%96%B0%E5%9B%BE.png)';
  assert.equal(updated, expected);
  // 编码目标在扫描侧解码后仍指向新附件。
  assert.equal(ImageReferenceScan.isReferenced(updated, noteDir, 'notes/attachments/新图.png'), true);
  assert.equal(ImageReferenceScan.updateReferences(content, noteDir, 'notes/other.png', 'x'), content);
});

function freshVisionIndexSync(calls) {
  return loadVisionIndexSync({
    fileTree: { allNotesOf: () => [] },
    coreVisionService: {
      insertImageToIndex(absPath) { calls.push(['insert', absPath]); return Promise.resolve(); },
      deleteImageFromIndex(absPath) { calls.push(['delete', absPath]); return Promise.resolve(); }
    }
  });
}

test('image path detection and snapshot filtering cover extensions and whole-vault roots', () => {
  const VisionIndexSync = freshVisionIndexSync([]);
  assert.equal(VisionIndexSync.isImagePath('a/attachments/x.PNG'), true);
  assert.equal(VisionIndexSync.isImagePath('a/attachments/x.txt'), false);
  assert.equal(VisionIndexSync.isImagePath('a/attachments/noext'), false);
  const children = [
    { name: 'notes/a.md', isDir: false },
    { name: 'notes/attachments/one.png', isDir: false },
    { name: 'notes/attachments/two.jpg', isDir: false },
    { name: 'other/three.webp', isDir: false },
    { name: 'notes', isDir: true }
  ];
  // vm realm 数组与宿主数组原型不同，deepStrictEqual 会误报，统一用 join 比较。
  assert.equal(VisionIndexSync.imageRelPathsUnder(children, 'notes/attachments/one.png', false).join('|'),
    'notes/attachments/one.png');
  assert.equal(VisionIndexSync.imageRelPathsUnder(children, 'notes', true).join('|'),
    'notes/attachments/one.png|notes/attachments/two.jpg');
  assert.equal(VisionIndexSync.imageRelPathsUnder(children, '', true).join('|'),
    'notes/attachments/one.png|notes/attachments/two.jpg|other/three.webp');
  assert.equal(VisionIndexSync.imageRelPathsUnder(children, 'notes/a.md', false).join('|'), '');
});

test('retargetRelPath maps file and directory renames without touching siblings', () => {
  const VisionIndexSync = freshVisionIndexSync([]);
  assert.equal(VisionIndexSync.retargetRelPath('a/old.png', 'a/new.png', 'a/old.png', false), 'a/new.png');
  assert.equal(VisionIndexSync.retargetRelPath('a/old.png', 'a/new.png', 'a/other.png', false), 'a/other.png');
  assert.equal(VisionIndexSync.retargetRelPath('dir', 'renamed', 'dir/sub/img.png', true), 'renamed/sub/img.png');
  assert.equal(VisionIndexSync.retargetRelPath('dir', 'renamed', 'other/img.png', true), 'other/img.png');
  assert.equal(VisionIndexSync.retargetRelPath('dir', 'renamed', 'dir', true), 'renamed');
});

test('index failure is reported to the listener without breaking the caller', async () => {
  const failures = [];
  const VisionIndexSync = loadVisionIndexSync({
    fileTree: { allNotesOf: () => [] },
    coreVisionService: {
      insertImageToIndex() { return Promise.reject({ code: 990001 }); },
      deleteImageFromIndex() { return Promise.reject({ code: 990002 }); }
    }
  });
  VisionIndexSync.setFailureListener((kind, code) => failures.push([kind, code]));
  const registry = { accessFor: () => ({ absolutePathFor: p => '/vault/' + p }) };
  assert.doesNotThrow(() => VisionIndexSync.indexImageSilently(registry, 'vault-1', 'a/b.png'));
  VisionIndexSync.deleteImagesSilently(registry, 'vault-1', ['a/b.png']);
  await new Promise(resolve => setTimeout(resolve, 10));
  assert.deepEqual(failures, [['insert', 990001], ['delete', 990002]]);
});

test('trashing a note de-indexes only exclusively referenced images', () => {
  const calls = [];
  const files = {
    'notes/a.md': '![a](<attachments/img1.png>)![b](<attachments/img2.png>)',
    'notes/b.md': '![a](<attachments/img1.png>)'
  };
  // 契约：deindex 在笔记离开文件树之后调用，allNotesOf 只返回剩余笔记。
  let remaining = ['notes/b.md'];
  const VisionIndexSync = loadVisionIndexSync({
    fileTree: { allNotesOf: () => remaining.slice() },
    coreVisionService: {
      insertImageToIndex(absPath) { calls.push(['insert', absPath]); return Promise.resolve(); },
      deleteImageFromIndex(absPath) { calls.push(['delete', absPath]); return Promise.resolve(); }
    }
  });
  const registry = { accessFor: () => ({ readText: p => files[p], absolutePathFor: p => '/vault/' + p }) };
  VisionIndexSync.deindexExclusiveImagesOfTrashedNote(registry, 'vault-1',
    'notes/a.md', files['notes/a.md']);
  assert.deepEqual(calls, [['delete', '/vault/notes/attachments/img2.png']],
    'img1 is still referenced by notes/b.md and must stay indexed');
  remaining = [];
  calls.length = 0;
  VisionIndexSync.deindexExclusiveImagesOfTrashedNote(registry, 'vault-1',
    'notes/b.md', files['notes/b.md']);
  assert.deepEqual(calls, [['delete', '/vault/notes/attachments/img1.png']]);
});

test('restoring a note re-indexes images no other note references', () => {
  const calls = [];
  const files = { 'notes/a.md': '![a](<attachments/img1.png>)![b](<attachments/img2.png>)' };
  const VisionIndexSync = loadVisionIndexSync({
    fileTree: { allNotesOf: () => ['notes/a.md'] },
    coreVisionService: {
      insertImageToIndex(absPath) { calls.push(['insert', absPath]); return Promise.resolve(); },
      deleteImageFromIndex(absPath) { calls.push(['delete', absPath]); return Promise.resolve(); }
    }
  });
  const registry = { accessFor: () => ({ readText: p => files[p], absolutePathFor: p => '/vault/' + p }) };
  VisionIndexSync.reindexExclusiveImagesOfRestoredNote(registry, 'vault-1',
    'notes/a.md', files['notes/a.md']);
  assert.deepEqual(calls.map(c => c[1]).sort(),
    ['/vault/notes/attachments/img1.png', '/vault/notes/attachments/img2.png']);
});

function sliceMethod(source, startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find block ${startMarker}`);
  return source.slice(start, end);
}

const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));

test('enhanced-image confirm scans references before writing and cleans up on failure', () => {
  const handler = sliceMethod(indexSource, '  private async handleEnhancedImageConfirm(',
    '\n  /** v2.15 15.3：取消保存增强结果');
  const order = [
    'ImageReferenceScan.isReferenced(expected',
    'CoreVisionService.takeEnhancedBytes',
    'NoteImageService.importEnhancedImage',
    'ImageReferenceScan.updateReferences',
    'NoteService.saveNoteIfUnchanged',
    'VisionIndexSync.indexImageSilently'
  ].map(marker => handler.indexOf(marker));
  order.forEach((at, i) => {
    assert.ok(at >= 0, `missing step ${i} in enhanced-image confirm flow`);
    if (i > 0) {
      assert.ok(at > order[i - 1], `step ${i} must run after step ${i - 1}`);
    }
  });
  const catchStart = handler.indexOf('} catch (error) {');
  assert.ok(catchStart >= 0 && handler.indexOf('NoteImageService.removeImportedImage', catchStart) > catchStart,
    'failure path must drop the freshly imported attachment');
});

test('picker import indexes attachments on both replace and insert paths', () => {
  const handler = sliceMethod(indexSource, '  private async pickImageForCurrentNote(',
    '\n  /**\n   * v2.14 14.2：Web 编辑/预览粘贴命中剪贴板图片');
  const replaceIndex = handler.indexOf('VisionIndexSync.indexImageSilently');
  assert.ok(replaceIndex > handler.indexOf('context.onImageReplaced(replacement);'),
    'replace path must index the new attachment');
  const insertIndexes = [];
  let at = -1;
  while ((at = handler.indexOf('VisionIndexSync.indexImageSilently', at + 1)) >= 0) {
    insertIndexes.push(at);
  }
  assert.equal(insertIndexes.length, 2, 'both replace and insert success paths must sync the index');
  assert.ok(insertIndexes[1] > handler.indexOf('editorBridge.insertText(imported.markdownReference);'));
});

test('vault deletion clears the image index before the registry entry is removed', () => {
  const handler = sliceMethod(indexSource, '  private async doDeleteVault(',
    '\n  private cancelPendingNoteSaves(): void {');
  const cleanupAt = handler.indexOf('VisionIndexSync.deleteImagesSilently');
  const removeAt = handler.indexOf('reg.remove(id)');
  assert.ok(cleanupAt >= 0 && removeAt > cleanupAt,
    'index cleanup must happen while the vault is still resolvable');
});

test('vision failure listener and image tool callbacks are wired in Index.ets', () => {
  assert.ok(indexSource.includes('VisionIndexSync.setFailureListener'));
  for (const callback of ['onImageOcrRequest', 'onImageSuperResRequest', 'onEnhancedImageConfirm',
    'onEnhancedImageCancel', 'onOcrInsert']) {
    const occurrences = indexSource.split(callback).length - 1;
    assert.ok(occurrences >= 2, `${callback} must be wired on both preview panes`);
  }
});

test('web-viewer super resolution failure maps size rejection to a deterministic message', () => {
  const handler = sliceMethod(indexSource, '  private async handleImageSuperResRequest(',
    '\n  /**\n   * v2.15 15.3：确认保存增强结果');
  assert.ok(handler.includes('error instanceof VisionInputError'),
    'Web 查看器入口须识别 VisionInputError 本地门槛拒绝');
  assert.ok(handler.includes('CoreVisionLogic.superResFailureMessage(error as Object)'),
    '尺寸拒绝走统一文案映射（不含「重试」）');
  assert.ok(handler.includes("'增强失败，原图未变化，可重试'"),
    '系统 Kit 失败保留可重试提示');
});

const quickSwitcherSource = readSourceFile(new URL('../../entry/src/main/ets/components/QuickSwitcher.ets', import.meta.url));

test('quick switcher exposes an image mode scoped to the current vault', () => {
  assert.ok(quickSwitcherSource.includes('searchImages: (query: string) => Promise<VisionImageHit[]>'),
    'image search callback prop must exist');
  assert.ok(quickSwitcherSource.includes("this.searchMode === 'image' && this.searchScope === 'all'"),
    'all-vault scope must degrade to a hint for image search');
  assert.ok(quickSwitcherSource.includes('该图片未被任何笔记引用'));
  assert.ok(quickSwitcherSource.includes('scheduleImageSearch'));
  const scheduleGuard = quickSwitcherSource.indexOf('private scheduleAllVaultSearch(): void {');
  assert.ok(quickSwitcherSource.indexOf("this.searchMode === 'image'", scheduleGuard) >
    scheduleGuard && quickSwitcherSource.indexOf('imageRequestId++', scheduleGuard) > scheduleGuard,
    'image mode must not trigger the cross-vault scheduler');
});

const noteServiceSource = readSourceFile(new URL('../../entry/src/main/ets/model/NoteService.ets', import.meta.url));
const trashServiceSource = readSourceFile(new URL('../../entry/src/main/ets/model/TrashService.ets', import.meta.url));

test('note and trash services keep the image index in sync on delete, rename, move, trash and restore', () => {
  assert.ok(noteServiceSource.includes('VisionIndexSync.deleteImagesSilently'));
  assert.ok(noteServiceSource.includes('syncImageIndexRetarget'));
  assert.ok(trashServiceSource.includes('deindexExclusiveImagesOfTrashedNote'));
  assert.ok(trashServiceSource.includes('reindexExclusiveImagesOfRestoredNote'));
});
