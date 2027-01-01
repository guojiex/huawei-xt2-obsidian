/**
 * PreviewWebView.ets —— M3：右侧「预览」栏里承载 marked 渲染器的 Web 组件。
 *
 * 与 EditorWebView 同族但职责更窄：
 *  - 方向以 ArkTS → JS 为主（setContent / setNoteDir / setTheme，页面就绪前指令进队列）；
 *  - JS → ArkTS：`readAsset(relPathB64) → data URI` 读取本地图片，以及图片查看器打开/关闭状态通知。
 *    资源路径仍由父级的统一解析器处理（resource://rawfile 页面拿不到沙箱文件，
 *    api_notes B4；不做请求拦截，避免 onInterceptRequest 波及页面主资源加载）。
 *
 * ⚠️ 桥接方法必须挂在注入对象上直接调用（L-4 踩坑），Web 侧已按此实现。
 * 文件 IO 不在本组件 —— readAsset 的实际读文件由父级经 `onReadAsset` 回调提供
 * （硬约束 14：路径只由解析器拼）。
 */
import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { BridgeCodec } from '../common/BridgeCodec';
import { FontSize } from '../common/Tokens';
import { PreviewFollowAnchor } from '../model/PreviewFollowPolicy';
import { WikiLinkPreviewEdit } from '../model/WikiLinkParser';
import {
  HeadingFoldRange, headingFoldKey, headingIndicesCoveringLine,
  parseHeadingFoldRanges, toggleHeadingFoldIndex
} from '../model/HeadingFoldLogic';
import {
  readingCoverKey, toggleReadingCoverRevealed
} from '../model/ReadingCoverLogic';

export interface PreviewCaptureResult {
  scrollHeight: number;
  viewportHeight: number;
  viewportWidth: number;
  scrollTop: number;
  /** 临时调试 53.8：web 侧布局诊断（仅尺寸数值），定位视口高度漂移后移除。 */
  debug?: string;
}

export type PreviewEditHistoryAction = 'undo' | 'redo';

@Component
export struct FormulaPreviewWeb {
  @Prop @Watch('onFormulaChanged') expression: string = '';
  @Prop @Watch('onFormulaChanged') displayMode: boolean = false;
  @StorageProp('appTheme') @Watch('onFormulaChanged') appTheme: string = 'light';
  onError: () => void = () => {};
  private controller: webview.WebviewController = new webview.WebviewController();
  private pageReady: boolean = false;
  private failureReported: boolean = false;

  private onFormulaChanged(): void {
    this.updateFormulaPreview();
  }

  private updateFormulaPreview(): void {
    if (!this.pageReady) {
      return;
    }
    const markdown: string = this.displayMode
      ? `$$\n${this.expression}\n$$`
      : `$${this.expression}$`;
    const payload: string = BridgeCodec.encode(markdown);
    const theme: string = this.appTheme === 'dark' ? 'dark' : 'light';
    const script: string = `window.__mdpreview.setTheme('${theme}');` +
      'window.__mdpreview.setPreviewZoomControlsVisible(false);' +
      `window.__mdpreview.setContent('${payload}','${payload}','');`;
    void this.controller.runJavaScript(script).then((): void => {
      this.failureReported = false;
    }).catch((): void => {
      if (!this.failureReported) {
        this.failureReported = true;
        this.onError();
      }
    });
  }

  build() {
    Web({ src: $rawfile('mdpreview/index.html'), controller: this.controller, renderMode: RenderMode.SYNC_RENDER })
      // v1.86 86.1：Web 默认 OverScrollMode.NEVER 无过滚动反馈（api_notes AJ1）。
      .overScrollMode(OverScrollMode.ALWAYS)
      .width('100%')
      .height('100%')
      .onPageEnd((): void => {
        this.pageReady = true;
        this.updateFormulaPreview();
      })
      .onConsole((): boolean => true)
      .onErrorReceive((): void => {
        if (!this.failureReported) {
          this.failureReported = true;
          this.onError();
        }
      })
  }
}

/**
 * 回收站条目只读预览（v1.74 74.2）：弹窗内渲染已删笔记的 Markdown。
 * 仿 FormulaPreviewWeb 的最小形态——不注册 __arkts 代理（图片附件不解析，
 * 见 v1.74 §4「明确不做」）、只读 setContent、主题随 appTheme。
 */
@Component
export struct TrashPreviewWeb {
  @Prop @Watch('onPreviewSourceChanged') markdown: string = '';
  @StorageProp('appTheme') @Watch('onPreviewSourceChanged') appTheme: string = 'light';
  private controller: webview.WebviewController = new webview.WebviewController();
  private pageReady: boolean = false;
  private failureReported: boolean = false;

  private onPreviewSourceChanged(): void {
    this.updateTrashPreview();
  }

  private updateTrashPreview(): void {
    if (!this.pageReady) {
      return;
    }
    const payload: string = BridgeCodec.encode(this.markdown);
    const theme: string = this.appTheme === 'dark' ? 'dark' : 'light';
    const script: string = `window.__mdpreview.setTheme('${theme}');` +
      'window.__mdpreview.setPreviewZoomControlsVisible(false);' +
      `window.__mdpreview.setContent('${payload}','${payload}','');`;
    void this.controller.runJavaScript(script).then((): void => {
      this.failureReported = false;
    }).catch((): void => {
      if (!this.failureReported) {
        this.failureReported = true;
        hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '回收站预览更新失败');
      }
    });
  }

  build() {
    Web({ src: $rawfile('mdpreview/index.html'), controller: this.controller, renderMode: RenderMode.SYNC_RENDER })
      // v1.86 86.1：Web 默认 OverScrollMode.NEVER 无过滚动反馈（api_notes AJ1）。
      .overScrollMode(OverScrollMode.ALWAYS)
      .width('100%')
      .height('100%')
      .onPageEnd((): void => {
        this.pageReady = true;
        this.updateTrashPreview();
      })
      .onConsole((): boolean => true)
      .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
        const url: string = event.data.getRequestUrl();
        if (isExternalHttpUrl(url)) {
          openUrlExternally(getContext(this) as common.UIAbilityContext, url);
          return true;
        }
        return false;
      })
      .onErrorReceive((): void => {
        if (!this.failureReported) {
          this.failureReported = true;
          hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '回收站预览加载失败');
        }
      })
  }
}

export interface PreviewBlockInlineItem {
  index: number;
  type: string;
  from: number;
  to: number;
}

/**
 * v2.49 49.1：编辑态点按图片的动作锚点（独立通道，与 v1.18 锁块浮条互不污染）。
 * 几何口径与 PreviewBlockAnchor 完全一致（webAreaVp 换算 web CSS px → ArkUI vp），
 * vaultRelPath 为解码后的库内相对路径（remote 图为空串）；from/to 为图片所在
 * Markdown 块的源码区间，供 49.3 精确移除引用定位。
 */
export interface PreviewImageActionAnchor {
  x: number;
  y: number;
  width: number;
  height: number;
  viewportWidth: number;
  viewportHeight: number;
  remote: boolean;
  vaultRelPath: string;
  from: number;
  to: number;
  /** v2.49 49.2：图片行内精确区间（Web annotateInlineItems 写入；无标注时三者为 -1，退回块区间）。 */
  inlineIndex: number;
  itemFrom: number;
  itemTo: number;
  /**
   * v2.49 49.2：「更多」打开块属性面板用的完整块锚点（Web buildBlockAnchor + tapType='image'）。
   * Web 侧构造失败（块完全滚出视口等）时为 null，「更多」fail-closed 不弹面板。
   */
  blockAnchor: PreviewBlockAnchor | null;
}

/**
 * v2.49 49.1：解析 Web 侧 onImageActionTap 的 JSON payload 并换算锚点几何。
 * 与 mapPreviewBlockAnchor 同口径（scaleX/scaleY 用 Web 组件实际区域）；
 * 任一关键字段非法即 fail-closed 返回 null（浮条不弹，不猜测位置）。
 */
export function mapPreviewImageActionAnchor(payload: string, area: number[]): PreviewImageActionAnchor | null {
  if (payload.length === 0 || area.length < 4 || area[2] <= 0 || area[3] <= 0) {
    return null;
  }
  let source: Record<string, string | number | boolean>;
  try {
    source = JSON.parse(payload) as Record<string, string | number | boolean>;
  } catch {
    return null;
  }
  if (source['type'] !== 'imageAction') {
    return null;
  }
  const left: number = source['left'] as number;
  const top: number = source['top'] as number;
  const width: number = source['width'] as number;
  const height: number = source['height'] as number;
  const viewportWidth: number = source['viewportWidth'] as number;
  const viewportHeight: number = source['viewportHeight'] as number;
  const from: number = source['from'] as number;
  const to: number = source['to'] as number;
  if (!Number.isFinite(left) || !Number.isFinite(top) || !Number.isFinite(width) ||
    !Number.isFinite(height) || width <= 0 || height <= 0 ||
    !Number.isFinite(viewportWidth) || !Number.isFinite(viewportHeight) ||
    viewportWidth <= 0 || viewportHeight <= 0) {
    return null;
  }
  const rawRelB64: string = typeof source['vaultRelB64'] === 'string' ? source['vaultRelB64'] as string : '';
  let vaultRelPath: string = '';
  if (rawRelB64.length > 0) {
    try {
      vaultRelPath = BridgeCodec.decode(rawRelB64);
    } catch {
      return null;
    }
  }
  const scaleX: number = area[2] / viewportWidth;
  const scaleY: number = area[3] / viewportHeight;
  const inlineIndex: number = source['inlineIndex'] as number;
  const itemFrom: number = source['itemFrom'] as number;
  const itemTo: number = source['itemTo'] as number;
  // v2.49 49.2：内嵌块锚点经 mapPreviewBlockAnchor 同口径解析（几何用同一个 Web 区域换算），
  // 解码 / 解析失败只让「更多」失效（blockAnchor=null），不拖垮图片浮条本身。
  let blockAnchor: PreviewBlockAnchor | null = null;
  const rawBlockAnchorB64: string =
    typeof source['blockAnchorB64'] === 'string' ? source['blockAnchorB64'] as string : '';
  if (rawBlockAnchorB64.length > 0) {
    try {
      blockAnchor = mapPreviewBlockAnchor(BridgeCodec.decode(rawBlockAnchorB64), area);
    } catch {
      blockAnchor = null;
    }
  }
  return {
    x: area[0] + left * scaleX,
    y: area[1] + top * scaleY,
    width: width * scaleX,
    height: height * scaleY,
    viewportWidth: viewportWidth,
    viewportHeight: viewportHeight,
    remote: source['remote'] === true,
    vaultRelPath: vaultRelPath,
    from: Number.isInteger(from) ? from : -1,
    to: Number.isInteger(to) ? to : -1,
    inlineIndex: Number.isInteger(inlineIndex) ? inlineIndex : -1,
    itemFrom: Number.isInteger(itemFrom) ? itemFrom : -1,
    itemTo: Number.isInteger(itemTo) ? itemTo : -1,
    blockAnchor: blockAnchor
  };
}

export interface PreviewCodeEditRequest {
  id: number;
  from: number;
  to: number;
  expectedSource: string;
  replacement: string;
  userEvent: string;
  historyIsolated: boolean;
  refreshPreview: boolean;
  showUndo: boolean;
  undoMessage: string;
  focusTableFrom: number;
  focusTableTo: number;
  focusTableRow: number;
  focusTableColumn: number;
}

export interface PreviewBlockAnchor {
  type: string;
  tapType: string;
  from: number;
  to: number;
  inlineItems: PreviewBlockInlineItem[];
  inlineSafe: boolean;
  inlineIndex: number;
  itemFrom: number;
  itemTo: number;
  codeLanguage: string;
  codeLanguageFrom: number;
  codeLanguageTo: number;
  codeLanguageSelectable: boolean;
  codeLanguages: string[];
  codeEditable: boolean;
  tableRow: number;
  tableColumn: number;
  tableRows: number;
  tableColumns: number;
  tableStructureEditable: boolean;
  x: number;
  y: number;
  width: number;
  height: number;
}

export function isSameBlockPanelTarget(current: PreviewBlockAnchor | null, expected: PreviewBlockAnchor): boolean {
  return current !== null && current.from === expected.from && current.to === expected.to &&
    current.tapType === expected.tapType && current.inlineIndex === expected.inlineIndex &&
    current.itemFrom === expected.itemFrom && current.itemTo === expected.itemTo;
}

export function mapPreviewBlockAnchor(payload: string, area: number[]): PreviewBlockAnchor | null {
  if (payload.length === 0 || area.length < 4) {
    return null;
  }
  let source: Record<string, string | number | boolean | PreviewBlockInlineItem[] | string[]>;
  try {
    source = JSON.parse(payload) as Record<string, string | number | boolean | PreviewBlockInlineItem[] | string[]>;
  } catch {
    return null;
  }
  const type: string = source['type'] as string;
  const rawTapType: string = typeof source['tapType'] === 'string' ? source['tapType'] as string : '';
  let tapType: string = ['image', 'link', 'wikilink', 'inlinecode', 'mathInline', 'footnoteRef'].includes(rawTapType)
    ? rawTapType : '';
  const from: number = source['from'] as number;
  const to: number = source['to'] as number;
  const inlineItems: PreviewBlockInlineItem[] = [];
  const rawInlineItems: PreviewBlockInlineItem[] = source['inlineItems'] as PreviewBlockInlineItem[];
  if (Array.isArray(rawInlineItems)) {
    for (let index = 0; index < rawInlineItems.length; index++) {
      const item: PreviewBlockInlineItem = rawInlineItems[index];
      if (item.index !== index ||
        !['image', 'link', 'wikilink', 'inlinecode', 'mathInline', 'footnoteRef'].includes(item.type) ||
        !Number.isInteger(item.from) || !Number.isInteger(item.to) || item.from < from || item.to > to ||
        item.to <= item.from) {
        inlineItems.length = 0;
        break;
      }
      inlineItems.push({ index: item.index, type: item.type, from: item.from, to: item.to });
    }
  }
  let inlineIndex: number = -1;
  let itemFrom: number = -1;
  let itemTo: number = -1;
  const rawInlineIndex: number = source['inlineIndex'] as number;
  if (Number.isInteger(rawInlineIndex) && rawInlineIndex >= 0) {
    for (let index = 0; index < inlineItems.length; index++) {
      const item: PreviewBlockInlineItem = inlineItems[index];
      if (item.index === rawInlineIndex && item.type === tapType &&
        item.from === source['itemFrom'] && item.to === source['itemTo']) {
        inlineIndex = item.index;
        itemFrom = item.from;
        itemTo = item.to;
        break;
      }
    }
    if (inlineIndex < 0) tapType = '';
  }
  const left: number = source['left'] as number;
  const top: number = source['top'] as number;
  const width: number = source['width'] as number;
  const height: number = source['height'] as number;
  const viewportWidth: number = source['viewportWidth'] as number;
  const viewportHeight: number = source['viewportHeight'] as number;
  const codeLanguage: string = typeof source['codeLanguage'] === 'string'
    ? source['codeLanguage'] as string : '';
  const codeLanguageFrom: number = Number.isInteger(source['codeLanguageFrom'])
    ? source['codeLanguageFrom'] as number : -1;
  const codeLanguageTo: number = Number.isInteger(source['codeLanguageTo'])
    ? source['codeLanguageTo'] as number : -1;
  const codeLanguageSelectable: boolean = source['codeLanguageSelectable'] === true;
  const codeEditable: boolean = source['codeEditable'] === true;
  const tableRow: number = Number.isInteger(source['tableRow']) ? source['tableRow'] as number : -1;
  const tableColumn: number = Number.isInteger(source['tableColumn']) ? source['tableColumn'] as number : -1;
  const tableRows: number = Number.isInteger(source['tableRows']) ? source['tableRows'] as number : 0;
  const tableColumns: number = Number.isInteger(source['tableColumns'])
    ? source['tableColumns'] as number : 0;
  const tableStructureEditable: boolean = source['tableStructureEditable'] === true;
  const codeLanguages: string[] = [];
  const rawCodeLanguages: string[] = source['codeLanguages'] as string[];
  if (Array.isArray(rawCodeLanguages)) {
    for (const language of rawCodeLanguages) {
      if (typeof language === 'string' && codeLanguages.indexOf(language) < 0) {
        codeLanguages.push(language);
      }
    }
  }
  if (type.length === 0 || !Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from ||
    !Number.isFinite(left) || !Number.isFinite(top) || !Number.isFinite(width) || !Number.isFinite(height) ||
    width <= 0 || height <= 0 || !Number.isFinite(viewportWidth) || !Number.isFinite(viewportHeight) ||
    viewportWidth <= 0 || viewportHeight <= 0 || area[2] <= 0 || area[3] <= 0) {
    return null;
  }
  const scaleX: number = area[2] / viewportWidth;
  const scaleY: number = area[3] / viewportHeight;
  return {
    type: type,
    tapType: tapType,
    from: from,
    to: to,
    inlineItems: inlineItems,
    inlineSafe: source['inlineSafe'] === true,
    inlineIndex: inlineIndex,
    itemFrom: itemFrom,
    itemTo: itemTo,
    codeLanguage: codeLanguage,
    codeLanguageFrom: codeLanguageFrom,
    codeLanguageTo: codeLanguageTo,
    codeLanguageSelectable: codeLanguageSelectable && codeLanguageFrom >= from &&
      codeLanguageTo >= codeLanguageFrom && codeLanguageTo <= to,
    codeLanguages: codeLanguages,
    codeEditable: codeEditable,
    tableRow: tableRow,
    tableColumn: tableColumn,
    tableRows: tableRows,
    tableColumns: tableColumns,
    tableStructureEditable: type === 'table' && tableStructureEditable &&
      tableRow >= 0 && tableRow < tableRows && tableColumn >= 0 && tableColumn < tableColumns,
    x: area[0] + left * scaleX,
    y: area[1] + top * scaleY,
    width: width * scaleX,
    height: height * scaleY
  };
}

interface CaptureWaiter {
  resolve: (result: PreviewCaptureResult) => void;
  reject: (error: Error) => void;
  timerId: number;
}

interface ContentWaiter {
  resolve: (content: string) => void;
  reject: (error: Error) => void;
  timerId: number;
}

const PREVIEW_DOMAIN = 0x0000;
const PREVIEW_TAG = 'PreviewWebView';
const PREVIEW_ZOOM_MIN: number = 50;
const PREVIEW_ZOOM_MAX: number = 200;

/**
 * 笔记内的 http(s) 链接不留在预览 Web 里当网页加载（旧行为会把笔记页变成浏览器），
 * 改为交系统按 viewData + browsable 弹应用选择 / 默认浏览器打开（官方 FAQ faqs-arkweb-143，
 * api_notes L-23）。只拦顶层导航；rawfile / data / 页内锚点不匹配，照常放行。
 */
function isExternalHttpUrl(url: string): boolean {
  return url.startsWith('http://') || url.startsWith('https://');
}

/** URL 属笔记内容，按埋点红线不进 hilog；只记错误码。 */
function openUrlExternally(context: common.UIAbilityContext, url: string): void {
  const want: Want = {
    action: 'ohos.want.action.viewData',
    entities: ['entity.system.browsable'],
    uri: url
  };
  try {
    void context.startAbility(want).catch((error: BusinessError): void => {
      hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, `外链跳转失败 code:${error.code}`);
    });
  } catch (_error) {
    hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '外链跳转异常');
  }
}

function normalizePreviewZoomPercent(percent: number): number {
  if (!Number.isFinite(percent)) {
    return 100;
  }
  return Math.max(PREVIEW_ZOOM_MIN, Math.min(PREVIEW_ZOOM_MAX, Math.round(percent)));
}

/** 注入到 WebView window.__arkts 的 JS → ArkTS 接口。 */
class PreviewNativeProxy {
  readAssetHandler: (relPath: string) => string = () => '';
  imageViewerChangeHandler: (state: string) => void = () => {};
  shareCaptureHandler: (payload: string) => void = (payload: string) => {};
  wikiLinkClickHandler: (targetB64: string) => void = (_targetB64: string) => {};
  vaultLinkClickHandler: (hrefEncoded: string) => void = (_hrefEncoded: string) => {};
  workspaceScrollHandler: (top: number, progressPercent?: number) => void = (_top: number) => {};
  /** v2.34 34.5：沉浸阅读正文轻点（非交互位）→ 原生切换浮动工具显隐。 */
  immersiveChromeToggleHandler: () => void = () => {};
  /** v2.86：演示状态回报（页数 / 当前页 / 是否有 H2 / 可滚动 / 边界）。 */
  presentationStateHandler: (payload: string) => void = (_payload: string) => {};
  editableContentHandler: (contentB64: string) => void = (_contentB64: string) => {};
  editableContentRequestHandler: (id: number, contentB64: string) => void = (_id: number, _contentB64: string) => {};
  compositionHandler: (state: string) => void = (_state: string) => {};
  lockedContentTapHandler: (payload: string) => void = (_payload: string) => {};
  lockedBlockSelectionHandler: (payload: string) => void = (_payload: string) => {};
  /** v2.49 49.1：编辑态点按图片（独立通道，payload 为 imageAction JSON） */
  imageActionTapHandler: (payload: string) => void = (_payload: string) => {};
  previewZoomChangeHandler: (percent: number) => void = (_percent: number) => {};
  codeBlockEditHandler: (request: PreviewCodeEditRequest) => void =
    (_request: PreviewCodeEditRequest) => {};
  tableActionMessageHandler: (message: string) => void = (_message: string) => {};
  codeBlockEditingChangeHandler: (editing: boolean) => void = (_editing: boolean) => {};
  codeBlockCopyHandler: (content: string) => void = (_content: string) => {};
  codeBlockCopyFailedHandler: () => void = () => {};
  simpleFormatUnsupportedHandler: () => void = () => {};
  simpleTextFocusChangeHandler: (focused: boolean) => void = (_focused: boolean) => {};
  noteTagClickHandler: (tagB64: string) => void = (_tagB64: string) => {};
  /** v2.15 15.2：查看器 OCR 请求（requestId + 库内相对图片路径） */
  imageOcrRequestHandler: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string) => {};
  /** v2.15 15.3：查看器超分请求（requestId + 库内相对图片路径） */
  imageSuperResRequestHandler: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string) => {};
  /** v2.15 15.3：超分结果确认保存（requestId 与 requestImageSuperRes 配对） */
  enhancedImageConfirmHandler: (requestId: number) => void = (_requestId: number) => {};
  /** v2.15 15.3：放弃增强结果（requestId 配对；ArkTS 侧释放暂存 PixelMap） */
  enhancedImageCancelHandler: (requestId: number) => void = (_requestId: number) => {};
  /** v2.15 15.2：OCR 文本复制（走系统剪贴板） */
  ocrCopyHandler: (text: string) => void = (_text: string) => {};
  /** v2.15 15.2：OCR 文本插入正文（走既有 insertText 链路） */
  ocrInsertHandler: (text: string) => void = (_text: string) => {};
  /** v2.14 14.2：用户粘贴命中剪贴板图片（简单模式预览）——mime / 源文件名 + 图片字节 base64；dataB64 空串 = Web 侧读取失败。 */
  pasteImageHandler: (mime: string, fileName: string, dataB64: string) => void =
    (_mime: string, _fileName: string, _dataB64: string) => {};
  /** v2.113：Web 标题折叠开关上报标题序号。 */
  headingFoldToggleHandler: (index: number) => void = (_index: number) => {};
  /** v2.114：Web 遮挡内容点按 / 键盘上报目标序号。 */
  readingCoverToggleHandler: (index: number) => void = (_index: number) => {};

  readAsset(relB64: string): string {
    return this.readAssetHandler(relB64);
  }

  onImageViewerChange(state: string): void {
    this.imageViewerChangeHandler(state);
  }

  onShareCaptureResult(payload: string): void {
    this.shareCaptureHandler(payload);
  }

  onWikiLinkClick(targetB64: string): void {
    this.wikiLinkClickHandler(targetB64);
  }

  onVaultLinkClick(hrefEncoded: string): void {
    this.vaultLinkClickHandler(hrefEncoded);
  }

  onWorkspaceScroll(top: number, progressPercent?: number): void {
    this.workspaceScrollHandler(top, progressPercent);
  }

  onImmersiveChromeToggle(): void {
    this.immersiveChromeToggleHandler();
  }

  onPresentationState(payload: string): void {
    this.presentationStateHandler(payload);
  }

  onEditableContentChange(contentB64: string): void {
    this.editableContentHandler(contentB64);
  }

  onEditableContent(id: number, contentB64: string): void {
    this.editableContentRequestHandler(id, contentB64);
  }

  onCompositionChange(state: string): void {
    this.compositionHandler(state);
  }

  onLockedContentTap(payload: string): void {
    this.lockedContentTapHandler(payload);
  }

  onLockedBlockSelection(payload: string): void {
    this.lockedBlockSelectionHandler(payload);
  }

  onImageActionTap(payload: string): void {
    this.imageActionTapHandler(payload);
  }

  onPreviewZoomChange(percent: number): void {
    this.previewZoomChangeHandler(percent);
  }

  onCodeBlockEdit(id: number, from: number, to: number, expectedB64: string,
    replacementB64: string, userEvent: string, historyIsolated: boolean = false,
    refreshPreview: boolean = false, showUndo: boolean = false, undoMessageB64: string = '',
    focusTableFrom: number = -1, focusTableTo: number = -1,
    focusTableRow: number = -1, focusTableColumn: number = -1): void {
    if (!Number.isInteger(id) || id <= 0 || !Number.isInteger(from) ||
      !Number.isInteger(to) || from < 0 || to < from ||
      (userEvent !== 'input.type' && userEvent !== 'input')) {
      return;
    }
    try {
      this.codeBlockEditHandler({
        id: id,
        from: from,
        to: to,
        expectedSource: BridgeCodec.decode(expectedB64),
        replacement: BridgeCodec.decode(replacementB64),
        userEvent: userEvent,
        historyIsolated: historyIsolated,
        refreshPreview: refreshPreview,
        showUndo: showUndo,
        undoMessage: undoMessageB64.length > 0 ? BridgeCodec.decode(undoMessageB64) : '',
        focusTableFrom: focusTableFrom,
        focusTableTo: focusTableTo,
        focusTableRow: focusTableRow,
        focusTableColumn: focusTableColumn
      });
    } catch {
      return;
    }
  }

  onTableActionMessage(messageB64: string): void {
    try {
      this.tableActionMessageHandler(BridgeCodec.decode(messageB64));
    } catch {
      return;
    }
  }

  onCodeBlockEditingChange(editing: boolean): void {
    this.codeBlockEditingChangeHandler(editing);
  }

  onCopyCodeBlockContent(contentB64: string): void {
    try {
      this.codeBlockCopyHandler(BridgeCodec.decode(contentB64));
    } catch {
      this.codeBlockCopyFailedHandler();
    }
  }

  onCodeBlockCopyFailed(): void {
    this.codeBlockCopyFailedHandler();
  }

  onSimpleFormatUnsupported(): void {
    this.simpleFormatUnsupportedHandler();
  }

  onSimpleTextFocusChange(focused: boolean): void {
    this.simpleTextFocusChangeHandler(focused);
  }

  /** v2.11 211.5：预览标签 chip 点击（base64 标签值），Index 侧消费进入标签过滤。 */
  onNoteTagClick(tagB64: string): void {
    this.noteTagClickHandler(tagB64);
  }

  /** v2.15 15.2：Web 侧查看器 OCR 请求；requestId 非法直接忽略（结果无法配对）。 */
  requestImageOcr(requestId: number, relB64: string): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.imageOcrRequestHandler(requestId, BridgeCodec.decode(relB64));
  }

  /** v2.15 15.3：Web 侧查看器超分请求；requestId 非法直接忽略。 */
  requestImageSuperRes(requestId: number, relB64: string): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.imageSuperResRequestHandler(requestId, BridgeCodec.decode(relB64));
  }

  /** v2.15 15.3：确认保存增强图（两阶段第二段；ArkTS 侧落盘并回写引用）。 */
  confirmSaveEnhancedImage(requestId: number): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.enhancedImageConfirmHandler(requestId);
  }

  /** v2.15 15.3：取消/放弃增强图（ArkTS 侧释放暂存 PixelMap）。 */
  cancelEnhancedImage(requestId: number): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.enhancedImageCancelHandler(requestId);
  }

  /** v2.15 15.2：OCR 面板「复制」；解码失败静默（面板停在当前状态，可重按）。 */
  copyOcrText(textB64: string): void {
    try {
      this.ocrCopyHandler(BridgeCodec.decode(textB64));
    } catch {
      return;
    }
  }

  /** v2.15 15.2：OCR 面板「插入笔记」；解码失败静默。 */
  insertOcrText(textB64: string): void {
    try {
      this.ocrInsertHandler(BridgeCodec.decode(textB64));
    } catch {
      return;
    }
  }

  /** v2.14 14.2：粘贴命中图片；mime / 源文件名为文本 base64，dataB64 为图片原始字节 base64。 */
  /** v2.113：Web 标题折叠开关；非法序号忽略，状态由 PreviewBridge 按「库 + 栏 + 笔记」持有。 */
  onHeadingFoldToggle(index: number): void {
    if (!Number.isInteger(index) || index < 0) {
      return;
    }
    this.headingFoldToggleHandler(index);
  }

  /** v2.114：Web 遮挡单处揭开 / 再遮住；非法序号忽略。 */
  onReadingCoverToggle(index: number): void {
    if (!Number.isInteger(index) || index < 0) {
      return;
    }
    this.readingCoverToggleHandler(index);
  }

  onPasteImage(mimeB64: string, fileNameB64: string, dataB64: string): void {
    try {
      this.pasteImageHandler(BridgeCodec.decode(mimeB64), BridgeCodec.decode(fileNameB64), dataB64);
    } catch {
      return;
    }
  }
}

/** 桥接内部实现：页面就绪前收到的指令先进队列，onPageEnd 后按序补发 */
class PreviewImpl {
  private controller: webview.WebviewController;
  private readyFlag: boolean = false;
  private pending: string[] = [];
  private scriptFailureReported: boolean = false;
  private onScriptFailure: () => void;

  constructor(controller: webview.WebviewController, onScriptFailure: () => void = () => {}) {
    this.controller = controller;
    this.onScriptFailure = onScriptFailure;
  }

  get ready(): boolean {
    return this.readyFlag;
  }

  async markReady(): Promise<void> {
    if (this.readyFlag) {
      return;
    }
    while (this.pending.length > 0) {
      const queue = this.pending;
      this.pending = [];
      for (const script of queue) {
        await this.controller.runJavaScript(script);
      }
    }
    this.readyFlag = true;
  }

  setContent(text: string, sourceText: string, sourceEdits: WikiLinkPreviewEdit[]): void {
    // 空串直通（BridgeCodec）：空笔记是常态，util.Base64Helper 对空输入会抛错
    const payload = BridgeCodec.encode(text);
    const sourcePayload = BridgeCodec.encode(sourceText);
    const mapPayload = BridgeCodec.encode(JSON.stringify(sourceEdits));
    this.enqueue(`window.__mdpreview.setContent('${payload}','${sourcePayload}','${mapPayload}')`);
  }

  setHeadingFolds(indices: number[]): void {
    this.enqueue(`window.__mdpreview.setHeadingFolds(${JSON.stringify(indices)})`);
  }

  setReadingCover(enabled: boolean, revealedIndices: number[]): void {
    this.enqueue(`window.__mdpreview.setReadingCover(${enabled},${JSON.stringify(revealedIndices)})`);
  }

  setEditable(editable: boolean): void {
    this.enqueue(`window.__mdpreview.setEditable(${editable})`);
  }

  /** v2.34 34.5：沉浸阅读只读模式（Web 侧独立标记，不改 editable）。 */
  setImmersiveReading(active: boolean): void {
    this.enqueue(`window.__mdpreview.setImmersiveReading(${active})`);
  }

  /** v2.86：演示状态（按进入时正文快照分页，只读且拦截所有离开当前笔记的交互）。 */
  setPresentationMode(active: boolean): void {
    this.enqueue(`window.__mdpreview.setPresentationMode(${active})`);
  }

  /** v2.86：翻页命令（白名单动作：next / prev / first / last）。 */
  presentationCommand(action: string): void {
    if (action === 'next' || action === 'prev' || action === 'first' || action === 'last') {
      this.enqueue(`window.__mdpreview.presentationCommand('${action}')`);
    }
  }

  setPreviewZoomPercent(percent: number): void {
    this.enqueue(`window.__mdpreview.setPreviewZoomPercent(${normalizePreviewZoomPercent(percent)})`);
  }

  setPreviewZoomControlsVisible(visible: boolean): void {
    this.enqueue(`window.__mdpreview.setPreviewZoomControlsVisible(${visible})`);
  }

  applyFormat(kind: string): void {
    const allowed = ['paragraph', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'bold', 'italic', 'list', 'ordered', 'task', 'quote'];
    if (allowed.includes(kind)) this.enqueue(`window.__mdpreview.applyFormat('${kind}')`);
  }

  /** v1.30 30.4：完成编辑 —— Web 侧 blur 当前可编辑块并通知失焦（收键盘 + 收停靠栏） */
  finishSimpleEditing(): void {
    this.enqueue('window.__mdpreview.finishSimpleEditing()');
  }

  /** v2.34 34.4：沉浸阅读「编辑」退出 —— 简单模式聚焦首个可编辑块 */
  focusFirstEditableBlock(): void {
    this.enqueue('window.__mdpreview.focusFirstEditableBlock()');
  }

  /** Aa 面板避让系统选区 UI：清 DOM 选区（隐藏手柄/胶囊菜单），Web 侧保留编辑选区 */
  suppressSelectionUI(): void {
    this.enqueue('window.__mdpreview.suppressSelectionUI()');
  }

  /** 关闭 Aa 面板后重放编辑选区，恢复系统选区 UI */
  restoreSelectionUI(): void {
    this.enqueue('window.__mdpreview.restoreSelectionUI()');
  }

  applyTableStructureOperation(type: string, side: string, row: number, column: number,
    from: number, to: number): void {
    if (!['insertRow', 'insertColumn', 'deleteRow', 'deleteColumn'].includes(type) ||
      !['up', 'down', 'left', 'right'].includes(side) ||
      !Number.isInteger(row) || !Number.isInteger(column) ||
      !Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) return;
    this.enqueue(`window.__mdpreview.applyTableStructureOperation('${type}','${side}',${row},${column},${from},${to})`);
  }

  insertTable(rows: number, columns: number): void {
    if (Number.isInteger(rows) && rows > 0 && rows <= 8 &&
      Number.isInteger(columns) && columns > 0 && columns <= 6) {
      this.enqueue(`window.__mdpreview.insertTable(${rows},${columns})`);
    }
  }

  focusTableCell(from: number, to: number, row: number, column: number): void {
    if (Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to >= from &&
      Number.isInteger(row) && row >= 0 && Number.isInteger(column) && column >= 0) {
      this.enqueue(`window.__mdpreview.focusTableCell(${from},${to},${row},${column})`);
    }
  }

  editHistory(action: PreviewEditHistoryAction): void {
    this.enqueue(`window.__mdpreview.editHistory('${action}')`);
  }

  insertText(text: string): void {
    const payload = BridgeCodec.encode(text);
    this.enqueue(`window.__mdpreview.insertText('${payload}')`);
  }

  requestEditableContent(id: number): void {
    this.enqueue(`window.__mdpreview.flushEditableContent(${id})`);
  }

  resetDocument(): void {
    this.enqueue('window.__mdpreview.resetDocument()');
  }

  setNoteDir(dir: string): void {
    const payload = BridgeCodec.encode(dir);
    this.enqueue(`window.__mdpreview.setNoteDir('${payload}')`);
  }

  setTheme(theme: string): void {
    const safe = theme === 'dark' ? 'dark' : 'light';
    this.enqueue(`window.__mdpreview.setTheme('${safe}')`);
  }

  closeImageViewer(): void {
    this.enqueue('window.__mdpreview.closeImageViewer()');
  }

  /** v2.49 49.1：清除 Web 侧图片选中描边（浮条关闭 / 切笔记 / Esc 后）。 */
  clearImageSelection(): void {
    this.enqueue('window.__mdpreview.clearImageSelection()');
  }

  /** v2.49 49.2：让 Web 侧对当前选中图片打开既有看图器（等价只读态 openImage）。 */
  openSelectedImageViewer(): void {
    this.enqueue('window.__mdpreview.openSelectedImageViewer()');
  }

  focusBlock(from: number, to: number): void {
    if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) {
      return;
    }
    this.enqueue(`window.__mdpreview.focusLockedBlock(${from},${to})`);
  }

  activateLockedContent(from: number, to: number, inlineIndex: number = -1): void {
    if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from) {
      return;
    }
    this.enqueue(`window.__mdpreview.activateLockedContent(${from},${to},${inlineIndex})`);
  }

  completeCodeBlockEdit(id: number, applied: boolean): void {
    if (Number.isInteger(id) && id > 0) {
      this.enqueue(`window.__mdpreview.completeCodeBlockEdit(${id},${applied})`);
    }
  }

  copyCodeBlock(from: number, to: number): void {
    if (Number.isInteger(from) && Number.isInteger(to) && from >= 0 && to > from) {
      this.enqueue(`window.__mdpreview.copyCodeBlock(${from},${to})`);
    }
  }

  scrollToHeading(index: number): void {
    this.enqueue(`window.__mdpreview.scrollToHeading(${Math.max(0, Math.floor(index))})`);
  }

  restoreScrollTop(top: number): void {
    const safeTop: number = Number.isFinite(top) ? Math.max(0, Math.floor(top)) : 0;
    this.enqueue(`window.__mdpreview.restoreScrollTop(${safeTop})`);
  }

  scrollToSourceLine(anchor: PreviewFollowAnchor): void {
    const line: number = Number.isInteger(anchor.line) ? Math.max(1, anchor.line) : 1;
    const lineProgress: number = Number.isFinite(anchor.lineProgress)
      ? Math.max(0, Math.min(1, anchor.lineProgress)) : 0;
    const viewportRatio: number = Number.isFinite(anchor.viewportRatio)
      ? Math.max(0, Math.min(1, anchor.viewportRatio)) : 0;
    this.enqueue(`window.__mdpreview.scrollToSourceLine(${line},${lineProgress},${viewportRatio},` +
      `${anchor.atStart},${anchor.atEnd})`);
  }

  cancelSourceFollow(): void {
    this.enqueue('window.__mdpreview.cancelSourceFollow()');
  }

  requestShareCaptureMetrics(id: number): void {
    this.enqueue(`window.__mdpreview.requestShareCaptureMetrics(${id})`);
  }

  appendShareWatermark(id: number, settingsJson: string): void {
    this.enqueue(`window.__mdpreview.appendShareWatermark(${id},${JSON.stringify(settingsJson)})`);
  }

  setShareCaptureScrollTop(id: number, top: number): void {
    this.enqueue(`window.__mdpreview.setShareCaptureScrollTop(${id},${top})`);
  }

  /** v2.15 15.2：OCR 结果回送（textB64/messageB64 均为 base64，插值安全）。 */
  deliverImageOcrResult(requestId: number, ok: boolean, textB64: string, messageB64: string): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.enqueue(`window.__mdpreview.onImageOcrResult(${requestId},${ok},'${textB64}','${messageB64}')`);
  }

  /**
   * v2.15 15.3：超分结果回送。dataUri 为 data:image/*;base64, 字面量，
   * 仅含安全字符可直接插值；体积可达数 MB，与 setContent 全文 b64 同链路（已验证可行）。
   */
  deliverImageSuperResResult(requestId: number, ok: boolean, dataUri: string, messageB64: string): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.enqueue(`window.__mdpreview.onImageSuperResResult(${requestId},${ok},'${dataUri}','${messageB64}')`);
  }

  /** v2.15 15.3：增强图保存结果回送。 */
  deliverEnhancedImageSaved(requestId: number, ok: boolean, messageB64: string): void {
    if (!Number.isInteger(requestId) || requestId <= 0) {
      return;
    }
    this.enqueue(`window.__mdpreview.onEnhancedImageSaved(${requestId},${ok},'${messageB64}')`);
  }

  /** Install a fixed click delegate; link targets travel through the existing JS proxy. */
  watchWikiLinks(): void {
    this.enqueue(`document.addEventListener('click',function(event){var node=event.target;
      while(node&&node!==document){
      if(node.nodeType===1&&node.tagName==='BUTTON'&&node.classList.contains('note-tag')&&
      node.hasAttribute('data-note-tag')){event.preventDefault();event.stopPropagation();
      var tagApi=window.__arkts;if(tagApi&&typeof tagApi.onNoteTagClick==='function'){
      tagApi.onNoteTagClick(btoa(unescape(encodeURIComponent(node.getAttribute('data-note-tag')||''))));}return;}
      if(node.nodeType===1&&node.classList&&node.classList.contains('wiki-link')){
      var href=node.getAttribute('href')||'';if(href.indexOf('#wikilink:')===0){
      if(window.__mdpreview&&window.__mdpreview.isEditable()&&
      node.hasAttribute('data-preview-inline-index')&&
      !(typeof window.__mdpreview.isLockedTapActivation==='function'&&
      window.__mdpreview.isLockedTapActivation()))return;event.preventDefault();event.stopPropagation();
      var api=window.__arkts;if(api&&typeof api.onWikiLinkClick==='function'){
      api.onWikiLinkClick(href.substring(10));}}return;}
      if(node.nodeType===1&&node.tagName==='A'){var raw=node.getAttribute('href')||'';
      if(raw.length>0&&raw.charAt(0)!=='#'&&!/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(raw)){
      if(window.__mdpreview&&window.__mdpreview.isEditable()&&
      node.hasAttribute('data-preview-inline-index')&&
      !(typeof window.__mdpreview.isLockedTapActivation==='function'&&
      window.__mdpreview.isLockedTapActivation()))return;event.preventDefault();event.stopPropagation();
      var proxy=window.__arkts;if(proxy&&typeof proxy.onVaultLinkClick==='function'){
      proxy.onVaultLinkClick(encodeURIComponent(raw));}}return;}node=node.parentElement;}} ,true)`);
  }

  prepareShareCapturePages(id: number, pageCount: number): void {
    this.enqueue(`window.__mdpreview.prepareShareCapturePages(${id},${pageCount})`);
  }

  private enqueue(script: string): void {
    if (this.readyFlag) {
      void this.controller.runJavaScript(script).then((): void => {
        this.scriptFailureReported = false;
      }).catch((): void => {
        if (!this.scriptFailureReported) {
          this.scriptFailureReported = true;
          this.onScriptFailure();
        }
      });
    } else {
      this.pending.push(script);
    }
  }
}

/** 父组件持有的句柄：页面就绪前调用会进队列，不会丢 */
export class PreviewBridge {
  private impl: PreviewImpl | undefined = undefined;
  private unavailable: boolean = false;
  private readyWaiters: Array<() => void> = [];
  private content: string = '';
  private sourceContent: string = '';
  private sourceEdits: WikiLinkPreviewEdit[] = [];
  private editable: boolean = false;
  private hasContent: boolean = false;
  private workspaceScrollTop: number = 0;
  private hasWorkspaceScrollTop: boolean = false;
  private noteDir: string = '';
  /** v2.113：折叠态按「库 + 栏 + 笔记」存在本次会话内存，零落盘。 */
  private headingFoldNoteKey: string = '';
  private headingFoldSets: Map<string, number[]> = new Map<string, number[]>();
  /** v2.114：遮挡开关与逐处揭开状态按「库 + 栏 + 笔记」存在本次会话内存，零落盘。 */
  private readingCoverNoteKey: string = '';
  private readingCoverEnabled: Map<string, boolean> = new Map<string, boolean>();
  private readingCoverRevealed: Map<string, number[]> = new Map<string, number[]>();
  private theme: string = 'light';
  private previewZoomPercent: number = 100;
  private zoomControlsVisible: boolean = false;
  /** v2.34 34.5：沉浸只读态，impl 重绑（Web 重建）时重放。 */
  private immersive: boolean = false;
  private presentationMode: boolean = false;
  private captureWaiters: Map<number, CaptureWaiter> = new Map<number, CaptureWaiter>();
  private nextCaptureId: number = 1;
  private contentWaiters: Map<number, ContentWaiter> = new Map<number, ContentWaiter>();
  private nextContentId: number = 1;
  onEditableContentChange: (content: string) => void = (_content: string) => {};
  onCompositionChange: (composing: boolean) => void = (_composing: boolean) => {};
  onCodeBlockEdit: (request: PreviewCodeEditRequest) => void =
    (_request: PreviewCodeEditRequest) => {};
  onCodeBlockEditingChange: (editing: boolean) => void = (_editing: boolean) => {};
  onLockedContentTap: () => void = () => {};
  onBlockAnchorChange: (anchor: PreviewBlockAnchor | null) => void = (_anchor: PreviewBlockAnchor | null) => {};
  /** v2.49 49.1：图片动作锚点变化（点击图片给锚点；Web 侧重渲染 / clearImageSelection 后给 null） */
  onImageActionAnchorChange: (anchor: PreviewImageActionAnchor | null) => void =
    (_anchor: PreviewImageActionAnchor | null) => {};
  onContentReplacing: () => void = () => {};

  bind(impl: PreviewImpl): void {
    this.impl = impl;
    this.unavailable = false;
    impl.setNoteDir(this.noteDir);
    impl.setTheme(this.theme);
    impl.setEditable(this.editable);
    impl.setImmersiveReading(this.immersive);
    impl.setPresentationMode(this.presentationMode);
    impl.setPreviewZoomPercent(this.previewZoomPercent);
    impl.setPreviewZoomControlsVisible(this.zoomControlsVisible);
    if (this.hasContent) {
      impl.setContent(this.content, this.sourceContent, this.sourceEdits);
      impl.setHeadingFolds(this.currentHeadingFolds());
      impl.setReadingCover(this.currentReadingCoverEnabled(), this.currentReadingCoverRevealed());
    }
    if (this.hasWorkspaceScrollTop) {
      impl.restoreScrollTop(this.workspaceScrollTop);
    }
  }

  unbind(impl: PreviewImpl): void {
    if (this.impl === impl) {
      this.impl = undefined;
    }
  }

  get ready(): boolean {
    return this.impl?.ready ?? false;
  }

  waitUntilReady(): Promise<void> {
    if (this.ready || this.unavailable) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void): void => {
      this.readyWaiters.push(resolve);
    });
  }

  notifyReady(): void {
    this.unavailable = false;
    const waiters = this.readyWaiters;
    this.readyWaiters = [];
    for (const resolve of waiters) {
      resolve();
    }
  }

  notifyUnavailable(): void {
    this.unavailable = true;
    const waiters = this.readyWaiters;
    this.readyWaiters = [];
    for (const resolve of waiters) {
      resolve();
    }
  }

  setContent(text: string, sourceText: string = text, sourceEdits: WikiLinkPreviewEdit[] = []): void {
    if (this.hasContent && (this.content !== text || this.sourceContent !== sourceText)) {
      this.onContentReplacing();
    }
    this.content = text;
    this.sourceContent = sourceText;
    this.sourceEdits = sourceEdits;
    this.hasContent = true;
    this.impl?.setContent(text, sourceText, sourceEdits);
    // v2.113 / v2.114：重渲染后重放本笔记折叠与遮挡态；加载时已清空则恢复全展开 / 全部揭开。
    this.impl?.setHeadingFolds(this.currentHeadingFolds());
    this.impl?.setReadingCover(this.currentReadingCoverEnabled(), this.currentReadingCoverRevealed());
  }

  private currentReadingCoverEnabled(): boolean {
    if (this.readingCoverNoteKey.length === 0) {
      return false;
    }
    return this.readingCoverEnabled.get(this.readingCoverNoteKey) ?? false;
  }

  private currentReadingCoverRevealed(): number[] {
    if (this.readingCoverNoteKey.length === 0) {
      return [];
    }
    return this.readingCoverRevealed.get(this.readingCoverNoteKey) ?? [];
  }

  /** v2.114：切换当前笔记 / 栏 / 库时绑定遮挡态分组；切笔记后默认关闭且全部揭开。 */
  setReadingCoverNote(vaultId: string, pane: string, notePath: string): void {
    const key: string = readingCoverKey(vaultId, pane, notePath);
    if (key === this.readingCoverNoteKey) {
      return;
    }
    this.readingCoverNoteKey = key;
    this.impl?.setReadingCover(this.currentReadingCoverEnabled(), this.currentReadingCoverRevealed());
  }

  /** v2.114：切笔记 / 切库 / 重开时清空遮挡开关与逐处揭开状态。 */
  clearReadingCover(): void {
    this.readingCoverEnabled.clear();
    this.readingCoverRevealed.clear();
    this.readingCoverNoteKey = '';
    this.impl?.setReadingCover(false, []);
  }

  isReadingCoverEnabled(): boolean {
    return this.currentReadingCoverEnabled();
  }

  /** v2.114：更多菜单开关；关闭时一并清空已揭开集合，重开从全遮开始。 */
  setReadingCoverEnabled(enabled: boolean): void {
    if (this.readingCoverNoteKey.length === 0) {
      return;
    }
    this.readingCoverEnabled.set(this.readingCoverNoteKey, enabled);
    if (!enabled) {
      this.readingCoverRevealed.delete(this.readingCoverNoteKey);
    }
    this.impl?.setReadingCover(enabled, this.currentReadingCoverRevealed());
  }

  /** v2.114：点按色块揭开 / 重新遮住，仅改显示，不写文件。 */
  handleReadingCoverToggle(index: number): void {
    if (this.readingCoverNoteKey.length === 0 || !this.currentReadingCoverEnabled()) {
      return;
    }
    const current: number[] = this.currentReadingCoverRevealed();
    const next: number[] = toggleReadingCoverRevealed(current, index);
    this.readingCoverRevealed.set(this.readingCoverNoteKey, next);
    this.impl?.setReadingCover(true, next);
  }

  private currentHeadingFolds(): number[] {
    if (this.headingFoldNoteKey.length === 0) {
      return [];
    }
    return this.headingFoldSets.get(this.headingFoldNoteKey) ?? [];
  }

  /** v2.113：切换当前笔记 / 库时绑定折叠态分组；键为空表示无笔记，不折叠。 */
  setHeadingFoldNote(vaultId: string, pane: string, notePath: string): void {
    const key: string = headingFoldKey(vaultId, pane, notePath);
    if (key === this.headingFoldNoteKey) {
      return;
    }
    this.headingFoldNoteKey = key;
    this.impl?.setHeadingFolds(this.currentHeadingFolds());
  }

  /** v2.113：切库 / 关闭笔记时清空会话内存折叠态，重开恢复全部展开。 */
  clearHeadingFolds(): void {
    this.headingFoldSets.clear();
    this.headingFoldNoteKey = '';
    this.impl?.setHeadingFolds([]);
  }

  /** v2.113：Web 点按折叠开关，仅改内存态并回灌显示，不写文件、不触发保存。 */
  handleHeadingFoldToggle(index: number): void {
    if (this.headingFoldNoteKey.length === 0) {
      return;
    }
    const current: number[] = this.currentHeadingFolds();
    const next: number[] = toggleHeadingFoldIndex(current, index);
    if (next.length === current.length) {
      return;
    }
    this.headingFoldSets.set(this.headingFoldNoteKey, next);
    this.impl?.setHeadingFolds(next);
  }

  /** v2.113：章节列表 / 搜索命中当前笔记时展开全部折叠段。 */
  expandAllHeadingFolds(): void {
    if (this.headingFoldNoteKey.length === 0) {
      return;
    }
    if (!this.headingFoldSets.has(this.headingFoldNoteKey)) {
      return;
    }
    this.headingFoldSets.delete(this.headingFoldNoteKey);
    this.impl?.setHeadingFolds([]);
  }

  /** v2.113：跳转命中折叠段（含嵌套父节）时按源行号自动展开。 */
  expandHeadingFoldsForLine(line: number): void {
    if (this.headingFoldNoteKey.length === 0 || !Number.isInteger(line) || line < 1) {
      return;
    }
    const folded: number[] = this.currentHeadingFolds();
    if (folded.length === 0) {
      return;
    }
    const ranges: HeadingFoldRange[] = parseHeadingFoldRanges(this.sourceContent);
    const covering: number[] = headingIndicesCoveringLine(ranges, line);
    if (covering.length === 0) {
      return;
    }
    const next: number[] = folded.filter((index: number): boolean => covering.indexOf(index) < 0);
    if (next.length === folded.length) {
      return;
    }
    this.headingFoldSets.set(this.headingFoldNoteKey, next);
    this.impl?.setHeadingFolds(next);
  }

  setEditable(editable: boolean): void {
    this.editable = editable;
    this.impl?.setEditable(editable);
  }

  /** v2.49 49.1：转发 Web 侧清除图片选中描边；页面未就绪时由 enqueue 排队不丢。 */
  clearImageSelection(): void {
    this.impl?.clearImageSelection();
  }

  /** v2.49 49.2：转发 Web 侧对当前选中图片打开看图器。 */
  openSelectedImageViewer(): void {
    this.impl?.openSelectedImageViewer();
  }

  /** v2.34 34.5：沉浸只读态（与 editable 独立，Web 重建后由 bind 重放）。 */
  setImmersiveReading(active: boolean): void {
    this.immersive = active;
    this.impl?.setImmersiveReading(active);
  }

  /** v2.86：演示状态（与沉浸独立；Web 重建后由 bind 重放）。 */
  setPresentationMode(active: boolean): void {
    this.presentationMode = active;
    this.impl?.setPresentationMode(active);
  }

  presentationCommand(action: string): void {
    this.impl?.presentationCommand(action);
  }

  setPreviewZoomPercent(percent: number): void {
    this.previewZoomPercent = normalizePreviewZoomPercent(percent);
    this.impl?.setPreviewZoomPercent(this.previewZoomPercent);
  }

  rememberPreviewZoomPercent(percent: number): void {
    this.previewZoomPercent = normalizePreviewZoomPercent(percent);
  }

  /** v2.34 34.4：沉浸阅读进入时读取该栏当前缩放，作为底部 A−/A+ 步进起点。 */
  currentPreviewZoomPercent(): number {
    return this.previewZoomPercent;
  }

  setPreviewZoomControlsVisible(visible: boolean): void {
    this.zoomControlsVisible = visible;
    this.impl?.setPreviewZoomControlsVisible(visible);
  }

  applyFormat(kind: string): void {
    this.impl?.applyFormat(kind);
  }

  /** v1.30 30.4：完成编辑（简单模式停靠格式栏的「完成编辑」按钮） */
  finishSimpleEditing(): void {
    this.impl?.finishSimpleEditing();
  }

  /** v2.34 34.4：沉浸阅读「编辑」退出 —— 简单模式聚焦首个可编辑块（由预览 Web 侧承接） */
  focusFirstEditableBlock(): void {
    this.impl?.focusFirstEditableBlock();
  }

  /** Aa 面板避让系统选区 UI：清 DOM 选区（隐藏手柄/胶囊菜单），Web 侧保留编辑选区 */
  suppressSelectionUI(): void {
    this.impl?.suppressSelectionUI();
  }

  /** 关闭 Aa 面板后重放编辑选区，恢复系统选区 UI */
  restoreSelectionUI(): void {
    this.impl?.restoreSelectionUI();
  }

  applyTableStructureOperation(type: string, side: string, row: number, column: number,
    from: number, to: number): void {
    this.impl?.applyTableStructureOperation(type, side, row, column, from, to);
  }

  insertTable(rows: number, columns: number): void {
    this.impl?.insertTable(rows, columns);
  }

  focusTableCell(from: number, to: number, row: number, column: number): void {
    this.impl?.focusTableCell(from, to, row, column);
  }

  editHistory(action: PreviewEditHistoryAction): void {
    this.impl?.editHistory(action);
  }

  completeCodeBlockEdit(id: number, applied: boolean): void {
    this.impl?.completeCodeBlockEdit(id, applied);
  }

  copyCodeBlock(from: number, to: number): void {
    this.impl?.copyCodeBlock(from, to);
  }

  insertText(text: string): void {
    this.impl?.insertText(text);
  }

  /** v2.15 15.2：OCR 结果回送 Web（Index 侧处理后调用）。 */
  deliverImageOcrResult(requestId: number, ok: boolean, textB64: string, messageB64: string): void {
    this.impl?.deliverImageOcrResult(requestId, ok, textB64, messageB64);
  }

  /** v2.15 15.3：超分结果回送 Web（dataUri 直传，Web 侧直接展示）。 */
  deliverImageSuperResResult(requestId: number, ok: boolean, dataUri: string, messageB64: string): void {
    this.impl?.deliverImageSuperResResult(requestId, ok, dataUri, messageB64);
  }

  /** v2.15 15.3：增强图保存结果回送 Web。 */
  deliverEnhancedImageSaved(requestId: number, ok: boolean, messageB64: string): void {
    this.impl?.deliverEnhancedImageSaved(requestId, ok, messageB64);
  }

  requestEditableContent(): Promise<string> {
    const id = this.nextContentId++;
    return new Promise<string>((resolve: (content: string) => void, reject: (error: Error) => void): void => {
      const timerId = setTimeout((): void => {
        this.contentWaiters.delete(id);
        reject(new Error('等待正文编辑内容超时'));
      }, 3000);
      this.contentWaiters.set(id, { resolve: resolve, reject: reject, timerId: timerId });
      this.impl?.requestEditableContent(id);
    });
  }

  handleEditableContent(id: number, contentB64: string): void {
    const waiter = this.contentWaiters.get(id);
    if (!waiter) return;
    this.contentWaiters.delete(id);
    clearTimeout(waiter.timerId);
    try {
      const content = BridgeCodec.decode(contentB64);
      this.sourceContent = content;
      waiter.resolve(content);
    } catch {
      waiter.reject(new Error('读取正文编辑内容失败'));
    }
  }

  handleEditableContentChange(contentB64: string): void {
    try {
      const content = BridgeCodec.decode(contentB64);
      this.sourceContent = content;
      this.onEditableContentChange(content);
    } catch {
      hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '正文编辑内容解码失败');
    }
  }

  handleCompositionChange(state: string): void {
    this.onCompositionChange(state === 'start');
  }

  setNoteDir(dir: string): void {
    this.noteDir = dir;
    this.impl?.setNoteDir(dir);
  }

  setTheme(theme: string): void {
    this.theme = theme === 'dark' ? 'dark' : 'light';
    this.impl?.setTheme(theme);
  }

  private imageViewerOpen: boolean = false;

  setImageViewerOpen(open: boolean): void {
    this.imageViewerOpen = open;
  }

  closeImageViewer(): boolean {
    if (!this.imageViewerOpen) {
      return false;
    }
    this.impl?.closeImageViewer();
    return true;
  }

  focusBlock(from: number, to: number): void {
    this.impl?.focusBlock(from, to);
  }

  activateLockedContent(from: number, to: number, inlineIndex: number = -1): void {
    this.impl?.activateLockedContent(from, to, inlineIndex);
  }

  scrollToHeading(index: number): void {
    this.impl?.scrollToHeading(index);
  }

  restoreScrollTop(top: number): void {
    this.rememberScrollTop(top);
    this.impl?.restoreScrollTop(top);
  }

  scrollToSourceLine(anchor: PreviewFollowAnchor): void {
    this.impl?.scrollToSourceLine(anchor);
  }

  cancelSourceFollow(): void {
    this.impl?.cancelSourceFollow();
  }

  rememberScrollTop(top: number): void {
    this.workspaceScrollTop = Number.isFinite(top) ? Math.max(0, top) : 0;
    this.hasWorkspaceScrollTop = true;
  }

  resetDocument(): void {
    this.imageViewerOpen = false;
    this.impl?.resetDocument();
  }

  requestShareCaptureMetrics(): Promise<PreviewCaptureResult> {
    return this.requestCapture((id: number): void => {
      this.impl?.requestShareCaptureMetrics(id);
    });
  }

  appendShareWatermark(enabled: boolean, signature: string): Promise<PreviewCaptureResult> {
    return this.requestCapture((id: number): void => {
      const settingsJson: string = '{"enabled":' + (enabled ? 'true' : 'false') +
        ',"signature":' + JSON.stringify(signature) + '}';
      this.impl?.appendShareWatermark(id, settingsJson);
    });
  }

  setShareCaptureScrollTop(top: number): Promise<PreviewCaptureResult> {
    return this.requestCapture((id: number): void => {
      this.impl?.setShareCaptureScrollTop(id, top);
    });
  }

  prepareShareCapturePages(pageCount: number): Promise<PreviewCaptureResult> {
    return this.requestCapture((id: number): void => {
      this.impl?.prepareShareCapturePages(id, pageCount);
    });
  }

  cancelShareCaptureRequests(message: string): void {
    this.captureWaiters.forEach((waiter: CaptureWaiter): void => {
      clearTimeout(waiter.timerId);
      waiter.reject(new Error(message));
    });
    this.captureWaiters.clear();
  }

  handleShareCaptureResult(payload: string): void {
    let result: Record<string, string | number>;
    try {
      result = JSON.parse(payload) as Record<string, string | number>;
    } catch (error) {
      return;
    }
    const id: number = result['id'] as number;
    const waiter: CaptureWaiter | undefined = this.captureWaiters.get(id);
    if (waiter === undefined) {
      return;
    }
    clearTimeout(waiter.timerId);
    this.captureWaiters.delete(id);
    const errorText: string = (result['error'] as string) ?? '';
    if (errorText.length > 0) {
      waiter.reject(new Error(errorText));
      return;
    }
    waiter.resolve({
      scrollHeight: result['scrollHeight'] as number,
      viewportHeight: result['viewportHeight'] as number,
      viewportWidth: result['viewportWidth'] as number,
      scrollTop: result['scrollTop'] as number,
      debug: (result['debug'] as string) ?? ''
    });
  }

  private requestCapture(send: (id: number) => void): Promise<PreviewCaptureResult> {
    const currentId: number = this.nextCaptureId;
    this.nextCaptureId++;
    return new Promise<PreviewCaptureResult>((resolve: (result: PreviewCaptureResult) => void,
      reject: (error: Error) => void): void => {
      if (this.impl === undefined) {
        reject(new Error('分享预览尚未就绪'));
        return;
      }
      const timerId: number = setTimeout((): void => {
        this.captureWaiters.delete(currentId);
        reject(new Error('等待分享预览渲染超时，请重试'));
      }, 5000);
      this.captureWaiters.set(currentId, { resolve: resolve, reject: reject, timerId: timerId });
      try {
        send(currentId);
      } catch (error) {
        clearTimeout(timerId);
        this.captureWaiters.delete(currentId);
        reject(error as Error);
      }
    });
  }
}

/**
 * 可见的预览 Web 组件（占满预览栏）。
 * 硬约束 12：宽高 ≤ 7680px 物理像素 —— 预览栏 1/3 屏约 1061px，在限内。
 */
@Component
export struct PreviewWebView {
  /** 由 EntryAbility 跟随系统颜色模式写入。 */
  @StorageProp('appTheme') @Watch('onThemeChanged') theme: string = 'light';
  /** 前后台标记（AppFreeze 缓解，2026-11-28）：后台 → onInactive()，前台 → onActive()。 */
  @StorageProp('appInForeground') @Watch('onAppForegroundChanged') appInForeground: boolean = true;
  @Prop @Watch('onThemeOverrideChanged') themeOverride: string = '';
  @Prop @Watch('onEditableChanged') editable: boolean = false;
  @Prop @Watch('onZoomControlsVisibleChanged') zoomControlsVisible: boolean = false;
  @State private pageReady: boolean = false;
  @State private loadFailed: boolean = false;
  /** 读库内图片 → data URI（找不到/读失败返回空串，Web 侧显示「图片不存在」） */
  onReadAsset: (relPath: string) => string = (relPath: string) => '';
  /** Web 加载错误 */
  onError: (msg: string) => void = (msg: string) => {};
  /** 双链点击回调，参数为目标文本。 */
  onWikiLinkClick: (target: string) => void = (_target: string) => {};
  /** 库内普通 Markdown 链接点击回调，参数为链接目标原文（含 ./ ../ 或百分号编码）。 */
  onVaultLinkClick: (href: string) => void = (_href: string) => {};
  /** Web 预览视口滚动位置；只上报数字，不传递笔记内容。第二参为 0–100 阅读进度（v2.34 34.4）。 */
  onScrollPositionChange: (top: number, progressPercent?: number) => void = (top: number) => {};
  /** v2.34 34.6：Web 内图片查看器开合（'open'/'closed'），父级据此成对控制场景级系统栏。 */
  onImageViewerStateChange: (open: boolean) => void = (_open: boolean) => {};
  /** v2.34 34.5：沉浸阅读中轻点正文非交互位，父级切换浮动工具显隐。 */
  onImmersiveChromeToggle: () => void = () => {};
  /** v2.86：演示状态回报（JSON 字符串，仅页数 / 当前页 / 可滚动等非内容字段）。 */
  onPresentationState: (payload: string) => void = (_payload: string): void => {};
  /** Web 页面桥接就绪。 */
  onReady: () => void = () => {};
  onEditableContentChange: (content: string) => void = (_content: string) => {};
  onCompositionChange: (composing: boolean) => void = (_composing: boolean) => {};
  onCodeBlockEdit: (request: PreviewCodeEditRequest) => void =
    (_request: PreviewCodeEditRequest) => {};
  onTableActionMessage: (message: string) => void = (_message: string) => {};
  onCodeBlockEditingChange: (editing: boolean) => void = (_editing: boolean) => {};
  onCopyCodeBlockContent: (content: string) => void = (_content: string) => {};
  onCodeBlockCopyFailed: () => void = () => {};
  onSimpleFormatUnsupported: () => void = () => {};
  /** v1.30 30.1：简单模式正文可编辑块聚焦/失焦通知（停靠格式栏显隐依据） */
  onSimpleTextFocusChange: (focused: boolean) => void = (_focused: boolean) => {};
  /** v2.11 211.5：预览标签 chip 点击回调，参数为标签书写形式（不含 #）。 */
  onNoteTagClick: (tag: string) => void = (_tag: string) => {};
  /** v2.15 15.2：查看器 OCR 请求（relPath 为库内相对路径，已解码）。 */
  onImageOcrRequest: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string) => {};
  /** v2.15 15.3：查看器超分请求（relPath 为库内相对路径，已解码）。 */
  onImageSuperResRequest: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string) => {};
  /** v2.15 15.3：超分结果确认保存（Index 侧落盘 + 回写引用 + 刷新）。 */
  onEnhancedImageConfirm: (requestId: number) => void = (_requestId: number) => {};
  /** v2.15 15.3：放弃增强结果（Index 侧释放暂存 PixelMap）。 */
  onEnhancedImageCancel: (requestId: number) => void = (_requestId: number) => {};
  /** v2.15 15.2：OCR 文本复制（Index 侧走系统剪贴板）。 */
  onOcrCopy: (text: string) => void = (_text: string) => {};
  /** v2.15 15.2：OCR 文本插入正文（Index 侧走既有 insertText 链路）。 */
  onOcrInsert: (text: string) => void = (_text: string) => {};
  /** v2.14 14.2：粘贴命中剪贴板图片（简单模式预览）——Index 侧走 v1.3 图片管线落库。 */
  onPasteImage: (mime: string, fileName: string, dataB64: string) => void =
    (_mime: string, _fileName: string, _dataB64: string) => {};
  onLockedContentTap: (anchor: PreviewBlockAnchor | null) => void =
    (_anchor: PreviewBlockAnchor | null) => {};
  /** Web 组件标识，供单张长图的视口分段截图定位。 */
  componentId: string = 'note-preview-web';
  /** v1.25：隐藏 Web 原生滚动条（长图分段截图时滚动条不进入合成结果；常规预览保持默认）。 */
  hideScrollBar: boolean = false;
  /**
   * v1.94 94.3：把 WebviewController 交给父级。
   * ArkWeb 官方 PDF 引擎 `WebviewController.createPdf()` 是实例方法，必须由持有
   * Web 组件的那一层调用；父组件（ShareFlowPanel 的捕获层）拿不到子组件的私有
   * 成员，故经此回调在 aboutToAppear 时交出句柄（controller 在组件构造期即已存在，
   * 不必等 onControllerAttached）。
   */
  onControllerReady: (controller: webview.WebviewController) => void = (_controller: webview.WebviewController): void => {};
  /** 父级通过这个句柄下发渲染内容 / 笔记目录 / 主题 */
  bridge: PreviewBridge = new PreviewBridge();

  private controller: webview.WebviewController = new webview.WebviewController();
  private proxy: PreviewNativeProxy = new PreviewNativeProxy();
  private base64: util.Base64Helper = new util.Base64Helper();
  private boundImpl: PreviewImpl | undefined = undefined;
  private componentActive: boolean = false;
  /** 代理是否已注册（onControllerAttached 里注册，onPageEnd 兜底） */
  private proxyRegistered: boolean = false;
  private webAreaVp: number[] = [0, 0, 0, 0];
  private latestBlockAnchorPayload: string = '';

  private effectiveTheme(): string {
    if (this.themeOverride === 'dark' || this.themeOverride === 'light') {
      return this.themeOverride;
    }
    return this.theme;
  }

  /** AppFreeze 缓解：应用退后台让常驻预览 Web 退出激活态，回前台恢复；controller 未关联时忽略。 */
  private onAppForegroundChanged(): void {
    try {
      if (this.appInForeground) {
        this.controller.onActive();
      } else {
        this.controller.onInactive();
      }
    } catch (_error) {
      hilog.debug(PREVIEW_DOMAIN, PREVIEW_TAG, '前后台激活态切换时 controller 不可用，跳过');
    }
  }

  aboutToAppear(): void {
    this.componentActive = true;
    // v1.94 94.3：交出 controller 句柄，供父级调 ArkWeb 官方 createPdf 生成矢量 PDF。
    this.onControllerReady(this.controller);
    this.proxy.imageViewerChangeHandler = (state: string): void => {
      const open: boolean = state === 'open';
      this.bridge.setImageViewerOpen(open);
      this.onImageViewerStateChange(open);
    };
    this.proxy.immersiveChromeToggleHandler = (): void => {
      this.onImmersiveChromeToggle();
    };
    this.proxy.presentationStateHandler = (payload: string): void => {
      this.onPresentationState(payload);
    };
    this.proxy.shareCaptureHandler = (payload: string): void => {
      this.bridge.handleShareCaptureResult(payload);
    };
    this.proxy.wikiLinkClickHandler = (targetB64: string): void => {
      this.handleWikiLinkClick(targetB64);
    };
    this.proxy.vaultLinkClickHandler = (hrefEncoded: string): void => {
      try {
        this.onVaultLinkClick(decodeURIComponent(hrefEncoded));
      } catch (_error) {
        hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '库内链接点击参数解码失败');
      }
    };
    this.proxy.workspaceScrollHandler = (top: number, progressPercent?: number): void => {
      this.onScrollPositionChange(top, progressPercent);
    };
    this.proxy.editableContentHandler = (contentB64: string): void => {
      this.bridge.handleEditableContentChange(contentB64);
    };
    this.proxy.editableContentRequestHandler = (id: number, contentB64: string): void => {
      this.bridge.handleEditableContent(id, contentB64);
    };
    this.proxy.compositionHandler = (state: string): void => {
      this.bridge.handleCompositionChange(state);
    };
    this.proxy.previewZoomChangeHandler = (percent: number): void => {
      this.bridge.rememberPreviewZoomPercent(percent);
    };
    this.proxy.lockedContentTapHandler = (payload: string): void => {
      this.onLockedContentTap(mapPreviewBlockAnchor(payload, this.webAreaVp));
    };
    this.proxy.lockedBlockSelectionHandler = (payload: string): void => {
      this.latestBlockAnchorPayload = payload;
      this.publishBlockAnchor();
    };
    // v2.49 49.1：图片点击信号独立通道，几何换算与块锚点同口径，回调交父级弹图片浮条。
    this.proxy.imageActionTapHandler = (payload: string): void => {
      const anchor: PreviewImageActionAnchor | null =
        mapPreviewImageActionAnchor(payload, this.webAreaVp);
      this.bridge.onImageActionAnchorChange(anchor);
    };
    this.proxy.codeBlockEditHandler = (request: PreviewCodeEditRequest): void => {
      this.onCodeBlockEdit(request);
    };
    this.proxy.tableActionMessageHandler = (message: string): void => {
      this.onTableActionMessage(message);
    };
    this.proxy.codeBlockEditingChangeHandler = (editing: boolean): void => {
      this.onCodeBlockEditingChange(editing);
    };
    this.proxy.codeBlockCopyHandler = (content: string): void => {
      this.onCopyCodeBlockContent(content);
    };
    this.proxy.codeBlockCopyFailedHandler = (): void => {
      this.onCodeBlockCopyFailed();
    };
    this.proxy.simpleFormatUnsupportedHandler = (): void => {
      this.onSimpleFormatUnsupported();
    };
    this.proxy.simpleTextFocusChangeHandler = (focused: boolean): void => {
      this.onSimpleTextFocusChange(focused);
    };
    this.proxy.noteTagClickHandler = (tagB64: string): void => {
      this.handleNoteTagClick(tagB64);
    };
    // v2.15 图片 AI 工具箱：Web 侧请求转发给父级（relB64 已在 Proxy 层解码为 relPath）
    this.proxy.imageOcrRequestHandler = (requestId: number, relPath: string): void => {
      this.onImageOcrRequest(requestId, relPath);
    };
    this.proxy.imageSuperResRequestHandler = (requestId: number, relPath: string): void => {
      this.onImageSuperResRequest(requestId, relPath);
    };
    this.proxy.enhancedImageConfirmHandler = (requestId: number): void => {
      this.onEnhancedImageConfirm(requestId);
    };
    this.proxy.enhancedImageCancelHandler = (requestId: number): void => {
      this.onEnhancedImageCancel(requestId);
    };
    this.proxy.ocrCopyHandler = (text: string): void => {
      this.onOcrCopy(text);
    };
    this.proxy.ocrInsertHandler = (text: string): void => {
      this.onOcrInsert(text);
    };
    this.proxy.pasteImageHandler = (mime: string, fileName: string, dataB64: string): void => {
      this.onPasteImage(mime, fileName, dataB64);
    };
    // v2.113：折叠开关由 PreviewBridge 持有内存态，Web 只上报序号
    this.proxy.headingFoldToggleHandler = (index: number): void => {
      this.bridge.handleHeadingFoldToggle(index);
    };
    this.proxy.readingCoverToggleHandler = (index: number): void => {
      this.bridge.handleReadingCoverToggle(index);
    };
    this.bridge.onEditableContentChange = (content: string): void => {
      this.onEditableContentChange(content);
    };
    this.bridge.onCompositionChange = (composing: boolean): void => {
      this.onCompositionChange(composing);
    };
    this.bridge.setEditable(this.editable);
    this.bridge.setPreviewZoomControlsVisible(this.zoomControlsVisible);
    // JS 桥收的是 base64（避免引号/换行转义），这里解开再交给父级回调
    this.proxy.readAssetHandler = (relB64: string): string => {
      try {
        const bytes = this.base64.decodeSync(relB64);
        const relPath = new util.TextDecoder().decodeToString(bytes);
        return this.onReadAsset(relPath);
      } catch (error) {
        // v2.20 20.5：不再吞错，错误码/描述进 hilog（不打请求内容，硬约束 16）。
        const err = error as BusinessError;
        hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG,
          'readAsset 参数解码失败 code=%{public}d message=%{public}s', err.code ?? -1, err.message ?? '');
        return '';
      }
    };
    this.bridge.setTheme(this.effectiveTheme());
  }

  onThemeChanged(): void {
    this.bridge.setTheme(this.effectiveTheme());
  }

  onThemeOverrideChanged(): void {
    this.bridge.setTheme(this.effectiveTheme());
  }

  onEditableChanged(): void {
    this.bridge.setEditable(this.editable);
  }

  onZoomControlsVisibleChanged(): void {
    this.bridge.setPreviewZoomControlsVisible(this.zoomControlsVisible);
  }

  private handleWikiLinkClick(targetB64: string): void {
    try {
      this.onWikiLinkClick(BridgeCodec.decode(targetB64));
    } catch (_error) {
      hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '双链目标解码失败');
    }
  }

  /** v2.11 211.5：chip 标签值解码；失败只记错误码，不落标签值（硬约束 16）。 */
  private handleNoteTagClick(tagB64: string): void {
    try {
      this.onNoteTagClick(BridgeCodec.decode(tagB64));
    } catch (_error) {
      hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG, '标签 chip 点击参数解码失败');
    }
  }

  private publishBlockAnchor(): void {
    this.bridge.onBlockAnchorChange(mapPreviewBlockAnchor(this.latestBlockAnchorPayload, this.webAreaVp));
  }

  private recordWebArea(area: Area): void {
    this.webAreaVp[0] = typeof area.globalPosition.x === 'number' ? area.globalPosition.x : 0;
    this.webAreaVp[1] = typeof area.globalPosition.y === 'number' ? area.globalPosition.y : 0;
    this.webAreaVp[2] = typeof area.width === 'number' ? area.width : 0;
    this.webAreaVp[3] = typeof area.height === 'number' ? area.height : 0;
    this.publishBlockAnchor();
  }

  private async finishPageInitialization(impl: PreviewImpl): Promise<void> {
    try {
      await impl.markReady();
      impl.watchWikiLinks();
      this.bridge.notifyReady();
      this.pageReady = true;
      this.loadFailed = false;
      this.onReady();
      hilog.info(PREVIEW_DOMAIN, PREVIEW_TAG, '预览页面就绪，桥接已建立');
    } catch (_error) {
      this.bridge.notifyUnavailable();
      this.loadFailed = true;
      this.onError('预览初始化失败；原因未确定');
    }
  }

  aboutToDisappear(): void {
    this.latestBlockAnchorPayload = '';
    this.publishBlockAnchor();
    this.bridge.setImageViewerOpen(false);
    this.componentActive = false;
    if (this.boundImpl !== undefined) {
      this.bridge.unbind(this.boundImpl);
      this.boundImpl = undefined;
    }
  }

  /**
   * 注册 __arkts 代理（幂等）。时机与 EditorWebView 相同（L-4 实证）：
   * onControllerAttached = 页面加载前注册，随页面一次注入，无需 refresh。
   */
  private registerProxy(): void {
    if (this.proxyRegistered) {
      return;
    }
    try {
      this.controller.registerJavaScriptProxy(this.proxy, '__arkts',
        ['readAsset', 'onImageViewerChange', 'onShareCaptureResult', 'onWikiLinkClick', 'onVaultLinkClick', 'onWorkspaceScroll',
          'onImmersiveChromeToggle', 'onPresentationState',
          'onEditableContentChange', 'onEditableContent', 'onCompositionChange', 'onLockedContentTap',
          'onLockedBlockSelection', 'onImageActionTap', 'onPreviewZoomChange', 'onCodeBlockEdit', 'onTableActionMessage',
          'onCodeBlockEditingChange',
          'onCopyCodeBlockContent', 'onCodeBlockCopyFailed', 'onSimpleFormatUnsupported', 'onSimpleTextFocusChange',
          'onNoteTagClick', 'requestImageOcr', 'requestImageSuperRes',
          'confirmSaveEnhancedImage', 'cancelEnhancedImage', 'copyOcrText', 'insertOcrText', 'onPasteImage',
          'onHeadingFoldToggle', 'onReadingCoverToggle']);
      this.proxyRegistered = true;
      hilog.info(PREVIEW_DOMAIN, PREVIEW_TAG, '__arkts 代理已注册（readAsset）');
    } catch (_error) {
      hilog.error(PREVIEW_DOMAIN, PREVIEW_TAG, '注册代理失败');
    }
  }

  build() {
    Column() {
      Web({ src: $rawfile('mdpreview/index.html'), controller: this.controller, renderMode: RenderMode.SYNC_RENDER })
        // v1.86 86.1：Web 默认 OverScrollMode.NEVER 无过滚动反馈（api_notes AJ1）。
        .overScrollMode(OverScrollMode.ALWAYS)
        // v1.46 46.8：简单模式段落宿主是 contenteditable，同样受键盘避让影响；
        // 与 EditorWebView 一致收敛到 UIContext 一级，避免 Web 默认 RESIZE_CONTENT 双重避让（api_notes L-21）。
        .keyboardAvoidMode(WebKeyboardAvoidMode.RETURN_TO_UICONTEXT)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          this.recordWebArea(newArea);
        })
        .onControllerAttached(() => {
          this.registerProxy();
        })
        .onPageEnd(() => {
          if (!this.componentActive) {
            return;
          }
          // 兜底：onControllerAttached 没跑成时补注册 + refresh（与 EditorWebView 同款）
          if (!this.proxyRegistered) {
            this.registerProxy();
            if (this.proxyRegistered) {
              this.controller.refresh();
            }
            return;
          }
          // 就绪：绑定 bridge、冲队列、下发主题。onPageEnd 时内联脚本已执行，
          // window.__mdpreview 必然存在（构建产物单文件内联，无外链资源）。
          const impl = new PreviewImpl(this.controller, (): void => {
            this.onError('预览更新失败；原因未确定');
          });
          this.boundImpl = impl;
          this.bridge.bind(impl);
          void this.finishPageInitialization(impl);
        })
        .onConsole((_event): boolean => {
          // Rendered note text can appear in Web console messages; do not forward it to hilog.
          return true;
        })
        .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
          const url: string = event.data.getRequestUrl();
          if (isExternalHttpUrl(url)) {
            openUrlExternally(getContext(this) as common.UIAbilityContext, url);
            return true;
          }
          return false;
        })
        .onErrorReceive((event) => {
          // v2.20 20.5：子资源加载失败（如笔记引用的图片缺失）不再当致命错误把整个
          // 预览面打掉——XT2 实测一张图片 404 就触发「预览 Web 失败」连带错误面。
          // 只有主文档加载失败才走失败面；错误码/描述进 hilog（不打 URL，可能含附件名）。
          if (!event.request.isMainFrame()) {
            hilog.warn(PREVIEW_DOMAIN, PREVIEW_TAG,
              '预览子资源加载失败 code=%{public}d info=%{public}s',
              event.error.getErrorCode(), event.error.getErrorInfo());
            return;
          }
          hilog.error(PREVIEW_DOMAIN, PREVIEW_TAG, '预览主文档加载失败 code=%{public}d info=%{public}s',
            event.error.getErrorCode(), event.error.getErrorInfo());
          this.loadFailed = true;
          this.bridge.notifyUnavailable();
          this.onError('预览加载失败；原因未确定');
        })
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_card'))
        .verticalScrollBarAccess(!this.hideScrollBar)
        .horizontalScrollBarAccess(!this.hideScrollBar)
        .id(this.componentId)

      if (!this.pageReady) {
        Column() {
          Text(this.loadFailed ? '预览加载失败；原因未确定，请重新打开笔记重试' : '正在加载预览…')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor($r('app.color.bg_card'))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
  }
}
