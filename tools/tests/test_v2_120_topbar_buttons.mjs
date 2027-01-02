import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const topbar = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceTopBarButtons.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('120.1 顶栏原子按钮组件：只收 @Prop 与回调、零 @State、不依赖 Index 业务成员', () => {
  for (const struct of ['WorkspaceNavigationButton', 'WorkspaceLayoutButtons',
    'WorkspaceQuickNoteButton', 'WorkspaceGitAheadBadge', 'WorkspaceGitSyncButton']) {
    assert.match(topbar, new RegExp('export struct ' + struct + ' \\{'), '缺组件 ' + struct);
  }
  assert.ok(!/@State\b/.test(topbar), '顶栏原子按钮不得持有 @State');
  for (const prop of ['canToggleFocus: boolean', 'focused: boolean', 'referenceShown: boolean',
    'singleScreen: boolean', 'dimmed: boolean', 'hint: string', 'count: number',
    'label: string', 'aheadCount: number', 'aheadLabel: string']) {
    assert.match(topbar, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  for (const cb of ['onHamburger', 'onToggleFocus', 'onToggleReference', 'onTap', 'onOpenGitSync']) {
    assert.match(topbar, new RegExp(cb + ': \\(\\) => void ='), '缺回调 ' + cb);
  }
  assert.ok(!/this\.(toggleFocus|toggleReference|isReferenceShown|isSingleScreenLayout|quickNoteBlockedReason|quickNoteButtonHint|quickNoteCreating|onQuickNoteTap|gitAheadBadgeLabel|gitAheadCommitCount|openGitSyncDialog)\b/.test(topbar),
    '顶栏原子按钮不得直接调用 Index 业务成员');
  assert.ok(!/promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(topbar));
  assert.ok(!/@kit\./.test(topbar), '仅依赖 common/Icons 与 common/Tokens');
});

test('120.2 Index 只留薄适配 Builder：旧实现删除、状态与业务回调单源接线保留', () => {
  assert.match(index, /from '\.\.\/components\/WorkspaceTopBarButtons';/);
  for (const wiring of [
    'WorkspaceNavigationButton({', 'onHamburger: (): void => { this.onHamburger(); }',
    'WorkspaceQuickNoteButton({', 'dimmed: this.quickNoteBlockedReason().length > 0 || this.quickNoteCreating,',
    'hint: this.quickNoteButtonHint(),', 'onTap: (): void => { void this.onQuickNoteTap(); }',
    'WorkspaceLayoutButtons({', 'canToggleFocus: this.canToggleFocus(),', 'focused: this.focused,',
    'referenceShown: this.isReferenceShown(),', 'singleScreen: this.isSingleScreenLayout(),',
    'onToggleFocus: (): void => { this.toggleFocus(); },',
    'onToggleReference: (): void => { this.toggleReference(); }',
    'WorkspaceGitAheadBadge({', 'count: this.gitAheadCommitCount,', 'label: this.gitAheadBadgeLabel()',
    'WorkspaceGitSyncButton({', 'aheadCount: this.gitAheadCommitCount,',
    'aheadLabel: this.gitAheadBadgeLabel(),',
    'onOpenGitSync: (): void => { void this.openGitSyncDialog(); }'
  ]) {
    assert.ok(index.includes(wiring), 'Index 适配层缺接线: ' + wiring);
  }
  // 旧实现不再留在 Index；适配 Builder 名与 Appbar / 菜单挂载点保持可锚定。
  for (const gone of ['FocusModeButton() {', 'ReferencePaneButton() {',
    "Icon('menu', Space.s5", "Icon('plus', Space.s5", "Icon('sync', Space.s5"]) {
    assert.ok(!index.includes(gone), 'Index 仍残留旧的顶栏按钮实现: ' + gone);
  }
  assert.match(index, /@Builder\n  GitAheadBadge\(\) \{/);
  assert.match(index, /gitAheadBadge: \(\): void => \{ this\.GitAheadBadge\(\); \}/);
  for (const call of ['this.NoteNavigationToggleButton()', 'this.QuickNoteButton()',
    'this.WorkspaceLayoutButton()', 'this.GitSyncButton()']) {
    assert.ok(index.includes(call), 'Appbar 调用点不变: ' + call);
  }
});

test('120.3 视觉与交互契约原样保留：文案 / id / a11y / 图标分支 / 门控不变', () => {
  for (const phrase of [
    "Icon('menu', Space.s5, $r('app.color.text_secondary'))",
    "id('workspace-navigation-button')", "accessibilityText('展开或收起笔记列表')",
    "if (this.focused) {\n        Icon('columns', Space.s5, $r('app.color.brand'))\n      } else {\n        Icon('focus', Space.s5, $r('app.color.text_secondary'))",
    "this.focused ? '退出专注模式' : '进入专注模式'",
    "this.focused ? '恢复目录和参考栏' : '隐藏目录和参考栏，聚焦当前笔记'",
    "if (this.referenceShown) {", "this.referenceShown ? '关闭双栏' : '打开双栏'",
    "accessibilityTextHint('显示或收起右侧参考栏')",
    'if (this.canToggleFocus) {\n      this.FocusModeButton()\n    } else if (!this.singleScreen) {\n      this.ReferencePaneButton()\n    }',
    "Icon('plus', Space.s5, $r('app.color.text_secondary'))",
    "id('quick-note-button')", "accessibilityText('新建笔记')", 'accessibilityTextHint(this.hint)',
    'this.dimmed ? 0.4 : 1',
    'Text(this.label)', 'if (this.count > 0) {',
    "Icon('sync', Space.s5, $r('app.color.text_secondary'))",
    'WorkspaceGitAheadBadge({ count: this.aheadCount, label: this.aheadLabel })',
    "id('git-sync-button')", "accessibilityText('Git 同步')",
    "'有 ' + this.aheadCount.toString() + ' 个提交待推送' : '打开同步窗口'"
  ]) {
    assert.ok(topbar.includes(phrase), '顶栏组件缺 ' + phrase);
  }
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
});
