import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelTablePanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

const wiring = parent.slice(parent.indexOf('BlockPanelTablePanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelTablePanel({')) + 18)

test('106.1 表格结构面板是有界纯视图：5 个 @Prop、3 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelTablePanel\s*\{/)
  for (const name of ['editable', 'tableRow', 'tableColumns', 'rowSide', 'columnSide']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 5)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onRowSideChange', 'onColumnSideChange', 'onApply']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.equal((child.match(/^\s*@Builder\b/gm) || []).length, 2)
  assert.match(child, /@Builder\s+DirectionOption\(/)
  assert.match(child, /@Builder\s+StructurePanelAction\(/)
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit/)
  assert.doesNotMatch(child, /applyTableStructureOperation|replaceBlockSource|tableInsertRowSide|tableInsertColumnSide/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  assert.equal(count(child, 'this.onRowSideChange(side);'), 1)
  assert.equal(count(child, 'this.onColumnSideChange(side);'), 1)
  assert.equal(count(child, 'this.onApply(type, side);'), 1)
})

test('106.2 父组件保留方向真源与结构操作链，移除旧三个表格 Builder', () => {
  assert.match(parent, /import \{ BlockPanelTablePanel \} from '\.\/BlockPanelTablePanel';/)
  assert.equal(count(parent, 'BlockPanelTablePanel({'), 1)
  assert.doesNotMatch(parent, /\bTableDirectionOption\s*\(/)
  assert.doesNotMatch(parent, /\bTableStructurePanelAction\s*\(/)
  assert.doesNotMatch(parent, /\bTableStructurePanel\s*\(/)
  assert.match(parent, /@State tableInsertRowSide: string = 'down';/)
  assert.match(parent, /@State tableInsertColumnSide: string = 'right';/)
  assert.match(parent, /private applyTableStructureOperation\(/)
  assert.match(parent, /this\.applyTableOp\(pane, type, side\)/)
  assert.match(parent, /type === 'table'\) \{\s*BlockPanelTablePanel\(\{/)
})

test('106.2 父组件下传当前方向与坐标，回调更新原状态 / 执行原结构链', () => {
  assert.match(wiring, /editable: this\.blockPanelAnchor !== null && this\.blockPanelAnchor\.tableStructureEditable/)
  assert.match(wiring, /tableRow: this\.blockPanelAnchor !== null \? this\.blockPanelAnchor\.tableRow : 0/)
  assert.match(wiring, /tableColumns: this\.blockPanelAnchor !== null \? this\.blockPanelAnchor\.tableColumns : 0/)
  assert.match(wiring, /rowSide: this\.tableInsertRowSide/)
  assert.match(wiring, /columnSide: this\.tableInsertColumnSide/)
  assert.match(wiring, /this\.tableInsertRowSide = side;/)
  assert.match(wiring, /this\.tableInsertColumnSide = side;/)
  assert.match(wiring, /this\.applyTableStructureOperation\(this\.blockPanelPane, type, side\)/)
})

test('106.3 方向选择与结构动作原样迁移：文案、条件、禁用提示', () => {
  assert.match(child, /\.width\(Size\.touch \* 1\.5\)/)
  assert.match(child, /\.height\(Size\.touch\)/)
  assert.match(child, /\.backgroundColor\(selected \? \$r\('app\.color\.brand_bg'\) : \$r\('app\.color\.bg_secondary'\)\)/)
  assert.match(child, /\.accessibilityText\(`\$\{axis === 'row' \? '行' : '列'\}插入方向：\$\{label\}`\)/)
  assert.match(child, /Icon\(icon, Space\.s5, \$r\('app\.color\.text_primary'\)\)/)
  assert.match(child, /\.enabled\(enabled\)/)
  assert.match(child, /this\.DirectionOption\('row', 'up', '上方', this\.rowSide === 'up'\)/)
  assert.match(child, /this\.DirectionOption\('row', 'down', '下方', this\.rowSide === 'down'\)/)
  assert.match(child, /this\.DirectionOption\('column', 'left', '左侧', this\.columnSide === 'left'\)/)
  assert.match(child, /this\.DirectionOption\('column', 'right', '右侧', this\.columnSide === 'right'\)/)
  assert.match(child, /this\.StructurePanelAction\('插入行', 'plus', 'insertRow', this\.rowSide,\s*this\.tableRow > 0 \|\| this\.rowSide === 'down'\)/)
  assert.match(child, /this\.StructurePanelAction\('插入列', 'plus', 'insertColumn', this\.columnSide, true\)/)
  assert.match(child, /this\.StructurePanelAction\('删除当前行', 'trash', 'deleteRow', 'down',\s*this\.tableRow > 0\)/)
  assert.match(child, /this\.StructurePanelAction\('删除当前列', 'trash', 'deleteColumn', 'left',\s*this\.tableColumns > 1\)/)
  assert.match(child, /if \(this\.tableRow === 0 && this\.rowSide === 'up'\) \{\s*Text\('表头上方不能插入行'\)/)
  assert.match(child, /if \(this\.tableRow === 0\) \{\s*Text\('表头行不能删除'\)/)
  assert.match(child, /if \(this\.tableColumns <= 1\) \{\s*Text\('至少保留一列'\)/)
  assert.match(child, /if \(this\.editable\) \{\s*Column\(\{ space: Space\.s2 \}\)/)
  assert.match(child, /\.padding\(\{ left: Space\.s3, right: Space\.s3, top: Space\.s2, bottom: Space\.s2 \}\)/)
  for (const copy of ['插入行', '上方', '下方', '插入列', '左侧', '右侧', '删除', '删除当前行',
    '删除当前列', '表头上方不能插入行', '表头行不能删除', '至少保留一列']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
})

test('106.3 子组件只引用设计 token 并复用现有图标，不新增资源', () => {
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  assert.match(child, /import \{ Icon \} from '\.\.\/common\/Icons';/)
  for (const token of ['Space.s2', 'Space.s3', 'Space.s5', 'Size.touch', 'FontSize.body2',
    'FontSize.caption', 'Radius.control']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b|sys\.symbol/)
  assert.ok(child.includes("'plus'") && child.includes("'trash'"))
})
