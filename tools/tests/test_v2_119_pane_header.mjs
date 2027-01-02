import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const head = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePaneHead.ets', import.meta.url));
const title = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePaneTitle.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('119.1 栏头组件：只收 @Prop 与回调、零 @State、不依赖 Index 业务方法', () => {
  assert.match(head, /export struct WorkspacePaneHead \{/);
  for (const prop of ['pane: string', 'activePane: string', 'editing: boolean', 'gutter: number']) {
    assert.match(head, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  assert.match(head, /onSelectMode: \(editing: boolean\) => void =/);
  assert.ok(!/@State\b/.test(head), '栏头模式行不得持有 @State');
  assert.ok(!/this\.(selectPaneMode|setActivePane|rightEditing|smMode|syncLeftContentToRight|syncRightContentToLeft|updatePreviewFromEditor|scheduleWorkspaceSessionSave|refreshSharedEditability|workspaceGutter)\b/.test(head),
    '栏头模式行不得直接调用 Index 业务成员');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(head));

  assert.match(title, /export struct WorkspacePaneTitle \{/);
  for (const prop of ['pane: string', 'filePath: string', 'simpleMode: boolean',
    'locationPopupOpen: boolean', 'singleScreen: boolean', 'closeHovered: boolean',
    'closeEnabled: boolean']) {
    assert.match(title, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const cb of ['onLocationPopupOpen', 'onLocationPopupDismiss', 'onHoverClose', 'onClose']) {
    assert.match(title, new RegExp(cb + ':'), '缺回调 ' + cb);
  }
  assert.match(title, /@BuilderParam paneMore: \(\) => void = this\.EmptyPaneMore;/);
  assert.ok(!/@State\b/.test(title), '栏路径行不得持有 @State');
  assert.ok(!/this\.(paneFilePath|closePaneNote|isSingleScreenLayout|PaneMoreButton|paneLocationPopupPane|paneCloseHovered|rightCloseRequestId|leftCloseRequestId)\b/.test(title),
    '栏路径行不得直接调用 Index 业务成员');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(title));
});

test('119.2 Index 只留薄适配 Builder：旧展示树删除、状态与回调单源接线保留', () => {
  assert.match(index, /import \{ WorkspacePaneHead \} from '\.\.\/components\/WorkspacePaneHead';/);
  assert.match(index, /import \{ WorkspacePaneTitle \} from '\.\.\/components\/WorkspacePaneTitle';/);
  const headAt = index.indexOf('  PaneHead($$: PaneHeadParam) {');
  const titleAt = index.indexOf('  PaneTitle($$: PaneHeadParam) {');
  assert.ok(headAt > 0 && titleAt > headAt);
  const headAdapter = index.slice(headAt, titleAt);
  const titleAdapter = index.slice(titleAt, index.indexOf('  PaneMoreButton(pane: string)', titleAt));
  for (const wiring of [
    'WorkspacePaneHead({',
    'pane: $$.pane,',
    'activePane: this.activePane,',
    "editing: $$.pane === 'right' ? this.rightEditing : this.smMode === 'edit',",
    'gutter: this.workspaceGutter(),',
    'onSelectMode: (editing: boolean): void => { this.selectPaneMode($$.pane, editing); }'
  ]) {
    assert.ok(headAdapter.includes(wiring), '栏头适配层缺接线: ' + wiring);
  }
  for (const wiring of [
    'WorkspacePaneTitle({',
    'pane: $$.pane,',
    'filePath: this.paneFilePath($$.pane),',
    "simpleMode: this.experienceMode === 'simple',",
    "locationPopupOpen: this.paneLocationPopupPane === $$.pane && this.experienceMode === 'simple',",
    'singleScreen: this.isSingleScreenLayout(),',
    'closeHovered: this.paneCloseHovered === $$.pane,',
    "closeEnabled: $$.pane === 'right' ? this.rightCloseRequestId === 0 : this.leftCloseRequestId === 0,",
    'paneMore: (): void => { this.PaneMoreButton($$.pane) },',
    'onLocationPopupOpen: (): void => { this.paneLocationPopupPane = $$.pane; },',
    "onLocationPopupDismiss: (): void => { this.paneLocationPopupPane = ''; },",
    "onHoverClose: (hovered: boolean): void => { this.paneCloseHovered = hovered ? $$.pane : ''; },",
    'onClose: (): void => { void this.closePaneNote($$.pane); }'
  ]) {
    assert.ok(titleAdapter.includes(wiring), '栏路径适配层缺接线: ' + wiring);
  }
  // 模式切换业务仍留在 Index 的 selectPaneMode，三条跳转与刷新链不变。
  for (const phrase of [
    'private selectPaneMode(pane: string, editing: boolean): void {',
    'this.setActivePane(pane);',
    'void this.syncLeftContentToRight();',
    'void this.syncRightContentToLeft();',
    "this.smMode = editing ? 'edit' : 'preview';",
    'void this.updatePreviewFromEditor();',
    'this.scheduleWorkspaceSessionSave();',
    'void this.refreshSharedEditability();'
  ]) {
    assert.ok(index.includes(phrase), 'Index 缺 selectPaneMode 业务: ' + phrase);
  }
  // 旧展示树 / 私有 Builder 不再留在 Index。
  for (const gone of ['PaneModeButton(', 'PaneLocationHint(', 'isPaneModeSelected',
    "id('pane-title-' + $$.pane)", "id('pane-close-' + $$.pane)", 'Text(paneLocationText(']) {
    assert.ok(!index.includes(gone), 'Index 仍残留旧栏头内容: ' + gone);
  }
  assert.equal((index.match(/this\.PaneHead\(/g) || []).length, 3, '三处 PaneHead 挂载点保持不变');
  assert.equal((index.match(/this\.PaneTitle\(/g) || []).length, 3, '三处 PaneTitle 挂载点保持不变');
});

test('119.3 视觉与交互契约原样保留：文案 / id / a11y / 焦点环 / 样式分支不变', () => {
  for (const phrase of ["this.PaneModeButton('编辑')", "this.PaneModeButton('预览')",
    "label === '编辑'", 'FontWeight.Medium', 'app.color.brand_bg',
    '.padding({ left: Space.s3, right: this.gutter })',
    'this.activePane === this.pane',
    'this.onSelectMode(label === \'编辑\')']) {
    assert.ok(head.includes(phrase), '栏头模式行缺 ' + phrase);
  }
  for (const phrase of ["Text('关闭笔记：'", "Icon('close', Space.s5",
    '.width(Size.paneClose)', '.height(Size.paneClose)', "id('pane-close-' + this.pane)",
    "id('pane-title-' + this.pane)", '.focusable(true)', '.focusBox({',
    'LengthMetrics.vp(2)', 'ColorMetrics.resourceColor', 'onLocationPopupOpen()',
    'onLocationPopupDismiss()', 'this.onHoverClose(isHover)', 'this.onClose()',
    "this.pane === 'right' ? $r('app.color.bg_tertiary') : $r('app.color.bg_secondary')",
    'if (!this.singleScreen) {\n            this.paneMore()\n          }',
    'this.locationPopupOpen && this.simpleMode',
    'paneLocationText(this.filePath)', 'paneTitleAccessibility(noteDisplayNameOfPath(this.filePath)',
    'closeEnabled']) {
    assert.ok(title.includes(phrase), '栏路径行缺 ' + phrase);
  }
  assert.ok(!/PaneMoreButton/.test(head), '栏头模式行不含更多菜单实现');
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
});
