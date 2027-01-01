import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  filterCoveredSegments, isCoverableElementTag, readingCoverAria, selectionSegments
} from '../../web/mdpreview/src/readingCover.mjs';

// 与 ArkTS 纯逻辑同口径（独立加载源模块，不依赖另一测试文件的执行序）
import { readSourceFile } from './lib/source.mjs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const source = readSourceFile(new URL('../../entry/src/main/ets/model/ReadingCoverLogic.ets', import.meta.url));
const code = transformSync(source.replace(/^import .*;\n/gm, ''), { loader: 'ts', format: 'cjs' }).code;
const ctx = vm.createContext({ module: { exports: {} } });
vm.runInContext(code, ctx);
const ark = ctx.module.exports;

test('114.1 Web 与 ArkTS 遮挡纯逻辑口径一致', () => {
  for (const tag of ['STRONG', 'b', 'MARK', 'CODE', 'A', 'EM', 'SPAN', '']) {
    assert.equal(isCoverableElementTag(tag), ark.isCoverableElementTag(tag), tag);
  }
  for (const hidden of [true, false]) {
    assert.equal(readingCoverAria(hidden), ark.readingCoverAria(hidden));
  }
  const segments = [
    { text: 'A', hidden: false }, { text: 'B', hidden: true }, { text: 'C', hidden: false }
  ];
  assert.equal(filterCoveredSegments(segments), ark.filterCoveredSegments(segments));
});

test('114.2 选区拆分：仅未揭开的遮挡片段被标记 hidden', () => {
  const nodes = [
    { textContent: '前', parentElement: { closest: () => null } },
    { textContent: '密', parentElement: { closest: (sel) => sel === '.cover-hidden-el' ? {} : null } },
    { textContent: '后', parentElement: { closest: () => null } }
  ];
  const range = {
    collapsed: false,
    commonAncestorContainer: { nodeType: 1, parentElement: null },
    startContainer: nodes[0], startOffset: 0,
    endContainer: nodes[2], endOffset: 1,
    intersectsNode: () => true
  };
  globalThis.NodeFilter = { SHOW_TEXT: 4 };
  globalThis.document = {
    body: {},
    createTreeWalker: () => {
      let i = 0;
      return { nextNode: () => i < nodes.length ? nodes[i++] : null };
    }
  };
  const segments = selectionSegments(range, (el) => el !== null && el.closest('.cover-hidden-el') !== null);
  assert.deepEqual(segments, [
    { text: '前', hidden: false },
    { text: '密', hidden: true },
    { text: '后', hidden: false }
  ]);
  assert.equal(filterCoveredSegments(segments), '前后');
  delete globalThis.document;
  delete globalThis.NodeFilter;
});

test('114.2 折叠选区 / 空选区不产生复制片段', () => {
  assert.deepEqual(selectionSegments({ collapsed: true }, () => false), []);
  assert.deepEqual(selectionSegments(null, () => false), []);
});
