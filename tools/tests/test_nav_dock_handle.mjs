import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { buildSync, transformSync } = require('esbuild');
import { readSourceFile, resolveSourcePath } from './lib/source.mjs';

const root = new URL('../../', import.meta.url);
const indexSource = readSourceFile(new URL('entry/src/main/ets/pages/Index.ets', root));
const vaultSidebarSource = readSourceFile(new URL('entry/src/main/ets/components/VaultSidebar.ets', root));
const splitHandleSource = readSourceFile(new URL('entry/src/main/ets/components/SplitHandle.ets', root));
const dockHandleSource = readSourceFile(new URL('entry/src/main/ets/components/NavDockHandle.ets', root));
const paneLayoutSource = readSourceFile(new URL('entry/src/main/ets/model/PaneLayout.ets', root));
const tokensSource = readSourceFile(new URL('entry/src/main/ets/common/Tokens.ets', root));

// 真实 PaneLayout（含 Breakpoint / Tokens 依赖打包），阈值常量与钳制函数都用实现本身。
const layoutBundle = buildSync({
  entryPoints: [resolveSourcePath(new URL('entry/src/main/ets/model/PaneLayout.ets', root))],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  write: false,
  external: ['@kit.ArkUI'],
  resolveExtensions: ['.ets', '.ts', '.js'],
  loader: { '.ets': 'ts' }
}).outputFiles[0].text;
const layoutModule = { exports: {} };
new Function('module', 'exports', 'require', layoutBundle)(layoutModule, layoutModule.exports, (id) => {
  assert.equal(id, '@kit.ArkUI');
  return { curves: { cubicBezierCurve: () => ({}), springMotion: () => ({}) } };
});
const {
  NAV_COLLAPSE_ARM_VP,
  NAV_DOCK_PULL_VP,
  clampNavigationWidth,
  navigationWidth
} = layoutModule.exports;
const DEFAULT_NAV_RATIO = layoutModule.exports.DEFAULT_NAV_RATIO;
const DEFAULT_CONTENT_RATIO = layoutModule.exports.DEFAULT_CONTENT_RATIO;

const breakpointSource = readSourceFile(new URL('entry/src/main/ets/model/Breakpoint.ets', root));
const breakpointModule = { exports: {} };
vm.runInContext(
  transformSync(breakpointSource, { loader: 'ts', format: 'cjs' }).code,
  vm.createContext({ module: breakpointModule, exports: breakpointModule.exports })
);
const { Breakpoint } = breakpointModule.exports;

function method(startMarker, endMarker) {
  const start = indexSource.indexOf(startMarker);
  const end = indexSource.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find Index method ${startMarker}`);
  return indexSource.slice(start, end).trim();
}

// v2.20 拖到底收起 + 左缘停靠把手状态机：从 Index 逐字提取。
const harnessCode = transformSync(`
class NavCollapseHarness {
  ${method('  private startNavigationDrag(agent: boolean): void {', '\n  private setSidebarCollapsed(')}
  ${method('  private setSidebarCollapsed(collapsed: boolean): void {', '\n  private workspaceMotionParams(): AnimateParam {')}
  ${method('  private noteNavigationWidth(): number {', '\n  private drawerNavigationWidth()')}
  ${method('  private noteNavigationProgress(): number {', '\n  private noteContentRatio()')}
  ensureSplitLayoutStore() {}
  scheduleWorkspaceSessionSave() { this.sessionSaves++; }
  isSingleLandscape() { return false; }
  isSingleScreenLayout() { return this.breakpoint === Breakpoint.SM || this.isSingleLandscape(); }
}
module.exports = NavCollapseHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function createHarness(overrides = {}) {
  const module = { exports: {} };
  vm.runInContext(harnessCode, vm.createContext({
    module,
    exports: module.exports,
    Breakpoint,
    clampNavigationWidth,
    navigationWidth,
    DEFAULT_NAV_RATIO,
    DEFAULT_CONTENT_RATIO,
    NAV_COLLAPSE_ARM_VP,
    NAV_DOCK_PULL_VP,
    promptAction: { showToast: () => {} }
  }));
  const app = new module.exports();
  Object.assign(app, {
    windowWidthVp: 1061,
    windowHeightVp: 800,
    breakpoint: Breakpoint.LG,
    fontSizeScale: 1,
    navigationRatio: -1,
    contentRatio: 0.5,
    sidebarCollapsed: false,
    sidebarProgress: 1,
    splitDragging: false,
    navCollapseArmed: false,
    navPulling: false,
    navigationDragStart: 0,
    navigationRatioAtDragStart: -1,
    focused: false,
    focusNavigationOpen: false,
    topView: 'note',
    sessionSaves: 0,
    savedLayouts: [],
    splitLayoutStore: {
      save: (layout) => app.savedLayouts.push(layout),
      reset: () => {}
    }
  }, overrides);
  return app;
}

// LG 1061vp 三屏几何：目录钳制区间 [233.42, 488.06]，默认宽 1061/3。
const MIN_NAV = clampNavigationWidth(0, 1061, 2, 2, 1, 0.5);
const ARM_THRESHOLD = MIN_NAV - NAV_COLLAPSE_ARM_VP;

test('threshold constants match the design spec (48vp arm / 8vp dock pull)', () => {
  assert.equal(NAV_COLLAPSE_ARM_VP, 48);
  assert.equal(NAV_DOCK_PULL_VP, 8);
  assert.match(paneLayoutSource, /NAV_COLLAPSE_ARM_VP: number = 48/);
  assert.match(paneLayoutSource, /NAV_DOCK_PULL_VP: number = 8/);
  assert.match(tokensSource, /navDockH: number = 64/);
});

test('dragging past min width by 48vp arms collapse and release collapses at the pre-drag ratio', () => {
  const app = createHarness();
  const defaultNav = navigationWidth(1061, 1 / 3, 2, 2);
  app.startNavigationDrag(false);
  assert.ok(Math.abs(app.navigationDragStart - defaultNav) < 0.01);
  assert.equal(app.navigationRatioAtDragStart, -1);

  // 拖到最小宽度以下 48vp：进入待收起，宽度仍钳在最小值。
  app.updateNavigationDrag(-(ARM_THRESHOLD + 20), false);
  assert.equal(app.navCollapseArmed, true);
  assert.ok(Math.abs(app.navigationRatio - MIN_NAV / 1061) < 0.001);

  // 松手：收起目录，恢复拖动前比例（-1 哨兵），不保存最小宽度。
  app.endNavigationDrag();
  assert.equal(app.sidebarCollapsed, true);
  assert.equal(app.sidebarProgress, 0);
  assert.equal(app.navCollapseArmed, false);
  assert.equal(app.splitDragging, false);
  assert.equal(app.navigationRatio, -1);
  assert.equal(app.savedLayouts.length, 0);
  assert.equal(app.sessionSaves, 1);
});

test('dragging only to the min width neither arms nor collapses and saves the new width', () => {
  const app = createHarness();
  app.startNavigationDrag(false);
  app.updateNavigationDrag(-(1061 / 3 - MIN_NAV), false);
  assert.equal(app.navCollapseArmed, false);
  assert.ok(Math.abs(app.navigationRatio - MIN_NAV / 1061) < 0.001);
  app.endNavigationDrag();
  assert.equal(app.sidebarCollapsed, false);
  assert.equal(app.savedLayouts.length, 1);
  assert.ok(Math.abs(app.savedLayouts[0].navigationRatio - MIN_NAV / 1061) < 0.001);
});

test('Escape during an armed drag restores the pre-drag ratio without collapsing', () => {
  const app = createHarness();
  app.startNavigationDrag(false);
  app.updateNavigationDrag(-400, false);
  assert.equal(app.navCollapseArmed, true);
  app.cancelNavigationDrag();
  assert.equal(app.navigationRatio, -1);
  assert.equal(app.navCollapseArmed, false);
  assert.equal(app.splitDragging, false);
  assert.equal(app.sidebarCollapsed, false);
  assert.equal(app.savedLayouts.length, 0);
});

test('arrow left at the min width collapses via keyboard; above it only narrows', () => {
  const atMin = createHarness({ navigationRatio: MIN_NAV / 1061 });
  atMin.adjustSplitByKeyboard('nav', -16);
  assert.equal(atMin.sidebarCollapsed, true);
  assert.equal(atMin.sidebarProgress, 0);

  const above = createHarness();
  above.adjustSplitByKeyboard('nav', -16);
  assert.equal(above.sidebarCollapsed, false);
  assert.ok(above.noteNavigationWidth() < 1061 / 3);
  assert.equal(above.savedLayouts.length, 1);
});

test('Home reaches the min width first, then collapses on the second press', () => {
  const app = createHarness();
  app.setSplitKeyboardLimit('nav', false);
  assert.equal(app.sidebarCollapsed, false);
  assert.ok(Math.abs(app.navigationRatio - MIN_NAV / 1061) < 0.001);
  app.setSplitKeyboardLimit('nav', false);
  assert.equal(app.sidebarCollapsed, true);
  assert.equal(app.sidebarProgress, 0);
});

test('dock handle mounts only for wide non-focus note view with a collapsed sidebar', () => {
  const app = createHarness({ sidebarCollapsed: true, sidebarProgress: 0 });
  assert.equal(app.navDockHandleVisible(), true);
  app.focused = true;
  assert.equal(app.navDockHandleVisible(), false);
  app.focused = false;
  app.topView = 'settings';
  assert.equal(app.navDockHandleVisible(), false);
  app.topView = 'note';
  app.breakpoint = Breakpoint.SM;
  assert.equal(app.navDockHandleVisible(), false);
  app.breakpoint = Breakpoint.LG;
  app.sidebarCollapsed = false;
  assert.equal(app.navDockHandleVisible(), false);
});

test('tapping or keyboard-expanding the dock handle restores the pre-collapse width', () => {
  const app = createHarness({ navigationRatio: 0.3, sidebarCollapsed: true, sidebarProgress: 0 });
  app.expandNavFromDock();
  assert.equal(app.sidebarCollapsed, false);
  assert.equal(app.sidebarProgress, 1);
  assert.equal(app.navigationRatio, 0.3);
  assert.ok(Math.abs(app.noteNavigationWidth() - 1061 * 0.3) < 0.01);
});

test('pulling right past 8vp expands at the min width and follows the finger; release saves', () => {
  const app = createHarness({ navigationRatio: 0.3, sidebarCollapsed: true, sidebarProgress: 0 });
  app.startNavPullOut();
  assert.equal(app.navPulling, true);
  assert.equal(app.splitDragging, true);
  assert.ok(Math.abs(app.navigationRatio - MIN_NAV / 1061) < 0.001);
  assert.equal(app.noteNavigationProgress(), 1);

  app.updateNavPullOut(300);
  assert.equal(app.navCollapseArmed, false);
  const maxNav = clampNavigationWidth(1061, 1061, 2, 2, 1, 0.5);
  assert.ok(Math.abs(app.navigationRatio - maxNav / 1061) < 0.001);

  app.endNavPullOut();
  assert.equal(app.navPulling, false);
  assert.equal(app.sidebarCollapsed, false);
  assert.equal(app.sidebarProgress, 1);
  assert.equal(app.savedLayouts.length, 1);
  assert.ok(Math.abs(app.savedLayouts[0].navigationRatio - maxNav / 1061) < 0.001);
});

test('dragging back past the arm threshold during a dock pull re-collapses on release', () => {
  const app = createHarness({ navigationRatio: 0.3, sidebarCollapsed: true, sidebarProgress: 0 });
  app.startNavPullOut();
  app.updateNavPullOut(-60);
  assert.equal(app.navCollapseArmed, true);
  app.endNavPullOut();
  assert.equal(app.sidebarCollapsed, true);
  assert.equal(app.sidebarProgress, 0);
  assert.equal(app.navPulling, false);
  assert.equal(app.navCollapseArmed, false);
  assert.ok(Math.abs(app.navigationRatio - 0.3) < 0.001);
  assert.equal(app.savedLayouts.length, 0);
});

test('a cancelled dock pull restores the original ratio and stays collapsed', () => {
  const app = createHarness({ navigationRatio: 0.3, sidebarCollapsed: true, sidebarProgress: 0 });
  app.startNavPullOut();
  app.updateNavPullOut(100);
  app.cancelNavPullOut();
  assert.equal(app.navPulling, false);
  assert.equal(app.splitDragging, false);
  assert.equal(app.sidebarCollapsed, true);
  assert.ok(Math.abs(app.navigationRatio - 0.3) < 0.001);
  assert.equal(app.savedLayouts.length, 0);
});

test('armed handle shows a blue ‹ grip and the docked handle is a left-edge half capsule', () => {
  // SplitHandle 待收起态：蓝胶囊 + 「‹」 + 读屏「松手收起目录」。
  assert.match(splitHandleSource, /@Prop collapseArmed: boolean = false;/);
  assert.match(splitHandleSource, /Text\('‹'\)/);
  assert.match(splitHandleSource, /this\.dragging \|\| this\.collapseArmed/);
  assert.match(splitHandleSource, /'松手收起目录'/);

  // NavDockHandle：右向拖出、点按 / 键盘展开、读屏文案、左缘热区。
  assert.match(dockHandleSource, /PanGesture\(\{ fingers: 1, direction: PanDirection\.Right, distance: NAV_DOCK_PULL_VP \}\)/);
  assert.match(dockHandleSource, /KEYCODE_ENTER/);
  assert.match(dockHandleSource, /KEYCODE_SPACE/);
  assert.match(dockHandleSource, /KEYCODE_DPAD_RIGHT/);
  assert.match(dockHandleSource, /KEYCODE_MOVE_END/);
  assert.match(dockHandleSource, /'展开目录栏，目录已收起，按 Enter 或右方向键展开'/);
  assert.match(dockHandleSource, /\.tabStop\(true\)/);
  assert.match(dockHandleSource, /width: Size\.splitTouchHitW/);
  assert.match(dockHandleSource, /height: Size\.navDockH \+ Space\.s4 \* 2/);
  assert.match(dockHandleSource, /borderRadius\(\{ topRight: Radius\.full, bottomRight: Radius\.full \}\)/);
});

test('Index wires the armed state, dock mount, and pull pipeline into the workspace shell', () => {
  assert.match(indexSource, /collapseArmed: this\.navCollapseArmed,/);
  assert.match(indexSource, /dragEnded: \(\): void => \{ this\.endNavigationDrag\(\); \},/);
  assert.match(indexSource, /\.opacity\(this\.navCollapseArmed \? 0\.4 : 1\)/);
  assert.match(indexSource, /expandRequested: \(\): void => \{ this\.expandNavFromDock\(\); \},/);
  assert.match(indexSource, /pullStarted: \(\): void => \{ this\.startNavPullOut\(\); \},/);
  assert.match(indexSource, /pullUpdated: \(offsetX: number\): void => \{ this\.updateNavPullOut\(offsetX\); \},/);
  assert.match(indexSource, /pullEnded: \(\): void => \{ this\.endNavPullOut\(\); \},/);
  assert.match(indexSource, /pullCancelled: \(\): void => \{ this\.cancelNavPullOut\(\); \}/);
  assert.match(indexSource, /\.position\(\{ x: 0, y: '50%' \}\)/);
  assert.match(indexSource, /\.markAnchor\(\{ y: Size\.navDockH \/ 2 \}\)/);
  assert.match(indexSource, /\.opacity\(this\.navPulling \? 0 : 1\)/);
  assert.match(indexSource, /\.id\('nav-dock-handle'\)/);
  // v2.34 34.3：沉浸阅读时不挂载导航停靠把手，条件追加 immersivePane.length === 0。
  assert.match(indexSource, /if \(this\.navDockHandleVisible\(\) && this\.immersivePane\.length === 0\) \{/);
});

test('single-screen drawer closes on blank-area taps through the scrim chain (20.6)', () => {
  // VaultSidebar：页签内容 Stack 挂空白点按回调；onClick 非冒泡系统手势，
  // 行 / 按钮的点击在子级手势竞争中获胜，不会误触发。
  assert.match(vaultSidebarSource, /onSidebarBlankTap: \(\) => void = \(\) => \{\};/);
  assert.match(vaultSidebarSource, /\.onClick\(\(\): void => \{ this\.onSidebarBlankTap\(\); \}\)/);
  // Index：NoteNavigation 把回调接到遮罩同款收起链（单屏收抽屉 + 单横屏收侧栏 +
  // 焦点回汉堡；md / lg 嵌入形态在收起方法的前置守卫里天然 no-op）。
  assert.match(indexSource,
    /onSidebarBlankTap: \(\): void => \{ this\.closeSingleScreenNavigationFromScrim\(\); \}/);
});
