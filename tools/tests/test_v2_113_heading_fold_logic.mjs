import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const relPath = 'entry/src/main/ets/model/HeadingFoldLogic.ets';
const source = readSourceFile(new URL('../../' + relPath, import.meta.url));

function loadLogic() {
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

const logic = loadLogic();
/** vm 跨 realm 的数组原型与宿主不同，比较前归一化成宿主纯数据。 */
const plain = (value) => JSON.parse(JSON.stringify(value));

test('113.1 一级标题范围止于下一个同级或更高级标题', () => {
  const md = ['# 一', '正文 1', '正文 2', '# 二', '正文 3', '## 二之一', '正文 4'].join('\n');
  const ranges = logic.parseHeadingFoldRanges(md);
  assert.deepEqual(plain(ranges), [
    { index: 0, level: 1, startLine: 1, endLine: 3 },
    { index: 1, level: 1, startLine: 4, endLine: 7 },
    { index: 2, level: 2, startLine: 6, endLine: 7 }
  ]);
});

test('113.1 嵌套标题：父节覆盖子节，子节止于同级或更高级', () => {
  const md = [
    '## A', 'a1',
    '### A1', 'a1.1',
    '#### A1a', 'a1.1.1',
    '### A2', 'a2.1',
    '## B', 'b1'
  ].join('\n');
  const ranges = logic.parseHeadingFoldRanges(md);
  assert.deepEqual(plain(ranges.map((r) => [r.index, r.level, r.startLine, r.endLine])), [
    [0, 2, 1, 8],
    [1, 3, 3, 6],
    [2, 4, 5, 6],
    [3, 3, 7, 8],
    [4, 2, 9, 10]
  ]);
});

test('113.1 首行非标题、空节、重复标题、末行无换行', () => {
  const md = ['前言', '## 重复', '## 重复', '## 空节', '# 收尾'].join('\n');
  const ranges = logic.parseHeadingFoldRanges(md);
  assert.deepEqual(plain(ranges.map((r) => [r.index, r.level, r.startLine, r.endLine])), [
    [0, 2, 2, 2],
    [1, 2, 3, 3],
    [2, 2, 4, 4],
    [3, 1, 5, 5]
  ]);
  assert.equal(logic.parseHeadingFoldRanges('').length, 0);
  assert.equal(logic.parseHeadingFoldRanges('无标题正文').length, 0);
});

test('113.1 代码块内的 # 不误判标题；支持围栏关闭与 CRLF', () => {
  const md = [
    '# 章节',
    '```markdown',
    '## 假标题',
    '# 也是假标题',
    '```',
    '正文',
    '## 真标题',
    '正文'
  ].join('\r\n');
  const ranges = logic.parseHeadingFoldRanges(md);
  assert.deepEqual(plain(ranges.map((r) => [r.level, r.startLine, r.endLine])), [
    [1, 1, 8],
    [2, 7, 8]
  ]);
  const tilde = ['~~', '~~~python', '# 假', '~~~', '# 真'].join('\n');
  assert.deepEqual(plain(logic.parseHeadingFoldRanges(tilde).map((r) => r.startLine)), [5]);
});

test('113.1 Setext 标题与标题后空行不越界', () => {
  const md = ['大标题', '===', '内容', '小标题', '---', '更多', '', '# 下节', ''].join('\n');
  const ranges = logic.parseHeadingFoldRanges(md);
  assert.deepEqual(plain(ranges.map((r) => [r.level, r.startLine, r.endLine])), [
    [1, 1, 7],
    [2, 4, 7],
    [1, 8, 9]
  ]);
});

test('113.2 折叠态按库 + 栏 + 笔记隔离；空参数返回空键', () => {
  assert.equal(logic.headingFoldKey('v1', 'left', 'a.md'), 'v1|left|a.md');
  assert.equal(logic.headingFoldKey('v1', 'right', 'a.md'), 'v1|right|a.md');
  assert.equal(logic.headingFoldKey('v2', 'left', 'a.md'), 'v2|left|a.md');
  assert.equal(logic.headingFoldKey('v1', 'left', 'b.md'), 'v1|left|b.md');
  assert.equal(logic.headingFoldKey('', 'left', 'a.md'), '');
  assert.equal(logic.headingFoldKey('v1', '', 'a.md'), '');
  assert.equal(logic.headingFoldKey('v1', 'left', ''), '');
});

test('113.2 切换折叠索引返回升序去重新数组，不改入参', () => {
  const initial = [];
  assert.deepEqual(plain(logic.toggleHeadingFoldIndex(initial, 3)), [3]);
  assert.deepEqual(plain(logic.toggleHeadingFoldIndex([3], 1)), [1, 3]);
  assert.deepEqual(plain(logic.toggleHeadingFoldIndex([1, 3], 3)), [1]);
  assert.deepEqual(plain(logic.toggleHeadingFoldIndex([1, 3], -1)), [1, 3]);
  assert.deepEqual(plain(logic.toggleHeadingFoldIndex([1, 3], 1.5)), [1, 3]);
  assert.deepEqual(plain(initial), [], '入参不变');
});

test('113.2 跳转行号命中折叠段（含嵌套父节）自动展开', () => {
  const ranges = logic.parseHeadingFoldRanges(
    ['# A', 'a', '## B', 'b', '### C', 'c', '# D', 'd'].join('\n'));
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 2)), [0]);
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 4)), [0, 1]);
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 6)), [0, 1, 2]);
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 8)), [3]);
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 0)), []);
  assert.deepEqual(plain(logic.headingIndicesCoveringLine(ranges, 99)), []);
});
