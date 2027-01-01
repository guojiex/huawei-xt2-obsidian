/**
 * mdpreview/src/index.ts —— M3：Web 组件内的 Markdown 预览渲染器（marked）。
 *
 * 打包：esbuild → 单文件 IIFE → 内联进 index.html → rawfile/mdpreview/index.html
 *      （与 web/mdeditor 同款链路，AGENTS.md §Web 打包约定：改了 src 必须重跑 build）
 *
 * 桥接协议（对称于 mdeditor，方向相反为主）：
 *   ArkTS → Web：window.__mdpreview.setContent(b64) / setNoteDir(b64) / setTheme(t)
 *   Web → ArkTS：window.__arkts.readAsset(b64 relPath) → data URI（同步返回，本地图片用）
 *
 * 本地图片渲染（3.1 的「图片」项）：vault 沙箱里的相对图片引用无法被 WebView 直接加载
 * （resource://rawfile 页面拿不到沙箱文件，api_notes B4：ArkWeb 禁 file/resource 跨域），
 * 所以渲染后对每个 <img> 走一遍 JS→ArkTS 同步桥：readAsset(库内相对路径) → data URI。
 * 网络图片（http/https/data 开头）不走过桥，直接交给 WebView 自己加载。
 */

import { marked } from 'marked'
import {
  applyImageMarkdownAttributes,
  insertedImageDestination,
  renderMermaidSvg,
  renderNoteTags,
  resolveVaultImagePath,
  shareCaptureBottomPadding,
  splitFrontmatter
} from './renderer.mjs'
import { renderMarkdownWithSourceBlocks, sourceScrollTop } from './sourceMapping.mjs'
import { normalizePreviewZoomPercent } from './previewZoom.mjs'
import {
  computePresentationPages,
  presentationKeyAction as presentationWebKeyAction,
  presentationNextCommand,
  presentationPrevCommand
} from './presentation.mjs'
import {
  activeTableCellRect,
  buildBlockAnchor,
  codeBlockForSourceRange,
  inlineItemsForBlock,
  lockedBlockAnchor,
  selectedLockedBlocks,
  toolbarBlockForSelection
} from './blockSelection.mjs'
import { appendShareWatermark } from './shareWatermark.mjs'
import { COMMON_CODE_LANGUAGES, inspectCodeFence, prepareCodeBodyEdit } from './codeBlock.mjs'
import {
  applyTableStructureOperation,
  createMarkdownTableSource,
  isPseudoTableSource,
  parseTableSource,
  replaceTableCellSource,
  serializeTableCellContent,
  tableInsertionPatch,
  tableSourceFromTsv
} from './tableCells.mjs'
import { serializeCalloutBody } from './calloutEdit.mjs'
import { foldedUnitIndices, headingFoldAria } from './headingFold.mjs'
import {
  filterCoveredSegments, isCoverableElementTag, readingCoverAria, selectionSegments
} from './readingCover.mjs'

declare global {
  interface Window {
    __mdpreview: MdPreviewApi
    __arkts?: {
      readAsset?: (relB64: string) => string
      onImageViewerChange?: (state: string) => void
      onShareCaptureResult?: (payload: string) => void
      onWorkspaceScroll?: (top: number, progressPercent?: number) => void
      /** v2.34 34.4/34.5：沉浸阅读中轻点正文非交互位 → 原生切换浮动工具显隐（与系统长按选字按时长区分，不拦 pointerdown）。 */
      onImmersiveChromeToggle?: () => void
      onEditableContentChange?: (contentB64: string) => void
      onEditableContent?: (id: number, contentB64: string) => void
      onCompositionChange?: (state: string) => void
      onLockedContentTap?: (payload: string) => void
      onLockedBlockSelection?: (payload: string) => void
      /** v2.49 49.1：编辑态点按图片（本地 / 外链统一通道，payload 内 remote 区分） */
      onImageActionTap?: (payload: string) => void
      onPreviewZoomChange?: (percent: number) => void
      onCodeBlockEdit?: (id: number, from: number, to: number, expectedB64: string,
        replacementB64: string, userEvent: string, historyIsolated?: boolean,
        refreshPreview?: boolean, showUndo?: boolean, undoMessageB64?: string,
        focusTableFrom?: number, focusTableTo?: number, focusTableRow?: number,
        focusTableColumn?: number) => void
      onTableActionMessage?: (messageB64: string) => void
      onCodeBlockEditingChange?: (editing: boolean) => void
      onCopyCodeBlockContent?: (contentB64: string) => void
      onCodeBlockCopyFailed?: () => void
      onSimpleFormatUnsupported?: () => void
      onSimpleTextFocusChange?: (focused: boolean) => void
      onNoteTagClick?: (tagB64: string) => void
      requestImageOcr?: (requestId: number, relB64: string) => void
      requestImageSuperRes?: (requestId: number, relB64: string) => void
      confirmSaveEnhancedImage?: (requestId: number) => void
      cancelEnhancedImage?: (requestId: number) => void
      copyOcrText?: (textB64: string) => void
      insertOcrText?: (textB64: string) => void
      /** v2.14 14.2：粘贴命中剪贴板图片（mimeB64/fileNameB64 为文本 base64，dataB64 为图片原始字节 base64） */
      onPasteImage?: (mimeB64: string, fileNameB64: string, dataB64: string) => void
      /** v2.113：标题折叠点按上报标题序号，折叠态由原生按「库 + 栏 + 笔记」持有。 */
      onHeadingFoldToggle?: (index: number) => void
      /** v2.114：遮挡内容点按 / 键盘揭开或重新遮住，上报目标序号。 */
      onReadingCoverToggle?: (index: number) => void
    }
  }
}

/** 给 ArkTS 侧看的 API 面（setContent/setNoteDir 走 base64，避免引号/换行转义地狱） */
interface MdPreviewApi {
  setContent(b64: string, sourceB64?: string, sourceMapB64?: string): void
  isEditable(): boolean
  isLockedTapActivation(): boolean
  setEditable(editable: boolean): void
  /** v2.34 34.5：沉浸阅读只读模式开关（不改变 editable，仅叠加只读拦截与任务框可用）。 */
  setImmersiveReading(active: boolean): void
  /** v2.86：演示状态开关（按当前正文快照分页，只读且拦截所有离开当前笔记的交互）。 */
  setPresentationMode(active: boolean): void
  /** v2.86：翻页命令（next / prev / first / last）。 */
  presentationCommand(action: string): void
  finishSimpleEditing(): void
  /** v2.34 34.4：沉浸阅读「编辑」退出 —— 聚焦首个可编辑块 */
  focusFirstEditableBlock(): void

  /** 弹出格式面板前隐藏系统选区 UI（手柄/胶囊菜单）：只清 DOM 选区，savedEditableSelection 原样保留 */
  suppressSelectionUI(): void

  /** 关闭格式面板后重放编辑选区（savedEditableSelection），恢复系统选区 UI */
  restoreSelectionUI(): void
  applyFormat(kind: string): void
  editHistory(action: 'undo' | 'redo'): void
  insertText(b64: string): void
  flushEditableContent(id: number): void
  setNoteDir(b64: string): void
  setTheme(theme: string): void
  setPreviewZoomPercent(percent: number): void
  setPreviewZoomControlsVisible(visible: boolean): void
  resetDocument(): void
  closeImageViewer(): void
  /** v2.49 49.1：清除图片选中描边（浮条关闭 / 遮罩 / Esc / 切换笔记后由 ArkTS 调用） */
  clearImageSelection(): void
  /** v2.49 49.2：浮条「查看大图」——对当前选中图片复用既有 openImage 看图器；无选中时安全无操作。 */
  openSelectedImageViewer(): void
  focusLockedBlock(from: number, to: number): void
  activateLockedContent(from: number, to: number, inlineIndex?: number): void
  applyTableStructureOperation(type: string, side: string, row: number, column: number,
    from: number, to: number): void
  insertTable(rows: number, columns: number): void
  focusTableCell(from: number, to: number, row: number, column: number): void
  /** v2.114：下发当前栏遮挡开关与逐处已揭开序号；编辑态不生效，不写文件。 */
  setReadingCover(enabled: boolean, revealedIndices: number[]): void
  /** v2.113：下发当前笔记已折叠的标题序号数组（原生为状态真源；重渲染后复用）。 */
  setHeadingFolds(indices: number[]): void
  scrollToHeading(index: number): void
  scrollToSourceLine(line: number, lineProgress: number, viewportRatio: number, atStart: boolean, atEnd: boolean): void
  cancelSourceFollow(): void
  restoreScrollTop(top: number): void
  completeCodeBlockEdit(id: number, applied: boolean): void
  copyCodeBlock(from: number, to: number): void
  requestShareCaptureMetrics(id: number): void
  appendShareWatermark(id: number, settingsJson: string): void
  prepareShareCapturePages(id: number, pageCount: number): void
  setShareCaptureScrollTop(id: number, top: number): void
  /** v2.15 图片 AI 工具箱回呼：OCR / 超分结果与保存结果（ArkTS → Web，requestId 配对）。 */
  onImageOcrResult(requestId: number, ok: boolean, textB64: string, messageB64: string): void
  onImageSuperResResult(requestId: number, ok: boolean, dataUri: string, messageB64: string): void
  onEnhancedImageSaved(requestId: number, ok: boolean, messageB64: string): void
}

// ---------- base64（浏览器侧，处理 UTF-8，与 mdeditor 同款） ----------
function b64encode(text: string): string {
  const bytes = new TextEncoder().encode(text)
  let bin = ''
  for (let i = 0; i < bytes.length; i++) {
    bin += String.fromCharCode(bytes[i])
  }
  return btoa(bin)
}

function b64decode(b64: string): string {
  const bin = atob(b64)
  const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i)
  }
  // ignoreBOM:true —— 无损解码（2026-11-15 BOM 误报修复，与 mdeditor 同步）：
  // WHATWG TextDecoder 默认吞掉开头 U+FEFF；预览侧同样下发 b64 → 必须与编辑器
  // 口径一致，否则预览与编辑内容出现幽灵差异。
  return new TextDecoder('utf-8', { ignoreBOM: true }).decode(bytes)
}

/** v2.14 14.2：图片原始字节 → base64（二进制安全；文本仍走 b64encode，两者不通用）。 */
function bytesToBase64(bytes: Uint8Array): string {
  let bin = ''
  for (let i = 0; i < bytes.length; i++) {
    bin += String.fromCharCode(bytes[i])
  }
  return btoa(bin)
}

/** v2.14 14.2：paste 事件剪贴板命中的第一张图片；无图片返回 null（files 优先，items 兜底）。 */
function pickClipboardImage(event: ClipboardEvent): { mime: string, fileName: string, file: File } | null {
  const data = event.clipboardData
  if (!data) {
    return null
  }
  if (data.files && data.files.length > 0) {
    const file = data.files[0]
    if (file.type.startsWith('image/')) {
      return { mime: file.type, fileName: file.name, file: file }
    }
    return null
  }
  if (data.items) {
    for (let i = 0; i < data.items.length; i++) {
      const item = data.items[i]
      if (item.kind === 'file' && item.type.startsWith('image/')) {
        const file = item.getAsFile()
        if (file !== null) {
          const mime = item.type.length > 0 ? item.type : file.type
          return { mime: mime, fileName: file.name, file: file }
        }
      }
    }
  }
  return null
}

/** 当前笔记所在目录（库内相对，'' = 根目录）—— 相对图片引用的解析基准 */
let noteDir = ''
let sourceText = ''
let sourceEdits: Array<{ displayStart: number; displayEnd: number; sourceStart: number; sourceEnd: number }> = []
let editable = false
/** v2.34 34.5：沉浸阅读只读标记。与 editable 独立——沉浸期禁止编辑/光标，但保留任务框写回与长按选字。 */
let immersive = false
/** v2.86 演示状态：按顶层 token 分页、一次只显示一页；只读比沉浸更严格。 */
let presentationMode = false
let presentationTokens: HTMLElement[] = []
let presentationPages: Array<{ start: number; end: number }> = []
let presentationPageIndex = 0
let presentationHasH2 = true
let presentationSavedScrollTop = 0
let presentationSwiped = false
let presentationTouchStartX = 0
let presentationTouchStartY = 0
let editableChangeTimer: number | undefined
let editableComposing = false
let savedEditableSelection: Range | null = null
let activeToolbarBlock: HTMLElement | null = null
let lastLockedTapTarget: HTMLElement | null = null
let replayingLockedTap = false
let mermaidRender: Promise<void> = Promise.resolve()
let mermaidRenderGeneration = 0
interface CodeEditSession {
  block: HTMLElement;
  target: HTMLElement;
  committedText: string;
  pendingText: string;
  inFlight: boolean;
  exiting: boolean;
}

interface PendingCodeEdit {
  id: number;
  from: number;
  to: number;
  expected: string;
  replacement: string;
  bodyText: string;
  block: HTMLElement;
  session: CodeEditSession;
}

interface TableCellEditSession {
  block: HTMLElement;
  target: HTMLElement;
  from: number;
  to: number;
  expected: string;
  committedHtml: string;
  pendingHtml: string;
  pendingSource: string;
  dirty: boolean;
  exiting: boolean;
}

interface PendingTableCellEdit {
  id: number;
  from: number;
  to: number;
  expected: string;
  replacement: string;
  html: string;
  block: HTMLElement;
  session: TableCellEditSession;
}

interface QueuedTableStructureEdit {
  kind: 'structure';
  generation: number;
  block: HTMLElement;
  type: string;
  side: string;
  row: number;
  column: number;
  showUndo: boolean;
  undoMessage: string;
}

interface QueuedTableInsertion {
  kind: 'insert';
  generation: number;
  block: HTMLElement;
  tableSource: string;
  focusRow: number;
  focusColumn: number;
  showUndo: boolean;
  undoMessage: string;
}

type QueuedTableEdit = QueuedTableStructureEdit | QueuedTableInsertion;

interface PendingTableSourceEdit {
  id: number;
  generation: number;
  from: number;
  to: number;
  expected: string;
  replacement: string;
  block: HTMLElement;
  focusFrom: number;
  focusTo: number;
  focusRow: number;
  focusColumn: number;
  showUndo: boolean;
  undoMessage: string;
  updateBlockRange: boolean;
}

let codeEditSession: CodeEditSession | null = null
let pendingCodeEdit: PendingCodeEdit | null = null
let tableCellEditSession: TableCellEditSession | null = null
const tableCellEditSessions = new Map<HTMLElement, TableCellEditSession>()
let pendingTableCellEdit: PendingTableCellEdit | null = null
let pendingTableSourceEdit: PendingTableSourceEdit | null = null
const queuedTableEdits: QueuedTableEdit[] = []
let contentGeneration = 0
let nextCodeEditId = 1
const codeEditFlushWaiters: number[] = []
let blockEditingNotified = false

/**
 * v2.49 49.1：编辑态图片选中态。同一时刻至多一张图片选中，与块浮条互斥由 ArkTS 侧
 * 门控；Web 侧只负责描边 class 与点击信号。重新渲染（setContent innerHTML 替换）后
 * 旧 img 节点整体销毁，selectedImage 引用自动悬空，clearImageSelection 会兜底置空。
 */
let selectedImage: HTMLImageElement | null = null

/**
 * 编辑态点按图片：加选中描边并向 ArkTS 发图片动作信号。
 * payload 与 lockedBlockAnchor 同口径（viewport CSS px + viewportWidth/Height +
 * 块 source 区间），额外携带 vaultRelB64（本地图）与 remote（外链 / data / blob）。
 * 几何完全滚出视口（rect 宽高为 0）时不发信号，避免浮条定位到屏外。
 *
 * v2.49 真机验收修复（2026-12-12）：必须 stopPropagation。图片可能位于 data-editLocked
 * 锁块（提示块 / 引用块 / frontmatter 等）内，而 document 级锁块点击处理器
 * （见下方 contentElement click 监听）会沿冒泡收到同一点击并打开旧块属性面板（含
 * 「替代文字」段），其 open 态反过来让图片浮条门控 !isBlockPropertyPanelOpen() 失败，
 * 表现为只出旧浮窗、不出新浮条。图片点击语义由本函数独占，冒泡一律拦在图片这一层。
 */
function selectImageForAction(img: HTMLImageElement, remote: boolean, event: Event): void {
  event.preventDefault()
  event.stopPropagation()
  if (selectedImage !== null && selectedImage !== img) {
    selectedImage.classList.remove('preview-image-selected')
  }
  selectedImage = img
  img.classList.add('preview-image-selected')
  const rect = img.getBoundingClientRect()
  if (rect.width <= 0 || rect.height <= 0) {
    return
  }
  const block = sourceBlockForNode(img)
  const from = block ? Number(block.dataset.sourceFrom) : -1
  const to = block ? Number(block.dataset.sourceTo) : -1
  // v2.49 49.2：携带图片行内精确区间（annotateInlineItems 写入，与锁块 tap 的
  // itemFrom/itemTo 同口径）。未标注（inlineSafe=false 等）时给 -1，ArkTS 侧退回块区间。
  const inlineIndex = Number(img.dataset.previewInlineIndex)
  const inlineFrom = Number(img.dataset.previewInlineFrom)
  const inlineTo = Number(img.dataset.previewInlineTo)
  // v2.49 49.2：「更多」要开标准块属性面板，把完整块锚点（含 inlineItems / tapType=image）
  // 内嵌进 payload。普通图文块 editLocked 不为 true，不能用 lockedBlockAnchor，走
  // 不校验 editLocked 的 buildBlockAnchor；构造失败（块完全滚出视口等）给空串，ArkTS
  // 侧「更多」按钮 fail-closed 不弹面板，图片浮条本身仍正常。
  let blockAnchorB64 = ''
  if (block) {
    const blockRect = visualBlockRect(block)
    const blockAnchor = blockRect
      ? buildBlockAnchor(block, blockRect, window.innerWidth, window.innerHeight)
      : null
    if (blockAnchor !== null) {
      const anchorRecord = blockAnchor as Record<string, string | number | boolean | Array<Object>>
      anchorRecord.tapType = 'image'
      if (Number.isInteger(inlineIndex) && inlineIndex >= 0) {
        anchorRecord.inlineIndex = inlineIndex
        anchorRecord.itemFrom = inlineFrom
        anchorRecord.itemTo = inlineTo
      }
      blockAnchorB64 = b64encode(JSON.stringify(anchorRecord))
    }
  }
  const payload: Record<string, string | number | boolean> = {
    type: 'imageAction',
    left: rect.left,
    top: rect.top,
    width: rect.width,
    height: rect.height,
    viewportWidth: window.innerWidth,
    viewportHeight: window.innerHeight,
    remote: remote,
    vaultRelB64: img.dataset.vaultRelB64 ?? '',
    from: Number.isInteger(from) ? from : -1,
    to: Number.isInteger(to) ? to : -1,
    inlineIndex: Number.isInteger(inlineIndex) ? inlineIndex : -1,
    itemFrom: Number.isInteger(inlineFrom) ? inlineFrom : -1,
    itemTo: Number.isInteger(inlineTo) ? inlineTo : -1,
    blockAnchorB64: blockAnchorB64
  }
  const arkts = window.__arkts
  if (arkts && typeof arkts.onImageActionTap === 'function') {
    arkts.onImageActionTap(JSON.stringify(payload))
  }
}

/** 清除全部图片选中态（ArkTS 浮条关闭 / Esc / 滚动 / 重渲染 / 切笔记时调用）。 */
function clearImageSelection(): void {
  if (selectedImage !== null) {
    selectedImage.classList.remove('preview-image-selected')
    selectedImage = null
    return
  }
  // 兜底：selectedImage 引用已随 innerHTML 销毁时，按 class 清理残留。
  const marked = contentElement.querySelectorAll('img.preview-image-selected')
  for (let index = 0; index < marked.length; index++) {
    marked[index].classList.remove('preview-image-selected')
  }
}

/**
 * 渲染后处理 <img>：本地相对引用 → __arkts.readAsset 换成 data URI。
 * ⚠️ 必须挂在对象上直接调用（mdeditor L-4 踩坑：detach 调用会被桥接接收者校验拒绝），
 * 所以这里写 `window.__arkts.readAsset(...)` 而不是先取出来再调。
 */
function localizeImages(root: HTMLElement): void {
  const imgs = root.querySelectorAll('img')
  for (let i = 0; i < imgs.length; i++) {
    const img = imgs[i] as HTMLImageElement
    applyImageMarkdownAttributes(img)
    const src = img.getAttribute('src') ?? ''
    if (src.length === 0 || src.startsWith('//') || /^(https?:|data:|blob:)/i.test(src)) {
      // v2.49 49.1：外链 / data / blob 图编辑态也发动作信号（payload remote:true），
      // 浮条动作集裁剪为查看 / 删除（仅引用）/ 更多；只读态维持无点击处理的现状。
      if (editable) {
        img.tabIndex = 0
        img.addEventListener('click', (event: MouseEvent): void => {
          selectImageForAction(img, true, event)
        })
        img.addEventListener('keydown', (event: KeyboardEvent): void => {
          if (event.key === 'Enter' || event.key === ' ') {
            selectImageForAction(img, true, event)
          }
        })
      }
      continue
    }
    const rel = resolveVaultImagePath(noteDir, src)
    try {
      const arkts = window.__arkts
      if (arkts && typeof arkts.readAsset === 'function') {
        const dataUri = arkts.readAsset(b64encode(rel))
        if (dataUri.length > 0) {
          img.src = dataUri
          img.dataset.shareLocal = 'true'
          img.classList.add('preview-local-image')
          img.dataset.vaultRelB64 = b64encode(rel)
          img.tabIndex = 0
          img.setAttribute('role', 'button')
          if (img.alt.length === 0) {
            img.setAttribute('aria-label', '查看完整图片')
          }
          img.setAttribute('title', '点击查看完整图片')
          img.addEventListener('click', (event: MouseEvent): void => {
            // v2.49 49.1：只读态点图开看图器（现状不变）；编辑态点图选中 + 发动作信号。
            if (!editable) openImage(img)
            else selectImageForAction(img, false, event)
          })
          img.addEventListener('keydown', (event: KeyboardEvent): void => {
            if (event.key === 'Enter' || event.key === ' ') {
              if (editable) selectImageForAction(img, false, event)
              else openImage(img)
            }
          })
        } else {
          img.dataset.shareMissing = 'true'
          img.alt = src + '（图片不存在）'
          img.removeAttribute('aria-label')
        }
      } else {
        img.dataset.shareMissing = 'true'
      }
    } catch (error) {
      img.dataset.shareMissing = 'true'
      console.warn('[mdpreview] readAsset failed')
    }
  }
}

let imageReturnTarget: HTMLImageElement | null = null
let imageReturnScrollTop = 0

function notifyImageViewerChange(open: boolean): void {
  const arkts = window.__arkts
  if (arkts && typeof arkts.onImageViewerChange === 'function') {
    arkts.onImageViewerChange(open ? 'open' : 'closed')
  }
}

function openImage(image: HTMLImageElement): void {
  const content = document.getElementById('content') as HTMLElement
  const fullImage = document.getElementById('image-viewer-full') as HTMLImageElement
  const viewer = document.getElementById('image-viewer') as HTMLElement
  imageReturnTarget = image
  imageReturnScrollTop = content.scrollTop
  fullImage.src = image.src
  fullImage.alt = image.alt
  const scroll = document.getElementById('image-viewer-scroll') as HTMLElement
  scroll.scrollTop = 0
  viewer.classList.remove('hidden')
  resetImageViewerToolbox()
  applyImageViewerToolContext(image)
  notifyImageViewerChange(true)
  document.getElementById('image-viewer-close')?.focus()
}

function closeImageViewer(): void {
  const viewer = document.getElementById('image-viewer') as HTMLElement
  if (viewer.classList.contains('hidden')) {
    return
  }
  discardPendingEnhancedImage()
  viewer.classList.add('hidden')
  const fullImage = document.getElementById('image-viewer-full') as HTMLImageElement
  fullImage.removeAttribute('src')
  notifyImageViewerChange(false)
  if (imageReturnTarget && imageReturnTarget.isConnected) {
    imageReturnTarget.focus()
  }
  const content = document.getElementById('content') as HTMLElement
  content.scrollTop = imageReturnScrollTop
  imageReturnTarget = null
}

// ---------- v2.15 图片 AI 工具箱（OCR / 超分；桥能力缺失时工具位隐藏） ----------
const SUPER_RES_MIN_EDGE = 16
const SUPER_RES_MAX_EDGE = 2048

let viewerRelB64 = ''
let viewerOriginalSrc = ''
let viewerOcrRequestId = -1
let viewerOcrText = ''
let superResRequestId = -1
let superResActive = false
let superResBusy = false
let nextImageToolRequestId = 1

function imageToolBridgeAvailable(): boolean {
  const arkts = window.__arkts
  return viewerRelB64.length > 0 && arkts !== undefined &&
    typeof arkts.requestImageOcr === 'function' &&
    typeof arkts.requestImageSuperRes === 'function'
}

function resetImageViewerToolbox(): void {
  viewerRelB64 = ''
  viewerOriginalSrc = ''
  viewerOcrRequestId = -1
  viewerOcrText = ''
  superResRequestId = -1
  superResActive = false
  superResBusy = false
  const ocrPanel = document.getElementById('image-viewer-ocr-panel')
  const superResBar = document.getElementById('image-viewer-superres-bar')
  ocrPanel?.classList.add('hidden')
  superResBar?.classList.add('hidden')
}

function applyImageViewerToolContext(image: HTMLImageElement): void {
  viewerRelB64 = image.dataset.vaultRelB64 ?? ''
  viewerOriginalSrc = image.src
  const ocrButton = document.getElementById('image-viewer-ocr') as HTMLButtonElement | null
  const superResButton = document.getElementById('image-viewer-superres') as HTMLButtonElement | null
  if (ocrButton === null || superResButton === null) {
    return
  }
  const available = imageToolBridgeAvailable()
  ocrButton.hidden = !available
  superResButton.hidden = !available
  if (!available) {
    return
  }
  ocrButton.disabled = false
  ocrButton.title = '识别图片中的文字'
  const width = image.naturalWidth
  const height = image.naturalHeight
  const eligible = width > SUPER_RES_MIN_EDGE && width < SUPER_RES_MAX_EDGE &&
    height > SUPER_RES_MIN_EDGE && height < SUPER_RES_MAX_EDGE
  // v2.43 43.4：不支持增强（任一边长 ≥2048px 或 ≤16px）时直接隐藏按钮，不做置灰，
  // 与原生栏内图片视图条件渲染同口径；可用时恢复显示。
  superResButton.hidden = !eligible
  superResButton.disabled = false
  superResButton.title = '增强图片清晰度'
}

function discardPendingEnhancedImage(): void {
  if (!superResActive) {
    return
  }
  const arkts = window.__arkts
  if (arkts && typeof arkts.cancelEnhancedImage === 'function' && superResRequestId > 0) {
    arkts.cancelEnhancedImage(superResRequestId)
  }
  const fullImage = document.getElementById('image-viewer-full') as HTMLImageElement
  if (viewerOriginalSrc.length > 0) {
    fullImage.src = viewerOriginalSrc
  }
  superResActive = false
  document.getElementById('image-viewer-superres-bar')?.classList.add('hidden')
}

function setImageToolButtonsDisabled(disabled: boolean): void {
  const ocrButton = document.getElementById('image-viewer-ocr') as HTMLButtonElement | null
  const superResButton = document.getElementById('image-viewer-superres') as HTMLButtonElement | null
  if (ocrButton !== null && !ocrButton.hidden) {
    ocrButton.disabled = disabled
  }
  if (superResButton !== null && !superResButton.hidden && !superResButton.disabled) {
    superResButton.disabled = disabled
  }
}

function requestViewerOcr(): void {
  const arkts = window.__arkts
  if (superResBusy || !imageToolBridgeAvailable() || arkts === undefined) {
    return
  }
  const panel = document.getElementById('image-viewer-ocr-panel') as HTMLElement | null
  const status = document.getElementById('image-viewer-ocr-status')
  const text = document.getElementById('image-viewer-ocr-text')
  const copyButton = document.getElementById('image-viewer-ocr-copy') as HTMLButtonElement | null
  const insertButton = document.getElementById('image-viewer-ocr-insert') as HTMLButtonElement | null
  if (panel === null || status === null || text === null || copyButton === null || insertButton === null) {
    return
  }
  viewerOcrRequestId = nextImageToolRequestId++
  viewerOcrText = ''
  text.textContent = ''
  text.classList.add('hidden')
  copyButton.disabled = true
  insertButton.disabled = true
  status.textContent = '识别中…'
  panel.classList.remove('hidden')
  setImageToolButtonsDisabled(true)
  arkts.requestImageOcr?.(viewerOcrRequestId, viewerRelB64)
}

function handleImageOcrResult(requestId: number, ok: boolean, textB64: string, messageB64: string): void {
  if (requestId !== viewerOcrRequestId) {
    return
  }
  const viewerElement = document.getElementById('image-viewer')
  if (viewerElement !== null && viewerElement.classList.contains('hidden')) {
    return
  }
  setImageToolButtonsDisabled(false)
  const status = document.getElementById('image-viewer-ocr-status')
  const text = document.getElementById('image-viewer-ocr-text')
  const copyButton = document.getElementById('image-viewer-ocr-copy') as HTMLButtonElement | null
  const insertButton = document.getElementById('image-viewer-ocr-insert') as HTMLButtonElement | null
  if (status === null || text === null || copyButton === null || insertButton === null) {
    return
  }
  if (!ok) {
    viewerOcrText = ''
    text.classList.add('hidden')
    copyButton.disabled = true
    insertButton.disabled = true
    status.textContent = b64decode(messageB64) || '识别失败，请重试'
    return
  }
  viewerOcrText = b64decode(textB64)
  if (viewerOcrText.trim().length === 0) {
    text.classList.add('hidden')
    copyButton.disabled = true
    insertButton.disabled = true
    status.textContent = '图片中没有识别到文字'
    return
  }
  text.textContent = viewerOcrText
  text.classList.remove('hidden')
  copyButton.disabled = false
  insertButton.disabled = false
  status.textContent = '识别完成'
}

function copyViewerOcrText(): void {
  const arkts = window.__arkts
  if (viewerOcrText.length === 0 || arkts === undefined) {
    return
  }
  arkts.copyOcrText?.(b64encode(viewerOcrText))
  const status = document.getElementById('image-viewer-ocr-status')
  if (status !== null) {
    status.textContent = '已复制'
  }
}

function insertViewerOcrText(): void {
  const arkts = window.__arkts
  if (viewerOcrText.length === 0 || arkts === undefined) {
    return
  }
  arkts.insertOcrText?.(b64encode(viewerOcrText))
  closeImageViewer()
}

function requestViewerSuperRes(): void {
  const arkts = window.__arkts
  if (superResBusy || superResActive || !imageToolBridgeAvailable() || arkts === undefined) {
    return
  }
  const bar = document.getElementById('image-viewer-superres-bar') as HTMLElement | null
  const status = document.getElementById('image-viewer-superres-status')
  const saveButton = document.getElementById('image-viewer-superres-save') as HTMLButtonElement | null
  const cancelButton = document.getElementById('image-viewer-superres-cancel') as HTMLButtonElement | null
  if (bar === null || status === null || saveButton === null || cancelButton === null) {
    return
  }
  superResRequestId = nextImageToolRequestId++
  superResBusy = true
  status.textContent = '增强中…'
  saveButton.classList.add('hidden')
  saveButton.disabled = true
  cancelButton.textContent = '取消'
  cancelButton.disabled = false
  bar.classList.remove('hidden')
  setImageToolButtonsDisabled(true)
  arkts.requestImageSuperRes?.(superResRequestId, viewerRelB64)
}

function handleImageSuperResResult(requestId: number, ok: boolean, dataUri: string,
  messageB64: string): void {
  if (requestId !== superResRequestId) {
    return
  }
  superResBusy = false
  const viewerElement = document.getElementById('image-viewer')
  if (viewerElement !== null && viewerElement.classList.contains('hidden')) {
    return
  }
  setImageToolButtonsDisabled(false)
  const bar = document.getElementById('image-viewer-superres-bar') as HTMLElement | null
  const status = document.getElementById('image-viewer-superres-status')
  const saveButton = document.getElementById('image-viewer-superres-save') as HTMLButtonElement | null
  const cancelButton = document.getElementById('image-viewer-superres-cancel') as HTMLButtonElement | null
  if (bar === null || status === null || saveButton === null || cancelButton === null) {
    return
  }
  if (!ok || dataUri.length === 0) {
    status.textContent = b64decode(messageB64) || '增强失败，原图未变化，可重试'
    saveButton.classList.add('hidden')
    cancelButton.textContent = '关闭'
    cancelButton.disabled = false
    return
  }
  const fullImage = document.getElementById('image-viewer-full') as HTMLImageElement
  fullImage.src = dataUri
  superResActive = true
  status.textContent = '已增强，保存后引用将指向新文件'
  saveButton.classList.remove('hidden')
  saveButton.disabled = false
  cancelButton.textContent = '放弃'
  cancelButton.disabled = false
}

function cancelViewerSuperRes(): void {
  if (superResBusy) {
    // 增强进行中取消：结果回来时查看器面板按 requestId 匹配，这里只复位状态。
    superResBusy = false
    setImageToolButtonsDisabled(false)
    document.getElementById('image-viewer-superres-bar')?.classList.add('hidden')
    return
  }
  discardPendingEnhancedImage()
}

function confirmSaveViewerSuperRes(): void {
  const arkts = window.__arkts
  if (!superResActive || arkts === undefined) {
    return
  }
  const status = document.getElementById('image-viewer-superres-status')
  const saveButton = document.getElementById('image-viewer-superres-save') as HTMLButtonElement | null
  const cancelButton = document.getElementById('image-viewer-superres-cancel') as HTMLButtonElement | null
  if (saveButton !== null) {
    saveButton.disabled = true
  }
  if (cancelButton !== null) {
    cancelButton.disabled = true
  }
  if (status !== null) {
    status.textContent = '保存中…'
  }
  arkts.confirmSaveEnhancedImage?.(superResRequestId)
}

function handleEnhancedImageSaved(requestId: number, ok: boolean, messageB64: string): void {
  if (requestId !== superResRequestId) {
    return
  }
  const saveButton = document.getElementById('image-viewer-superres-save') as HTMLButtonElement | null
  const cancelButton = document.getElementById('image-viewer-superres-cancel') as HTMLButtonElement | null
  const status = document.getElementById('image-viewer-superres-status')
  if (!ok) {
    if (saveButton !== null) {
      saveButton.disabled = false
    }
    if (cancelButton !== null) {
      cancelButton.disabled = false
    }
    if (status !== null) {
      status.textContent = b64decode(messageB64) || '保存失败，原图与引用未变化'
    }
    return
  }
  superResActive = false
  superResRequestId = -1
  closeImageViewer()
}

function resetPreviewDocument(): void {
  cancelSourceFollow()
  closeImageViewer()
  lastLockedTapTarget = null
  const content = document.getElementById('content') as HTMLElement
  workspaceScrollRestoreGeneration++
  workspaceScrollRestorePending = false
  if (workspaceScrollTimer !== undefined) {
    window.clearTimeout(workspaceScrollTimer)
    workspaceScrollTimer = undefined
  }
  workspaceScrollReportSuppressedUntil = Date.now() + 250
  content.scrollTop = 0
}

const viewer = document.getElementById('image-viewer') as HTMLElement
document.getElementById('image-viewer-close')?.addEventListener('click', closeImageViewer)
viewer.addEventListener('click', (event: MouseEvent) => {
  if (event.target === viewer) {
    closeImageViewer()
  }
})
document.getElementById('image-viewer-ocr')?.addEventListener('click', requestViewerOcr)
document.getElementById('image-viewer-superres')?.addEventListener('click', requestViewerSuperRes)
document.getElementById('image-viewer-ocr-close')?.addEventListener('click', () => {
  document.getElementById('image-viewer-ocr-panel')?.classList.add('hidden')
})
document.getElementById('image-viewer-ocr-copy')?.addEventListener('click', copyViewerOcrText)
document.getElementById('image-viewer-ocr-insert')?.addEventListener('click', insertViewerOcrText)
document.getElementById('image-viewer-superres-save')?.addEventListener('click', confirmSaveViewerSuperRes)
document.getElementById('image-viewer-superres-cancel')?.addEventListener('click', cancelViewerSuperRes)
document.addEventListener('keydown', (event: KeyboardEvent) => {
  if (viewer.classList.contains('hidden')) {
    return
  }
  if (event.key === 'Escape') {
    event.preventDefault()
    closeImageViewer()
  } else if (event.key === 'Tab') {
    const close = document.getElementById('image-viewer-close') as HTMLElement
    const scroll = document.getElementById('image-viewer-scroll') as HTMLElement
    if (event.shiftKey && document.activeElement === close) {
      event.preventDefault()
      scroll.focus()
    } else if (!event.shiftKey && document.activeElement === scroll) {
      event.preventDefault()
      close.focus()
    }
  }
})

function updateImageBounds(): void {
  const content = document.getElementById('content') as HTMLElement
  const height = content.clientHeight
  const ratio = parseFloat(getComputedStyle(document.documentElement)
    .getPropertyValue('--preview-image-max-ratio'))
  if (height > 0 && Number.isFinite(ratio) && ratio > 0) {
    content.style.setProperty('--preview-image-max-height', `${height * ratio}px`)
  }
}

const contentResizeObserver = new ResizeObserver((): void => {
  updateImageBounds()
  invalidateSourceGeometry()
})
const contentElement = document.getElementById('content') as HTMLElement
const previewZoomControls = document.getElementById('preview-zoom-controls') as HTMLElement
const previewZoomSelect = document.getElementById('preview-zoom-select') as HTMLSelectElement
const previewZoomReset = document.getElementById('preview-zoom-reset') as HTMLButtonElement
contentResizeObserver.observe(contentElement)
window.addEventListener('resize', updateImageBounds)

let previewZoomControlsVisible = false
let previewZoomFadeTimer: number | undefined

function previewZoomControlFocused(): boolean {
  return previewZoomControls.contains(document.activeElement)
}

function schedulePreviewZoomFade(): void {
  if (!previewZoomControlsVisible) {
    return
  }
  if (previewZoomFadeTimer !== undefined) {
    window.clearTimeout(previewZoomFadeTimer)
    previewZoomFadeTimer = undefined
  }
  if (previewZoomControlFocused()) {
    previewZoomControls.classList.remove('is-scrolling')
    return
  }
  previewZoomControls.classList.add('is-scrolling')
  previewZoomFadeTimer = window.setTimeout((): void => {
    previewZoomFadeTimer = undefined
    if (!previewZoomControlFocused()) {
      previewZoomControls.classList.remove('is-scrolling')
    }
  }, 900)
}

function setPreviewZoomPercent(value: number, notifyNative: boolean = false): void {
  const percent = normalizePreviewZoomPercent(value)
  document.documentElement.style.setProperty('--preview-scale', String(percent / 100))
  previewZoomSelect.value = String(percent)
  previewZoomReset.hidden = percent === 100
  invalidateSourceGeometry()
  publishLockedBlockAnchor(activeToolbarBlock)
  if (notifyNative) {
    const arkts = window.__arkts
    if (arkts && typeof arkts.onPreviewZoomChange === 'function') {
      arkts.onPreviewZoomChange(percent)
    }
  }
}

function setPreviewZoomControlsVisible(visible: boolean): void {
  previewZoomControlsVisible = visible
  previewZoomControls.hidden = !visible
  previewZoomControls.classList.remove('is-scrolling')
  if (previewZoomFadeTimer !== undefined) {
    window.clearTimeout(previewZoomFadeTimer)
    previewZoomFadeTimer = undefined
  }
}

previewZoomSelect.addEventListener('change', (): void => {
  setPreviewZoomPercent(Number(previewZoomSelect.value), true)
})
previewZoomReset.addEventListener('click', (): void => {
  setPreviewZoomPercent(100, true)
})
previewZoomControls.addEventListener('focusin', (): void => {
  if (previewZoomFadeTimer !== undefined) {
    window.clearTimeout(previewZoomFadeTimer)
    previewZoomFadeTimer = undefined
  }
  previewZoomControls.classList.remove('is-scrolling')
})

let workspaceScrollTimer: number | undefined = undefined
let workspaceScrollRestorePending = false
let workspaceScrollReportSuppressedUntil = 0
let workspaceScrollRestoreGeneration = 0

interface SourceBlockGeometry {
  startLine: number
  endLine: number
  top: number
  height: number
}

interface SourceFollowAnchor {
  line: number
  lineProgress: number
  viewportRatio: number
  atStart: boolean
  atEnd: boolean
}

let sourceBlockGeometry: SourceBlockGeometry[] = []
let sourceGeometryDirty = true
let sourceFollowAnchor: SourceFollowAnchor | null = null
let sourceFollowFrame = 0
let sourceBlockResizeObserver: ResizeObserver | null = null
let workspaceUserScrollIntent = false
let workspaceUserScrollIntentReported = false
let workspaceUserScrollIntentTimer: number | undefined = undefined

function measureSourceBlocks(): void {
  const rootRect = contentElement.getBoundingClientRect()
  const wrappers = contentElement.querySelectorAll('.preview-source-block')
  const measured: SourceBlockGeometry[] = []
  for (let i = 0; i < wrappers.length; i++) {
    const wrapper = wrappers[i] as HTMLElement
    let top = Number.POSITIVE_INFINITY
    let bottom = Number.NEGATIVE_INFINITY
    for (let childIndex = 0; childIndex < wrapper.children.length; childIndex++) {
      const child = wrapper.children[childIndex] as HTMLElement
      const rect = child.getBoundingClientRect()
      if (rect.height > 0) {
        top = Math.min(top, rect.top)
        bottom = Math.max(bottom, rect.bottom)
      }
    }
    if (!Number.isFinite(top) || !Number.isFinite(bottom) || bottom <= top) {
      continue
    }
    const startLine = Number(wrapper.dataset.sourceStartLine)
    const endLine = Number(wrapper.dataset.sourceEndLine)
    if (!Number.isFinite(startLine) || !Number.isFinite(endLine)) {
      continue
    }
    measured.push({
      startLine: startLine,
      endLine: endLine,
      top: top - rootRect.top + contentElement.scrollTop,
      height: bottom - top
    })
  }
  sourceBlockGeometry = measured
  sourceGeometryDirty = false
}

function scheduleSourceFollow(): void {
  if (sourceFollowAnchor === null || sourceFollowFrame !== 0) {
    return
  }
  sourceFollowFrame = window.requestAnimationFrame((): void => {
    sourceFollowFrame = 0
    const anchor = sourceFollowAnchor
    if (anchor === null) {
      return
    }
    if (sourceGeometryDirty) {
      measureSourceBlocks()
    }
    const maxTop = Math.max(0, contentElement.scrollHeight - contentElement.clientHeight)
    const top = sourceScrollTop(sourceBlockGeometry, anchor.line, anchor.lineProgress, anchor.viewportRatio,
      contentElement.clientHeight, maxTop, anchor.atStart, anchor.atEnd)
    if (Math.abs(contentElement.scrollTop - top) <= 1) {
      return
    }
    if (workspaceScrollTimer !== undefined) {
      window.clearTimeout(workspaceScrollTimer)
      workspaceScrollTimer = undefined
    }
    contentElement.scrollTop = top
  })
}

function invalidateSourceGeometry(): void {
  sourceGeometryDirty = true
  scheduleSourceFollow()
}

function observeSourceBlocks(): void {
  if (sourceBlockResizeObserver !== null) {
    sourceBlockResizeObserver.disconnect()
  }
  sourceBlockResizeObserver = new ResizeObserver((): void => {
    invalidateSourceGeometry()
  })
  const children = contentElement.querySelectorAll('.preview-source-block > *')
  for (let i = 0; i < children.length; i++) {
    sourceBlockResizeObserver.observe(children[i])
  }
  sourceGeometryDirty = true
  scheduleSourceFollow()
}

function reportWorkspaceScrollIntent(): void {
  if (workspaceUserScrollIntentReported) {
    return
  }
  workspaceUserScrollIntentReported = true
  sourceFollowAnchor = null
  if (sourceFollowFrame !== 0) {
    window.cancelAnimationFrame(sourceFollowFrame)
    sourceFollowFrame = 0
  }
}

function cancelSourceFollow(): void {
  sourceFollowAnchor = null
  if (sourceFollowFrame !== 0) {
    window.cancelAnimationFrame(sourceFollowFrame)
    sourceFollowFrame = 0
  }
  workspaceUserScrollIntent = false
  workspaceUserScrollIntentReported = false
  if (workspaceUserScrollIntentTimer !== undefined) {
    window.clearTimeout(workspaceUserScrollIntentTimer)
    workspaceUserScrollIntentTimer = undefined
  }
}

function markWorkspaceScrollIntent(event: Event): void {
  if (event.type === 'keydown') {
    const key = (event as KeyboardEvent).key
    if (!['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' '].includes(key)) {
      return
    }
  }
  workspaceUserScrollIntent = true
  workspaceUserScrollIntentReported = false
  if (workspaceUserScrollIntentTimer !== undefined) {
    window.clearTimeout(workspaceUserScrollIntentTimer)
  }
  workspaceUserScrollIntentTimer = window.setTimeout((): void => {
    workspaceUserScrollIntent = false
    workspaceUserScrollIntentReported = false
    workspaceUserScrollIntentTimer = undefined
  }, 500)
}

for (const type of ['wheel', 'touchstart', 'touchmove', 'pointerdown', 'keydown']) {
  contentElement.addEventListener(type, markWorkspaceScrollIntent, { passive: true, capture: true })
}

const sourceMutationObserver = new MutationObserver((records: MutationRecord[]): void => {
  const sourceChildrenChanged: boolean = records.some((record: MutationRecord): boolean => {
    if (record.type !== 'childList') {
      return false
    }
    const target = record.target as Element
    return target === contentElement || target.classList?.contains('preview-source-block') === true
  })
  if (sourceChildrenChanged) {
    observeSourceBlocks()
  } else {
    invalidateSourceGeometry()
  }
})
sourceMutationObserver.observe(contentElement, { childList: true, characterData: true, subtree: true })
window.addEventListener('resize', invalidateSourceGeometry)

contentElement.addEventListener('scroll', (): void => {
  schedulePreviewZoomFade()
  if (workspaceUserScrollIntent && !workspaceUserScrollIntentReported) {
    reportWorkspaceScrollIntent()
  }
  if (workspaceScrollTimer !== undefined) {
    window.clearTimeout(workspaceScrollTimer)
    workspaceScrollTimer = undefined
  }
  if (workspaceScrollRestorePending || Date.now() < workspaceScrollReportSuppressedUntil) {
    return
  }
  workspaceScrollTimer = window.setTimeout((): void => {
    workspaceScrollTimer = undefined
    const arkts = window.__arkts
    if (arkts && typeof arkts.onWorkspaceScroll === 'function') {
      // v2.34 34.4：顺带上报 0–100 阅读进度（第二可选参数，旧消费方可忽略）。
      const maxScroll: number = Math.max(1, contentElement.scrollHeight - contentElement.clientHeight)
      const percent: number = Math.round(Math.min(1, Math.max(0, contentElement.scrollTop / maxScroll)) * 100)
      arkts.onWorkspaceScroll(Math.max(0, contentElement.scrollTop), percent)
    }
  }, 200)
}, { passive: true })

function shareCaptureMetrics(): { scrollHeight: number; viewportHeight: number; viewportWidth: number; scrollTop: number } {
  const content = document.getElementById('content') as HTMLElement
  return {
    scrollHeight: content.scrollHeight,
    viewportHeight: content.clientHeight,
    viewportWidth: content.clientWidth,
    scrollTop: content.scrollTop
  }
}

function shareCaptureDebugInfo(): string {
  try {
    const bodyChildren: string[] = []
    for (let i = 0; i < document.body.children.length; i++) {
      const child = document.body.children[i] as HTMLElement
      const cs = window.getComputedStyle(child)
      bodyChildren.push(`<${child.tagName.toLowerCase()}${child.id ? '#' + child.id : ''} h=${child.offsetHeight} d=${cs.display}>`)
    }
    const content = document.getElementById('content') as HTMLElement
    const contentStyle = window.getComputedStyle(content)
    const vv = window.visualViewport
    return `iw=${window.innerWidth} ih=${window.innerHeight} deCH=${document.documentElement.clientHeight}` +
      ` body=[${bodyChildren.join('')}]` +
      ` cRect=${content.getBoundingClientRect().height.toFixed(1)} cH=${contentStyle.height}` +
      ` padT=${contentStyle.paddingTop} padB=${contentStyle.paddingBottom}` +
      ` vv=${vv ? `${vv.height.toFixed(1)}/${vv.scale}` : 'n/a'} dpr=${window.devicePixelRatio}`
  } catch (error) {
    return `debug-failed:${String(error)}`
  }
}

function sendShareCaptureResult(id: number, errorText: string = ''): void {
  const arkts = window.__arkts
  if (!arkts || typeof arkts.onShareCaptureResult !== 'function') {
    return
  }
  const metrics = shareCaptureMetrics()
  // 临时调试 53.8：附带布局诊断（仅尺寸数值，无笔记内容），定位视口高度漂移后移除
  arkts.onShareCaptureResult(JSON.stringify({
    id: id,
    error: errorText,
    scrollHeight: metrics.scrollHeight,
    viewportHeight: metrics.viewportHeight,
    viewportWidth: metrics.viewportWidth,
    scrollTop: metrics.scrollTop,
    debug: shareCaptureDebugInfo()
  }))
}

const SHARE_CAPTURE_SPACER_ID = 'share-capture-spacer'

/** 53.8：末页补白改用 #content 内部流内 spacer，并归零旧 spacer（重试幂等）。
 * 旧实现把 #content 的 padding-bottom 撑到数百像素：border-box 下内容盒被钳到 0，
 * 盒高下限=上下 padding 之和（710→766），clientHeight 虚增且溢出视口，
 * ArkTS/web 两侧视口不一致 →「长图分段尺寸不足」。spacer 不参与 #content 盒高，
 * clientHeight 恒等于视口，补白只影响 scrollHeight。 */
function resetShareCaptureSpacer(): HTMLElement {
  const content = document.getElementById('content') as HTMLElement
  let spacer = document.getElementById(SHARE_CAPTURE_SPACER_ID)
  if (!spacer) {
    spacer = document.createElement('div')
    spacer.id = SHARE_CAPTURE_SPACER_ID
    content.appendChild(spacer)
  }
  spacer.style.height = '0px'
  return spacer
}

async function waitForLocalImages(root: HTMLElement): Promise<void> {
  const missingImages = root.querySelectorAll<HTMLImageElement>('img[data-share-missing="true"]')
  if (missingImages.length > 0) {
    throw new Error('笔记中的本地图片缺失或无法读取，请补齐附件后重试')
  }
  const images = root.querySelectorAll<HTMLImageElement>('img[data-share-local="true"]')
  for (let i = 0; i < images.length; i++) {
    const image = images[i]
    try {
      await image.decode()
    } catch (error) {
      throw new Error('笔记中的本地图片无法解码，请检查附件后重试')
    }
    if (image.naturalWidth <= 0 || image.naturalHeight <= 0) {
      throw new Error('笔记中的本地图片无法解码，请检查附件后重试')
    }
  }
}

function nextRenderedFrame(): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    requestAnimationFrame((): void => {
      requestAnimationFrame((): void => resolve())
    })
  })
}

function notifyEditableContentChange(): void {
  // v2.34 34.5：沉浸期 editable=false，任务框勾选写回仍需上报原生落盘，故加 immersive 放行；
  // 合成态依旧抑制，避免半成品文本回写。
  if ((!editable && !immersive) || editableComposing) return
  if (editableChangeTimer !== undefined) window.clearTimeout(editableChangeTimer)
  editableChangeTimer = window.setTimeout(() => {
    editableChangeTimer = undefined
    const arkts = window.__arkts
    if (arkts && typeof arkts.onEditableContentChange === 'function') {
      arkts.onEditableContentChange(b64encode(sourceText))
    }
  }, 180)
}

function markdownText(text: string): string {
  return text.replace(/([\\`*_{}\[\]<>#+.!|~])/g, '\\$1')
}

function serializeInline(node: Node): string {
  if (node.nodeType === Node.TEXT_NODE) return markdownText(node.textContent ?? '')
  if (!(node instanceof HTMLElement)) return ''
  if (node.dataset.sourceMarkdown) return node.dataset.sourceMarkdown
  if (node.classList?.contains('fold-toggle')) return ''
  if (node.tagName === 'INPUT') return ''
  if (node.tagName === 'BR') return '  \n'
  const children = Array.from(node.childNodes).map((child) => serializeInline(child)).join('')
  if (node.tagName === 'STRONG' || node.tagName === 'B') return `**${children}**`
  if (node.tagName === 'EM' || node.tagName === 'I') return `*${children}*`
  if (node.tagName === 'DEL' || node.tagName === 'S') return `~~${children}~~`
  return children
}

function serializeList(list: HTMLElement, ordered: boolean): string {
  const items = list.querySelectorAll(':scope > li')
  const rows: string[] = []
  for (let index = 0; index < items.length; index++) {
    const item = items[index]
    const checkbox = item.querySelector(':scope > input[type="checkbox"]') as HTMLInputElement | null
    const nested = item.querySelector(':scope > ul, :scope > ol') as HTMLElement | null
    const clone = item.cloneNode(true) as HTMLElement
    clone.querySelector(':scope > input[type="checkbox"]')?.remove()
    clone.querySelector(':scope > ul, :scope > ol')?.remove()
    const text = serializeInline(clone).trim()
    const marker = checkbox ? (checkbox.checked ? '- [x] ' : '- [ ] ') :
      (ordered ? `${index + 1}. ` : '- ')
    rows.push(marker + text)
    if (nested) {
      rows.push(...serializeList(nested, nested.tagName === 'OL').split('\n').map((line) => '  ' + line))
    }
  }
  return rows.join('\n')
}

function serializeEditedBlock(block: HTMLElement): string {
  const children = Array.from(block.children).filter((child) =>
    !child.classList.contains('preview-edit-hint') && !child.classList.contains('fold-toggle'))
  if (children.length === 0) return serializeInline(block).trim()
  const rendered = children.map((child) => {
    const element = child as HTMLElement
    if (/^H[1-6]$/.test(element.tagName)) {
      return `${'#'.repeat(Number(element.tagName.slice(1)))} ${serializeInline(element).trim()}`
    }
    if (element.tagName === 'UL' || element.tagName === 'OL') {
      return serializeList(element, element.tagName === 'OL')
    }
    if (element.tagName === 'BLOCKQUOTE') {
      return serializeEditedBlock(element).split('\n').map((line) => `> ${line}`).join('\n')
    }
    if (element.tagName === 'P') return serializeInline(element).trim()
    if (element.tagName === 'DIV') return serializeInline(element).trim()
    return serializeInline(element).trim()
  }).filter((text) => text.length > 0)
  return rendered.join('\n\n')
}

/**
 * 2026-12-04 真机反馈：简单模式里对段落（如 "- "，marked 渲染成 <p>）点 ☑/☰/1. 后
 * 杀进程重开，笔记内容被毁成一个字符。根因：段落下没有 li，task/list/ordered 落到
 * execCommand('insertUnorderedList')，Chromium 产出非法嵌套 <p><ul><li>…</li></ul></p>；
 * 随后 replaceSourceBlock → serializeEditedBlock 走 P 分支 serializeInline（无列表/
 * 复选框语义，INPUT→''），复选框丢失、列表拍平、末尾 .trim() 再吞掉尾随空格，
 * "- " 被序列化成 "-"。修复：段落型行元素不再交给 execCommand，手工包成 UL/OL > li
 * （与渲染器产出的列表 DOM 同构），serializeList 才能正确还原源码；
 * 无行元素时的 execCommand 兜底不变；列表项内的同种 toggle-off 见
 * unwrapListItemAsParagraph（2026-12-04 续）。
 */
function wrapElementAsListItem(element: HTMLElement, ordered: boolean): HTMLElement {
  const list = document.createElement(ordered ? 'ol' : 'ul')
  const item = document.createElement('li')
  while (element.firstChild) item.appendChild(element.firstChild)
  list.appendChild(item)
  element.replaceWith(list)
  return item
}

/** 光标所在、可安全包成列表项的行元素：必须在块内，且不是 contenteditable 宿主自身 */
function editableLineElementFor(start: HTMLElement | null, block: HTMLElement): HTMLElement | null {
  if (!start) return null
  const line = start.closest('p, h1, h2, h3, h4, h5, h6, div') as HTMLElement | null
  if (!line || line === block || !block.contains(line)) return null
  if (line.getAttribute('contenteditable') === 'true') return null
  return line
}

/**
 * 2026-12-04 续：光标在列表项内用 ☰/1. 做同种 toggle-off（UL 上点 ☰、OL 上点 1.）时，
 * execCommand 产出「裸文本 + 空 <ul>」的残缺 DOM——裸文本节点不在 block.children 里，
 * serializeEditedBlock 对其视而不见，序列化结果为空串，整块内容被空串覆盖
 * （真机等同把 "- abc" 直接毁成 ""）。修复：同种 toggle-off 不再交给 execCommand，
 * 手工把光标所在项拆成普通段落（复选框不带走、后续项拆进新表），走删标记特征已
 * 验证过的 [UL?, P, UL?] 序列化路径；含嵌套列表的项与嵌套列表内的项仍走 execCommand。
 * 返回拆出的段落，供调用方在 block.focus() 之后把光标放回去（2026-12-05 续）。
 */
function unwrapListItemAsParagraph(list: HTMLElement, item: HTMLElement): HTMLElement {
  const movable: Node[] = []
  for (let index = 0; index < item.childNodes.length; index++) {
    const child = item.childNodes[index]
    if (child instanceof HTMLElement &&
      (child.tagName === 'INPUT' || child.tagName === 'UL' || child.tagName === 'OL')) continue
    movable.push(child)
  }
  const paragraph = document.createElement('p')
  for (let index = 0; index < movable.length; index++) paragraph.appendChild(movable[index])
  const follow = document.createElement(list.tagName)
  let reached = false
  const siblings = Array.from(list.children)
  for (let index = 0; index < siblings.length; index++) {
    const sibling = siblings[index]
    if (sibling === item) {
      reached = true
      continue
    }
    if (reached) follow.appendChild(sibling)
  }
  item.remove()
  const parent = list.parentElement
  if (!parent) return paragraph
  if (list.children.length === 0) list.replaceWith(paragraph)
  else list.after(paragraph)
  if (follow.children.length > 0) paragraph.after(follow)
  if (paragraph.childNodes.length === 0) paragraph.appendChild(document.createElement('br'))
  const selection = window.getSelection()
  if (selection) {
    const range = document.createRange()
    range.setStart(paragraph, 0)
    range.collapse(true)
    selection.removeAllRanges()
    selection.addRange(range)
  }
  return paragraph
}

/**
 * 2026-12-05 真机反馈：简单模式格式栏 ☰/1./☐ 连续按第 2、3 次失灵 —— 无序列表第 3 次
 * 按下不重新生成圆点、任务按钮第 2 次不打勾、第 3 次不取消勾选。根因：applyFormat 末尾的
 * block.focus() 把光标归零到块容器级，selectionchange 随即将这个坏选区存进
 * savedEditableSelection；下一次按键恢复后 start 落在块上，既找不到 <li> 也找不到行元素，
 * 误入 execCommand('insertUnorderedList') 兜底把 UL 拆成裸文本（task 场景还会把块序列化
 * 成 ""，等同数据丢失隐患）。修复：列表/任务类操作记录目标元素，在 block.focus() 之后把
 * 光标放回其中 —— 优先原样恢复操作前的用户选区（其节点只是被搬进新容器、仍然可用），
 * 否则落到元素内首个非空文本节点；坏选区从此不再进入 savedEditableSelection，连续
 * toggle 链路恢复。
 */
function placeCaretInElement(element: HTMLElement): void {
  const selection = window.getSelection()
  if (!selection || !element.isConnected) return
  const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT)
  let first: Node | null = walker.nextNode()
  while (first && (first.textContent ?? '').length === 0) first = walker.nextNode()
  const range = document.createRange()
  if (first) range.setStart(first, 0)
  else range.setStart(element, 0)
  range.collapse(true)
  selection.removeAllRanges()
  selection.addRange(range)
}

function restoreCaretAfterFormat(caretItem: HTMLElement | null, previousRange: Range | null): void {
  if (!caretItem || !caretItem.isConnected) return
  const selection = window.getSelection()
  if (!selection) return
  if (previousRange && caretItem.contains(previousRange.startContainer)) {
    selection.removeAllRanges()
    selection.addRange(previousRange)
    return
  }
  placeCaretInElement(caretItem)
}

/** 异种列表互转（UL↔OL）：整表换标签，嵌套表保持原标签 */
function retagListElement(list: HTMLElement, ordered: boolean): void {
  const replacement = document.createElement(ordered ? 'ol' : 'ul')
  while (list.firstChild) replacement.appendChild(list.firstChild)
  list.replaceWith(replacement)
}

function containsLockedSyntax(block: HTMLElement): boolean {
  const from = Number(block.dataset.sourceFrom)
  const to = Number(block.dataset.sourceTo)
  const raw = Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to >= from
    ? sourceText.slice(from, to) : ''
  return block.textContent?.includes('[[') === true ||
    block.querySelector('a, img, code, pre, details, .callout, .math-error, .mermaid-block, .note-tag') !== null ||
    /%%|\[\^[^\]]+\]|==|\$\$|(?:^|\s)\^[\w-]+\s*$|^\s*:{3,}/m.test(raw)
}

function isSimpleCalloutBodyNode(node: Node): boolean {
  if (node.nodeType === Node.TEXT_NODE) return true
  if (!(node instanceof HTMLElement)) return true
  const tag = node.tagName
  const supported = tag === 'P' || tag === 'DIV' || tag === 'UL' || tag === 'OL' ||
    tag === 'LI' || tag === 'BLOCKQUOTE' || /^H[1-6]$/.test(tag) ||
    ['STRONG', 'B', 'EM', 'I', 'DEL', 'S', 'BR'].includes(tag)
  if (!supported) return false
  return Array.from(node.childNodes).every((child) => isSimpleCalloutBodyNode(child))
}

function canEditCalloutBody(block: HTMLElement, raw: string): boolean {
  const content = block.querySelector('.callout-content')
  const headerEnd = raw.indexOf('\n')
  const body = headerEnd >= 0 ? raw.slice(headerEnd + 1) : ''
  return content !== null && !/%%|\[\^[^\]]+\]|==|\$\$|(?:^|\s)\^[\w-]+\s*$|^\s*:{3,}/m.test(body) &&
    Array.from(content.childNodes).every((child) => isSimpleCalloutBodyNode(child))
}

function editableElementFor(block: HTMLElement): HTMLElement | null {
  if (block.classList.contains('empty')) return block
  const child = block.firstElementChild
  if (!(child instanceof HTMLElement)) return null
  if (/^(P|H[1-6]|UL|OL|BLOCKQUOTE|DIV)$/.test(child.tagName)) return child
  return null
}

function codeElementForBlock(block: HTMLElement): HTMLElement | null {
  const pre = block.querySelector('pre') as HTMLElement | null
  if (!pre) return null
  return pre.querySelector('code') as HTMLElement | null ?? pre
}

function clearCodeBlockToolbar(block: HTMLElement): void {
  const pre = block.querySelector('pre') as HTMLElement | null
  if (!pre) return
  const container = pre.closest('.md-code') as HTMLElement | null
  if (!container) return
  container.querySelector('.md-code-bar')?.remove()
  if (container.classList.contains('mermaid-block')) {
    container.classList.remove('md-code')
  } else if (container.dataset.simpleCodeToolbarWrapper === 'true') {
    container.replaceWith(pre)
  }
}

function attachCodeBlockLanguageButton(block: HTMLElement, pre: HTMLElement, language: string,
  closed: boolean): void {
  let container = pre.closest('.mermaid-block') as HTMLElement | null
  if (container) {
    container.classList.add('md-code')
  } else if (pre.parentElement?.classList.contains('md-code')) {
    container = pre.parentElement
  } else {
    container = document.createElement('div')
    container.className = 'md-code'
    container.dataset.simpleCodeToolbarWrapper = 'true'
    pre.replaceWith(container)
    container.appendChild(pre)
  }

  const bar = document.createElement('div')
  bar.className = 'md-code-bar'
  const languageButton = document.createElement('button')
  languageButton.type = 'button'
  languageButton.className = 'md-code-language'
  languageButton.textContent = `${closed ? (language || '纯文本') : '源码'} ▾`
  languageButton.title = '选择代码语言'
  languageButton.setAttribute('aria-label', `代码块语言：${closed ? (language || '纯文本') : '源码'}`)
  languageButton.addEventListener('click', (event: MouseEvent): void => {
    event.preventDefault()
    event.stopPropagation()
    const payload = publishLockedBlockAnchor(block)
    const arkts = window.__arkts
    if (payload.length > 0 && arkts && typeof arkts.onLockedContentTap === 'function') {
      arkts.onLockedContentTap(payload)
    }
  })
  bar.appendChild(languageButton)

  const copyButton = document.createElement('button')
  copyButton.type = 'button'
  copyButton.className = 'md-code-copy'
  copyButton.textContent = '复制'
  copyButton.title = '复制代码'
  copyButton.setAttribute('aria-label', '复制代码')
  copyButton.addEventListener('click', (event: MouseEvent): void => {
    event.preventDefault()
    event.stopPropagation()
    const target = codeElementForBlock(block)
    if (target) {
      notifyCodeBlockCopyContent(target.textContent ?? '')
    } else {
      notifyCodeBlockCopyFailed()
    }
  })
  bar.appendChild(copyButton)
  container.insertBefore(bar, pre)
}

function notifyBlockEditingState(): void {
  const editing = codeEditSession !== null || tableCellEditSessions.size > 0 ||
    pendingTableSourceEdit !== null
  if (editing === blockEditingNotified) return
  blockEditingNotified = editing
  const arkts = window.__arkts
  if (arkts && typeof arkts.onCodeBlockEditingChange === 'function') {
    arkts.onCodeBlockEditingChange(editing)
  }
}

function notifyCodeBlockCopyContent(content: string): void {
  const arkts = window.__arkts
  if (arkts && typeof arkts.onCopyCodeBlockContent === 'function') {
    arkts.onCopyCodeBlockContent(b64encode(content))
  } else {
    notifyCodeBlockCopyFailed()
  }
}

function notifyCodeBlockCopyFailed(): void {
  const arkts = window.__arkts
  if (arkts && typeof arkts.onCodeBlockCopyFailed === 'function') {
    arkts.onCodeBlockCopyFailed()
  }
}

function notifyCodeEditWaiters(): void {
  if (pendingCodeEdit !== null || pendingTableCellEdit !== null || pendingTableSourceEdit !== null ||
    (codeEditSession !== null && codeEditSession.pendingText !== codeEditSession.committedText) ||
    Array.from(tableCellEditSessions.values()).some((session) => session.dirty)) {
    return
  }
  const waiters = codeEditFlushWaiters.splice(0)
  for (const id of waiters) postEditableContent(id)
}

function postEditableContent(id: number): void {
  const arkts = window.__arkts
  if (arkts && typeof arkts.onEditableContent === 'function') {
    arkts.onEditableContent(id, b64encode(sourceText))
  }
}

function finishCodeEditSession(session: CodeEditSession): void {
  if (codeEditSession !== session || session.inFlight ||
    session.pendingText !== session.committedText || !session.exiting) {
    return
  }
  codeEditSession = null
  notifyBlockEditingState()
  notifyCodeEditWaiters()
  drainBlockSourceEdits()
}

function applyCodeSourcePatch(patch: PendingCodeEdit): boolean {
  if (sourceText.slice(patch.from, patch.to) !== patch.expected) return false
  const delta = patch.replacement.length - (patch.to - patch.from)
  sourceText = sourceText.slice(0, patch.from) + patch.replacement + sourceText.slice(patch.to)
  const blocks = contentElement.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    const from = Number(block.dataset.sourceFrom)
    const to = Number(block.dataset.sourceTo)
    if (!Number.isInteger(from) || !Number.isInteger(to)) continue
    if (block === patch.block) {
      block.dataset.sourceTo = String(to + delta)
    } else if (from >= patch.to) {
      block.dataset.sourceFrom = String(from + delta)
      block.dataset.sourceTo = String(to + delta)
    }
  }
  return true
}

function applyTableSourcePatch(patch: PendingTableSourceEdit): boolean {
  if (patch.generation !== contentGeneration || !patch.block.isConnected ||
    sourceText.slice(patch.from, patch.to) !== patch.expected) return false
  const delta = patch.replacement.length - (patch.to - patch.from)
  sourceText = sourceText.slice(0, patch.from) + patch.replacement + sourceText.slice(patch.to)
  const blocks = contentElement.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    const from = Number(block.dataset.sourceFrom)
    const to = Number(block.dataset.sourceTo)
    if (!Number.isInteger(from) || !Number.isInteger(to)) continue
    if (block === patch.block && patch.updateBlockRange) {
      block.dataset.sourceTo = String(patch.from + patch.replacement.length)
    } else if (from >= patch.to) {
      block.dataset.sourceFrom = String(from + delta)
      block.dataset.sourceTo = String(to + delta)
    }
  }
  savedEditableSelection = null
  return true
}

function setTableEditHint(block: HTMLElement, message: string): void {
  block.querySelector('[data-simple-table-hint="true"]')?.remove()
  const hint = document.createElement('span')
  hint.className = 'preview-edit-hint'
  hint.dataset.simpleTableHint = 'true'
  hint.textContent = message
  block.appendChild(hint)
}

function annotateTableCells(block: HTMLElement, tableSource: string, sourceFrom: number,
  enableEdit: boolean): boolean {
  const tableElement = block.querySelector('table') as HTMLTableElement | null
  const model = parseTableSource(tableSource)
  const domRows = tableElement ? Array.from(tableElement.querySelectorAll('tr')) : []
  const modelRows = model ? [model.header, ...model.rows] : []
  if (!tableElement || !model || domRows.length !== modelRows.length ||
    domRows.some((row, index) => row.cells.length !== modelRows[index].length)) {
    block.dataset.editLocked = 'true'
    block.dataset.tableStructureEditable = 'false'
    block.dataset.tableRows = '0'
    block.dataset.tableColumns = '0'
    block.setAttribute('aria-label', '表格结构不规范，请在专业模式编辑')
    if (tableElement) {
      for (const cell of Array.from(tableElement.querySelectorAll('th,td'))) {
        const element = cell as HTMLElement
        element.removeAttribute('contenteditable')
        element.removeAttribute('aria-label')
        delete element.dataset.simpleTableCell
        delete element.dataset.simpleTableEditable
        delete element.dataset.cellSourceFrom
        delete element.dataset.cellSourceTo
        delete element.dataset.cellSource
      }
    }
    setTableEditHint(block, '表格结构不规范，请在专业模式编辑')
    return false
  }

  let hasReadOnlyCells = false
  let hasEditableCells = false
  block.dataset.tableStructureEditable = 'true'
  block.dataset.tableRows = String(modelRows.length)
  block.dataset.tableColumns = String(modelRows[0]?.length ?? 0)
  const activeRow = Number(block.dataset.tableActiveRow)
  const activeColumn = Number(block.dataset.tableActiveColumn)
  if (!Number.isInteger(activeRow) || activeRow < 0 || activeRow >= modelRows.length) {
    block.dataset.tableActiveRow = '0'
  }
  if (!Number.isInteger(activeColumn) || activeColumn < 0 ||
    activeColumn >= (modelRows[0]?.length ?? 0)) {
    block.dataset.tableActiveColumn = '0'
  }
  for (let rowIndex = 0; rowIndex < modelRows.length; rowIndex++) {
    const cells = Array.from(domRows[rowIndex].cells)
    for (let columnIndex = 0; columnIndex < modelRows[rowIndex].length; columnIndex++) {
      const cell = modelRows[rowIndex][columnIndex]
      const element = cells[columnIndex] as HTMLElement
      const editableCell = enableEdit && cell.editable
      hasEditableCells ||= editableCell
      element.dataset.simpleTableCell = 'true'
      element.dataset.simpleTableEditable = String(editableCell)
      element.dataset.cellSourceFrom = String(sourceFrom + cell.from)
      element.dataset.cellSourceTo = String(sourceFrom + cell.to)
      element.dataset.cellSource = cell.source
      element.dataset.tableRow = String(rowIndex)
      element.dataset.tableColumn = String(columnIndex)
      element.setAttribute('aria-label', editableCell
        ? `编辑表格第 ${rowIndex + 1} 行第 ${columnIndex + 1} 列`
        : '此单元格含复杂语法，请在专业模式编辑')
      if (editableCell) {
        element.setAttribute('contenteditable', 'true')
        element.removeAttribute('tabindex')
        element.spellcheck = false
      } else {
        element.removeAttribute('contenteditable')
        element.tabIndex = 0
        hasReadOnlyCells = true
      }
    }
  }

  block.dataset.editLocked = String(!hasEditableCells)
  block.setAttribute('aria-label', hasReadOnlyCells
    ? (hasEditableCells ? '部分表格单元格请在专业模式编辑' : '表格请在专业模式编辑')
    : '可编辑表格')
  if (hasReadOnlyCells) setTableEditHint(block, '复杂单元格请在专业模式编辑')
  else block.querySelector('[data-simple-table-hint="true"]')?.remove()
  return true
}

function applyTableCellSourcePatch(patch: PendingTableCellEdit): boolean {
  const blockFrom = Number(patch.block.dataset.sourceFrom)
  const blockTo = Number(patch.block.dataset.sourceTo)
  if (!Number.isInteger(blockFrom) || !Number.isInteger(blockTo) ||
    blockFrom < 0 || blockTo < blockFrom || blockTo > sourceText.length ||
    patch.from < blockFrom || patch.to > blockTo) return false
  const tableSource = sourceText.slice(blockFrom, blockTo)
  const updatedTable = replaceTableCellSource(tableSource, patch.from - blockFrom,
    patch.to - blockFrom, patch.expected, patch.replacement)
  if (updatedTable === null) return false

  const delta = updatedTable.length - tableSource.length
  sourceText = sourceText.slice(0, blockFrom) + updatedTable + sourceText.slice(blockTo)
  for (const session of tableCellEditSessions.values()) {
    if (session.target === patch.session.target) {
      session.from = patch.from
      session.to = patch.from + patch.replacement.length
      session.expected = patch.replacement
    } else if (session.from >= patch.to) {
      session.from += delta
      session.to += delta
    }
  }
  const blocks = contentElement.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    const from = Number(block.dataset.sourceFrom)
    const to = Number(block.dataset.sourceTo)
    if (!Number.isInteger(from) || !Number.isInteger(to)) continue
    if (block === patch.block) {
      block.dataset.sourceTo = String(to + delta)
    } else if (from >= blockTo) {
      block.dataset.sourceFrom = String(from + delta)
      block.dataset.sourceTo = String(to + delta)
    }
  }
  if (!editable) return true
  return annotateTableCells(patch.block, updatedTable, blockFrom, true)
}

function finishTableCellEditSession(session: TableCellEditSession): void {
  if (tableCellEditSessions.get(session.target) !== session || pendingTableCellEdit?.session === session ||
    session.dirty || !session.exiting) return
  tableCellEditSessions.delete(session.target)
  if (tableCellEditSession === session) tableCellEditSession = null
  notifyBlockEditingState()
  notifyCodeEditWaiters()
}

function submitTableCellEdit(session: TableCellEditSession): void {
  if (tableCellEditSessions.get(session.target) !== session || pendingCodeEdit !== null ||
    pendingTableCellEdit !== null || pendingTableSourceEdit !== null ||
    editableComposing || !session.dirty) return
  const from = session.from
  const to = session.to
  const expected = session.expected
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) {
    session.target.innerHTML = session.committedHtml
    session.dirty = false
    session.exiting = true
    finishTableCellEditSession(session)
    notifyCodeEditWaiters()
    return
  }
  if (expected === session.pendingSource) {
    session.committedHtml = session.pendingHtml
    session.dirty = false
    finishTableCellEditSession(session)
    notifyCodeEditWaiters()
    return
  }
  const id = nextCodeEditId++
  const request: PendingTableCellEdit = {
    id,
    from,
    to,
    expected,
    replacement: session.pendingSource,
    html: session.pendingHtml,
    block: session.block,
    session
  }
  pendingTableCellEdit = request
  const arkts = window.__arkts
  if (!arkts || typeof arkts.onCodeBlockEdit !== 'function') {
    api.completeCodeBlockEdit(id, false)
    return
  }
  try {
    arkts.onCodeBlockEdit(id, request.from, request.to, b64encode(request.expected),
      b64encode(request.replacement), 'input.type')
  } catch {
    api.completeCodeBlockEdit(id, false)
  }
}

function notifyTableActionMessage(message: string): void {
  if (message.length === 0) return
  const arkts = window.__arkts
  if (arkts && typeof arkts.onTableActionMessage === 'function') {
    arkts.onTableActionMessage(b64encode(message))
  }
}

function dispatchTableSourceEdit(edit: PendingTableSourceEdit): void {
  pendingTableSourceEdit = edit
  notifyBlockEditingState()
  const arkts = window.__arkts
  if (!arkts || typeof arkts.onCodeBlockEdit !== 'function') {
    api.completeCodeBlockEdit(edit.id, false)
    return
  }
  try {
    arkts.onCodeBlockEdit(edit.id, edit.from, edit.to, b64encode(edit.expected),
      b64encode(edit.replacement), 'input', true, true, edit.showUndo,
      b64encode(edit.undoMessage), edit.focusFrom, edit.focusTo, edit.focusRow, edit.focusColumn)
  } catch {
    api.completeCodeBlockEdit(edit.id, false)
  }
}

function drainQueuedTableEdit(): void {
  if (pendingTableSourceEdit !== null || pendingCodeEdit !== null ||
    pendingTableCellEdit !== null || editableComposing) return
  const action = queuedTableEdits.shift()
  if (!action) return
  if (action.generation !== contentGeneration || !action.block.isConnected ||
    (action.kind === 'structure'
      ? action.block.dataset.sourceType !== 'table'
      : action.block.dataset.sourceType === 'table')) {
    notifyTableActionMessage('表格目标已变化，未应用操作')
    return
  }

  let from = Number(action.block.dataset.sourceFrom)
  let to = Number(action.block.dataset.sourceTo)
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 ||
    to < from || to > sourceText.length) {
    notifyTableActionMessage('表格目标已变化，未应用操作')
    return
  }
  const blockSource = sourceText.slice(from, to)
  let patch: { from: number; to: number; expected: string; replacement: string } | null = null
  let focusFrom = from
  let focusTo = from
  let focusRow = 0
  let focusColumn = 0
  let updateBlockRange = true
  let showUndo = action.showUndo
  let undoMessage = action.undoMessage

  if (action.kind === 'structure') {
    if (action.block.dataset.tableStructureEditable !== 'true') {
      notifyTableActionMessage('表格结构不规范，未应用操作')
      return
    }
    const result = applyTableStructureOperation(blockSource, {
      type: action.type,
      side: action.side,
      row: action.row,
      column: action.column
    })
    if (result === null) {
      notifyTableActionMessage('表格结构不规范，未应用操作')
      return
    }
    if (result.error.length > 0) {
      notifyTableActionMessage(result.error)
      return
    }
    if (result.source === null) return
    patch = { from, to, expected: blockSource, replacement: result.source }
    focusTo = from + result.source.length
    focusRow = result.selection.row
    focusColumn = result.selection.column
  } else {
    const lineEnding = sourceText.includes('\r\n') ? '\r\n' : '\n'
    const normalizedTable = action.tableSource.replace(/\n/g, lineEnding)
    patch = tableInsertionPatch(sourceText, from, to, blockSource, normalizedTable, lineEnding)
    if (patch === null) {
      notifyTableActionMessage('插入位置已变化，未应用操作')
      return
    }
    focusFrom = patch.from + (patch.expected.length === 0 ? lineEnding.length * 2 : 0)
    focusTo = focusFrom + normalizedTable.length
    focusRow = action.focusRow
    focusColumn = action.focusColumn
    updateBlockRange = patch.from === from && patch.to === to
  }

  if (patch === null || sourceText.slice(patch.from, patch.to) !== patch.expected) {
    notifyTableActionMessage('表格目标已变化，未应用操作')
    return
  }
  const edit: PendingTableSourceEdit = {
    id: nextCodeEditId++,
    generation: contentGeneration,
    from: patch.from,
    to: patch.to,
    expected: patch.expected,
    replacement: patch.replacement,
    block: action.block,
    focusFrom,
    focusTo,
    focusRow,
    focusColumn,
    showUndo,
    undoMessage,
    updateBlockRange
  }
  dispatchTableSourceEdit(edit)
}

function queueTableEdit(action: QueuedTableEdit): boolean {
  if (!editable || editableComposing || pendingTableSourceEdit !== null ||
    queuedTableEdits.length > 0) return false
  queuedTableEdits.push(action)
  if (codeEditSession !== null) {
    codeEditSession.exiting = true
  }
  for (const session of tableCellEditSessions.values()) {
    if (session === tableCellEditSession && session.target.isConnected) captureTableCellEdit(session)
    session.exiting = true
  }
  drainBlockSourceEdits()
  return true
}

function queueTableStructureOperation(type: string, side: string, row: number, column: number,
  from: number, to: number, showUndo = false, undoMessage = ''): void {
  if (type !== 'insertRow' && type !== 'insertColumn' &&
    type !== 'deleteRow' && type !== 'deleteColumn') return
  const block = Array.from(contentElement.querySelectorAll('.preview-source-block'))
    .find((candidate) => Number((candidate as HTMLElement).dataset.sourceFrom) === from &&
      Number((candidate as HTMLElement).dataset.sourceTo) === to) as HTMLElement | undefined
  if (!block || block.dataset.sourceType !== 'table' ||
    block.dataset.tableStructureEditable !== 'true' ||
    !queueTableEdit({
      kind: 'structure',
      generation: contentGeneration,
      block,
      type,
      side,
      row,
      column,
      showUndo,
      undoMessage
    })) {
    notifyTableActionMessage('表格正在更新，请稍后重试')
  }
}

function queueTableInsertion(block: HTMLElement, tableSource: string, rows: number, columns: number,
  showUndo: boolean, undoMessage: string): boolean {
  return queueTableEdit({
    kind: 'insert',
    generation: contentGeneration,
    block,
    tableSource,
    focusRow: 0,
    focusColumn: 0,
    showUndo,
    undoMessage: showUndo ? `已转为表格（${rows} 行 × ${columns} 列）` : undoMessage
  })
}

function drainBlockSourceEdits(): void {
  if (pendingCodeEdit !== null || pendingTableCellEdit !== null ||
    pendingTableSourceEdit !== null || editableComposing) return
  if (codeEditSession !== null &&
    (codeEditSession.pendingText !== codeEditSession.committedText || codeEditSession.exiting)) {
    submitCodeBodyEdit(codeEditSession)
    if (pendingCodeEdit !== null) return
  }
  for (const session of tableCellEditSessions.values()) {
    if (session.dirty) {
      submitTableCellEdit(session)
      if (pendingTableCellEdit !== null) return
    } else if (session.exiting) {
      finishTableCellEditSession(session)
    }
  }
  drainQueuedTableEdit()
}

function startTableCellEditSession(target: HTMLElement): void {
  const block = sourceBlockForNode(target)
  if (!block || target.dataset.simpleTableEditable !== 'true' || !target.isContentEditable) return
  const existing = tableCellEditSessions.get(target)
  if (existing) {
    existing.exiting = false
    tableCellEditSession = existing
    return
  }
  if (codeEditSession !== null) {
    codeEditSession.exiting = true
    drainBlockSourceEdits()
  }
  if (tableCellEditSession !== null) {
    tableCellEditSession.exiting = true
    drainBlockSourceEdits()
  }
  const session: TableCellEditSession = {
    block,
    target,
    from: Number(target.dataset.cellSourceFrom),
    to: Number(target.dataset.cellSourceTo),
    expected: target.dataset.cellSource ?? '',
    committedHtml: target.innerHTML,
    pendingHtml: target.innerHTML,
    pendingSource: target.dataset.cellSource ?? '',
    dirty: false,
    exiting: false
  }
  tableCellEditSessions.set(target, session)
  tableCellEditSession = session
  notifyBlockEditingState()
}

function captureTableCellEdit(session: TableCellEditSession): void {
  session.pendingHtml = session.target.innerHTML
  session.pendingSource = serializeTableCellContent(session.target)
  session.dirty = session.pendingHtml !== session.committedHtml
}

function updateTableCellEditSessionFromDom(target: HTMLElement): void {
  const session = tableCellEditSessions.get(target)
  if (!session) return
  captureTableCellEdit(session)
  tableCellEditSessions.delete(target)
  tableCellEditSessions.set(target, session)
  drainBlockSourceEdits()
}

function preventTableNavigationDuringComposition(event: KeyboardEvent): boolean {
  if (!editableComposing && !event.isComposing) return false
  if (event.key === 'Tab' || event.key === 'Enter') event.preventDefault()
  return true
}

function navigateTableCell(event: KeyboardEvent, cell: HTMLElement): boolean {
  if (preventTableNavigationDuringComposition(event)) return true
  if (cell.dataset.simpleTableEditable !== 'true') return false
  const table = cell.closest('table') as HTMLTableElement | null
  if (event.key === 'Enter') {
    event.preventDefault()
    const row = Number(cell.dataset.tableRow)
    const column = Number(cell.dataset.tableColumn)
    const next = table?.rows[row + 1]?.cells[column] as HTMLElement | undefined
    if (next) next.focus()
    return true
  }
  if (event.key !== 'Tab') return false
  const editableCells = table?.querySelectorAll('[data-simple-table-editable="true"]') ?? []
  const cells = Array.from(editableCells) as HTMLElement[]
  const nextIndex = cells.indexOf(cell) + (event.shiftKey ? -1 : 1)
  event.preventDefault()
  if (nextIndex >= 0 && nextIndex < cells.length) cells[nextIndex].focus()
  else if (nextIndex >= cells.length && !event.shiftKey && table?.rows.length) {
    const lastRow = table.rows[table.rows.length - 1]
    const lastCell = lastRow.cells[lastRow.cells.length - 1]
    if (lastCell === cell) {
      const block = sourceBlockForNode(cell)
      if (block) {
        queueTableStructureOperation('insertRow', 'down', Number(cell.dataset.tableRow),
            0, Number(block.dataset.sourceFrom), Number(block.dataset.sourceTo))
      }
    }
  }
  return true
}

function submitCodeBodyEdit(session: CodeEditSession): void {
  if (codeEditSession !== session || session.inFlight || pendingTableCellEdit !== null ||
    pendingTableSourceEdit !== null || pendingCodeEdit !== null || editableComposing) return
  if (session.pendingText === session.committedText) {
    finishCodeEditSession(session)
    notifyCodeEditWaiters()
    return
  }
  const from = Number(session.block.dataset.sourceFrom)
  const to = Number(session.block.dataset.sourceTo)
  const patch = prepareCodeBodyEdit(sourceText, from, to, session.pendingText)
  if (!patch) {
    session.target.textContent = session.committedText
    session.pendingText = session.committedText
    session.exiting = true
    finishCodeEditSession(session)
    notifyCodeEditWaiters()
    return
  }
  const id = nextCodeEditId++
  const request: PendingCodeEdit = {
    id,
    from: patch.from,
    to: patch.to,
    expected: patch.expected,
    replacement: patch.replacement,
    bodyText: session.pendingText,
    block: session.block,
    session
  }
  session.inFlight = true
  pendingCodeEdit = request
  const arkts = window.__arkts
  if (!arkts || typeof arkts.onCodeBlockEdit !== 'function') {
    api.completeCodeBlockEdit(id, false)
    return
  }
  try {
    arkts.onCodeBlockEdit(id, request.from, request.to, b64encode(request.expected),
      b64encode(request.replacement), 'input.type')
  } catch {
    api.completeCodeBlockEdit(id, false)
  }
}

function startCodeEditSession(target: HTMLElement): void {
  const block = sourceBlockForNode(target)
  if (!block || target.dataset.simpleCodeEditable !== 'true') return
  if (codeEditSession?.target === target) return
  if (tableCellEditSession !== null) {
    tableCellEditSession.exiting = true
    drainBlockSourceEdits()
  }
  if (codeEditSession !== null) {
    codeEditSession.exiting = true
    drainBlockSourceEdits()
  }
  const text = target.textContent ?? ''
  codeEditSession = {
    block,
    target,
    committedText: text,
    pendingText: text,
    inFlight: false,
    exiting: false
  }
  notifyBlockEditingState()
}

function updateCodeEditSessionFromDom(target: HTMLElement): void {
  const session = codeEditSession
  if (!session || session.target !== target) return
  session.pendingText = target.textContent ?? ''
  drainBlockSourceEdits()
}

function insertPlainTextAtSelection(target: HTMLElement, text: string): boolean {
  const selection = window.getSelection()
  if (!selection || selection.rangeCount === 0) return false
  const range = selection.getRangeAt(0)
  if (!target.contains(range.startContainer) || !target.contains(range.endContainer)) return false
  range.deleteContents()
  const node = document.createTextNode(text)
  range.insertNode(node)
  range.setStartAfter(node)
  range.collapse(true)
  selection.removeAllRanges()
  selection.addRange(range)
  if (target.dataset.simpleTableCell === 'true') updateTableCellEditSessionFromDom(target)
  else updateCodeEditSessionFromDom(target)
  return true
}

function resetCodeEditSession(): void {
  codeEditSession = null
  tableCellEditSession = null
  tableCellEditSessions.clear()
  pendingTableCellEdit = null
  pendingTableSourceEdit = null
  queuedTableEdits.length = 0
  blockEditingNotified = true
  notifyBlockEditingState()
}

function sourceBlockForNode(node: Node | null): HTMLElement | null {
  const element = node instanceof HTMLElement ? node : node?.parentElement
  return element?.closest('.preview-source-block, .empty[data-source-from]') as HTMLElement | null;
}

function annotateInlineItems(block: HTMLElement, source: {
  inlineItems?: Array<{ index: number; type: string; from: number; to: number }>;
  inlineSafe?: boolean;
}): void {
  const items = source.inlineItems ?? []
  block.dataset.inlineItemsReady = 'false'
  block.dataset.inlineSafe = String(source.inlineSafe === true)
  if (source.inlineSafe !== true || items.length === 0) return
  const candidates: Record<string, HTMLElement[]> = {
    link: Array.from(block.querySelectorAll('a:not([data-footnote-reference])')),
    image: Array.from(block.querySelectorAll('img')),
    inlinecode: Array.from(block.querySelectorAll('code')).filter((node) => node.closest('pre') === null),
    mathInline: Array.from(block.querySelectorAll('.katex'))
      .filter((node) => node.closest('.katex-display') === null),
    footnoteRef: Array.from(block.querySelectorAll('[data-footnote-reference]'))
  }
  const cursors: Record<string, number> = {
    link: 0, image: 0, inlinecode: 0, mathInline: 0, footnoteRef: 0
  }
  const targets: Array<{ node: HTMLElement; item: { index: number; type: string; from: number; to: number } }> = []
  for (const item of items) {
    const nodes = candidates[item.type]
    const target = nodes?.[cursors[item.type]]
    if (!target || !Number.isInteger(item.from) || !Number.isInteger(item.to) || item.to <= item.from) return
    cursors[item.type]++
    targets.push({ node: target, item })
  }
  for (const [type, nodes] of Object.entries(candidates)) {
    if (cursors[type] !== nodes.length) return
  }
  for (const entry of targets) {
    const { node, item } = entry
    const type = item.type === 'link' &&
      (node as HTMLAnchorElement).getAttribute('href')?.indexOf('#wikilink:') === 0
      ? 'wikilink' : item.type
    node.dataset.previewInlineIndex = String(item.index)
    node.dataset.previewInlineType = type
    node.dataset.previewInlineFrom = String(item.from)
    node.dataset.previewInlineTo = String(item.to)
  }
  block.dataset.inlineItemsReady = 'true'
}

function setActiveLockedBlocks(root: HTMLElement, selected: HTMLElement[]): void {
  const activeBlocks = root.querySelectorAll('.preview-source-block.simple-block-active')
  for (let index = 0; index < activeBlocks.length; index++) {
    const block = activeBlocks[index] as HTMLElement
    if (!selected.includes(block)) block.classList.remove('simple-block-active')
  }
  for (const block of selected) {
    block.classList.add('simple-block-active')
  }
}

/**
 * 取块的视觉矩形。`.preview-source-block` 是 display:contents（v0.9 起保证块间排版
 * 与无包裹层一致），自身无盒模型，getBoundingClientRect() 全 0 —— 直接用会让
 * lockedBlockAnchor 的 rect 校验永远失败（表格浮条因此从未弹出，v1.14 EM-C4 未验出）。
 * 此时退回取内容子元素盒子的并集；块有盒子（contenteditable 宿主等）时行为不变。
 */
function visualBlockRect(block: HTMLElement | null): DOMRect | null {
  if (!block) {
    return null
  }
  const rect = block.getBoundingClientRect()
  if (rect.width > 0 || rect.height > 0) {
    return rect
  }
  let left = Number.POSITIVE_INFINITY
  let top = Number.POSITIVE_INFINITY
  let right = Number.NEGATIVE_INFINITY
  let bottom = Number.NEGATIVE_INFINITY
  const children = block.children
  for (let index = 0; index < children.length; index++) {
    const childRect = (children[index] as Element).getBoundingClientRect()
    if (childRect.width <= 0 && childRect.height <= 0) {
      continue
    }
    left = Math.min(left, childRect.left)
    top = Math.min(top, childRect.top)
    right = Math.max(right, childRect.right)
    bottom = Math.max(bottom, childRect.bottom)
  }
  if (left === Number.POSITIVE_INFINITY || right <= left || bottom <= top) {
    return null
  }
  return DOMRect.fromRect({
    x: left,
    y: top,
    width: right - left,
    height: bottom - top
  })
}

function publishLockedBlockAnchor(block: HTMLElement | null): string {
  activeToolbarBlock = block
  if (block?.dataset.sourceType === 'table') {
    const selection = window.getSelection()
    const focusNode = selection?.focusNode ?? selection?.anchorNode
    let activeCell = focusNode instanceof HTMLElement
      ? focusNode.closest('[data-simple-table-cell="true"]') as HTMLElement | null
      : focusNode?.parentElement?.closest('[data-simple-table-cell="true"]') as HTMLElement | null
    if (!activeCell || sourceBlockForNode(activeCell) !== block) {
      const savedNode = savedEditableSelection?.focusNode ?? savedEditableSelection?.startContainer ?? null
      activeCell = savedNode instanceof HTMLElement
        ? savedNode.closest('[data-simple-table-cell="true"]') as HTMLElement | null
        : savedNode?.parentElement?.closest('[data-simple-table-cell="true"]') as HTMLElement | null
    }
    if (activeCell && sourceBlockForNode(activeCell) === block) {
      block.dataset.tableActiveRow = activeCell.dataset.tableRow ?? '0'
      block.dataset.tableActiveColumn = activeCell.dataset.tableColumn ?? '0'
    }
  }
  // v1.50 50.1：表格浮条锚定活动单元格——结构可编辑表格优先用活动 cell 的 rect，
  // 浮条跟随被点 cell；cell 无效或完全滚出视口（lockedBlockAnchor 校验失败）时
  // 回退整块矩形，行为不劣于 v1.46 46.12（整表居中）。非表格块不受影响。
  const cellRect = activeTableCellRect(block)
  const rect = cellRect ?? visualBlockRect(block)
  let anchor = rect ? lockedBlockAnchor(block, rect, window.innerWidth, window.innerHeight) : null
  if (anchor === null && cellRect !== null) {
    const blockRect = visualBlockRect(block)
    anchor = blockRect
      ? lockedBlockAnchor(block, blockRect, window.innerWidth, window.innerHeight)
      : null
  }
  const payload = anchor ? JSON.stringify(anchor) : ''
  const arkts = window.__arkts
  if (arkts && typeof arkts.onLockedBlockSelection === 'function') {
    arkts.onLockedBlockSelection(payload)
  }
  return payload
}

function focusLockedBlock(from: number, to: number): void {
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) return
  const blocks = contentElement.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    if (Number(block.dataset.sourceFrom) !== from || Number(block.dataset.sourceTo) !== to) continue
    block.setAttribute('tabindex', '-1')
    block.focus({ preventScroll: true })
    if (savedEditableSelection && block.contains(savedEditableSelection.commonAncestorContainer)) {
      const selection = window.getSelection()
      if (selection) {
        selection.removeAllRanges()
        selection.addRange(savedEditableSelection)
      }
    }
    return
  }
}

// v2.34 34.4：沉浸阅读「编辑」退出时聚焦首个可编辑块。跳过隐藏 / 未渲染的候选，
// 只认简单模式已挂 contenteditable 的元素（正文块 / 提示块正文 / 代码块），表格
// 结构复杂不作为「首个块」目标。聚焦后光标置于块首并滚动到可视区。
function focusFirstEditableBlock(): void {
  if (!editable) return
  const candidates = contentElement.querySelectorAll(
    '[contenteditable="true"], [contenteditable="plaintext-only"]'
  )
  for (let index = 0; index < candidates.length; index++) {
    const target = candidates[index] as HTMLElement
    if (!target.isConnected || target.hidden || target.getClientRects().length === 0) continue
    if (target.closest('[data-simple-table-cell="true"]')) continue
    target.focus({ preventScroll: true })
    const selection = window.getSelection()
    if (selection) {
      const range = document.createRange()
      range.selectNodeContents(target)
      range.collapse(true)
      selection.removeAllRanges()
      selection.addRange(range)
      savedEditableSelection = range.cloneRange()
    }
    target.scrollIntoView({ block: 'start' })
    return
  }
}

function focusTableCellAtSource(from: number, rowIndex: number, columnIndex: number): void {
  if (!Number.isInteger(from) || !Number.isInteger(rowIndex) || !Number.isInteger(columnIndex)) return
  const blocks = contentElement.querySelectorAll('.preview-source-block[data-source-type="table"]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    if (Number(block.dataset.sourceFrom) !== from) continue
    const table = block.querySelector('table') as HTMLTableElement | null
    const row = table?.rows[rowIndex]
    const cell = row?.cells[columnIndex] as HTMLElement | undefined
    if (!cell) return
    block.dataset.tableActiveRow = String(rowIndex)
    block.dataset.tableActiveColumn = String(columnIndex)
    cell.focus({ preventScroll: true })
    const selection = window.getSelection()
    if (selection) {
      const range = document.createRange()
      range.selectNodeContents(cell)
      range.collapse(true)
      selection.removeAllRanges()
      selection.addRange(range)
      savedEditableSelection = range.cloneRange()
    }
    publishLockedBlockAnchor(block)
    return
  }
}

function activateLockedContent(from: number, to: number, inlineIndex: number = -1): void {
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) return
  const blocks = contentElement.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    if (Number(block.dataset.sourceFrom) !== from || Number(block.dataset.sourceTo) !== to) continue
    let target: HTMLElement | null = null
    if (Number.isInteger(inlineIndex) && inlineIndex >= 0) {
      const items = block.querySelectorAll('[data-preview-inline-index]')
      for (let itemIndex = 0; itemIndex < items.length; itemIndex++) {
        const item = items[itemIndex] as HTMLElement
        if (Number(item.dataset.previewInlineIndex) === inlineIndex) {
          target = item
          break
        }
      }
      if (!target) return
    } else {
      target = lastLockedTapTarget && block.contains(lastLockedTapTarget)
        ? lastLockedTapTarget
        : block.querySelector('a, img') as HTMLElement | null
    }
    if (!target) return
    if (target.tagName === 'IMG') {
      openImage(target as HTMLImageElement)
      return
    }
    replayingLockedTap = true
    try {
      target.click()
    } finally {
      replayingLockedTap = false
    }
    return
  }
}

function configureEditableBlocks(root: HTMLElement, bodyOffset: number): void {
  setActiveLockedBlocks(root, [])
  publishLockedBlockAnchor(null)
  const frontmatterEntry = root.querySelector('.md-props-entry') as HTMLElement | null
  if (frontmatterEntry) {
    const frontmatter = splitFrontmatter(sourceText).frontmatter
    frontmatterEntry.hidden = !editable || frontmatter.length === 0
    if (editable && frontmatter.length > 0) {
      frontmatterEntry.dataset.sourceFrom = '0'
      frontmatterEntry.dataset.sourceTo = String(frontmatter.length)
      frontmatterEntry.dataset.sourceType = 'frontmatter'
      frontmatterEntry.dataset.editLocked = 'true'
    } else {
      delete frontmatterEntry.dataset.sourceFrom
      delete frontmatterEntry.dataset.sourceTo
      delete frontmatterEntry.dataset.sourceType
      delete frontmatterEntry.dataset.editLocked
    }
  }
  const previousEditables = root.querySelectorAll(
    '[data-simple-editable="true"], [data-simple-code-editable="true"], ' +
    '[data-simple-callout-editable="true"], [data-simple-table-cell]'
  )
  for (let index = 0; index < previousEditables.length; index++) {
    const element = previousEditables[index] as HTMLElement
    element.removeAttribute('contenteditable')
    element.removeAttribute('aria-label')
    element.removeAttribute('data-simple-editable')
    element.removeAttribute('data-simple-code-editable')
    element.removeAttribute('data-simple-table-cell')
    element.removeAttribute('data-simple-table-editable')
    element.removeAttribute('data-cell-source-from')
    element.removeAttribute('data-cell-source-to')
    element.removeAttribute('data-cell-source')
    element.removeAttribute('data-table-row')
    element.removeAttribute('data-table-column')
    element.removeAttribute('tabindex')
  }
  // 任务复选框（2026-11-14）：marked 默认把任务项渲染成 disabled 的 input，手指点上去浏览器
  // 直接忽略（不派发事件、不给焦点），所以简单模式里点框「完全没反应」；格式栏「任务」按钮走
  // checked 程序赋值，才看起来能用。这里先全部复位成 disabled，只有可编辑块内的才解除。
  const allTaskBoxes = root.querySelectorAll('input[type="checkbox"]')
  for (let index = 0; index < allTaskBoxes.length; index++) {
    (allTaskBoxes[index] as HTMLInputElement).disabled = true
  }
  const blocks = root.querySelectorAll('.preview-source-block')
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index] as HTMLElement
    block.removeAttribute('contenteditable')
    block.removeAttribute('aria-label')
    block.removeAttribute('data-edit-locked')
    const type = block.dataset.sourceType ?? ''
    const supported = type === 'paragraph' || type === 'heading' || type === 'list' || type === 'blockquote'
    if (type === 'code') {
      clearCodeBlockToolbar(block)
      if (!editable) continue
      block.dataset.editLocked = 'true'
      const target = codeElementForBlock(block)
      const pre = target?.closest('pre') as HTMLElement | null
      const from = Number(block.dataset.sourceFrom)
      const to = Number(block.dataset.sourceTo)
      const raw = Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to <= sourceText.length
        ? sourceText.slice(from, to) : ''
      const model = target ? inspectCodeFence(raw, target.textContent ?? '') : null
      block.dataset.codeEditable = String(model?.editable === true)
      block.dataset.codeLanguage = model?.language ?? ''
      block.dataset.codeLanguageFrom = model ? String(from + model.languageFrom) : '-1'
      block.dataset.codeLanguageTo = model ? String(from + model.languageTo) : '-1'
      block.dataset.codeLanguageSelectable = String(model?.languageSelectable === true)
      block.dataset.codeLanguages = JSON.stringify(COMMON_CODE_LANGUAGES)
      block.setAttribute('aria-label', model?.editable
        ? '可编辑代码块' : '此代码块请以源码编辑')
      if (target && model?.editable) {
        target.textContent = model.logicalBody
        target.setAttribute('contenteditable', 'plaintext-only')
        target.setAttribute('data-simple-code-editable', 'true')
        target.setAttribute('aria-label', '编辑代码块内容')
        target.spellcheck = false
      }
      if (pre && model) {
        attachCodeBlockLanguageButton(block, pre, model.language, model.closed)
      }
      continue
    }
    if (!editable) continue
    if (type === 'table') {
      const from = Number(block.dataset.sourceFrom)
      const to = Number(block.dataset.sourceTo)
      const raw = Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to >= from &&
        to <= sourceText.length ? sourceText.slice(from, to) : ''
      annotateTableCells(block, raw, from, true)
      continue
    }
    if (type === 'callout') {
      block.dataset.editLocked = 'true'
      const from = Number(block.dataset.sourceFrom)
      const to = Number(block.dataset.sourceTo)
      const raw = Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to >= from &&
        to <= sourceText.length ? sourceText.slice(from, to) : ''
      const calloutBody = block.querySelector('.callout-content') as HTMLElement | null
      if (calloutBody && canEditCalloutBody(block, raw)) {
        calloutBody.setAttribute('contenteditable', 'true')
        calloutBody.setAttribute('data-simple-callout-editable', 'true')
        calloutBody.setAttribute('aria-label', '编辑提示块正文')
      }
      block.setAttribute('aria-label', calloutBody?.dataset.simpleCalloutEditable === 'true'
        ? '提示块标题可打开属性面板，正文可编辑'
        : '提示块正文含复杂语法，请以源码编辑')
      continue
    }
    if (type === 'paragraph') {
      const from = Number(block.dataset.sourceFrom)
      const to = Number(block.dataset.sourceTo)
      const raw = Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to >= from &&
        to <= sourceText.length ? sourceText.slice(from, to) : ''
      if (isPseudoTableSource(raw)) {
        block.dataset.editLocked = 'true'
        block.setAttribute('aria-label', '表格结构不规范，请在专业模式编辑')
        const paragraph = editableElementFor(block)
        if (paragraph) paragraph.dataset.simpleModeHint = 'unsupported'
        continue
      }
    }
    if (!supported || containsLockedSyntax(block)) {
      block.dataset.editLocked = 'true'
      const inlineReady = block.dataset.inlineItemsReady === 'true'
      block.setAttribute('aria-label', inlineReady
        ? '点按其中链接、代码或公式逐项编辑'
        : '此块暂未开放编辑，点按可用源码编辑此块')
      // 段落与列表的行内项都可逐项编辑：给宿主元素挂 hint，与 v2 原型口径一致。
      // 列表含链接/代码时整块仍锁 text 编辑，但 inlineItemsReady 的行内项可点按打开面板。
      const host = editableElementFor(block)
      if (host && /^(P|UL|OL)$/.test(host.tagName)) {
        host.dataset.simpleModeHint = inlineReady ? 'inline-items' : 'unsupported'
      }
      continue
    }
    if (editableElementFor(block)) {
      block.setAttribute('contenteditable', 'true')
      block.setAttribute('data-simple-editable', 'true')
      block.setAttribute('aria-label', '可编辑正文')
      const taskBoxes = block.querySelectorAll('input[type="checkbox"]')
      for (let boxIndex = 0; boxIndex < taskBoxes.length; boxIndex++) {
        const taskBox = taskBoxes[boxIndex] as HTMLInputElement
        taskBox.disabled = false
        taskBox.setAttribute('aria-label', taskBox.checked ? '已完成待办' : '未完成待办')
      }
    }
  }

  let empty = root.querySelector('.empty') as HTMLElement | null
  if (editable && !empty && root.querySelector('.preview-source-block') === null) {
    empty = document.createElement('div')
    empty.className = 'empty'
    // v2.19：空笔记不显示占位文字（干净空白），节点保留为可编辑空态的打字起点。
    empty.dataset.simpleGenerated = 'true'
    root.appendChild(empty)
  } else if (!editable && empty?.dataset.simpleGenerated === 'true') {
    empty.remove()
    return
  }
  if (empty && editable) {
    // setContent 的空笔记分支先建了 .empty；v2.19 起不显示占位文字，这里仍必须补
    // contenteditable 与源区间属性，否则空态节点不会成为打字位置（2026-11-09 新建
    // 笔记光标居中 bug 的修复语义，不随占位撤销回退）。
    empty.setAttribute('contenteditable', 'true')
    empty.setAttribute('data-simple-editable', 'true')
    empty.dataset.sourceFrom = String(bodyOffset)
    empty.dataset.sourceTo = String(sourceText.length)
    empty.dataset.sourceType = 'paragraph'
  } else if (empty) {
    empty.removeAttribute('contenteditable')
    empty.removeAttribute('data-simple-editable')
    delete empty.dataset.sourceFrom
    delete empty.dataset.sourceTo
    delete empty.dataset.sourceType
  }
}

/**
 * v2.34 34.5：应用 / 解除沉浸阅读只读态。
 * - #content.immersive-reading：CSS 屏蔽编辑光标/高亮/简单模式提示（见 build.mjs）。
 * - 任务框：沉浸中保持可点（设计 §3.4「勾选照常写回」）；非沉浸还原成仅可编辑块可点。
 * configureEditableBlocks 重跑后也会调用本函数，保证两套状态叠加不互相覆盖。
 */
function applyImmersiveState(): void {
  contentElement.classList.toggle('immersive-reading', immersive)
  const taskBoxes = contentElement.querySelectorAll('input[type="checkbox"]')
  for (let index = 0; index < taskBoxes.length; index++) {
    const box = taskBoxes[index] as HTMLInputElement
    const inEditableBlock = box.closest('[data-simple-editable="true"]') !== null
    box.disabled = immersive ? false : !inEditableBlock
  }
}

function presentationTokensOf(body: HTMLElement): HTMLElement[] {
  const wrappers = Array.from(body.querySelectorAll(':scope > .preview-source-block')) as HTMLElement[]
  if (wrappers.length > 0) return wrappers
  return Array.from(body.children).filter((child): boolean =>
    child instanceof HTMLElement && !child.classList.contains('note-tags')) as HTMLElement[]
}

function presentationTokenType(token: HTMLElement): string {
  if (token.matches('h2')) return 'h2'
  const direct = token.querySelector(':scope > h2')
  return direct !== null ? 'h2' : 'content'
}

function reportPresentationState(boundary: string = ''): void {
  const arkts = window.__arkts
  if (!arkts || typeof arkts.onPresentationState !== 'function') return
  const scrollable = contentElement.scrollHeight > contentElement.clientHeight + 2
  const atBottom = contentElement.scrollTop + contentElement.clientHeight >= contentElement.scrollHeight - 2
  const atTop = contentElement.scrollTop <= 1
  arkts.onPresentationState(JSON.stringify({
    pageIndex: presentationPageIndex,
    pageCount: presentationPages.length,
    hasH2: presentationHasH2,
    scrollable,
    atBottom,
    atTop,
    boundary
  }))
}

function syncPresentationScrollClasses(): void {
  const scrollable = contentElement.scrollHeight > contentElement.clientHeight + 2
  const atBottom = contentElement.scrollTop + contentElement.clientHeight >= contentElement.scrollHeight - 2
  contentElement.classList.toggle('presentation-scrollable', presentationMode && scrollable)
  contentElement.classList.toggle('presentation-at-bottom', !scrollable || atBottom)
}

function applyPresentationPage(resetScroll: boolean): void {
  const page = presentationPages[presentationPageIndex]
  for (let i = 0; i < presentationTokens.length; i++) {
    const hidden = page === undefined || i < page.start || i > page.end
    presentationTokens[i].classList.toggle('presentation-hidden', hidden)
  }
  if (resetScroll) contentElement.scrollTop = 0
  syncPresentationScrollClasses()
  window.setTimeout((): void => {
    reportPresentationState()
  }, 0)
}

function applyPresentationModeState(active: boolean): void {
  if (presentationMode === active) {
    if (active) reportPresentationState()
    return
  }
  if (active) {
    presentationSavedScrollTop = contentElement.scrollTop
    const body = contentElement.querySelector('.preview-body') as HTMLElement | null
    presentationTokens = body === null ? [] : presentationTokensOf(body)
    const tokenTypes = presentationTokens.map((token: HTMLElement): string => presentationTokenType(token))
    const computed = computePresentationPages(tokenTypes)
    presentationPages = computed.pages
    presentationHasH2 = computed.hasH2
    presentationPageIndex = 0
    presentationMode = true
    for (let i = 0; i < presentationTokens.length; i++) {
      presentationTokens[i].classList.toggle('presentation-hidden', i < 0 || i > (presentationPages[0]?.end ?? -1))
    }
    contentElement.classList.add('presentation-mode')
    applyPresentationPage(true)
  } else {
    presentationMode = false
    contentElement.classList.remove('presentation-mode', 'presentation-scrollable', 'presentation-at-bottom')
    for (let i = 0; i < presentationTokens.length; i++) {
      presentationTokens[i].classList.remove('presentation-hidden')
    }
    presentationTokens = []
    presentationPages = []
    presentationPageIndex = 0
    contentElement.scrollTop = presentationSavedScrollTop
  }
}

function presentationCommand(action: string): void {
  if (!presentationMode) return
  if (action === 'first' || action === 'last') {
    if (presentationPages.length > 0) {
      const nextIndex = action === 'first' ? 0 : presentationPages.length - 1
      if (nextIndex !== presentationPageIndex) {
        presentationPageIndex = nextIndex
        applyPresentationPage(true)
      } else {
        reportPresentationState()
      }
    }
    return
  }
  if (action === 'next') {
    const scrollable = contentElement.scrollHeight > contentElement.clientHeight + 2
    const atBottom = contentElement.scrollTop + contentElement.clientHeight >= contentElement.scrollHeight - 2
    const atTop = contentElement.scrollTop <= 1
    const plan = presentationNextCommand(presentationPageIndex, presentationPages.length, scrollable, atBottom, atTop)
    if (plan.action === 'scroll') {
      contentElement.scrollTop = Math.min(contentElement.scrollHeight - contentElement.clientHeight,
        contentElement.scrollTop + Math.max(40, contentElement.clientHeight * 0.85))
      syncPresentationScrollClasses()
      reportPresentationState()
    } else if (plan.action === 'page') {
      presentationPageIndex = plan.pageIndex
      applyPresentationPage(true)
    } else {
      reportPresentationState(plan.action === 'boundary' ? 'next' : '')
    }
    return
  }
  if (action === 'prev') {
    const plan = presentationPrevCommand(presentationPageIndex, presentationPages.length)
    if (plan.action === 'page') {
      presentationPageIndex = plan.pageIndex
      applyPresentationPage(true)
    } else {
      reportPresentationState(plan.action === 'boundary' ? 'prev' : '')
    }
  }
}

/** 沉浸中不响应点击的元素：标签 chip / 属性入口 / 提示块标题 / 公式（设计 §3.4）。 */
function isImmersiveSuppressedTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false
  return target.closest('.note-tag, .md-props-entry, .callout-title, .katex, .math-error') !== null
}

/**
 * v2.34 34.5：沉浸阅读点击分发（捕获阶段，注册早于编辑/链接监听）。
 * 返回 true 表示已在沉浸态处理（调用方 stopPropagation），后续监听不再收到事件。
 * 任务框、图片、wiki/外链放行给各自既有监听；屏蔽元素直接吞掉；
 * 其余正文轻点通知原生切换浮动工具（长按选字不产生 click，系统选字保留）。
 */
function handleImmersiveClick(event: MouseEvent): void {
  if (presentationMode) {
    // 演示期比沉浸更严格：所有正文点击一律吞掉（不跳链接 / 不开图片 / 不勾任务 / 不弹属性），
    // 仅把非滑动后的轻点转给原生切换浮动工具。
    event.preventDefault()
    event.stopPropagation()
    if (presentationSwiped) {
      presentationSwiped = false
      return
    }
    const arktsPresentation = window.__arkts
    if (arktsPresentation && typeof arktsPresentation.onImmersiveChromeToggle === 'function') {
      arktsPresentation.onImmersiveChromeToggle()
    }
    return
  }
  if (!immersive || event.button !== 0) return
  const target = event.target
  if (target instanceof HTMLInputElement && target.type === 'checkbox') return
  if (target instanceof HTMLElement && target.closest('img')) return
  if (target instanceof HTMLElement && target.closest('a')) {
    // 屏蔽元素内嵌链接不存在实际场景；wiki/外链/vault 链接一律放行（双链本栏跳转由原生保证）。
    if (isImmersiveSuppressedTarget(target)) {
      event.preventDefault()
      event.stopPropagation()
      return
    }
    return
  }
  if (isImmersiveSuppressedTarget(target)) {
    event.preventDefault()
    event.stopPropagation()
    return
  }
  // 非交互正文轻点：唤出/收起浮动工具。
  event.preventDefault()
  event.stopPropagation()
  const arkts = window.__arkts
  if (arkts && typeof arkts.onImmersiveChromeToggle === 'function') {
    arkts.onImmersiveChromeToggle()
  }
}

function replaceSourceBlock(block: HTMLElement): void {
  const from = Number(block.dataset.sourceFrom)
  const to = Number(block.dataset.sourceTo)
  if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from || to > sourceText.length) return
  const previous = sourceText.slice(from, to)
  const calloutBody = block.dataset.sourceType === 'callout'
    ? block.querySelector('[data-simple-callout-editable="true"]') as HTMLElement | null : null
  const suffix = /(?:\r?\n)*$/.exec(previous)?.[0] ?? ''
  const replacement = calloutBody
    ? serializeCalloutBody(previous, serializeEditedBlock(calloutBody))
    : serializeEditedBlock(block).replace(/(?:\r?\n)*$/, '') + suffix
  sourceText = sourceText.slice(0, from) + replacement + sourceText.slice(to)
  const delta = replacement.length - (to - from)
  block.dataset.sourceTo = String(from + replacement.length)
  const blocks = document.querySelectorAll('.preview-source-block, .empty[data-source-from]')
  for (let index = 0; index < blocks.length; index++) {
    const other = blocks[index] as HTMLElement
    if (other === block) continue
    const otherFrom = Number(other.dataset.sourceFrom)
    const otherTo = Number(other.dataset.sourceTo)
    if (otherFrom >= to) {
      other.dataset.sourceFrom = String(otherFrom + delta)
      other.dataset.sourceTo = String(otherTo + delta)
    }
  }
  notifyEditableContentChange()
}

/**
 * 2026-12-03 真机反馈：简单模式里有序 / 无序列表的标记（「1.」/圆点）删不掉 —— 光标贴在
 * 列表项正文开头按删除键毫无反应。根因：标记是 <ol>/<ul> 的原生渲染，不在文本流里；
 * ArkWeb 的 deleteContentBackward 只删文本，不做「把该项转成普通段落」的 outdent。
 * 修复：beforeinput 拦截 deleteContentBackward，光标正贴在顶层列表项正文起点时自己动手：
 * 非首项并入上一项、首项拆成普通段落（空列表项等价于删标记），随后 replaceSourceBlock
 * 落回源码。嵌套列表项（li 内还有 ul/ol）、提示块正文与锁定块不接管，保留各自行为。
 */
function caretAtListMarkerStart(): { block: HTMLElement; list: HTMLElement; item: HTMLElement } | null {
  const selection = window.getSelection()
  if (!selection || selection.rangeCount === 0 || !selection.isCollapsed) return null
  const range = selection.getRangeAt(0)
  const startElement = range.startContainer instanceof HTMLElement
    ? range.startContainer : range.startContainer.parentElement
  if (!startElement) return null
  const item = startElement.closest('li')
  if (!(item instanceof HTMLElement)) return null
  const list = item.parentElement
  if (!(list instanceof HTMLElement) || (list.tagName !== 'UL' && list.tagName !== 'OL')) return null
  const block = item.closest('[data-simple-editable="true"]')
  if (!(block instanceof HTMLElement) || block.firstElementChild !== list) return null
  if (item.querySelector(':scope > ul, :scope > ol') !== null) return null
  // 光标到列表项起点的区间为空 = 正贴在标记后（复选框 input 不产生文本，任务项同样命中）。
  const probe = document.createRange()
  probe.setStart(item, 0)
  probe.setEnd(range.startContainer, range.startOffset)
  if (probe.toString() !== '') return null
  return { block: block, list: list, item: item }
}

function removeListItemMarkerAtCaret(block: HTMLElement, list: HTMLElement, item: HTMLElement): void {
  const selection = window.getSelection()
  if (!selection) return
  const hasInlineContent = (item.textContent ?? '') !== '' ||
    item.querySelector('img, span, strong, em, del, code, a') !== null
  const movable: Node[] = []
  if (hasInlineContent) {
    for (let index = 0; index < item.childNodes.length; index++) {
      const child = item.childNodes[index]
      if (child instanceof HTMLElement &&
        (child.tagName === 'INPUT' || child.tagName === 'UL' || child.tagName === 'OL')) continue
      movable.push(child)
    }
  }
  const previous = item.previousElementSibling
  const range = document.createRange()
  if (previous instanceof HTMLElement && previous.tagName === 'LI') {
    // 非首项：正文并入上一项，且插在上一项嵌套列表之前，避免打断嵌套缩进。
    let insertBefore: Node | null = null
    for (let index = 0; index < previous.childNodes.length; index++) {
      const child = previous.childNodes[index]
      if (child instanceof HTMLElement && (child.tagName === 'UL' || child.tagName === 'OL')) {
        insertBefore = child
        break
      }
    }
    if (movable.length > 0) {
      for (let index = 0; index < movable.length; index++) {
        previous.insertBefore(movable[index], insertBefore)
      }
      range.setStartAfter(movable[movable.length - 1])
    } else if (insertBefore !== null) {
      range.setStartBefore(insertBefore)
    } else if (previous.lastChild !== null) {
      range.setStartAfter(previous.lastChild)
    } else {
      range.setStart(previous, 0)
    }
    item.remove()
  } else {
    // 首项：拆成普通段落放在列表前；列表随之为空则整表消失（等价于删掉标记）。
    const paragraph = document.createElement('p')
    for (let index = 0; index < movable.length; index++) {
      paragraph.appendChild(movable[index])
    }
    if (paragraph.childNodes.length === 0) paragraph.appendChild(document.createElement('br'))
    if (list.parentElement !== null) list.parentElement.insertBefore(paragraph, list)
    item.remove()
    if (list.children.length === 0) list.remove()
    range.setStart(paragraph, 0)
  }
  range.collapse(true)
  selection.removeAllRanges()
  selection.addRange(range)
  replaceSourceBlock(block)
}

contentElement.addEventListener('compositionstart', (): void => {
  if (!editable) return
  editableComposing = true
  const arkts = window.__arkts
  if (arkts && typeof arkts.onCompositionChange === 'function') arkts.onCompositionChange('start')
})
contentElement.addEventListener('compositionend', (event: CompositionEvent): void => {
  editableComposing = false
  const arkts = window.__arkts
  if (arkts && typeof arkts.onCompositionChange === 'function') arkts.onCompositionChange('end')
  const eventTarget = event.target instanceof HTMLElement ? event.target : null
  const codeTarget = document.activeElement instanceof HTMLElement
    ? document.activeElement.closest('[data-simple-code-editable="true"]') as HTMLElement | null : null
  const sessionTarget = codeEditSession?.target.isConnected ? codeEditSession.target : null
  const eventCodeTarget = eventTarget?.closest('[data-simple-code-editable="true"]') as HTMLElement | null
  const committedCodeTarget = sessionTarget ?? eventCodeTarget ?? codeTarget
  if (committedCodeTarget) {
    updateCodeEditSessionFromDom(committedCodeTarget)
    return
  }
  const eventTableSession = eventTarget ? tableCellEditSessions.get(eventTarget) : undefined
  const tableTarget = document.activeElement instanceof HTMLElement
    ? document.activeElement.closest('[data-simple-table-editable="true"]') as HTMLElement | null : null
  const committedTableTarget = eventTableSession?.target ?? tableTarget
  if (committedTableTarget) {
    updateTableCellEditSessionFromDom(committedTableTarget)
    return
  }
  if (!editable) {
    drainBlockSourceEdits()
    return
  }
  const target = sourceBlockForNode(window.getSelection()?.anchorNode ?? document.activeElement)
  if (target) replaceSourceBlock(target)
  else notifyEditableContentChange()
})
contentElement.addEventListener('focusin', (event: FocusEvent): void => {
  if (!editable || !(event.target instanceof HTMLElement)) return
  const target = event.target.closest('[data-simple-code-editable="true"]') as HTMLElement | null
  if (target) startCodeEditSession(target)
  const tableCell = event.target.closest('[data-simple-table-editable="true"]') as HTMLElement | null
  if (tableCell) startTableCellEditSession(tableCell)
})
contentElement.addEventListener('focusout', (event: FocusEvent): void => {
  const tableSession = event.target instanceof HTMLElement
    ? tableCellEditSessions.get(event.target) : undefined
  if (tableSession) {
    captureTableCellEdit(tableSession)
    tableSession.exiting = true
    if (tableSession.dirty) {
      tableCellEditSessions.delete(tableSession.target)
      tableCellEditSessions.set(tableSession.target, tableSession)
    }
    drainBlockSourceEdits()
    return
  }
  const session = codeEditSession
  if (!session || event.target !== session.target) return
  const next = event.relatedTarget
  if (next instanceof Node && session.block.contains(next)) return
  session.pendingText = session.target.textContent ?? ''
  session.exiting = true
  drainBlockSourceEdits()
})

// v1.30 30.1：简单模式编辑焦点跟踪 —— 正文可编辑块（含代码/表格/标注编辑目标）
// 聚焦/失焦时通知原生，原生据此显示/收起停靠格式栏；组合输入期间由原生侧去抖保护。
// v2.16 16.2（候选 B）：可编辑块聚焦（键盘弹起）时同步给 #content 挂
// caret-reading-zone（build.mjs 模板底部留白 70vh），失焦即撤，阅读/分享态布局零影响。
let simpleTextFocused = false
function notifySimpleTextFocus(focused: boolean): void {
  if (focused === simpleTextFocused) return
  simpleTextFocused = focused
  const arkts = window.__arkts
  if (arkts && typeof arkts.onSimpleTextFocusChange === 'function') arkts.onSimpleTextFocusChange(focused)
}
function refreshSimpleTextFocus(): void {
  const active = document.activeElement
  const focused = !!(active instanceof HTMLElement && contentElement.contains(active) && active.isContentEditable)
  contentElement.classList.toggle('caret-reading-zone', focused)
  notifySimpleTextFocus(focused)
}
document.addEventListener('focusin', () => refreshSimpleTextFocus())
document.addEventListener('focusout', () => setTimeout(refreshSimpleTextFocus, 0))

contentElement.addEventListener('keydown', (event: KeyboardEvent): void => {
  if (!editable || !(event.target instanceof HTMLElement)) return
  if (pendingTableSourceEdit !== null) {
    event.preventDefault()
    return
  }
  const cell = event.target.closest('[data-simple-table-cell="true"]') as HTMLElement | null
  if (cell && navigateTableCell(event, cell)) return
  const target = event.target.closest('[data-simple-code-editable="true"]') as HTMLElement | null
  if (!target) return
  if (event.key === 'Tab') {
    event.preventDefault()
    insertPlainTextAtSelection(target, '  ')
  } else if (event.key === 'Escape') {
    event.preventDefault()
    target.blur()
  }
})
contentElement.addEventListener('beforeinput', (event: InputEvent): void => {
  if (!editable) return
  if (pendingTableSourceEdit !== null) {
    event.preventDefault()
    return
  }
  const tableCell = event.target instanceof HTMLElement
    ? event.target.closest('[data-simple-table-editable="true"]') as HTMLElement | null : null
  if (tableCell && (event.inputType === 'insertParagraph' || event.inputType === 'insertLineBreak')) {
    event.preventDefault()
    return
  }
  const codeTarget = event.target instanceof HTMLElement
    ? event.target.closest('[data-simple-code-editable="true"]') as HTMLElement | null : null
  if (codeTarget && (event.inputType === 'insertParagraph' || event.inputType === 'insertLineBreak')) {
    event.preventDefault()
    insertPlainTextAtSelection(codeTarget, '\n')
    return
  }
  if (event.inputType === 'deleteContentBackward' && !editableComposing) {
    const markerHit = caretAtListMarkerStart()
    if (markerHit) {
      event.preventDefault()
      removeListItemMarkerAtCaret(markerHit.block, markerHit.list, markerHit.item)
      return
    }
  }
  const selection = window.getSelection()
  if (!selection || selection.rangeCount === 0) return
  const range = selection.getRangeAt(0)
  const startBlock = sourceBlockForNode(range.startContainer)
  const endBlock = sourceBlockForNode(range.endContainer)
  const startCell = (range.startContainer instanceof HTMLElement
    ? range.startContainer : range.startContainer.parentElement)?.closest('[data-simple-table-cell="true"]')
  const endCell = (range.endContainer instanceof HTMLElement
    ? range.endContainer : range.endContainer.parentElement)?.closest('[data-simple-table-cell="true"]')
  if (startBlock !== endBlock || startCell !== endCell) event.preventDefault()
})
contentElement.addEventListener('paste', (event: ClipboardEvent): void => {
  if (!editable || !(event.target instanceof HTMLElement)) return
  if (pendingTableSourceEdit !== null) {
    event.preventDefault()
    return
  }
  // v2.14 14.2：剪贴板命中图片时图片优先（Route A，api_notes AS2）——字节经
  // __arkts.onPasteImage 直代理交原生走 v1.3 图片管线落库；无图片命中继续走下方
  // 表格单元格 / TSV 分支，纯文本 / TSV 粘贴行为逐字不变（14.4 兜底要求）。
  // ⚠️ 桥接方法必须挂在注入对象上直接调用（ArkWeb 脱离接收者调用一律抛错，
  // 与 mdeditor postToArkts 踩坑注释同源），不能先取方法再调。
  const pastedImage = pickClipboardImage(event)
  const arkts = window.__arkts
  if (pastedImage !== null && arkts !== undefined && typeof arkts.onPasteImage === 'function') {
    event.preventDefault()
    event.stopPropagation()
    void pastedImage.file.arrayBuffer().then((buffer: ArrayBuffer): void => {
      if (arkts === undefined || typeof arkts.onPasteImage !== 'function') return
      arkts.onPasteImage(b64encode(pastedImage.mime), b64encode(pastedImage.fileName),
        bytesToBase64(new Uint8Array(buffer)))
    }).catch((): void => {
      // 读取失败也回包（dataB64 空串 = 失败信号，原生侧提示重试并指向相册入口）。
      if (arkts === undefined || typeof arkts.onPasteImage !== 'function') return
      arkts.onPasteImage(b64encode(pastedImage.mime), b64encode(pastedImage.fileName), '')
    })
    return
  }
  const tableCell = event.target.closest('[data-simple-table-editable="true"]') as HTMLElement | null
  if (tableCell) {
    event.preventDefault()
    const text = (event.clipboardData?.getData('text/plain') ?? '').replace(/\r\n?|\n/g, ' ')
    insertPlainTextAtSelection(tableCell, text)
    return
  }
  const clipboardText = event.clipboardData?.getData('text/plain') ?? ''
  const converted = tableSourceFromTsv(clipboardText)
  if (!converted) return
  const block = sourceBlockForNode(event.target)
  if (!block || block.dataset.sourceType === 'table' || !block.isContentEditable) return
  const accepted = queueTableInsertion(block, converted.source, converted.rows, converted.columns,
    true, '')
  if (accepted) event.preventDefault()
})
contentElement.addEventListener('input', (event: Event): void => {
  if (!editable || editableComposing) return
  const tableCell = event.target instanceof HTMLElement
    ? event.target.closest('[data-simple-table-editable="true"]') as HTMLElement | null : null
  if (tableCell) {
    updateTableCellEditSessionFromDom(tableCell)
    return
  }
  const codeTarget = event.target instanceof HTMLElement
    ? event.target.closest('[data-simple-code-editable="true"]') as HTMLElement | null : null
  if (codeTarget) {
    updateCodeEditSessionFromDom(codeTarget)
    return
  }
  const target = event.target instanceof HTMLElement
    ? event.target.closest('.preview-source-block, .empty[data-source-from]') as HTMLElement | null : null
  if (target) replaceSourceBlock(target)
})
/**
 * v2.16 16.2（候选 B，用户拍板 2026-12-02）：光标滚进阅读区，消化键盘避让整页上移。
 * 真机实测（api_notes AL2）：OFFSET_WITH_CARET 位移 = 露出光标所需量，光标已在键盘
 * 上缘以上则为 0——光标低于 #content 高 45% 时滚到 25% 线，系统位移归零，46.10 停靠
 * 内容区顶部的格式栏不再被顶出可视区（AF-01）。仅可编辑块聚焦（caret-reading-zone
 * 在挂）时生效：纯阅读 / 图片返回 / 分享态零影响。preview-scale 缩放（.preview-body
 * 的 zoom）下视觉增量除以 zoom 折回滚动量。
 */
const CARET_ZONE_TRIGGER = 0.45
const CARET_ZONE_TARGET = 0.25
let caretZoneFrame = 0
function caretZoneFallbackRect(range: Range): DOMRect | null {
  const rects = range.getClientRects()
  if (rects.length > 0) {
    return rects[0]
  }
  const node = range.startContainer
  const element = node instanceof Element ? node : node.parentElement
  const host = element ? element.closest('[contenteditable="true"]') as HTMLElement | null : null
  return host ? host.getBoundingClientRect() : null
}
function scheduleCaretReadingZoneScroll(): void {
  if (caretZoneFrame !== 0) {
    return
  }
  caretZoneFrame = window.requestAnimationFrame((): void => {
    caretZoneFrame = 0
    if (!editable || !contentElement.classList.contains('caret-reading-zone')) {
      return
    }
    const selection = window.getSelection()
    if (!selection || selection.rangeCount === 0) {
      return
    }
    const range = selection.getRangeAt(0)
    let rect: DOMRect | null = range.getBoundingClientRect()
    if (!rect || (rect.height === 0 && rect.width === 0)) {
      rect = caretZoneFallbackRect(range)
    }
    if (!rect) {
      return
    }
    const containerRect = contentElement.getBoundingClientRect()
    const height = containerRect.height
    if (height <= 0) {
      return
    }
    const top = rect.top - containerRect.top
    if (top <= height * CARET_ZONE_TRIGGER) {
      return
    }
    const zoomBody = contentElement.querySelector('.preview-body')
    const zoom = zoomBody ? parseFloat(window.getComputedStyle(zoomBody).zoom) : 1
    const scale = Number.isFinite(zoom) && zoom > 0 ? zoom : 1
    contentElement.scrollTop += (top - height * CARET_ZONE_TARGET) / scale
  })
}

document.addEventListener('selectionchange', (): void => {
  if (!editable) {
    setActiveLockedBlocks(contentElement, [])
    publishLockedBlockAnchor(null)
    return
  }
  const selection = window.getSelection()
  if (!selection || selection.rangeCount === 0) {
    setActiveLockedBlocks(contentElement, [])
    publishLockedBlockAnchor(null)
    return
  }
  const range = selection.getRangeAt(0)
  if (sourceBlockForNode(range.startContainer)) {
    savedEditableSelection = range.cloneRange()
  }
  const lockedBlocks = contentElement.querySelectorAll('.preview-source-block[data-edit-locked="true"]')
  const sourceBlocks = contentElement.querySelectorAll('.preview-source-block')
  setActiveLockedBlocks(
    contentElement,
    selectedLockedBlocks(lockedBlocks, selection, sourceBlockForNode)
  )
  publishLockedBlockAnchor(toolbarBlockForSelection(sourceBlocks, selection, sourceBlockForNode))
  scheduleCaretReadingZoneScroll()
})

/** v1.30 30.4：任务复选框直达切换 —— 点框即翻转，不再只能靠格式栏「任务」按钮。
 *  原生 checkbox 处在 contenteditable 块内，靠原生激活会被可编辑容器抢走 mousedown；
 *  而且聚焦可编辑块会让原生停靠格式栏出现、WebView 高度变化把点击位置挪走（click 丢失）。
 *  所以在捕获阶段接管 pointerdown：preventDefault 拿走焦点与原生激活，自己翻 checked
 *  并把该块按 DOM 重新序列化回源码，行为与格式栏按钮完全一致。 */
function handleTaskCheckboxPointerDown(event: PointerEvent): void {
  if (presentationMode) {
    event.preventDefault()
    event.stopPropagation()
    return
  }
  // v2.34 34.5：沉浸阅读只读但任务框照常勾选写回（设计 §3.4）——放宽 editable 前置。
  if ((!editable && !immersive) || event.button !== 0) {
    return
  }
  const target = event.target
  if (!(target instanceof HTMLInputElement) || target.type !== 'checkbox') {
    return
  }
  const block = sourceBlockForNode(target)
  if (!block || block.dataset.simpleEditable !== 'true') {
    return
  }
  event.preventDefault()
  event.stopPropagation()
  target.checked = !target.checked
  target.setAttribute('aria-label', target.checked ? '已完成待办' : '未完成待办')
  replaceSourceBlock(block)
}

/**
 * v2.113 标题折叠渲染：folded state 由原生按「库 + 栏 + 笔记」持有并经 setHeadingFolds 下发，
 * Web 只负责装饰标题按钮与隐藏被折叠单元的显示，绝不写回 Markdown。
 */
let headingFoldedIndices: Set<number> = new Set()

function applyHeadingFolds(): void {
  contentElement.querySelectorAll('.fold-hidden').forEach((el) => el.classList.remove('fold-hidden'))
  contentElement.querySelectorAll('.fold-toggle').forEach((el) => el.remove())
  contentElement.querySelectorAll('.fold-heading').forEach((el) =>
    el.classList.remove('fold-heading', 'is-folded'))
  const body = contentElement.querySelector('.preview-body') as HTMLElement | null
  if (body === null) return
  const headings = Array.from(body.querySelectorAll('h1,h2,h3,h4,h5,h6')) as HTMLElement[]
  if (headings.length === 0) return
  const headingByElement = new Map<HTMLElement, { index: number, level: number }>()
  for (let i = 0; i < headings.length; i++) {
    const heading = headings[i]
    const level = Number(heading.tagName.slice(1))
    const folded = headingFoldedIndices.has(i)
    heading.dataset.chapterIndex = String(i)
    heading.classList.add('fold-heading')
    if (folded) heading.classList.add('is-folded')
    const aria = headingFoldAria(folded)
    const btn = document.createElement('button')
    btn.type = 'button'
    btn.contentEditable = 'false'
    btn.className = 'fold-toggle'
    btn.setAttribute('data-fold-toggle', String(i))
    btn.setAttribute('aria-expanded', aria.expanded)
    btn.setAttribute('aria-label', aria.label)
    btn.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg>'
    heading.insertBefore(btn, heading.firstChild)
    headingByElement.set(heading, { index: i, level })
  }
  const children = Array.from(body.children) as HTMLElement[]
  const units = children.map((el, index) => {
    const ownHeading = el.matches('h1,h2,h3,h4,h5,h6') ? el
      : (el.querySelector(':scope > h1,:scope > h2,:scope > h3,:scope > h4,:scope > h5,:scope > h6') as HTMLElement | null)
    const meta = ownHeading !== null ? headingByElement.get(ownHeading) : undefined
    return {
      index,
      headingIndex: meta !== undefined ? meta.index : null,
      headingLevel: meta !== undefined ? meta.level : null
    }
  })
  const hidden = foldedUnitIndices(units, Array.from(headingFoldedIndices))
  for (const unitIndex of hidden) {
    children[unitIndex].classList.add('fold-hidden')
  }
}

function handleHeadingFoldClick(event: MouseEvent): void {
  if (!(event.target instanceof HTMLElement)) return
  if (event.target.closest('.cover-target') !== null) return
  const toggle = event.target.closest('.fold-toggle') as HTMLElement | null
  if (toggle === null && !editable) {
    // 只读预览点标题亦可折叠；简单模式可编辑标题留给光标，不吞编辑焦点。
    const heading = event.target.closest('.fold-heading') as HTMLElement | null
    if (heading === null || event.target.closest('a, button') !== null) return
    const headingIdx = Number(heading.dataset.chapterIndex)
    if (!Number.isInteger(headingIdx) || headingIdx < 0) return
    event.preventDefault()
    event.stopPropagation()
    const arktsForHeading = window.__arkts
    if (arktsForHeading && typeof arktsForHeading.onHeadingFoldToggle === 'function') {
      arktsForHeading.onHeadingFoldToggle(headingIdx)
    }
    return
  }
  if (toggle === null) return
  const idx = Number(toggle.getAttribute('data-fold-toggle'))
  if (!Number.isInteger(idx) || idx < 0) return
  event.preventDefault()
  event.stopPropagation()
  const arkts = window.__arkts
  if (arkts && typeof arkts.onHeadingFoldToggle === 'function') {
    arkts.onHeadingFoldToggle(idx)
  }
}

// v2.113：折叠点击先于沉浸轻点 / 编辑态点击分发（捕获阶段按注册序）
contentElement.addEventListener('click', handleHeadingFoldClick, true)

/**
 * v2.114 遮住再加：加粗 / 高亮替换为等宽色块，点按单处揭开 / 再点遮住。
 * 公开开关与逐处揭开状态由原生按栏持有；Web 只改显示与剪贴板过滤，不改 DOM 文本。
 */
let readingCoverOn = false
let readingCoverRevealed: Set<number> = new Set()

function applyReadingCover(): void {
  const targets = contentElement.querySelectorAll('.cover-target')
  for (let i = 0; i < targets.length; i++) {
    const el = targets[i] as HTMLElement
    el.classList.remove('cover-target', 'cover-hidden-el')
    el.removeAttribute('data-cover-key')
    el.removeAttribute('aria-label')
    el.removeAttribute('role')
    el.removeAttribute('tabindex')
  }
  if (!readingCoverOn || editable) return
  const boldAndMark = Array.from(contentElement.querySelectorAll('strong,b,mark')) as HTMLElement[]
  let index = 0
  for (const el of boldAndMark) {
    if (!isCoverableElementTag(el.tagName)) continue
    if (el.closest('pre,code,button,.fold-hidden') !== null) continue
    const hidden = !readingCoverRevealed.has(index)
    el.classList.add('cover-target')
    el.setAttribute('data-cover-key', String(index))
    el.setAttribute('aria-label', readingCoverAria(hidden))
    el.setAttribute('role', 'button')
    el.setAttribute('tabindex', '0')
    if (hidden) el.classList.add('cover-hidden-el')
    index++
  }
}

function handleReadingCoverEvent(event: Event): void {
  if (!(event.target instanceof HTMLElement)) return
  const target = event.target.closest('.cover-target') as HTMLElement | null
  if (target === null) return
  const index = Number(target.getAttribute('data-cover-key'))
  if (!Number.isInteger(index) || index < 0) return
  event.preventDefault()
  event.stopPropagation()
  const arkts = window.__arkts
  if (arkts && typeof arkts.onReadingCoverToggle === 'function') {
    arkts.onReadingCoverToggle(index)
  }
}

contentElement.addEventListener('click', handleReadingCoverEvent, true)
contentElement.addEventListener('keydown', (event: KeyboardEvent): void => {
  if (event.key === 'Enter' || event.key === ' ') handleReadingCoverEvent(event)
}, true)
// D3：复制选区静默跳过未揭开的遮挡内容，揭开后按原文复制。
contentElement.addEventListener('copy', (event: ClipboardEvent): void => {
  if (!readingCoverOn || editable) return
  const selection = window.getSelection()
  if (selection === null || selection.rangeCount === 0) return
  const range = selection.getRangeAt(0)
  const segments = selectionSegments(range, (el) =>
    el !== null && el.closest('.cover-hidden-el') !== null)
  if (!segments.some((segment) => segment.hidden)) return
  const filtered = filterCoveredSegments(segments)
  if (event.clipboardData !== null) {
    event.clipboardData.setData('text/plain', filtered)
  }
  event.preventDefault()
}, true)

// v2.34 34.5：沉浸只读点击分发必须最先注册（捕获阶段同一目标按注册序派发），
// 早于下方任务框与编辑态点击监听，才能在非交互轻点时拦住后续编辑逻辑。
contentElement.addEventListener('click', handleImmersiveClick, true)
contentElement.addEventListener('pointerdown', handleTaskCheckboxPointerDown, true)
// v2.86 演示：窗口捕获层统一吞掉正文点击 / 选区菜单 / 复制（比沉浸更严格，防离开当前笔记）。
window.addEventListener('click', (event: MouseEvent): void => {
  if (!presentationMode) return
  event.preventDefault()
  event.stopPropagation()
  if (presentationSwiped) {
    presentationSwiped = false
    return
  }
  const arktsPresentation = window.__arkts
  if (arktsPresentation && typeof arktsPresentation.onImmersiveChromeToggle === 'function') {
    arktsPresentation.onImmersiveChromeToggle()
  }
}, true)
window.addEventListener('contextmenu', (event: MouseEvent): void => {
  if (presentationMode) {
    event.preventDefault()
    event.stopPropagation()
  }
}, true)
window.addEventListener('copy', (event: ClipboardEvent): void => {
  if (presentationMode) {
    event.preventDefault()
    event.stopPropagation()
  }
}, true)
window.addEventListener('keydown', (event: KeyboardEvent): void => {
  if (!presentationMode) return
  if (presentationWebKeyAction(event.key, event.shiftKey) !== 'none') event.preventDefault()
}, true)
// v2.86 演示：横向滑动翻页（左滑下一页 / 右滑上一页）；纵向仍交给页内滚动。
contentElement.addEventListener('touchstart', (event: TouchEvent): void => {
  if (!presentationMode || event.touches.length !== 1) return
  presentationTouchStartX = event.touches[0].clientX
  presentationTouchStartY = event.touches[0].clientY
}, { passive: true })
contentElement.addEventListener('touchend', (event: TouchEvent): void => {
  if (!presentationMode || event.changedTouches.length === 0) return
  const touch = event.changedTouches[0]
  const dx = touch.clientX - presentationTouchStartX
  const dy = touch.clientY - presentationTouchStartY
  if (Math.abs(dx) < 48 || Math.abs(dx) <= Math.abs(dy)) return
  presentationSwiped = true
  presentationCommand(dx < 0 ? 'next' : 'prev')
  window.setTimeout((): void => { presentationSwiped = false }, 120)
}, { passive: true })
contentElement.addEventListener('keydown', (event: KeyboardEvent): void => {
  if (!presentationMode) return
  if (presentationWebKeyAction(event.key, event.shiftKey) !== 'none') {
    event.preventDefault()
  }
}, true)
contentElement.addEventListener('scroll', (): void => {
  if (presentationMode) syncPresentationScrollClasses()
}, { passive: true })
window.addEventListener('resize', (): void => {
  if (presentationMode) syncPresentationScrollClasses()
})
// 兜底：若平台仍派发了原生 click 激活（会把刚刚翻好的状态再翻回去），撤销它的默认行为。
contentElement.addEventListener('click', (event: MouseEvent): void => {
  if ((!editable && !immersive) || !(event.target instanceof HTMLInputElement)) {
    return
  }
  if (event.target.type !== 'checkbox') {
    return
  }
  event.preventDefault()
}, true)
contentElement.addEventListener('click', (event: MouseEvent): void => {
  if (!editable || !(event.target instanceof HTMLElement)) return
  if (replayingLockedTap) return
  // v2.49 49.1：点在图片上由图片自己的 click 处理（选中/发信号）；点在其它任何位置
  // 都清除图片选中态，与浮条关闭保持同一手势语义。
  if (!(event.target.closest('img') instanceof HTMLImageElement)) {
    clearImageSelection()
  }
  const tableCell = event.target.closest('[data-simple-table-cell="true"]') as HTMLElement | null
  if (tableCell) return
  const frontmatterEntry = event.target.closest(
    '.md-props-entry[data-edit-locked="true"]'
  ) as HTMLElement | null
  if (frontmatterEntry) {
    event.preventDefault()
    event.stopPropagation()
    const payload = publishLockedBlockAnchor(frontmatterEntry)
    const arkts = window.__arkts
    if (payload.length > 0 && arkts && typeof arkts.onLockedContentTap === 'function') {
      arkts.onLockedContentTap(payload)
    }
    return
  }
  const lockedBlock = event.target.closest(
    '.preview-source-block[data-edit-locked="true"]'
  ) as HTMLElement | null
  const payload = publishLockedBlockAnchor(lockedBlock)
  lastLockedTapTarget = null
  if (event.target.closest('[data-simple-callout-editable="true"]')) return
  if (event.target.closest('[data-simple-code-editable="true"]')) return
  if (event.target.closest('input, button')) return
  const tapTarget = event.target.closest('a, img') as HTMLElement | null
  const inlineTarget = event.target.closest('[data-preview-inline-index]') as HTMLElement | null
  let tapPayload = payload
  if (lockedBlock && payload.length > 0 && inlineTarget) {
    if (tapTarget) lastLockedTapTarget = tapTarget
    const anchor = JSON.parse(payload) as Record<string, string | number | Array<Object>>
    anchor.tapType = inlineTarget.dataset.previewInlineType ?? ''
    anchor.inlineIndex = Number(inlineTarget.dataset.previewInlineIndex)
    anchor.itemFrom = Number(inlineTarget.dataset.previewInlineFrom)
    anchor.itemTo = Number(inlineTarget.dataset.previewInlineTo)
    tapPayload = JSON.stringify(anchor)
  }
  if (tapTarget) {
    event.preventDefault()
    event.stopPropagation()
  }
  const arkts = window.__arkts
  if (lockedBlock && arkts && typeof arkts.onLockedContentTap === 'function') {
    arkts.onLockedContentTap(tapPayload)
  }
})
contentElement.addEventListener('scroll', (): void => {
  if (activeToolbarBlock) publishLockedBlockAnchor(activeToolbarBlock)
  // v2.49 49.1：滚动让选中图片的锚点几何失效，撤描边并让 ArkTS 侧收起浮条。
  if (selectedImage !== null) clearImageSelection()
}, { passive: true })

// v2.49 49.1：Esc 取消图片选中（与浮条 Esc 关闭同手势）。
document.addEventListener('keydown', (event: KeyboardEvent): void => {
  if (event.key === 'Escape' && selectedImage !== null) {
    clearImageSelection()
  }
})

/** v1.46 46.5：RESIZE 避让下窗口收矮后，把聚焦可编辑块的光标行滚回 #content 可见区 */
function scrollFocusedEditableIntoView(): void {
  const active = document.activeElement
  if (!(active instanceof HTMLElement) || active === document.body) return
  const editable: HTMLElement | null = active.isContentEditable
    ? active
    : (active.closest('[contenteditable="true"]') as HTMLElement | null)
  if (!editable || !contentElement.contains(editable)) return
  const selection = window.getSelection()
  let rect: DOMRect | null = null
  if (selection && selection.rangeCount > 0 && selection.containsNode(editable, true)) {
    const range = selection.getRangeAt(0)
    const rects = range.getClientRects()
    if (rects.length > 0) {
      rect = rects[rects.length - 1]
    } else {
      const bounds = range.getBoundingClientRect()
      if (bounds.height > 0 || bounds.width > 0) rect = bounds
    }
  }
  if (!rect) rect = editable.getBoundingClientRect()
  const view = contentElement.getBoundingClientRect()
  const viewMargin = 8
  if (rect.bottom > view.bottom - viewMargin) {
    contentElement.scrollTop += rect.bottom - (view.bottom - viewMargin)
  } else if (rect.top < view.top + viewMargin) {
    contentElement.scrollTop -= (view.top + viewMargin) - rect.top
  }
}
window.addEventListener('resize', (): void => {
  if (activeToolbarBlock) publishLockedBlockAnchor(activeToolbarBlock)
  scrollFocusedEditableIntoView()
})

async function renderMermaidBlocks(root: HTMLElement, generation: number): Promise<void> {
  const blocks = root.querySelectorAll('.mermaid-block')
  for (let i = 0; i < blocks.length; i++) {
    const block = blocks[i] as HTMLElement
    const source = block.querySelector('.mermaid-source')?.textContent ?? ''
    try {
      const svg = await renderMermaidSvg(source)
      if (generation !== mermaidRenderGeneration || !block.isConnected) {
        return
      }
      const rendered = document.createElement('div')
      rendered.className = 'mermaid-rendered'
      rendered.setAttribute('role', 'img')
      rendered.setAttribute('aria-label', 'Mermaid 图表')
      rendered.innerHTML = svg
      block.appendChild(rendered)
    } catch (error) {
      if (generation !== mermaidRenderGeneration || !block.isConnected) {
        return
      }
      const fallback = document.createElement('div')
      fallback.className = 'mermaid-error'
      fallback.setAttribute('role', 'status')
      fallback.textContent = 'Mermaid 图语法错误，原代码保留在笔记中。'
      block.appendChild(fallback)
    }
  }
}

marked.setOptions({ gfm: true, breaks: false })

const api: MdPreviewApi = {
  isEditable(): boolean {
    return editable
  },

  isLockedTapActivation(): boolean {
    return replayingLockedTap
  },

  setContent(b64: string, sourceB64?: string, sourceMapB64?: string): void {
    if (presentationMode) return
    const text = b64decode(b64)
    contentGeneration++
    resetCodeEditSession()
    pendingCodeEdit = null
    lastLockedTapTarget = null
    // v2.49 49.1：重渲染整体替换 innerHTML，旧选中节点销毁；先摘引用避免悬空。
    selectedImage = null
    sourceText = sourceB64 === undefined ? text : b64decode(sourceB64)
    try {
      sourceEdits = sourceMapB64 === undefined ? [] : JSON.parse(b64decode(sourceMapB64))
    } catch {
      sourceEdits = []
    }
    const el = document.getElementById('content') as HTMLElement
    workspaceScrollRestoreGeneration++
    workspaceScrollRestorePending = false
    if (workspaceScrollTimer !== undefined) {
      window.clearTimeout(workspaceScrollTimer)
      workspaceScrollTimer = undefined
    }
    const split = splitFrontmatter(text)
    const sourceSplit = splitFrontmatter(sourceText)
    const tagsHtml = renderNoteTags(text, sourceText)
    const bodyOffset = text.length - split.body.length
    const bodyLineOffset = text.substring(0, bodyOffset).split('\n').length - 1
    const sourceBodyOffset = sourceText.length - sourceSplit.body.length
    const renderedBody = split.body.trim().length === 0
      ? { html: '', blocks: [] }
      : renderMarkdownWithSourceBlocks(split.body, bodyLineOffset, sourceBodyOffset, sourceEdits, bodyOffset)
    const bodyHtml = renderedBody.html
    if (tagsHtml.length === 0 && bodyHtml.length === 0) {
      mermaidRenderGeneration++
      mermaidRender = Promise.resolve()
      el.innerHTML = '<div class="preview-body"><div class="empty"></div></div>'
      sourceBlockGeometry = []
      observeSourceBlocks()
      configureEditableBlocks(el, bodyOffset)
      applyImmersiveState()
      updateImageBounds()
      console.log('[mdpreview] setContent: empty')
      return
    }
    el.innerHTML = `<div class="preview-body">${tagsHtml}${bodyHtml}</div>`
    const sourceBlocks = el.querySelectorAll('.preview-source-block')
    for (let index = 0; index < sourceBlocks.length && index < renderedBody.blocks.length; index++) {
      const block = sourceBlocks[index] as HTMLElement
      const source = renderedBody.blocks[index]
      block.dataset.sourceFrom = String(source.sourceStart)
      block.dataset.sourceTo = String(source.sourceEnd)
      block.dataset.sourceType = source.type
      annotateInlineItems(block, source)
    }
    observeSourceBlocks()
    configureEditableBlocks(el, bodyOffset)
    applyImmersiveState()
    const generation = ++mermaidRenderGeneration
    mermaidRender = renderMermaidBlocks(el, generation)
    localizeImages(el)
    updateImageBounds()
    // v2.113 / v2.114：图片几何先按完整 DOM 计算，再叠加标题折叠与遮挡显示态。
    applyHeadingFolds()
    applyReadingCover()
    console.log('[mdpreview] setContent: rendered')
  },

  setNoteDir(b64: string): void {
    noteDir = b64decode(b64)
  },

  setEditable(value: boolean): void {
    editable = value
    if (!editable) {
      contentElement.classList.remove('caret-reading-zone')
      notifySimpleTextFocus(false)
      if (codeEditSession !== null) codeEditSession.exiting = true
      for (const session of tableCellEditSessions.values()) {
        if (session === tableCellEditSession && session.target.isConnected) captureTableCellEdit(session)
        session.exiting = true
      }
      drainBlockSourceEdits()
    }
    if (!editable) lastLockedTapTarget = null
    // v2.49 49.1：退出编辑态时图片选中与浮条无意义，撤描边（只读点图走 openImage）。
    if (!editable) clearImageSelection()
    const split = splitFrontmatter(sourceText)
    const bodyOffset = sourceText.length - split.body.length
    configureEditableBlocks(contentElement, bodyOffset)
    applyImmersiveState()
    applyReadingCover()
  },

  // v2.34 34.5：沉浸阅读只读模式。不重跑 configureEditableBlocks（避免整块重配），
  // 只叠加 #content.immersive-reading 类并切换任务框可用性；退出时还原。
  setImmersiveReading(active: boolean): void {
    immersive = active
    if (active) {
      // 沉浸中任何编辑焦点立即撤掉（不进入编辑、不留光标/格式栏）。
      if (document.activeElement instanceof HTMLElement &&
        contentElement.contains(document.activeElement)) {
        document.activeElement.blur()
      }
      contentElement.classList.remove('caret-reading-zone')
      notifySimpleTextFocus(false)
      const selection = window.getSelection()
      if (selection) selection.removeAllRanges()
    }
    applyImmersiveState()
  },

  setPresentationMode(active: boolean): void {
    applyPresentationModeState(active)
  },

  presentationCommand(action: string): void {
    presentationCommand(action)
  },

  // v1.30 30.4：完成编辑 —— 收起软键盘（blur 当前可编辑块）、通知失焦，由原生收起停靠格式栏。
  finishSimpleEditing(): void {
    const active = document.activeElement
    if (active instanceof HTMLElement && active.isContentEditable && contentElement.contains(active)) {
      active.blur()
    }
    notifySimpleTextFocus(false)
  },

  // v2.34 34.4：沉浸阅读「编辑」退出 —— 聚焦首个可编辑块（简单模式由预览侧承接）。
  focusFirstEditableBlock(): void {
    focusFirstEditableBlock()
  },

  // Aa 面板避让系统选区 UI（faqs-arkui-669 思路）：开面板时只清 DOM 选区（隐藏手柄/胶囊菜单），
  // 不 blur（失焦会收起停靠格式栏）；selectionchange 的 rangeCount===0 分支不会覆盖
  // savedEditableSelection，关面板时重放它即可恢复高亮与手柄。合成中不清（会打断输入法）。
  suppressSelectionUI(): void {
    if (!editable || editableComposing) {
      return
    }
    const selection = window.getSelection()
    if (!selection || selection.rangeCount === 0) {
      return
    }
    if (!contentElement.contains(selection.getRangeAt(0).commonAncestorContainer)) {
      return
    }
    selection.removeAllRanges()
  },

  restoreSelectionUI(): void {
    if (!editable || editableComposing) {
      return
    }
    if (!savedEditableSelection || !contentElement.contains(savedEditableSelection.commonAncestorContainer)) {
      return
    }
    const selection = window.getSelection()
    if (!selection) {
      return
    }
    selection.removeAllRanges()
    selection.addRange(savedEditableSelection)
  },

  applyFormat(kind: string): void {
    if (!editable || editableComposing) return
    const allowed = ['paragraph', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'bold', 'italic', 'list', 'ordered', 'task', 'quote']
    if (!allowed.includes(kind)) return
    const selection = window.getSelection()
    if (!selection) return
    // 2026-12-05：savedEditableSelection 可能已脱离文档（块重渲染等），恢复前校验，
    // 与 editHistory / restoreSelectionUI 的调用点保持一致，坏选区直接用当前活选区。
    if (savedEditableSelection && contentElement.contains(savedEditableSelection.commonAncestorContainer)) {
      selection.removeAllRanges()
      selection.addRange(savedEditableSelection)
    }
    const range = selection.rangeCount > 0 ? selection.getRangeAt(0) : null
    const preWrapRange = range ? range.cloneRange() : null
    const start = range?.startContainer instanceof HTMLElement ? range.startContainer : range?.startContainer.parentElement
    const block = sourceBlockForNode(start ?? null)
    const tableCell = start?.closest('[data-simple-table-cell="true"]') as HTMLElement | null
    if (tableCell) {
      const end = range?.endContainer instanceof HTMLElement ? range.endContainer : range?.endContainer.parentElement
      if (tableCell.dataset.simpleTableEditable !== 'true' ||
        end?.closest('[data-simple-table-cell="true"]') !== tableCell) return
      if (kind !== 'bold' && kind !== 'italic') {
        const arkts = window.__arkts
        if (arkts && typeof arkts.onSimpleFormatUnsupported === 'function') {
          arkts.onSimpleFormatUnsupported()
        }
        return
      }
      startTableCellEditSession(tableCell)
      document.execCommand(kind)
      updateTableCellEditSessionFromDom(tableCell)
      return
    }
    const target = block ? editableElementFor(block) : null
    if (!block || !target || !target.isContentEditable) return
    const listWrapTarget = editableLineElementFor(start ?? null, block)
    const commands: Record<string, string> = {
      paragraph: 'P', h1: 'H1', h2: 'H2', h3: 'H3', h4: 'H4', h5: 'H5', h6: 'H6', quote: 'BLOCKQUOTE'
    }
    let caretItem: HTMLElement | null = null
    if (kind === 'task') {
      let item = start?.closest('li') as HTMLElement | null
      if (!item) {
        if (listWrapTarget) {
          item = wrapElementAsListItem(listWrapTarget, false)
        } else {
          document.execCommand('insertUnorderedList')
          const current = window.getSelection()?.anchorNode
          item = (current instanceof HTMLElement ? current : current?.parentElement)?.closest('li') as HTMLElement | null
        }
      }
      if (item) {
        caretItem = item
        let checkbox = item.querySelector(':scope > input[type="checkbox"]') as HTMLInputElement | null
        if (!checkbox) {
          // 三态循环第 1 态：普通列表项（无框）→ 新建未勾选框 ☐（- [ ] ）。
          checkbox = document.createElement('input')
          checkbox.type = 'checkbox'
          // 可编辑态新建的任务框必须可点（disabled 的框连事件都收不到）。
          checkbox.disabled = !editable
          checkbox.setAttribute('aria-label', '未完成待办')
          item.insertBefore(checkbox, item.firstChild)
        } else if (!checkbox.checked) {
          // 三态循环第 2 态：未勾选 ☐ → 已勾选 ☑（- [x] ）。
          checkbox.checked = true
          checkbox.setAttribute('aria-label', '已完成待办')
        } else {
          // 三态循环第 3 态：已勾选 ☑ → 移除勾选框，退回普通无序列表项（- ，圆点保留）。
          // 只移除 input 本身，<li>/<ul> 结构与文本节点原样保留；serializeList 对无框项
          // 自动输出普通 '- ' 标记。<li> 仍在，caretItem 继续指向它，末尾
          // restoreCaretAfterFormat 沿 2026-12-05 光标修复路径把光标放回本项。彻底退回
          // 段落（连圆点一起去掉）是 ☰ 列表按钮 unwrapListItemAsParagraph 的职责，不在此处理。
          checkbox.remove()
        }
      }
    } else if (kind === 'bold') document.execCommand('bold')
    else if (kind === 'italic') document.execCommand('italic')
    else if (kind === 'list' || kind === 'ordered') {
      if (listWrapTarget) {
        caretItem = wrapElementAsListItem(listWrapTarget, kind === 'ordered')
      } else {
        const item = start?.closest('li') as HTMLElement | null
        const list = item?.parentElement
        if (selection.isCollapsed && item && list instanceof HTMLElement &&
          (list.tagName === 'UL' || list.tagName === 'OL') && block.firstElementChild === list &&
          item.querySelector(':scope > ul, :scope > ol') === null) {
          if ((list.tagName === 'UL') === (kind === 'list')) caretItem = unwrapListItemAsParagraph(list, item)
          else {
            retagListElement(list, kind === 'ordered')
            caretItem = item
          }
        } else {
          document.execCommand(kind === 'ordered' ? 'insertOrderedList' : 'insertUnorderedList')
        }
      }
    }
    else document.execCommand('formatBlock', false, commands[kind])
    const updatedTarget = editableElementFor(block)
    replaceSourceBlock(block)
    if (updatedTarget) block.focus()
    // block.focus() 会把光标归零到块容器级并被 selectionchange 存成坏选区，
    // 必须在其之后把光标放回列表/任务操作的目标元素内（见 restoreCaretAfterFormat 注释）。
    restoreCaretAfterFormat(caretItem, preWrapRange)
  },

  editHistory(action: 'undo' | 'redo'): void {
    if (!editable || editableComposing) return
    const selection = window.getSelection()
    if (!selection) return
    if (savedEditableSelection && contentElement.contains(savedEditableSelection.commonAncestorContainer)) {
      selection.removeAllRanges()
      selection.addRange(savedEditableSelection)
    }
    if (selection.rangeCount === 0) return
    const range = selection.getRangeAt(0)
    const start = range.startContainer instanceof HTMLElement ? range.startContainer : range.startContainer.parentElement
    const block = sourceBlockForNode(start ?? null)
    const target = block ? editableElementFor(block) : null
    if (!block || !target || !target.isContentEditable) return
    const previousHtml = block.innerHTML
    const previousSource = sourceText
    document.execCommand(action)
    if (block.innerHTML === previousHtml) return
    if (sourceText === previousSource) replaceSourceBlock(block)
    const updatedTarget = editableElementFor(block)
    if (updatedTarget) updatedTarget.focus()
  },

  insertText(b64: string): void {
    if (!editable || editableComposing) return
    const text = b64decode(b64)
    const selection = window.getSelection()
    if (!selection) return
    if (savedEditableSelection) {
      selection.removeAllRanges()
      selection.addRange(savedEditableSelection)
    }
    if (selection.rangeCount === 0) return
    const range = selection.getRangeAt(0)
    const block = sourceBlockForNode(range.startContainer)
    const target = block ? editableElementFor(block) : null
    if (!block || !target || !target.isContentEditable) return
    const imageMatch = /^!\[([^\]]*)\]\((.+)\)$/.exec(text)
    if (imageMatch) {
      range.deleteContents()
      const wrapper = document.createElement('span')
      wrapper.className = 'preview-simple-inserted-image'
      wrapper.contentEditable = 'false'
      wrapper.dataset.sourceMarkdown = text
      const image = document.createElement('img')
      image.alt = imageMatch[1]
      // v2.20 20.4：剥掉 CommonMark 尖括号目标的一层 <>，否则带 <> 的 src 既请求不到
      // rawfile、又匹配不上 readAsset 的扩展名白名单，插入后立刻显示「图片不存在」。
      image.src = insertedImageDestination(imageMatch[2])
      wrapper.appendChild(image)
      range.insertNode(wrapper)
      range.setStartAfter(wrapper)
      range.collapse(true)
      selection.removeAllRanges()
      selection.addRange(range)
      localizeImages(block)
      replaceSourceBlock(block)
      return
    }
    range.deleteContents()
    const node = document.createTextNode(text)
    range.insertNode(node)
    range.setStartAfter(node)
    range.collapse(true)
    selection.removeAllRanges()
    selection.addRange(range)
    replaceSourceBlock(block)
  },

  flushEditableContent(id: number): void {
    if (editableChangeTimer !== undefined) {
      window.clearTimeout(editableChangeTimer)
      editableChangeTimer = undefined
    }
    drainBlockSourceEdits()
    if (pendingCodeEdit !== null || pendingTableCellEdit !== null || pendingTableSourceEdit !== null ||
      (codeEditSession !== null && codeEditSession.pendingText !== codeEditSession.committedText) ||
      Array.from(tableCellEditSessions.values()).some((session) => session.dirty)) {
      codeEditFlushWaiters.push(id)
      return
    }
    postEditableContent(id)
  },

  completeCodeBlockEdit(id: number, applied: boolean): void {
    const pending = pendingCodeEdit
    if (pending && pending.id === id) {
      pendingCodeEdit = null
      const session = pending.session
      session.inFlight = false
      if (!applied || !applyCodeSourcePatch(pending)) {
        session.target.textContent = session.committedText
        session.pendingText = session.committedText
        session.exiting = true
        finishCodeEditSession(session)
      } else {
        session.committedText = pending.bodyText
        if (session.pendingText === session.committedText) session.pendingText = session.committedText
      }
      drainBlockSourceEdits()
      notifyCodeEditWaiters()
      return
    }

    const tablePending = pendingTableCellEdit
    if (tablePending && tablePending.id === id) {
      pendingTableCellEdit = null
      const session = tablePending.session
      if (!applied || !applyTableCellSourcePatch(tablePending)) {
        if (session.target.isConnected) session.target.innerHTML = session.committedHtml
        session.pendingHtml = session.committedHtml
        session.pendingSource = session.expected
        session.dirty = false
        session.exiting = true
        finishTableCellEditSession(session)
      } else {
        session.committedHtml = tablePending.html
        session.dirty = session.pendingSource !== tablePending.replacement
        session.expected = tablePending.replacement
        if (!session.dirty && session.exiting) finishTableCellEditSession(session)
      }
      drainBlockSourceEdits()
      notifyCodeEditWaiters()
      return
    }

    const sourcePending = pendingTableSourceEdit
    if (!sourcePending || sourcePending.id !== id) return
    pendingTableSourceEdit = null
    if (!applied || !applyTableSourcePatch(sourcePending)) {
      notifyTableActionMessage('内容已变化，未应用表格操作')
    }
    notifyBlockEditingState()
    drainBlockSourceEdits()
    notifyCodeEditWaiters()
  },

  copyCodeBlock(from: number, to: number): void {
    const root = document.getElementById('content')
    const blocks = root?.querySelectorAll('.preview-source-block') ?? []
    const block = codeBlockForSourceRange(blocks, from, to)
    const target = block ? codeElementForBlock(block) : null
    if (!target) {
      notifyCodeBlockCopyFailed()
      return
    }
    notifyCodeBlockCopyContent(target.textContent ?? '')
  },

  setTheme(theme: string): void {
    document.documentElement.setAttribute('data-theme', theme === 'dark' ? 'dark' : 'light')
  },

  setPreviewZoomPercent(percent: number): void {
    setPreviewZoomPercent(percent)
  },

  setPreviewZoomControlsVisible(visible: boolean): void {
    setPreviewZoomControlsVisible(visible)
  },

  resetDocument(): void {
    resetPreviewDocument()
  },

  closeImageViewer(): void {
    closeImageViewer()
  },

  focusLockedBlock(from: number, to: number): void {
    focusLockedBlock(from, to)
  },

  applyTableStructureOperation(type: string, side: string, row: number, column: number,
    from: number, to: number): void {
    queueTableStructureOperation(type, side, row, column, from, to)
  },

  insertTable(rows: number, columns: number): void {
    if (!editable || editableComposing) return
    const selection = savedEditableSelection && contentElement.contains(
      savedEditableSelection.commonAncestorContainer) ? savedEditableSelection : window.getSelection()
    const node = selection && selection.rangeCount > 0
      ? selection.getRangeAt(0).startContainer : document.activeElement
    const cell = (node instanceof HTMLElement ? node : node?.parentElement)
      ?.closest('[data-simple-table-cell="true"]')
    if (cell) {
      notifyTableActionMessage('表格内不能再插入表格')
      return
    }
    const block = sourceBlockForNode(node)
    if (!block || block.dataset.sourceType === 'table') {
      notifyTableActionMessage('请先将光标放在正文中')
      return
    }
    const tableSource = createMarkdownTableSource(rows, columns,
      sourceText.includes('\r\n') ? '\r\n' : '\n')
    if (!tableSource || !queueTableInsertion(block, tableSource, rows, columns, false, '')) {
      notifyTableActionMessage('表格正在更新，请稍后重试')
    }
  },

  focusTableCell(from: number, to: number, row: number, column: number): void {
    if (!Number.isInteger(to) || to < from) return
    const blocks = contentElement.querySelectorAll('.preview-source-block[data-source-type="table"]')
    for (let index = 0; index < blocks.length; index++) {
      const block = blocks[index] as HTMLElement
      if (Number(block.dataset.sourceFrom) !== from || Number(block.dataset.sourceTo) !== to) continue
      focusTableCellAtSource(from, row, column)
      return
    }
  },

  activateLockedContent(from: number, to: number, inlineIndex: number = -1): void {
    activateLockedContent(from, to, inlineIndex)
  },

  setReadingCover(enabled: boolean, revealedIndices: number[]): void {
    readingCoverOn = Boolean(enabled)
    readingCoverRevealed = new Set(revealedIndices.filter((value) =>
      Number.isInteger(value) && value >= 0))
    applyReadingCover()
  },

  setHeadingFolds(indices: number[]): void {
    headingFoldedIndices = new Set(indices.filter((value) =>
      Number.isInteger(value) && value >= 0))
    applyHeadingFolds()
  },

  scrollToHeading(index: number): void {
    const heading = document.querySelector(`#content [data-chapter-index="${index}"]`)
    heading?.scrollIntoView({ block: 'start', behavior: 'smooth' })
  },

  scrollToSourceLine(line: number, lineProgress: number, viewportRatio: number,
    atStart: boolean, atEnd: boolean): void {
    workspaceUserScrollIntent = false
    workspaceUserScrollIntentReported = false
    if (workspaceUserScrollIntentTimer !== undefined) {
      window.clearTimeout(workspaceUserScrollIntentTimer)
      workspaceUserScrollIntentTimer = undefined
    }
    sourceFollowAnchor = {
      line: Number.isFinite(line) ? Math.max(1, Math.floor(line)) : 1,
      lineProgress: Number.isFinite(lineProgress) ? Math.max(0, Math.min(1, lineProgress)) : 0,
      viewportRatio: Number.isFinite(viewportRatio) ? Math.max(0, Math.min(1, viewportRatio)) : 0,
      atStart: atStart,
      atEnd: atEnd
    }
    scheduleSourceFollow()
  },

  cancelSourceFollow(): void {
    cancelSourceFollow()
  },

  async restoreScrollTop(top: number): Promise<void> {
    const content = document.getElementById('content') as HTMLElement
    const generation = ++workspaceScrollRestoreGeneration
    workspaceScrollRestorePending = true
    if (workspaceScrollTimer !== undefined) {
      window.clearTimeout(workspaceScrollTimer)
      workspaceScrollTimer = undefined
    }
    try {
      await mermaidRender
      await waitForLocalImages(content)
    } catch (error) {
      // Missing images or a failed diagram must not prevent the text position from restoring.
    }
    await nextRenderedFrame()
    if (generation !== workspaceScrollRestoreGeneration) {
      return
    }
    const safeTop = Number.isFinite(top) ? Math.max(0, top) : 0
    const maxTop = Math.max(0, content.scrollHeight - content.clientHeight)
    workspaceScrollReportSuppressedUntil = Date.now() + 250
    content.scrollTop = Math.min(safeTop, maxTop)
    window.setTimeout((): void => {
      if (generation === workspaceScrollRestoreGeneration) {
        workspaceScrollRestorePending = false
      }
    }, 250)
  },

  async requestShareCaptureMetrics(id: number): Promise<void> {
    try {
      await mermaidRender
      await waitForLocalImages(document.getElementById('content') as HTMLElement)
      await nextRenderedFrame()
      sendShareCaptureResult(id)
    } catch (error) {
      sendShareCaptureResult(id, String(error))
    }
  },

  async appendShareWatermark(id: number, settingsJson?: string): Promise<void> {
    try {
      let enabled = true
      let signature = ''
      if (typeof settingsJson === 'string' && settingsJson.length > 0) {
        try {
          const parsed = JSON.parse(settingsJson) as { enabled?: unknown; signature?: unknown }
          if (parsed && typeof parsed === 'object') {
            enabled = parsed.enabled !== false
            signature = typeof parsed.signature === 'string' ? parsed.signature : ''
          }
        } catch (parseError) {
          // 非法设置串按默认「开启、无署名」处理
        }
      }
      appendShareWatermark(document.getElementById('content') as HTMLElement, document,
        { enabled, signature })
      await nextRenderedFrame()
      sendShareCaptureResult(id)
    } catch (error) {
      sendShareCaptureResult(id, String(error))
    }
  },

  async prepareShareCapturePages(id: number, pageCount: number): Promise<void> {
    try {
      const content = document.getElementById('content') as HTMLElement
      const spacer = resetShareCaptureSpacer()
      const metrics = shareCaptureMetrics()
      if (!Number.isInteger(pageCount) || pageCount < 1 || metrics.viewportHeight <= 0) {
        throw new Error('分享图片分页参数无效')
      }
      const targetHeight = pageCount * metrics.viewportHeight
      spacer.style.height = `${shareCaptureBottomPadding(metrics.scrollHeight,
        metrics.viewportHeight, pageCount)}px`
      content.scrollTop = 0
      await nextRenderedFrame()
      if (content.scrollHeight < targetHeight) {
        throw new Error('分享预览高度不足，无法完整分页')
      }
      sendShareCaptureResult(id)
    } catch (error) {
      sendShareCaptureResult(id, String(error))
    }
  },

  async setShareCaptureScrollTop(id: number, top: number): Promise<void> {
    try {
      const content = document.getElementById('content') as HTMLElement
      if (!Number.isFinite(top) || top < 0) {
        throw new Error('分享图片滚动位置无效')
      }
      content.scrollTop = top
      await nextRenderedFrame()
      // 53.10：双 rAF 后再等一拍，给渲染服务留出合成时间——
      // XT2 实测仅双 rAF 时组件快照可能取到滚动前的旧表面（「两页重复」根因）。
      // v1.91 P2 曾删除此 64ms，真机复测旧帧重试率从 0.8% 飙到 87%、墙钟 15.5s→43.4s，
      // 净亏故回退（2026-11-20）。这 64ms 是 XT2 渲染合成的必要等待，不是冗余。
      // 数据与结论见 docs/engineering/分享预览渲染性能优化.md §3.3 / §4 P2。
      await new Promise<void>((resolve: () => void): void => {
        setTimeout((): void => {
          resolve()
        }, 64)
      })
      sendShareCaptureResult(id)
    } catch (error) {
      sendShareCaptureResult(id, String(error))
    }
  },

  onImageOcrResult(requestId: number, ok: boolean, textB64: string, messageB64: string): void {
    handleImageOcrResult(requestId, ok, textB64, messageB64)
  },

  onImageSuperResResult(requestId: number, ok: boolean, dataUri: string, messageB64: string): void {
    handleImageSuperResResult(requestId, ok, dataUri, messageB64)
  },

  onEnhancedImageSaved(requestId: number, ok: boolean, messageB64: string): void {
    handleEnhancedImageSaved(requestId, ok, messageB64)
  },

  clearImageSelection(): void {
    clearImageSelection()
  },

  openSelectedImageViewer(): void {
    if (selectedImage !== null && selectedImage.isConnected) {
      openImage(selectedImage)
    }
  }
}

window.__mdpreview = api
console.log('[mdpreview] script loaded')
