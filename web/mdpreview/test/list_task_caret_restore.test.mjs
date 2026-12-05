import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const source = readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8')

/**
 * 2026-12-05 真机反馈：简单模式格式栏 ☰/☐/1. 连续按第 2、3 次失灵（无序列表第 3 次
 * 不重新生成圆点、任务第 2 次不打勾、第 3 次不取消勾选）。根因：applyFormat 末尾的
 * block.focus() 把光标归零到块容器级，selectionchange 把坏选区存进
 * savedEditableSelection；下一次按键恢复后 start 落在块上，找不到 <li>/行元素，
 * 误入 execCommand 兜底把 UL 拆成裸文本（task 场景还会序列化出 ""）。
 * 修复三层：恢复 savedEditableSelection 前校验；列表/任务操作记录 caretItem；
 * block.focus() 之后把光标放回 caretItem（优先原样恢复操作前的用户选区）。
 * 本文件把三层接线钉死。
 */
test('applyFormat 恢复 savedEditableSelection 前必须校验仍在文档内', () => {
  const applyFormatStart = source.indexOf('applyFormat(kind: string): void {')
  const applyFormat = source.slice(applyFormatStart, source.indexOf('editHistory(action', applyFormatStart))
  assert.ok(applyFormatStart >= 0, 'applyFormat 必须存在')
  assert.match(
    applyFormat,
    /savedEditableSelection && contentElement\.contains\(savedEditableSelection\.commonAncestorContainer\)/,
    '恢复前校验与 editHistory / restoreSelectionUI 对齐，脱离文档的选区不得回放'
  )
})

test('必须提供 placeCaretInElement / restoreCaretAfterFormat 两个光标恢复助手', () => {
  assert.match(
    source,
    /function placeCaretInElement\(element: HTMLElement\): void/,
    '光标落点助手必须存在'
  )
  const placeStart = source.indexOf('function placeCaretInElement')
  const placeEnd = source.indexOf('function restoreCaretAfterFormat', placeStart)
  const placeBody = source.slice(placeStart, placeEnd)
  assert.ok(placeStart >= 0 && placeEnd > placeStart, 'placeCaretInElement 必须存在')
  assert.match(
    placeBody,
    /!element\.isConnected/,
    '目标脱离文档时不得设置选区（重渲染等场景）'
  )
  assert.match(
    placeBody,
    /document\.createTreeWalker\(element, NodeFilter\.SHOW_TEXT\)/,
    '用 TreeWalker 找首个文本节点落光标，复选框（无文本节点）天然被跳过'
  )
  assert.match(
    placeBody,
    /range\.setStart\(first, 0\)/,
    '找到文本节点时光标落到文本起点'
  )
  assert.match(
    placeBody,
    /range\.setStart\(element, 0\)/,
    '无文本节点（空项）时光标落到元素起点'
  )
  const restoreStart = source.indexOf('function restoreCaretAfterFormat')
  const restoreEnd = source.indexOf('\n}', restoreStart)
  const restoreBody = source.slice(restoreStart, restoreEnd)
  assert.ok(restoreStart >= 0 && restoreEnd > restoreStart, 'restoreCaretAfterFormat 必须存在')
  assert.match(
    restoreBody,
    /previousRange && caretItem\.contains\(previousRange\.startContainer\)/,
    '操作前的用户选区仍可用时必须原样恢复，保住原光标偏移'
  )
  assert.match(
    restoreBody,
    /placeCaretInElement\(caretItem\)/,
    '选区不可用时退回项内文本起点'
  )
})

test('block.focus() 之后必须调用 restoreCaretAfterFormat（顺序不可颠倒）', () => {
  const applyFormatStart = source.indexOf('applyFormat(kind: string): void {')
  const applyFormat = source.slice(applyFormatStart, source.indexOf('editHistory(action', applyFormatStart))
  const focusIndex = applyFormat.indexOf('if (updatedTarget) block.focus()')
  const restoreIndex = applyFormat.indexOf('restoreCaretAfterFormat(caretItem, preWrapRange)')
  assert.ok(focusIndex >= 0, 'applyFormat 末尾必须聚焦块')
  assert.ok(restoreIndex > focusIndex, '光标恢复必须在 block.focus() 之后，坏选区才不会进 savedEditableSelection')
  assert.match(
    applyFormat,
    /const preWrapRange = range \? range\.cloneRange\(\) : null/,
    '进入 kind 分支前克隆操作前选区'
  )
})

test('列表/任务分支必须记录 caretItem 光标目标', () => {
  const taskStart = source.indexOf("let caretItem: HTMLElement | null = null")
  const applyFormatStart = source.indexOf('applyFormat(kind: string): void {')
  const applyFormat = source.slice(applyFormatStart, source.indexOf('editHistory(action', applyFormatStart))
  assert.ok(taskStart >= 0 && taskStart > applyFormatStart, 'applyFormat 必须声明 caretItem')
  const taskBranch = applyFormat.slice(applyFormat.indexOf("if (kind === 'task')"), applyFormat.indexOf("} else if (kind === 'bold')"))
  assert.match(
    taskBranch,
    /caretItem = item/,
    'task 分支：无论新建还是已有 li，都记录为光标目标'
  )
  const listBranch = applyFormat.slice(applyFormat.indexOf("kind === 'list' || kind === 'ordered'"), applyFormat.indexOf("else document.execCommand('formatBlock'"))
  assert.match(
    listBranch,
    /caretItem = wrapElementAsListItem\(listWrapTarget, kind === 'ordered'\)/,
    'list/ordered 包 li 后记录新项为光标目标'
  )
  assert.match(
    listBranch,
    /caretItem = unwrapListItemAsParagraph\(list, item\)/,
    '同种 toggle-off 拆出的段落记录为光标目标（第 3 次按键才能重新包回列表）'
  )
})
