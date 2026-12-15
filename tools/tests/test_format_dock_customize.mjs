import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { test } from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const policyPath = new URL('../../entry/src/main/ets/model/FormatDockPolicy.ets', import.meta.url);
const policySource = fs.readFileSync(policyPath, 'utf8');
const code = transformSync(`${policySource.replace(/^export /gm, '')}\nmodule.exports = {
  DEFAULT_FORMAT_DOCK_ACTIONS,
  ALL_FORMAT_DOCK_ACTIONS,
  formatDockActionLabel,
  isFormatDockActionId,
  normalizeFormatDockActions,
  readFormatDockActions,
  writeFormatDockActions,
  reorderFormatDockActions,
  toggleFormatDockActionVisibility,
  formatDockSettingRows,
  formatDockActionVisualKind,
  formatDockActionGlyph,
  formatDockActionIconName
};`, {
  loader: 'ts',
  format: 'cjs'
}).code;

const module = { exports: {} };
vm.runInContext(code, vm.createContext({ module, exports: module.exports, JSON }));
const Policy = module.exports;

// esbuild 产物里的数组字面量仍属于 vm realm，deepStrictEqual 会因原型不同报
// 「same structure but not reference-equal」；JSON 往返把结果落到宿主 realm 再比较。
function host(value) {
  return JSON.parse(JSON.stringify(value));
}

test('default and full action lists are the same seven ids in factory order', () => {
  assert.deepEqual(host(Policy.DEFAULT_FORMAT_DOCK_ACTIONS),
    ['bold', 'italic', 'list', 'task', 'table', 'image', 'camera']);
  assert.deepEqual(host(Policy.ALL_FORMAT_DOCK_ACTIONS), host(Policy.DEFAULT_FORMAT_DOCK_ACTIONS));
});

test('isFormatDockActionId only accepts the seven known ids', () => {
  for (const id of Policy.ALL_FORMAT_DOCK_ACTIONS) {
    assert.equal(Policy.isFormatDockActionId(id), true);
  }
  assert.equal(Policy.isFormatDockActionId('Aa'), false);
  assert.equal(Policy.isFormatDockActionId('underline'), false);
  assert.equal(Policy.isFormatDockActionId(''), false);
});

test('labels cover all seven ids with Chinese names', () => {
  const expected = {
    bold: '粗体',
    italic: '斜体',
    list: '无序列表',
    task: '待办',
    table: '表格',
    image: '插入图片',
    camera: '拍照'
  };
  for (const id of Policy.ALL_FORMAT_DOCK_ACTIONS) {
    assert.equal(Policy.formatDockActionLabel(id), expected[id]);
  }
  assert.equal(Policy.formatDockActionLabel('unknown'), '');
});

test('v2.46 visual kind splits the seven ids into three text glyphs and four icons', () => {
  const glyphIds = Policy.ALL_FORMAT_DOCK_ACTIONS
    .filter((id) => Policy.formatDockActionVisualKind(id) === 'glyph');
  const iconIds = Policy.ALL_FORMAT_DOCK_ACTIONS
    .filter((id) => Policy.formatDockActionVisualKind(id) === 'icon');
  assert.deepEqual(host(glyphIds), ['bold', 'italic', 'list']);
  assert.deepEqual(host(iconIds), ['task', 'table', 'image', 'camera']);
  // 只返回两个具名字面量，无第三种形态
  for (const id of Policy.ALL_FORMAT_DOCK_ACTIONS) {
    assert.ok(['glyph', 'icon'].includes(Policy.formatDockActionVisualKind(id)));
  }
});

test('v2.46 glyph literals match the FormatDockPanel Text inputs (B/I/≡)', () => {
  assert.equal(Policy.formatDockActionGlyph('bold'), 'B');
  assert.equal(Policy.formatDockActionGlyph('italic'), 'I');
  assert.equal(Policy.formatDockActionGlyph('list'), '≡');
});

test('v2.46 icon names reuse existing Icons pathOf names, table maps to plus', () => {
  assert.equal(Policy.formatDockActionIconName('task'), 'task');
  // 表格在编辑格式栏现状就是 plus 图标，设置行必须同款，不引入新资源
  assert.equal(Policy.formatDockActionIconName('table'), 'plus');
  assert.equal(Policy.formatDockActionIconName('image'), 'image');
  assert.equal(Policy.formatDockActionIconName('camera'), 'camera');
});

test('normalize drops unknown ids, dedupes while keeping first-seen order', () => {
  assert.deepEqual(
    host(Policy.normalizeFormatDockActions(['task', 'bold', 'nope', 'task', 'camera', ''])),
    ['task', 'bold', 'camera']
  );
});

test('normalize preserves the empty array as a legal all-hidden state', () => {
  assert.deepEqual(host(Policy.normalizeFormatDockActions([])), []);
});

test('read falls back to defaults when the key is missing, empty, corrupt, or non-array', () => {
  const expected = host(Policy.DEFAULT_FORMAT_DOCK_ACTIONS);
  assert.deepEqual(host(Policy.readFormatDockActions(() => '')), expected);
  assert.deepEqual(host(Policy.readFormatDockActions(() => '{broken')), expected);
  assert.deepEqual(host(Policy.readFormatDockActions(() => '{"a":1}')), expected);
  assert.deepEqual(host(Policy.readFormatDockActions(() => '123')), expected);
  assert.deepEqual(host(Policy.readFormatDockActions(() => { throw new Error('read failed'); })),
    expected);
});

test('read accepts a persisted visible-ordered array and normalizes it', () => {
  const persisted = JSON.stringify(['camera', 'bold', 'ghost', 'bold', 'task']);
  assert.deepEqual(host(Policy.readFormatDockActions(() => persisted)), ['camera', 'bold', 'task']);
});

test('read treats an empty persisted array as all hidden instead of defaulting', () => {
  assert.deepEqual(host(Policy.readFormatDockActions(() => '[]')), []);
});

test('write serializes the normalized list and reports success through the injected sink', () => {
  let written = null;
  const ok = Policy.writeFormatDockActions(['bold', 'bold', 'bogus'], (value) => { written = value; });
  assert.equal(ok, true);
  assert.equal(written, JSON.stringify(['bold']));
});

test('write returns false when the sink throws', () => {
  const ok = Policy.writeFormatDockActions(['bold'], () => { throw new Error('disk full'); });
  assert.equal(ok, false);
});

test('reorder moves by index (ForEach.onMove semantics) and never mutates the input', () => {
  // 先删 from 再插到 to：把索引 2 的 list 移到索引 0
  const input = ['bold', 'italic', 'list'];
  assert.deepEqual(host(Policy.reorderFormatDockActions(input, 2, 0)),
    ['list', 'bold', 'italic']);
  // 反向：索引 0 移到索引 2
  assert.deepEqual(host(Policy.reorderFormatDockActions(input, 0, 2)),
    ['italic', 'list', 'bold']);
  // 输入数组不被修改
  assert.deepEqual(host(input), ['bold', 'italic', 'list']);
});

test('toggle visibility：显示按全量七行相对位置插回，隐藏过滤，已可见返回 null', () => {
  // 已可见 → null（调用方不保存）。
  assert.equal(Policy.toggleFormatDockActionVisibility(['bold', 'image'], 'bold', true), null);
  // 显示 table：按 ALL_FORMAT_DOCK_ACTIONS（bold/italic/list/task/table/image/camera）
  // 的相对位置插回现有项之间。
  assert.deepEqual(
    host(Policy.toggleFormatDockActionVisibility(['bold', 'image'], 'table', true)),
    ['bold', 'table', 'image']);
  // 显示 camera（出厂序列末尾）→ 追加。
  assert.deepEqual(
    host(Policy.toggleFormatDockActionVisibility(['bold'], 'camera', true)),
    ['bold', 'camera']);
  // 隐藏 → 过滤；不存在时返回等价空/拷贝。
  assert.deepEqual(
    host(Policy.toggleFormatDockActionVisibility(['bold', 'image'], 'image', false)),
    ['bold']);
  assert.deepEqual(
    host(Policy.toggleFormatDockActionVisibility(['bold'], 'image', false)),
    ['bold']);
  // 输入不被修改。
  const input = ['bold', 'image'];
  Policy.toggleFormatDockActionVisibility(input, 'table', true);
  assert.deepEqual(host(input), ['bold', 'image']);
});

test('reorder is a no-op copy when indices are equal, out of range, or the list is empty', () => {
  const input = ['bold', 'italic'];
  assert.deepEqual(host(Policy.reorderFormatDockActions(input, 1, 1)), ['bold', 'italic']);
  assert.deepEqual(host(Policy.reorderFormatDockActions(input, -1, 0)), ['bold', 'italic']);
  assert.deepEqual(host(Policy.reorderFormatDockActions(input, 0, 5)), ['bold', 'italic']);
  assert.deepEqual(host(Policy.reorderFormatDockActions([], 0, 0)), []);
  // no-op 也返回拷贝而非原引用
  assert.notEqual(Policy.reorderFormatDockActions(input, 1, 1), input);
});

test('formatDockSettingRows lists visible preference-ordered rows first and hidden rows sunk', () => {
  // 全可见：行序即偏好序，全部 visible
  const all = Policy.formatDockSettingRows(['camera', 'bold', 'list', 'task', 'italic', 'image', 'table']);
  assert.equal(all.length, 7);
  assert.deepEqual(host(all.map((r) => r.id)),
    ['camera', 'bold', 'list', 'task', 'italic', 'image', 'table']);
  assert.ok(all.every((r) => r.visible === true));

  // 部分可见：可见项按偏好序在前，隐藏项按出厂序沉底
  const partial = Policy.formatDockSettingRows(['task', 'bold']);
  assert.deepEqual(host(partial), [
    { id: 'task', visible: true },
    { id: 'bold', visible: true },
    { id: 'italic', visible: false },
    { id: 'list', visible: false },
    { id: 'table', visible: false },
    { id: 'image', visible: false },
    { id: 'camera', visible: false }
  ]);

  // 全隐藏：七行全部 visible:false 且按出厂序
  const none = Policy.formatDockSettingRows([]);
  assert.equal(none.length, 7);
  assert.ok(none.every((r) => r.visible === false));
  assert.deepEqual(host(none.map((r) => r.id)), host(Policy.ALL_FORMAT_DOCK_ACTIONS));
});

test('formatDockSettingRows filters unknown ids instead of leaking them into rows', () => {
  const rows = Policy.formatDockSettingRows(['ghost', 'bold', 'bold', 'nope']);
  assert.deepEqual(host(rows.map((r) => r.id)),
    ['bold', 'italic', 'list', 'task', 'table', 'image', 'camera']);
  assert.equal(rows[0].visible, true);
  assert.ok(rows.slice(1).every((r) => r.visible === false));
});

// ── 接线锁定：偏好键、ForEach 序列渲染、设置页 props / 回调必须在位 ──
const storeSource = fs.readFileSync(
  new URL('../../entry/src/main/ets/model/EditorPreferenceStore.ets', import.meta.url), 'utf8');
const panelSource = fs.readFileSync(
  new URL('../../entry/src/main/ets/components/FormatDockPanel.ets', import.meta.url), 'utf8');
const indexSource = fs.readFileSync(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
const settingsSource = fs.readFileSync(
  new URL('../../entry/src/main/ets/components/SettingsView.ets', import.meta.url), 'utf8');
const iconsSource = fs.readFileSync(
  new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url), 'utf8');

test('preference store persists under format_dock_actions in the shared editor store', () => {
  assert.match(storeSource, /FORMAT_DOCK_ACTIONS_KEY: string = 'format_dock_actions'/);
  assert.match(storeSource, /formatDockActions\(\): FormatDockActionId\[\]/);
  assert.match(storeSource, /saveFormatDockActions\(actions: string\[\]\): boolean/);
});

test('format dock renders the user sequence via ForEach while Aa stays fixed first', () => {
  assert.match(panelSource, /@Prop formatDockActions: FormatDockActionId\[\] = DEFAULT_FORMAT_DOCK_ACTIONS\.slice\(\)/);
  assert.match(panelSource, /ForEach\(this\.formatDockActions/);
  // Aa 菜单触发器（Text('Aa') + bindPopup）在 ForEach 之外，固定首位
  const aaIndex = panelSource.indexOf("Text('Aa')");
  const forEachIndex = panelSource.indexOf('ForEach(this.formatDockActions');
  assert.ok(aaIndex >= 0 && forEachIndex > aaIndex, 'Aa must remain before the customizable ForEach');
  // 三门控保留
  assert.match(panelSource, />= 280/);
  assert.match(panelSource, /this\.experienceMode === 'simple'/);
  assert.match(panelSource, /this\.paneFilePath\(pane\)\.length > 0/);
});

test('index holds the visible-ordered state and wires panel plus settings callbacks', () => {
  assert.match(indexSource, /@State formatDockActions: FormatDockActionId\[\] = DEFAULT_FORMAT_DOCK_ACTIONS\.slice\(\)/);
  assert.match(indexSource, /formatDockActions: this\.formatDockActions,/);
  assert.match(indexSource, /private setFormatDockActionVisible\(id: FormatDockActionId, visible: boolean\): void/);
  // v2.39：箭头 move 方法废除，改为索引式 reorder
  assert.match(indexSource, /private reorderFormatDockAction\(from: number, to: number\): void/);
  assert.match(indexSource, /reorderFormatDockActions\(this\.formatDockActions, from, to\)/);
  assert.match(indexSource, /private resetFormatDockActions\(\): void/);
  assert.match(indexSource, /onFormatDockActionVisibleChange: \(id: FormatDockActionId, visible: boolean\)/);
  assert.match(indexSource, /onFormatDockActionReorder: \(from: number, to: number\)/);
  assert.match(indexSource, /onFormatDockReset: \(\): void/);
  // 旧箭头符号不得残留
  assert.doesNotMatch(indexSource, /moveFormatDockAction/);
  assert.doesNotMatch(indexSource, /onFormatDockActionMove/);
});

test('settings renders preference-ordered draggable visible rows with handles, no arrow buttons', () => {
  assert.match(settingsSource, /@Prop formatDockActions: FormatDockActionId\[\]/);
  // v2.39：行序由 Policy 纯函数推导（可见在前可拖、隐藏沉底），不再固定遍历出厂全集
  assert.match(settingsSource, /formatDockSettingRows\(this\.formatDockActions\)/);
  assert.match(settingsSource, /this\.GroupTitle\('格式栏'\)/);
  assert.match(settingsSource, /id\('settings-format-dock-reset'\)/);
  assert.match(settingsSource, /id\('settings-format-dock-toggle-' \+ row\.id\)/);
  // 拖拽契约：ForEach.onMove + 手柄 id + reorder 回调
  assert.match(settingsSource, /\.onMove\(\(from: number, to: number\): void/);
  assert.match(settingsSource, /id\('settings-format-dock-handle-' \+ row\.id\)/);
  assert.match(settingsSource, /this\.onFormatDockActionReorder\(from, to\)/);
  assert.match(settingsSource, /Icon\('dragHandle'/);
  // 旧上下箭头契约全部废除
  assert.doesNotMatch(settingsSource, /settings-format-dock-up-/);
  assert.doesNotMatch(settingsSource, /settings-format-dock-down-/);
  assert.doesNotMatch(settingsSource, /ForEach\(ALL_FORMAT_DOCK_ACTIONS/);
  assert.doesNotMatch(settingsSource, /onFormatDockActionMove/);
  assert.doesNotMatch(settingsSource, /formatDockMoveDisabled/);
});

test('v2.46 settings rows render the dock action visual between handle and label', () => {
  // 三个 Policy 视觉映射被 import 与调用
  assert.match(settingsSource, /formatDockActionVisualKind/);
  assert.match(settingsSource, /formatDockActionGlyph/);
  assert.match(settingsSource, /formatDockActionIconName/);
  // 专用 Builder 存在，且可见 / 隐藏两行各引用一次（muted=false / muted=true）
  assert.match(settingsSource, /@Builder\s+FormatDockActionVisual\(id: FormatDockActionId, muted: boolean\)/);
  const visualCallCount = (settingsSource.match(/this\.FormatDockActionVisual\(row\.id, (false|true)\)/g) || []).length;
  assert.equal(visualCallCount, 2);
  assert.match(settingsSource, /this\.FormatDockActionVisual\(row\.id, false\)/);
  assert.match(settingsSource, /this\.FormatDockActionVisual\(row\.id, true\)/);
  // token only：图标列宽 Size.touch、图标尺寸 Space.s5、字形字号 FontSize.s3
  assert.match(settingsSource, /FontSize\.s3/);
  assert.match(settingsSource, /Icon\(formatDockActionIconName\(id\), Space\.s5/);
  // 颜色只走两个既有文本 token，可见 secondary / 隐藏 tertiary
  assert.match(settingsSource, /app\.color\.text_secondary/);
  assert.match(settingsSource, /app\.color\.text_tertiary/);
  // 字重 / 字形与 FormatDockPanel.FormatAction 同规则
  assert.match(settingsSource, /id === 'bold' \? FontWeight\.Bold : FontWeight\.Normal/);
  assert.match(settingsSource, /id === 'italic' \? FontStyle\.Italic : FontStyle\.Normal/);
  // 红线：设置页不引入任何 sys.symbol，也不新增自绘路径常量（复用 Icons 既有分支）
  assert.doesNotMatch(settingsSource, /sys\.symbol/);
  assert.doesNotMatch(settingsSource, /\bP_[A-Z_]+/);
});

test('v2.46 format panel rendering stays untouched: existing four visual forms intact', () => {
  // 三颗文字字形仍走 Text(label) + 字重 / 字形分支
  assert.match(panelSource, /this\.FormatAction\('B', 'bold', pane\)/);
  assert.match(panelSource, /this\.FormatAction\('I', 'italic', pane\)/);
  assert.match(panelSource, /this\.FormatAction\('≡', 'list', pane\)/);
  // 四颗图标仍走既有 Icon 路径名（table 保持 plus）
  assert.match(panelSource, /Icon\('task', Space\.s5/);
  assert.match(panelSource, /Icon\('plus', Space\.s5/);
  assert.match(panelSource, /Icon\('image', Space\.s5/);
  assert.match(panelSource, /Icon\('camera', Space\.s5/);
});

test('icons define a self-drawn six-dot drag handle without touching symbol mappings', () => {
  assert.match(iconsSource, /const P_DRAG_HANDLE: string/);
  assert.match(iconsSource, /name === 'dragHandle'/);
  // 六点栅格：2 列 × 3 行零长线段（同 P_MORE 的 Round 线帽圆点画法）
  assert.match(iconsSource, /M9 6v\.01M15 6v\.01M9 12v\.01M15 12v\.01M9 18v\.01M15 18v\.01/);
});
