import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const source = readFileSync(new URL('../src/index.ts', import.meta.url), 'utf8')

/**
 * 2026-12-03 真机反馈：简单模式里有序 / 无序列表的标记（「1.」/圆点）删不掉 ——
 * 光标贴在列表项正文开头按删除键毫无反应，列表项永远残留标记。
 * 根因：标记是 <ol>/<ul> 的原生渲染，不在文本流里；ArkWeb 的 deleteContentBackward
 * 只删文本，不做「把该项转成普通段落」的 outdent。
 * 修复：beforeinput 拦截 deleteContentBackward，光标正贴在顶层列表项正文起点时
 * 非首项并入上一项、首项拆成普通段落（空列表项等价于删标记），再 replaceSourceBlock
 * 落回源码。下面把这些接线钉死。
 */
test('beforeinput 拦截 deleteContentBackward，命中列表标记起点时接管删除', () => {
  const handler = source.slice(
    source.indexOf("contentElement.addEventListener('beforeinput'"),
    source.indexOf("contentElement.addEventListener('paste'")
  )
  assert.match(
    handler,
    /if \(event\.inputType === 'deleteContentBackward' && !editableComposing\)/,
    '只拦 deleteContentBackward，且组合输入期间不接管'
  )
  assert.match(handler, /caretAtListMarkerStart\(\)/, '必须先做光标位置判定')
  assert.match(handler, /event\.preventDefault\(\)/, '命中后要拦掉原生删除')
  assert.match(
    handler,
    /removeListItemMarkerAtCaret\(markerHit\.block, markerHit\.list, markerHit\.item\)/,
    '接管后必须执行标记删除并落回源码'
  )
})

test('光标判定只认顶层列表项的标记起点', () => {
  const detector = source.slice(
    source.indexOf('function caretAtListMarkerStart'),
    source.indexOf('function removeListItemMarkerAtCaret')
  )
  assert.match(detector, /!selection\.isCollapsed\) return null/, '非折叠选区不接管')
  assert.match(detector, /startElement\.closest\('li'\)/, '光标必须在列表项内')
  assert.match(
    detector,
    /\(list\.tagName !== 'UL' && list\.tagName !== 'OL'\)\) return null/,
    '只认 UL/OL 列表'
  )
  assert.match(detector, /closest\('\[data-simple-editable="true"\]'\)/, '锁定块与提示块正文不接管')
  assert.match(
    detector,
    /block\.firstElementChild !== list\) return null/,
    '嵌套列表项不接管（其父列表不是块的首元素）'
  )
  assert.match(
    detector,
    /item\.querySelector\(':scope > ul, :scope > ol'\) !== null\) return null/,
    '自带嵌套子列表的项不接管，避免打断嵌套缩进'
  )
  assert.match(
    detector,
    /probe\.toString\(\) !== ''\) return null/,
    '光标到项起点的区间必须为空（复选框不产生文本，任务项同样命中）'
  )
})

test('标记删除：非首项并入上一项、首项拆成普通段落、结果落回源码', () => {
  const remover = source.slice(
    source.indexOf('function removeListItemMarkerAtCaret'),
    source.indexOf("contentElement.addEventListener('compositionstart'")
  )
  assert.match(remover, /previous\.tagName === 'LI'/, '非首项才走并入分支')
  assert.match(
    remover,
    /child\.tagName === 'INPUT'[\s\S]{0,120}continue/,
    '任务复选框不随正文搬移（标记整体消失，而不是把框搬进上一项）'
  )
  assert.match(
    remover,
    /child\.tagName === 'UL' \|\| child\.tagName === 'OL'\)\) \{[\s\S]{0,80}insertBefore = child/,
    '并入时插在上一项嵌套列表之前，不打断嵌套缩进'
  )
  assert.match(
    remover,
    /document\.createElement\('p'\)/,
    '首项拆成普通段落（标记删除后不再是列表项）'
  )
  assert.match(remover, /paragraph\.appendChild\(document\.createElement\('br'\)\)/, '空项也要留可编辑行')
  assert.match(remover, /if \(list\.children\.length === 0\) list\.remove\(\)/, '列表空了整表消失')
  assert.match(remover, /replaceSourceBlock\(block\)/, '删除结果必须重新序列化落回源码')
})
