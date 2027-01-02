import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const appbar = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceAppbar.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('121.1 顶栏组件：只收 @Prop / 回调 / BuilderParam、零 @State、不依赖 Index 业务成员', () => {
  assert.match(appbar, /export struct WorkspaceAppbar \{/);
  for (const prop of ['topView: string', 'title: string', 'singleScreen: boolean',
    'showAgentSlot: boolean', 'agentSlotWidth: number', 'showGitSync: boolean',
    'showShare: boolean', 'appbarHeight: number', 'statusBarClearance: number']) {
    assert.match(appbar, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const cb of ['onBack', 'onHamburger', 'onOpenNoteFromAgent', 'onTitleDoubleTap',
    'onShareNote', 'onOpenAgentSettings']) {
    assert.match(appbar, new RegExp(cb + ': \\(\\) => void ='), '缺回调 ' + cb);
  }
  for (const bp of ['noteNavigationToggle', 'gitSyncButton', 'quickNoteButton',
    'workspaceLayoutButton', 'moreMenuButton', 'agentSlot']) {
    assert.match(appbar, new RegExp('@BuilderParam ' + bp + ': \\(\\) => void = this\\.EmptyBuilder;'),
      '缺 @BuilderParam ' + bp);
  }
  assert.ok(!/@State\b/.test(appbar), '顶栏组件不得持有 @State');
  assert.ok(!/this\.(appBarTitle|activeFilePath|openSettings|isSingleScreenLayout|statusBarClearanceVp|appbarHeightVp|agentEntrySlotWidth|agentKitSlotBuilder|shareFlowApi|moreMenuOpen|leaveSecondaryView|returnFromSettings|settingsPrivacyPolicyOpen|agentRenameSeq)\b/.test(appbar),
    '顶栏组件不得直接调用 Index 业务成员或状态');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(appbar));
  assert.ok(!/@kit\./.test(appbar), '仅依赖 common/Icons 与 common/Tokens');
});

test('121.2 Index 只留薄适配 Builder：旧展示树删除、状态 / 门控 / 回调与业务单源接线保留', () => {
  assert.match(index, /import \{ WorkspaceAppbar \} from '\.\.\/components\/WorkspaceAppbar';/);
  for (const wiring of [
    'WorkspaceAppbar({', 'topView: this.topView,', 'title: this.appBarTitle(),',
    'singleScreen: this.isSingleScreenLayout(),',
    'showAgentSlot: this.showXiaoyiDialogEntry && this.agentKitSlotBuilder !== null,',
    'agentSlotWidth: this.agentEntrySlotWidth(),',
    'showGitSync: GIT_ENTRY_UI_ENABLED && VaultRegistry.get().currentIsGitVault(),',
    'showShare: this.activeFilePath().length > 0,',
    'appbarHeight: this.appbarHeightVp(),', 'statusBarClearance: this.statusBarClearanceVp(),',
    'onBack: (): void => { this.handleAppbarBack(); },',
    'onHamburger: (): void => { this.onHamburger(); },',
    "onOpenNoteFromAgent: (): void => { this.moreMenuOpen = false; this.topView = 'note'; },",
    'onTitleDoubleTap: (): void => { this.agentRenameSeq++; },',
    'onShareNote: (): void => { this.shareFlowApi?.openShareNoteDialog(); },',
    "onOpenAgentSettings: (): void => { this.openSettings('agent', 'agent'); },",
    'noteNavigationToggle: (): void => { this.NoteNavigationToggleButton(); },',
    'gitSyncButton: (): void => { this.GitSyncButton(); },',
    'quickNoteButton: (): void => { this.QuickNoteButton(); },',
    'workspaceLayoutButton: (): void => { this.WorkspaceLayoutButton(); },',
    'moreMenuButton: (): void => { this.MoreMenuButton(); },',
    'agentSlot: (): void => { this.AgentSlotHost(); }'
  ]) {
    assert.ok(index.includes(wiring), 'Index 顶栏适配缺接线: ' + wiring);
  }
  // 返回分发与小艺槽守卫仍留在 Index，行为不变。
  for (const phrase of [
    'private handleAppbarBack(): void {',
    "if (this.topView === 'settings') {",
    'this.settingsPrivacyPolicyOpen = false;',
    'this.settingsDetail = false;',
    'this.returnFromSettings();',
    'this.leaveSecondaryView();',
    'AgentSlotHost() {',
    'if (this.agentKitSlotBuilder !== null) {',
    'this.agentKitSlotBuilder.builder(this.xiaoyiDialogClosed)'
  ]) {
    assert.ok(index.includes(phrase), 'Index 缺顶栏业务: ' + phrase);
  }
  // 旧实现不再留在 Index。
  for (const gone of ['IconButton(', "Text(this.appBarTitle())",
    "if (this.topView !== 'note' && this.topView !== 'agent')", 'this.agentEntrySlotWidth())']) {
    assert.ok(!index.includes(gone), 'Index 仍残留旧顶栏实现: ' + gone);
  }
  assert.match(index, /this\.Appbar\(\)/);
});

test('121.3 视觉与交互契约原样保留：三态顶栏 / 标题 / 按钮顺序 / 槽位 / 图标 / 样式不变', () => {
  for (const phrase of [
    "if (this.topView !== 'note' && this.topView !== 'agent') {",
    "IconButton('back'", "IconButton('menu'", "IconButton('doc'", "IconButton('share'", "IconButton('settings'",
    'if (this.topView === \'note\') {\n          this.noteNavigationToggle()',
    'if (this.topView === \'agent\') {\n          this.IconButton(\'doc\'',
    'Text(this.title)',
    "this.topView === 'note' ? FontSize.caption : FontSize.body1",
    "this.topView === 'note' ? FontWeight.Normal : FontWeight.Medium",
    "this.topView === 'note' ? $r('app.color.text_tertiary') : $r('app.color.text_primary')",
    'left: this.singleScreen ? Space.s1 : Space.s2',
    'TapGesture({ count: 2 })',
    'if (this.topView === \'agent\') {\n            this.onTitleDoubleTap();',
    'if (this.showAgentSlot) {\n          Row() {\n            this.agentSlot()\n          }\n          .width(this.agentSlotWidth)\n          .clip(true)\n          .margin({ left: Space.s1, right: Space.s1 })',
    'if (!this.singleScreen) {',
    'if (this.showGitSync) {\n            this.gitSyncButton()',
    'if (this.showShare) {\n            this.IconButton(\'share\'',
    'this.quickNoteButton()\n        this.workspaceLayoutButton()\n        this.moreMenuButton()',
    '.height(this.appbarHeight + this.statusBarClearance)',
    'left: Space.s1,', 'right: Space.s1,', 'top: this.statusBarClearance',
    '.border({ width: { bottom: 1 }, color: $r(\'app.color.line\') })',
    "backgroundColor($r('app.color.bg_card'))"
  ]) {
    assert.ok(appbar.includes(phrase), '顶栏组件缺 ' + phrase);
  }
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
});
