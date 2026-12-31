import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelListPanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiringStart = parent.indexOf('BlockPanelListPanel({')
const wiring = parent.slice(wiringStart,
  parent.indexOf('\n                })', wiringStart) + 19)

test('108.1 列表面板是有界纯视图：8 个 @Prop、7 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelListPanel\s*\{/)
  for (const name of ['items', 'kind', 'kindOptions', 'dirty', 'saving',
    'inlineStale', 'inlineItems', 'inlineRows']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 8)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onKindChange', 'onItemBodyChange', 'onToggleTask',
    'onRemoveItem', 'onAddItem', 'onApply', 'onOpenInlineItem']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.equal((child.match(/^\s*@Builder\b/gm) || []).length, 1)
  assert.match(child, /@Builder\s+ListInlineChips\(itemIndex: number\)/)
  // 允许像 BlockPanelFrontmatter 一样只导入纯 model 类型，不允许碰写回静态调用 / bridge / vault
  assert.match(child, /import \{ ListItemSourceModel \} from '\.\.\/model\/MarkdownComplexBlockEdit';/)
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit\./)
  assert.doesNotMatch(child, /adoptListModel|loadBlockPanelList|saveBlockPanelList|openBlockInlineItem|replaceBlockSource|blockPanelListModel|blockPanelAnchor/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  for (const call of ['this.onKindChange(option.kind);', 'this.onItemBodyChange(index, value);',
    'this.onToggleTask(index);', 'this.onRemoveItem(index);',
    'this.onAddItem(this.items.length - 1);', 'this.onApply();',
    'this.onOpenInlineItem(inlineItem);']) {
    assert.equal(count(child, call), 1, `回调应只调用一次：${call}`)
  }
})

test('108.2 父组件保留列表状态簇与加载 / 写回链，移除旧两个 Builder', () => {
  assert.match(parent, /import \{ BlockPanelListPanel \} from '\.\/BlockPanelListPanel';/)
  assert.equal(count(parent, 'BlockPanelListPanel({'), 1)
  assert.doesNotMatch(parent, /@Builder\s+BlockPanelListPanel\(/)
  assert.doesNotMatch(parent, /@Builder\s+BlockPanelListInlineChips\(/)
  assert.doesNotMatch(parent, /this\.BlockPanelListPanel\(\)/)
  for (const state of ['blockPanelListReady', 'blockPanelListUnsupported', 'blockPanelListItems',
    'blockPanelListKind', 'blockPanelListDirty', 'blockPanelListSaving',
    'blockPanelListInlineStale', 'blockPanelListMessage']) {
    assert.match(parent, new RegExp(`@State ${state}`), `缺父状态 ${state}`)
  }
  for (const field of ['blockPanelListModel', 'blockPanelListSnapshot', 'blockPanelListFrom',
    'blockPanelListTo', 'blockPanelListRevision', 'blockPanelListRequestId']) {
    assert.match(parent, new RegExp(`private ${field}`), `缺父字段 ${field}`)
  }
  for (const signature of ['private adoptListModel(', 'private async loadBlockPanelList(',
    'private onListItemBodyChange(', 'private onListKindChange(',
    'private onToggleListItemTask(', 'private onAddListItem(', 'private onRemoveListItem(',
    'private inlineItemsForListRow(', 'private async saveBlockPanelList(',
    'private openBlockInlineItem(']) {
    assert.match(parent, new RegExp(signature.replace(/[()]/g, '\\$&')), `缺父方法 ${signature}`)
  }
})

test('108.2 父组件下传当前状态与分组，7 个回调全部指向原方法', () => {
  assert.match(wiring, /items: this\.blockPanelListItems/)
  assert.match(wiring, /kind: this\.blockPanelListKind/)
  assert.match(wiring, /kindOptions: this\.listKindOptions\(\)/)
  assert.match(wiring, /dirty: this\.blockPanelListDirty/)
  assert.match(wiring, /saving: this\.blockPanelListSaving/)
  assert.match(wiring, /inlineStale: this\.blockPanelListInlineStale/)
  assert.match(wiring, /inlineItems: this\.blockPanelInlineItems/)
  assert.match(wiring, /inlineRows: this\.listInlineRows\(\)/)
  assert.match(wiring, /this\.onListKindChange\(kind\)/)
  assert.match(wiring, /this\.onListItemBodyChange\(index, body\)/)
  assert.match(wiring, /this\.onToggleListItemTask\(index\)/)
  assert.match(wiring, /this\.onRemoveListItem\(index\)/)
  assert.match(wiring, /this\.onAddListItem\(index\)/)
  assert.match(wiring, /void this\.saveBlockPanelList\(\)/)
  assert.match(wiring, /this\.openBlockInlineItem\(item\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelList(?:Items|Kind|Dirty|Saving|InlineStale)\s*=/)
})

test('108.2 listInlineRows 只组装既有分组结果，不改分组与写回逻辑', () => {
  const rows = method(parent, '  private listInlineRows(')
  assert.match(rows, /const rows: PreviewBlockInlineItem\[\]\[\] = \[\]/)
  assert.match(rows, /index < this\.blockPanelListItems\.length/)
  assert.match(rows, /rows\.push\(this\.inlineItemsForListRow\(index\)\)/)
  assert.doesNotMatch(rows, /replaceBlockSource|fileIo\.|writeSync|adoptListModel/)
  const group = method(parent, '  private inlineItemsForListRow(')
  assert.match(group, /this\.listItemIndexOfInlineItem\(inlineItem\)/)
  assert.match(group, /this\.blockPanelInlineItems/)
})

test('108.3 分段、逐项行、芯片与动作行的文案 / a11y / 条件逐项等价', () => {
  assert.match(child, /ForEach\(this\.kindOptions, \(option: ListKindOption\)/)
  assert.match(child, /\.accessibilityText\(`列表类型：\$\{option\.label\}`\)/)
  assert.match(child, /option\.kind === this\.kind\s*\? \$r\('app\.color\.on_brand'\) : \$r\('app\.color\.text_primary'\)/)
  assert.match(child, /ForEach\(this\.items, \(item: ListItemSourceModel, index: number\)/)
  assert.match(child, /if \(item\.kind === 'task'\) \{\s*Button\(\{ type: ButtonType\.Circle \}\)/)
  assert.match(child, /Icon\('check', Space\.s4, item\.taskChecked/)
  assert.match(child, /\.accessibilityText\(item\.taskChecked \? `取消勾选第 \$\{index \+ 1\} 项` : `勾选第 \$\{index \+ 1\} 项`\)/)
  assert.match(child, /TextInput\(\{ text: item\.body, placeholder: '输入这一项的内容' \}\)/)
  assert.match(child, /\.accessibilityText\(`第 \$\{index \+ 1\} 项正文`\)/)
  assert.match(child, /\.enabled\(this\.items\.length > 1\)/)
  assert.match(child, /\.opacity\(this\.items\.length > 1 \? 1 : 0\.4\)/)
  assert.match(child, /\.accessibilityText\(`删除第 \$\{index \+ 1\} 项`\)/)
  assert.match(child, /this\.ListInlineChips\(index\)/)
  assert.match(child, /\.accessibilityText\('添加一项'\)/)
  assert.match(child, /\.enabled\(this\.dirty && !this\.saving\)/)
  assert.match(child, /\.opacity\(this\.dirty && !this\.saving \? 1 : 0\.4\)/)
  assert.match(child, /\.accessibilityText\('应用列表修改'\)/)
  for (const copy of ['无序', '有序', '任务', '添加一项', '应用',
    '正文已修改，内联项请用源码编辑或保存后重新打开']) {
    assert.ok(child.includes(copy) || parent.includes(copy), `缺文案：${copy}`)
  }
})

test('108.3 内联项芯片按行分组、标签走既有零状态逻辑，stale 两态互斥', () => {
  assert.match(child, /import \{ BlockPanelText, ListKindOption \} from '\.\.\/model\/BlockPanelText';/)
  assert.match(child, /if \(!this\.inlineStale && this\.inlineItems\.length > 0\)/)
  assert.match(child, /ForEach\(this\.inlineRows\[itemIndex\], \(inlineItem: PreviewBlockInlineItem\)/)
  assert.match(child, /Text\(BlockPanelText\.inlineItemLabel\(this\.inlineItems, inlineItem\)\)/)
  assert.match(child, /\.accessibilityText\(`编辑\$\{BlockPanelText\.inlineItemLabel\(this\.inlineItems, inlineItem\)\}`\)/)
  assert.match(child, /\$\{inlineItem\.index\}:\$\{inlineItem\.type\}:\$\{inlineItem\.from\}:\$\{inlineItem\.to\}/)
  assert.match(child, /\} else if \(this\.inlineStale && this\.inlineItems\.length > 0\)/)
  assert.match(child, /Text\('正文已修改，内联项请用源码编辑或保存后重新打开'\)/)
  assert.doesNotMatch(child, /blockPanelInlineItemLabel|listItemIndexOfInlineItem|listItemMarkerLength/)
})

test('108.3 列表项 ForEach key 只用稳定 rowId，子组件只引用 token 不散写数值', () => {
  const keyStart = child.indexOf('}, (item: ListItemSourceModel): string =>')
  assert.ok(keyStart >= 0)
  const keyTail = child.slice(keyStart)
  assert.match(keyTail, /`list-row-\$\{item\.rowId\}`/)
  assert.doesNotMatch(keyTail, /\$\{[^}]*index[^}]*\}/)
  assert.doesNotMatch(keyTail, /\$\{[^}]*item\.body[^}]*\}/)
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  assert.match(child, /import \{ Icon \} from '\.\.\/common\/Icons';/)
  for (const token of ['Space.s1', 'Space.s2', 'Space.s3', 'Space.s4',
    'Size.buttonH', 'FontSize.body2', 'FontSize.caption',
    'Radius.control', 'Radius.full']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  const naked = child.match(/\.(width|height|padding|fontSize|borderRadius)\(\s*(?!0\s*\))\d+(\.\d+)?\s*\)/g)
  assert.equal(naked, null, `发现裸数值修饰：${naked && naked.join(', ')}`)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b|sys\.symbol/)
  assert.ok(child.includes("'plus'") && child.includes("'trash'") && child.includes("'check'"))
})
