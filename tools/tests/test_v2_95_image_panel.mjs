import test from 'node:test'
import assert from 'node:assert/strict'
import { readSourceFile } from './lib/source.mjs'

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url))
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelImagePanel.ets', import.meta.url))
const index = readSourceFile(new URL(
  '../../entry/src/main/ets/pages/Index.ets', import.meta.url))

function count(source, text) {
  return source.split(text).length - 1
}

function method(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start >= 0, `找不到方法：${signature}`)
  return source.slice(start, source.indexOf('\n  }', start) + 4)
}

const wiring = parent.slice(parent.indexOf('BlockPanelImagePanel({'),
  parent.indexOf('\n              })', parent.indexOf('BlockPanelImagePanel({')) + 18)

test('95.1 图片面板是有界纯视图：8 个 @Prop、0 个 @State、无存储或业务依赖', () => {
  assert.match(child, /export struct BlockPanelImagePanel\s*\{/)
  for (const name of ['actionLabel', 'ready', 'alt', 'destination', 'imageWidth', 'message', 'remote', 'pickerBusy']) {
    assert.match(child, new RegExp(`^  @Prop ${name}(?::|\\s*=)`, 'm'), `缺 @Prop ${name}`)
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 8)
  assert.equal(count(child, '@State'), 0)
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b|@Watch\b/)
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|\bNoteImageService\b/)
  assert.doesNotMatch(child, /saveBlockPanelImageField|replaceBlockPanelInlineSource|replaceBlockSource/)
  assert.doesNotMatch(child, /private async |private save|private delete|private pick/)
  assert.equal(count(child, 'this.onDraftChange(field, nextValue);'), 1)
  assert.equal(count(child, 'this.onCommitField(field);'), 1)
  assert.equal(count(child, 'this.onSelectWidth(BlockPanelText.imageWidthForIndex(index));'), 1)
})

test('95.1/95.2 父组件只保留图片属性真源与写回链，移除旧 UI 和展示包装', () => {
  assert.match(parent, /import \{ BlockPanelImagePanel \} from '\.\/BlockPanelImagePanel';/)
  assert.equal(count(parent, 'BlockPanelImagePanel({'), 1)
  assert.doesNotMatch(parent, /\bBlockPanelImageField\s*\(/)
  assert.doesNotMatch(parent, /private blockPanelImageWidth(?:Options|Index|Value|ForIndex)\(/)
  assert.doesNotMatch(parent, /TextInput\(\{ text: this\.blockPanelImage(?:Alt|Destination)/)
  assert.doesNotMatch(parent, /Select\(this\.blockPanelImageWidthOptions\(\)\)/)
  for (const state of ['Alt', 'Destination', 'Width', 'Message', 'Ready']) {
    assert.match(parent, new RegExp(`@State blockPanelImage${state}\\b`), `缺父状态 ${state}`)
  }
  assert.match(parent, /private blockPanelImageParts: MarkdownImageParts \| null = null;/)
  assert.match(parent, /private blockPanelImageRemote\(\): boolean \{\s*return BlockPanelText\.imageRemote\(this\.blockPanelImageParts\);/)
  assert.match(parent, /private async saveBlockPanelImageField\(/)
  assert.match(parent, /private async deleteBlockPanelImage\(/)
})

test('95.1 父组件下传当前值，替换、删除和查看只上抛无参事件', () => {
  assert.match(wiring, /actionLabel: this\.blockPanelActionLabel\(\)/)
  assert.match(wiring, /ready: this\.blockPanelImageReady && this\.blockPanelImageParts !== null/)
  assert.match(wiring, /alt: this\.blockPanelImageAlt/)
  assert.match(wiring, /destination: this\.blockPanelImageDestination/)
  assert.match(wiring, /imageWidth: this\.blockPanelImageWidth/)
  assert.match(wiring, /message: this\.blockPanelImageMessage/)
  assert.match(wiring, /remote: this\.blockPanelImageRemote\(\)/)
  assert.match(wiring, /pickerBusy: this\.isImagePickerBusy\(this\.blockPanelPane\)/)
  assert.match(wiring, /void this\.performBlockPanelAction\(\)/)
  assert.match(wiring, /void this\.pickImageForCurrentNote\(this\.blockPanelPane, true\)/)
  assert.match(wiring, /void this\.deleteBlockPanelImage\(\)/)
  assert.doesNotMatch(wiring, /this\.blockPanelImage(?:Alt|Destination|Width|Message|Ready|Parts)\s*=/)
  assert.match(wiring, /onDraftChange: \(field: string, value: string\): void => \{\s*this\.updateBlockPanelImageDraft\(field, value\);/)
  assert.match(wiring, /onCommitField: \(field: string\): void => \{\s*void this\.saveCurrentBlockPanelImageField\(field\);/)
  assert.match(wiring, /onSelectWidth: \(width: string\): void => \{\s*void this\.saveBlockPanelImageField\('width', width\);/)
})

test('95.2 草稿即时上抛；失焦和点保存都读取父组件当前草稿再写回', () => {
  const update = method(parent, '  private updateBlockPanelImageDraft(')
  assert.match(update, /if \(field === 'alt'\) \{\s*this\.blockPanelImageAlt = value;/)
  assert.match(update, /else if \(field === 'destination'\) \{\s*this\.blockPanelImageDestination = value;/)
  const commit = method(parent, '  private async saveCurrentBlockPanelImageField(')
  assert.match(commit, /if \(field !== 'alt' && field !== 'destination'\) \{\s*return;/)
  assert.match(commit, /const nextValue: string = field === 'alt'\s*\? this\.blockPanelImageAlt : this\.blockPanelImageDestination;/)
  assert.match(commit, /await this\.saveBlockPanelImageField\(field, nextValue\);/)
  assert.doesNotMatch(child, /this\.alt\s*=|this\.destination\s*=|this\.imageWidth\s*=/)
  assert.match(child, /\.onChange\(\(nextValue: string\): void => \{\s*this\.onDraftChange\(field, nextValue\);/)
  assert.match(child, /\.onClick\(\(\): void => \{ this\.onCommitField\(field\); \}\)/)
  assert.match(child, /\.onSelect\(\(index: number, _value: string\): void => \{\s*this\.onSelectWidth\(BlockPanelText\.imageWidthForIndex\(index\)\);/)
  assert.match(parent, /private async saveBlockPanelImageField\([\s\S]*?this\.replaceBlockPanelInlineSource\(/)
})

test('95.3/95.4 图片控件只存在一份，外链、宽度、替换、删除和空态文案行为不改', () => {
  assert.equal(count(child, 'TextInput({ text: value, placeholder: placeholder })'), 1)
  assert.equal(count(child, "Button('保存')"), 1)
  assert.equal(count(child, 'this.ImageField('), 2)
  assert.match(child, /this\.ImageField\('alt', '替代文字', this\.alt, '描述图片内容'\)/)
  assert.match(child, /if \(this\.remote\) \{\s*this\.ImageField\('destination', '图片地址', this\.destination, 'https:\/\/…'\)/)
  assert.match(child, /if \(!this\.remote\) \{\s*Row\(\) \{\s*Text\('替换图片'\)/)
  assert.match(child, /\.enabled\(!this\.pickerBusy\)/)
  assert.match(child, /if \(this\.actionLabel\.length > 0\)/)
  assert.match(child, /\.onClick\(\(\): void => \{ this\.onView\(\); \}\)/)
  assert.match(child, /\.onClick\(\(\): void => \{ this\.onReplace\(\); \}\)/)
  assert.match(child, /\.onClick\(\(\): void => \{ this\.onDelete\(\); \}\)/)
  assert.match(child, /Select\(BlockPanelText\.imageWidthOptions\(\)\)\s*\.selected\(BlockPanelText\.imageWidthIndex\(this\.imageWidth\)\)\s*\.value\(BlockPanelText\.imageWidthValue\(this\.imageWidth\)\)/)
  assert.match(child, /} else \{\s*Text\(this\.message\)/)
  for (const copy of ['查看大图', '替代文字', '图片地址', '外链图片只修改地址，不下载或转为本地附件',
    '显示宽度', '当前宽度 ', '按 Markdown 写作 ![替代文字|宽度](路径)', '替换图片', '从图库选择',
    '删除图片', '仅移除引用', '描述图片内容', 'https://…', '保存']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`)
  }
  for (const a11y of ['查看大图', '替换图片，从图库选择', '删除图片引用，保留附件文件']) {
    assert.match(child, new RegExp(`\\.accessibilityText\\('${a11y}'\\)`))
  }
})

test('95.3 子组件只引用设计 token，不再散写原样式数值', () => {
  assert.match(child, /import \{ FontSize, Radius, Size, Space \} from '\.\.\/common\/Tokens';/)
  for (const token of ['Space.s1', 'Space.s2', 'Space.s3', 'Size.touch', 'Size.buttonH',
    'FontSize.body2', 'FontSize.caption', 'Radius.control']) {
    assert.ok(child.includes(token), `缺 token ${token}`)
  }
  assert.doesNotMatch(child, /\.(?:fontSize|height|width|borderRadius|padding|backgroundColor)\(\s*\d/)
  assert.doesNotMatch(child, /#[0-9a-fA-F]{3,8}\b/)
  assert.equal(count(child, '.focusable(true)'), 3)
  assert.doesNotMatch(index, /BlockPanelImagePanel/)
})
