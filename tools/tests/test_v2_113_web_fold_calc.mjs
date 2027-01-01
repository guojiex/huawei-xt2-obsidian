import { test } from 'node:test';
import assert from 'node:assert/strict';
import { foldedUnitIndices, headingFoldAria } from '../../web/mdpreview/src/headingFold.mjs';

const units = (levels) => levels.map((level, index) => ({
  index,
  headingLevel: level,
  headingIndex: level === null ? null : index
}));

test('113.1 折叠单个二级标题：标题自身可见，后续内容直到同级 / 更高级标题前隐藏', () => {
  // [H1, p, H2, p, p, H3, p, H2, p]
  const input = units([1, null, 2, null, null, 3, null, 2, null]);
  assert.deepEqual(foldedUnitIndices(input, [2]), [3, 4, 5, 6]);
});

test('113.1 嵌套折叠：父节与子节同时折叠，展开父节仍保持子节折叠', () => {
  const input = units([2, null, 3, null, 3, null, 2, null]);
  assert.deepEqual(foldedUnitIndices(input, [0, 2]), [1, 2, 3, 4, 5]);
  assert.deepEqual(foldedUnitIndices(input, [2]), [3]);
});

test('113.1 空节 / 无标题 / 折叠末节 / 全展开边界', () => {
  const input = units([2, null, 2, 2, null]);
  assert.deepEqual(foldedUnitIndices(input, [2]), [], '紧接同级标题的空节隐藏 0 单元');
  assert.deepEqual(foldedUnitIndices(input, [4]), [], '末标题无后续单元');
  assert.deepEqual(foldedUnitIndices(input, [0]), [1]);
  assert.deepEqual(foldedUnitIndices(units([null, null]), [0]), []);
  assert.deepEqual(foldedUnitIndices(input, []), []);
  assert.deepEqual(foldedUnitIndices(input, [99]), []);
});

test('113.2 折叠按钮读屏名与展开态', () => {
  assert.deepEqual(headingFoldAria(false), { expanded: 'true', label: '折叠本节' });
  assert.deepEqual(headingFoldAria(true), { expanded: 'false', label: '展开本节' });
});
