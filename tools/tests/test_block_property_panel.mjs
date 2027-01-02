import assert from 'node:assert/strict'
import test from 'node:test'
import { createRequire } from 'node:module'
import { readSourceFile } from './lib/source.mjs'

const root = new URL('../../', import.meta.url)
const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url))
const { transformSync } = require('esbuild')
const vm = require('node:vm')
const source = readSourceFile(new URL('entry/src/main/ets/pages/Index.ets', root))
const panelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPropertyPanel.ets', root))
const imagePanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelImagePanel.ets', root))
const linkPanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelLinkPanel.ets', root))
const wikiPanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelWikiPanel.ets', root))
const formulaPanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelFormulaPanel.ets', root))
const calloutPanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelCalloutPanel.ets', root))
// v2.108：列表块结构化编辑 UI 迁到独立子组件，29.5 的界面断言改读该文件。
const listPanelSource = readSourceFile(new URL('entry/src/main/ets/components/BlockPanelListPanel.ets', root))
const previewSource = readSourceFile(new URL('entry/src/main/ets/components/PreviewWebView.ets', root))
const mdpreviewSource = readSourceFile(new URL('web/mdpreview/src/index.ts', root))
const anchorChangeStart = source.indexOf('  private onBlockAnchorChange(pane: string, anchor: PreviewBlockAnchor | null): void {')
const anchorChangeEnd = source.indexOf('\n  private recordBlockToolbarPaneArea(', anchorChangeStart)
const panelStart = source.indexOf('  private hasBlockPropertyPanelForPane(')
const panelEnd = source.indexOf('\n  private calculateAnchoredPopupLayout(', panelStart)
// 2026-11-14 拆分后续：openBlockPropertyPanel 移到 PreviewBlockPanel / ProfFormatDock
// 之间的独立方法段，单独切片进 harness。
const openPanelStart = source.indexOf('  private openBlockPropertyPanel(pane: string, tappedAnchor: PreviewBlockAnchor | null = null): void {')
const openPanelEnd = source.indexOf('\n  @Builder\n  ProfFormatDock(', openPanelStart)
// 子组件推送消费段：handleAnchorPush → applyOpenPush / applyMergePush
// （真实链路是 @Watch(pushedAnchorSeq)，harness 里由 makeApp 的包装同步触发）。
const pushMethodsStart = panelSource.indexOf('  private handleAnchorPush(): void {')
const pushMethodsEnd = panelSource.indexOf('  // ---- 父组件方法同名委托', pushMethodsStart)
// 2026-11-14 拆分：面板 builder 与逻辑方法迁移到 components/BlockPropertyPanel.ets，
// 以下切片改读子组件文件；子组件里调用父回调的同名委托与 @Builder 不进 harness 类。
const blockIdBuilderStart = panelSource.indexOf('  BlockPanelBlockIdAction() {')
const blockIdBuilderEnd = panelSource.indexOf('\n  build() {', blockIdBuilderStart)
const panelBuilderStart = panelSource.indexOf('  build() {')
const panelBuilderEnd = panelSource.indexOf('\n  }\n\n}', panelBuilderStart)
const linkFieldBuilderStart = linkPanelSource.indexOf('  LinkField(')
const linkFieldBuilderEnd = linkPanelSource.indexOf('\n  build() {', linkFieldBuilderStart)
const linkMethodsStart = panelSource.indexOf('  private async loadBlockPanelLink()')
const linkMethodsEnd = panelSource.indexOf('\n  private async convertInlineCodeToPlainText()', linkMethodsStart)
const frontmatterMethodsStart = panelSource.indexOf('  private async loadBlockPanelFrontmatter()')
const frontmatterMethodsEnd = panelSource.indexOf('\n  private blockPanelCalloutTypeOptions()', frontmatterMethodsStart)
const movedMethodsStart = panelSource.indexOf('  private blockPanelTitleFor(anchor: PreviewBlockAnchor): string {')
const movedMethodsEnd = panelSource.indexOf('\n  @Builder', movedMethodsStart)
const imagePickerStart = source.indexOf('  private async pickImageForCurrentNote(')
const imagePickerEnd = source.indexOf('\n  /** 状态栏右侧读数', imagePickerStart)
const copyMethodsStart = panelSource.indexOf('  private async copyTextToPasteboard(')
const copyMethodsEnd = panelSource.indexOf('\n  private async changeBlockCodeLanguage(', copyMethodsStart)
const copyCodeMethodStart = source.indexOf('  private async copyCodeTextToPasteboard(')
const copyCodeMethodEnd = source.indexOf('\n  private isCurrentBlockSourceTarget(', copyCodeMethodStart)
assert.ok(anchorChangeStart >= 0 && anchorChangeEnd > anchorChangeStart)
assert.ok(panelStart >= 0 && panelEnd > panelStart)
assert.ok(openPanelStart >= 0 && openPanelEnd > openPanelStart)
assert.ok(pushMethodsStart >= 0 && pushMethodsEnd > pushMethodsStart)
assert.ok(blockIdBuilderStart >= 0 && blockIdBuilderEnd > blockIdBuilderStart)
assert.ok(panelBuilderStart >= 0 && panelBuilderEnd > panelBuilderStart)
assert.ok(linkFieldBuilderStart >= 0 && linkFieldBuilderEnd > linkFieldBuilderStart)
assert.ok(linkMethodsStart >= 0 && linkMethodsEnd > linkMethodsStart)
assert.ok(frontmatterMethodsStart >= 0 && frontmatterMethodsEnd > frontmatterMethodsStart)
assert.ok(movedMethodsStart >= 0 && movedMethodsEnd > movedMethodsStart)
assert.ok(imagePickerStart >= 0 && imagePickerEnd > imagePickerStart)
assert.ok(copyMethodsStart >= 0 && copyMethodsEnd > copyMethodsStart)
assert.ok(copyCodeMethodStart >= 0 && copyCodeMethodEnd > copyCodeMethodStart)

const inlineParserSource = readSourceFile(
  new URL('entry/src/main/ets/model/MarkdownInlineParser.ets', root)
)
// 2026-11-13 起 .md/.markdown 显示名收敛到 common/NoteDisplayName.ets，Index 的
// blockPanelWikiDisplayText 改调它，harness 注入同一实现。
const noteDisplayNameModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    readSourceFile(new URL('entry/src/main/ets/common/NoteDisplayName.ets', root)) +
    '\nmodule.exports = { noteDisplayName, noteDisplayNameOfPath };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  { module: noteDisplayNameModule }
)
// 2026-12-15 起路径手剥收敛到 common/NotePath.ets，Index 的 parentDirectoryOf /
// imageFileExtension 等改调模块自由函数，harness 注入同一实现（替代旧的实例桩）。
const notePathModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    readSourceFile(new URL('entry/src/main/ets/common/NotePath.ets', root)) +
    '\nmodule.exports = { noteFileName, parentDirectoryOf, noteFolderForPath, imageFileExtension };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  { module: notePathModule }
)
const inlineParserModule = { exports: {} }
vm.runInNewContext(
  transformSync(`${inlineParserSource}\nmodule.exports = MarkdownInlineParser;`, {
    loader: 'ts',
    format: 'cjs'
  }).code,
  { module: inlineParserModule }
)
const complexEditSource = readSourceFile(
  new URL('entry/src/main/ets/model/MarkdownComplexBlockEdit.ets', root)
)
const complexEditModule = { exports: {} }
vm.runInNewContext(
  transformSync(`${complexEditSource}\nmodule.exports = MarkdownComplexBlockEdit;`, {
    loader: 'ts',
    format: 'cjs'
  }).code,
  { module: complexEditModule }
)
const wikiParserSource = readSourceFile(
  new URL('entry/src/main/ets/model/WikiLinkParser.ets', root)
)
const wikiParserModule = { exports: {} }
vm.runInNewContext(
  transformSync(`${wikiParserSource}\nmodule.exports = WikiLinkParser;`, {
    loader: 'ts',
    format: 'cjs'
  }).code,
  {
    module: wikiParserModule,
    require: () => ({ BridgeCodec: { encode: (value) => value } })
  }
)
// 2026-12-23 重构：块属性面板的纯文本 / 选项推导外移 model/BlockPanelText.ets，
// 组件保留同名薄委托；harness 注入真实模块（依赖用已有桩）。
const blockPanelTextSource = readSourceFile(
  new URL('entry/src/main/ets/model/BlockPanelText.ets', root)
)
const blockPanelTextModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    blockPanelTextSource.slice(blockPanelTextSource.indexOf('export interface ListKindOption')) +
    '\nmodule.exports = { BlockPanelText };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  {
    module: blockPanelTextModule,
    MarkdownComplexBlockEdit: complexEditModule.exports,
    WikiLinkParser: wikiParserModule.exports,
    NoteShareService: {
      isRemoteImage: (source) => source.startsWith('//') || /^(https?:|data:|blob:)/i.test(source)
    },
    noteDisplayNameOfPath: noteDisplayNameModule.exports.noteDisplayNameOfPath
  }
)
// 2027-01-02 重构（§9.2 阶段三第一步）：写回链纯几何 / 校验外移 model/BlockPanelWriteChain.ets，
// harness 注入同一实现。
const writeChainSource = readSourceFile(
  new URL('entry/src/main/ets/model/BlockPanelWriteChain.ets', root)
)
const writeChainModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    writeChainSource.replace(/^import .*;\n/gm, '').replace(/^export /gm, '') +
    '\nmodule.exports = { isInlineBlockAnchorTarget, inlineWriteRange, inlineWriteSourceMatches, shiftInlineAnchor };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  { module: writeChainModule }
)
const blockPanelTitleForStart = panelSource.indexOf('export function blockPanelTitleFor(anchor: PreviewBlockAnchor): string {')
const blockPanelTitleForEnd = panelSource.indexOf('\n}', blockPanelTitleForStart) + 2
const blockPanelTitleForModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    panelSource.slice(blockPanelTitleForStart, blockPanelTitleForEnd).replace('export function', 'function') +
    '\nmodule.exports = { blockPanelTitleFor };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  { module: blockPanelTitleForModule }
)
const isSameBlockPanelTargetStart = previewSource.indexOf('export function isSameBlockPanelTarget(')
const isSameBlockPanelTargetEnd = previewSource.indexOf('\n}', isSameBlockPanelTargetStart) + 2
const isSameBlockPanelTargetModule = { exports: {} }
vm.runInNewContext(
  transformSync(
    previewSource.slice(isSameBlockPanelTargetStart, isSameBlockPanelTargetEnd).replace('export function', 'function') +
    '\nmodule.exports = { isSameBlockPanelTarget };',
    { loader: 'ts', format: 'cjs' }
  ).code,
  { module: isSameBlockPanelTargetModule }
)
const code = transformSync(
  `class BlockPanelHarness {
    ${source.slice(anchorChangeStart, anchorChangeEnd).trim()}
    ${source.slice(panelStart, panelEnd).trim()}
    ${source.slice(openPanelStart, openPanelEnd).trim()}
    ${panelSource.slice(pushMethodsStart, pushMethodsEnd).trim()}
    ${panelSource.slice(linkMethodsStart, linkMethodsEnd).trim()}
    ${panelSource.slice(frontmatterMethodsStart, frontmatterMethodsEnd).trim()}
    ${panelSource.slice(movedMethodsStart, movedMethodsEnd).trim()}
    ${source.slice(imagePickerStart, imagePickerEnd).trim()}
  }; module.exports = BlockPanelHarness;`,
  { loader: 'ts', format: 'cjs' }
).code
const copyMethodsCode = transformSync(
  `class CodeCopyHarness {
    ${panelSource.slice(copyMethodsStart, copyMethodsEnd).trim()}
    ${source.slice(copyCodeMethodStart, copyCodeMethodEnd).trim()}
  }; module.exports = CodeCopyHarness;`,
  { loader: 'ts', format: 'cjs' }
).code

function makeApp() {
  const notices = []
  const removedImageAssets = []
  const indexedImageAssets = []
  const movedToTrash = []
  const imageReferenceCountCalls = []
  // 默认 2：多引用 → 替换后保留旧附件、不移动文件（既有 20.3 替换用例的预期）。
  let imageReferenceCount = 2
  let importPickedImage = async () => ({
    markdownReference: '![new](attachments/new.png)',
    assetPath: 'attachments/new.png'
  })
  let wikiFiles = ['target.md', 'folder/next.md']
  const context = vm.createContext({
    module: { exports: {} },
    noteDisplayName: noteDisplayNameModule.exports.noteDisplayName,
    noteDisplayNameOfPath: noteDisplayNameModule.exports.noteDisplayNameOfPath,
    noteFileName: notePathModule.exports.noteFileName,
    parentDirectoryOf: notePathModule.exports.parentDirectoryOf,
    noteFolderForPath: notePathModule.exports.noteFolderForPath,
    imageFileExtension: notePathModule.exports.imageFileExtension,
    MarkdownInlineParser: inlineParserModule.exports,
    MarkdownComplexBlockEdit: complexEditModule.exports,
    WikiLinkParser: wikiParserModule.exports,
    BlockPanelText: blockPanelTextModule.exports.BlockPanelText,
    isInlineBlockAnchorTarget: writeChainModule.exports.isInlineBlockAnchorTarget,
    inlineWriteRange: writeChainModule.exports.inlineWriteRange,
    inlineWriteSourceMatches: writeChainModule.exports.inlineWriteSourceMatches,
    shiftInlineAnchor: writeChainModule.exports.shiftInlineAnchor,
    blockPanelTitleFor: blockPanelTitleForModule.exports.blockPanelTitleFor,
    isSameBlockPanelTarget: isSameBlockPanelTargetModule.exports.isSameBlockPanelTarget,
    WikiLinkService: {
      files: () => wikiFiles,
      resolve: (target, sourcePath, files) =>
        wikiParserModule.exports.resolve(target, sourcePath, files)
    },
    NoteShareService: {
      isRemoteImage: (source) => source.startsWith('//') || /^(https?:|data:|blob:)/i.test(source)
    },
    NoteImageService: {
      selectedUri: (uris) => uris.length > 0 ? uris[0] : '',
      importPickedImage: (...args) => importPickedImage(...args),
      removeImportedImage: (...args) => removedImageAssets.push(args)
    },
    // v2.50：替换图片自动清理旧附件链路的服务桩。计数默认返回 2（多引用 → 保留文件，
    // 不移动任何附件，与既有 20.3 替换断言 removedImageAssets 为空兼容）；需要单引用
    // 清理路径的用例通过 app.setImageReferenceCount() 改写返回值。
    TrashService: {
      countImageReferences: (...args) => {
        imageReferenceCountCalls.push(args)
        return imageReferenceCount
      },
      moveBinaryToTrash: async (...args) => {
        movedToTrash.push(args)
        return args[2]
      }
    },
    ImageReferenceScan: {
      resolveReference: (folder, destination) =>
        destination.startsWith('../') ? destination.slice(3) : destination
    },
    // v2.15：文搜图索引挂点（失败不阻塞导入主链路，harness 只记录入索引调用）。
    VisionIndexSync: {
      indexImageSilently: (...args) => indexedImageAssets.push(args[2] ?? '')
    },
    photoAccessHelper: {
      PhotoSelectOptions: class {},
      PhotoViewPicker: class {
        async select() {
          return { photoUris: ['picker-uri'] }
        }
      },
      PhotoViewMIMETypes: { IMAGE_TYPE: 'image' }
    },
    VaultRegistry: { get: () => ({ abilityContext: () => ({}) }) },
    Breakpoint: { SM: 'SM' },
    Placement: { TopLeft: 'top-left', BottomLeft: 'bottom-left' },
    SheetSize: { MEDIUM: 'medium', FIT_CONTENT: 'fit-content' },
    SheetType: { BOTTOM: 'bottom', POPUP: 'popup' },
    KeyType: { Down: 'down' },
    KeyCode: { KEYCODE_ESCAPE: 27 },
    Color: { Transparent: 'transparent' },
    Size: { blockPanelW: 380, blockSourceW: 480, menuMaxH: 560, touch: 48 },
    Space: { s1: 4, s2: 8 },
    WorkspaceEditGuard: {
      isUnsaved: () => false,
      mark: () => {},
      clear: () => {}
    },
    promptAction: { showToast: ({ message }) => notices.push(message) }
  })
  vm.runInContext(code, context)
  const app = new context.module.exports()
  // 真实链路：Index.openBlockPropertyPanel 只置 pushedAnchor/Seq，子组件由
  // @Watch(pushedAnchorSeq) + sheetSide 匹配消费推送；harness 在这里同步走这一跳。
  const openPanelFromIndex = app.openBlockPropertyPanel.bind(app)
  app.openBlockPropertyPanel = (pane, tappedAnchor) => {
    app.sheetSide = pane
    openPanelFromIndex(pane, tappedAnchor)
    app.handleAnchorPush()
  }
  Object.assign(app, {
    notices,
    removedImageAssets,
    indexedImageAssets,
    movedToTrash,
    imageReferenceCountCalls,
    setImageImport(handler) { importPickedImage = handler },
    setImageReferenceCount(count) { imageReferenceCount = count },
    // v2.50 替换清理链路触达的 Index 方法桩（harness 类只切片了部分方法）。
    refreshFileTree() {},
    trashSeq: 0,
    undoSnaps: [],
    showUndo(message, snap) { this.undoSnaps.push({ message, snap }) },
    toastRegistryError(prefix, error) { notices.push(prefix) },
    setWikiFiles(files) { wikiFiles = files },
    experienceMode: 'simple',
    topView: 'note',
    breakpoint: 'MD',
    activePane: 'left',
    currentVaultId: 'vault-a',
    rightOpenRequestId: 7,
    leftOpenRequestId: 7,
    leftBlockPanelOpen: false,
    rightBlockPanelOpen: false,
    blockPanelPlacement: 'bottom-left',
    blockPanelSubtitle: '',
    leftBlockAnchor: null,
    rightBlockAnchor: null,
    blockPanelSourceVaultId: '',
    blockPanelSourcePath: '',
    blockSourceEditing: false,
    blockSourceDraft: '',
    blockSourceBlockType: '',
    blockSourceFrom: 0,
    blockSourceTo: 0,
    blockSourceDocumentRevision: 0,
    blockSourceOpenRequestId: 0,
    leftBlockToolbarPaneArea: [0, 0, 400, 600],
    rightBlockToolbarPaneArea: [400, 0, 400, 600],
    setActivePane(pane) { this.activePane = pane },
    isPaneEditable() { return true },
    notePaneVisible() { return true },
    paneFilePath() { return 'note.md' },
    editorBridgeForPane() { return this.editorBridge },
    flushSimplePreviewChanges: async () => '',
    scheduleSave() {},
    scheduleRightSave() {},
    editorDirty: false,
    rightEditorDirty: false,
    updateBlockToolbarLayout() {},
    calculateAnchoredPopupLayout(_pane, _paneArea, _anchorArea, width) {
      return { placement: 'top-left', offsetX: -120, offsetY: -8, width, maxHeight: 240 }
    },
    previewBridgeForPane() { return this.previewBridge },
    onTitleChange(title) { this.blockPanelTitle = title },
    onSubtitleChange(subtitle) { this.blockPanelSubtitle = subtitle },
    onSourceEditingChange(editing) { this.blockSourceEditing = editing },
    onDirtyChange(pane, dirty) {
      if (pane === 'right') {
        this.rightEditorDirty = dirty
      } else {
        this.editorDirty = dirty
      }
    },
    isDirty(pane) { return pane === 'right' ? this.rightEditorDirty : this.editorDirty }
  })
  app.previewBridge = { focused: [], activated: [], focusBlock(from, to) {
    this.focused.push([from, to])
  }, activateLockedContent(from, to, inlineIndex) {
    this.activated.push([from, to, inlineIndex])
  }, clearImageSelection() {} }
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => ''
  }
  return app
}

function prepareCalloutPanel(source, prefix = '', suffix = '') {
  const app = makeApp()
  const fullSource = prefix + source + suffix
  const from = prefix.length
  const to = from + source.length
  const anchor = {
    type: 'callout', tapType: '', from, to, inlineItems: [],
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const writes = []
  const history = []
  let content = fullSource
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = anchor
  app.blockPanelInlineItems = []
  app.leftBlockPanelOpen = true
  app.rightBlockPanelOpen = false
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.blockPanelCalloutReady = false
  app.blockPanelCalloutSaveTail = Promise.resolve()
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => content,
    replaceBlockSource: async (...args) => {
      writes.push(args)
      if (app.editorBridge.currentDocumentRevision !== args[4] ||
        content.slice(args[0], args[1]) !== args[2]) {
        return false
      }
      history.push(content)
      content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
      app.editorBridge.currentDocumentRevision++
      return true
    },
    undo: () => {
      if (history.length > 0) {
        content = history.pop()
        app.editorBridge.currentDocumentRevision++
      }
    },
    content: () => content,
    writes,
    history
  }
  return { app, anchor, writes, history, content: () => content }
}

function prepareFrontmatterPanel(raw, suffix = '') {
  const app = makeApp()
  const anchor = {
    type: 'frontmatter', tapType: '', from: 0, to: raw.length, inlineItems: [],
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const writes = []
  const history = []
  let content = raw + suffix
  Object.assign(app, {
    blockPanelPane: 'left',
    blockPanelAnchor: anchor,
    blockPanelInlineItems: [],
    leftBlockPanelOpen: true,
    rightBlockPanelOpen: false,
    blockPanelSourceVaultId: 'vault-a',
    blockPanelSourcePath: 'note.md',
    blockPanelFrontmatterReady: false,
    blockPanelFrontmatterSaveTail: Promise.resolve(),
    blockPanelFrontmatterSaving: false,
    updateBlockPropertyPanelLayout() {}
  })
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => content,
    replaceBlockSource: async (...args) => {
      writes.push(args)
      if (app.editorBridge.currentDocumentRevision !== args[4] ||
        content.slice(args[0], args[1]) !== args[2]) {
        return false
      }
      history.push(content)
      content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
      app.editorBridge.currentDocumentRevision++
      return true
    },
    undo: () => {
      if (history.length > 0) {
        content = history.pop()
        app.editorBridge.currentDocumentRevision++
      }
    },
    content: () => content,
    writes,
    history
  }
  return { app, anchor, writes, history, content: () => content }
}

function prepareWikiPanel(source, files = ['target.md', 'folder/next.md']) {
  const app = makeApp()
  app.setWikiFiles(files)
  const item = { index: 0, type: 'wikilink', from: 0, to: source.length }
  const anchor = {
    type: 'paragraph', tapType: 'wikilink', from: 0, to: source.length,
    inlineItems: [item], inlineIndex: 0, itemFrom: 0, itemTo: source.length,
    x: 160, y: 200, width: 100, height: 40
  }
  let content = source
  const history = []
  const writes = []
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = anchor
  app.blockPanelInlineItems = [item]
  app.leftBlockPanelOpen = true
  app.rightBlockPanelOpen = false
  app.activePane = 'left'
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => content,
    replaceBlockSource: async (...args) => {
      writes.push(args)
      if (app.editorBridge.currentDocumentRevision !== args[4] ||
        content.slice(args[0], args[1]) !== args[2]) {
        return false
      }
      history.push(content)
      content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
      app.editorBridge.currentDocumentRevision++
      return true
    },
    undo: () => {
      if (history.length > 0) {
        content = history.pop()
        app.editorBridge.currentDocumentRevision++
      }
    }
  }
  return {
    app,
    history,
    writes,
    content: () => content,
    setContent: (nextContent) => { content = nextContent }
  }
}

function prepareImagePanel(source, imageFrom, imageTo) {
  const app = makeApp()
  const item = { index: 0, type: 'image', from: imageFrom, to: imageTo }
  const anchor = {
    type: 'paragraph', tapType: 'image', from: 0, to: source.length,
    inlineItems: [item], inlineIndex: 0, itemFrom: imageFrom, itemTo: imageTo,
    x: 160, y: 200, width: 100, height: 40
  }
  let content = source
  const writes = []
  const history = []
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = anchor
  app.blockPanelInlineItems = [item]
  app.leftBlockPanelOpen = true
  app.rightBlockPanelOpen = false
  app.activePane = 'left'
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => content,
    replaceBlockSource: async (...args) => {
      writes.push(args)
      if (app.editorBridge.currentDocumentRevision !== args[4] ||
        content.slice(args[0], args[1]) !== args[2]) {
        return false
      }
      history.push(content)
      content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
      app.editorBridge.currentDocumentRevision++
      return true
    },
    undo: () => {
      if (history.length > 0) {
        content = history.pop()
        app.editorBridge.currentDocumentRevision++
      }
    }
  }
  app.closeBlockPropertyPanel = () => {
    app.leftBlockPanelOpen = false
    app.rightBlockPanelOpen = false
  }
  return { app, writes, history, content: () => content }
}

const linkAnchor = {
  type: 'paragraph', tapType: 'link', from: 12, to: 32,
  inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1,
  x: 160, y: 200, width: 40, height: 20
}

test('a tapped anchor opens its pane panel and clamps the popup host inside that pane', () => {
  const app = makeApp()
  app.openBlockPropertyPanel('left', linkAnchor)

  assert.equal(app.leftBlockPanelOpen, true)
  assert.equal(app.rightBlockPanelOpen, false)
  assert.equal(app.blockPanelTitle, '链接')
  assert.equal(app.blockPanelActionLabel(), '打开链接')
  assert.equal(app.blockPanelHostX, 12)
  assert.equal(app.blockPanelHostY, 192)
  assert.equal(app.blockPanelPlacement, 'top-left')
  assert.deepEqual(Array.from(app.blockPanelAnchorGeometry('left')), [12, 192, 4, 4])
})

test('opening a paragraph inline link starts loading the selected link', () => {
  const item = { index: 1, type: 'link', from: 24, to: 50 }
  const paragraphAnchor = {
    type: 'paragraph', tapType: '', from: 10, to: 60, inlineItems: [item],
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const app = makeApp()
  let loads = 0
  app.loadBlockPanelLink = async () => { loads++ }
  app.openBlockPropertyPanel('left', paragraphAnchor)
  app.openBlockInlineItem(item)

  assert.equal(loads, 1)
  assert.equal(app.blockPanelLinkReady, false)
  assert.equal(app.blockPanelLinkMessage, '正在读取链接…')
})

test('21.2 loads and edits only a callout range, preserving outside source and undo', async () => {
  const raw = '> [!note] Old title\r\n> body\r\n'
  const prefix = '前文\n\n'
  const suffix = '\n\n后文'
  const { app, writes, history, content } = prepareCalloutPanel(raw, prefix, suffix)
  await app.loadBlockPanelCallout()

  assert.equal(app.blockPanelCalloutTitle, 'Old title')
  assert.equal(app.blockPanelCalloutFold, '')
  await app.saveBlockPanelCalloutField('title', 'New title')
  await app.saveBlockPanelCalloutType(7)
  await app.saveBlockPanelCalloutFold(2)

  assert.equal(content(), `${prefix}> [!warning]- New title\r\n> body\r\n${suffix}`)
  assert.equal(writes.length, 3)
  assert.equal(writes[0][0], prefix.length)
  assert.equal(writes[0][2], raw)
  assert.equal(writes[0][3], '> [!note] New title\r\n> body\r\n')
  assert.deepEqual(Array.from(history), [
    `${prefix}${raw}${suffix}`,
    `${prefix}> [!note] New title\r\n> body\r\n${suffix}`,
    `${prefix}> [!warning] New title\r\n> body\r\n${suffix}`
  ])
  app.editorBridge.undo()
  app.editorBridge.undo()
  app.editorBridge.undo()
  assert.equal(content(), `${prefix}${raw}${suffix}`)
})

test('21.2 unknown callout types keep their type and expose no type or fold controls', async () => {
  const raw = '> [!vendor_kind]- Old title\n> body\n'
  const { app, writes, content } = prepareCalloutPanel(raw)
  await app.loadBlockPanelCallout()

  assert.equal(app.blockPanelCalloutModel.knownType, false)
  assert.equal(app.blockPanelCalloutModel.type, 'vendor_kind')
  await app.saveBlockPanelCalloutField('title', 'New title')

  assert.equal(content(), '> [!vendor_kind]- New title\n> body\n')
  assert.equal(writes.length, 1)
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /BlockPanelCalloutPanel\(\{/)
  assert.match(builder, /knownType: this\.blockPanelCalloutModel !== null && this\.blockPanelCalloutModel\.knownType/)
  assert.match(calloutPanelSource, /if \(this\.knownType\)[\s\S]*?Select\(this\.typeOptions\)[\s\S]*?if \(this\.knownType\)/)
  assert.match(calloutPanelSource, /类型 · 保留：\$\{this\.typeText\}/)
})

test('21.3 loads and edits only frontmatter, preserving outside source and undo', async () => {
  const raw = '---\r\ntitle: Original\r\ntags:\r\n  - old\r\nnested:\r\n  path: keep\r\n---\r\n'
  const suffix = '\r\n# Body\r\n'
  const { app, writes, history, content } = prepareFrontmatterPanel(raw, suffix)
  await app.loadBlockPanelFrontmatter()

  assert.equal(app.blockPanelFrontmatterModel.properties.length, 3)
  assert.equal(app.blockPanelFrontmatterMessage, '')
  await app.saveBlockPanelFrontmatterProperty('set', 'title', 'Updated')
  await app.saveBlockPanelFrontmatterProperty('set', 'tags', 'new, work')
  await app.saveBlockPanelFrontmatterProperty('add', 'published', 'true')
  await app.saveBlockPanelFrontmatterProperty('remove', 'nested', '')

  assert.equal(content(), '---\r\ntitle: Updated\r\ntags:\r\n  - new\r\n  - work\r\npublished: true\r\n---\r\n' + suffix)
  assert.equal(writes.length, 4)
  assert.equal(writes[0][0], 0)
  assert.equal(writes[0][1], raw.length)
  assert.equal(writes[0][2], raw)
  assert.equal(history.length, 4)
  const undoCount = history.length
  for (let index = 0; index < undoCount; index++) app.editorBridge.undo()
  assert.equal(content(), raw + suffix)
})

test('21.3 malformed YAML loads read-only without replacing source', async () => {
  const raw = '---\ntitle value\n---\n'
  const { app, writes, content } = prepareFrontmatterPanel(raw)
  await app.loadBlockPanelFrontmatter()
  assert.equal(app.blockPanelFrontmatterModel, null)
  assert.match(app.blockPanelFrontmatterMessage, /只读|安全编辑/)
  assert.equal(await app.saveBlockPanelFrontmatterProperty('set', 'title', 'unsafe'), false)
  assert.equal(writes.length, 0)
  assert.equal(content(), raw)
})

function prepareLinkEditor(app, content) {
  const history = []
  const calls = []
  const editor = {
    currentDocumentRevision: 11,
    getContent: async () => content,
    replaceBlockSource: async (...args) => {
      calls.push(args)
      if (editor.currentDocumentRevision !== args[4] ||
        content.slice(args[0], args[1]) !== args[2]) {
        return false
      }
      history.push(content)
      content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
      editor.currentDocumentRevision++
      return true
    },
    undo: () => {
      if (history.length === 0) return
      content = history.pop()
      editor.currentDocumentRevision++
    },
    content: () => content,
    history,
    calls
  }
  app.editorBridge = editor
  app.blockPanelPane = 'left'
  app.leftBlockPanelOpen = true
  app.rightBlockPanelOpen = false
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  return editor
}

function makeSelectedLinkAnchor(content, linkFrom, linkTo, inlineIndex = 1) {
  const item = { index: inlineIndex, type: 'link', from: linkFrom, to: linkTo }
  return {
    type: 'paragraph', tapType: 'link', from: 0, to: content.length,
    inlineItems: [item], inlineIndex, itemFrom: linkFrom, itemTo: linkTo,
    x: 160, y: 200, width: 100, height: 40
  }
}

test('20.1 loads and edits only the selected link range, preserving other inline items', async () => {
  const content = '前文 [一](https://first.test) 与 [二](https://second.test) 后文'
  const linkFrom = content.indexOf('[二]')
  const linkTo = content.indexOf(')', linkFrom) + 1
  const app = makeApp()
  const scheduled = []
  app.scheduleSave = () => scheduled.push('left')
  app.scheduleRightSave = () => scheduled.push('right')
  const editor = prepareLinkEditor(app, content)
  app.blockPanelAnchor = makeSelectedLinkAnchor(content, linkFrom, linkTo)

  await app.loadBlockPanelLink()
  assert.equal(app.blockPanelLinkLabel, '二')
  assert.equal(app.blockPanelLinkDestination, 'https://second.test')

  app.blockPanelLinkLabel = '改名'
  await app.saveBlockPanelLinkField('label')
  app.blockPanelLinkDestination = 'https://updated.test/path'
  await app.saveBlockPanelLinkField('destination')

  assert.equal(
    editor.content(),
    '前文 [一](https://first.test) 与 [改名](https://updated.test/path) 后文'
  )
  assert.equal(editor.calls.length, 2)
  assert.equal(editor.calls[0][2], '[二](https://second.test)')
  assert.equal(editor.calls[0][3], '[改名](https://second.test)')
  assert.equal(editor.calls[1][2], '[改名](https://second.test)')
  assert.equal(editor.calls[1][3], '[改名](https://updated.test/path)')
  assert.deepEqual(scheduled, ['left', 'left'])
  assert.equal(app.editorDirty, true)
  assert.equal(app.blockPanelAnchor.itemTo - app.blockPanelAnchor.itemFrom,
    '[改名](https://updated.test/path)'.length)
})

test('20.1 rejects an empty destination without writing the note', async () => {
  const content = '前 [链接](https://example.test) 后'
  const linkFrom = content.indexOf('[链接]')
  const linkTo = content.indexOf(')', linkFrom) + 1
  const app = makeApp()
  const editor = prepareLinkEditor(app, content)
  app.blockPanelAnchor = makeSelectedLinkAnchor(content, linkFrom, linkTo)
  await app.loadBlockPanelLink()
  app.blockPanelLinkDestination = '   '

  await app.saveBlockPanelLinkField('destination')

  assert.equal(editor.content(), content)
  assert.equal(editor.calls.length, 0)
  assert.deepEqual(app.notices, ['地址不能为空或包含空格，未修改链接'])
})

test('20.1 unlink preserves the label and one undo restores exact Markdown', async () => {
  const content = '前文 [显示 \\[文字\\]](https://example.test/a\\(b\\)) 后文'
  const linkFrom = content.indexOf('[')
  const linkTo = content.lastIndexOf(')') + 1
  const app = makeApp()
  const editor = prepareLinkEditor(app, content)
  app.blockPanelAnchor = makeSelectedLinkAnchor(content, linkFrom, linkTo)
  app.closeBlockPropertyPanel = () => {}
  await app.loadBlockPanelLink()

  await app.unlinkBlockPanelLink()

  assert.equal(editor.content(), '前文 显示 [文字] 后文')
  assert.equal(editor.history.length, 1)
  editor.undo()
  assert.equal(editor.content(), content)
})

test('20.1 unsupported link forms remain read-only and preserve a source-edit route', async () => {
  const content = '前 [链接](https://example.test "说明") 后'
  const linkFrom = content.indexOf('[链接]')
  const linkTo = content.indexOf(')', linkFrom) + 1
  const app = makeApp()
  const editor = prepareLinkEditor(app, content)
  app.blockPanelAnchor = makeSelectedLinkAnchor(content, linkFrom, linkTo)

  await app.loadBlockPanelLink()

  assert.equal(app.blockPanelLinkParts, null)
  assert.equal(app.blockPanelLinkMessage, '此链接写法暂不支持结构化编辑')
  assert.equal(editor.content(), content)
})

test('20.1 reports a failed write once and leaves the source unchanged', async () => {
  const content = '前 [链接](https://example.test) 后'
  const linkFrom = content.indexOf('[链接]')
  const linkTo = content.indexOf(')', linkFrom) + 1
  const app = makeApp()
  const editor = prepareLinkEditor(app, content)
  app.blockPanelAnchor = makeSelectedLinkAnchor(content, linkFrom, linkTo)
  await app.loadBlockPanelLink()
  editor.replaceBlockSource = async () => { throw new Error('write failed') }
  app.blockPanelLinkLabel = '新标题'

  await app.saveBlockPanelLinkField('label')

  assert.equal(editor.content(), content)
  assert.deepEqual(app.notices, ['修改链接失败，请重试'])
})

test('source editing widens the anchored panel to the source-drawer token', () => {
  const app = makeApp()
  app.openBlockPropertyPanel('left', linkAnchor)
  assert.equal(app.blockPanelWidth, 380)
  app.blockSourceEditing = true
  app.updateBlockPropertyPanelLayout('left')
  assert.equal(app.blockPanelWidth, 480)
})

test('selection refresh preserves the tap action and a cleared selection does not dismiss the panel', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.leftBlockPanelOpen = true

  app.onBlockAnchorChange('left', {
    type: 'paragraph', tapType: '', from: 12, to: 32,
    inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 170, y: 220, width: 40, height: 20
  })
  assert.equal(app.blockPanelAnchor.tapType, 'link')
  assert.equal(app.blockPanelAnchor.y, 220)
  assert.equal(app.blockPanelTitle, '链接')

  app.onBlockAnchorChange('left', null)
  assert.equal(app.leftBlockPanelOpen, true)
})

test('content actions run after dismissal; normal close restores focus only to the current pane', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.blockPanelPendingAction = true
  app.onBlockPropertyPanelDisappear()
  assert.deepEqual(app.previewBridge.activated, [[12, 32, -1]])
  assert.deepEqual(app.previewBridge.focused, [])

  const closeApp = makeApp()
  closeApp.blockPanelPane = 'left'
  closeApp.blockPanelAnchor = linkAnchor
  closeApp.blockPanelSourceVaultId = 'vault-a'
  closeApp.blockPanelSourcePath = 'note.md'
  closeApp.blockPanelRestoreFocus = true
  closeApp.onBlockPropertyPanelDisappear()
  assert.deepEqual(closeApp.previewBridge.focused, [[12, 32]])
  closeApp.activePane = 'right'
  closeApp.onBlockPropertyPanelDisappear()
  assert.deepEqual(closeApp.previewBridge.focused, [[12, 32]])
})

test('paragraph item rows open a precise item panel without losing the parent source range', () => {
  const item = { index: 1, type: 'link', from: 24, to: 42 }
  const paragraphAnchor = {
    type: 'paragraph', tapType: '', from: 10, to: 60, inlineItems: [item],
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const app = makeApp()
  app.openBlockPropertyPanel('left', paragraphAnchor)

  assert.equal(app.blockPanelTitle, '这一段')
  assert.equal(app.blockPanelInlineItemLabel(item), '链接 1')
  assert.equal(app.blockSourceActionLabel(), '以源码编辑这一段')
  assert.equal(app.blockSourceDescription(), '只显示这一段的 Markdown，保存后只替换这一段')

  app.openBlockInlineItem(item)
  assert.equal(app.blockPanelTitle, '链接')
  assert.equal(app.blockPanelAnchor.inlineIndex, 1)
  assert.deepEqual(app.blockPanelAnchor.inlineItems, [item])
  assert.equal(app.blockSourceActionLabel(), '以源码编辑这一项')
  assert.equal(app.blockSourceDescription(), '只显示这一项的 Markdown，保存后只替换这一项')
})

test('selection refresh preserves the chosen repeated inline target through action replay', () => {
  const items = [
    { index: 0, type: 'link', from: 16, to: 32 },
    { index: 1, type: 'link', from: 36, to: 54 }
  ]
  const paragraphAnchor = {
    type: 'paragraph', tapType: '', from: 10, to: 60, inlineItems: items,
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const app = makeApp()
  app.openBlockPropertyPanel('left', paragraphAnchor)
  app.openBlockInlineItem(items[1])
  app.onBlockAnchorChange('left', {
    ...paragraphAnchor,
    x: 170,
    y: 220
  })

  assert.equal(app.blockPanelAnchor.inlineIndex, 1)
  assert.equal(app.blockPanelAnchor.itemFrom, 36)
  assert.equal(app.blockPanelAnchor.itemTo, 54)
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.blockPanelPendingAction = true
  app.onBlockPropertyPanelDisappear()
  assert.deepEqual(app.previewBridge.activated, [[10, 60, 1]])
})

test('plain-text action unwraps only the selected inline code in either pane', async () => {
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /\.onClick\(\(\): void => \{ void this\.performBlockPanelAction\(\); \}\)/)

  for (const pane of ['left', 'right']) {
    const sourceText = pane === 'left'
      ? 'left: before ``a`b`` after'
      : 'right: before `value` after'
    const itemFrom = sourceText.indexOf('`')
    const itemTo = sourceText.indexOf(' after')
    const item = { index: 0, type: 'inlinecode', from: itemFrom, to: itemTo }
    const paragraphAnchor = {
      type: 'paragraph', tapType: '', from: 0, to: sourceText.length,
      inlineItems: [item], inlineIndex: -1, itemFrom: -1, itemTo: -1,
      x: 160, y: 200, width: 100, height: 40
    }
    const calls = []
    let content = sourceText
    const editor = {
      currentDocumentRevision: 11,
      getContent: async () => content,
      replaceBlockSource: async (...args) => {
        calls.push(args)
        if (content.slice(args[0], args[1]) !== args[2]) return false
        content = content.slice(0, args[0]) + args[3] + content.slice(args[1])
        editor.currentDocumentRevision++
        return true
      }
    }
    const app = makeApp()
    app.editorBridgeForPane = (targetPane) => {
      assert.equal(targetPane, pane)
      return editor
    }
    app.openBlockPropertyPanel(pane, paragraphAnchor)
    app.openBlockInlineItem(item)
    app.onBlockAnchorChange(pane, { ...paragraphAnchor, x: 170, y: 220 })

    assert.equal(app.blockPanelPane, pane)
    assert.equal(app.blockPanelAnchor.tapType, 'inlinecode')
    assert.equal(app.blockPanelAnchor.inlineIndex, item.index)
    assert.equal(app.blockPanelAnchor.itemFrom, item.from)
    assert.equal(app.blockPanelAnchor.itemTo, item.to)
    assert.equal(app.blockPanelActionLabel(), '转为纯文本')

    await app.performBlockPanelAction()

    assert.equal(content, pane === 'left' ? 'left: before a`b after' : 'right: before value after')
    assert.equal(calls.length, 1)
    assert.deepEqual(calls[0].slice(0, 4), [
      item.from,
      item.to,
      sourceText.slice(item.from, item.to),
      pane === 'left' ? 'a`b' : 'value'
    ])
    assert.equal(app.leftBlockPanelOpen || app.rightBlockPanelOpen, false)
    assert.deepEqual(app.previewBridge.activated, [])
  }
})

test('inline item source drawer reads only the selected exact source range', async () => {
  const source = '前文 [重复](https://first.test) 与 [重复](https://second.test) 后文'
  const firstFrom = source.indexOf('[重复]')
  const firstTo = source.indexOf(')', firstFrom) + 1
  const secondFrom = source.indexOf('[重复]', firstFrom + 1)
  const secondTo = source.indexOf(')', secondFrom) + 1
  const items = [
    { index: 0, type: 'link', from: firstFrom, to: firstTo },
    { index: 1, type: 'link', from: secondFrom, to: secondTo }
  ]
  const paragraphAnchor = {
    type: 'paragraph', tapType: '', from: 0, to: source.length, inlineItems: items,
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const app = makeApp()
  app.editorBridge.getContent = async () => source
  app.openBlockPropertyPanel('left', paragraphAnchor)
  app.openBlockInlineItem(items[1])
  await app.openBlockSourceDrawer()

  assert.equal(app.blockSourceFrom, secondFrom)
  assert.equal(app.blockSourceTo, secondTo)
  assert.equal(app.blockSourceDraft, '[重复](https://second.test)')
  assert.equal(app.blockSourceEditing, true)
})

test('async source opening is canceled if the selected inline item changes', async () => {
  const source = '前文 [一](https://a.test) 与 [二](https://b.test) 后文'
  const items = [
    { index: 0, type: 'link', from: source.indexOf('[一]'), to: source.indexOf(')', source.indexOf('[一]')) + 1 },
    { index: 1, type: 'link', from: source.indexOf('[二]'), to: source.indexOf(')', source.indexOf('[二]')) + 1 }
  ]
  const paragraphAnchor = {
    type: 'paragraph', tapType: '', from: 0, to: source.length, inlineItems: items,
    inlineIndex: -1, itemFrom: -1, itemTo: -1,
    x: 160, y: 200, width: 100, height: 40
  }
  const app = makeApp()
  app.editorBridge.getContent = async () => source
  app.openBlockPropertyPanel('left', paragraphAnchor)
  app.openBlockInlineItem(items[0])
  app.flushSimplePreviewChanges = async () => {
    app.blockPanelAnchor = {
      ...app.blockPanelAnchor,
      inlineIndex: items[1].index,
      itemFrom: items[1].from,
      itemTo: items[1].to
    }
    return ''
  }
  await app.openBlockSourceDrawer()

  assert.equal(app.blockSourceEditing, false)
  assert.equal(app.blockSourceDraft, '')
})

test('changing the anchor closes the panel without restoring focus to the old block', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.blockPanelRestoreFocus = true
  app.leftBlockPanelOpen = true

  app.onBlockAnchorChange('left', {
    type: 'table', tapType: '', from: 40, to: 72,
    x: 170, y: 240, width: 200, height: 80
  })
  app.onBlockPropertyPanelDisappear()

  assert.equal(app.leftBlockPanelOpen, false)
  assert.deepEqual(app.previewBridge.focused, [])
})

test('replacing preview content closes its panel and cancels a pending stale action', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.blockPanelPendingAction = true
  app.blockPanelRestoreFocus = true
  app.leftBlockPanelOpen = true

  app.onPreviewContentReplacing('left')
  app.onBlockPropertyPanelDisappear()

  assert.equal(app.leftBlockPanelOpen, false)
  assert.equal(app.leftBlockAnchor, null)
  assert.deepEqual(app.previewBridge.activated, [])
  assert.deepEqual(app.previewBridge.focused, [])
})

test('content replacement cancels a pending action after dismissal but before disappearance', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.blockPanelPendingAction = true
  app.blockPanelRestoreFocus = false

  app.onPreviewContentReplacing('left')
  app.onBlockPropertyPanelDisappear()

  assert.deepEqual(app.previewBridge.activated, [])
  assert.deepEqual(app.previewBridge.focused, [])
})

test('Escape closes the panel and its disappearance restores focus to the source block', () => {
  const app = makeApp()
  app.blockPanelPane = 'left'
  app.blockPanelAnchor = linkAnchor
  app.blockPanelSourceVaultId = 'vault-a'
  app.blockPanelSourcePath = 'note.md'
  app.leftBlockPanelOpen = true
  app.onBlockPropertyPanelKey({ type: 'down', keyCode: 27 })
  assert.equal(app.leftBlockPanelOpen, false)
  app.onBlockPropertyPanelDisappear()
  assert.deepEqual(app.previewBridge.focused, [[12, 32]])
})

test('single-screen uses a bottom sheet and wide screens use an anchored popup', () => {
  const app = makeApp()
  app.blockPanelTitle = '表格'
  app.breakpoint = 'SM'
  const singleScreen = app.blockPanelSheetOptions()
  assert.equal(singleScreen.height, 'medium')
  assert.equal(singleScreen.preferType, 'bottom')
  assert.equal(singleScreen.dragBar, true)

  app.breakpoint = 'MD'
  const wideScreen = app.blockPanelSheetOptions()
  assert.equal(wideScreen.height, 'fit-content')
  assert.equal(wideScreen.preferType, 'popup')
  assert.equal(wideScreen.placement, 'bottom-left')
  assert.equal(wideScreen.dragBar, false)
})

test('20.1 link panel shows the open action, address, editable fields and unlink action', () => {
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /tapType === 'link'/)
  assert.match(builder, /BlockPanelLinkPanel\(\{/)
  assert.match(builder, /destinationPreview: this\.blockPanelLinkParts !== null/)
  assert.match(builder, /onDraftChange:/)
  assert.match(builder, /onUnlink:/)
  const linkPanel = linkPanelSource.slice(linkFieldBuilderStart, linkFieldBuilderEnd)
  assert.match(linkPanel,
    /LinkField\(label: string, field: string, value: string, placeholder: string\)[\s\S]*不自动补全协议/)
  assert.match(linkPanelSource, /this\.LinkField\('显示文字', 'label', this\.linkLabel, '链接上显示的文字'\)/)
  assert.match(linkPanelSource, /this\.LinkField\('地址', 'destination', this\.linkDestination, '链接地址'\)/)
  assert.match(linkPanelSource, /this\.onUnlink\(\)/)
})

test('20.2 tapping a wiki link opens its panel and starts loading it', () => {
  const app = makeApp()
  const anchor = {
    ...linkAnchor,
    tapType: 'wikilink',
    inlineIndex: 0,
    itemFrom: 12,
    itemTo: 32
  }
  let loads = 0
  app.loadBlockPanelWikiLink = async () => { loads++ }

  app.openBlockPropertyPanel('left', anchor)

  assert.equal(app.blockPanelTitle, '双链')
  assert.equal(app.blockPanelWikiReady, false)
  assert.equal(app.blockPanelWikiMessage, '正在读取双链…')
  assert.equal(loads, 1)
})

test('20.2 opens the wiki-link panel and loads the current-vault target and alias', async () => {
  const { app } = prepareWikiPanel('[[target.md|Visible title]]')

  await app.loadBlockPanelWikiLink()

  assert.equal(app.blockPanelWikiReady, true)
  assert.equal(app.blockPanelWikiTarget, 'target.md')
  assert.equal(app.blockPanelWikiAlias, 'Visible title')
  assert.equal(app.blockPanelWikiResolutionStatus, 'resolved')
  assert.equal(app.blockPanelWikiResolutionPath, 'target.md')
  assert.equal(app.blockPanelWikiMessage, '')
  assert.equal(app.blockPanelActionLabel(), '打开目标笔记')
  assert.deepEqual(
    Array.from(app.blockPanelWikiSelectOptions(), (option) => option.value),
    ['./target.md', 'folder/next.md']
  )
})

test('20.2 property panel binds target selection, alias editing, and unlinking', () => {
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /tapType === 'wikilink'/)
  assert.match(builder, /BlockPanelWikiPanel\(\{/)
  assert.match(builder, /onTargetSelect:/)
  assert.match(builder, /onAliasDraftChange:/)
  assert.match(builder, /onAliasCommit:/)
  assert.match(builder, /onUnlink:/)
  assert.match(wikiPanelSource, /Select\(BlockPanelText\.wikiSelectOptions\(this\.files\)\)/)
  assert.match(wikiPanelSource, /this\.onTargetSelect\(value\);/)
  assert.match(wikiPanelSource, /this\.AliasField\(\)/)
  assert.match(wikiPanelSource, /this\.onUnlink\(\);/)
  // 2026-12-23 起双链提示文案随纯文本推导外移 BlockPanelText。
  assert.match(blockPanelTextSource, /标题锚点暂不支持跳转/)
})

test('20.2 missing targets remain editable and changing the alias preserves the target', async () => {
  const { app, content } = prepareWikiPanel('[[missing.md|Old label]]', ['target.md'])
  await app.loadBlockPanelWikiLink()

  assert.equal(app.blockPanelWikiResolutionStatus, 'missing')
  assert.match(app.blockPanelWikiMessage, /目标笔记还没有创建/)
  assert.equal(app.blockPanelActionLabel(), '')
  await app.saveBlockPanelWikiField('alias', 'New label')

  assert.equal(content(), '[[missing.md|New label]]')
  assert.equal(app.blockPanelWikiTarget, 'missing.md')
  assert.equal(app.blockPanelWikiAlias, 'New label')
  assert.match(app.blockPanelWikiMessage, /目标笔记还没有创建/)
  await app.saveBlockPanelWikiField('target', './target.md')
  assert.equal(content(), '[[./target.md|New label]]')
  assert.equal(app.blockPanelWikiResolutionStatus, 'resolved')
})

test('20.2 title anchors explain that jumping is unsupported but allow target replacement', async () => {
  const original = '[[target.md#Intro|Jump]]'
  const { app, content } = prepareWikiPanel(original)
  await app.loadBlockPanelWikiLink()

  assert.match(app.blockPanelWikiMessage, /标题锚点暂不支持跳转/)
  assert.equal(app.blockPanelActionLabel(), '')
  await app.saveBlockPanelWikiField('target', './target.md')

  assert.equal(content(), '[[./target.md|Jump]]')
  assert.equal(app.blockPanelWikiResolutionStatus, 'resolved')
  assert.equal(app.blockPanelActionLabel(), '打开目标笔记')
  app.editorBridge.undo()
  assert.equal(content(), original)
})

test('20.2 clearing the alias removes its separator and unlinking retains visible text', async () => {
  const clearAlias = prepareWikiPanel('[[folder/next.md|Visible]]')
  await clearAlias.app.loadBlockPanelWikiLink()
  await clearAlias.app.saveBlockPanelWikiField('alias', '')
  assert.equal(clearAlias.content(), '[[folder/next.md]]')

  const removeAlias = prepareWikiPanel('[[folder/next.md|Visible]]')
  await removeAlias.app.loadBlockPanelWikiLink()
  removeAlias.app.closeBlockPropertyPanel = () => {}
  await removeAlias.app.unlinkBlockPanelWiki()
  assert.equal(removeAlias.content(), 'Visible')

  const removeDefaultLabel = prepareWikiPanel('[[folder/next.md]]')
  await removeDefaultLabel.app.loadBlockPanelWikiLink()
  removeDefaultLabel.app.closeBlockPropertyPanel = () => {}
  await removeDefaultLabel.app.unlinkBlockPanelWiki()
  assert.equal(removeDefaultLabel.content(), 'next')
})

test('20.2 opens resolved targets in the other pane without invoking missing-note creation', async () => {
  const resolved = prepareWikiPanel('[[folder/next.md]]')
  await resolved.app.loadBlockPanelWikiLink()
  const opened = []
  const closed = []
  resolved.app.closeBlockPropertyPanel = (restoreFocus) => closed.push(restoreFocus)
  resolved.app.openFileInOtherPane = (path) => opened.push(path)
  resolved.app.handleWikiLinkClick = () => assert.fail('must not use the preview click path')

  await resolved.app.performBlockPanelAction()

  assert.deepEqual(opened, ['folder/next.md'])
  assert.deepEqual(closed, [false])

  const missing = prepareWikiPanel('[[missing.md]]')
  await missing.app.loadBlockPanelWikiLink()
  missing.app.closeBlockPropertyPanel = () => assert.fail('missing targets must not close and open')
  missing.app.openFileInOtherPane = () => assert.fail('missing targets must not open')
  await missing.app.performBlockPanelAction()
})

test('20.2 stale source ranges reject wiki-link edits without writing', async () => {
  const { app, content, writes, setContent } = prepareWikiPanel('[[target.md|Old]]')
  await app.loadBlockPanelWikiLink()
  setContent('the source changed')
  app.editorBridge.currentDocumentRevision++

  await app.saveBlockPanelWikiField('alias', 'New')

  assert.equal(content(), 'the source changed')
  assert.equal(writes.length, 0)
})

test('20.3 image width and deletion touch only the selected image range and undo as one edit', async () => {
  const original = '前文 ![本地图片|360](attachments/old.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app, writes, history, content } = prepareImagePanel(original, imageFrom, imageTo)

  await app.loadBlockPanelImage()
  assert.equal(app.blockPanelImageReady, true)
  assert.equal(app.blockPanelImageAlt, '本地图片')
  assert.equal(app.blockPanelImageWidth, '360')
  assert.equal(app.blockPanelImageRemote(), false)

  await app.saveBlockPanelImageField('width', '480')
  assert.equal(content(), '前文 ![本地图片|480](attachments/old.png) 后文')
  assert.deepEqual(writes[0].slice(0, 4), [
    imageFrom,
    imageTo,
    '![本地图片|360](attachments/old.png)',
    '![本地图片|480](attachments/old.png)'
  ])
  assert.equal(history.length, 1)
  app.editorBridge.undo()
  assert.equal(content(), original)

  await app.loadBlockPanelImage()
  await app.deleteBlockPanelImage()
  assert.equal(content(), '前文  后文')
  assert.equal(history.length, 1)
  assert.doesNotMatch(panelSource.slice(panelSource.indexOf('private async deleteBlockPanelImage()'),
    panelSource.indexOf('\n  private openBlockPanelWikiTarget()', panelSource.indexOf('private async deleteBlockPanelImage()'))),
  /NoteImageService/)
})

test('20.3 external image addresses are editable while local image paths are not', async () => {
  const original = '前文 ![远端图|240](<https://example.test/old.png>) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app, writes, content } = prepareImagePanel(original, imageFrom, imageTo)
  await app.loadBlockPanelImage()

  assert.equal(app.blockPanelImageRemote(), true)
  await app.saveBlockPanelImageField('destination', '  ')
  assert.equal(writes.length, 0)
  assert.equal(app.notices.at(-1), '图片地址不能为空或包含空格，未修改')

  await app.saveBlockPanelImageField('destination', 'https://example.test/new.png')
  assert.equal(content(), '前文 ![远端图|240](<https://example.test/new.png>) 后文')
  assert.equal(writes.length, 1)

  const local = prepareImagePanel(
    '![本地](attachments/image.png)', 0, '![本地](attachments/image.png)'.length
  )
  await local.app.loadBlockPanelImage()
  await local.app.saveBlockPanelImageField('destination', 'https://example.test/new.png')
  assert.equal(local.writes.length, 0)
})

test('20.3 replacing a local image preserves its alt text and width in one source replacement', async () => {
  const original = '前文 ![本地图片|360](attachments/old.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app } = prepareImagePanel(original, imageFrom, imageTo)
  const writes = []
  app.currentFilePath = 'note.md'
  app.previewBridge.ready = true
  app.replaceBlockPanelInlineSource = async (...args) => {
    writes.push(args)
    return true
  }
  await app.loadBlockPanelImage()

  await app.pickImageForCurrentNote('left', true, app.imageReplaceContext())

  assert.deepEqual(writes[0].slice(0, 2), [
    '![本地图片|360](attachments/old.png)',
    '![本地图片|360](attachments/new.png)'
  ])
  assert.deepEqual(app.removedImageAssets, [])
})

test('20.3 removes only the new attachment when the selected image changes during import', async () => {
  const original = '前文 ![本地图片](attachments/old.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app, content } = prepareImagePanel(original, imageFrom, imageTo)
  const writes = []
  app.currentFilePath = 'note.md'
  app.previewBridge.ready = true
  app.replaceBlockPanelInlineSource = async (...args) => {
    writes.push(args)
    return true
  }
  app.setImageImport(async () => {
    app.editorBridge.currentDocumentRevision++
    return { markdownReference: '![new](attachments/new.png)', assetPath: 'attachments/new.png' }
  })
  await app.loadBlockPanelImage()

  await app.pickImageForCurrentNote('left', true, app.imageReplaceContext())

  assert.equal(content(), original)
  assert.equal(writes.length, 0)
  assert.equal(app.removedImageAssets.length, 1)
  assert.equal(app.removedImageAssets[0][1], 'vault-a')
  assert.equal(app.removedImageAssets[0][2], 'attachments/new.png')
  assert.equal(app.notices.at(-1), '图片已变化，未替换')
})

test('50.1 单引用本地图替换后：旧附件入回收站并弹带替换快照的撤销条', async () => {
  const original = '前文 ![旧图](attachments/old.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app } = prepareImagePanel(original, imageFrom, imageTo)
  const writes = []
  app.currentFilePath = 'note.md'
  app.previewBridge.ready = true
  app.replaceBlockPanelInlineSource = async (...args) => {
    writes.push(args)
    return true
  }
  app.setImageReferenceCount(1)
  await app.loadBlockPanelImage()

  await app.pickImageForCurrentNote('left', true, app.imageReplaceContext())

  // 引用照常改写。
  assert.equal(writes.length, 1)
  // 旧附件被移入回收站，目标是旧图的库内路径（不是新图）。
  assert.equal(app.movedToTrash.length, 1)
  assert.equal(app.movedToTrash[0][2], 'attachments/old.png')
  // 新图不被回滚删除。
  assert.deepEqual(app.removedImageAssets, [])
  // 撤销条带 v2.50 替换快照：含新旧引用与新图路径。
  assert.equal(app.undoSnaps.length, 1)
  const snap = app.undoSnaps[0].snap
  assert.equal(snap.imageReplace, true)
  assert.equal(snap.imageRaw, '![旧图](attachments/old.png)')
  // 替换保留原 alt（与 20.3 alt 保留语义一致），只换 destination。
  assert.equal(snap.imageReplacementRaw, '![旧图](attachments/new.png)')
  assert.equal(snap.imageNewAssetPath, 'attachments/new.png')
  assert.match(app.undoSnaps[0].message, /old\.png/)
  // 计数在替换前针对旧库内路径调用一次。
  assert.equal(app.imageReferenceCountCalls.length, 1)
  assert.equal(app.imageReferenceCountCalls[0][2], 'attachments/old.png')
})

test('50.1 多引用本地图替换后：保留旧附件、不弹撤销条，toast 引用数', async () => {
  const original = '前文 ![共享图](attachments/shared.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app } = prepareImagePanel(original, imageFrom, imageTo)
  app.currentFilePath = 'note.md'
  app.previewBridge.ready = true
  app.replaceBlockPanelInlineSource = async () => true
  app.setImageReferenceCount(3)
  await app.loadBlockPanelImage()

  await app.pickImageForCurrentNote('left', true, app.imageReplaceContext())

  assert.deepEqual(app.movedToTrash, [])
  assert.deepEqual(app.undoSnaps, [])
  assert.equal(app.notices.at(-1), '该图片还被 3 处引用，已保留附件文件')
})

test('50.1 远程图片替换：跳过全库计数与附件清理，不弹撤销条', async () => {
  const original = '前文 ![网络图](https://example.test/old.png) 后文'
  const imageFrom = original.indexOf('![')
  const imageTo = original.indexOf(')', imageFrom) + 1
  const { app } = prepareImagePanel(original, imageFrom, imageTo)
  app.currentFilePath = 'note.md'
  app.previewBridge.ready = true
  app.replaceBlockPanelInlineSource = async () => true
  await app.loadBlockPanelImage()

  await app.pickImageForCurrentNote('left', true, app.imageReplaceContext())

  assert.deepEqual(app.imageReferenceCountCalls, [])
  assert.deepEqual(app.movedToTrash, [])
  assert.deepEqual(app.undoSnaps, [])
})

test('20.3 image panel only offers address editing for external images', () => {
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /tapType === 'image'/)
  assert.match(builder, /remote: this\.blockPanelImageRemote\(\)/)
  assert.match(imagePanelSource, /if \(this\.remote\) \{[\s\S]*?this\.ImageField\('destination', '图片地址', this\.destination, 'https:\/\/…'\)/)
  assert.match(imagePanelSource, /if \(!this\.remote\) \{[\s\S]*?\.enabled\(!this\.pickerBusy\)[\s\S]*?this\.onReplace\(\);/)
  assert.match(imagePanelSource, /this\.onDelete\(\);/)
  assert.match(source, /private async pickImageForCurrentNote\([\s\S]*NoteImageService\.importPickedImage/)
})

test('language picker changes only the language range and retains updated panel state', async () => {
  const source = '```javascript\nconsole.log(1)\n```'
  const calls = []
  const app = makeApp()
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => source,
    replaceBlockSource: async (...args) => {
      calls.push(args)
      app.editorBridge.currentDocumentRevision++
      return true
    }
  }
  const codeAnchor = {
    type: 'code', tapType: '', from: 0, to: source.length,
    inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1,
    codeLanguage: 'javascript', codeLanguageFrom: 3, codeLanguageTo: 13,
    codeLanguageSelectable: true, codeLanguages: ['', 'javascript', 'python'], codeEditable: true,
    x: 160, y: 200, width: 180, height: 100
  }
  app.openBlockPropertyPanel('left', codeAnchor)

  await app.changeBlockCodeLanguage('python')

  assert.equal(calls.length, 1)
  assert.deepEqual(calls[0].slice(0, 4), [3, 13, 'javascript', 'python'])
  assert.equal(app.blockPanelAnchor.codeLanguage, 'python')
  assert.equal(app.blockPanelAnchor.codeLanguageTo, 9)
  assert.equal(app.blockPanelAnchor.to, source.length - 'javascript'.length + 'python'.length)
})

test('unknown code languages are not exposed as language edits', async () => {
  let reads = 0
  const app = makeApp()
  app.editorBridge = {
    currentDocumentRevision: 11,
    getContent: async () => { reads++; return '```custom\ncode\n```' },
    replaceBlockSource: async () => { throw new Error('must not write') }
  }
  const codeAnchor = {
    type: 'code', tapType: '', from: 0, to: 18,
    inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1,
    codeLanguage: 'custom', codeLanguageFrom: 3, codeLanguageTo: 9,
    codeLanguageSelectable: false, codeLanguages: ['', 'python'], codeEditable: true,
    x: 160, y: 200, width: 180, height: 100
  }
  app.openBlockPropertyPanel('left', codeAnchor)

  await app.changeBlockCodeLanguage('python')

  assert.equal(reads, 0)
  assert.equal(app.blockPanelAnchor.codeLanguage, 'custom')
})

// 2026-12-15 起剪贴板样板收口 common/Clipboard.copyPlainText，切片类里不再直连
// pasteboard；harness 注入与生产同形的桩（写入记录 + 成功/失败 toast），failWrite
// 通过闭包开关模拟剪贴板不可用。
function makeClipboardStub(writes, notices, failWriteRef) {
  return {
    copyPlainText: async (content, successMessage, failureMessage) => {
      try {
        if (failWriteRef.fail) throw new Error('pasteboard unavailable')
        writes.push({ mimeType: 'text/plain', value: content })
        notices.push(successMessage)
      } catch (_error) {
        notices.push(failureMessage)
      }
    }
  }
}

test('code copy writes only the supplied text and the panel targets its selected pane range', async () => {
  const writes = []
  const notices = []
  let failWrite = false
  const context = vm.createContext({
    module: { exports: {} },
    MarkdownComplexBlockEdit: complexEditModule.exports,
    ...makeClipboardStub(writes, notices, { get fail() { return failWrite } }),
    promptAction: { showToast: ({ message }) => notices.push(message) }
  })
  vm.runInContext(copyMethodsCode, context)
  const app = new context.module.exports()

  await app.copyCodeTextToPasteboard('const answer = 42')
  await app.copyCodeTextToPasteboard('')
  assert.equal(writes.length, 2)
  assert.equal(writes[0].mimeType, 'text/plain')
  assert.equal(writes[0].value, 'const answer = 42')
  assert.equal(writes[1].value, '')
  assert.deepEqual(notices.slice(0, 2), ['已复制代码', '已复制代码'])

  failWrite = true
  await app.copyCodeTextToPasteboard('private body')
  assert.equal(writes.length, 2)
  assert.equal(notices[2], '复制代码失败，请重试')

  const requests = []
  app.blockPanelPane = 'right'
  app.blockPanelAnchor = { type: 'code', from: 16, to: 48 }
  app.previewBridgeForPane = (pane) => ({
    copyCodeBlock: (from, to) => requests.push([pane, from, to])
  })
  app.copyCodeBlockFromPanel()
  assert.deepEqual(requests, [['right', 16, 48]])
})

test('21.5 paragraph block link copies the current ID and never creates a missing one', async () => {
  const writes = []
  const notices = []
  let source = 'Paragraph text ^note-1'
  const context = vm.createContext({
    module: { exports: {} },
    MarkdownComplexBlockEdit: complexEditModule.exports,
    ...makeClipboardStub(writes, notices, { fail: false }),
    promptAction: { showToast: ({ message }) => notices.push(message) }
  })
  vm.runInContext(copyMethodsCode, context)
  const app = new context.module.exports()
  const anchor = {
    type: 'paragraph', tapType: '', from: 0, to: source.length,
    inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1
  }
  Object.assign(app, {
    blockPanelPane: 'left',
    blockPanelAnchor: anchor,
    blockPanelSourceVaultId: 'vault-a',
    blockPanelSourcePath: 'note.md',
    leftOpenRequestId: 7,
    flushSimplePreviewChanges: async () => '',
    editorBridgeForPane: () => ({
      currentDocumentRevision: 11,
      getContent: async () => source
    }),
    isCurrentBlockSourceTarget: () => true,
    isSameBlockPanelTarget: (current, expected) => current === expected
  })

  await app.loadBlockPanelBlockId()
  assert.equal(app.blockPanelBlockId, 'note-1')
  assert.equal(app.blockPanelBlockIdReady, true)
  await app.copyBlockLink()
  assert.equal(writes.length, 1)
  assert.equal(writes[0].mimeType, 'text/plain')
  assert.equal(writes[0].value, '[[#^note-1]]')
  assert.deepEqual(notices, ['已复制块链接'])

  source = 'Paragraph without ID'
  anchor.to = source.length
  await app.loadBlockPanelBlockId()
  assert.equal(app.blockPanelBlockId, '')
  assert.equal(app.blockPanelBlockIdReady, true)
  await app.copyBlockLink()
  assert.equal(writes.length, 1)
  assert.deepEqual(notices.slice(-1), ['本段尚无块 ID，请先生成 ID'])
})

test('21.5 paragraph block link refuses a stale source range', async () => {
  const writes = []
  const notices = []
  const context = vm.createContext({
    module: { exports: {} },
    MarkdownComplexBlockEdit: complexEditModule.exports,
    ...makeClipboardStub(writes, notices, { fail: false }),
    promptAction: { showToast: ({ message }) => notices.push(message) }
  })
  vm.runInContext(copyMethodsCode, context)
  const app = new context.module.exports()
  const anchor = {
    type: 'paragraph', tapType: '', from: 0, to: 14,
    inlineItems: [], inlineIndex: -1, itemFrom: -1, itemTo: -1
  }
  Object.assign(app, {
    blockPanelPane: 'left',
    blockPanelAnchor: anchor,
    blockPanelSourceVaultId: 'vault-a',
    blockPanelSourcePath: 'note.md',
    leftOpenRequestId: 7,
    flushSimplePreviewChanges: async () => '',
    editorBridgeForPane: () => ({
      currentDocumentRevision: 11,
      getContent: async () => 'short'
    }),
    isCurrentBlockSourceTarget: () => true,
    isSameBlockPanelTarget: (current, expected) => current === expected
  })

  await app.copyBlockLink()
  assert.equal(writes.length, 0)
  assert.deepEqual(notices, ['无法读取本段，请重新打开面板'])
})

test('code language badge opens the existing property panel and unknown values are retained', () => {
  const blockIdBuilder = panelSource.slice(blockIdBuilderStart, blockIdBuilderEnd)
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)

  assert.match(blockIdBuilder, /复制块链接/)
  assert.match(blockIdBuilder, /复制指向本段的链接/)
  assert.match(blockIdBuilder, /本操作不会自动生成/)
  assert.match(panelSource, /loadBlockPanelBlockId\(\)/)
  assert.match(panelSource, /MarkdownComplexBlockEdit\.parseBlockId\(raw\)/)
  assert.match(builder, /复制代码/)
  assert.match(builder, /copyCodeBlockFromPanel/)
  assert.match(builder, /this\.blockPanelAnchor\.codeLanguageSelectable/)
  assert.match(builder, /ForEach\(this\.blockPanelAnchor\.codeLanguages/)
  assert.match(builder, /保留：\$\{this\.blockPanelAnchor\.codeLanguage\}/)
  assert.match(mdpreviewSource, /attachCodeBlockLanguageButton/)
  assert.match(mdpreviewSource, /className = 'md-code-copy'/)
  assert.match(mdpreviewSource, /notifyCodeBlockCopyContent\(target\.textContent \?\? ''\)/)
  assert.match(mdpreviewSource, /arkts\.onLockedContentTap\(payload\)/)
  assert.match(previewSource, /copyCodeBlock\(from: number, to: number\)/)
  assert.match(previewSource, /onCopyCodeBlockContent/)
})

test('both preview panes bind the panel and block taps provide the source anchor', () => {
  const builder = panelSource.slice(panelBuilderStart, panelBuilderEnd)
  assert.match(builder, /this\.blockPanelActionLabel\(\)/)
  assert.match(source, /this\.PreviewBlockPanel\('left'\)/)
  assert.match(source, /this\.PreviewBlockPanel\('right'\)/)
  assert.match(source, /\.bindSheet\(\$\$this\.leftBlockPanelOpen/)
  assert.match(source, /\.bindSheet\(\$\$this\.rightBlockPanelOpen/)
  assert.match(source, /onLockedContentTap: \(anchor: PreviewBlockAnchor \| null\): void => \{\s*this\.openBlockPropertyPanel\('left', anchor\)/)
  assert.match(source, /onLockedContentTap: \(anchor: PreviewBlockAnchor \| null\): void => \{\s*this\.openBlockPropertyPanel\('right', anchor\)/)
})

test('preview bridge signals only actual content replacement', () => {
  const start = previewSource.indexOf('  setContent(text: string, sourceText: string = text, sourceEdits: WikiLinkPreviewEdit[] = []): void {')
  const end = previewSource.indexOf('\n  setEditable(editable: boolean): void {', start)
  assert.ok(start >= 0 && end > start)
  const bridgeCode = transformSync(
    `class PreviewBridgeHarness { ${previewSource.slice(start, end).trim()} }; module.exports = PreviewBridgeHarness;`,
    { loader: 'ts', format: 'cjs' }
  ).code
  const context = vm.createContext({ module: { exports: {} } })
  vm.runInContext(bridgeCode, context)
  const bridge = new context.module.exports()
  let replacements = 0
  Object.assign(bridge, {
    hasContent: true,
    content: 'rendered',
    sourceContent: 'source',
    sourceEdits: [],
    onContentReplacing() { replacements++ }
  })

  bridge.setContent('rendered', 'source')
  assert.equal(replacements, 0)
  bridge.setContent('new rendered', 'source')
  assert.equal(replacements, 1)
  bridge.setContent('new rendered', 'new source')
  assert.equal(replacements, 2)
})

// ---- v2.29（AO）：列表块结构化编辑 parse / stringify / 受控操作 ----
const ListEdit = complexEditModule.exports

test('29.3 parseList recognizes bullet, ordered and task lines with inline marks preserved', () => {
  const model = ListEdit.parseList('- 想投入 `AI` 赛道\n+ 先做 `副业变现`\n* 普通项\n')
  assert.ok(model)
  assert.equal(model.items.length, 3)
  assert.equal(model.items[0].kind, 'list')
  assert.equal(model.items[0].bullet, '-')
  assert.equal(model.items[0].body, '想投入 `AI` 赛道')
  assert.equal(model.items[1].bullet, '+')
  assert.equal(model.items[2].bullet, '*')
  assert.equal(model.trailingEnding, '\n')
  assert.equal(model.items[0].ending, '\n')
  assert.equal(model.items[2].ending, '')

  const ordered = ListEdit.parseList('1. 第一项\n2. 第二项\n')
  assert.equal(ordered.items[0].kind, 'ordered')
  assert.equal(ordered.items[0].orderedMarker, '1.')
  assert.equal(ordered.items[1].orderedMarker, '2.')

  const tasks = ListEdit.parseList('- [ ] 未完成\n- [x] 已完成\n- [X] 大写勾选\n')
  assert.equal(tasks.items[0].kind, 'task')
  assert.equal(tasks.items[0].taskChecked, false)
  assert.equal(tasks.items[1].taskChecked, true)
  assert.equal(tasks.items[2].taskChecked, true)
})

test('29.3 parseList keeps nested indentation and CRLF/LF endings verbatim', () => {
  const nested = '- 父项\n  - 子项\n    - 孙项\n'
  const model = ListEdit.parseList(nested)
  // 跨 vm realm 的字符串数组用 deepStrictEqual 会因原型不同报 reference-equal，改 join 比对
  assert.equal(model.items.map((item) => item.indent).join('|'), '|  |    ')

  const crlf = '- 行一\r\n- 行二\r\n'
  const crlfModel = ListEdit.parseList(crlf)
  assert.equal(crlfModel.lineEnding, '\r\n')
  assert.equal(crlfModel.trailingEnding, '\r\n')
  assert.equal(crlfModel.items[0].ending, '\r\n')
  assert.equal(ListEdit.stringifyList(crlfModel), crlf)

  const noTrailing = '- 仅一项'
  const noTrailModel = ListEdit.parseList(noTrailing)
  assert.equal(noTrailModel.trailingEnding, '')
  assert.equal(noTrailModel.items[0].ending, '')
})

test('29.3 stringifyList is idempotent for canonical lists (no-op round trip)', () => {
  const samples = [
    '- 想投入 `AI` 赛道\n- 先做 [链接](x.md) 的事\n',
    '1. 第一\n2. 第二\n3. 第三\n',
    '- [ ] 待办一\n- [x] 待办二\n',
    '- 父\n  - 子\n    - 孙\n',
    '+ 加号项\n* 星号项\n- 减号项'
  ]
  for (const sample of samples) {
    const model = ListEdit.parseList(sample)
    assert.ok(model, `parse should succeed for ${JSON.stringify(sample)}`)
    assert.equal(ListEdit.stringifyList(model), sample)
  }
})

test('29.3 withListKind renumbers ordered lists per indent level and converts tasks', () => {
  const mixed = ListEdit.parseList('- 一\n- 二\n  - 子\n')
  const ordered = ListEdit.withListKind(mixed, 'ordered')
  assert.equal(ordered.items.map((item) => item.kind).every((kind) => kind === 'ordered'), true)
  assert.equal(ordered.items[0].orderedMarker, '1.')
  assert.equal(ordered.items[1].orderedMarker, '2.')
  assert.equal(ordered.items[2].orderedMarker, '1.')
  const orderedText = ListEdit.stringifyList(ordered)
  assert.match(orderedText, /1\. 一\n2\. 二\n  1\. 子\n/)

  const tasks = ListEdit.withListKind(ordered, 'task')
  assert.equal(tasks.items.every((item) => item.kind === 'task'), true)
  assert.equal(tasks.items.every((item) => item.taskChecked === false), true)
  assert.match(ListEdit.stringifyList(tasks), /- \[ \] 一\n- \[ \] 二\n  - \[ \] 子\n/)

  const bullets = ListEdit.withListKind(tasks, 'list')
  assert.equal(bullets.items.every((item) => item.kind === 'list'), true)
  assert.match(ListEdit.stringifyList(bullets), /- 一\n- 二\n  - 子\n/)

  // 未知 kind 原样返回等价副本，不破坏模型
  assert.deepEqual(JSON.parse(JSON.stringify(ListEdit.withListKind(mixed, 'nope'))),
    JSON.parse(JSON.stringify(mixed)))
})

test('29.3 setItemBody, toggleTaskChecked, addListItem and removeListItem', () => {
  const model = ListEdit.parseList('- 甲\n- 乙\n')
  const edited = ListEdit.setItemBody(model, 0, '改后的 `甲`')
  assert.equal(edited.items[0].body, '改后的 `甲`')
  assert.equal(model.items[0].body, '甲') // 不可变：原模型不被改
  assert.equal(ListEdit.setItemBody(model, 0, '含\n换行').items[0].body, '甲') // 拒绝换行
  assert.equal(ListEdit.setItemBody(model, 9, 'x').items.length, 2) // 越界无效

  const taskModel = ListEdit.parseList('- [ ] 待办\n')
  const toggled = ListEdit.toggleTaskChecked(taskModel, 0)
  assert.equal(toggled.items[0].taskChecked, true)
  assert.equal(taskModel.items[0].taskChecked, false)

  const withAdded = ListEdit.addListItem(model, 0)
  assert.equal(withAdded.items.length, 3)
  assert.equal(withAdded.items[1].body, '')
  assert.equal(withAdded.items[1].kind, 'list')
  assert.equal(withAdded.items[1].indent, '')
  assert.equal(withAdded.items[0].ending, '\n') // 前项补上换行
  const appended = ListEdit.addListItem(model, -1)
  assert.equal(appended.items.length, 3)
  assert.equal(appended.items[2].body, '')

  const orderedAdd = ListEdit.addListItem(ListEdit.parseList('1. 甲\n2. 乙\n'), 1)
  assert.equal(orderedAdd.items[2].kind, 'ordered')
  assert.equal(orderedAdd.items[2].orderedMarker, '3.')

  const removed = ListEdit.removeListItem(model, 0)
  assert.equal(removed.items.length, 1)
  assert.equal(removed.items[0].body, '乙')
  assert.equal(removed.items[0].ending, '') // 新末行 ending 清空
  assert.equal(ListEdit.removeListItem(model, 9).items.length, 2) // 越界无效
})

test('29.3 dominantListKind reports uniform kind or falls back to list for mixed', () => {
  assert.equal(ListEdit.dominantListKind(ListEdit.parseList('- a\n- b\n')), 'list')
  assert.equal(ListEdit.dominantListKind(ListEdit.parseList('1. a\n2. b\n')), 'ordered')
  assert.equal(ListEdit.dominantListKind(ListEdit.parseList('- [ ] a\n- [x] b\n')), 'task')
  const mixed = ListEdit.parseList('- a\n1. b\n')
  assert.equal(ListEdit.dominantListKind(mixed), 'list')
})

test('29.3 parseList returns null for malformed input (read-only fallback, no silent conversion)', () => {
  assert.equal(ListEdit.parseList(''), null)
  assert.equal(ListEdit.parseList('- 有效项\n\n- 空行隔开\n'), null)
  assert.equal(ListEdit.parseList('- 列表项\n普通段落行\n'), null)
  assert.equal(ListEdit.parseList('- 列表项\n```\ncode\n```\n'), null)
  assert.equal(ListEdit.parseList('\n\n'), null)
})

test('29.3 list edit replaces only the block range, leaving outside source byte-identical', () => {
  const before = '# 标题\n\n'
  const block = '- 一\n- 二\n'
  const after = '后续段落，逐字不变。\n'
  const full = before + block + after
  const blockFrom = before.length
  const blockTo = blockFrom + block.length
  const model = ListEdit.parseList(block)
  const replacement = ListEdit.stringifyList(ListEdit.withListKind(model, 'ordered'))
  const applied = full.slice(0, blockFrom) + replacement + full.slice(blockTo)
  assert.equal(applied.slice(0, blockFrom), before)
  assert.equal(applied.slice(blockFrom + replacement.length), after)
  assert.match(applied, /1\. 一\n2\. 二\n/)
})

test('29.3 列表项 rowId 是稳定身份：克隆编辑沿用、新增唯一、删除不重排、不进源码', () => {
  const model = ListEdit.parseList('- 甲\n- 乙\n- 丙\n')
  const ids = model.items.map((item) => item.rowId)
  // parse 给每项分配正数唯一身份
  assert.ok(ids.every((id) => id > 0), 'rowId 应为正数')
  assert.equal(new Set(ids).size, 3, 'rowId 必须唯一')
  // 跨 vm realm 的数组不能用 deepStrictEqual，按值比较（与缩进测试同法）。
  assert.equal(ListEdit.setItemBody(model, 1, '新乙').items.map((i) => i.rowId).join(','),
    ids.join(','))
  assert.equal(ListEdit.withListKind(model, 'ordered').items.map((i) => i.rowId).join(','),
    ids.join(','))
  assert.equal(ListEdit.toggleTaskChecked(ListEdit.withListKind(model, 'task'), 0)
    .items.map((i) => i.rowId).join(','), ids.join(','))
  // 新增项拿到不与既有重复的新身份，且插在指定下标
  const added = ListEdit.addListItem(model, 0)
  assert.equal(added.items.length, 4)
  assert.equal(ids.includes(added.items[1].rowId), false, '新项 rowId 必须是新分配的')
  assert.equal(added.items.filter((_, i) => i !== 1).map((i) => i.rowId).join(','),
    ids.join(','), '新增不得改动既有项身份')
  // 删除中间项后，剩余项身份保持、顺序不重排（ForEach 正确 diff 的前提）
  const removed = ListEdit.removeListItem(model, 1)
  assert.equal(removed.items.map((i) => i.rowId).join(','), `${ids[0]},${ids[2]}`,
    '删除后剩余 rowId 必须保持原身份，不得按下标重排')
  // rowId 是 UI 运行时身份，绝不能泄漏进 Markdown 源码
  assert.equal(ListEdit.stringifyList(model).includes('rowId'), false)
})

// ---- v2.29（AO-02）：列表面板接入的源级防回归断言 ----

test('29.5 applyOpenPush 把整块 list 锚点分发到 loadBlockPanelList，且不误伤行内芯片点击', () => {
  const pushStart = panelSource.indexOf('  private applyOpenPush(')
  const pushEnd = panelSource.indexOf('\n  private applyMergePush(', pushStart)
  assert.ok(pushStart > 0 && pushEnd > pushStart, '应定位到 applyAnchorPush 方法体')
  const pushBody = panelSource.slice(pushStart, pushEnd)
  // 整块列表（无 tapType、无 inlineIndex）走结构化面板
  assert.match(pushBody,
    /anchor\.type === 'list' && anchor\.tapType === '' && anchor\.inlineIndex < 0[\s\S]*?loadBlockPanelList\(\)/)
  // 行内芯片（inlineIndex>=0 或带 tapType）不进该分支，仍由既有 openBlockInlineItem 链路处理
  const listBranch = pushBody.slice(pushBody.indexOf("anchor.type === 'list'"))
  assert.match(listBranch, /inlineIndex < 0/)
  // 每次打开都重置 stale，避免上一块的脏状态串到新面板
  assert.match(pushBody, /this\.blockPanelListInlineStale = false/)
})

test('29.5 build() 为 list 提供结构化分支，不再落到「暂无可用属性」兜底', () => {
  const listBranchIndex = panelSource.indexOf("this.blockPanelAnchor.type === 'list' &&")
  assert.ok(listBranchIndex > 0, 'build() 应存在 list 专用分支')
  const fallbackIndex = panelSource.indexOf('暂无可用属性')
  assert.ok(fallbackIndex > listBranchIndex, '兜底文案必须在 list 分支之后（list 优先命中）')
  // 三态：就绪→结构化面板；unsupported→只读降级文案；加载中→「正在读取列表…」
  assert.match(panelSource, /this\.blockPanelListReady && !this\.blockPanelListUnsupported[\s\S]*?BlockPanelListPanel\(\{/)
  assert.match(panelSource, /this\.blockPanelListUnsupported[\s\S]*?blockPanelListMessage/)
  assert.match(panelSource, /正在读取列表…/)
})

test('29.5 列表保存只走 replaceBlockSource 事务，不直接写文件，且含 revision/快照校验', () => {
  const saveStart = panelSource.indexOf('  private async saveBlockPanelList()')
  assert.ok(saveStart > 0, '应存在 saveBlockPanelList')
  const saveEnd = panelSource.indexOf('\n  private blockSourceDescription()', saveStart)
  const saveBody = panelSource.slice(saveStart, saveEnd)
  assert.match(saveBody, /editor\.replaceBlockSource\(this\.blockPanelListFrom, this\.blockPanelListTo,\s*this\.blockPanelListSnapshot, replacement, this\.blockPanelListRevision, 'input', false\)/)
  // 写回前校验代次，失败回滚脏标记并提示，不静默吞错
  assert.match(saveBody, /isCurrentBlockSourceTarget\(pane, vaultId, path, requestId, this\.blockPanelListRevision\)/)
  assert.match(saveBody, /if \(!applied\)/)
  // 不允许在该方法内直接碰文件 IO
  assert.doesNotMatch(saveBody, /fileIo\.|fs\.|writeSync|writeFile/)
})

test('29.5 TextInput 首帧 onChange 短路，面板初开不得把内联项置 stale（回归 2026-12-07 实测 bug）', () => {
  const handlerStart = panelSource.indexOf('  private onListItemBodyChange(')
  const handlerEnd = panelSource.indexOf('\n  private onListKindChange(', handlerStart)
  const handler = panelSource.slice(handlerStart, handlerEnd)
  // 必须先比对当前正文，相等（含首帧绑定触发）直接返回
  assert.match(handler, /current\.items\[index\]\.body === body[\s\S]*?return/)
  // 只有真正变化才 adopt 并标 stale
  assert.match(handler, /setItemBody\(current, index, body\), true\)/)
  // stale 提示与可点芯片互斥，且 stale 仅在 adoptListModel(markStale=true) 时置位
  assert.match(listPanelSource, /if \(!this\.inlineStale && this\.inlineItems\.length > 0\)/)
  assert.match(listPanelSource, /正文已修改，内联项请用源码编辑或保存后重新打开/)
})

test('29.5 列表面板界面只引用设计 token，不散写间距/字号数值（硬约束 17）', () => {
  const builderStart = listPanelSource.indexOf('  build() {')
  const builderEnd = listPanelSource.indexOf('\n}', builderStart)
  const builder = listPanelSource.slice(builderStart, builderEnd)
  // 尺寸/圆角/间距全部走 token 成员，不允许裸的非零 vp（padding(0) 是图标钮的零内边距，设计中性，豁免）
  const nakedNumbers = builder.match(/\.(width|height|padding|fontSize|borderRadius)\(\s*(?!0\s*\))\d+(\.\d+)?\s*\)/g)
  assert.equal(nakedNumbers, null, `发现裸数值修饰：${nakedNumbers && nakedNumbers.join(', ')}`)
  // 关键交互控件具备无障碍文案
  assert.match(builder, /accessibilityText\('应用列表修改'\)/)
  assert.match(builder, /accessibilityText\('添加一项'\)/)
})

test('29.5 列表项 ForEach key 只用稳定 rowId，不含 index/body（回归删除丢项 bug）', () => {
  const builderStart = listPanelSource.indexOf('  build() {')
  const builderEnd = listPanelSource.indexOf('\n}', builderStart)
  const builder = listPanelSource.slice(builderStart, builderEnd)
  // 必须出现 ForEach 与其 keyGen
  assert.match(builder, /ForEach\(this\.items, \(item: ListItemSourceModel, index: number\)/)
  // 直接定位 ForEach 右括号后的 keyGen 起始（避免贪婪匹配到其它箭头函数）
  const forEachStart = builder.indexOf('ForEach(this.items')
  assert.ok(forEachStart >= 0)
  const keyStart = builder.indexOf('}, (item: ListItemSourceModel): string =>', forEachStart)
  assert.ok(keyStart >= 0, '应存在以 item 为参数、返回 string 的 keyGen')
  // 取 keyGen 之后到该 @Builder 结束前的整段，作为 key 生成片段
  const keyTail = builder.slice(keyStart)
  assert.match(keyTail, /`list-row-\$\{item\.rowId\}`/, 'key 必须基于稳定 rowId')
  assert.doesNotMatch(keyTail, /\$\{[^}]*index[^}]*\}/, 'key 不得包含会随删除前移的 index')
  assert.doesNotMatch(keyTail, /\$\{[^}]*item\.body[^}]*\}/, 'key 不得含每键变化的 body')
})
