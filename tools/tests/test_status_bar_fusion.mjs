/**
 * test_status_bar_fusion.mjs —— 顶部状态栏融合源码断言。
 *
 * v2.34 34.1 初版锁定接线；v2.42 顶部双重避让修复后按新语义改写：
 * - 真机几何（三形态状态栏高度、内容色对比）无法在 Node 验证，本测试只锁定工程接线。
 * 1. EntryAbility 随 TYPE_SYSTEM avoidAreaChange 发布 statusBarHeightPx（动态值，禁硬编码）；
 * 2. 根 Stack / 主工作区 / 侧栏 / 图谱 / 启动遮罩双向延伸安全区（TOP+BOTTOM），铺色表面不减少；
 * 3. Appbar / 侧栏 / 图谱顶栏的 Builder 表达式仍引用 statusBarClearanceVp，但该方法已按
 *    AppStorage('systemBarsImmersive') 门控：常显 return 0（默认安全区单独负责）、沉浸才 px2vp；
 * 4. 不允许硬编码状态栏高度（Tokens.statusbarH 是旧原型值，仅设计参考，api_notes AV3）；
 * 5. v2.42：systemBarsImmersive 发布链（EntryAbility 初始 false + DeviceSystemBarPort 回调接线）。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const immersiveOverlaySource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceImmersiveOverlay.ets', import.meta.url));
const appbarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceAppbar.ets', import.meta.url));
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
const deviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/SystemBarDevice.ets', import.meta.url));

/** 抽取某个 ETS 文件里 statusBarClearanceVp 方法体（含上方 240 字符注释也一并纳入检查）。 */
const clearanceBlock = (source) => {
  const match = source.match(/private statusBarClearanceVp\(\)[\s\S]{0,220}/);
  return match === null ? '' : match[0];
};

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

test('v2.42：EntryAbility 发布初始 systemBarsImmersive=false 并经端口回调持续更新', () => {
  assert.match(abilitySource, /setOrCreate\('systemBarsImmersive',\s*false\)/,
    '初始化控制器前必须先发布初始沉浸态 false（首帧门控有值）');
  assert.match(abilitySource, /new DeviceSystemBarPort\(this\.mainWindow,\s*\(immersive:\s*boolean\)/,
    'DeviceSystemBarPort 必须注入沉浸态回调');
  assert.match(abilitySource, /setOrCreate\('systemBarsImmersive',\s*immersive\)/,
    '回调必须把沉浸态写回 AppStorage(systemBarsImmersive)');
  assert.match(deviceSource, /onImmersiveChange\(immersive:\s*boolean\):\s*void/,
    'DeviceSystemBarPort 必须实现 SystemBarPort.onImmersiveChange');
  assert.match(controllerSource, /onImmersiveChange\?\(immersive:\s*boolean\):\s*void/,
    'SystemBarPort 接口必须声明可选 onImmersiveChange（保持 fake 可不实现）');
});

test('Index 根 Stack 与各主表面双向延伸安全区（TOP+BOTTOM，v2.42 铺色表面不减少）', () => {
  const dualEdge = /expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/g;
  const dualCount = (indexSource.match(dualEdge) || []).length;
  // 根 Stack、NoteWorkspaceContent、单屏抽屉、单屏遮罩、常驻侧栏、Shell 根、次级页 Column = 7 处。
  assert.ok(dualCount >= 7, `Index 双向延伸点应 >=7，实际 ${dualCount}`);
  assert.match(indexSource, /@StorageProp\('statusBarHeightPx'\)\s+statusBarHeightPx:\s*number\s*=\s*0/,
    'Index 必须消费动态状态栏高度');
});

test('v2.42：三个消费组件的 statusBarClearanceVp 都按 systemBarsImmersive 门控（常显 0 / 沉浸动态值）', () => {
  for (const [name, source] of [['Index', indexSource], ['VaultSidebar', sidebarSource],
    ['KnowledgeGraphPage', graphSource]]) {
    const block = clearanceBlock(source);
    assert.match(block, /if\s*\(!this\.systemBarsImmersive\)\s*\{\s*return 0;\s*\}/,
      `${name} 的 statusBarClearanceVp 必须在非沉浸态返回 0（默认安全区单独负责）`);
    assert.match(block, /return px2vp\(Math\.max\(0,\s*this\.statusBarHeightPx\)\)/,
      `${name} 的沉浸态避让仍必须由动态 px 经 px2vp 换算（禁硬编码）`);
    assert.match(source, /@StorageProp\('systemBarsImmersive'\)\s+systemBarsImmersive:\s*boolean\s*=\s*false/,
      `${name} 必须以 @StorageProp 消费 systemBarsImmersive 且初值 false`);
  }
});

test('Appbar 高度 / padding 与沉浸浮层表达式仍引用 statusBarClearanceVp（门控值自动回落）', () => {
  assert.match(indexSource, /appbarHeight: this\.appbarHeightVp\(\),/);
  assert.match(appbarSource,
    /\.height\(this\.appbarHeight\s*\+\s*this\.statusBarClearance\)/,
    'Appbar 高度表达式不变（常显 clearance=0 时自然回落到 appbarHeightVp）');
  assert.match(appbarSource, /top:\s*this\.statusBarClearance/,
    'Appbar padding.top 表达式不变');
  assert.match(indexSource, /statusBarClearance: this\.statusBarClearanceVp\(\),/);
  assert.match(indexSource, /statusBarClearance:\s*this\.statusBarClearanceVp\(\)/,
    'Index 适配层仍把 statusBarClearanceVp 传给沉浸浮层');
  assert.match(immersiveOverlaySource, /\.margin\(\{\s*top:\s*this\.statusBarClearance\s*\+\s*Space\.s2\s*\}\)/,
    '沉浸阅读浮动胶囊 margin 仍引用传入的 statusBarClearance');
});

test('VaultSidebar 顶部 margin 表达式与双向延伸保留（门控后常显只剩基准间距）', () => {
  assert.match(sidebarSource, /@StorageProp\('statusBarHeightPx'\)/, '侧栏必须消费动态状态栏高度');
  assert.match(sidebarSource,
    /top:\s*\(this\.compact \? Space\.s2 : Space\.s3\)\s*\+\s*this\.statusBarClearanceVp\(\)/,
    '库切换器顶部 margin 表达式不变（常显 clearance=0 时只剩 Space.s2/s3）');
  assert.match(sidebarSource,
    /expandSafeArea\(\[SafeAreaType\.SYSTEM\],\s*\[SafeAreaEdge\.TOP,\s*SafeAreaEdge\.BOTTOM\]\)/,
    '侧栏表面必须双向延伸');
});

test('KnowledgeGraphPage 两个顶栏表达式与根表面双向延伸保留', () => {
  assert.match(graphSource, /@StorageProp\('statusBarHeightPx'\)/, '图谱页必须消费动态状态栏高度');
  const topPaddingCount = (graphSource.match(
    /top:\s*Space\.s3\s*\+\s*this\.statusBarClearanceVp\(\)/g) || []).length;
  assert.equal(topPaddingCount, 2, '星图 / 简洁两个顶栏表达式都必须保留 statusBarClearanceVp');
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
