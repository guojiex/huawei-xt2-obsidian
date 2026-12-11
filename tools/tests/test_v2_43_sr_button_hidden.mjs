import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.43 43.4：图片不满足超分门槛（任一边长 ≥2048px 或 ≤16px）时，两条入口都
// 「直接隐藏」增强按钮（用户拍板，不做置灰）：
//   - 原生栏内图片视图 VaultImagePaneView：@State superResAvailable 条件渲染，按钮不进组件树；
//   - Web 笔记内查看器 mdpreview：applyImageViewerToolContext 把 superResButton.hidden 置 true。
// 门槛真源统一为 CoreVisionLogic.isSuperResEligible（16px < 宽/高 < 2048px，AQ3）。
// 承接 cc390708（超尺寸失败给确定性提示）：入口隐藏后正常路径不可达，服务层 VisionInputError 保留作纵深防御。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (...parts) => fs.readFileSync(path.join(repoRoot, ...parts), 'utf8')
const paneView = read('entry', 'src', 'main', 'ets', 'components', 'VaultImagePaneView.ets')
const logic = read('entry', 'src', 'main', 'ets', 'model', 'CoreVisionLogic.ets')
const mdpreview = read('web', 'mdpreview', 'src', 'index.ts')
const bundle = read('entry', 'src', 'main', 'resources', 'rawfile', 'mdpreview', 'index.html')
const requirements = read('docs', 'releases', 'v2.43', '需求文档.md')

test('43.4 需求文档在库（先文档后落码，明确「直接隐藏」用户决策）', () => {
  assert.match(requirements, /### 43\.4 图片超分不支持时隐藏「增强清晰度」入口/)
  assert.match(requirements, /直接隐藏，不做置灰/)
})

test('43.4 原生：superResAvailable 状态随解码生命周期重置与计算', () => {
  assert.match(paneView, /@State private superResAvailable: boolean = false;/, '新增隐藏资格状态，默认 false（未解码前不展示）')
  // decodeImage 开头重置为 false（换图 / 重试即先隐藏，等新 PixelMap 元数据确认）。
  assert.match(
    paneView,
    /private decodeImage\(\): void \{[\s\S]{0,200}this\.superResAvailable = false;/,
    'decodeImage 重置超分资格')
  // 解码成功后用 PixelMap 真实尺寸经逻辑层门槛计算，不重新读文件、不硬编码 2048。
  assert.match(
    paneView,
    /pm\.getImageInfo\(\)\.then\(\(info: image\.ImageInfo\)[\s\S]{0,260}CoreVisionLogic\.isSuperResEligible\(info\.size\.width, info\.size\.height\)/,
    '按 PixelMap 元数据 + isSuperResEligible 计算资格')
  assert.ok(!/superResAvailable[\s\S]{0,80}2048/.test(paneView), '组件不硬编码门槛数值（真源在 CoreVisionLogic）')
  // 异步续体守卫：换图 / 卸载后不污染新图状态。
  assert.match(
    paneView,
    /getImageInfo\(\)\.then[\s\S]{0,200}if \(this\.disposed \|\| this\.relPath !== requestRelPath\)/,
    'getImageInfo 续体带 disposed / relPath 守卫')
})

test('43.4 原生：增强按钮条件渲染（隐藏=不进组件树，而非 enabled(false)）', () => {
  // 增强按钮外层是 if 条件渲染，不是 .enabled 开关。
  assert.match(
    paneView,
    /if \(this\.superResAvailable\) \{\s*\n\s*Row\(\) \{[\s\S]{0,400}Icon\('enhance'/,
    '增强图标按钮包在 superResAvailable 条件渲染内')
  // 条件块内仍保留运行态 / 保存态禁用与点击接线（可用时行为零回归）。
  const blockMatch = paneView.match(/if \(this\.superResAvailable\) \{([\s\S]{0,900}?accessibilityText\(this\.srRunning \? '正在增强图片' : '增强清晰度'\)\s*\n\s*\})/)
  assert.ok(blockMatch, '可定位增强按钮条件块')
  assert.match(blockMatch[1], /\.enabled\(!this\.srRunning && !this\.srSaving\)/, '可用时保留忙态禁用')
  assert.match(blockMatch[1], /void this\.runSuperRes\(\)/, '可用时保留点击接线')
  // OCR 按钮不受影响：仍无条件渲染、仍按 ocrRunning 禁用。
  assert.match(paneView, /Icon\('ocr', Space\.s5/, 'OCR 按钮保留')
  assert.match(paneView, /\.enabled\(!this\.ocrRunning\)/, 'OCR 忙态禁用逻辑零改动')
})

test('43.4 原生：服务层门槛与 VisionInputError 纵深防御保留', () => {
  // 入口隐藏后服务层仍拒绝任何绕过调用（cc390708 的确定性失败路径不回退）。
  assert.match(logic, /static isSuperResEligible\(width: number, height: number\): boolean \{[\s\S]{0,120}width > 16 && width < 2048 && height > 16 && height < 2048/)
  const service = read('entry', 'src', 'main', 'ets', 'model', 'CoreVisionService.ets')
  assert.match(service, /throw new VisionInputError\(VISION_INPUT_KIND_SR_SIZE/)
})

test('43.4 Web：超分不可用 hidden 而非 disabled，门槛常量与原生同口径', () => {
  assert.match(mdpreview, /const SUPER_RES_MIN_EDGE = 16/)
  assert.match(mdpreview, /const SUPER_RES_MAX_EDGE = 2048/)
  // 新口径：hidden 跟随 eligible；不再用 disabled 置灰。
  assert.match(
    mdpreview,
    /const eligible = width > SUPER_RES_MIN_EDGE && width < SUPER_RES_MAX_EDGE &&\s*\n\s*height > SUPER_RES_MIN_EDGE && height < SUPER_RES_MAX_EDGE/,
    'eligible 严格大于/小于边界（16 与 2048 均不可用，与原生同口径）')
  assert.match(mdpreview, /superResButton\.hidden = !eligible/, '不可用时隐藏按钮')
  assert.match(mdpreview, /superResButton\.disabled = false/, '隐藏口径下不再置灰')
  // 旧的置灰 tooltip 文案已移除。
  assert.ok(!mdpreview.includes('图片尺寸需大于'), '旧置灰解释文案移除')
  // OCR 按钮逻辑零改动。
  assert.match(mdpreview, /ocrButton\.hidden = !available/, 'OCR 显隐仍只看桥接可用性')
})

test('43.4 Web：rawfile 产物已重打包（已知坑 3），含新逻辑且无旧文案', () => {
  assert.ok(bundle.includes('增强图片清晰度'), '产物保留增强按钮标准 title')
  assert.ok(!bundle.includes('图片尺寸需大于'), '产物不得残留旧置灰文案，疑似未重跑 web/mdpreview build.mjs')
  // 产物是压缩代码，验证 hidden 赋值与 2048 门槛常量都进了包。
  assert.ok(bundle.includes('2048'), '产物含 2048 门槛')
})
