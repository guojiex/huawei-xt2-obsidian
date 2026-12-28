import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelFormulaPanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelFormulaPanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelFormulaPanel({')) + 18)

test('103.1 公式面板是有界纯视图：3 个 @Prop、3 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelFormulaPanel\s*\{/)
  for (const name of ['formulaValue', 'formulaMessage', 'inlineFormula']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 3)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onDraftChange', 'onApply', 'onPreviewError']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit/)
  assert.doesNotMatch(child, /saveBlockPanelFormula|replaceBlockPanelInlineSource|recordBackgroundFailure/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  assert.equal(count(child, 'this.onDraftChange(value);'), 1)
  assert.equal(count(child, 'this.onApply();'), 1)
  assert.equal(count(child, 'this.onPreviewError();'), 1)
})

test('103.2 父组件只保留公式状态真源与写回链，移除旧公式 UI', () => {
  assert.match(parent, /import \{ BlockPanelFormulaPanel \} from '\.\/BlockPanelFormulaPanel';/)
  assert.equal(count(parent, 'BlockPanelFormulaPanel({'), 1)
  assert.doesNotMatch(parent, /FormulaPreviewWeb/)
  assert.doesNotMatch(parent, /Text\('LaTeX'\)/)
  assert.doesNotMatch(parent, /TextArea\(\{ text: this\.blockPanelFormulaValue \}\)/)
  assert.doesNotMatch(parent, /Button\('应用'\)\s*\n\s*\.onClick\(\(\): void => \{ void this\.saveBlockPanelFormula\(\); \}\)/)
  for (const state of ['Ready', 'Value', 'Message']) {
    assert.match(parent, new RegExp(`@State blockPanelFormula${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelFormulaRaw: string = '';/)
  assert.match(parent, /private blockPanelFormulaModel: FormulaSourceModel \| null = null;/)
  assert.match(parent, /private async loadBlockPanelFormula\(/)
  assert.match(parent, /private async saveBlockPanelFormula\(/)
})

test('103.2 父组件下传当前值，输入 / 应用 / 预览失败回调原方法', () => {
  assert.match(wiring, /formulaValue: this\.blockPanelFormulaValue/)
  assert.match(wiring, /formulaMessage: this\.blockPanelFormulaMessage/)
  assert.match(wiring, /inlineFormula: this\.blockPanelFormulaModel !== null && this\.blockPanelFormulaModel\.inline/)
  assert.match(wiring, /this\.updateBlockPanelFormulaDraft\(value\)/)
  assert.match(wiring, /void this\.saveBlockPanelFormula\(\)/)
  assert.match(wiring, /this\.recordBackgroundFailure\('editor_preview', 'bridge', 'unknown', 'status_unknown', 'retry'\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelFormula(?:Value|Message|Ready|Raw|Model)\s*=/)
})

test('103.2 输入即时上抛；应用读取父组件当前草稿再走原写回链', () => {
  const update = method(parent, '  private updateBlockPanelFormulaDraft(')
  assert.match(update, /this\.blockPanelFormulaValue = value;/)
  const save = method(parent, '  private async saveBlockPanelFormula(')
  assert.match(save, /MarkdownComplexBlockEdit\.serializeFormula\(\s*model, this\.blockPanelFormulaValue\)/)
  assert.match(save, /this\.replaceBlockPanelInlineSource\(/)
  assert.doesNotMatch(child, /this\.formulaValue\s*=/)
  assert.match(child, /\.onChange\(\(value: string\): void => \{ this\.onDraftChange\(value\); \}\)/)
})

test('103.3 公式 UI 只存在一份，LaTeX / 预览 / 消息 / 应用条件不变', () => {
  assert.equal(count(child, 'TextArea({ text: this.formulaValue })'), 1)
  assert.equal(count(child, 'Text(\'LaTeX\')'), 1)
  assert.equal(count(child, "Button('应用')"), 1)
  assert.match(child, /FormulaPreviewWeb\(\{\s*expression: this\.formulaValue,\s*displayMode: !this\.inlineFormula,\s*onError: \(\): void => \{ this\.onPreviewError\(\); \}/)
  assert.match(child, /if \(this\.formulaMessage\.length > 0\) \{\s*Text\(this\.formulaMessage\)/)
  assert.match(child, /\.height\(Size\.touch \* 2\)/)
  assert.match(child, /\.height\(Size\.touch \* 3\)/)
  assert.match(child, /\.fontFamily\('monospace'\)/)
  for (const copy of ['LaTeX', '应用']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
  assert.ok(child.includes(".accessibilityText('LaTeX 公式')"))
  assert.ok(child.includes(".accessibilityText('公式实时预览')"))
})

test('103.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ FontSize, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s2', 'Space.s3', 'Size.touch', 'FontSize.body2', 'FontSize.caption']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
