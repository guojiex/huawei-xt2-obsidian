import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelLinkPanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelLinkPanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelLinkPanel({')) + 18)

test('100.1 链接面板是有界纯视图：7 个 @Prop、4 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelLinkPanel\s*\{/)
  for (const name of ['actionLabel', 'ready', 'hasParts', 'linkLabel', 'linkDestination',
    'destinationPreview', 'message']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 7)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onDraftChange', 'onCommitField', 'onAction', 'onUnlink']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownInlineParser/)
  assert.doesNotMatch(child, /saveBlockPanelLinkField|replaceBlockPanelInlineSource|unlinkBlockPanelLink|performBlockPanelAction/)
  assert.doesNotMatch(child, /private async |private save|private delete|private open/)
  assert.equal(count(child, 'this.onDraftChange(field, nextValue);'), 1)
  assert.equal(count(child, 'this.onCommitField(field);'), 1)
  assert.equal(count(child, 'this.onAction();'), 1)
  assert.equal(count(child, 'this.onUnlink();'), 1)
})

test('100.2 父组件只保留链接状态真源与写回链，移除旧 UI 与展示 Builder', () => {
  assert.match(parent, /import \{ BlockPanelLinkPanel \} from '\.\/BlockPanelLinkPanel';/)
  assert.equal(count(parent, 'BlockPanelLinkPanel({'), 1)
  assert.doesNotMatch(parent, /\bBlockPanelLinkField\s*\(/)
  assert.doesNotMatch(parent, /TextInput\(\{ text: (?:this\.)?blockPanelLink/)
  assert.doesNotMatch(parent, /Text\('取消链接'\)/)
  for (const state of ['Ready', 'Label', 'Destination', 'Parts', 'Message']) {
    assert.match(parent, new RegExp(`@State blockPanelLink${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelLinkRaw: string = '';/)
  assert.match(parent, /private async saveBlockPanelLinkField\(/)
  assert.match(parent, /private async unlinkBlockPanelLink\(/)
  assert.match(parent, /private async loadBlockPanelLink\(/)
  assert.match(parent, /private async performBlockPanelAction\(/)
})

test('100.2 父组件下传当前值，草稿 / 提交 / 动作 / 取消链接全部回调原方法', () => {
  assert.match(wiring, /actionLabel: this\.blockPanelActionLabel\(\)/)
  assert.match(wiring, /ready: this\.blockPanelLinkReady/)
  assert.match(wiring, /hasParts: this\.blockPanelLinkParts !== null/)
  assert.match(wiring, /linkLabel: this\.blockPanelLinkLabel/)
  assert.match(wiring, /linkDestination: this\.blockPanelLinkDestination/)
  assert.match(wiring, /destinationPreview: this\.blockPanelLinkParts !== null\s*\? this\.blockPanelLinkParts\.destination : ''/)
  assert.match(wiring, /message: this\.blockPanelLinkMessage/)
  assert.match(wiring, /this\.updateBlockPanelLinkDraft\(field, value\)/)
  assert.match(wiring, /void this\.saveBlockPanelLinkField\(field\)/)
  assert.match(wiring, /void this\.performBlockPanelAction\(\)/)
  assert.match(wiring, /void this\.unlinkBlockPanelLink\(\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelLink(?:Label|Destination|Ready|Parts|Message)\s*=/)
})

test('100.2 草稿即时上抛；保存读取父组件当前草稿再走原写回链', () => {
  const update = method(parent, '  private updateBlockPanelLinkDraft(')
  assert.match(update, /if \(field === 'label'\) \{\s*this\.blockPanelLinkLabel = value;/)
  assert.match(update, /else \{\s*this\.blockPanelLinkDestination = value;/)
  const save = method(parent, '  private async saveBlockPanelLinkField(')
  assert.match(save, /const label: string = this\.blockPanelLinkLabel\.trim\(\)\.length > 0/)
  assert.match(save, /this\.blockPanelLinkDestination\)/)
  assert.match(save, /this\.replaceBlockPanelInlineSource\(this\.blockPanelLinkRaw, replacement/)
  assert.doesNotMatch(child, /this\.linkLabel\s*=|this\.linkDestination\s*=/)
})

test('100.3 链接 UI 只存在一份，动作行、预览、字段、提示与消息状态不变', () => {
  assert.equal(count(child, 'TextInput({ text: value, placeholder: placeholder })'), 1)
  assert.equal(count(child, "Button('保存')"), 1)
  assert.equal(count(child, 'this.LinkField('), 2)
  assert.match(child, /this\.LinkField\('显示文字', 'label', this\.linkLabel, '链接上显示的文字'\)/)
  assert.match(child, /this\.LinkField\('地址', 'destination', this\.linkDestination, '链接地址'\)/)
  assert.match(child, /Text\(this\.actionLabel\)\s*\n\s*\.fontSize\(FontSize\.body2\)/)
  assert.match(child, /if \(this\.hasParts\) \{\s*Text\(this\.destinationPreview\)/)
  assert.match(child, /if \(this\.ready && this\.hasParts\) \{\s*this\.LinkField\('显示文字'/)
  assert.match(child, /} else \{\s*Text\(this\.message\)/)
  assert.match(child, /\.constraintSize\(\{ minHeight: Size\.touch \}\)/)
  assert.match(child, /\.maxLines\(2\)\s*\.textOverflow\(\{ overflow: TextOverflow\.Ellipsis \}\)/)
  for (const copy of ['显示文字', '链接上显示的文字', '地址', '链接地址', '保存',
    '不自动补全协议', '取消链接']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
  for (const a11y of ['取消链接，保留显示文字']) {
    assert.ok(child.includes(`.accessibilityText('${a11y}')`))
  }
})

test('100.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s1', 'Space.s2', 'Space.s3', 'Size.touch', 'Size.buttonH',
    'FontSize.body2', 'FontSize.caption', 'Radius.control']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
