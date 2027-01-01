import assert from 'node:assert/strict'
import test from 'node:test'
import {
  computePresentationPages,
  presentationKeyAction,
  presentationNextCommand,
  presentationPrevCommand
} from '../src/presentation.mjs'

test('v2.86 分页：第一个 H2 前为封面页，每个 H2 起一页；无 H2 整篇一页', () => {
  const split = computePresentationPages(['h1', 'content', 'h2', 'content', 'content', 'h2', 'content'])
  assert.equal(split.hasH2, true)
  assert.deepEqual(split.pages, [
    { start: 0, end: 1 },
    { start: 2, end: 4 },
    { start: 5, end: 6 }
  ])
  // 以 H2 开头：不产生空封面页
  const startsWithH2 = computePresentationPages(['h2', 'content', 'h2', 'content'])
  assert.deepEqual(startsWithH2.pages, [
    { start: 0, end: 1 },
    { start: 2, end: 3 }
  ])
  const noH2 = computePresentationPages(['h1', 'content', 'content'])
  assert.equal(noH2.hasH2, false)
  assert.deepEqual(noH2.pages, [{ start: 0, end: 2 }])
  assert.deepEqual(computePresentationPages([]).pages, [{ start: 0, end: -1 }])
})

test('v2.86 键盘映射：方向键 / PageUp / PageDown / 空格 / Shift+空格 / Home / End / Esc', () => {
  assert.equal(presentationKeyAction('ArrowRight'), 'next')
  assert.equal(presentationKeyAction('ArrowDown'), 'next')
  assert.equal(presentationKeyAction('PageDown'), 'next')
  assert.equal(presentationKeyAction(' '), 'next')
  assert.equal(presentationKeyAction(' ', true), 'prev')
  assert.equal(presentationKeyAction('ArrowLeft'), 'prev')
  assert.equal(presentationKeyAction('ArrowUp'), 'prev')
  assert.equal(presentationKeyAction('PageUp'), 'prev')
  assert.equal(presentationKeyAction('Home'), 'first')
  assert.equal(presentationKeyAction('End'), 'last')
  assert.equal(presentationKeyAction('Escape'), 'exit')
  assert.equal(presentationKeyAction('a'), 'none')
})

test('v2.86 翻页边界：页内可滚动时下一页先滚到底，首末页不循环', () => {
  assert.deepEqual(presentationNextCommand(0, 2, true, false, true), { action: 'scroll', pageIndex: 0 })
  assert.deepEqual(presentationNextCommand(0, 2, true, true, false), { action: 'page', pageIndex: 1 })
  assert.deepEqual(presentationNextCommand(1, 2, false, true, true), { action: 'boundary', pageIndex: 1 })
  assert.deepEqual(presentationPrevCommand(1, 2), { action: 'page', pageIndex: 0 })
  assert.deepEqual(presentationPrevCommand(0, 2), { action: 'boundary', pageIndex: 0 })
  assert.deepEqual(presentationNextCommand(0, 0, false, true, true), { action: 'none', pageIndex: 0 })
})
