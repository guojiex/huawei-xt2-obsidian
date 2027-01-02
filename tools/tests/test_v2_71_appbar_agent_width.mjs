import assert from 'node:assert/strict';
import test from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const tokens = readSourceFile(new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));
const agentKitSlot = readSourceFile(
  new URL('../../entry/src/main/ets/components/AgentKitSlot.ets', import.meta.url));
const appbarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceAppbar.ets', import.meta.url));

function classNumber(className, name) {
  const start = tokens.indexOf(`export class ${className} {`);
  assert.ok(start >= 0, `Tokens.ets must declare ${className}`);
  const end = tokens.indexOf('\n}', start);
  const block = tokens.slice(start, end);
  const match = block.match(new RegExp(`static readonly ${name}:\\s*number\\s*=\\s*(\\d+)`));
  assert.ok(match, `${className}.${name} must be a numeric token`);
  return Number(match[1]);
}

const Space = {
  s1: classNumber('Space', 's1'),
  s2: classNumber('Space', 's2'),
  s6: classNumber('Space', 's6')
};
const Size = { touch: classNumber('Size', 'touch') };
assert.deepEqual(Space, { s1: 4, s2: 8, s6: 24 });
assert.equal(Size.touch, 48);

const methodStart = index.indexOf('  private agentEntrySlotWidth(): number {');
assert.ok(methodStart >= 0, 'Index.ets must declare agentEntrySlotWidth()');
const methodEnd = index.indexOf('\n  private noteNavigationProgress()', methodStart);
assert.ok(methodEnd > methodStart, 'could not delimit agentEntrySlotWidth()');
const methodSource = index.slice(methodStart, methodEnd).trim();

const harnessCode = transformSync(`
class AgentWidthHarness {
  ${methodSource}
}
module.exports = AgentWidthHarness;
`, { loader: 'ts', format: 'cjs' }).code;
const harnessModule = { exports: {} };
vm.runInContext(harnessCode, vm.createContext({
  module: harnessModule,
  exports: harnessModule.exports,
  Space,
  Size,
  Math
}));
const AgentWidthHarness = harnessModule.exports;

function slotWidth(contentWidth, singleScreen = false) {
  const harness = new AgentWidthHarness();
  harness.noteContentWidth = () => contentWidth;
  harness.isSingleScreenLayout = () => singleScreen;
  return harness.agentEntrySlotWidth();
}

const MAX = Size.touch * 2 + Space.s6;
const MIN = Size.touch;

function layout(contentWidth, singleScreen = false) {
  const fixedButtons = Size.touch * (singleScreen ? 3 : 5);
  const overhead = Space.s1 * 2 + Space.s1 * 2
    + (singleScreen ? Space.s1 : Space.s2) * 2;
  const slot = slotWidth(contentWidth, singleScreen);
  return {
    fixedButtons,
    overhead,
    slot,
    title: contentWidth - fixedButtons - overhead - slot
  };
}

test('BE-01 宽度方法从真实 token 推导，无新增散写数值，随宽度与断点实时求值', () => {
  const code = methodSource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  assert.match(code, /this\.noteContentWidth\(\)/, '预算必须读顶栏实际内容宽度');
  assert.match(code, /this\.isSingleScreenLayout\(\)/, '预算必须区分单屏与非单屏');
  assert.match(code, /Size\.touch \* 2 \+ Space\.s6/, '宽度上限用既有 token 表达');
  assert.match(code, /Space\.s2/, '非单屏库名外边距用既有 Space.s2');
  assert.match(code, /Space\.s1/, '顶栏内距与槽位外边距用既有 Space.s1');
  const numericLiterals = code.match(/\b\d+\b/g) ?? [];
  const allowed = new Set(['0', '2', '3']);
  assert.ok(numericLiterals.every((value) => allowed.has(value)),
    `宽度方法只允许比例系数（2/3）与 0，不应出现散写 vp：${numericLiterals.join(', ')}`);
  assert.equal(MAX, 120);
  assert.equal(MIN, 48);
});

test('BE-01 三折叠 sm/md/lg 与单屏代表宽度：固定按钮不溢出，库名保留 ≥48vp', () => {
  // 内容宽度 = 窗口宽度 - 当前展开的侧栏；三屏/单屏取同一套 noteContentWidth() 输入。
  const cases = [
    { label: 'lg 三屏 1107', width: 738, single: false },
    { label: 'md 三屏 712', width: 441, single: false },
    { label: 'md 600 最窄三屏', width: 372, single: false },
    { label: 'sm 单屏 351', width: 351, single: true }
  ];
  for (const item of cases) {
    const value = layout(item.width, item.single);
    assert.ok(value.slot >= MIN && value.slot <= MAX,
      `${item.label}: Agent 槽位 ${value.slot} 必须夹在 48..120`);
    assert.equal(value.fixedButtons + value.overhead + value.slot + value.title, item.width);
    assert.ok(value.title >= Size.touch,
      `${item.label}: 库名只剩 ${value.title}vp，必须保留至少 48vp`);
  }
  assert.equal(slotWidth(738, false), 120);
  assert.equal(slotWidth(441, false), 120);
  assert.equal(slotWidth(372, false), 52);
  assert.equal(layout(372, false).title, 48);
  assert.equal(slotWidth(351, true), 120);
  assert.equal(layout(351, true).title, 63);
});

test('BE-01 宽度预算单调、有界，到下限后不再压缩；边界处仍不溢出', () => {
  for (const singleScreen of [false, true]) {
    let previous = Infinity;
    for (let width = 1600; width >= (singleScreen ? 264 : 368); width -= 1) {
      const value = slotWidth(width, singleScreen);
      assert.ok(value <= previous + 1e-9, `width=${width}: 倍率必须随可用宽度单调收缩`);
      assert.ok(value >= MIN && value <= MAX, `width=${width}: 越出 48..120`);
      assert.ok(value === MIN || value === MAX
        || Math.abs(value - (width - (singleScreen ? 216 : 320))) < 1e-9,
        `width=${width}: 收缩段应逐 vp 让出 Agent 槽位`);
      assert.ok(layout(width, singleScreen).title >= Size.touch,
        `width=${width}: 常见可达宽度内库名至少 48vp`);
      previous = value;
    }
    assert.equal(slotWidth(singleScreen ? 264 : 368, singleScreen), MIN);
    assert.equal(slotWidth(1600, singleScreen), MAX);
  }
  // 非单屏为 5 个 48vp 固定按钮、8vp 内距、16vp 库名外边距、8vp 槽位外边距和最小槽位留位。
  assert.equal(Size.touch * 5 + Space.s1 * 2 + Space.s1 * 2 + Space.s2 * 2 + MIN, 320);
  // 单屏无 Git / 分享，只剩 3 个固定按钮，库名外边距为 s1。
  assert.equal(Size.touch * 3 + Space.s1 * 2 + Space.s1 * 2 + Space.s1 * 2 + MIN, 216);
});

test('BE-01 Appbar：Agent 槽位有界并裁剪，位置、门控和其它按钮保持', () => {
  const appbar = appbarSource;
  assert.ok(appbar.includes('struct WorkspaceAppbar'), 'WorkspaceAppbar must exist');

  const slotPattern = /Row\(\) \{\s*this\.agentSlot\(\)\s*\}\s*\.width\(this\.agentSlotWidth\)\s*\.clip\(true\)\s*\.margin\(\{ left: Space\.s1, right: Space\.s1 \}\)/;
  assert.match(appbar, slotPattern,
    'Agent 槽位必须显式用预算宽度并裁剪，系统组件未约束的占位不得挤掉后续按钮');
  assert.match(appbar, /if \(this\.showAgentSlot\) \{\s*Row\(\) \{[\s\S]*?this\.agentSlotWidth/,
    'Agent 入口门控不变，宽度约束仅在既有门控内生效');
  assert.match(index, /showAgentSlot: this\.showXiaoyiDialogEntry && this\.agentKitSlotBuilder !== null,/);
  assert.match(index, /agentSlotWidth: this\.agentEntrySlotWidth\(\),/);
  assert.match(index, /if \(this\.agentKitSlotBuilder !== null\) \{\s*this\.agentKitSlotBuilder\.builder\(this\.xiaoyiDialogClosed\)\s*\}/);

  const slotAt = appbar.search(slotPattern);
  const gitAt = appbar.indexOf('this.gitSyncButton()');
  const shareAt = appbar.indexOf("this.IconButton('share'");
  const layoutAt = appbar.indexOf('this.workspaceLayoutButton()');
  const moreAt = appbar.indexOf('this.moreMenuButton()');
  assert.ok(slotAt > 0 && slotAt < gitAt && gitAt < shareAt && shareAt < layoutAt && layoutAt < moreAt,
    '顶栏顺序必须保持 Agent → Git 同步 → 分享 → 布局 → 更多');
  assert.match(appbar,
    /if \(this\.showGitSync\) \{\s*this\.gitSyncButton\(\)\s*\}/,
    'Git 同步按钮既有门控与入口不得改动');
  assert.match(index, /showGitSync: GIT_ENTRY_UI_ENABLED && VaultRegistry\.get\(\)\.currentIsGitVault\(\),/);
  assert.match(appbar,
    /if \(this\.showShare\) \{\s*this\.IconButton\('share'[\s\S]*?this\.onShareNote\(\);/,
    '分享按钮的当前笔记门控和动作不得改动');
  assert.match(index, /showShare: this\.activeFilePath\(\)\.length > 0,/);
  assert.match(index, /onShareNote: \(\): void => \{ this\.shareFlowApi\?\.openShareNoteDialog\(\); \},/);
  assert.match(appbar,
    /if \(!this\.singleScreen\) \{[\s\S]*?this\.gitSyncButton\(\)[\s\S]*?this\.IconButton\('share'/,
    '单屏仍按原规则隐藏 Git 同步和分享');
  assert.match(appbar, /Text\(this\.title\)[\s\S]*?\.layoutWeight\(1\)[\s\S]*?\.maxLines\(1\)[\s\S]*?\.textOverflow\(\{ overflow: TextOverflow\.Ellipsis \}\)/,
    '库名保持 layoutWeight(1) 单行省略，不被 Agent 槽位挤掉布局权重');
  assert.match(index, /title: this\.appBarTitle\(\),/);
});

test('BE-01 只改槽位外层，不改小艺平台组件与 Agent 能力', () => {
  assert.doesNotMatch(agentKitSlot, /\.width\(/, 'AgentKitSlot 内的平台组件不新增尺寸选项');
  assert.doesNotMatch(methodSource, /queryText|agentId|controller|options\.title/,
    '宽度预算不得改写小艺组件的标题、输入或控制器配置');
  assert.match(agentKitSlot, /title: 'Agent 对话'/);
  assert.match(agentKitSlot, /controller: this\.controller/);
  assert.match(agentKitSlot, /this\.controller\.on\('agentDialogClosed', this\.dialogClosedListener\)/);
  assert.match(agentKitSlot, /onError: \(error: BusinessError\): void => \{/);
});
