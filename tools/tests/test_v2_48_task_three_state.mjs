import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

/**
 * v2.48 简单模式任务待办（task）格式三态循环（需求池 A 节，用户 m03388 反馈）。
 *
 * 修复前：mdpreview applyFormat 的 task 分支对已存在的 checkbox 只做
 * `checkbox.checked = !checkbox.checked` 两态翻转，勾选框永远移除不掉。
 * 修复后三态：普通列表项（无框）→ 未勾选 ☐（- [ ] ）→ 已勾选 ☑（- [x] ）
 *           → 移除勾选框退回普通无序列表项（- ，圆点保留）→ 再点又回到 ☐。
 *
 * mdpreview 无 jsdom，按仓库范式对 web/mdpreview/src/index.ts 做源级契约断言，
 * 并守 rawfile bundle 已随源码重打包（已知坑 3）。
 */

const mdpreviewSrc = readFileSync(
  new URL('../../web/mdpreview/src/index.ts', import.meta.url), 'utf8');
const mdpreviewBundle = readFileSync(
  new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url), 'utf8');

/** 切出 applyFormat 实现体内的 task 分支，避免断言命中接口声明或文件其它位置。 */
function taskBranch() {
  // 文件里有两处同名签名：接口声明（无函数体）与真正实现（以 `): void {` 结尾）。
  const applyStart = mdpreviewSrc.indexOf('applyFormat(kind: string): void {')
  assert.ok(applyStart > 0, 'applyFormat 实现体必须存在')
  const taskStart = mdpreviewSrc.indexOf("if (kind === 'task')", applyStart)
  assert.ok(taskStart > 0, "task 分支必须存在")
  const boldStart = mdpreviewSrc.indexOf("} else if (kind === 'bold')", taskStart)
  assert.ok(boldStart > taskStart, 'task 分支边界（bold 分支）必须存在')
  return mdpreviewSrc.slice(taskStart, boldStart)
}

const branch = taskBranch()

test('48.1 task 分支保留第 1 态：无框时新建未勾选 checkbox 并插到项首', () => {
  assert.match(branch, /if \(!checkbox\) \{/)
  assert.match(branch, /checkbox = document\.createElement\('input'\)/)
  assert.match(branch, /checkbox\.type = 'checkbox'/)
  assert.match(branch, /checkbox\.setAttribute\('aria-label', '未完成待办'\)/)
  assert.match(branch, /item\.insertBefore\(checkbox, item\.firstChild\)/)
})

test('48.1 task 分支第 2 态：未勾选（!checkbox.checked）才置 checked=true', () => {
  // 修复前是无条件的 checkbox.checked = !checkbox.checked；修复后必须是按当前值分三态。
  assert.doesNotMatch(branch, /checkbox\.checked = !checkbox\.checked/,
    '两态翻转写法必须移除，改为按 checked 分态')
  assert.match(branch, /else if \(!checkbox\.checked\) \{/)
  assert.match(branch, /checkbox\.checked = true/)
  assert.match(branch, /checkbox\.setAttribute\('aria-label', '已完成待办'\)/)
})

test('48.1 task 分支第 3 态：已勾选再点移除勾选框（checkbox.remove），列表项保留', () => {
  assert.match(branch, /else \{[\s\S]*?checkbox\.remove\(\)[\s\S]*?\}/,
    '已勾选分支必须调用 checkbox.remove()')
  // 移除的是 input 勾选框，不得移除 <li> / <ul> 本身。
  assert.doesNotMatch(branch, /item\.remove\(\)/, '第三态不得删除列表项 item')
  assert.doesNotMatch(branch, /\.replaceWith\(/, '第三态不得替换列表节点')
})

test('48.1 第三态不拆列表：task 分支不得调用 unwrapListItemAsParagraph', () => {
  // 退回普通段落（连圆点去掉）是 ☰ 列表按钮的职责，task 第三态只去勾选框、保留圆点。
  // 注释里允许出现该 helper 名作说明，这里只禁止真正的调用形态（带括号）。
  assert.doesNotMatch(branch, /unwrapListItemAsParagraph\s*\(/,
    'task 分支禁止拆列表退回段落；该 helper 只属于 list/ordered 分支')
})

test('48.1 三态判定顺序：无框 → 未勾选 → 已勾选移除，且 caretItem 始终指向 item', () => {
  const noBox = branch.indexOf('if (!checkbox)')
  const unchecked = branch.indexOf('else if (!checkbox.checked)')
  const remove = branch.indexOf('checkbox.remove()')
  assert.ok(noBox > 0 && unchecked > noBox && remove > unchecked,
    '三态分支顺序必须是 无框建框 → 未勾选置勾选 → 已勾选移除')
  assert.match(branch, /caretItem = item/, 'caretItem 必须仍指向 item（元素未被移除）')
})

test('48.1 无 <li> 时的建项兜底逻辑零改动（wrapElementAsListItem / insertUnorderedList）', () => {
  assert.match(branch, /item = wrapElementAsListItem\(listWrapTarget, false\)/)
  assert.match(branch, /document\.execCommand\('insertUnorderedList'\)/)
})

test('48.1 函数末尾仍统一走 restoreCaretAfterFormat 光标恢复（2026-12-05 修复不回归）', () => {
  const applyStart = mdpreviewSrc.indexOf('applyFormat(kind: string): void {')
  // 实现体结尾：下一个同级方法 editHistory 的实现签名（接口声明在前，这里取实现之后的）。
  const implEnd = mdpreviewSrc.indexOf("editHistory(action: 'undo' | 'redo'): void {", applyStart)
  const tail = mdpreviewSrc.slice(applyStart, implEnd)
  assert.match(tail, /replaceSourceBlock\(block\)/)
  assert.match(tail, /restoreCaretAfterFormat\(caretItem, preWrapRange\)/)
})

test('48.1 序列化契约：serializeList 无框项输出普通 "- "，有框按 checked 输出 [x]/[ ]', () => {
  const fnStart = mdpreviewSrc.indexOf('function serializeList(')
  assert.ok(fnStart > 0)
  const fnBody = mdpreviewSrc.slice(fnStart, mdpreviewSrc.indexOf('\nfunction ', fnStart + 1))
  assert.match(fnBody, /checkbox\.checked \? '- \[x\] ' : '- \[ \] '/)
  assert.match(fnBody, /ordered \? `\$\{index \+ 1\}\. ` : '- '/,
    '无 checkbox 时必须回落到普通无序列表标记 "- "')
})

test('48.2 rawfile bundle 已随源码重打包，含第三态两个 aria-label 文案', () => {
  // esbuild 默认 charset=ascii，会把中文字符串字面量编码成 \uXXXX 转义，
  // 直接 includes 中文恒为 false；先把 \uXXXX 解码回字符再断言（build.mjs 未显式开 utf8）。
  const decoded = mdpreviewBundle.replace(
    /\\u([0-9a-fA-F]{4})/g,
    (_match, hex) => String.fromCharCode(parseInt(hex, 16)))
  assert.ok(decoded.includes('已完成待办'),
    'bundle 解码后必须含已勾选态文案，疑似未重打包')
  assert.ok(decoded.includes('未完成待办'),
    'bundle 解码后必须含未勾选态文案，疑似未重打包')
  // 不在 bundle 上做「取反赋值」反向守卫：压缩后全仓仅剩的一处
  // e.checked=!e.checked 来自预览区实体框点击 toggleSimpleTaskBox（index.ts:3005，合法翻转），
  // 与 applyFormat 的 task 分支无法在 minify 后按作用域区分。两态取反的防线已由
  // 上方测试 2 在源码 task 分支切片内 doesNotMatch 覆盖，这里只守「源码与产物同步」。
})

test('48.2 专业模式 mdeditor 不在本版范围：本测试只断言 mdpreview，不要求 mdeditor 三态', () => {
  // 占位守卫，明确边界：mdeditor（CodeMirror）维持其原有「段落 ↔ task 前缀」两态，
  // 若未来要对齐三态需单独立项。这里仅确认本版测试没有误改 mdeditor 源。
  const mdeditorFormat = readFileSync(
    new URL('../../web/mdeditor/src/markdownFormat.ts', import.meta.url), 'utf8')
  assert.ok(mdeditorFormat.includes("kind === 'task'") || mdeditorFormat.includes("'task'"),
    'mdeditor task 处理应保持存在（本版不改动它）')
})
