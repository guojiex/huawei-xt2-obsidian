import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.23 栏内图片视图图片工具箱（2026-12-05 复拍板扩范围）：
// 23.1 字节入口 OCR：CoreVisionService.recognizeImageTextFromBytes（readBytes 字节，
//      外部授权库无绝对路径同路，硬约束 14），与路径版共用 OCR_QUEUE 与识别管线。
// 23.2 工具行 + 工具卡片（2026-12-05 重设计；2026-12-06 验收反馈轮工具行对齐格式工具栏）：
//      工具行 = 格式栏停靠条同款（通栏 + 底细线 + bg_card 底 + Size.touch 图标位，
//      character_viewfinder / wand_and_stars，id 按 J-2 核实）；卡片（bg_secondary 盒 +
//      line 描边 + Radius.control）、主操作 brand/on_brand 胶囊（.utility-actions/.primary 映射）。
// 23.3 复制进系统剪贴板（MIMETYPE_TEXT_PLAIN），成功 / 失败 toast。
// 23.4 增强清晰度（无笔记上下文收窄：预览 + 原图同目录另存新文件）：
//      enhanceImageFromBytes（共 SR_QUEUE）→ 预览 data URI → takeEnhancedBytes →
//      saveEnhancedImageNextToOriginal（原名_增强 唯一命名）→ indexImageSilently。
// 需求 §4：「插入笔记」不进本视图；v2.15 桥接链路零改动；
// 识别文本 / 路径 / 增强结果不进日志与埋点（硬约束 16）。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (...parts) => fs.readFileSync(path.join(repoRoot, ...parts), 'utf8')
const service = read('entry', 'src', 'main', 'ets', 'model', 'CoreVisionService.ets')
const paneView = read('entry', 'src', 'main', 'ets', 'components', 'VaultImagePaneView.ets')
const noteImageService = read('entry', 'src', 'main', 'ets', 'model', 'NoteImageService.ets')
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

test('v2.23 23.4: CoreVisionService 字节入口超分（与路径版共队列共管线）', () => {
  assert.match(
    service,
    /static async enhanceImage\(absolutePath: string, preferPng: boolean\): Promise<SuperResPreview> \{[\s\S]{0,200}image\.createImageSource\(absolutePath\)/,
    '路径版 enhanceImage 保留（v2.15 桥接链路依赖）')
  assert.match(
    service,
    /static async enhanceImageFromBytes\(buffer: ArrayBuffer,\s*\n\s*preferPng: boolean\): Promise<SuperResPreview> \{[\s\S]{0,200}image\.createImageSource\(buffer\)/,
    '字节入口 enhanceImageFromBytes 必须存在')
  const queueRuns = [...service.matchAll(/SR_QUEUE\.run\(async \(\): Promise<SuperResPreview> =>/g)]
  assert.equal(queueRuns.length, 2, '路径版与字节版都必须走 SR_QUEUE（Kit 不并发，AQ4）')
  const pipeline = service.match(
    /private static async enhanceFromSource\(source: image\.ImageSource,\s*\n\s*preferPng: boolean\): Promise<SuperResPreview> \{[\s\S]{0,1600}?pendingPixelMaps\.set\(pixelMapId, enhanced\)/)
  assert.ok(pipeline, '共用超分管线函数体可定位')
  assert.match(pipeline[0], /isSuperResEligible\(/, '管线保留尺寸门槛')
  assert.match(pipeline[0], /throw new VisionInputError\(VISION_INPUT_KIND_SR_SIZE, '图片尺寸超出增强范围'\)/,
    '尺寸门槛抛可分类 VisionInputError（UI 据此给确定性文案而非「请重试」）')
  assert.match(pipeline[0], /PixelMapFormat\.RGBA_8888/, '管线保留 RGBA_8888 解码')
  assert.match(pipeline[0], /ImageSRAnalyzer\.create\(\)/, '管线保留 analyzer create')
  assert.match(pipeline[0], /analyzer\.process\(request\)/, '管线保留 process')
  assert.match(pipeline[0], /analyzer\.destroy\(\)/, '管线保留 destroy')
  assert.match(pipeline[0], /encodePixelMapToDataUri\(/, '管线保留 data URI 编码')
  assert.match(pipeline[0], /pendingPixelMaps\.set\(pixelMapId, enhanced\)/, '管线保留句柄登记')
})

test('v2.23 23.4: NoteImageService 原图同目录另存（原名_增强 唯一命名，原文件不动）', () => {
  assert.match(
    noteImageService,
    /static async saveEnhancedImageNextToOriginal\(registry: VaultRegistry, vaultId: string,\s*\n\s*imageRelPath: string, bytes: Uint8Array, extension: string\): Promise<string>/,
    'saveEnhancedImageNextToOriginal 签名')
  const body = noteImageService.match(
    /saveEnhancedImageNextToOriginal\(registry: VaultRegistry, vaultId: string,[\s\S]{0,1300}?return assetPath;/)
  assert.ok(body, '保存函数体可定位')
  assert.match(body[0], /const dir: string = NoteImageService\.parentDirectory\(imageRelPath\)/,
    '落原图同目录（parentDirectory 复用）')
  assert.match(body[0], /stem \+ '_增强\.' \+ extension/, '原名_增强 基础命名')
  assert.match(body[0], /stem \+ '_增强-' \+ sequence\.toString\(\) \+ '\.' \+ extension/, '重名序号 -2/-3 递增')
  assert.match(body[0], /NoteImageService\.pathExists\(registry, vaultId, prefix \+ candidate\)/, '查重走统一路径存在性检查')
  assert.match(body[0], /writeNewBinary\(assetPath, new InMemoryImageBinarySource\(bytes\)\)/,
    '写入选用 writeNewBinary（写入校验，沙箱 / 外部同路）')
  assert.ok(!body[0].includes('attachments'), '不落 attachments 子目录（无笔记上下文，落原图旁）')
  assert.ok(!body[0].includes('markdownReference'), '不生成 Markdown 引用（无笔记上下文）')
  assert.match(noteImageService, /imageRelPath\.length === 0 \|\| bytes\.length === 0/, '空数据守卫')
})

test('v2.23 23.2: 工具行入口（防重入 + 失败通用文案 + 面板互斥）', () => {
  assert.match(paneView, /Icon\('ocr', Space\.s5/, '工具行提取文字图标按钮（character_viewfinder）')
  assert.match(paneView, /Icon\('enhance', Space\.s5/, '工具行增强清晰度图标按钮（wand_and_stars）')
  assert.match(paneView, /@State private ocrRunning: boolean = false;/, 'ocrRunning 状态')
  assert.match(paneView, /@State private srRunning: boolean = false;/, 'srRunning 状态')
  assert.match(
    paneView,
    /private async runOcr\(\): Promise<void> \{\s*\n\s*if \(this\.ocrRunning \|\| this\.pixelMap === null\) \{\s*\n\s*return;\s*\n\s*\}/,
    '识别中 / 图片未解码防重入守卫')
  assert.match(
    paneView,
    /private async runSuperRes\(\): Promise<void> \{\s*\n\s*if \(this\.srRunning \|\| this\.srSaving \|\| this\.pixelMap === null\) \{\s*\n\s*return;\s*\n\s*\}/,
    '增强中 / 保存中 / 图片未解码防重入守卫')
  assert.match(paneView, /CoreVisionService\.recognizeImageTextFromBytes\(buffer\)/, 'OCR 走字节入口')
  assert.match(paneView, /CoreVisionService\.enhanceImageFromBytes\(buffer, preferPng\)/, '超分走字节入口')
  assert.match(
    paneView,
    /private async runOcr\(\)[\s\S]{0,600}access\.readBytes\(this\.relPath\)/,
    'OCR 字节统一 readBytes（沙箱 / 外部同路，硬约束 14）')
  assert.match(
    paneView,
    /private async runSuperRes\(\)[\s\S]{0,600}access\.readBytes\(this\.relPath\)/,
    '超分字节统一 readBytes（沙箱 / 外部同路，硬约束 14）')
  assert.ok(!paneView.includes('absolutePathFor'), '外部库不走绝对路径解析')
  assert.ok(!paneView.includes('vaultAbsolutePathFor'), '不借 Index 的绝对路径链路')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '识别失败，请重试' \}\)/, 'OCR 失败通用文案')
  // 超分失败按错误类型映射文案：尺寸门槛拒绝（VisionInputError）给确定性原因，系统失败才提示重试。
  assert.match(paneView, /CoreVisionLogic\.superResFailureMessage\(error as Object\)/, '超分失败文案走错误分类映射')
  assert.match(paneView, /error instanceof VisionInputError \? error\.kind : ''/, 'hilog 记录 VisionInputError kind（错误码为空时仍可定位阶段）')
  // 工具面板互斥：开一个收另一个（增强预览保留在内存可重开）。
  assert.match(
    paneView,
    /private async runOcr\(\)[\s\S]{0,500}this\.srPanelOpen = false;/,
    '开 OCR 收起增强面板')
  assert.match(
    paneView,
    /private async runSuperRes\(\)[\s\S]{0,700}this\.ocrPanelOpen = false;/,
    '开增强收起 OCR 面板')
  assert.match(
    paneView,
    /if \(this\.srPreview !== null\) \{\s*\n\s*this\.ocrPanelOpen = false;\s*\n\s*this\.srPanelOpen = true;\s*\n\s*return;\s*\n\s*\}/,
    '已有增强结果只重开面板（不重算）')
  // 隐私红线：识别文本 / 路径 / 增强结果不进日志（hilog 只记阶段与错误码，硬约束 16）。
  assert.ok(!/hilog\.[a-z]+\([^)]*ocrText/.test(paneView), '识别文本禁止进 hilog')
  assert.ok(!/hilog\.[a-z]+\([^)]*relPath/.test(paneView), '路径禁止进 hilog')
  assert.ok(!/hilog\.[a-z]+\([^)]*srPreview/.test(paneView), '增强结果禁止进 hilog')
})

test('v2.23 23.2: 工具卡片设计语言（原型 .image-tool-panel 映射，只引用 token）', () => {
  // 卡片：bg_secondary 盒 + line 描边 + Radius.control；外层留边悬浮。
  const cardCount = [...paneView.matchAll(/\.borderRadius\(Radius\.control\)\s*\n\s*\.backgroundColor\(\$r\('app\.color\.bg_secondary'\)\)/g)]
  assert.equal(cardCount.length, 2, 'OCR / 增强两张工具卡片同设计（bg_secondary + Radius.control）')
  assert.match(paneView, /\.border\(\{ width: 1, color: \$r\('app\.color\.line'\) \}\)/, '卡片 line 描边')
  // 工具行停靠条（2026-12-06 验收反馈轮对齐格式工具栏）：通栏 + 底细线 + touch 图标位。
  assert.match(
    paneView,
    /\.height\(Size\.touch \+ Space\.s1 \* 2\)[\s\S]{0,400}\.border\(\{ width: \{ bottom: 1 \}, color: \$r\('app\.color\.line'\) \}\)/,
    '工具行停靠条（touch + s1*2 高 + 底部细线，格式栏同款）')
  assert.match(paneView, /\.borderRadius\(Radius\.icon\)/, '工具按钮 Radius.icon 图标位')
  // 主操作：brand 底 on_brand 字胶囊（原型 .primary 映射）；次按钮 bg_card 底。
  assert.match(
    paneView,
    /Button\('复制文字'\)[\s\S]{0,220}\.backgroundColor\(\$r\('app\.color\.brand'\)\)[\s\S]{0,80}\.fontColor\(\$r\('app\.color\.on_brand'\)\)/,
    '复制主操作按钮 brand/on_brand')
  assert.match(
    paneView,
    /Button\(this\.srSaving \? '保存中…' : '保存增强版'\)/,
    '保存增强版主操作（保存中文案切换）')
  assert.match(
    paneView,
    /Button\('取消'\)[\s\S]{0,200}\.backgroundColor\(\$r\('app\.color\.bg_card'\)\)/,
    '取消次按钮 bg_card 底')
  // 硬约束 17：组件里不散写颜色数值。
  assert.ok(!/#[0-9a-fA-F]{6}/.test(paneView), '禁止散写十六进制颜色')
  assert.ok(!/Color\.[A-Z][a-z]+/.test(paneView), '禁止 Color 枚举散写')
})

test('v2.23 23.2: 识别结果卡片（识别结果 / 空结果占位 / 复制按钮 / 关闭）', () => {
  assert.match(paneView, /Text\('识别结果'\)/, '卡片标题')
  assert.match(paneView, /Text\('未识别到文字'\)/, '空结果占位')
  assert.match(paneView, /Button\('复制文字'\)/, '复制按钮')
  assert.match(paneView, /\.enabled\(this\.ocrText\.length > 0\)/, '空结果复制禁用')
  assert.match(paneView, /constraintSize\(\{ maxHeight: '30%' \}\)/, '结果区限高内部滚动')
  assert.match(paneView, /accessibilityText\('关闭识别结果'\)/, '卡片可关')
  // decodeImage 重置工具态（换图 / 重试即清；增强句柄同步归还）。
  assert.match(
    paneView,
    /private decodeImage\(\): void \{[\s\S]{0,300}this\.ocrRunning = false;\s*\n\s*this\.ocrText = '';\s*\n\s*this\.ocrPanelOpen = false;\s*\n\s*this\.cancelSuperRes\(\);/,
    'decodeImage 重置识别结果并归还增强句柄')
})

test('v2.23 23.4: 增强预览卡片（预览 / 取消释放 / 保存另存 / 索引）', () => {
  assert.match(paneView, /Text\('增强预览'\)/, '卡片标题')
  assert.match(paneView, /@State private srPreview: SuperResPreview \| null = null;/, 'srPreview 状态')
  assert.match(paneView, /@State private srPanelOpen: boolean = false;/, 'srPanelOpen 状态')
  assert.match(paneView, /@State private srSaving: boolean = false;/, 'srSaving 状态')
  assert.match(paneView, /Image\(this\.srPreview\.dataUri\)/, '预览展示 data URI')
  assert.match(paneView, /constraintSize\(\{ maxHeight: '32%' \}\)/, '预览限高')
  assert.match(
    paneView,
    /private cancelSuperRes\(\): void \{[\s\S]{0,300}CoreVisionService\.discardEnhancedPixelMap\(preview\.pixelMapId\)/,
    '取消 / 关闭 / 换图即释放增强句柄（防泄漏）')
  assert.match(
    paneView,
    /private async confirmSuperRes\(\): Promise<void> \{[\s\S]{0,500}CoreVisionService\.takeEnhancedBytes\(preview\.pixelMapId, preferPng\)/,
    '确认保存取字节（句柄即取即释放）')
  assert.match(
    paneView,
    /confirmSuperRes[\s\S]{0,1100}NoteImageService\.saveEnhancedImageNextToOriginal\(/,
    '走原图同目录另存管线')
  assert.match(
    paneView,
    /saveEnhancedImageNextToOriginal\([\s\S]{0,300}VisionIndexSync\.indexImageSilently\(registry, this\.vaultId, assetPath\)/,
    '保存后落文搜图索引')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '已保存增强图' \}\)/, '保存成功 toast')
  assert.match(paneView, /promptAction\.showToast\(\{ message: '保存增强图失败，请重新增强后再试' \}\)/, '保存失败 toast')
  assert.match(paneView, /Button\(this\.srSaving \? '保存中…' : '保存增强版'\)/, '保存中文案切换')
  assert.match(paneView, /accessibilityText\('取消增强'\)/, '关闭即取消（读屏）')
  // 换图 / 卸载守卫：过期续体丢弃结果或归还句柄，不污染新图状态。
  assert.match(
    paneView,
    /private disposed: boolean = false;/,
    'disposed 守卫状态')
  assert.match(
    paneView,
    /aboutToDisappear\(\): void \{\s*\n\s*this\.disposed = true;\s*\n[\s\S]{0,200}this\.cancelSuperRes\(\);/,
    '卸载即置 disposed 并归还增强句柄')
  assert.match(
    paneView,
    /const preview: SuperResPreview =\s*\n\s*await CoreVisionService\.enhanceImageFromBytes\(buffer, preferPng\);\s*\n\s*if \(this\.disposed \|\| this\.relPath !== requestRelPath\) \{\s*\n\s*void CoreVisionService\.discardEnhancedPixelMap\(preview\.pixelMapId\);/,
    '增强续体换图 / 卸载即归还句柄')
  assert.match(
    paneView,
    /const text: string = await CoreVisionService\.recognizeImageTextFromBytes\(buffer\);\s*\n\s*if \(this\.disposed \|\| this\.relPath !== requestRelPath\) \{\s*\n\s*return;\s*\n\s*\}/,
    'OCR 续体换图 / 卸载即丢弃结果')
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

test('v2.23 23.3: 复制进系统剪贴板（2026-12-15 起样板收口 common/Clipboard）', () => {
  assert.match(paneView, /private async copyOcrText\(\): Promise<void> \{/, '复制方法')
  assert.match(paneView, /from '\.\.\/common\/Clipboard'/, '必须走统一剪贴板出口')
  assert.match(
    paneView,
    /copyPlainText\(this\.ocrText, '已复制识别文字', '复制识别文字失败，请重试'\)/,
    '空文本门控后按统一出口复制，成功 / 失败文案不变')
  // 组件不再直连 pasteboard（唯一连接点在 common/Clipboard）。
  assert.ok(!paneView.includes('getSystemPasteboard'), '组件不得再直连系统剪贴板')
})

test('v2.23 §4: 无笔记上下文——笔记耦合动作不进本视图，v2.15 链路零改动', () => {
  assert.ok(!/Text\('插入笔记'\)/.test(paneView), '本视图无「插入笔记」按钮')
  assert.ok(!paneView.includes('enhanceImage('), '本视图不调路径版超分（外部库无路径）')
  assert.ok(!paneView.includes('recognizeImageText('), '不误用路径版 OCR（外部库无路径）')
  assert.ok(!paneView.includes('importEnhancedImage'), '不走笔记附件管线（无笔记上下文）')
  // v2.15 桥接链路零改动：路径版识别流程外移 model/ImageOcrFlow，Index 保留同名薄方法。
  const ocrFlow = read('entry/src/main/ets/model/ImageOcrFlow.ets')
  assert.match(ocrFlow, /const text: string = await CoreVisionService\.recognizeImageText\(absPath\);/, 'v2.15 桥接仍走路径版')
  assert.match(index, /private async handleImageOcrRequest\(pane: string, requestId: number, relPath: string\)/, 'v2.15 OCR 请求处理保留')
  assert.match(index, /handleImageOcrRequestFlow\(VaultRegistry\.get\(\), this\.previewBridgeForPane\(pane\)/, 'Index 必须把 pane 上下文注入 flow')
})

test('v2.23: 原型同步（工具行停靠条 + 卡片化工具面板 + 增强预览演示）', () => {
  assert.match(
    prototype,
    /\.pane-image-tools\{display:flex;align-items:center;gap:var\(--s1\);flex:none;min-height:var\(--touch\);padding:var\(--s1\) var\(--s3\) var\(--s1\) var\(--s5\);border-bottom:var\(--stroke\) solid var\(--line\);background:var\(--paper\)\}/,
    '工具行停靠条规则（对齐格式栏，2026-12-06 验收反馈轮）')
  assert.match(
    prototype,
    /\.pane-image-tools button\{display:grid;place-items:center;flex:none;width:var\(--touch\);min-height:var\(--touch\);padding:0;border-radius:var\(--pill\)/,
    '工具行图标按钮规则（touch 图标位）')
  assert.match(
    prototype,
    /\.pane-image-ocr\{flex:none;margin:0 var\(--s3\) var\(--s3\);border:var\(--stroke\) solid var\(--line\);border-radius:var\(--small-r\);background:var\(--nav\);padding:var\(--s3\)/,
    '工具卡片容器规则（bg 盒 + 描边 + 圆角 + 悬浮边距）')
  assert.match(prototype, /data-image-ocr aria-label="提取文字"/, '工具行提取文字入口')
  assert.match(prototype, /data-image-sr aria-label="增强清晰度"/, '工具行增强清晰度入口')
  assert.match(prototype, /<pre data-pane-ocr-text tabindex="0" aria-label="识别出的文字"><\/pre>/, '结果文本区')
  assert.match(prototype, /paneOcr\.classList\.remove\('hidden'\)/, '提取后展开结果卡片')
  assert.match(prototype, /data-pane-ocr-copy>复制文字</, '复制按钮')
  assert.match(prototype, /paneOcr\.querySelector\('\[data-pane-ocr-copy\]'\)\.onclick=[\s\S]{0,200}toast\('已复制识别文字',false\)/, '复制 toast 与 v2.15 同文案')
  assert.match(prototype, /\.pane-image-sr-preview\{width:100%;max-height:32vh;object-fit:contain/, '增强预览图规则')
  assert.match(prototype, /paneSr\.querySelector\('\.pane-image-sr-preview'\)\.src=paneImageSrc\(path\)/, '增强预览挂载演示图')
  assert.match(prototype, /data-pane-sr-save>保存增强版</, '保存增强版主操作')
  assert.match(prototype, /toast\('已保存增强图',false\)/, '保存成功 toast')
})

test('v2.23: 版本需求文档在库（先文档后落码，2026-12-05 复拍板扩范围留痕）', () => {
  assert.match(requirements, /# v2\.23 需求文档 —— 栏内图片视图图片工具箱（提取文字 \/ 增强清晰度）/, '文档标题（扩范围后）')
  assert.match(requirements, /### 23\.1 字节入口 OCR/, '23.1 章节')
  assert.match(requirements, /### 23\.2 图片视图工具行与工具卡片/, '23.2 章节')
  assert.match(requirements, /### 23\.3 复制/, '23.3 章节')
  assert.match(requirements, /### 23\.4 增强清晰度/, '23.4 章节')
  assert.match(requirements, /2026-12-05 复拍板扩范围/, '复拍板留痕')
  assert.match(requirements, /「插入笔记」/, '明确不做：插入笔记')
  assert.match(requirements, /~~「增强清晰度」~~/, '原排除项删除线保留（不删历史）')
})
