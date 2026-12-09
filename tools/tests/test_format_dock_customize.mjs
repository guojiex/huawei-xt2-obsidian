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
  moveFormatDockAction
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

test('move swaps with the neighbor and returns a new array without mutating the input', () => {
  const input = ['bold', 'italic', 'list'];
  const moved = Policy.moveFormatDockAction(input, 'list', 'up');
  assert.deepEqual(moved, ['bold', 'list', 'italic']);
  assert.deepEqual(input, ['bold', 'italic', 'list']);
  assert.deepEqual(Policy.moveFormatDockAction(input, 'bold', 'down'), ['italic', 'bold', 'list']);
});

test('move is a no-op copy at the boundaries or for unknown ids', () => {
  const input = ['bold', 'italic'];
  assert.deepEqual(Policy.moveFormatDockAction(input, 'bold', 'up'), ['bold', 'italic']);
  assert.deepEqual(Policy.moveFormatDockAction(input, 'italic', 'down'), ['bold', 'italic']);
  assert.deepEqual(Policy.moveFormatDockAction(input, 'camera', 'up'), ['bold', 'italic']);
  assert.notEqual(Policy.moveFormatDockAction(input, 'bold', 'up'), input);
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
  assert.match(indexSource, /private moveFormatDockAction\(id: FormatDockActionId, direction: string\): void/);
  assert.match(indexSource, /private resetFormatDockActions\(\): void/);
  assert.match(indexSource, /onFormatDockActionVisibleChange: \(id: FormatDockActionId, visible: boolean\)/);
  assert.match(indexSource, /onFormatDockActionMove: \(id: FormatDockActionId, direction: string\)/);
  assert.match(indexSource, /onFormatDockReset: \(\): void/);
});

test('settings exposes all seven rows with toggle, move buttons, and a default-state reset', () => {
  assert.match(settingsSource, /@Prop formatDockActions: FormatDockActionId\[\]/);
  assert.match(settingsSource, /ForEach\(ALL_FORMAT_DOCK_ACTIONS/);
  assert.match(settingsSource, /this\.GroupTitle\('格式栏'\)/);
  assert.match(settingsSource, /id\('settings-format-dock-reset'\)/);
  assert.match(settingsSource, /id\('settings-format-dock-toggle-' \+ id\)/);
  assert.match(settingsSource, /id\('settings-format-dock-up-' \+ id\)/);
  assert.match(settingsSource, /id\('settings-format-dock-down-' \+ id\)/);
});
