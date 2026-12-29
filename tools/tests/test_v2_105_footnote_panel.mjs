import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelFootnotePanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelFootnotePanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelFootnotePanel({')) + 18)

test('105.1 脚注面板是有界纯视图：7 个 @Prop、3 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelFootnotePanel\s*\{/)
  for (const name of ['ready', 'editable', 'body', 'message', 'saving', 'jumpFrom', 'isFootnoteRef']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 7)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onBodyDraftChange', 'onApply', 'onJump']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit|MarkdownInlineParser/)
  assert.doesNotMatch(child, /saveBlockPanelFootnote|jumpBlockPanelFootnote|replaceBlockSource/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  assert.equal(count(child, 'this.onBodyDraftChange(value);'), 1)
  assert.equal(count(child, 'this.onApply();'), 1)
  assert.equal(count(child, 'this.onJump();'), 1)
})

test('105.2 父组件只保留脚注状态真源与写回链，移除旧控件 UI', () => {
  assert.match(parent, /import \{ BlockPanelFootnotePanel \} from '\.\/BlockPanelFootnotePanel';/)
  assert.equal(count(parent, 'BlockPanelFootnotePanel({'), 1)
  assert.doesNotMatch(parent, /Text\('脚注正文'\)/)
  assert.doesNotMatch(parent, /TextArea\(\{ text: this\.blockPanelFootnoteBody \}\)/)
  assert.doesNotMatch(parent, /Button\(this\.blockPanelAnchor\.tapType === 'footnoteRef' \? '跳到定义处' : '跳回引用处'\)/)
  for (const state of ['Ready', 'Editable', 'HasDefinition', 'Body', 'Message', 'Saving', 'JumpFrom']) {
    assert.match(parent, new RegExp(`@State blockPanelFootnote${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelFootnoteLabel: string = '';/)
  assert.match(parent, /private blockPanelFootnoteSourceSnapshot: string = '';/)
  assert.match(parent, /private blockPanelFootnoteModel: FootnoteSourceModel \| null = null;/)
  assert.match(parent, /private async loadBlockPanelFootnote\(/)
  assert.match(parent, /private async saveBlockPanelFootnote\(/)
  assert.match(parent, /private async jumpBlockPanelFootnote\(/)
})

test('105.2 父组件下传当前值，正文 / 应用 / 跳转回调原方法', () => {
  assert.match(wiring, /ready: this\.blockPanelFootnoteReady/)
  assert.match(wiring, /editable: this\.blockPanelFootnoteEditable/)
  assert.match(wiring, /body: this\.blockPanelFootnoteBody/)
  assert.match(wiring, /message: this\.blockPanelFootnoteMessage/)
  assert.match(wiring, /saving: this\.blockPanelFootnoteSaving/)
  assert.match(wiring, /jumpFrom: this\.blockPanelFootnoteJumpFrom/)
  assert.match(wiring, /isFootnoteRef: this\.blockPanelAnchor\.tapType === 'footnoteRef'/)
  assert.match(wiring, /this\.updateBlockPanelFootnoteBodyDraft\(value\)/)
  assert.match(wiring, /void this\.saveBlockPanelFootnote\(\)/)
  assert.match(wiring, /void this\.jumpBlockPanelFootnote\(\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelFootnote(?:Ready|Editable|Body|Message|Saving|JumpFrom|HasDefinition)\s*=/)
})

test('105.2 正文草稿即时上抛；应用读取父组件当前草稿再走原写回链', () => {
  const update = method(parent, '  private updateBlockPanelFootnoteBodyDraft(')
  assert.match(update, /this\.blockPanelFootnoteBody = value;/)
  const save = method(parent, '  private async saveBlockPanelFootnote(')
  assert.match(save, /this\.blockPanelFootnoteBody/)
  assert.match(save, /editor\.replaceBlockSource\(/)
  assert.doesNotMatch(child, /this\.body\s*=/)
  assert.match(child, /\.onChange\(\(value: string\): void => \{\s*if \(!this\.saving\) \{\s*this\.onBodyDraftChange\(value\);/)
  assert.match(child, /\.enabled\(!this\.saving\)/)
})

test('105.3 脚注 UI 只存在一份，条件 / 文案 / 按钮不变', () => {
  assert.equal(count(child, 'TextArea({ text: this.body })'), 1)
  assert.match(child, /\n          Text\('脚注正文'\)/)
  assert.equal(count(child, "Button('应用')"), 1)
  assert.match(child, /if \(!this\.ready\) \{\s*Text\(this\.message\)/)
  assert.match(child, /if \(this\.editable\) \{\s*Text\('脚注正文'\)/)
  assert.match(child, /if \(this\.jumpFrom >= 0\) \{\s*Button\(this\.isFootnoteRef \? '跳到定义处' : '跳回引用处'\)/)
  assert.match(child, /\.height\(Size\.touch \* 4\)/)
  assert.match(child, /\.fontFamily\('monospace'\)/)
  assert.ok(child.includes(".accessibilityText('脚注正文')"))
  for (const copy of ['脚注正文', '应用', '跳到定义处', '跳回引用处']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
})

test('105.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ FontSize, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s2', 'Space.s3', 'Size.touch', 'FontSize.body2', 'FontSize.caption']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
