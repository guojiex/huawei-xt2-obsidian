import { EditorState } from '@codemirror/state'
import { toggleMarkdownFormat, toggleTaskStatus } from '../src/markdownFormat.ts'

// —— 流程 A：无序列表按钮连按 3 次（光标空选区，模拟用户报的「第三次不能重新生成点」）——
console.log('--- A1: plain line, empty cursor at end, press list x3 ---')
let state = EditorState.create({ doc: 'hello', selection: { anchor: 5, head: 5 } })
for (let i = 1; i <= 4; i++) {
  const change = toggleMarkdownFormat(state, 'list')
  if (!change) { console.log('press', i, '-> NO CHANGE (button dead)'); break }
  state = state.update({ ...change, userEvent: 'input' }).state
  console.log('press', i, '->', JSON.stringify(state.doc.toString()), 'sel', state.selection.main.from + '-' + state.selection.main.to)
}

console.log('--- A2: empty doc, cursor 0, press list x3 ---')
state = EditorState.create({ doc: '', selection: { anchor: 0, head: 0 } })
for (let i = 1; i <= 4; i++) {
  const change = toggleMarkdownFormat(state, 'list')
  if (!change) { console.log('press', i, '-> NO CHANGE (button dead)'); break }
  state = state.update({ ...change, userEvent: 'input' }).state
  console.log('press', i, '->', JSON.stringify(state.doc.toString()), 'sel', state.selection.main.from + '-' + state.selection.main.to)
}

console.log('--- A3: whole line selected, press list x3 (toggle on/off/on) ---')
state = EditorState.create({ doc: 'hello', selection: { anchor: 0, head: 5 } })
for (let i = 1; i <= 4; i++) {
  const change = toggleMarkdownFormat(state, 'list')
  if (!change) { console.log('press', i, '-> NO CHANGE (button dead)'); break }
  state = state.update({ ...change, userEvent: 'input' }).state
  console.log('press', i, '->', JSON.stringify(state.doc.toString()), 'sel', state.selection.main.from + '-' + state.selection.main.to)
}

// —— 流程 B：任务按钮连按 3 次 ——
console.log('--- B1: plain line, empty cursor at end, press task x3 ---')
state = EditorState.create({ doc: 'hello', selection: { anchor: 5, head: 5 } })
for (let i = 1; i <= 4; i++) {
  const change = toggleMarkdownFormat(state, 'task')
  if (!change) { console.log('press', i, '-> NO CHANGE (button dead)'); break }
  state = state.update({ ...change, userEvent: 'input' }).state
  console.log('press', i, '->', JSON.stringify(state.doc.toString()), 'sel', state.selection.main.from + '-' + state.selection.main.to)
}

// —— 流程 C：勾选框点击 3 次（widget 区间 0-6）——
console.log('--- C1: click task checkbox x3 (widget range) ---')
state = EditorState.create({ doc: '- [ ] 买牛奶', selection: { anchor: 13, head: 13 } })
for (let i = 1; i <= 4; i++) {
  const change = toggleTaskStatus(state, 0, 6)
  if (!change) { console.log('click', i, '-> NO CHANGE (checkbox dead)'); break }
  state = state.update({ ...change, userEvent: 'input' }).state
  console.log('click', i, '->', JSON.stringify(state.doc.toString()), 'sel', state.selection.main.from + '-' + state.selection.main.to)
}
