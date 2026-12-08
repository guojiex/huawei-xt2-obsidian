/**
 * test_status_bar_fusion.mjs —— v2.34 34.1 顶部状态栏融合源码断言。
 *
 * 真机几何（三形态状态栏高度、内容色对比）无法在 Node 验证，本测试只锁定工程接线：
 * 1. EntryAbility 随 TYPE_SYSTEM avoidAreaChange 发布 statusBarHeightPx（动态值，禁硬编码）；
 * 2. 根 Stack / 主工作区 / 侧栏 / 图谱 / 启动遮罩双向延伸安全区（TOP+BOTTOM）；
 * 3. Appbar / 侧栏 / 图谱顶栏按 statusBarClearanceVp 显式下让出状态栏几何区；
 * 4. 不允许硬编码状态栏高度（Tokens.statusbarH 是旧原型值，仅设计参考，api_notes AV3）。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const abilitySource = readSourceFile(
  new URL('../../entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url));
const sidebarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const graphSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/KnowledgeGraphPage.ets', import.meta.url));
const maskSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/StartupMask.ets', import.meta.url));
const controllerSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/SystemBarController.ets', import.meta.url));

test('EntryAbility 随 TYPE_SYSTEM 动态发布 statusBarHeightPx 且初始值也发布一次', () => {
  assert.match(abilitySource,
    /window\.AvoidAreaType\.TYPE_SYSTEM[\s\S]{0,160}publishStatusBarInset/,
    'avoidAreaChange 必须在 TYPE_SYSTEM 分支发布顶部 inset');
  assert.match(abilitySource,
    /getWindowAvoidArea\(window\.AvoidAreaType\.TYPE_SYSTEM\)/,
    'onWindowStageCreate 必须读一次初始 TYPE_SYSTEM 区域');
  assert.match(abilitySource, /setOrCreate\('statusBarHeightPx'/,
    '必须以 statusBarHeightPx 键发布到 AppStorage');
});

test('Index 根 Stack 与各主表面双向延伸安全区（TOP+BOTTOM）', () => {
  const dualEdge = /expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/g;
  const dualCount = (indexSource.match(dualEdge) || []).length;
  // 根 Stack、NoteWorkspaceContent、单屏抽屉、单屏遮罩、常驻侧栏、Shell 根、次级页 Column = 7 处。
  assert.ok(dualCount >= 7, `Index 双向延伸点应 >=7，实际 ${dualCount}`);
  assert.match(indexSource, /@StorageProp\('statusBarHeightPx'\)\s+statusBarHeightPx:\s*number\s*=\s*0/,
    'Index 必须消费动态状态栏高度');
  assert.match(indexSource, /private statusBarClearanceVp\(\):\s*number\s*\{\s*return px2vp\(Math\.max\(0,\s*this\.statusBarHeightPx\)\)/,
    '状态栏避让必须由动态 px 经 px2vp 换算');
});

test('Appbar 高度叠加状态栏避让且顶部 padding 下让控件', () => {
  assert.match(indexSource,
    /\.height\(this\.appbarHeightVp\(\)\s*\+\s*this\.statusBarClearanceVp\(\)\)/,
    'Appbar 高度必须叠加 statusBarClearanceVp');
  assert.match(indexSource, /top:\s*this\.statusBarClearanceVp\(\)/,
    'Appbar padding.top 必须下让出状态栏');
});

test('VaultSidebar 顶部 margin 叠加动态避让且表面双向延伸', () => {
  assert.match(sidebarSource, /@StorageProp\('statusBarHeightPx'\)/, '侧栏必须消费动态状态栏高度');
  assert.match(sidebarSource,
    /top:\s*\(this\.compact \? Space\.s2 : Space\.s3\)\s*\+\s*this\.statusBarClearanceVp\(\)/,
    '库切换器顶部 margin 必须叠加状态栏避让');
  assert.match(sidebarSource,
    /expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/,
    '侧栏表面必须双向延伸');
});

test('KnowledgeGraphPage 两个顶栏 padding.top 叠加避让且根表面双向延伸', () => {
  assert.match(graphSource, /@StorageProp\('statusBarHeightPx'\)/, '图谱页必须消费动态状态栏高度');
  const topPaddingCount = (graphSource.match(
    /top:\s*Space\.s3\s*\+\s*this\.statusBarClearanceVp\(\)/g) || []).length;
  assert.equal(topPaddingCount, 2, '星图 / 简洁两个顶栏都必须叠加状态栏避让');
  assert.match(graphSource,
    /\.id\('graph-page'\)[\s\S]{0,200}expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/,
    '图谱根表面必须双向延伸');
});

test('StartupMask 背景双向延伸（启动遮罩与屏保铺满状态栏）', () => {
  assert.match(maskSource,
    /expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/,
    '启动遮罩必须双向延伸');
});

test('顶部系统状态栏避让只用动态值，禁止引用设计参考常量 statusbarH', () => {
  // 背景：Tokens.Size.statusbarH=28 是旧原型的应用内底部状态条行高（Index.Statusbar 字数条仍合法使用），
  // 但 api_notes AV3 明令它不得当作真实系统状态栏高度。因此只锁定「顶部避让路径」不得引用它。
  const clearanceBlock = (source) => {
    const match = source.match(/private statusBarClearanceVp\(\)[\s\S]{0,160}/);
    return match === null ? '' : match[0];
  };
  for (const [name, source] of [['Index', indexSource], ['VaultSidebar', sidebarSource],
    ['KnowledgeGraphPage', graphSource]]) {
    assert.ok(!/statusbarH/.test(clearanceBlock(source)),
      `${name} 的 statusBarClearanceVp 只能读动态 statusBarHeightPx，禁止 statusbarH（AV3）`);
  }
  // 非 Index 表面（侧栏 / 图谱 / 遮罩）整体不得出现该常量，它们没有应用内底部状态条。
  for (const [name, source] of [['VaultSidebar', sidebarSource],
    ['KnowledgeGraphPage', graphSource], ['StartupMask', maskSource]]) {
    assert.ok(!/statusbarH/.test(source), `${name} 无应用内状态条，不应引用 statusbarH`);
  }
});

test('SystemBarController 纯逻辑层不 import 任何 @kit 真机 SDK（vm 可测边界）', () => {
  assert.ok(!/^\s*import\s+.*@kit\./m.test(controllerSource),
    '控制器必须保持零 SDK import，真机适配在 SystemBarDevice.ets');
});
