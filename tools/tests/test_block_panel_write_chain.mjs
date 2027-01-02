import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/BlockPanelWriteChain.ets', import.meta.url));
const panel = readSourceFile(
  new URL('../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url));
const code = transformSync(`
${source.replace(/^import .*;\n/gm, '').replace(/^export /gm, '')}
module.exports = { isInlineBlockAnchorTarget, inlineWriteRange, inlineWriteSourceMatches, shiftInlineAnchor };
`, { loader: 'ts', format: 'cjs' }).code;
const moduleObj = { exports: {} };
vm.runInContext(code, vm.createContext({ module: moduleObj, exports: moduleObj.exports }));
const { isInlineBlockAnchorTarget, inlineWriteRange, inlineWriteSourceMatches, shiftInlineAnchor } =
  moduleObj.exports;

// 跨 vm realm 的结果统一归一为普通对象再 deepEqual（避免原型差异误报）。
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

function anchor(overrides = {}) {
  return {
    type: 'paragraph', tapType: 'text', from: 10, to: 40,
    inlineItems: [
      { index: 0, type: 'link', from: 12, to: 20 },
      { index: 1, type: 'code', from: 25, to: 32 }
    ],
    inlineSafe: true, inlineIndex: 0, itemFrom: 12, itemTo: 20,
    codeLanguage: '', codeLanguageFrom: -1, codeLanguageTo: -1, codeLanguageSelectable: false,
    codeLanguages: [], codeEditable: false,
    tableRow: -1, tableColumn: -1, tableRows: 0, tableColumns: 0, tableStructureEditable: false,
    x: 5, y: 7, width: 110, height: 22,
    ...overrides
  };
}

test('isInlineBlockAnchorTarget: 行内项与 image / formula / callout / frontmatter 可写，其余块不可写', () => {
  assert.equal(isInlineBlockAnchorTarget(anchor()), true);
  for (const over of [{ inlineIndex: -1, tapType: 'image' }, { inlineIndex: -1, type: 'formula' },
    { inlineIndex: -1, type: 'callout' }, { inlineIndex: -1, type: 'frontmatter' }]) {
    assert.equal(isInlineBlockAnchorTarget(anchor(over)), true, JSON.stringify(over));
  }
  for (const over of [{ inlineIndex: -1, tapType: 'text', type: 'paragraph' },
    { inlineIndex: -1, tapType: 'text', type: 'list' }, { inlineIndex: -1, type: 'table' }]) {
    assert.equal(isInlineBlockAnchorTarget(anchor(over)), false, JSON.stringify(over));
  }
});

test('inlineWriteRange: 行内项优先 itemFrom/itemTo，整块与块级回退 from/to', () => {
  assert.deepEqual(plain(inlineWriteRange(anchor())), { from: 12, to: 20 });
  assert.deepEqual(plain(inlineWriteRange(anchor({ inlineIndex: -1, tapType: 'image', itemFrom: -1, itemTo: -1 }))),
    { from: 10, to: 40 });
  assert.deepEqual(plain(inlineWriteRange(anchor({ inlineIndex: -1, type: 'formula' }))), { from: 10, to: 40 });
});

test('inlineWriteSourceMatches: 区间在块内、不越界、非空且源码切片等于快照才通过', () => {
  const range = { from: 12, to: 18 };
  const text = 'x'.repeat(12) + '[a](b)' + 'tail';
  assert.equal(inlineWriteSourceMatches(range, 10, 40, 100, '[a](b)', text), true);
  // 恰好贴住块起点 / 终点 / 源码末尾都合法。
  assert.equal(inlineWriteSourceMatches({ from: 10, to: 40 }, 10, 40, 40, 'x'.repeat(30), 'x'.repeat(40)), true);
  assert.equal(inlineWriteSourceMatches(range, 13, 40, 100, '[a](b)', text), false, 'from 超出块起点');
  assert.equal(inlineWriteSourceMatches(range, 10, 17, 100, '[a](b)', text), false, 'to 超出块终点');
  assert.equal(inlineWriteSourceMatches(range, 10, 40, 17, '[a](b)', text), false, 'to 超出源码长度');
  assert.equal(inlineWriteSourceMatches({ from: 12, to: 12 }, 10, 40, 100, '', text), false, '空区间');
  assert.equal(inlineWriteSourceMatches({ from: 18, to: 12 }, 10, 40, 100, '', text), false, '反向区间');
  assert.equal(inlineWriteSourceMatches(range, 10, 40, 100, '[a](c)', text), false, '源码已变化');
});

test('shiftInlineAnchor: 行内选中的项只改 to，后续项整体平移；其余字段逐字保留且不改入参', () => {
  const original = anchor();
  const snapshot = JSON.stringify(original);
  const result = shiftInlineAnchor(original, 12, 20, 5);
  assert.equal(JSON.stringify(original), snapshot, '不得修改入参');
  // 替换从 8 个字符缩短到 5 个：delta = -3；选中项只改 to，后续项整体左移。
  assert.deepEqual(plain(result.items), [
    { index: 0, type: 'link', from: 12, to: 17 },
    { index: 1, type: 'code', from: 22, to: 29 }
  ]);
  assert.equal(result.anchor.to, 37);
  assert.equal(result.anchor.itemTo, 17);
  assert.equal(result.anchor.from, 10);
  assert.equal(result.anchor.x, 5);
  assert.equal(result.anchor.inlineItems, result.items);
  assert.notEqual(result.items, original.inlineItems);
  assert.notEqual(result.anchor, original);
  // 后续项（from >= to 边界）整体平移。
  const shiftedLater = shiftInlineAnchor(anchor(), 12, 20, 11);
  assert.deepEqual(plain(shiftedLater.items), [
    { index: 0, type: 'link', from: 12, to: 23 },
    { index: 1, type: 'code', from: 28, to: 35 }
  ]);
  // 缩短时后续项向前平移。
  const shortened = shiftInlineAnchor(anchor(), 12, 20, 2);
  assert.deepEqual(plain(shortened.items), [
    { index: 0, type: 'link', from: 12, to: 14 },
    { index: 1, type: 'code', from: 19, to: 26 }
  ]);
  assert.equal(shortened.anchor.to, 34);
  assert.equal(shortened.anchor.itemTo, 14);
});

test('shiftInlineAnchor: 无行内项锚点按 from/to 匹配被替换项，itemTo 保持 -1', () => {
  const base = anchor({ inlineIndex: -1, tapType: 'image', itemFrom: -1, itemTo: -1 });
  const result = shiftInlineAnchor(base, 25, 32, 4);
  assert.deepEqual(plain(result.items), [
    { index: 0, type: 'link', from: 12, to: 20 },
    { index: 1, type: 'code', from: 25, to: 29 }
  ]);
  assert.equal(result.anchor.itemFrom, -1);
  assert.equal(result.anchor.itemTo, -1);
  assert.equal(result.anchor.to, 37);
});

test('源级：面板写回链已接入纯逻辑模块，旧的内联锚点重算整段已删除', () => {
  assert.match(panel, /from '\.\.\/model\/BlockPanelWriteChain';/);
  for (const name of ['isInlineBlockAnchorTarget(', 'inlineWriteRange(', 'inlineWriteSourceMatches(',
    'shiftInlineAnchor(']) {
    assert.ok(panel.includes(name), '面板应调用 ' + name);
  }
  assert.ok(!panel.includes('private updateBlockPanelInlineAnchor('), '旧锚点重算方法应已移出组件');
  assert.ok(!/for \(const item of anchor\.inlineItems\)/.test(panel), '内联项平移循环应只在纯模块');
  assert.match(panel, /private async replaceBlockPanelInlineSource\(/);
});
