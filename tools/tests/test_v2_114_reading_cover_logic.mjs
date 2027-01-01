import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(new URL('../../entry/src/main/ets/model/ReadingCoverLogic.ets', import.meta.url));
const code = transformSync(source.replace(/^import .*;\n/gm, ''), { loader: 'ts', format: 'cjs' }).code;
const context = vm.createContext({ module: { exports: {} } });
vm.runInContext(code, context);
const logic = context.module.exports;
const plain = (value) => JSON.parse(JSON.stringify(value));

test('114.1 只识别加粗与高亮标签；代码 / 链接 / 斜体不在内', () => {
  assert.equal(logic.isCoverableElementTag('STRONG'), true);
  assert.equal(logic.isCoverableElementTag('b'), true);
  assert.equal(logic.isCoverableElementTag('MARK'), true);
  assert.equal(logic.isCoverableElementTag('CODE'), false);
  assert.equal(logic.isCoverableElementTag('A'), false);
  assert.equal(logic.isCoverableElementTag('EM'), false);
  assert.equal(logic.isCoverableElementTag('SPAN'), false);
  assert.equal(logic.isCoverableElementTag(''), false);
});

test('114.2 遮挡状态按库 + 栏 + 笔记隔离；空参数返回空键', () => {
  assert.equal(logic.readingCoverKey('v1', 'left', 'a.md'), 'v1|left|a.md');
  assert.equal(logic.readingCoverKey('v1', 'right', 'a.md'), 'v1|right|a.md');
  assert.equal(logic.readingCoverKey('v2', 'left', 'a.md'), 'v2|left|a.md');
  assert.equal(logic.readingCoverKey('v1', 'left', 'b.md'), 'v1|left|b.md');
  assert.equal(logic.readingCoverKey('', 'left', 'a.md'), '');
  assert.equal(logic.readingCoverKey('v1', '', 'a.md'), '');
  assert.equal(logic.readingCoverKey('v1', 'left', ''), '');
});

test('114.1 单处揭开 / 再遮住切换不改入参，忽略非法序号', () => {
  const initial = [];
  assert.deepEqual(plain(logic.toggleReadingCoverRevealed(initial, 2)), [2]);
  assert.deepEqual(plain(logic.toggleReadingCoverRevealed([2], 0)), [0, 2]);
  assert.deepEqual(plain(logic.toggleReadingCoverRevealed([0, 2], 2)), [0]);
  assert.deepEqual(plain(logic.toggleReadingCoverRevealed([0, 2], -1)), [0, 2]);
  assert.deepEqual(plain(logic.toggleReadingCoverRevealed([0, 2], 1.5)), [0, 2]);
  assert.deepEqual(plain(initial), []);
});

test('114.2 复制 / 朗读过滤：未揭开的遮挡内容静默跳过，揭开后按原文', () => {
  const segments = [
    { text: '前文 ', hidden: false },
    { text: '答案A', hidden: true },
    { text: ' 中间 ', hidden: false },
    { text: '答案B', hidden: false },
    { text: ' 后文', hidden: false }
  ];
  assert.equal(logic.filterCoveredSegments(segments), '前文  中间 答案B 后文');
  assert.equal(logic.filterCoveredSegments(segments.map((s) => ({ text: s.text, hidden: false }))),
    '前文 答案A 中间 答案B 后文');
  assert.equal(logic.filterCoveredSegments([]), '');
});

test('114.1 读屏名称不朗读原文', () => {
  assert.equal(logic.readingCoverAria(true), '已遮住，点按显示');
  assert.equal(logic.readingCoverAria(false), '已显示，点按遮住');
});
