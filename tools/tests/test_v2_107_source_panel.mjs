import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelSourcePanel.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelSourcePanel({'),
  parent.indexOf('\n      })', parent.indexOf('BlockPanelSourcePanel({')) + 10)

test('107.1 源码抽屉是有界纯视图：4 个 @Prop、5 个回调、0 个 @State', () => {
  assert.match(child, /export struct BlockPanelSourcePanel\s*\{/)
  for (const name of ['blockType', 'description', 'draft', 'maxHeight']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 4)
  assert.equal(count(child, '@State'), 0)
  assert.equal(count(child, '@Watch'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/)
  for (const callback of ['onDraftChange', 'onEditorKey', 'onCancel', 'onSave', 'onPanelKey']) {
    assert.match(child, new RegExp(`^  ${callback}: \\(`, 'm'), `缺回调 ${callback}`)
  }
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|MarkdownComplexBlockEdit/)
  assert.doesNotMatch(child, /saveBlockSourceDrawer|cancelBlockSourceDrawer|onBlockSourceEditorKey|onBlockPropertyPanelKey/)
  assert.doesNotMatch(child, /private async |private save|private delete/)
  assert.equal(count(child, 'this.onDraftChange(value);'), 1)
  assert.equal(count(child, 'this.onEditorKey(event);'), 1)
  assert.equal(count(child, 'this.onCancel();'), 1)
  assert.equal(count(child, 'this.onSave();'), 1)
  assert.equal(count(child, 'this.onPanelKey(event);'), 1)
})

test('107.2 父组件保留源码编辑状态真源与打开 / 取消 / 保存链，移除旧 UI 树', () => {
  assert.match(parent, /import \{ BlockPanelSourcePanel \} from '\.\/BlockPanelSourcePanel';/)
  assert.equal(count(parent, 'BlockPanelSourcePanel({'), 1)
  assert.doesNotMatch(parent, /TextArea\(\{ text: this\.blockSourceDraft \}\)/)
  assert.doesNotMatch(parent, /Button\('取消'\)\s*\n\s*\.onClick\(\(\): void => \{ this\.cancelBlockSourceDrawer\(\); \}\)/)
  assert.doesNotMatch(parent, /Button\('保存'\)\s*\n\s*\.onClick\(\(\): void => \{ void this\.saveBlockSourceDrawer\(\); \}\)/)
  for (const state of ['blockSourceEditing', 'blockSourceDraft', 'blockSourceBlockType']) {
    assert.match(parent, new RegExp(state), `缺父状态 ${state}`)
  }
  for (const field of ['blockSourceSnapshot', 'blockSourceFrom', 'blockSourceTo',
    'blockSourceDocumentRevision', 'blockSourceOpenRequestId']) {
    assert.match(parent, new RegExp(`private ${field}`), `缺父字段 ${field}`)
  }
  assert.match(parent, /private async openBlockSourceDrawer\(/)
  assert.match(parent, /private cancelBlockSourceDrawer\(/)
  assert.match(parent, /private async saveBlockSourceDrawer\(/)
  assert.match(parent, /private onBlockSourceEditorKey\(/)
})

test('107.2 父组件下传当前值，草稿 / 键盘 / 取消 / 保存 / 外层按键全部回调原方法', () => {
  assert.match(wiring, /blockType: this\.blockSourceBlockType/)
  assert.match(wiring, /description: this\.blockSourceDescription\(\)/)
  assert.match(wiring, /draft: this\.blockSourceDraft/)
  assert.match(wiring, /maxHeight: this\.blockPanelMaxHeight/)
  assert.match(wiring, /this\.updateBlockSourceDraft\(value\)/)
  assert.match(wiring, /return this\.onBlockSourceEditorKey\(event\);/)
  assert.match(wiring, /this\.cancelBlockSourceDrawer\(\)/)
  assert.match(wiring, /void this\.saveBlockSourceDrawer\(\)/)
  assert.match(wiring, /this\.onBlockPropertyPanelKey\(event\)/)
  assert.doesNotMatch(wiring, /this\.blockSource(?:Draft|BlockType|Editing)\s*=/)
})

test('107.2 草稿即时上抛；保存仍由父组件读取当前草稿走原守卫链', () => {
  const update = method(parent, '  private updateBlockSourceDraft(')
  assert.match(update, /this\.blockSourceDraft = value;/)
  const save = method(parent, '  private async saveBlockSourceDrawer(')
  assert.match(save, /this\.blockSourceSnapshot/)
  assert.match(save, /this\.blockSourceDraft/)
  assert.match(save, /this\.blockSourceDocumentRevision/)
  assert.match(save, /replaceBlockSource\(/)
  assert.doesNotMatch(child, /this\.draft\s*=/)
  assert.match(child, /\.onChange\(\(value: string\): void => \{ this\.onDraftChange\(value\); \}\)/)
  assert.match(child, /\.onKeyEvent\(\(event: KeyEvent\): boolean => \{ return this\.onEditorKey\(event\); \}\)/)
})

test('107.3 源码抽屉 UI / 键事件 / 约束只存在一份', () => {
  assert.equal(count(child, 'TextArea({ text: this.draft })'), 1)
  assert.equal(count(child, "Button('取消')"), 1)
  assert.equal(count(child, "Button('保存')"), 1)
  assert.match(child, /Text\(this\.blockType\)/)
  assert.match(child, /Text\(this\.description\)/)
  assert.match(child, /\.constraintSize\(\{ maxHeight: this\.maxHeight \}\)/)
  assert.match(child, /\.constraintSize\(\{ minHeight: Size\.touch \* 4 \}\)/)
  assert.match(child, /\.layoutWeight\(1\)/)
  assert.match(child, /\.fontFamily\('monospace'\)/)
  assert.match(child, /\.accessibilityText\('块源码'\)/)
  assert.match(child, /\.onKeyEvent\(\(event: KeyEvent\): void => \{ this\.onPanelKey\(event\); \}\)/)
  for (const copy of ['取消', '保存']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
})

test('107.3 子组件只引用设计 token，零散写数值或硬编码颜色', () => {
  assert.match(child, /import \{ FontSize, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s2', 'Space.s3', 'Size.touch', 'FontSize.body2', 'FontSize.body3']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
})
