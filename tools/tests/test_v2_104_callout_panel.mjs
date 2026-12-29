import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelCalloutPanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelCalloutPanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelCalloutPanel({')) + 18)

test('104.1 提示块面板是有界纯视图：10 个 @Prop、4 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelCalloutPanel\s*\{/)
  for (const name of ['ready', 'hasModel', 'knownType', 'typeText', 'typeOptions', 'typeIndex',
    'typeValue', 'title', 'fold', 'message']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 10)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onTitleDraftChange', 'onTitleCommit', 'onSelectType', 'onSelectFold']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit/)
  assert.doesNotMatch(child, /saveBlockPanelCallout|replaceBlockPanelInlineSource/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  assert.equal(count(child, 'this.onTitleDraftChange(value);'), 1)
  assert.equal(count(child, 'this.onTitleCommit();'), 2)
  assert.equal(count(child, 'this.onSelectType(index);'), 1)
  assert.equal(count(child, 'this.onSelectFold(index);'), 1)
})

test('104.2 父组件只保留提示块状态真源与写回链，移除旧控件 UI', () => {
  assert.match(parent, /import \{ BlockPanelCalloutPanel \} from '\.\/BlockPanelCalloutPanel';/)
  assert.equal(count(parent, 'BlockPanelCalloutPanel({'), 1)
  assert.doesNotMatch(parent, /Text\('类型'\)/)
  assert.doesNotMatch(parent, /Text\('标题'\)/)
  assert.doesNotMatch(parent, /Text\('折叠'\)/)
  assert.doesNotMatch(parent, /TextInput\(\{ text: this\.blockPanelCalloutTitle/)
  assert.doesNotMatch(parent, /Select\(this\.blockPanelCalloutTypeOptions\(\)\)/)
  assert.doesNotMatch(parent, /Select\(this\.blockPanelCalloutFoldOptions\(\)\)/)
  for (const state of ['Ready', 'Title', 'Fold', 'Message', 'Saving']) {
    assert.match(parent, new RegExp(`@State blockPanelCallout${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelCalloutRaw: string = '';/)
  assert.match(parent, /private blockPanelCalloutModel: CalloutSourceModel \| null = null;/)
  assert.match(parent, /private blockPanelCalloutSaveTail: Promise<void> = Promise\.resolve\(\);/)
  assert.match(parent, /private async loadBlockPanelCallout\(/)
  assert.match(parent, /private async saveBlockPanelCalloutType\(/)
  assert.match(parent, /private async saveBlockPanelCalloutFold\(/)
  assert.match(parent, /private saveBlockPanelCalloutField\(/)
})

test('104.2 父组件下传当前值，标题 / 类型 / 折叠回调原方法', () => {
  assert.match(wiring, /ready: this\.blockPanelCalloutReady/)
  assert.match(wiring, /hasModel: this\.blockPanelCalloutModel !== null/)
  assert.match(wiring, /knownType: this\.blockPanelCalloutModel !== null && this\.blockPanelCalloutModel\.knownType/)
  assert.match(wiring, /typeText: this\.blockPanelCalloutModel !== null \? this\.blockPanelCalloutModel\.type : ''/)
  assert.match(wiring, /typeOptions: this\.blockPanelCalloutTypeOptions\(\)/)
  assert.match(wiring, /typeIndex: this\.blockPanelCalloutTypeIndex\(\)/)
  assert.match(wiring, /typeValue: this\.blockPanelCalloutTypeValue\(\)/)
  assert.match(wiring, /title: this\.blockPanelCalloutTitle/)
  assert.match(wiring, /fold: this\.blockPanelCalloutFold/)
  assert.match(wiring, /message: this\.blockPanelCalloutMessage/)
  assert.match(wiring, /this\.updateBlockPanelCalloutTitleDraft\(value\)/)
  assert.match(wiring, /this\.commitBlockPanelCalloutTitle\(\)/)
  assert.match(wiring, /void this\.saveBlockPanelCalloutType\(index\)/)
  assert.match(wiring, /void this\.saveBlockPanelCalloutFold\(index\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelCallout(?:Ready|Title|Fold|Message|Saving|Raw|Model)\s*=/)
})

test('104.2 标题草稿即时上抛；提交读取父组件当前草稿再走原写回链', () => {
  const update = method(parent, '  private updateBlockPanelCalloutTitleDraft(')
  assert.match(update, /this\.blockPanelCalloutTitle = value;/)
  const commit = method(parent, '  private commitBlockPanelCalloutTitle(')
  assert.match(commit, /this\.saveBlockPanelCalloutField\('title', this\.blockPanelCalloutTitle\)/)
  const save = method(parent, '  private saveBlockPanelCalloutField(')
  assert.match(save, /this\.applyBlockPanelCalloutField\(field, value\)/)
  assert.doesNotMatch(child, /this\.title\s*=/)
  assert.match(child, /\.onChange\(\(value: string\): void => \{ this\.onTitleDraftChange\(value\); \}\)/)
  assert.match(child, /\.onSubmit\(\(\): void => \{ this\.onTitleCommit\(\); \}\)/)
  assert.match(child, /\.onBlur\(\(\): void => \{ this\.onTitleCommit\(\); \}\)/)
})

test('104.3 控件只存在一份，类型 / 标题 / 折叠与消息条件不变', () => {
  assert.equal(count(child, 'Select(this.typeOptions)'), 1)
  assert.equal(count(child, 'TextInput({ text: this.title, placeholder: \'留空则使用默认标题\' })'), 1)
  assert.equal(count(child, 'Select(BlockPanelText.calloutFoldOptions())'), 1)
  assert.match(child, /if \(this\.ready && this\.hasModel\) \{\s*if \(this\.knownType\) \{\s*Column\(\{ space: Space\.s1 \}\) \{\s*Text\('类型'\)/)
  assert.match(child, /} else \{\s*Text\(`类型 · 保留：\$\{this\.typeText\}`\)/)
  assert.match(child, /if \(this\.knownType\) \{\s*Column\(\{ space: Space\.s1 \}\) \{\s*Text\('折叠'\)/)
  assert.match(child, /} else \{\s*Text\(this\.message\)/)
  assert.match(child, /if \(this\.message\.length > 0 && this\.hasModel\) \{\s*Text\(this\.message\)/)
  for (const copy of ['类型', '标题', '留空则使用默认标题', '折叠']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
  assert.ok(child.includes(".accessibilityText('提示块标题')"))
  assert.match(child, /\.selected\(BlockPanelText\.calloutFoldIndex\(this\.fold\)\)/)
  assert.match(child, /\.value\(BlockPanelText\.calloutFoldValue\(this\.fold\)\)/)
})

test('104.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ BlockPanelText \} from '\.\.\/model\/BlockPanelText';/)
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s1', 'Space.s2', 'Space.s3', 'Size.touch', 'Size.buttonH',
    'FontSize.body2', 'FontSize.caption', 'Radius.control']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
