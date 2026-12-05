import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.23 栏内图片视图接入「提取文字」：
// 23.1 字节入口 OCR：CoreVisionService.recognizeImageTextFromBytes（readBytes 字节，
//      外部授权库无绝对路径同路，硬约束 14），与路径版共用 OCR_QUEUE 与识别管线。
// 23.2 顶栏提取文字入口（识别中防重入）+ 底部识别结果面板（空结果「未识别到文字」占位）；
//      换图重解码（v2.21 缺陷修复：@Watch('onRelPathChange') → decodeImage）。
// 23.3 复制进系统剪贴板（MIMETYPE_TEXT_PLAIN），成功 / 失败 toast。
// 需求 §4：无笔记上下文——「插入笔记」「增强清晰度」不进本视图；v2.15 桥接链路零改动；
// 识别文本 / 路径不进日志与埋点（硬约束 16）。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (...parts) => fs.readFileSync(path.join(repoRoot, ...parts), 'utf8')
const service = read('entry', 'src', 'main', 'ets', 'model', 'CoreVisionService.ets')
const paneView = read('entry', 'src', 'main', 'ets', 'components', 'VaultImagePaneView.ets')
const index = read('entry', 'src', 'main', 'ets', 'pages', 'Index.ets')
const prototype = read('docs', 'prototype', 'v2', 'index.html')
const requirements = read('docs', 'releases', 'v2.23', '需求文档.md')

test('v2.23 23.1: CoreVisionService 字节入口 OCR（与路径版共队列共管线）', () => {
  assert.match(
    service,
    /static async recognizeImageText\(absolutePath: string\): Promise<string> \{[\s\S]{0,200}image\.createImageSource\(absolutePath\)/,
    '路径版 recognizeImageText 保留（v2.15 桥接链路依赖）')
  assert.match(
    service,
    /static async recognizeImageTextFromBytes\(buffer: ArrayBuffer\): Promise<string> \{[\s\S]{0,200}image\.createImageSource\(buffer\)/,
    '字节入口 recognizeImageTextFromBytes 必须存在')
  const queueRuns = [...service.matchAll(/OCR_QUEUE\.run\(async \(\): Promise<string> =>/g)]
  assert.equal(queueRuns.length, 2, '路径版与字节版都必须走 OCR_QUEUE（Kit 不并发，AQ4）')
  assert.match(
    service,
    /private static async recognizeTextFromSource\(source: image\.ImageSource\): Promise<string>/,
    '共用识别管线 recognizeTextFromSource')
  const pipeline = service.match(/recognizeTextFromSource\(source: image\.ImageSource\): Promise<string> \{[\s\S]{0,900}\n  \}/)
  assert.ok(pipeline, '管线函数体可定位')
  assert.match(pipeline[0], /isOcrEligible\(/, '管线保留尺寸门槛')
  assert.match(pipeline[0], /PixelMapFormat\.RGBA_8888/, '管线保留 RGBA_8888 解码')
  assert.match(pipeline[0], /textRecognition\.init\(\)/, '管线保留 init')
  assert.match(pipeline[0], /recognizeText\(visionInfo\)/, '管线保留 recognizeText')
  assert.match(pipeline[0], /textRecognition\.release\(\)/, '管线保留 release')
  assert.match(pipeline[0], /assembleOcrText\(/, '管线保留文本拼装')
})

test('v2.23 23.2: 图片视图提取文字入口（防重入 + 失败通用文案）', () => {
  assert.match(paneView, /Text\('提取文字'\)/, '顶栏提取文字按钮')
  assert.match(paneView, /@State private ocrRunning: boolean = false;/, 'ocrRunning 状态')
  assert.match(
    paneView,
    /private async runOcr\(\): Promise<void> \{\s*\n\s*if \(this\.ocrRunning \|\| this\.pixelMap === null\) \{\s*\n\s*return;\s*\n\s*\}/,
    '识别中 / 图片未解码防重入守卫')
  assert.match(paneView, /CoreVisionService\.recognizeImageTextFromBytes\(buffer\)/, '走字节入口')
  assert.match(
    paneView,
    /private async runOcr\(\)[\s\S]{0,600}access\.readBytes\(this\.relPath\)/,
    '字节统一 readBytes（沙箱 / 外部同路，硬约束 14）')
  assert.ok(!paneView.includes('absolutePathFor'), '外部库不走绝对路径解析')
  assert.ok(!paneView.includes('vaultAbsolutePathFor'), '不借 Index 的绝对路径链路')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '识别失败，请重试' \}\)/, '失败通用文案')
  // 隐私红线：识别文本不进日志（hilog 只记阶段与错误码，硬约束 16）。
  assert.ok(!/hilog\.[a-z]+\([^)]*ocrText/.test(paneView), '识别文本禁止进 hilog')
  assert.ok(!/hilog\.[a-z]+\([^)]*relPath/.test(paneView), '路径禁止进 hilog')
})

test('v2.23 23.2: 识别结果面板（识别结果 / 空结果占位 / 复制按钮 / 关闭）', () => {
  assert.match(paneView, /Text\('识别结果'\)/, '面板标题')
  assert.match(paneView, /Text\('未识别到文字'\)/, '空结果占位')
  assert.match(paneView, /Button\('复制'\)/, '复制按钮')
  assert.match(paneView, /\.enabled\(this\.ocrText\.length > 0\)/, '空结果复制禁用')
  assert.match(paneView, /constraintSize\(\{ maxHeight: '30%' \}\)/, '结果区限高内部滚动')
  assert.match(paneView, /this\.ocrPanelOpen = false;[^}]*accessibilityText\('关闭图片'\)|accessibilityText\('关闭识别结果'\)/, '面板可关')
  // decodeImage 重置识别态（换图 / 重试即清）。
  assert.match(
    paneView,
    /private decodeImage\(\): void \{[\s\S]{0,300}this\.ocrRunning = false;\s*\n\s*this\.ocrText = '';\s*\n\s*this\.ocrPanelOpen = false;/,
    'decodeImage 重置识别结果与面板')
})

test('v2.23 换图重解码（v2.21 缺陷修复：@Watch 换图即整程重载）', () => {
  assert.match(
    paneView,
    /@Prop @Watch\('onRelPathChange'\) relPath: string = '';/,
    'relPath 带 @Watch')
  assert.match(
    paneView,
    /onRelPathChange\(\): void \{\s*\n\s*this\.decodeImage\(\);\s*\n\s*\}/,
    '@Watch 回调换图重解码')
})

test('v2.23 23.3: 复制进系统剪贴板', () => {
  assert.match(paneView, /private async copyOcrText\(\): Promise<void> \{/, '复制方法')
  assert.match(
    paneView,
    /pasteboard\.createData\(pasteboard\.MIMETYPE_TEXT_PLAIN, this\.ocrText\)/,
    'MIMETYPE_TEXT_PLAIN 写入')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '已复制识别文字' \}\)/, '成功 toast')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '复制识别文字失败，请重试' \}\)/, '失败 toast')
})

test('v2.23 §4: 无笔记上下文——笔记耦合动作不进本视图，v2.15 链路零改动', () => {
  assert.ok(!/Text\('插入笔记'\)/.test(paneView), '本视图无「插入笔记」按钮')
  assert.ok(!/Text\('增强清晰度'\)/.test(paneView), '本视图无「增强清晰度」按钮')
  assert.ok(!paneView.includes('enhanceImage('), '本视图不调超分')
  assert.ok(!paneView.includes('recognizeImageText('), '不误用路径版（外部库无路径）')
  // v2.15 桥接链路零改动：Index 仍走路径版 + 保存管线。
  assert.match(index, /const text: string = await CoreVisionService\.recognizeImageText\(absPath\);/, 'v2.15 桥接仍走路径版')
  assert.match(index, /private async handleImageOcrRequest\(pane: string, requestId: number, relPath: string\)/, 'v2.15 OCR 请求处理保留')
})

test('v2.23: 原型最小同步（pane-image 提取文字入口 + 演示结果面板）', () => {
  assert.match(prototype, /\.pane-image-ocr\{flex:none;border-top:var\(--stroke\) solid var\(--line\)/, '结果面板容器规则')
  assert.match(prototype, /\.pane-image-head>button\.text\{background:none;border:0;color:var\(--blue\)/, '顶栏文字按钮规则')
  assert.match(prototype, /data-image-ocr aria-label="提取文字"/, '顶栏提取文字入口')
  assert.match(prototype, /<pre data-pane-ocr-text tabindex="0" aria-label="识别出的文字"><\/pre>/, '结果文本区')
  assert.match(prototype, /paneOcr\.classList\.remove\('hidden'\)/, '提取后展开结果面板')
  assert.match(prototype, /data-pane-ocr-copy>复制文字</, '复制按钮')
  assert.match(prototype, /paneOcr\.querySelector\('\[data-pane-ocr-copy\]'\)\.onclick=[\s\S]{0,200}toast\('已复制识别文字',false\)/, '复制 toast 与 v2.15 同文案')
})

test('v2.23: 版本需求文档在库（先文档后落码）', () => {
  assert.match(requirements, /# v2\.23 需求文档 —— 栏内图片视图接入「提取文字」/, '文档标题')
  assert.match(requirements, /### 23\.1 字节入口 OCR/, '23.1 章节')
  assert.match(requirements, /### 23\.2 图片视图工具入口/, '23.2 章节')
  assert.match(requirements, /### 23\.3 复制/, '23.3 章节')
  assert.match(requirements, /「插入笔记」/, '明确不做：插入笔记')
  assert.match(requirements, /「增强清晰度」/, '明确不做：增强清晰度')
})
