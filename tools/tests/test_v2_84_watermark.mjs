import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';
import { basePreferenceStoreSource, hilogStub } from './lib/preference_base.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const logicSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ShareWatermarkLogic.ets', import.meta.url));
const storeSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ShareImagePreferenceStore.ets', import.meta.url));
const panelSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/ShareFlowPanel.ets', import.meta.url));
const imageDialogSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/ShareImagePreviewDialog.ets', import.meta.url));
const pdfDialogSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/SharePdfPreviewDialog.ets', import.meta.url));
const previewWebViewSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PreviewWebView.ets', import.meta.url));

function loadLogic() {
  const code = transformSync(logicSource, { loader: 'ts', format: 'cjs' }).code;
  const moduleObj = { exports: {} };
  vm.runInContext(code, vm.createContext({ module: moduleObj, exports: moduleObj.exports }));
  return moduleObj.exports.ShareWatermarkLogic;
}

const ShareWatermarkLogic = loadLogic();

function createStore(initial = {}) {
  const persisted = { ...initial };
  const calls = [];
  const preferences = {
    getPreferencesSync(context, config) {
      calls.push(['open', config.name]);
      return {
        getSync(key, fallback) {
          calls.push(['get', key, fallback]);
          return Object.prototype.hasOwnProperty.call(persisted, key) ? persisted[key] : fallback;
        },
        putSync(key, value) {
          calls.push(['put', key, value]);
          persisted[key] = value;
        },
        flushSync() {
          calls.push(['flush']);
        }
      };
    }
  };
  const storeClassSource = storeSource.slice(storeSource.indexOf('export class ShareImagePreferenceStore'))
    .replace('export class ShareImagePreferenceStore extends BasePreferenceStore {',
      'class ShareImagePreferenceStore extends BasePreferenceStore {');
  const code = transformSync(
    `${logicSource.replace(/^export /gm, '')}\n${basePreferenceStoreSource}\n${storeClassSource}\n` +
    'module.exports = ShareImagePreferenceStore;', { loader: 'ts', format: 'cjs' }).code;
  const moduleObj = { exports: {} };
  vm.runInContext(code, vm.createContext({
    module: moduleObj,
    exports: moduleObj.exports,
    preferences,
    console: { warn() {} },
    hilog: hilogStub
  }));
  return { store: new moduleObj.exports({ filesDir: '/test/files' }), persisted, calls };
}

test('v2.84 signature normalization: trim, newline/tab replacement, control stripping, 20 code points', () => {
  assert.equal(ShareWatermarkLogic.normalizeSignature('  小林  '), '小林');
  assert.equal(ShareWatermarkLogic.normalizeSignature('   '), '');
  assert.equal(ShareWatermarkLogic.normalizeSignature('小\n林\t星'), '小 林 星');
  assert.equal(ShareWatermarkLogic.normalizeSignature('a\u0000\u0007b'), 'ab');
  assert.equal(ShareWatermarkLogic.normalizeSignature('一二三四五六七八九十一二三四五六七八九十甲'), '一二三四五六七八九十一二三四五六七八九十');
  assert.equal(ShareWatermarkLogic.codePointLength('一二三四五六七八九十一二三四五六七八九十'), 20);
  // 代理对边界：emoji 按 1 个码点计，21 个 emoji 截断后不留半个代理对
  const emoji20 = '😀'.repeat(20);
  assert.equal(ShareWatermarkLogic.codePointLength(emoji20), 20);
  const emoji21 = ShareWatermarkLogic.normalizeSignature('😀'.repeat(21));
  assert.equal(emoji21, emoji20);
  assert.equal(emoji21.length, 40);
});

test('v2.84 input clamp reports limit without trimming trailing spaces', () => {
  assert.equal(ShareWatermarkLogic.isSignatureInputLimited('小林'), false);
  assert.equal(ShareWatermarkLogic.isSignatureInputLimited('小林 '), false);
  assert.equal(ShareWatermarkLogic.isSignatureInputLimited('甲'.repeat(21)), true);
  assert.equal(ShareWatermarkLogic.clampSignatureInput('甲'.repeat(21)), '甲'.repeat(20));
  assert.equal(ShareWatermarkLogic.clampSignatureInput('小林\n星'), '小林 星');
  assert.equal(ShareWatermarkLogic.clampSignatureInput('小林 '), '小林 ');
});

test('v2.84 footer text: three states with brand always kept when enabled', () => {
  assert.equal(ShareWatermarkLogic.footerText(false, '小林'), '');
  assert.equal(ShareWatermarkLogic.footerText(false, ''), '');
  assert.equal(ShareWatermarkLogic.footerText(true, ''), '曜石笔记');
  assert.equal(ShareWatermarkLogic.footerText(true, '   '), '曜石笔记');
  assert.equal(ShareWatermarkLogic.footerText(true, '小林'), '小林 · 曜石笔记');
  assert.equal(ShareWatermarkLogic.footerText(true, ' 小林 '), '小林 · 曜石笔记');
});

test('v2.84 stored preference validation falls back to defaults', () => {
  assert.equal(ShareWatermarkLogic.parseWatermarkEnabled('true'), true);
  assert.equal(ShareWatermarkLogic.parseWatermarkEnabled('false'), false);
  assert.equal(ShareWatermarkLogic.parseWatermarkEnabled('garbage'), true);
  assert.equal(ShareWatermarkLogic.parseWatermarkEnabled(''), true);
  assert.equal(ShareWatermarkLogic.isStoredSignatureValid(''), true);
  assert.equal(ShareWatermarkLogic.isStoredSignatureValid('小林'), true);
  assert.equal(ShareWatermarkLogic.isStoredSignatureValid(' 小林'), false);
  assert.equal(ShareWatermarkLogic.isStoredSignatureValid('甲'.repeat(21)), false);
  assert.equal(ShareWatermarkLogic.isStoredSignatureValid('小\n林'), false);
});

test('v2.84 watermark height estimate follows state and wrapped signature lines', () => {
  const base = ShareWatermarkLogic.BASE_HEIGHT_VP;
  assert.equal(ShareWatermarkLogic.estimateWatermarkHeightVp(false, '小林', 360), 0);
  assert.equal(ShareWatermarkLogic.estimateWatermarkHeightVp(true, '', 360), base);
  const longSignature = '一二三四五六七八九十一二三四五六七八九十';
  const twoLines = ShareWatermarkLogic.estimateWatermarkHeightVp(true, longSignature, 300);
  assert.equal(twoLines, base + ShareWatermarkLogic.LINE_HEIGHT_VP);
  const wideOneLine = ShareWatermarkLogic.estimateWatermarkHeightVp(true, longSignature, 720);
  assert.equal(wideOneLine, base);
});

test('v2.84 ShareImagePreferenceStore reads and persists watermark switch and signature', () => {
  const defaults = createStore();
  assert.equal(defaults.store.loadWatermarkEnabled(), true);
  assert.equal(defaults.store.loadWatermarkSignature(), '');

  const saved = createStore();
  assert.equal(saved.store.saveWatermarkEnabled(false), true);
  assert.equal(saved.store.saveWatermarkSignature(' 小林 '), true);
  assert.equal(saved.persisted.watermark_enabled, 'false');
  assert.equal(saved.persisted.watermark_signature, '小林');
  const reopened = createStore(saved.persisted);
  assert.equal(reopened.store.loadWatermarkEnabled(), false);
  assert.equal(reopened.store.loadWatermarkSignature(), '小林');

  const invalid = createStore({
    watermark_enabled: 'not-a-bool',
    watermark_signature: '甲'.repeat(21)
  });
  assert.equal(invalid.store.loadWatermarkEnabled(), true);
  assert.equal(invalid.store.loadWatermarkSignature(), '');
});

test('v2.84 native wiring: shared watermark state reaches both long-image and PDF capture', () => {
  assert.match(panelSource, /loadWatermarkEnabled\(\)/);
  assert.match(panelSource, /loadWatermarkSignature\(\)/);
  assert.match(panelSource, /saveWatermarkEnabled/);
  assert.match(panelSource, /saveWatermarkSignature/);
  const imageBody = panelSource.slice(panelSource.indexOf('private async prepareNoteImageShare'),
    panelSource.indexOf('private async prepareNotePdfShare'));
  assert.match(imageBody, /bridge\.appendShareWatermark\(\s*this\.shareWatermarkEnabled,\s*this\.shareWatermarkSignature\)/);
  assert.match(panelSource, /bridge\.appendShareWatermark\(watermarkEnabled, watermarkSignature\)/);
  assert.match(panelSource, /exceedsLongImageLimit\(noteMarkdown, captureWidthVp,\s*this\.shareWatermarkEnabled, this\.shareWatermarkSignature\)/);
  assert.match(panelSource, /detail: '整篇笔记生成一张图片。'/);
  assert.doesNotMatch(panelSource, /整篇笔记合成一张带水印的图片/);
  // PDF 预览弹窗重新生成后替换会话并保存同一份偏好
  assert.match(panelSource, /private async generateNotePdf\(vaultId: string, notePath: string, itemName: string,\s*watermarkEnabled: boolean, watermarkSignature: string\): Promise<SharePdfGenerated>/);
  assert.match(panelSource, /onGenerate: async \(enabled: boolean, signature: string\): Promise<SharePdfPreviewResult>/);
  assert.match(panelSource, /this\.sharePdfPreviewFlow\.cleanup\(\);/);
});

test('v2.84 PreviewWebView bridge encodes settings as JSON before runJavaScript', () => {
  assert.match(previewWebViewSource, /appendShareWatermark\(id: number, settingsJson: string\): void/);
  assert.match(previewWebViewSource, /window\.__mdpreview\.appendShareWatermark\(\$\{id\},\$\{JSON\.stringify\(settingsJson\)\}\)/);
  assert.match(previewWebViewSource, /appendShareWatermark\(enabled: boolean, signature: string\): Promise<PreviewCaptureResult>/);
  assert.match(previewWebViewSource, /',"signature":' \+ JSON\.stringify\(signature\)/);
});

test('v2.84 dialogs expose watermark group, 20-char hint, shared note and PDF spec label', () => {
  for (const dialog of [imageDialogSource, pdfDialogSource]) {
    assert.match(dialog, /Text\('水印'\)/);
    assert.match(dialog, /toggle|Toggle\(/);
    assert.match(dialog, /placeholder: '署名（可选）'/);
    assert.match(dialog, /最多 20 个字/);
    assert.match(dialog, /长图与 PDF 共用/);
    assert.match(dialog, /ShareWatermarkLogic\.clampSignatureInput/);
  }
  assert.match(imageDialogSource, /this\.WatermarkGroup\(\)/);
  assert.match(pdfDialogSource, /this\.WatermarkGroup\(\)/);
  assert.match(pdfDialogSource, /this\.SpecChip\(this\.watermarkSpecLabel\(\)\)/);
  assert.match(pdfDialogSource, /'末页水印：' \+ ShareWatermarkLogic\.footerText/);
  // 生成期间禁用主按钮
  assert.match(pdfDialogSource, /makeBinding<boolean>\(\(\) => !this\.sharing && !this\.preparing\)/);
  assert.match(imageDialogSource, /makeBinding<boolean>\(\(\) => !this\.sharing && !this\.preparing\)/);
});

test('v2.84 signature never reaches logs, toasts or events', () => {
  const logic = readSourceFile(
    new URL('../../entry/src/main/ets/model/ShareWatermarkLogic.ets', import.meta.url));
  assert.doesNotMatch(logic, /hilog|hiAppEvent|console\./);
  const toastLines = panelSource.split('\n').filter((line) => line.includes('showToast'));
  for (const line of toastLines) {
    assert.doesNotMatch(line, /signature|Signature/);
  }
  assert.doesNotMatch(previewWebViewSource, /hilog[^\n]*signature/i);
});
