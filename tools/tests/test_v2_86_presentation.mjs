import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const logicSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/PresentationLogic.ets', import.meta.url));
const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const paneMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));
const workspaceMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const exitDialogSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PresentationExitDialog.ets', import.meta.url));
const immersiveOverlaySource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceImmersiveOverlay.ets', import.meta.url));
const presentationOverlaySource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePresentationOverlay.ets', import.meta.url));
const shortcutsSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/KeyboardShortcuts.ets', import.meta.url));
const previewWebViewSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PreviewWebView.ets', import.meta.url));
const webIndexSource = readSourceFile(new URL('../../web/mdpreview/src/index.ts', import.meta.url));
const webBuildSource = readSourceFile(new URL('../../web/mdpreview/build.mjs', import.meta.url));
const prototypeSource = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

const code = transformSync(logicSource, { loader: 'ts', format: 'cjs' }).code;
const moduleObj = { exports: {} };
vm.runInContext(code, vm.createContext({ module: moduleObj, exports: moduleObj.exports }));
const { PresentationLogic } = moduleObj.exports;

test('86.4 快捷键纯逻辑：F5 进入、Esc 退出、方向族 / PageUp / PageDown / 空格 / Home / End；缩放键放行', () => {
  assert.equal(PresentationLogic.keyAction(2094), 'enter');
  assert.equal(PresentationLogic.keyAction(2070), 'exit');
  assert.equal(PresentationLogic.keyAction(2069), 'next');
  assert.equal(PresentationLogic.keyAction(2015), 'next');
  assert.equal(PresentationLogic.keyAction(2013), 'next');
  assert.equal(PresentationLogic.keyAction(2050, false), 'next');
  assert.equal(PresentationLogic.keyAction(2050, true), 'prev');
  assert.equal(PresentationLogic.keyAction(2068), 'prev');
  assert.equal(PresentationLogic.keyAction(2014), 'prev');
  assert.equal(PresentationLogic.keyAction(2012), 'prev');
  assert.equal(PresentationLogic.keyAction(2081), 'first');
  assert.equal(PresentationLogic.keyAction(2082), 'last');
  assert.equal(PresentationLogic.keyAction(2056, false, true), 'zoom-in');
  assert.equal(PresentationLogic.keyAction(2057, false, true), 'zoom-out');
  assert.equal(PresentationLogic.keyAction(7, false, true), 'zoom-reset');
  assert.equal(PresentationLogic.keyAction(2015), 'next');
});

test('86.3 拦截表与缩放：演示中只放行缩放键；起始字号 max(当前,150) 且 50–200 夹取', () => {
  for (const action of ['new-note', 'quick-switch', 'toggle-reference', 'toggle-sidebar',
    'focus-left', 'focus-right', 'open-settings', 'toggle-editing', 'immersive', 'shortcuts']) {
    assert.equal(PresentationLogic.shouldBlockShortcut(action, true), true, action + ' 演示中必须拦截');
  }
  assert.equal(PresentationLogic.shouldBlockShortcut('zoom-in', true), false);
  assert.equal(PresentationLogic.shouldBlockShortcut('zoom-out', true), false);
  assert.equal(PresentationLogic.shouldBlockShortcut('zoom-reset', true), false);
  assert.equal(PresentationLogic.shouldBlockShortcut('new-note', false), false);
  for (const target of ['nav-dock-drag', 'split-handle-drag', 'appbar-more-menu', 'pane-more-menu',
    'global-shortcuts', 'wiki-link', 'vault-link', 'external-link', 'image-viewer', 'task-checkbox',
    'props-entry', 'callout-title', 'math-entry', 'text-selection', 'selection-menu']) {
    assert.equal(PresentationLogic.blocksTarget(target), true, target + ' 必须列入拦截清单');
  }
  assert.equal(PresentationLogic.startZoomPercent(100), 150);
  assert.equal(PresentationLogic.startZoomPercent(175), 175);
  assert.equal(PresentationLogic.startZoomPercent(250), 200);
  assert.equal(PresentationLogic.stepZoom(150, 25), 175);
  assert.equal(PresentationLogic.stepZoom(200, 25), 200);
  assert.equal(PresentationLogic.stepZoom(50, -25), 50);
  assert.equal(PresentationLogic.pageLabel(2, 8), '3 / 8');
  assert.equal(PresentationLogic.clampPageIndex(9, 3), 2);
});

test('86.1 入口与键盘：两处菜单「沉浸阅读」之后有「演示」，沉浸工具与 F5 可达', () => {
  const paneImmersive = paneMenuSource.indexOf("'沉浸阅读'");
  const panePresent = paneMenuSource.indexOf("'演示'");
  assert.ok(paneImmersive >= 0 && panePresent > paneImmersive);
  const wsImmersive = workspaceMenuSource.indexOf("'沉浸阅读'");
  const wsPresent = workspaceMenuSource.indexOf("'演示'");
  assert.ok(wsImmersive >= 0 && wsPresent > wsImmersive);
  assert.match(indexSource, /onEnterPresentation: \(\): void => \{ this\.enterPresentation\(pane\); \},/);
  assert.match(indexSource, /onEnterPresentation: \(\): void => \{ this\.enterPresentation\(this\.activeNotePane\(\)\); \},/);
  assert.match(immersiveOverlaySource, /id\('immersive-presentation-button'\)/);
  assert.match(indexSource, /PresentationLogic\.KEY_F5/);
  assert.match(shortcutsSource, /action: '演示', combo: 'F5'/);
  assert.match(shortcutsSource, /演示中翻页 \/ 结束/);
  // 设计稿先行：原型演示覆盖层 + 可复现 URL 参数 + 设计说明。
  assert.match(prototypeSource, /id="presentationOverlay"/);
  assert.match(prototypeSource, /presentation-toolbar/);
  assert.match(prototypeSource, /presentation-confirm/);
  assert.match(prototypeSource, /params\.get\('present'\)==='1'/);
  const designDoc = readSourceFile(new URL('../../docs/prototype/v2/沉浸阅读设计.md', import.meta.url));
  assert.match(designDoc, /v2\.86 演示状态设计稿/);
});

test('86.2/86.3 原生演示状态、退出确认与集中拦截', () => {
  assert.match(indexSource, /@State presentationPane: string = '';/);
  assert.match(indexSource, /private isPresentationActive\(\): boolean/);
  assert.match(indexSource, /enterPresentation\(rawPane: string\): void/);
  assert.match(indexSource, /requestPresentationExit\(\): void/);
  assert.match(indexSource, /private exitPresentation\(\): void/);
  assert.match(indexSource, /private handlePresentationState\(pane: string, payload: string\): void/);
  // 返回键 / Esc / 结束演示都先确认，确认交由 PresentationExitDialog（默认焦点继续演示）。
  const backStart = indexSource.indexOf('onBackPress(): boolean {');
  const backEnd = indexSource.indexOf('\n  /** Ctrl+Shift+Enter', backStart);
  const backBody = indexSource.slice(backStart, backEnd);
  assert.ok(backBody.indexOf('isPresentationActive()') < backBody.indexOf('requestCloseCapture'),
    '演示返回确认必须排在消费链最前');
  assert.match(backBody, /this\.requestPresentationExit\(\);\s*return true;/);
  assert.match(exitDialogSource, /Text\('结束演示？'\)/);
  assert.match(exitDialogSource, /Text\('继续演示'\)/);
  assert.match(exitDialogSource, /Text\('结束演示'\)/);
  assert.match(exitDialogSource, /\.defaultFocus\(true\)/);
  assert.match(exitDialogSource, /id\('presentation-continue'\)/);
  // 集中拦截：全局快捷键 / 拖拽把手 / 菜单在演示中失效。
  assert.match(indexSource, /PresentationLogic\.shouldBlockShortcut\(action, true\)/);
  assert.match(indexSource, /this\.isPresentationActive\(\) \? Visibility\.None : Visibility\.Visible/);
  assert.match(indexSource, /this\.immersivePane\.length > 0 && !this\.isPresentationActive\(\)/);
  // 浮层只含结束演示 / 页码 / A− / A+ / 浅深色；不含编辑 / 字数 / 时长。
  const overlay = presentationOverlaySource;
  for (const phrase of ["Text('结束演示')", "Text('A−')", "Text('A+')", 'presentation-page-indicator',
    'presentation-theme-button']) {
    assert.ok(overlay.includes(phrase), '演示浮层缺 ' + phrase);
  }
  assert.doesNotMatch(overlay, /沉浸WordCount|immersiveReadingMinutes|Text\('编辑'\)|字数/);
  // 无 H2 提示与页码格式。
  assert.match(presentationOverlaySource, /这篇笔记没有二级标题，整篇作为一页显示；用『## 标题』即可分页/);
  assert.match(presentationOverlaySource, /PresentationLogic\.pageLabel\(/);
  assert.match(indexSource, /PresentationLogic\.NO_HEADING_HINT_MS/);
  // 不改文件：演示状态只在内存与 Web 呈现。
  const enterStart = indexSource.indexOf('enterPresentation(rawPane: string): void {');
  const enterEnd = indexSource.indexOf('requestPresentationExit(): void {', enterStart);
  const enterBody = indexSource.slice(enterStart, enterEnd);
  assert.doesNotMatch(enterBody, /writeFile|saveNote|createNote|preferences|NoteService\.save/);
});

test('86.2 Web 演示：纯分页接入、只读点击拦截、翻页 / 滚动 / 滑动与状态回报，构建产物已重打包', () => {
  assert.match(webIndexSource, /computePresentationPages/);
  assert.match(webIndexSource, /setPresentationMode\(active: boolean\): void/);
  assert.match(webIndexSource, /presentationCommand\(action: string\): void/);
  assert.match(webIndexSource, /if \(presentationMode\) return/);
  assert.match(webIndexSource, /onPresentationState\(JSON\.stringify/);
  assert.match(webIndexSource, /presentation-hidden/);
  assert.match(webIndexSource, /presentation-scrollable/);
  assert.match(webIndexSource, /touchstart/);
  assert.match(webIndexSource, /touchend/);
  assert.match(webIndexSource, /contextmenu/);
  assert.match(webBuildSource, /#content\.presentation-mode/);
  assert.match(webBuildSource, /presentation-hidden/);
  assert.match(webBuildSource, /mask-image/);
  assert.match(previewWebViewSource, /setPresentationMode\(active: boolean\): void/);
  assert.match(previewWebViewSource, /presentationCommand\(action: string\): void/);
  assert.match(previewWebViewSource, /onPresentationState/);
  assert.match(previewWebViewSource, /registerJavaScriptProxy/);
  // 产物与源码同批提交（rawfile 必须存在当前演示标记）。
  const raw = readSourceFile(new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url));
  assert.ok(raw.includes('presentation-mode'));
});

test('86.6 无新权限 / 无内容日志 / 演示不持久化', () => {
  const permissions = [...moduleJson.matchAll(/"name":\s*"(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(permissions.sort(), ['ohos.permission.FILE_ACCESS_PERSIST', 'ohos.permission.INTERNET']);
  const stateBlock = indexSource.slice(indexSource.indexOf('@State presentationPane:'), indexSource.indexOf('@State leftPaneWidthVp:'));
  assert.doesNotMatch(stateBlock, /AppStorage|Preference|Store|persist/i);
  assert.doesNotMatch(exitDialogSource, /hilog|hiAppEvent|console\./);
  assert.doesNotMatch(indexSource.slice(indexSource.indexOf('private handlePresentationState'),
    indexSource.indexOf('private pulsePresentationBoundary')), /hilog|hiAppEvent|console\.|noteDisplayName/);
});
