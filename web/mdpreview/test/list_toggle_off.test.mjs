import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const source = readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8')

/**
 * 2026-12-04 真机数据损坏（续）：光标在列表项内用 ☰/1. 做「同种 toggle-off」
 * （UL 上点 ☰、OL 上点 1.）时，execCommand('insert(Un)OrderedList') 产出
 * 「裸文本 + 空 <ul>」的残缺 DOM——裸文本节点不在 block.children 里，
 * serializeEditedBlock 视而不见，序列化成空串，replaceSourceBlock 拿空串
 * 整块覆盖源码（"- abc" 直接毁成 ""）。修复：同种 toggle-off 手工拆项成段落，
 * 异种互转整表换标签；嵌套列表与含嵌套列表的项仍走 execCommand。下面钉死接线。
 */
test('同种列表上的 toggle-off 手工拆项成段落，不再交给 execCommand', () => {
  assert.match(
    source,
    /function unwrapListItemAsParagraph\(list: HTMLElement, item: HTMLElement\): HTMLElement/,
    '必须提供手工拆项的实现，并返回拆出的段落供调用方恢复光标（2026-12-05 续）'
  )
  const unwrapStart = source.indexOf('function unwrapListItemAsParagraph')
  const unwrapEnd = source.indexOf('/** 异种列表互转', unwrapStart)
  const unwrapBody = source.slice(unwrapStart, unwrapEnd)
  assert.ok(unwrapStart >= 0 && unwrapEnd > unwrapStart, 'unwrapListItemAsParagraph 必须存在')
  assert.match(
    unwrapBody,
    /child\.tagName === 'INPUT' \|\| child\.tagName === 'UL' \|\| child\.tagName === 'OL'/,
    '拆项时复选框与嵌套列表不得搬进段落，否则序列化拍平或残留空表'
  )
  assert.match(
    unwrapBody,
    /const follow = document\.createElement\(list\.tagName\)/,
    '光标项之后的兄弟项必须拆进同标签新表，列表才能在段落后继续'
  )
  assert.match(
    unwrapBody,
    /if \(list\.children\.length === 0\) list\.replaceWith\(paragraph\)/,
    '列表随拆项清空时必须整表换成段落，不能残留空 <ul> 让序列化出空串'
  )
})

test('list/ordered 分支：拆项/换标签按列表种类分流，边缘保留 execCommand 兜底', () => {
  const branchStart = source.indexOf("kind === 'list' || kind === 'ordered'")
  const branchEnd = source.indexOf("else document.execCommand('formatBlock'", branchStart)
  const branch = source.slice(branchStart, branchEnd)
  assert.ok(branchStart >= 0 && branchEnd > branchStart, 'list/ordered 分支必须存在')
  assert.match(
    branch,
    /selection\.isCollapsed && item && list instanceof HTMLElement/,
    '只有折叠选区才接管，跨项选区保留 execCommand 行为'
  )
  assert.match(
    branch,
    /block\.firstElementChild === list/,
    '只接管块级顶层列表，嵌套列表内的项不接管'
  )
  assert.match(
    branch,
    /item\.querySelector\(':scope > ul, :scope > ol'\) === null/,
    '含嵌套列表的项不接管，避免拆项连带丢弃嵌套内容'
  )
  assert.match(
    branch,
    /if \(\(list\.tagName === 'UL'\) === \(kind === 'list'\)\) caretItem = unwrapListItemAsParagraph\(list, item\)/,
    '同种（UL+☰ / OL+1.）走手工拆项 toggle-off，拆出的段落记为光标目标'
  )
  assert.match(
    branch,
    /retagListElement\(list, kind === 'ordered'\)/,
    '异种（UL↔OL）整表换标签'
  )
  assert.match(
    branch,
    /document\.execCommand\(kind === 'ordered' \? 'insertOrderedList' : 'insertUnorderedList'\)/,
    '嵌套等边缘保留 execCommand 兜底'
  )
})

test('异种互转必须整表换标签且保留子项', () => {
  assert.match(
    source,
    /function retagListElement\(list: HTMLElement, ordered: boolean\): void/,
    '必须提供整表换标签的实现'
  )
  const retagStart = source.indexOf('function retagListElement')
  const retagEnd = source.indexOf('\n}', retagStart)
  const retagBody = source.slice(retagStart, retagEnd)
  assert.match(
    retagBody,
    /while \(list\.firstChild\) replacement\.appendChild\(list\.firstChild\)/,
    '子项必须全部搬进新表，不得丢项'
  )
})
