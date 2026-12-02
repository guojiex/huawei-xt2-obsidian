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

const { NoteImageService } = loadModule('../../entry/src/main/ets/model/NoteImageService.ets',
  ['NoteImageService']);

test('extensionForPastedImage maps clipboard MIME types onto supported extensions', () => {
  assert.equal(NoteImageService.extensionForPastedImage('image/png', 'ignored.png'), 'png');
  assert.equal(NoteImageService.extensionForPastedImage('image/jpeg', 'photo.heic'), 'jpg');
  assert.equal(NoteImageService.extensionForPastedImage('image/webp', ''), 'webp');
  assert.equal(NoteImageService.extensionForPastedImage('image/gif', ''), 'gif');
  assert.equal(NoteImageService.extensionForPastedImage('image/svg+xml', ''), 'svg');
});

test('extensionForPastedImage falls back to the source file name and rejects unsupported types', () => {
  assert.equal(NoteImageService.extensionForPastedImage('image/x-icon', 'fav.ico'), '');
  assert.equal(NoteImageService.extensionForPastedImage('application/octet-stream', 'shot.webp'), 'webp');
  assert.equal(NoteImageService.extensionForPastedImage('application/octet-stream', 'shot.PNG'), 'png');
  assert.equal(NoteImageService.extensionForPastedImage('', 'noextension'), '');
  assert.equal(NoteImageService.extensionForPastedImage('image/heic', 'IMG_0001.heic'), '',
    'heic is outside the v1.3 support set and must be rejected');
});

test('importInMemoryImage lands the asset under attachments/ with a unique generated name', async () => {
  const written = [];
  const access = {
    exists: (p) => p === '10_写作/attachments',
    ensureDir: (p) => { throw new Error('directory already exists'); },
    stat: () => ({ isDir: true }),
    writeNewBinary: async (p, source) => {
      assert.equal(typeof source.byteLength, 'number');
      written.push(p);
    }
  };
  const registry = { accessFor: () => access };
  const imported = await NoteImageService.importInMemoryImage(registry, 'vault-1', '10_写作/笔记.md',
    new Uint8Array([1, 2, 3]), 'png', '截图.png');
  assert.equal(written.length, 1);
  assert.ok(written[0].startsWith('10_写作/attachments/image-'), written[0]);
  assert.ok(written[0].endsWith('.png'), written[0]);
  assert.ok(imported.assetPath === written[0]);
  assert.ok(imported.markdownReference.includes('attachments/'), imported.markdownReference);
});

test('importInMemoryImage rejects empty input and surfaces pre-existing path conflicts', async () => {
  const access = {
    exists: () => true,
    ensureDir: () => {},
    stat: () => ({ isDir: false })
  };
  const registry = { accessFor: () => access };
  await assert.rejects(() => NoteImageService.importInMemoryImage(registry, 'vault-1', 'a.md',
    new Uint8Array([1]), 'png', 'x.png'), /附件目录位置已被文件占用|图片数据为空/);
  await assert.rejects(() => NoteImageService.importInMemoryImage(registry, 'vault-1', '',
    new Uint8Array([1]), 'png', 'x.png'), /图片数据为空/);
  await assert.rejects(() => NoteImageService.importInMemoryImage(registry, 'vault-1', 'a.md',
    new Uint8Array(0), 'png', 'x.png'), /图片数据为空/);
});

const mdeditorSource = readSourceFile(new URL('../../web/mdeditor/src/index.ts', import.meta.url));
const mdpreviewSource = readSourceFile(new URL('../../web/mdpreview/src/index.ts', import.meta.url));
const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const formatDockSource = readSourceFile(new URL('../../entry/src/main/ets/components/FormatDockPanel.ets',
  import.meta.url));
const iconsSource = readSourceFile(new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url));
const editorWebSource = readSourceFile(new URL('../../entry/src/main/ets/components/EditorWebView.ets',
  import.meta.url));
const previewWebSource = readSourceFile(new URL('../../entry/src/main/ets/components/PreviewWebView.ets',
  import.meta.url));

test('mdeditor paste handler prioritizes clipboard images and keeps plain text untouched', () => {
  const handlerStart = mdeditorSource.indexOf('paste(event: ClipboardEvent): boolean {');
  const handler = mdeditorSource.slice(handlerStart,
    mdeditorSource.indexOf('return true', handlerStart));
  assert.ok(handler.includes('pickClipboardImage(event)'), 'paste handler must probe clipboardData for images');
  assert.ok(handler.includes('window.__arkts') && handler.includes("typeof arkts.postMessage !== 'function'"),
    'handler must bail out before preventDefault when the ArkTS bridge is unavailable');
  assert.ok(handler.includes('event.preventDefault()'), 'image hits must not fall through as text');
  assert.ok(handler.includes('postToArkts({') && handler.includes("name: 'pasteImage'"),
    'image hits must be reported through the bridge event channel');
  assert.ok(handler.includes('if (!isEditable)'), 'read-only panes must not paste');
  assert.ok(handler.includes('bytesToBase64'), 'image bytes travel as binary-safe base64');
  assert.ok(mdeditorSource.includes('function bytesToBase64('), 'binary-safe base64 helper must exist');
});

test('mdpreview paste branch proxies images to __arkts.onPasteImage with a bound receiver', () => {
  const start = mdpreviewSource.indexOf("contentElement.addEventListener('paste'");
  const branch = mdpreviewSource.slice(start, mdpreviewSource.indexOf('const tableCell', start));
  assert.ok(branch.includes('pickClipboardImage(event)'), 'image probe runs before table/TSV logic');
  assert.ok(branch.includes("typeof arkts.onPasteImage === 'function'"),
    'missing proxy must fall through to the existing text/TSV handlers');
  assert.ok(/arkts\.onPasteImage\(/.test(branch.replace(/typeof arkts\.onPasteImage/g, '')),
    'proxy must be invoked on the injected object (no detached receiver)');
  assert.ok(branch.includes('bytesToBase64'), 'image bytes travel as binary-safe base64');
  assert.ok(branch.includes("'')"), 'read failures must still notify ArkTS with empty dataB64');
  assert.ok(branch.indexOf('pendingTableSourceEdit !== null') <
    branch.indexOf('pickClipboardImage(event)'),
    'pending table edit short-circuit stays ahead of the image branch');
});

test('Index wires onPasteImage on both panes for both simple and professional modes', () => {
  const occurrences = indexSource.split('handlePastedImage').length - 1;
  assert.ok(occurrences >= 5,
    `expected 4 pane wirings + 1 definition, found ${occurrences - 1} wirings`);
  for (const pane of ["'left'", "'right'"]) {
    assert.ok(indexSource.includes(`handlePastedImage(${pane}, mime, fileName, dataB64)`),
      `pasted-image callback must be wired on the ${pane} pane`);
  }
  assert.ok(editorWebSource.includes('onPasteImage: (mime: string, fileName: string, dataB64: string)'),
    'EditorWebView must expose the onPasteImage prop');
  assert.ok(editorWebSource.includes("name === 'pasteImage'"),
    'EditorWebView must route the pasteImage bridge event');
  assert.ok(previewWebSource.includes('onPasteImage(mimeB64: string, fileNameB64: string, dataB64: string)'),
    'PreviewNativeProxy must expose onPasteImage to the injected object');
  assert.ok(previewWebSource.includes("'onPasteImage'"),
    'onPasteImage must be registered in the javaScriptProxy method list');
});

test('handlePastedImage follows the v1.3 pipeline: decode, gate, import, insert, index', () => {
  const handler = indexSource.slice(
    indexSource.indexOf('  private async handlePastedImage('),
    indexSource.indexOf('\n  /**\n   * v2.14 14.6：cameraPicker'));
  const order = [
    'NoteImageService.extensionForPastedImage',
    'new util.Base64Helper()',
    'NoteImageService.importInMemoryImage',
    'insertText(imported.markdownReference)',
    'VisionIndexSync.indexImageSilently'
  ].map(marker => handler.indexOf(marker));
  order.forEach((at, i) => {
    assert.ok(at >= 0, `missing step ${i} of the pasted-image flow`);
    if (i > 0) {
      assert.ok(at > order[i - 1], `step ${i} must run after step ${i - 1}`);
    }
  });
  for (const toast of ['请先打开一篇笔记', '编辑器尚未就绪，请稍后重试',
    '粘贴图片失败，可改用「插入图片」从相册插入', '暂不支持此图片格式', '笔记已切换，图片未插入']) {
    assert.ok(handler.includes(toast), `expected boundary toast: ${toast}`);
  }
  assert.ok(handler.includes('NoteImageService.removeImportedImage'),
    'note-switch after import must clean up the orphaned attachment');
  assert.ok(!handler.includes('hilog.'), 'image content and file names must never be logged');
});

test('takePhotoForCurrentNote uses cameraPicker with a sandbox saveUri and cleans up', () => {
  const handler = indexSource.slice(
    indexSource.indexOf('  private async takePhotoForCurrentNote('),
    indexSource.indexOf('\n  /** v2.15：取扩展名'));
  const order = [
    'fileIo.openSync(tempPath',
    'profile.saveUri = fileUri.getUriFromPath(tempPath)',
    'await cameraPicker.pick(',
    'result.resultCode !== 0',
    'fileIo.statSync(tempPath)',
    'NoteImageService.importInMemoryImage',
    'insertText(imported.markdownReference)'
  ].map(marker => handler.indexOf(marker));
  order.forEach((at, i) => {
    assert.ok(at >= 0, `missing camera step ${i}`);
    if (i > 0) {
      assert.ok(at > order[i - 1], `camera step ${i} must run after step ${i - 1}`);
    }
  });
  const busyAt = handler.indexOf('this.cameraPickerBusy = true');
  const catchAt = handler.indexOf('} catch (error) {');
  const finallyAt = handler.indexOf('} finally {', catchAt);
  assert.ok(handler.indexOf('this.cameraPickerBusy = false', finallyAt) > finallyAt,
    'busy flag must be released in finally');
  assert.ok(handler.indexOf('fileIo.unlinkSync(tempPath)', finallyAt) > finallyAt,
    'temp file must be removed in finally');
  assert.ok(handler.includes('this.cameraPickerBusy || this.imagePickerBusy || this.rightImagePickerBusy'),
    'camera entry must be mutually exclusive with album imports');
  assert.ok(handler.includes("[cameraPicker.PickerMediaType.PHOTO]"), 'only photo mode is offered');
  assert.ok(handler.includes('VisionIndexSync.indexImageSilently'),
    'camera insert must feed the vision index');
});

test('photo entry point lives next to the album entry with shared busy semantics', () => {
  assert.ok(iconsSource.includes("'camera': $r('sys.symbol.camera')"),
    'camera icon must map to the verified sys.symbol.camera resource');
  assert.ok(formatDockSource.includes('CameraFormatAction(pane)'),
    'format dock must render the camera action beside the album action');
  assert.ok(formatDockSource.indexOf('this.ImageFormatAction(pane)') <
    formatDockSource.indexOf('this.CameraFormatAction(pane)'),
    'camera action sits right after the album action');
  assert.ok(formatDockSource.includes('takePhotoForCurrentNote: (pane: string) => void'),
    'format dock takes a takePhotoForCurrentNote callback');
  assert.ok(formatDockSource.includes('isCameraBusy: (pane: string) => boolean'),
    'format dock takes an isCameraBusy callback');
  assert.ok(formatDockSource.includes('.enabled(this.isPaneEditable(pane) && !this.isCameraBusy(pane))'),
    'camera action follows the same editable/busy disable rule as the album action');
  assert.ok(indexSource.includes('isCameraBusy: (pane: string): boolean => this.isCameraBusy(pane)'),
    'Index wires isCameraBusy into the format dock host');
  assert.ok(indexSource.includes('takePhotoForCurrentNote: (pane: string): void => { void this.takePhotoForCurrentNote(pane); }'),
    'Index wires takePhotoForCurrentNote into the format dock host');
});

test('camera picker stays permission-free: module.json5 gains no new permissions', () => {
  const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));
  const names = [...moduleJson.matchAll(/"name":\s*"(ohos\.permission\.[A-Z_]+)"/g)].map(m => m[1]);
  assert.deepEqual(names.sort(),
    ['ohos.permission.FILE_ACCESS_PERSIST', 'ohos.permission.INTERNET'],
    'cameraPicker and clipboard paste must not introduce new permissions');
});

test('rebuilt bundles ship the paste bridge to rawfile', () => {
  const editorBundle = readSourceFile(
    new URL('../../entry/src/main/resources/rawfile/mdeditor/index.html', import.meta.url));
  const previewBundle = readSourceFile(
    new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url));
  assert.ok(editorBundle.includes('pasteImage'), 'mdeditor rawfile bundle must contain the bridge event');
  assert.ok(previewBundle.includes('onPasteImage'), 'mdpreview rawfile bundle must contain the proxy call');
});

test('prototype demo keeps text/TSV paste behavior and adds the camera entry', () => {
  const prototype = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
  assert.ok(prototype.includes('id="takePhoto"'), 'camera demo button must exist next to #insertImage');
  assert.ok(prototype.indexOf('id="insertImage"') < prototype.indexOf('id="takePhoto"'),
    'camera demo button sits after the album button');
  assert.ok(prototype.includes("$('takePhoto').onclick="),
    'camera demo button must insert a sample reference on click');
  assert.ok(prototype.includes('pastedImageFromClipboard'),
    'editor paste demo must probe the native clipboard for images');
  assert.ok(prototype.includes("for(const el of[$('editor'),$('rightEditor')])el.addEventListener('paste'"),
    'paste demo covers both source editors');
  assert.ok(prototype.includes('parseTsv(') && prototype.includes('tableMarkdown(rows)'),
    'TSV-to-table paste handling must stay in place');
  assert.ok(prototype.includes("event.clipboardData.getData('text/plain')"),
    'plain-text paste handling must stay in place');
});
