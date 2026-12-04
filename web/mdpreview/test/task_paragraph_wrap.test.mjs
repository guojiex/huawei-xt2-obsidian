import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const source = readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8')

/**
 * 2026-12-04 真机数据损坏：简单模式里笔记内容为段落（如 "- "，marked 渲染成 <p>）时
 * 点 ☑/☰/1.，段落下没有 li，task/list/ordered 走 execCommand('insertUnorderedList')，
 * Chromium 生成非法嵌套 <p><ul><li>…，serializeEditedBlock 的 P 分支 serializeInline
 * 不认识列表与复选框（INPUT→''），内容被拍平成一个字符（"- " → "-"），提交保存后即
 * 永久丢内容。修复：段落行元素手工包成 UL/OL > li（与渲染器列表 DOM 同构），
 * 不再依赖 execCommand 的嵌套产物。下面把接线钉死。
 */
test('段落行元素手工包成列表项，取代 execCommand 的嵌套 <p><ul>', () => {
  assert.match(
    source,
    /function wrapElementAsListItem\(element: HTMLElement, ordered: boolean\): HTMLElement/,
    '必须提供手工包 li 的实现'
  )
  assert.match(
    source,
    /element\.replaceWith\(list\)/,
    '行元素要被列表原地替换，不能残留 <p><ul> 嵌套'
  )
  assert.match(
    source,
    /function editableLineElementFor\(start: HTMLElement \| null, block: HTMLElement\): HTMLElement \| null/,
    '行元素探测必须独立成函数'
  )
  assert.match(
    source,
    /if \(!line \|\| line === block \|\| !block\.contains\(line\)\) return null/,
    '行元素必须在块内且不是块自身，防止把 preview-body 等外层容器包进列表'
  )
  assert.match(
    source,
    /line\.getAttribute\('contenteditable'\) === 'true'/,
    'contenteditable 宿主自身不可被包成列表项'
  )
})

test('task/list/ordered 分支：有行元素走手工包 li，否则保留 execCommand 兜底', () => {
  const taskStart = source.indexOf("if (kind === 'task')")
  const boldStart = source.indexOf("} else if (kind === 'bold')")
  const taskBranch = source.slice(taskStart, boldStart)
  assert.ok(taskStart >= 0 && boldStart > taskStart, 'applyFormat 的 task 分支必须存在')
  assert.match(
    taskBranch,
    /item = wrapElementAsListItem\(listWrapTarget, false\)/,
    'task 在段落上必须手工包 li 后再插复选框，否则序列化丢内容'
  )
  assert.match(
    taskBranch,
    /document\.execCommand\('insertUnorderedList'\)/,
    '无可包行元素时保留 execCommand 兜底（空块等边缘）'
  )
  const listBranchStart = source.indexOf("kind === 'list' || kind === 'ordered'")
  const listBranchEnd = source.indexOf("else document.execCommand('formatBlock'", listBranchStart)
  const listBranch = source.slice(listBranchStart, listBranchEnd)
  assert.ok(listBranchStart >= 0 && listBranchEnd > listBranchStart, 'list/ordered 分支必须存在')
  assert.match(
    listBranch,
    /wrapElementAsListItem\(listWrapTarget, kind === 'ordered'\)/,
    'list/ordered 在段落上必须手工包 li'
  )
  assert.match(
    listBranch,
    /document\.execCommand\(kind === 'ordered' \? 'insertOrderedList' : 'insertUnorderedList'\)/,
    '列表块（target 为 UL/OL）保留 execCommand toggle 语义'
  )
  const applyFormatStart = source.indexOf('applyFormat(kind: string): void {')
  const applyFormat = source.slice(applyFormatStart, source.indexOf('editHistory(action', applyFormatStart))
  assert.match(
    applyFormat,
    /const listWrapTarget = editableLineElementFor\(start \?\? null, block\)/,
    'wrapTarget 必须在进入 kind 分支前解析一次'
  )
})
