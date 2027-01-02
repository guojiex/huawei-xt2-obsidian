import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const editorPane = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceEditorPane.ets', import.meta.url));
const previewPane = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePreviewPane.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('122.1 左栏编辑 / 预览面板组件：只收 @Prop / 回调 / BuilderParam、零 @State、不调用 Index 业务成员', () => {
  assert.match(editorPane, /export struct WorkspaceEditorPane \{/);
  for (const prop of ['showHingeWarning: boolean', 'experienceMode: string', 'smMode: string',
    'currentFilePath: string', 'immersivePane: string', 'workspaceWebsMounted: boolean',
    'showLineNumbers: boolean']) {
    assert.match(editorPane, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const bp of ['paneHead', 'paneTitle', 'profFormatDock', 'emptyPane']) {
    assert.match(editorPane, new RegExp('@BuilderParam ' + bp + ': \\(\\) => void = this\\.EmptyBuilder;'),
      '缺 @BuilderParam ' + bp);
  }
  for (const cb of ['onSaveShortcut', 'onReadAsset', 'onChange', 'onScrollPositionChange',
    'onSourceScrollChange', 'onCompositionChange', 'onCodeBlockStateChange', 'onLinkCompletion',
    'onPasteImage', 'onReady', 'onError', 'onPaneAreaChange']) {
    assert.match(editorPane, new RegExp(cb + ':'), '缺回调 ' + cb);
  }
  assert.ok(!/@State\b/.test(editorPane), '编辑面板不得持有 @State');
  assert.ok(!/this\.(flushSave|readVaultAssetFor|setActivePane|resetSaveFeedback|scheduleSave|scheduleNoteLint|syncLeftContentToRight|handlePastedImage|initializeWorkspaceSession|readAndPush|recordFormatPaneArea|PaneHead|PaneTitle|ProfFormatDock|EmptyPane)\b/.test(editorPane),
    '编辑面板不得直接调用 Index 业务成员');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(editorPane));

  assert.match(previewPane, /export struct WorkspacePreviewPane \{/);
  for (const prop of ['experienceMode: string', 'currentFilePath: string', 'immersivePane: string',
    'backlinksExpanded: boolean', 'backlinksPane: string', 'workspaceWebsMounted: boolean',
    'editable: boolean', 'zoomControlsVisible: boolean', 'themeOverride: string',
    'simpleFormatVisible: boolean']) {
    assert.match(previewPane, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const bp of ['paneHead', 'paneTitle', 'backlinkPanel', 'simpleFormatDock',
    'blockPanel', 'blockToolbar', 'imageToolbar', 'emptyPane']) {
    assert.match(previewPane, new RegExp('@BuilderParam ' + bp + ': \\(\\) => void = this\\.EmptyBuilder;'),
      '缺 @BuilderParam ' + bp);
  }
  for (const cb of ['onReadAsset', 'onScrollPositionChange', 'onImageViewerStateChange',
    'onImmersiveChromeToggle', 'onPresentationState', 'onReady', 'onWikiLinkClick',
    'onVaultLinkClick', 'onNoteTagClick', 'onImageOcrRequest', 'onImageSuperResRequest',
    'onEnhancedImageConfirm', 'onEnhancedImageCancel', 'onOcrCopy', 'onOcrInsert',
    'onPasteImage', 'onEditableContentChange', 'onCompositionChange', 'onSimpleTextFocusChange',
    'onCodeBlockEdit', 'onTableActionMessage', 'onCodeBlockEditingChange',
    'onCopyCodeBlockContent', 'onCodeBlockCopyFailed', 'onSimpleFormatUnsupported',
    'onLockedContentTap', 'onError', 'onPaneAreaChange']) {
    assert.match(previewPane, new RegExp(cb + ':'), '缺回调 ' + cb);
  }
  assert.ok(!/@State\b/.test(previewPane), '预览面板不得持有 @State');
  assert.ok(!/this\.(readVaultAsset|updateWorkspaceScroll|handleImmersiveScrollProgress|handleImageViewerBars|toggleImmersiveChrome|handlePresentationState|handleWikiLinkClick|handlePastedImage|handleSimplePreviewEdit|setSimpleTextFocus|handlePreviewCodeBlockEdit|promptAction|openBlockPropertyPanel|recordBlockToolbarPaneArea|PaneHead|PaneTitle|BacklinkPanel|SimpleFormatDock|PreviewBlockPanel|PreviewBlockToolbar|PreviewImageToolbar|EmptyPane)\b/.test(previewPane),
    '预览面板不得直接调用 Index 业务成员');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(previewPane));
});

test('122.2 Index 只留薄适配 Builder：旧展示树删除、状态 / 回调与 BuilderParam 单源接线保留', () => {
  assert.match(index, /import \{ WorkspaceEditorPane \} from '\.\.\/components\/WorkspaceEditorPane';/);
  assert.match(index, /import \{ WorkspacePreviewPane \} from '\.\.\/components\/WorkspacePreviewPane';/);
  const editorAt = index.indexOf('  EditorPane(showHingeWarning: boolean) {');
  const previewAt = index.indexOf('  PreviewPane() {');
  assert.ok(editorAt > 0 && previewAt > editorAt);
  const editorAdapter = index.slice(editorAt, previewAt);
  const previewAdapter = index.slice(previewAt, index.indexOf('  BacklinkPanel() {', previewAt));
  for (const wiring of [
    'WorkspaceEditorPane({', 'showHingeWarning: showHingeWarning,',
    'experienceMode: this.experienceMode,', 'smMode: this.smMode,',
    'currentFilePath: this.currentFilePath,', 'immersivePane: this.immersivePane,',
    'workspaceWebsMounted: this.workspaceWebsMounted,', 'showLineNumbers: this.showLineNumbers,',
    'bridge: this.editorBridge,',
    "paneHead: (): void => { this.PaneHead({ pane: 'left' }); },",
    "paneTitle: (): void => { this.PaneTitle({ pane: 'left' }); },",
    "profFormatDock: (): void => { this.ProfFormatDock('left'); },",
    "emptyPane: (): void => { this.EmptyPane('left'); },",
    'onSaveShortcut: (): void => { void this.flushSave(); },',
    'onReadAsset: (vaultId: string, relPath: string): string => {',
    'onChange: (len: number): void => {', 'this.scheduleSave();',
    'onScrollPositionChange: (top: number): void => {',
    'onSourceScrollChange: (anchor: PreviewFollowAnchor): void => {',
    'onPasteImage: (mime: string, fileName: string, dataB64: string): void => {',
    'onReady: (): void => {', 'onError: (msg: string): void => {',
    'onPaneAreaChange: (area: Area): void => {'
  ]) {
    assert.ok(editorAdapter.includes(wiring), '编辑面板适配缺接线: ' + wiring);
  }
  for (const wiring of [
    'WorkspacePreviewPane({', 'experienceMode: this.experienceMode,',
    'backlinksExpanded: this.backlinksExpanded,', 'backlinksPane: this.backlinksPane,',
    "editable: this.simplePreviewEditable('left'),",
    "zoomControlsVisible: this.immersivePane !== 'left' && this.currentFilePath.length > 0 &&",
    "themeOverride: this.immersiveThemeForPane('left'),",
    "simpleFormatVisible: this.simpleFormatBarVisible('left'),",
    'bridge: this.previewBridge,',
    "paneHead: (): void => { this.PaneHead({ pane: 'left' }); },",
    "paneTitle: (): void => { this.PaneTitle({ pane: 'left' }); },",
    'backlinkPanel: (): void => { this.BacklinkPanel(); },',
    "simpleFormatDock: (): void => { this.SimpleFormatDock('left'); },",
    "blockPanel: (): void => { this.PreviewBlockPanel('left'); },",
    "blockToolbar: (): void => { this.PreviewBlockToolbar('left'); },",
    "imageToolbar: (): void => { this.PreviewImageToolbar('left'); },",
    "emptyPane: (): void => { this.EmptyPane('left'); },",
    'onScrollPositionChange: (top: number, progressPercent?: number): void => {',
    'onPresentationState: (payload: string): void => {',
    'onImageOcrRequest: (requestId: number, relPath: string): void => {',
    'onLockedContentTap: (anchor: PreviewBlockAnchor | null): void => {',
    "this.handleInitialWorkspaceSurfaceError('left', 'preview');",
    'onPaneAreaChange: (area: Area): void => {'
  ]) {
    assert.ok(previewAdapter.includes(wiring), '预览面板适配缺接线: ' + wiring);
  }
  // 左栏独有的旧展示树标记不再留在 Index；三处栏头 / 两处反链 / 左栏块面板挂载计数保持。
  assert.ok(!index.includes('if (this.showHingeWarning) {'));
  assert.ok(!index.includes("style: BorderStyle.Dashed"));
  assert.ok(!index.includes("this.currentFilePath.length > 0 && this.backlinksExpanded && this.backlinksPane === 'left'"));
  assert.equal((index.match(/this\.PaneHead\(/g) || []).length, 3, '三处 PaneHead 挂载计数不变');
  assert.equal((index.match(/this\.PaneTitle\(/g) || []).length, 3, '三处 PaneTitle 挂载计数不变');
  assert.equal((index.match(/this\.BacklinkPanel\(\)/g) || []).length, 2, '两处反链挂载计数不变');
});

test('122.3 视觉与交互契约原样保留：栏头 / 反链 / 停靠栏 / 折痕 / WebView 挂载与样式不变', () => {
  for (const phrase of [
    "if (this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&",
    'this.paneHead()', 'this.paneTitle()',
    "if (this.experienceMode === 'professional' && this.smMode === 'edit' &&",
    'this.profFormatDock()', 'EditorWebView({', 'bridge: this.bridge',
    "showLineNumbers: this.showLineNumbers", 'visibility(this.experienceMode === \'professional\' && this.smMode === \'edit\'',
    'if (this.showHingeWarning) {', "Text('被内容横跨')",
    'border({ width: { left: 2 }, color: $r(\'app.color.danger\'), style: BorderStyle.Dashed })',
    'if (this.currentFilePath.length === 0) {', '.layoutWeight(1)',
    'this.onPaneAreaChange(newArea)'
  ]) {
    assert.ok(editorPane.includes(phrase), '编辑面板缺 ' + phrase);
  }
  for (const phrase of [
    'this.paneHead()', 'this.paneTitle()', 'this.backlinkPanel()',
    "if (this.experienceMode === 'simple' && this.currentFilePath.length > 0 &&",
    'this.simpleFormatDock()', 'PreviewWebView({', 'bridge: this.bridge',
    "zoomControlsVisible: this.zoomControlsVisible", "themeOverride: this.themeOverride",
    "componentId: 'note-left-preview-web'", 'this.blockPanel()', 'this.blockToolbar()',
    'this.imageToolbar()', 'if (this.currentFilePath.length === 0) {', 'this.emptyPane()',
    '.layoutWeight(1)', 'this.onPaneAreaChange(newArea)'
  ]) {
    assert.ok(previewPane.includes(phrase), '预览面板缺 ' + phrase);
  }
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
});
