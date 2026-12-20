import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v2.73（BI-01）：Index 菜单族 @Builder 下沉到 components 的独立 @Component。
// 只锁实现位置、接线方向和关键行为契约；视觉与设备交互由既有测试 / 用户验收承担。

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const workspace = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const pane = readSourceFile(
  new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));

const movedMobileBuilders = [
  'MoreMenuButton', 'MoreMenu', 'MobileMoreMenuNoteGroup', 'MobileMoreMenuExperienceGroup',
  'MobileMoreMenuAppGroup', 'MobileMoreMenuItem', 'MobileMoreStatsItem',
  'MobileMoreSegButton', 'MobileMoreGitSyncItem'
];
const movedPaneBuilders = ['PaneMoreButton', 'PaneMoreMenu', 'PaneMoreMenuItem'];

test('v2.73 新组件承接 12 个旧 @Builder，Index 只留下接线', () => {
  assert.match(workspace, /@Component\nexport struct WorkspaceMoreMenuButton \{/);
  assert.match(pane, /@Component\nexport struct PaneMoreMenuButton \{/);
  assert.match(workspace, /build\(\) \{\s*this\.MoreMenuButton\(\);?\s*\}/);
  assert.match(pane, /build\(\) \{\s*this\.PaneMoreButton\(\);?\s*\}/);
  for (const name of movedMobileBuilders) {
    assert.match(workspace, new RegExp('\\n  ' + name + '\\([^\\n]*\\) \\{'),
      `WorkspaceMoreMenu must define ${name}`);
  }
  for (const name of movedPaneBuilders) {
    assert.match(pane, new RegExp('\\n  ' + name + '\\([^\\n]*\\) \\{'),
      `PaneMoreMenu must define ${name}`);
  }
  // Index 里不能再出现旧菜单实现：分组 / 原语 / 弹层只在组件里
  assert.doesNotMatch(index, /MobileMoreMenuNoteGroup\(\) \{/);
  assert.doesNotMatch(index, /MobileMoreMenuItem\(/);
  assert.doesNotMatch(index, /MobileMoreSegButton\(/);
  assert.doesNotMatch(index, /PaneMoreMenu\(/);
  assert.doesNotMatch(index, /PaneMoreMenuItem\(/);
  assert.doesNotMatch(index, /\.bindPopup\(this\.moreMenuOpen/);
  assert.doesNotMatch(index, /\.id\('workspace-more-button'\)/);
  assert.doesNotMatch(index, /\.id\('pane-more-' \+ pane\)/);
  // Index 只通过新组件的薄接线 builder + import 接线
  assert.match(index, /import \{ WorkspaceMoreMenuButton \} from '\.\.\/components\/WorkspaceMoreMenu';/);
  assert.match(index, /import \{ PaneMoreMenuButton \} from '\.\.\/components\/PaneMoreMenu';/);
  assert.match(index, /@Builder\n  MoreMenuButton\(\) \{\s*WorkspaceMoreMenuButton\(\{/);
  assert.match(index, /@Builder\n  PaneMoreButton\(pane: string\) \{\s*PaneMoreMenuButton\(\{/);
  assert.match(index, /this\.MoreMenuButton\(\)/); // Appbar 调用点不变
  assert.match(index, /this\.PaneMoreButton\(\$\$\.pane\)/); // PaneTitle 调用点不变
});

test('v2.73 两个 hover 态与状态归属：@State 留在组件，菜单开合仍由 Index 持有', () => {
  assert.match(workspace, /@State mobileMoreHoveredAction: string = '';/);
  assert.match(pane, /@State paneMoreHoveredAction: string = '';/);
  assert.doesNotMatch(index, /@State mobileMoreHoveredAction/);
  assert.doesNotMatch(index, /@State paneMoreHoveredAction/);
  assert.match(index, /@State moreMenuOpen: boolean = false;/);
  assert.match(index, /@State paneMoreMenuPane: string = '';/);
  assert.match(index, /@State focusMoreMenuOnAppear: boolean = false;/);
  assert.match(index, /menuOpen: this\.moreMenuOpen,/);
  assert.match(index, /menuOpen: this\.paneMoreMenuPane === pane,/);
  assert.match(index, /onMenuOpenChange: \(open: boolean\): void => \{ this\.moreMenuOpen = open; \}/);
  assert.match(index, /onMenuOpenChange: \(open: boolean\): void => \{ this\.paneMoreMenuPane = open \? pane : ''; \}/);
  // 无新增状态机制 / 新组件不直接碰 Index 状态
  for (const src of [workspace, pane]) {
    assert.doesNotMatch(src, /@Link|@Provide|@Consume|@ObjectLink/);
    assert.doesNotMatch(src, /VaultRegistry|shareFlowApi|openAgent|toggleActivePane\(\)/);
  }
});

test('v2.73 NoteGroup 走宽 prop 面（非 spec 数组），Index 计算原条件', () => {
  // Index 把原条件转换成显式 props（含 10 个 NoteGroup 条件）
  assert.match(index, /hasActiveNote: this\.activeFilePath\(\)\.length > 0,/);
  assert.match(index, /activeFavorite: this\.isFavoriteNote\(this\.activeFilePath\(\)\),/);
  assert.match(index, /activeBacklinksShown: this\.backlinksExpanded && this\.backlinksPane === this\.activeNotePane\(\),/);
  assert.match(index, /showFollowToggle: this\.shouldShowPreviewFollowToggle\(this\.activeNotePane\(\)\),/);
  assert.match(index, /scopeLabel: this\.activeNoteMenuScopeLabel\(\),/);
  assert.match(index, /hasWikiLinks: this\.vaultHasWikiLinks,/);
  assert.match(index, /showGitEntry: GIT_ENTRY_UI_ENABLED && VaultRegistry\.get\(\)\.currentIsGitVault\(\),/);
  assert.match(index, /statsStreakDays: this\.vaultStatsModel\.streakDays,/);
  assert.match(workspace, /@Prop hasActiveNote: boolean = false;/);
  assert.match(workspace, /@Prop activeBacklinksShown: boolean = false;/);
  assert.match(workspace, /@Prop showFollowToggle: boolean = false;/);
  assert.match(workspace, /@Prop switchTargetName: string = '';/);
  assert.match(workspace, /@Prop statsStreakDays: number = 0;/);
  assert.match(workspace, /@Prop gitAheadLabel: string = '';/);
  const workspaceCode = workspace.replace(/\/\/.*$/gm, '').replace(/\/\*[\s\S]*?\*\//g, '');
  assert.doesNotMatch(workspaceCode, /interface\s+\w*Menu\w*Spec|ModellessSpec|\bSpec\[\]/);
  // 原有三分组条件与文案仍按原值判断
  assert.match(workspace, /if \(this\.hasWikiLinks\) \{/);
  assert.match(workspace, /if \(this\.singleScreen && this\.showGitEntry\) \{/);
  assert.match(workspace, /if \(this\.statsEnabled\) \{/);
  assert.match(workspace, /if \(this\.singleScreen\) \{/);
  assert.match(workspace, /if \(this\.experienceMode === 'professional' && !this\.singleScreen &&\s*this\.hasActiveNote\) \{/);
  assert.match(workspace, /'跟随编辑：' \+ \(this\.followPreviewEnabled \? '开' : '关'\)/);
  assert.match(workspace, /this\.onSetPreviewFollow\(!this\.followPreviewEnabled\)/);
  assert.match(workspace, /this\.onOpenGraphGlobal\(\)/);
});

test('v2.73 Pane menu 接线与原栏位语义保持不变', () => {
  assert.match(index, /previewInOtherShown: this\.experienceMode === 'professional' && !this\.isSingleScreenLayout\(\) &&\s*this\.paneFilePath\(pane\)\.length > 0,/);
  assert.match(index, /paneFavorite: this\.isFavoriteNote\(this\.paneFilePath\(pane\)\),/);
  assert.match(index, /backlinksShown: this\.backlinksExpanded && this\.backlinksPane === pane,/);
  assert.match(index, /onToggleFavorite: \(\): void => \{ this\.toggleFavoriteNote\(this\.paneFilePath\(pane\)\); \},/);
  assert.match(index, /onOpenGraph: \(\): void => \{ void this\.openKnowledgeGraph\(this\.paneFilePath\(pane\)\); \},/);
  assert.match(index, /onEnterImmersive: \(\): void => \{ this\.enterImmersiveReading\(pane\); \},/);
  assert.match(index, /onOpenNoteHistory: \(\): void => \{ this\.openNoteHistoryDialog\(pane\); \},/);
  assert.match(pane, /@Prop pane: string = 'left';/);
  assert.match(pane, /\.id\('pane-more-' \+ this\.pane\)/);
  assert.match(pane, /\(this\.pane === 'right' \? '右栏' : '左栏'\) \+ '更多菜单'/);
  assert.match(pane, /'跟随编辑：' \+ \(this\.followPreviewEnabled \? '开' : '关'\)/);
  // 沉浸阅读仍在「在图谱中查看」之后
  assert.ok(pane.indexOf("'graphFromNote'") > 0 &&
    pane.indexOf("'graphFromNote'") < pane.indexOf("'immersive'"));
});

test('v2.73 弹层 / 收口 / 焦点 / 角标等行为关键点保留', () => {
  // 定宽 272 走既有 token（容器不在本新建检查内，既有 layout 测试已逐菜单拆 slice 校 constraintSize）
  for (const src of [workspace, pane]) {
    assert.match(src, /\.width\(Space\.s16 \* 4\.25\)/);
  }
  assert.match(workspace, /\.bindPopup\(this\.menuOpen,/);
  assert.match(pane, /\.bindPopup\(this\.menuOpen,/);
  assert.match(workspace, /\.id\('workspace-more-button'\)/);
  assert.match(workspace, /KEYCODE_ESCAPE/);
  assert.match(workspace, /this\.onMenuOpenChange\(false\);\s*FocusRequest\.safely\(this\.getUIContext\(\), 'workspace-more-button'\);/);
  assert.match(pane, /this\.onMenuOpenChange\(false\);\s*FocusRequest\.safely\(this\.getUIContext\(\), 'pane-more-' \+ this\.pane\);/);
  assert.match(workspace, /onWillDismiss: \(action: DismissPopupAction\): void => \{\s*action\.dismiss\(\);\s*this\.onMenuOpenChange\(false\);/);
  assert.match(pane, /onWillDismiss: \(action: DismissPopupAction\): void => \{\s*action\.dismiss\(\);\s*this\.onMenuOpenChange\(false\);/);
  // 点菜单项：先关菜单，再执行回调（既有顺序）
  assert.match(workspace, /\.onClick\(\(\): void => \{\s*this\.onMenuOpenChange\(false\);\s*onTap\(\);\s*\}\)/);
  assert.match(pane, /\.onClick\(\(\): void => \{\s*this\.onMenuOpenChange\(false\);\s*onTap\(\);\s*\}\)/);
  // GitAheadBadge 实现不复制：Index 仍持有 builder；菜单通过 @BuilderParam 取用
  assert.match(workspace, /@BuilderParam gitAheadBadge: \(\) => void = this\.EmptyGitAheadBadge;/);
  assert.match(workspace, /this\.gitAheadBadge\(\)/);
  assert.match(index, /gitAheadBadge: \(\): void => \{ this\.GitAheadBadge\(\); \}/);
  assert.match(index, /@Builder\n  GitAheadBadge\(\) \{/);
});
