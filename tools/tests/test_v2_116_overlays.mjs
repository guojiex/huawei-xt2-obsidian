import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const immersive = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceImmersiveOverlay.ets', import.meta.url));
const presentation = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePresentationOverlay.ets', import.meta.url));
const prototype = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('116.1 沉浸浮层组件：只收 @Prop 与回调、零 @State、不依赖 Index 业务方法', () => {
  assert.match(immersive, /export struct WorkspaceImmersiveOverlay \{/);
  for (const prop of ['title: string', 'wordCount: number', 'readingMinutes: number',
    'chromeVisible: boolean', 'hintVisible: boolean', 'progressPercent: number',
    'statusBarClearance: number', 'navClearance: number']) {
    assert.match(immersive, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const cb of ['onExit', 'onEdit', 'onEnterPresentation', 'onZoomOut', 'onZoomIn',
    'onToggleTheme', 'onKeepChrome', 'onResumeChromeTimer', 'onArmChromeTimer']) {
    assert.match(immersive, new RegExp(cb + ': \\(\\) => void ='), '缺回调 ' + cb);
  }
  assert.ok(!/@State\b/.test(immersive), '沉浸浮层不得持有 @State');
  assert.ok(!/this\.(exitImmersive|enterPresentation|stepImmersive|toggleImmersive|keepImmersive|resumeImmersive|armImmersive|immersiveWordCount|immersiveReadingMinutes|paneFilePath|statusBarClearanceVp|navClearanceVp)\b/.test(immersive),
    '沉浸浮层不得直接调用 Index 业务方法');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(immersive),
    '沉浸浮层不得引入服务 / 日志 / 存储');
  assert.ok(!/from ['"]@kit\./.test(immersive), '沉浸浮层只依赖 common 与 model 纯逻辑');
});

test('116.1 演示浮层组件：只收 @Prop 与回调、零 @State、只复用 PresentationLogic 纯逻辑', () => {
  assert.match(presentation, /export struct WorkspacePresentationOverlay \{/);
  for (const prop of ['chromeVisible: boolean', 'pageIndex: number', 'pageCount: number',
    'effectiveTheme: string', 'boundaryPulse: string', 'hintVisible: boolean',
    'statusBarClearance: number']) {
    assert.match(presentation, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const cb of ['onRequestExit', 'onZoomOut', 'onZoomIn', 'onToggleTheme']) {
    assert.match(presentation, new RegExp(cb + ': \\(\\) => void ='), '缺回调 ' + cb);
  }
  assert.ok(!/@State\b/.test(presentation), '演示浮层不得持有 @State');
  assert.ok(!/this\.(requestPresentationExit|stepPresentationZoom|togglePresentationTheme|presentationEffectiveTheme|statusBarClearanceVp)\b/.test(presentation),
    '演示浮层不得直接调用 Index 业务方法');
  assert.match(presentation, /import \{ PresentationLogic \} from '\.\.\/model\/PresentationLogic';/);
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(presentation),
    '演示浮层不得引入服务 / 日志 / 存储');
});

test('116.2 Index 只留薄适配 Builder：原展示树删除、状态与回调单源接线保留', () => {
  assert.match(index, /import \{ WorkspaceImmersiveOverlay \} from '\.\.\/components\/WorkspaceImmersiveOverlay';/);
  assert.match(index, /import \{ WorkspacePresentationOverlay \} from '\.\.\/components\/WorkspacePresentationOverlay';/);
  const immersiveIdx = index.indexOf('  ImmersiveReadingOverlay() {');
  const presentationIdx = index.indexOf('  PresentationOverlay() {');
  assert.ok(immersiveIdx > 0 && presentationIdx > immersiveIdx);
  const immersiveAdapter = index.slice(immersiveIdx, presentationIdx);
  const presentationAdapter = index.slice(presentationIdx, index.indexOf('  @Builder\n  NoteBody()', presentationIdx));
  assert.match(immersiveAdapter, /WorkspaceImmersiveOverlay\(\{/);
  for (const wiring of [
    'title: noteDisplayNameOfPath(this.paneFilePath(this.immersivePane)),',
    'wordCount: this.immersiveWordCount(),',
    'readingMinutes: this.immersiveReadingMinutes(),',
    'chromeVisible: this.immersiveChromeVisible,',
    'hintVisible: this.immersiveHintVisible,',
    'progressPercent: this.immersiveProgressPercent,',
    'statusBarClearance: this.statusBarClearanceVp(),',
    'navClearance: this.navClearanceVp(),',
    'onExit: (): void => { this.exitImmersiveReading(false); },',
    'onEdit: (): void => { this.exitImmersiveReading(true); },',
    'onEnterPresentation: (): void => { this.enterPresentation(this.immersivePane); },',
    'onZoomOut: (): void => { this.stepImmersiveZoom(-ImmersiveReading.zoomStep); },',
    'onZoomIn: (): void => { this.stepImmersiveZoom(ImmersiveReading.zoomStep); },',
    'onToggleTheme: (): void => { this.toggleImmersiveTheme(); },',
    'onKeepChrome: (): void => { this.keepImmersiveChrome(); },',
    'onResumeChromeTimer: (): void => { this.resumeImmersiveChromeTimer(); },',
    'onArmChromeTimer: (): void => { this.armImmersiveChromeTimer(); }'
  ]) {
    assert.ok(immersiveAdapter.includes(wiring), '沉浸适配层缺接线: ' + wiring);
  }
  assert.match(presentationAdapter, /WorkspacePresentationOverlay\(\{/);
  for (const wiring of [
    'chromeVisible: this.presentationChromeVisible,',
    'pageIndex: this.presentationPageIndex,',
    'pageCount: this.presentationPageCount,',
    'effectiveTheme: this.presentationEffectiveTheme(),',
    'boundaryPulse: this.presentationBoundaryPulse,',
    'hintVisible: this.presentationHintVisible,',
    'statusBarClearance: this.statusBarClearanceVp(),',
    'onRequestExit: (): void => { this.requestPresentationExit(); },',
    'onZoomOut: (): void => { this.stepPresentationZoom(-PresentationLogic.ZOOM_STEP); },',
    'onZoomIn: (): void => { this.stepPresentationZoom(PresentationLogic.ZOOM_STEP); },',
    'onToggleTheme: (): void => { this.togglePresentationTheme(); }'
  ]) {
    assert.ok(presentationAdapter.includes(wiring), '演示适配层缺接线: ' + wiring);
  }
  // 原展示树 / 私有图标 Builder 不再留在 Index。
  for (const gone of ['ImmersiveIconButton(', 'ImmersiveZoomButton(', "Text('轻点屏幕显示工具 · Esc 退出')",
    '这篇笔记没有二级标题', "id('immersive-presentation-button')", "id('presentation-page-indicator')"]) {
    assert.ok(!index.includes(gone), 'Index 仍残留旧浮层内容: ' + gone);
  }
  assert.match(index, /if \(this\.immersivePane\.length > 0 && !this\.isPresentationActive\(\)\) \{\s*this\.ImmersiveReadingOverlay\(\)\s*\}/);
  assert.match(index, /if \(this\.isPresentationActive\(\)\) \{\s*this\.PresentationOverlay\(\)\s*\}/);
});

test('116.3 视觉与交互契约原样保留：文案 / id / a11y / 按钮行为不变', () => {
  for (const phrase of ["Text('演示')", "Text('编辑')", "id('immersive-presentation-button')",
    '进入演示', '退出沉浸并进入编辑', '轻点屏幕显示工具 · Esc 退出',
    "ImmersiveIconButton('back', '退出沉浸阅读'", "ImmersiveZoomButton('A−', '缩小字号'",
    "ImmersiveZoomButton('A+', '放大字号'", "ImmersiveIconButton('theme', '切换浅色或深色'",
    'TouchType.Down', 'TouchType.Up', 'TouchType.Cancel']) {
    assert.ok(immersive.includes(phrase), '沉浸浮层缺 ' + phrase);
  }
  for (const phrase of ["Text('结束演示')", "Text('A−')", "Text('A+')", 'presentation-end-button',
    'presentation-zoom-out', 'presentation-zoom-in', 'presentation-theme-button',
    'presentation-page-indicator', '缩小演示字号', '放大演示字号', '切换演示浅色或深色',
    '结束演示', '这篇笔记没有二级标题，整篇作为一页显示；用『## 标题』即可分页',
    "this.effectiveTheme === 'dark' ? '深色' : '浅色'"]) {
    assert.ok(presentation.includes(phrase), '演示浮层缺 ' + phrase);
  }
  // 演示浮层仅结束 / 页码 / 缩放 / 主题，仍不含编辑 / 字数 / 时长。
  assert.ok(!/沉浸WordCount|immersiveReadingMinutes|Text\('编辑'\)|字数/.test(presentation));
  // 原型与本版范围不变：不新增权限 / 依赖 / 埋点，不改原型。
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
  assert.match(prototype, /id="presentationOverlay"/);
  assert.ok(!/@kit\./.test(immersive) && !/@kit\./.test(presentation), '新组件不引入系统 kit 依赖');
});
