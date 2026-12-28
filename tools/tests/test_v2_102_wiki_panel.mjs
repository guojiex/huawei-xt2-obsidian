import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelWikiPanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelWikiPanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelWikiPanel({')) + 18)

test('102.1 双链面板是有界纯视图：8 个 @Prop、5 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelWikiPanel\s*\{/)
  for (const name of ['actionLabel', 'ready', 'message', 'files', 'resolutionStatus',
    'resolutionPath', 'target', 'alias']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 8)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onTargetSelect', 'onAliasDraftChange', 'onAliasCommit',
    'onAction', 'onUnlink']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|WikiLinkService/)
  assert.doesNotMatch(child, /saveBlockPanelWikiField|replaceBlockPanelInlineSource|unlinkBlockPanelWiki|performBlockPanelAction/)
  assert.doesNotMatch(child, /private async |private save|private delete|private open/)
  assert.equal(count(child, 'this.onTargetSelect(value);'), 1)
  assert.equal(count(child, 'this.onAliasDraftChange(nextValue);'), 1)
  assert.equal(count(child, 'this.onAliasCommit();'), 1)
  assert.equal(count(child, 'this.onAction();'), 1)
  assert.equal(count(child, 'this.onUnlink();'), 1)
})

test('102.2 父组件只保留双链状态真源与写回链，移除旧 UI 与别名 Builder', () => {
  assert.match(parent, /import \{ BlockPanelWikiPanel \} from '\.\/BlockPanelWikiPanel';/)
  assert.equal(count(parent, 'BlockPanelWikiPanel({'), 1)
  assert.doesNotMatch(parent, /\bBlockPanelWikiAliasField\s*\(/)
  assert.doesNotMatch(parent, /TextInput\(\{ text: this\.blockPanelWikiAlias/)
  assert.doesNotMatch(parent, /Text\('重新选择目标'\)/)
  assert.doesNotMatch(parent, /Text\('移除双链'\)/)
  for (const state of ['Ready', 'Target', 'Alias', 'Message', 'Files', 'ResolutionStatus',
    'ResolutionPath']) {
    assert.match(parent, new RegExp(`@State blockPanelWiki${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelWikiRaw: string = '';/)
  assert.match(parent, /private async loadBlockPanelWikiLink\(/)
  assert.match(parent, /private async saveBlockPanelWikiField\(/)
  assert.match(parent, /private async unlinkBlockPanelWiki\(/)
  assert.match(parent, /private openBlockPanelWikiTarget\(/)
  assert.match(parent, /private async performBlockPanelAction\(/)
})

test('102.2 父组件下传当前值，目标 / 别名 / 动作 / 移除全部回调原方法', () => {
  assert.match(wiring, /actionLabel: this\.blockPanelActionLabel\(\)/)
  assert.match(wiring, /ready: this\.blockPanelWikiReady/)
  assert.match(wiring, /message: this\.blockPanelWikiMessage/)
  assert.match(wiring, /files: this\.blockPanelWikiFiles/)
  assert.match(wiring, /resolutionStatus: this\.blockPanelWikiResolutionStatus/)
  assert.match(wiring, /resolutionPath: this\.blockPanelWikiResolutionPath/)
  assert.match(wiring, /target: this\.blockPanelWikiTarget/)
  assert.match(wiring, /alias: this\.blockPanelWikiAlias/)
  assert.match(wiring, /void this\.saveBlockPanelWikiField\('target', value\)/)
  assert.match(wiring, /this\.updateBlockPanelWikiAliasDraft\(value\)/)
  assert.match(wiring, /void this\.saveBlockPanelWikiField\('alias', this\.blockPanelWikiAlias\)/)
  assert.match(wiring, /void this\.performBlockPanelAction\(\)/)
  assert.match(wiring, /void this\.unlinkBlockPanelWiki\(\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelWiki(?:Ready|Target|Alias|Message|Files|ResolutionStatus|ResolutionPath)\s*=/)
})

test('102.2 别名草稿即时上抛；保存读取父组件当前草稿再走原写回链', () => {
  const update = method(parent, '  private updateBlockPanelWikiAliasDraft(')
  assert.match(update, /this\.blockPanelWikiAlias = value;/)
  const save = method(parent, '  private async saveBlockPanelWikiField(')
  assert.match(save, /let alias: string = this\.blockPanelWikiAlias;/)
  assert.match(save, /this\.replaceBlockPanelInlineSource\(this\.blockPanelWikiRaw, replacement/)
  assert.doesNotMatch(child, /this\.alias\s*=/)
  assert.match(child, /\.onChange\(\(nextValue: string\): void => \{\s*this\.onAliasDraftChange\(nextValue\);/)
  assert.match(child, /\.onClick\(\(\): void => \{ this\.onAliasCommit\(\); \}\)/)
})

test('102.3 双链 UI 只存在一份，动作行、选择器、别名与消息条件不变', () => {
  assert.equal(count(child, 'TextInput({ text: this.alias, placeholder: \'留空则显示笔记名\' })'), 1)
  assert.equal(count(child, "Button('保存')"), 1)
  assert.equal(count(child, 'this.AliasField()'), 1)
  assert.match(child, /if \(this\.actionLabel\.length > 0\) \{\s*Row\(\) \{\s*Text\(this\.actionLabel\)/)
  assert.match(child, /if \(this\.ready\) \{\s*if \(this\.message\.length > 0\) \{\s*Text\(this\.message\)/)
  assert.match(child, /if \(this\.files\.length > 0\) \{\s*Select\(BlockPanelText\.wikiSelectOptions\(this\.files\)\)/)
  assert.match(child, /\.selected\(BlockPanelText\.wikiSelectedIndex\(this\.resolutionStatus,/)
  assert.match(child, /\.value\(BlockPanelText\.wikiSelectValue\(this\.ready, this\.resolutionStatus,/)
  assert.match(child, /} else \{\s*Text\(BlockPanelText\.wikiSelectValue\(this\.ready, this\.resolutionStatus,/)
  assert.match(child, /} else \{\s*Text\(this\.message\)\s*\n\s*\.fontSize\(FontSize\.caption\)/)
  for (const copy of ['重新选择目标', '显示文字', '留空则显示笔记名', '保存', '移除双链']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
  assert.ok(child.includes(".accessibilityText('移除双链，保留显示文字')"))
  assert.match(child, /\.accessibilityText\(this\.actionLabel\)/)
})

test('102.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ BlockPanelText \} from '\.\.\/model\/BlockPanelText';/)
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s1', 'Space.s2', 'Space.s3', 'Size.touch', 'Size.buttonH',
    'FontSize.body2', 'FontSize.caption', 'Radius.control']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
