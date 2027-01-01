/**
 * 分享域子组件（v1.68 拆分，原 pages/Index.ets 分享族整体迁入，行为零变化）：
 * - 分享入口（笔记 / 文件夹 / 知识库）弹窗与各格式预览的编排；
 * - 长图 / PDF 隐藏捕获层（shareCapture*）与分段旧帧校验；
 * - 系统分享接收（v1.56 ShareIngest）保存确认层；
 * - 父组件（Index）经 onApiReady 持有 ShareFlowApi，原调用点转发到本组件。
 * 父级能力（布局宽度 / 编辑器桥 / 读库资产 / 库切换收尾等）以同名回调成员下行，
 * 迁入方法体保持与拆分前一致。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { webview } from '@kit.ArkWeb';
import fileUri from '@ohos.file.fileuri';
import { EditorBridge } from './EditorWebView';
import { PreviewBridge, PreviewCaptureResult, PreviewWebView } from './PreviewWebView';
import { ShareFormatOption, ShareNoteDialog, ShareScopeOption } from './ShareNoteDialog';
import { ShareImagePreviewDialog, ShareImagePreviewImage } from './ShareImagePreviewDialog';
import { ShareFilePreviewDialog } from './ShareFilePreviewDialog';
import { SharePdfPreviewDialog, SharePdfPreviewResult } from './SharePdfPreviewDialog';
import { ShareTextPreviewDialog } from './ShareTextPreviewDialog';
import { SaveShareDialog } from './SaveShareDialog';
import { FocusRequest } from '../common/FocusRequest';
import { isShareSheetLayout } from '../common/LayoutPredicate';
import { noteDisplayName } from '../common/NoteDisplayName';
import { shareFailureMessage } from '../model/UserErrorMessages';
import { ShareIngestDraft, ShareIngestPayload, ShareIngestService } from '../model/ShareIngestService';
import { SharePdfGenerated, SharePdfPreviewFlow, SharePdfPreviewRequest } from '../model/SharePdfPreviewFlow';
import { NoteShareService, PreparedNoteShare } from '../model/NoteShareService';
import { NoteImageShareGeometry, NoteImageShareService } from '../model/NoteImageShareService';
import { NoteImageShareEstimate } from '../model/NoteImageShareEstimate';
import { NotePdfEngineService } from '../model/NotePdfEngineService';
import { NoteTextSharePreview, NoteTextShareService } from '../model/NoteTextShareService';
import { NoteService } from '../model/NoteService';
import { PreparedArchiveShare, ShareArchiveService, ShareSnapshot } from '../model/ShareArchiveService';
import { ShareLinkScope, ShareLinkService } from '../model/ShareLinkService';
import { ShareImagePreferenceStore } from '../model/ShareImagePreferenceStore';
import { WikiLinkParser } from '../model/WikiLinkParser';
import { WikiLinkService } from '../model/WikiLinkService';
import { VaultEntry } from '../model/Vault';
import { VaultRegistry } from '../model/VaultRegistry';

const DOMAIN: number = 0x0000;
const TAG: string = 'ShareFlowPanel';

// 分享预览（PDF / 长图）性能诊断打点开关：诊断期 true，交付前改回 false。
// 打点位置、日志字段含义、判据与优化方案见 docs/engineering/分享预览渲染性能优化.md §3 / §4。
const SHARE_PERF_TRACE: boolean = true;

// v1.94：PDF 捕获层视口尺寸。
//
// ⚠️ 语义已变：官方引擎（ArkWeb createPdf）下**纸宽由 PdfConfiguration 决定**
// （A4 = 8.27in = 793.92 CSS px），Chromium 按纸宽重新布局整篇文档并分页。
// 捕获层尺寸只决定「屏幕渲染视口」，不影响 print 排版结果。
// 取 A4 比例的 700×991vp（沿用 v1.93 的取值）：与纸面比例一致，屏幕预览所见即纸面所得。
// 700vp × dpr3 = 2100 物理 px，远低于硬约束 12 的 7680px 上限。
// 依据见 docs/releases/历史版本归档.md#v194-需求文档 §3.2。
const PDF_TARGET_PAGE_WIDTH_VP: number = 700;
const PDF_TARGET_PAGE_HEIGHT_VP: number = Math.round(
  PDF_TARGET_PAGE_WIDTH_VP * NotePdfEngineService.A4_HEIGHT_PT / NotePdfEngineService.A4_WIDTH_PT);

/** 53.10：带旧帧校验的分段快照结果（快照本体 + 用于下一段比对的像素缓冲）。 */
interface ShareSegmentCapture {
  snapshot: image.PixelMap;
  buffer: ArrayBuffer;
  /** 性能诊断：本段旧帧重试次数，见 docs/engineering/分享预览渲染性能优化.md §3.1 */
  attempts: number;
}

/** 分享域对外 API（Index 经 onApiReady 回传持有；原 Index 内部直调入口全部经此转发）。 */
export interface ShareFlowApi {
  openShareNoteDialog: () => void;
  openSharePath: (relPath: string, isDir: boolean) => void;
  openShareVaultFromManager: (vaultId: string, focusId: string) => void;
  consumeIncomingShare: () => void;
}

@Component
export struct ShareFlowPanel {
  // ---- 父组件下行数据（Index 持真源） ----
  @Prop currentVaultId: string = '';
  @Prop topView: string = 'note';
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  // ---- 父能力回调（Index 持真源；与原 Index 方法同名，迁入方法体不变） ----
  onApiReady: (api: ShareFlowApi) => void = (_api: ShareFlowApi): void => {};
  activeFilePath: () => string = (): string => '';
  editorBridgeForPath: (path: string) => EditorBridge = (_path: string): EditorBridge => new EditorBridge();
  isSingleScreenLayout: () => boolean = (): boolean => false;
  activeSharePaneWidthVp: () => number = (): number => 0;
  shareLayoutWidthVp: (widthId: string, paneWidthVp: number) => number =
    (_widthId: string, paneWidthVp: number): number => paneWidthVp;
  readVaultAsset: (relPath: string) => string = (_relPath: string): string => '';
  saveShareNoteToVault: (vaultId: string, target: string) => Promise<boolean> =
    async (_vaultId: string, _target: string): Promise<boolean> => false;
  refreshVaultManagerShareSummaries: () => void = (): void => {};
  // ---- 对话框 controller（随迁，其 builder 闭包引用的状态一并同文件） ----
  private shareNoteCtl: CustomDialogController | null = null;
  private shareImagePreviewCtl: CustomDialogController | null = null;
  private shareFilePreviewCtl: CustomDialogController | null = null;
  private shareTextPreviewCtl: CustomDialogController | null = null;
  /** v1.56 56.3：接收系统分享的保存确认层 controller（每次拉起重建） */
  private saveShareCtl: CustomDialogController | null = null;
  /** 53.7：PDF 分页预览会话（状态与合成在 model/SharePdfPreviewFlow） */
  private sharePdfPreviewFlow: SharePdfPreviewFlow = new SharePdfPreviewFlow();
  /**
   * v1.96（96.4）：openShareDialog 预判的「文件」行标签（「ZIP 压缩包 / 原始笔记文件」，
   * 读取失败 fail-open 为合并标签）。存成员是因为 prepareShare 失败详情标题要复用同一
   * 预判，避免用户点了「ZIP 压缩包」后失败页还显示「Markdown / ZIP」。
   */
  private shareFileOptionLabel: string = 'Markdown / ZIP';
  /** 同一次分享内文本稿的删改（来源 = 库 + 路径 + 原 Markdown 快照；来源变化即作废）。 */
  private shareTextDraftActive: boolean = false;
  private shareTextDraftVaultId: string = '';
  private shareTextDraftNotePath: string = '';
  private shareTextDraftSourceMarkdown: string = '';
  private shareTextDraftContent: string = '';
  /** CustomDialogController 仅在 @Component struct 成员、struct 内赋值才有效（官方约束）；
   * 普通类里 new 出来的 open() 静默不显示——XT2 真机 PDF 分享无响应根因（2026-11-18）。 */
  private sharePdfPreviewCtl: CustomDialogController | null = null;
  private shareImagePreferenceStore: ShareImagePreferenceStore | null = null;
  /** v2.84：长图与 PDF 共用的水印状态（偏好真源在 ShareImagePreferenceStore）。 */
  private shareWatermarkEnabled: boolean = true;
  private shareWatermarkSignature: string = '';
  private shareCaptureBridge: PreviewBridge = new PreviewBridge();
  private readonly shareCaptureComponentId: string = 'note-image-share-capture';
  private shareCaptureReadyResolver: (() => void) | null = null;
  private shareCaptureReadyRejecter: ((error: Error) => void) | null = null;
  private shareCaptureReadyTimer: number = -1;
  private shareCaptureCancelled: boolean = false;
  /**
   * v1.94：捕获层 Web 的 controller 句柄。
   * ArkWeb 官方 PDF 引擎 `createPdf()` 是 controller 的实例方法，必须由持有
   * Web 组件的那一层调用——捕获层的 Web 在 PreviewWebView 内部，其 controller
   * 私有，父组件经 `onControllerReady` 回调取得（见 build() 里的捕获层挂载）。
   */
  private shareCaptureController: webview.WebviewController | null = null;
  private shareImagePreviewSessionId: string = '';
  private shareImagePreviewTitle: string = '';
  @State shareCaptureActive: boolean = false;
  @State shareCaptureTheme: string = 'light';
  @State shareCaptureWidthVp: number = 0;
  private shareCapturePaneWidthVp: number = 0;
  @State shareCaptureWidthId: string = 'phone';
  /** v1.53 PDF 模式：捕获层按 A4 比例 + 浅色主题渲染（53.3）。 */
  @State shareCapturePdfMode: boolean = false;
  /**
   * PDF 捕获层视口尺寸（v1.94）：A4 比例的 700×991vp。
   *
   * ⚠️ 官方引擎下这两个值**不再决定纸面排版**——纸宽由 PdfConfiguration 给出
   * （A4 = 8.27in = 793.92 CSS px），Chromium 按纸宽重新布局并分页。
   * 捕获层尺寸只影响屏幕渲染视口（内容流在此视口里排布，print 时被重排）。
   * 用 @State：改尺寸触发 build 重跑，PreviewWebView 才会真正 resize。
   * 依据见 docs/releases/历史版本归档.md#v194-需求文档 §3.2。
   */
  @State pdfPageWidthVp: number = PDF_TARGET_PAGE_WIDTH_VP;
  @State pdfPageHeightVp: number = PDF_TARGET_PAGE_HEIGHT_VP;
  @State shareImagePreviewImage: ShareImagePreviewImage = {
    uri: '', aspectRatio: 1, width: 0, height: 0, theme: 'light', scaled: false, widthId: 'phone'
  };

  aboutToAppear(): void {
    this.ensureShareImagePreferenceStore();
    this.shareCaptureTheme = (this.shareImagePreferenceStore as ShareImagePreferenceStore).loadTheme();
    this.shareCaptureWidthId = (this.shareImagePreferenceStore as ShareImagePreferenceStore).loadWidth();
    this.shareWatermarkEnabled =
      (this.shareImagePreferenceStore as ShareImagePreferenceStore).loadWatermarkEnabled();
    this.shareWatermarkSignature =
      (this.shareImagePreferenceStore as ShareImagePreferenceStore).loadWatermarkSignature();
    // v1.56 56.4：冷启动分享——EntryAbility 的载荷可能早于页面挂载就已写进 AppStorage
    //（@Watch 不触发），这里兜底消费一次（原 Index aboutToAppear 的兜底随拆分迁入；
    // 子组件挂载先于任何用户交互，语义不变）。
    const raw: string = AppStorage.get<string>(ShareIngestService.STORAGE_KEY) ?? '';
    if (raw.length > 0) {
      setTimeout((): void => {
        this.consumeIncomingShare();
      }, 0);
    }
    const api: ShareFlowApi = {
      openShareNoteDialog: (): void => {
        this.openShareNoteDialog();
      },
      openSharePath: (relPath: string, isDir: boolean): void => {
        this.openSharePath(relPath, isDir);
      },
      openShareVaultFromManager: (vaultId: string, focusId: string): void => {
        this.openShareVaultFromManager(vaultId, focusId);
      },
      consumeIncomingShare: (): void => {
        this.consumeIncomingShare();
      }
    };
    this.onApiReady(api);
  }

  private ensureShareImagePreferenceStore(): void {
    if (this.shareImagePreferenceStore === null) {
      this.shareImagePreferenceStore = new ShareImagePreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  private openShareNoteDialog(): void {
    const path: string = this.activeFilePath();
    if (this.topView !== 'note' || path.length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    this.clearShareTextDraft();
    this.openShareDialog('note', path, this.currentVaultId);
  }

  private openSharePath(relPath: string, isDir: boolean): void {
    if (this.topView !== 'note' || !isDir) {
      return;
    }
    this.clearShareTextDraft();
    this.openShareDialog('folder', relPath, this.currentVaultId);
  }

  private openShareVaultFromManager(vaultId: string, focusId: string): void {
    const registry: VaultRegistry = VaultRegistry.get();
    let noteCount: number = 0;
    try {
      noteCount = ShareArchiveService.countScope(registry, vaultId, '').noteCount;
    } catch (error) {
      promptAction.showToast({ message: '无法读取该知识库，暂时无法分享' });
      return;
    }
    if (noteCount === 0) {
      this.refreshVaultManagerShareSummaries();
      promptAction.showToast({ message: '这个库还没有笔记' });
      return;
    }
    this.clearShareTextDraft();
    this.openShareDialog('vault', '', vaultId, noteCount, focusId);
  }

  private clearShareTextDraft(): void {
    this.shareTextDraftActive = false;
    this.shareTextDraftVaultId = '';
    this.shareTextDraftNotePath = '';
    this.shareTextDraftSourceMarkdown = '';
    this.shareTextDraftContent = '';
  }

  private rememberShareTextDraft(vaultId: string, notePath: string, sourceMarkdown: string,
    content: string): void {
    this.shareTextDraftActive = true;
    this.shareTextDraftVaultId = vaultId;
    this.shareTextDraftNotePath = notePath;
    this.shareTextDraftSourceMarkdown = sourceMarkdown;
    this.shareTextDraftContent = content;
  }

  private shareTextDraftForSource(vaultId: string, notePath: string, sourceMarkdown: string): string | null {
    if (!this.shareTextDraftActive || this.shareTextDraftVaultId !== vaultId ||
      this.shareTextDraftNotePath !== notePath || this.shareTextDraftSourceMarkdown !== sourceMarkdown) {
      return null;
    }
    return this.shareTextDraftContent;
  }

  private sharePathForScope(targetScope: ShareLinkScope, entryScope: ShareLinkScope, entryPath: string,
    notePath: string): string {
    if (targetScope === 'vault') {
      return '';
    }
    if (targetScope === 'note') {
      return notePath;
    }
    return entryScope === 'folder' ? entryPath : NoteShareService.parentOf(notePath);
  }

  private openShareImageSettings(vaultId: string, notePath: string, itemName: string): void {
    const paneWidthVp: number = this.activeSharePaneWidthVp();
    this.shareCapturePaneWidthVp = paneWidthVp;
    this.shareCaptureWidthVp = this.shareLayoutWidthVp(this.shareCaptureWidthId, paneWidthVp);
    this.cleanupShareImagePreview();
    this.openShareImagePreview(itemName, {
      uri: '', aspectRatio: 1, width: 0, height: 0,
      theme: this.shareCaptureTheme, scaled: false, widthId: this.shareCaptureWidthId
    }, notePath, vaultId, '', paneWidthVp);
  }

  /**
   * 分享 / 导出取笔记正文（v1.53 53.6 修复）：编辑器桥就绪时走桥（含编辑器内未保存改动）；
   * 未就绪（隐藏的源码编辑器 Web 未加载或加载失败——预览显示与简单模式编辑不受影响）时
   * 直接读库文件兜底：编辑器未就绪就不存在「编辑器内未保存改动」，简单模式的预览编辑
   * 直接落盘，磁盘文件即权威内容。不再因「编辑器尚未就绪」阻断分享。
   */
  private async noteMarkdownForShare(vaultId: string, path: string): Promise<string> {
    const bridge: EditorBridge = this.editorBridgeForPath(path);
    if (bridge.ready) {
      return await bridge.getContent();
    }
    const text: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, path);
    if (text === null) {
      throw new Error('未能读取笔记内容，暂时无法分享');
    }
    return text;
  }

  /**
   * 分享捕获（长图 / PDF）与预览同源渲染双链（bug 修复 2026-11-18）：预览在渲染前经
   * WikiLinkParser 展开双链，捕获层此前直接喂原始 Markdown，[[双链]] 非标准语法被
   * marked 原样输出，导致长图 / PDF 里看到链接原文而非预览样式。此处按 pushPreview
   * 同规则先展开，保证「看到什么就是什么」。
   */
  private renderForShareCapture(registry: VaultRegistry, vaultId: string, notePath: string,
    markdown: string): string {
    return WikiLinkParser.renderForPreview(markdown, notePath, WikiLinkService.files(registry, vaultId));
  }

  private async prepareShare(scope: ShareLinkScope, path: string, format: string, itemName: string,
    vault: VaultEntry, vaultNoteCount: number = -1, focusReturnId: string = ''): Promise<void> {
    const registry: VaultRegistry = VaultRegistry.get();
    try {
      if (format === 'link') {
        const link: ShareLinkScope = scope;
        const targetPath: string = path;
        const result = ShareLinkService.build(vault, link, targetPath);
        await this.shareLink(result.url, itemName, registry);
        return;
      }
      if (format === 'image' && scope === 'note') {
        this.openShareImageSettings(vault.id, path, itemName);
        return;
      }
      if (format === 'pdf' && scope === 'note') {
        await this.prepareNotePdfShare(vault.id, path, itemName);
        return;
      }
      if (format === 'text' && scope === 'note') {
        const markdown: string = await this.noteMarkdownForShare(vault.id, path);
        const preview: NoteTextSharePreview = NoteTextShareService.createPreview(path, markdown);
        const draft: string | null = this.shareTextDraftForSource(vault.id, path, markdown);
        this.openShareTextPreview(preview, path, '', async (): Promise<void> => {}, vault.id, markdown, draft);
        return;
      }
      if (scope === 'note') {
        const markdown: string = await this.noteMarkdownForShare(vault.id, path);
        const prepared: PreparedNoteShare = await NoteShareService.prepareNote(registry, vault.id,
          path, markdown);
        this.openShareFilePreview(prepared.filePath, prepared.fileName, prepared.format, prepared.entries,
          itemName, 1, prepared.imageCount, scope, path, registry, '', async (): Promise<void> => {},
          vault.id, vaultNoteCount, focusReturnId);
        return;
      }
      let snapshot: ShareSnapshot | null = null;
      const activePath: string = this.activeFilePath();
      const activeBridge: EditorBridge = this.editorBridgeForPath(activePath);
      if (vault.id === this.currentVaultId && activeBridge.ready && activePath.length > 0 &&
        (scope === 'vault' || activePath.startsWith(path + '/') || activePath === path)) {
        snapshot = { path: activePath, markdown: await activeBridge.getContent() };
      }
      const prepared: PreparedArchiveShare = await ShareArchiveService.prepareZip(registry, vault.id,
        path, snapshot);
      this.openShareFilePreview(prepared.filePath, prepared.fileName, 'ZIP', prepared.entries,
        itemName, prepared.noteCount, prepared.imageCount, scope, path, registry,
        '', async (): Promise<void> => {}, vault.id, vaultNoteCount, focusReturnId);
    } catch (error) {
      if (this.shareCaptureCancelled) {
        return;
      }
      if (scope === 'note' && format === 'text') {
        this.openShareTextPreview(NoteTextShareService.createPreview(path, ''), path,
          shareFailureMessage(error, 'text_prepare'),
          (): Promise<void> => {
            return this.prepareShare(scope, path, format, itemName, vault, vaultNoteCount, focusReturnId);
          });
        return;
      }
      if (format === 'pdf' && scope === 'note') {
        this.openShareFilePreview('', this.pdfFileNameOf(itemName), 'PDF', [],
          itemName, 0, 0, scope, path, registry,
          shareFailureMessage(error, 'file_prepare'),
          (): Promise<void> => {
            return this.prepareShare(scope, path, format, itemName, vault, vaultNoteCount, focusReturnId);
          }, vault.id, vaultNoteCount, focusReturnId,
          uniformTypeDescriptor.UniformDataType.PDF);
        return;
      }
      if (format !== 'link') {
        const detailFormat: string = format === 'file' ? this.shareFileOptionLabel : 'ZIP';
        this.openShareFilePreview('', itemName, detailFormat, [], itemName, 0, 0, scope, path, registry,
          shareFailureMessage(error, 'file_prepare'),
          (): Promise<void> => {
            return this.prepareShare(scope, path, format, itemName, vault, vaultNoteCount, focusReturnId);
          }, vault.id, vaultNoteCount, focusReturnId);
        return;
      }
      const err = error as BusinessError;
      const linkFailureReason: string = err.message ?? '';
      void this.getUIContext().getPromptAction().showDialog({
        title: '分享失败',
        message: linkFailureReason.length > 0 ? linkFailureReason
          : '分享链接准备失败；请重试，或返回后选择其他分享方式。',
        buttons: [{ text: '知道了', color: $r('app.color.text_primary') }]
      });
    }
  }

  private async shareFile(filePath: string, title: string, utd: string, registry: VaultRegistry): Promise<void> {
    // 2026-11-15 冷启动优化：systemShare 走 SystemShareDevice 动态 import，点分享才加载。
    const deviceModule: ESObject = await import('../model/SystemShareDevice');
    const showSheet: (filePath: string, title: string, utd: string,
      context: common.UIAbilityContext) => Promise<void> = deviceModule.showFileShareSheet;
    await showSheet(filePath, title, utd, registry.abilityContext());
  }

  private openShareFilePreview(filePath: string, fileName: string, format: string, entries: string[],
    itemName: string, noteCount: number, imageCount: number, scope: ShareLinkScope, path: string,
    registry: VaultRegistry, initialError: string = '',
    onRetryPreparation: () => Promise<void> = async (): Promise<void> => {},
    targetVaultId: string = this.currentVaultId, vaultNoteCount: number = -1,
    focusReturnId: string = '', utd: string = uniformTypeDescriptor.UniformDataType.FILE): void {
    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    this.shareFilePreviewCtl?.close();
    this.shareFilePreviewCtl = new CustomDialogController({
      builder: ShareFilePreviewDialog({
        fileName: fileName,
        format: format,
        itemName: itemName,
        noteCount: noteCount,
        imageCount: imageCount,
        entries: entries,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        singleScreen: shareSheet,
        initialError: initialError,
        canShare: filePath.length > 0,
        onBack: (): void => {
          this.openShareDialog(scope, path, targetVaultId, vaultNoteCount, focusReturnId);
        },
        onRetryPreparation: onRetryPreparation,
        onConfirm: (): Promise<void> => {
          return this.shareFile(filePath, fileName, utd, registry);
        }
      }),
      alignment: shareSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.shareFilePreviewCtl.open();
  }

  private async shareLink(url: string, title: string, registry: VaultRegistry): Promise<void> {
    // 2026-11-15 冷启动优化：systemShare 走 SystemShareDevice 动态 import，点分享才加载。
    const deviceModule: ESObject = await import('../model/SystemShareDevice');
    const showSheet: (url: string, title: string,
      context: common.UIAbilityContext) => Promise<void> = deviceModule.showLinkShareSheet;
    await showSheet(url, title, registry.abilityContext());
  }

  private openShareTextPreview(preview: NoteTextSharePreview, notePath: string, initialError: string = '',
    onRetryPreparation: () => Promise<void> = async (): Promise<void> => {},
    vaultId: string = this.currentVaultId, sourceMarkdown: string | null = null,
    draftContent: string | null = null): void {
    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    this.shareTextPreviewCtl?.close();
    this.shareTextPreviewCtl = new CustomDialogController({
      builder: ShareTextPreviewDialog({
        itemName: preview.title,
        initialContent: draftContent !== null ? draftContent : preview.content,
        limitations: preview.limitations,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        singleScreen: shareSheet,
        initialError: initialError,
        onRetryPreparation: onRetryPreparation,
        onBack: (draft: string): void => {
          if (sourceMarkdown !== null) {
            this.rememberShareTextDraft(vaultId, notePath, sourceMarkdown, draft);
          }
          this.openShareDialog('note', notePath);
        },
        onConfirm: (content: string): Promise<void> => { return this.shareTextContent(preview.title, content); }
      }),
      alignment: shareSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.shareTextPreviewCtl.open();
  }

  private async shareTextContent(title: string, content: string): Promise<void> {
    const registry: VaultRegistry = VaultRegistry.get();
    if (!NoteTextShareService.isWithinShareLimit(title, content)) {
      throw new Error('文本超过系统分享 200 KB 限制，请删减内容后重试或改用 Markdown / ZIP。');
    }
    // 2026-11-15 冷启动优化：超限校验先行（不加载模块即拒绝）；systemShare 走
    // SystemShareDevice 动态 import，点分享才加载。
    const deviceModule: ESObject = await import('../model/SystemShareDevice');
    const showSheet: (content: string, title: string,
      context: common.UIAbilityContext) => Promise<void> = deviceModule.showTextShareSheet;
    await showSheet(content, title, registry.abilityContext());
  }

  /**
   * v1.56 56.4：消费分享载荷。读 → **立刻清键**（防 @Watch 与消费双触发、防同键
   * 重复弹层）→ 校验 → 错误载荷 toast、有效载荷弹保存确认层。
   * JSON.parse 结果先 cast 到具名模型再校验（ShareIngestService.isValidPayload），
   * 脏数据一律按「无法读取分享内容」兜住，不崩、不弹层。
   */
  private consumeIncomingShare(): void {
    const raw: string = AppStorage.get<string>(ShareIngestService.STORAGE_KEY) ?? '';
    AppStorage.setOrCreate(ShareIngestService.STORAGE_KEY, '');
    if (raw.length === 0) {
      return;
    }
    let payload: ShareIngestPayload;
    try {
      payload = JSON.parse(raw) as ShareIngestPayload;
    } catch (error) {
      promptAction.showToast({ message: '无法读取分享内容' });
      return;
    }
    if (!ShareIngestService.isValidPayload(payload)) {
      promptAction.showToast({ message: '无法读取分享内容' });
      return;
    }
    if (payload.message.length > 0) {
      promptAction.showToast({ message: payload.message });
      return;
    }
    this.openSaveShareDialog(payload);
  }

  /** v1.56 56.3：拉起保存确认层（默认草稿按 56.3 标题链 / 正文模板算好再传入）。 */
  private openSaveShareDialog(payload: ShareIngestPayload): void {
    const registry: VaultRegistry = VaultRegistry.get();
    const vaults: VaultEntry[] = registry.list();
    if (vaults.length === 0) {
      promptAction.showToast({ message: '还没有可写入的笔记本，无法保存分享内容' });
      return;
    }
    const draft: ShareIngestDraft = ShareIngestService.buildDraft(payload, Date.now());
    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    this.saveShareCtl?.close();
    this.saveShareCtl = new CustomDialogController({
      builder: SaveShareDialog({
        initialTitle: draft.title,
        initialContent: draft.content,
        vaults: vaults,
        defaultVaultId: this.currentVaultId.length > 0 ? this.currentVaultId : vaults[0].id,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        singleScreen: shareSheet,
        onCancel: (): void => {
        },
        onConfirm: (vaultId: string, rawName: string, content: string): Promise<void> => {
          return this.saveSharedNote(vaultId, rawName, content);
        }
      }),
      alignment: shareSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.saveShareCtl.open();
  }

  /**
   * v1.56 56.4：落盘与打开。
   * - 保存位置固定目标库根（首期不做文件夹选择）：normalizeRelPath 后含 `/` 即拒绝；
   * - 唯一命名去重走 NoteService.previewCreatePath + createNoteWithContent
   *   （AtomicFile 原子写、CREATE_CONFLICT 不覆盖现有文件，硬约束 10/15 语义）；
   * - 跨库保存先 switchVault；切换未完成只 toast，不盲目打开（避免把笔记开进错库）；
   * - 成功：打开 + revealPath + 刷新树 + toast「已保存到〈库〉/〈文件名〉」。
   * 2026-11-14 拆分：switchVault / 打开 / revealPath / 刷新树 / 收抽屉属父级工作区
   * 操作，收进 saveShareNoteToVault 回调（父持真源；@Prop 传播异步，切换成败不能
   * 在子组件读 currentVaultId 判定），回调返回 false = 库切换未完成。
   */
  private async saveSharedNote(vaultId: string, rawName: string, content: string): Promise<void> {
    const registry: VaultRegistry = VaultRegistry.get();
    const rel: string = NoteService.normalizeRelPath(rawName);
    if (rel.indexOf('/') >= 0) {
      throw new Error('保存位置固定在库根，标题不能包含 /');
    }
    const target: string = NoteService.previewCreatePath(registry, vaultId, rel);
    await NoteService.createNoteWithContent(registry, vaultId, target, content);
    const opened: boolean = await this.saveShareNoteToVault(vaultId, target);
    if (!opened) {
      promptAction.showToast({ message: '已保存到 ' + vaultId + '/' + target + '，但切换知识库未完成' });
      return;
    }
    promptAction.showToast({ message: '已保存到 ' + vaultId + '/' + target });
  }

  private waitForShareCaptureReady(): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
      this.shareCaptureReadyResolver = resolve;
      this.shareCaptureReadyRejecter = reject;
      this.shareCaptureReadyTimer = setTimeout((): void => {
        this.rejectShareCaptureReady(new Error('分享预览加载超时，请重试'));
      }, 10000);
    });
  }

  private resolveShareCaptureReady(): void {
    if (this.shareCaptureReadyResolver === null) {
      return;
    }
    clearTimeout(this.shareCaptureReadyTimer);
    this.shareCaptureReadyTimer = -1;
    const resolve: () => void = this.shareCaptureReadyResolver;
    this.shareCaptureReadyResolver = null;
    this.shareCaptureReadyRejecter = null;
    resolve();
  }

  private rejectShareCaptureReady(error: Error): void {
    if (this.shareCaptureReadyRejecter === null) {
      return;
    }
    clearTimeout(this.shareCaptureReadyTimer);
    this.shareCaptureReadyTimer = -1;
    const reject: (error: Error) => void = this.shareCaptureReadyRejecter;
    this.shareCaptureReadyResolver = null;
    this.shareCaptureReadyRejecter = null;
    reject(error);
  }

  private cancelShareImageCapture(): void {
    this.shareCaptureCancelled = true;
    this.shareCaptureActive = false;
    this.shareCaptureBridge.cancelShareCaptureRequests('分享图片生成已取消');
    this.rejectShareCaptureReady(new Error('分享图片生成已取消'));
  }

  /**
   * 分享预览分段耗时打点（诊断期）。只记段号 / 耗时数字，禁止记笔记内容；
   * SHARE_PERF_TRACE=false 时零开销。判据与优化方案见 docs/engineering/分享预览渲染性能优化.md §3 / §4。
   */
  private traceShareSegment(stage: string, total: number, seg: number,
    waitMs: number, snapMs: number, tailMs: number, retries: number): void {
    if (!SHARE_PERF_TRACE) {
      return;
    }
    hilog.info(DOMAIN, 'ShareDbg',
      '%{public}s seg=%{public}d/%{public}d waitMs=%{public}d snapMs=%{public}d tailMs=%{public}d retries=%{public}d',
      stage, seg, total, waitMs, snapMs, tailMs, retries);
  }

  /**
   * 53.10：读取分段快照的像素缓冲，用于旧帧检测。
   * XT2 实测：滚动后 DOM 状态正确（scrollTop 回读一致），但组件快照可能取到
   * 滚动前的旧合成表面（「一页渲染两页且重复」）。两段快照像素完全相同即旧帧。
   */
  private async readSegmentBuffer(snapshot: image.PixelMap): Promise<ArrayBuffer> {
    const info: image.ImageInfo = await snapshot.getImageInfo();
    const buffer: ArrayBuffer = new ArrayBuffer(info.size.width * info.size.height * 4);
    await snapshot.readPixelsToBuffer(buffer);
    return buffer;
  }

  /** 逐字节比较两个分段缓冲；首处差异立即判定不同（连续分段正常应在头部附近即分叉）。 */
  private segmentBuffersIdentical(a: ArrayBuffer, b: ArrayBuffer): boolean {
    if (a.byteLength !== b.byteLength) {
      return false;
    }
    const av: Uint8Array = new Uint8Array(a);
    const bv: Uint8Array = new Uint8Array(b);
    for (let i: number = 0; i < av.length; i++) {
      if (av[i] !== bv[i]) {
        return false;
      }
    }
    return true;
  }

  /**
   * 53.10：带旧帧校验的分段快照。与上一分段像素完全相同 → 判定合成器未出新帧，
   * 等待 180ms 重拍（最多 4 次）；重试耗尽报错，绝不输出重复内容。
   * Markdown 连续空白会折叠、分页贪心装填，两段合法快照像素完全相同几乎不可能；
   * 若出现该极端场景将以明确报错替代静默输出重复图。
   */
  private async captureSegmentVerified(prevBuffer: ArrayBuffer | null,
    snapshotScale: number): Promise<ShareSegmentCapture> {
    const maxAttempts: number = 4;
    let attempt: number = 0;
    while (true) {
      const snapshot: image.PixelMap = await this.getUIContext().getComponentSnapshot()
        .get(this.shareCaptureComponentId, { waitUntilRenderFinished: true, scale: snapshotScale });
      const buffer: ArrayBuffer = await this.readSegmentBuffer(snapshot);
      if (prevBuffer === null || !this.segmentBuffersIdentical(buffer, prevBuffer)) {
        return { snapshot: snapshot, buffer: buffer, attempts: attempt };
      }
      await snapshot.release();
      attempt++;
      // 临时调试 53.10：旧帧重试记录（定位 XT2「两页重复」后移除）
      hilog.info(0x0000, 'ShareDbg', 'stale segment retry attempt=%{public}d', attempt);
      if (attempt >= maxAttempts) {
        throw new Error('分享预览渲染未更新，请重试');
      }
      await new Promise<void>((resolve: () => void): void => {
        setTimeout((): void => {
          resolve();
        }, 180);
      });
    }
  }

  private async prepareNoteImageShare(vaultId: string, notePath: string,
    itemName: string): Promise<ShareImagePreviewImage> {
    const registry: VaultRegistry = VaultRegistry.get();
    this.shareCaptureCancelled = false;
    this.shareCapturePdfMode = false;
    let sessionId: string = '';
    let longImage: image.PixelMap | null = null;
    const bridge: PreviewBridge = new PreviewBridge();
    this.shareCaptureBridge = bridge;
    try {
      const markdown: string = await this.noteMarkdownForShare(vaultId, notePath);
      if (this.shareCaptureCancelled) {
        throw new Error('分享图片生成已取消');
      }
      bridge.setNoteDir(NoteShareService.parentOf(notePath));
      bridge.setContent(this.renderForShareCapture(registry, vaultId, notePath, markdown));
      this.shareCaptureActive = true;
      const ready: Promise<void> = this.waitForShareCaptureReady();
      await ready;
      await bridge.requestShareCaptureMetrics();
      const initial: PreviewCaptureResult = await bridge.appendShareWatermark(
        this.shareWatermarkEnabled, this.shareWatermarkSignature);
      const captureTops: number[] = NoteImageShareService.pageTops(initial.scrollHeight, initial.viewportHeight);
      const prepared: PreviewCaptureResult = await bridge.prepareShareCapturePages(captureTops.length);
      // 临时调试：53.8 长图分页度量诊断（定位「长图分段尺寸不足」真因后移除）
      hilog.info(0x0000, 'ShareDbg', 'initial sh=%{public}d vh=%{public}d vw=%{public}d st=%{public}d n=%{public}d',
        initial.scrollHeight, initial.viewportHeight, initial.viewportWidth, initial.scrollTop, captureTops.length);
      hilog.info(0x0000, 'ShareDbg', 'initialDbg %{public}s', initial.debug ?? '');
      hilog.info(0x0000, 'ShareDbg', 'prepared sh=%{public}d vh=%{public}d vw=%{public}d st=%{public}d',
        prepared.scrollHeight, prepared.viewportHeight, prepared.viewportWidth, prepared.scrollTop);
      hilog.info(0x0000, 'ShareDbg', 'preparedDbg %{public}s', prepared.debug ?? '');
      if (prepared.viewportHeight <= 0 || prepared.viewportWidth <= 0 ||
        prepared.scrollHeight < captureTops.length * prepared.viewportHeight) {
        throw new Error('长图分段尺寸不足，无法覆盖全文');
      }
      sessionId = NoteImageShareService.createSession(registry);
      let geometry: NoteImageShareGeometry | null = null;
      let captureWidth: number = 0;
      let captureHeight: number = 0;
      let prevSegmentBuffer: ArrayBuffer | null = null;
      for (let i = 0; i < captureTops.length; i++) {
        if (this.shareCaptureCancelled) {
          throw new Error('分享图片生成已取消');
        }
        // 性能诊断：wait/snap/tail 三段耗时切分，见 docs/engineering/分享预览渲染性能优化.md §3.1
        const traceT0: number = Date.now();
        const positioned: PreviewCaptureResult = await bridge.setShareCaptureScrollTop(captureTops[i]);
        const traceT1: number = Date.now();
        if (Math.abs(positioned.scrollTop - captureTops[i]) > 1) {
          throw new Error('分享预览无法定位到第 ' + (i + 1).toString() + ' 个渲染分段');
        }
        if (Math.abs(positioned.viewportWidth - initial.viewportWidth) > 1 ||
          Math.abs(positioned.viewportHeight - initial.viewportHeight) > 1) {
          throw new Error('分享预览尺寸发生变化，请重新生成长图');
        }
        // 53.10：旧帧校验快照——与上一分段完全相同即重拍，杜绝「两页重复」
        // 长图固定 1.0：longImageGeometry 依赖原始截图尺寸推算 96MiB 预算，不可降 scale。
        const captured: ShareSegmentCapture = await this.captureSegmentVerified(prevSegmentBuffer, 1.0);
        const traceT2: number = Date.now();
        const segment = captured.snapshot;
        prevSegmentBuffer = captured.buffer;
        try {
          const imageInfo = await segment.getImageInfo();
          let segmentGeometry: NoteImageShareGeometry;
          if (geometry === null) {
            captureWidth = imageInfo.size.width;
            captureHeight = imageInfo.size.height;
            segmentGeometry = NoteImageShareService.longImageGeometry(imageInfo.size.width, imageInfo.size.height,
              initial.scrollHeight, initial.viewportHeight);
            geometry = segmentGeometry;
            longImage = NoteImageShareService.createLongImage(segmentGeometry);
          } else if (imageInfo.size.width !== captureWidth || imageInfo.size.height !== captureHeight) {
            throw new Error('长图渲染期间视口尺寸发生变化，请重新生成');
          } else {
            segmentGeometry = geometry;
          }
          const segmentEnd: number = Math.min(initial.scrollHeight, captureTops[i] + initial.viewportHeight);
          const destinationTop: number = Math.round(captureTops[i] * segmentGeometry.pixelsPerVp * segmentGeometry.scale);
          const destinationBottom: number = i === captureTops.length - 1 ? segmentGeometry.height :
            Math.round(segmentEnd * segmentGeometry.pixelsPerVp * segmentGeometry.scale);
          const destinationHeight: number = destinationBottom - destinationTop;
          const remainingHeight: number = segmentEnd - captureTops[i];
          const cropHeight: number = Math.max(1, Math.min(imageInfo.size.height,
            Math.round(imageInfo.size.height * remainingHeight / initial.viewportHeight)));
          if (cropHeight < imageInfo.size.height) {
            await segment.crop({ x: 0, y: 0, size: { width: imageInfo.size.width, height: cropHeight } });
          }
          if (longImage === null || destinationHeight <= 0) {
            throw new Error('长图分段输出尺寸无效');
          }
          await NoteImageShareService.appendSegment(segment, longImage, destinationTop,
            segmentGeometry.width, destinationHeight);
        } finally {
          await segment.release();
        }
        const traceT3: number = Date.now();
        this.traceShareSegment('long', captureTops.length, i,
          traceT1 - traceT0, traceT2 - traceT1, traceT3 - traceT2, captured.attempts);
      }
      if (this.shareCaptureCancelled) {
        throw new Error('分享图片生成已取消');
      }
      if (geometry === null || longImage === null) {
        throw new Error('没有生成可分享的长图');
      }
      const filePath: string = NoteImageShareService.imagePath(registry, sessionId);
      const completedImage: image.PixelMap = longImage;
      longImage = null;
      await NoteImageShareService.writeJpeg(filePath, completedImage);
      if (this.shareCaptureCancelled) {
        throw new Error('分享图片生成已取消');
      }
      this.shareCaptureActive = false;
      this.shareImagePreviewSessionId = sessionId;
      this.shareImagePreviewTitle = itemName;
      this.shareImagePreviewImage = {
        uri: fileUri.getUriFromPath(filePath),
        aspectRatio: geometry.width / geometry.height,
        width: geometry.width,
        height: geometry.height,
        theme: this.shareCaptureTheme,
        scaled: geometry.scale < 1,
        widthId: this.shareCaptureWidthId
      };
      return this.shareImagePreviewImage;
    } catch (error) {
      this.shareCaptureActive = false;
      bridge.cancelShareCaptureRequests('分享图片生成已结束');
      if (sessionId.length > 0) {
        try {
          NoteShareService.removeTree(registry, sessionId);
        } catch (cleanupError) {
          // The cache directory is private to this failed preparation and expires after 24 hours.
        }
      }
      const err = error as Error;
      throw new Error(err.message);
    } finally {
      if (longImage !== null) {
        await longImage.release();
      }
      if (this.shareCaptureReadyTimer >= 0) {
        clearTimeout(this.shareCaptureReadyTimer);
        this.shareCaptureReadyTimer = -1;
      }
      this.shareCaptureReadyResolver = null;
      this.shareCaptureReadyRejecter = null;
    }
  }

  /**
   * PDF 捕获页尺寸（v1.93 93.2，见字段注释）：挂捕获层前应用目标尺寸；
   * 降级时改尺寸触发 build 重跑，PreviewWebView 才会真正 resize。
   */
  private applyPdfPageSize(widthVp: number, heightVp: number): void {
    this.pdfPageWidthVp = widthVp;
    this.pdfPageHeightVp = heightVp;
  }

  /**
   * v1.53 导出 PDF（需求 53.3）：复用隐藏捕获层按 A4 比例逐页渲染截图，
   * 逐页 JPEG 经 PDF Kit 合成 note.pdf 后走文件预览分享（utd 精确类型 com.adobe.pdf）。
   * 失败清理会话目录不留半成品；取消语义与长图一致。
   */
  /**
   * v1.94：PDF 导出走 **ArkWeb 官方引擎**（`WebviewController.createPdf`）。
   *
   * 与旧版（v1.53~v1.93）的根本差异：
   * - 旧：web 侧自研块级贪心分页 → 端侧逐页滚动截图成 JPEG → PDF Kit 把 JPEG 贴进
   *   A4 页。产物是**位图 PDF**（文字不可选中），页尾留白 2.3%~18.1% 随机分布。
   * - 新：一次 `createPdf` 交由 Chromium print 管线按 A4 纸宽（8.27in = 793.92 CSS px）
   *   **重新布局整篇并分页**，原生支持行级断页 / orphans / widows / break-inside。
   *   产物是**矢量 PDF**（文字可选中可搜索、放大清晰）。
   *
   * 选型依据：print 适配器（`createWebPrintDocumentAdapter` + `print.print`）会拉起
   * 系统打印 UI、产物不在应用沙箱（分享链路拿不到）、且需 ohos.permission.PRINT；
   * `createPdf` 直接返回字节流进沙箱，天然适配「生成 → 预览 → 分享」。
   * 见 docs/releases/历史版本归档.md#v194-需求文档 §3.1。
   *
   * 长图路径不受影响（print 管线只产出分页 PDF，无长图输出形态——见 §1.3）。
   */
  private async prepareNotePdfShare(vaultId: string, notePath: string,
    itemName: string): Promise<void> {
    const generated: SharePdfGenerated = await this.generateNotePdf(vaultId, notePath, itemName,
      this.shareWatermarkEnabled, this.shareWatermarkSignature);
    const sessionId: string = generated.sessionId;
    const previewImages: string[] = generated.previewImages;
    const pdfPath: string = generated.pdfPath;
    this.openSharePdfPreview(itemName, notePath, sessionId, previewImages, pdfPath, vaultId);
  }

  /** v2.84：按给定水印状态生成 PDF 预览（会话、缩略图、产物路径），失败清理自身临时目录。 */
  private async generateNotePdf(vaultId: string, notePath: string, itemName: string,
    watermarkEnabled: boolean, watermarkSignature: string): Promise<SharePdfGenerated> {
    const registry: VaultRegistry = VaultRegistry.get();
    if (!NotePdfEngineService.isSupported()) {
      throw new Error('此设备不支持 PDF 导出');
    }
    this.shareCaptureCancelled = false;
    let sessionId: string = '';
    const bridge: PreviewBridge = new PreviewBridge();
    this.shareCaptureBridge = bridge;
    try {
      const markdown: string = await this.noteMarkdownForShare(vaultId, notePath);
      if (this.shareCaptureCancelled) {
        throw new Error('分享图片生成已取消');
      }
      bridge.setNoteDir(NoteShareService.parentOf(notePath));
      bridge.setContent(this.renderForShareCapture(registry, vaultId, notePath, markdown));
      this.applyPdfPageSize(PDF_TARGET_PAGE_WIDTH_VP, PDF_TARGET_PAGE_HEIGHT_VP);
      this.shareCapturePdfMode = true;
      this.shareCaptureActive = true;
      this.shareCaptureController = null;
      await this.waitForShareCaptureReady();
      const controller: webview.WebviewController | null = this.shareCaptureController;
      if (controller === null) {
        throw new Error('分享预览未就绪，请重试');
      }
      // 水印：print 媒体下由 web 侧 CSS 改为整篇末尾的静态页脚
      // （web/mdpreview/build.mjs 的 @media print 块）；此处按水印开关与署名插入 / 清除流内水印。
      await bridge.appendShareWatermark(watermarkEnabled, watermarkSignature);
      sessionId = NoteImageShareService.createSession(registry);
      const sessionDir: string = registry.sharePath(sessionId);
      const pdfPath: string = sessionDir + '/note.pdf';
      // 官方引擎一次产出矢量 PDF。耗时含 Chromium 排版 + 渲染，替换旧的 N 次滚动截图。
      const traceT0: number = Date.now();
      await NotePdfEngineService.exportFromWeb(controller, pdfPath);
      const traceT1: number = Date.now();
      // 预览缩略图：从真实 PDF 渲染（PDF Kit），保证「预览即产物」。
      const previewImages: string[] = await NotePdfEngineService.renderPreview(pdfPath, sessionDir);
      const traceT2: number = Date.now();
      if (SHARE_PERF_TRACE) {
        // 诊断期：仅记数字与耗时，不记笔记内容。
        hilog.info(DOMAIN, 'ShareDbg',
          'pdfengine createMs=%{public}d previewMs=%{public}d pages=%{public}d',
          traceT1 - traceT0, traceT2 - traceT1, previewImages.length);
      }
      if (previewImages.length > NotePdfEngineService.MAX_PAGES) {
        throw new Error('笔记超过单文件 PDF 页数上限；请改用 Markdown / ZIP');
      }
      if (this.shareCaptureCancelled) {
        throw new Error('分享图片生成已取消');
      }
      // 捕获层此时卸下（产物已落盘），预览读会话目录里的缩略图。
      this.shareCaptureActive = false;
      this.shareCapturePdfMode = false;
      this.shareCaptureController = null;
      const result: SharePdfGenerated = {
        sessionId: sessionId, previewImages: previewImages, pdfPath: pdfPath
      };
      return result;
    } catch (error) {
      this.shareCaptureActive = false;
      this.shareCapturePdfMode = false;
      this.shareCaptureController = null;
      bridge.cancelShareCaptureRequests('PDF 导出已结束');
      if (sessionId.length > 0) {
        try {
          NoteShareService.removeTree(registry, sessionId);
        } catch (cleanupError) {
          // 失败清理不掩盖原错误；会话目录有 24 小时过期机制兜底。
        }
      }
      const err = error as Error;
      if (SHARE_PERF_TRACE) {
        // 诊断期：官方引擎失败原因需要落到日志（仅本域错误文案，无笔记内容）。
        hilog.error(DOMAIN, 'ShareDbg', 'pdfengine failed msg=%{public}s', err.message);
      }
      throw new Error(err.message);
    } finally {
      if (this.shareCaptureReadyTimer >= 0) {
        clearTimeout(this.shareCaptureReadyTimer);
        this.shareCaptureReadyTimer = -1;
      }
      this.shareCaptureReadyResolver = null;
      this.shareCaptureReadyRejecter = null;
    }
  }

  /** v1.53 PDF 文件名：笔记名去 .md 后缀加 .pdf（无后缀直接加）。 */
  private pdfFileNameOf(itemName: string): string {
    return noteDisplayName(itemName) + '.pdf';
  }

  /**
   * 53.7：PDF 分页预览。会话状态与合成在 model/SharePdfPreviewFlow；弹窗控制器必须是
   * 本 struct 成员（CustomDialogController 官方使用约束，普通类里 open() 静默不显示）。
   * v1.94：产物 PDF 已在预览前生成（ArkWeb 官方引擎），此处只传预览缩略图与产物路径。
   */
  private openSharePdfPreview(itemName: string, notePath: string, sessionId: string,
    previewImages: string[], pdfPath: string, vaultId: string): void {
    const registry: VaultRegistry = VaultRegistry.get();
    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    const request: SharePdfPreviewRequest = {
      itemName: itemName,
      fileName: this.pdfFileNameOf(itemName),
      sessionId: sessionId,
      previewImages: previewImages,
      pdfPath: pdfPath,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      singleScreen: shareSheet,
      onComposed: (composedPath: string): void => {
        this.openShareFilePreview(composedPath, this.pdfFileNameOf(itemName), 'PDF', [],
          itemName, 1, 0, 'note', notePath, registry, '', async (): Promise<void> => {},
          vaultId, -1, '', uniformTypeDescriptor.UniformDataType.PDF);
      },
      onCancelled: (): void => {
        this.openShareDialog('note', notePath);
      }
    };
    const pageUris: string[] = this.sharePdfPreviewFlow.openSession(request);
    this.sharePdfPreviewCtl?.close();
    this.sharePdfPreviewCtl = new CustomDialogController({
      builder: SharePdfPreviewDialog({
        itemName: request.itemName,
        fileName: request.fileName,
        pageUris: pageUris,
        windowWidthVp: request.windowWidthVp,
        windowHeightVp: request.windowHeightVp,
        singleScreen: request.singleScreen,
        initialWatermarkEnabled: this.shareWatermarkEnabled,
        initialWatermarkSignature: this.shareWatermarkSignature,
        onGenerate: async (enabled: boolean, signature: string): Promise<SharePdfPreviewResult> => {
          const generated: SharePdfGenerated = await this.generateNotePdf(vaultId, notePath, itemName,
            enabled, signature);
          this.sharePdfPreviewFlow.cleanup();
          const nextRequest: SharePdfPreviewRequest = new SharePdfPreviewRequest();
          nextRequest.itemName = itemName;
          nextRequest.fileName = this.pdfFileNameOf(itemName);
          nextRequest.sessionId = generated.sessionId;
          nextRequest.previewImages = generated.previewImages;
          nextRequest.pdfPath = generated.pdfPath;
          nextRequest.windowWidthVp = this.windowWidthVp;
          nextRequest.windowHeightVp = this.windowHeightVp;
          nextRequest.singleScreen = request.singleScreen;
          const nextPageUris: string[] = this.sharePdfPreviewFlow.openSession(nextRequest);
          this.shareWatermarkEnabled = enabled;
          this.shareWatermarkSignature = signature;
          this.ensureShareImagePreferenceStore();
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveWatermarkEnabled(enabled)) {
            promptAction.showToast({ message: '本次水印设置已应用，但未能保存分享偏好' });
          }
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveWatermarkSignature(
            signature)) {
            promptAction.showToast({ message: '本次水印设置已应用，但未能保存分享偏好' });
          }
          const result: SharePdfPreviewResult = {
            pageUris: nextPageUris,
            watermarkEnabled: enabled,
            watermarkSignature: signature
          };
          return result;
        },
        onConfirm: async (): Promise<void> => {
          const pdfPath: string = await this.sharePdfPreviewFlow.composePdf();
          this.sharePdfPreviewCtl?.close();
          request.onComposed(pdfPath);
        },
        onCancel: (): void => {
          this.sharePdfPreviewFlow.cleanup();
          request.onCancelled();
        }
      }),
      alignment: request.singleScreen ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.sharePdfPreviewCtl.open();
  }

  private openShareImagePreview(itemName: string, previewImage: ShareImagePreviewImage, notePath: string,
    vaultId: string, initialError: string = '', paneWidthVp: number = 0): void {
    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    const resolvedPaneWidthVp: number = paneWidthVp > 0 ? paneWidthVp : this.activeSharePaneWidthVp();
    this.shareCapturePaneWidthVp = resolvedPaneWidthVp;
    this.shareImagePreviewCtl?.close();
    this.shareImagePreviewCtl = new CustomDialogController({
      builder: ShareImagePreviewDialog({
        itemName: itemName,
        image: previewImage,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        singleScreen: shareSheet,
        widthVp: this.shareCaptureWidthVp,
        paneWidthVp: resolvedPaneWidthVp,
        initialWidthId: this.shareCaptureWidthId,
        initialTheme: this.shareCaptureTheme,
        initialWatermarkEnabled: this.shareWatermarkEnabled,
        initialWatermarkSignature: this.shareWatermarkSignature,
        initialError: initialError,
        onWatermarkChange: (enabled: boolean, signature: string): void => {
          this.shareWatermarkEnabled = enabled;
          this.shareWatermarkSignature = signature;
        },
        onConfirm: (): Promise<void> => {
          const image: ShareImagePreviewImage = this.shareImagePreviewImage;
          const title: string = this.shareImagePreviewTitle;
          return this.shareImage(image, title, VaultRegistry.get());
        },
        onGenerate: async (widthId: string, theme: string): Promise<ShareImagePreviewImage> => {
          this.shareCaptureWidthId = widthId;
          this.shareCaptureTheme = theme;
          this.shareCaptureWidthVp = this.shareLayoutWidthVp(widthId, resolvedPaneWidthVp);
          this.cleanupShareImagePreview();
          const preview: ShareImagePreviewImage = await this.prepareNoteImageShare(
            vaultId, notePath, itemName);
          this.ensureShareImagePreferenceStore();
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveTheme(theme)) {
            promptAction.showToast({ message: '本次外观已应用，但未能保存长图偏好' });
          }
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveWidth(widthId)) {
            promptAction.showToast({ message: '本次宽度已应用，但未能保存长图偏好' });
          }
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveWatermarkEnabled(
            this.shareWatermarkEnabled)) {
            promptAction.showToast({ message: '本次水印设置已应用，但未能保存分享偏好' });
          }
          if (!(this.shareImagePreferenceStore as ShareImagePreferenceStore).saveWatermarkSignature(
            this.shareWatermarkSignature)) {
            promptAction.showToast({ message: '本次水印设置已应用，但未能保存分享偏好' });
          }
          return preview;
        },
        onCancel: (): void => {
          this.cancelShareImageCapture();
          this.cleanupShareImagePreview();
          this.openShareDialog('note', notePath);
        }
      }),
      alignment: shareSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.shareImagePreviewCtl.open();
  }

  private cleanupShareImagePreview(): void {
    const sessionId: string = this.shareImagePreviewSessionId;
    this.shareImagePreviewSessionId = '';
    this.shareImagePreviewImage = {
      uri: '', aspectRatio: 1, width: 0, height: 0, theme: 'light', scaled: false, widthId: 'phone'
    };
    if (sessionId.length === 0) {
      return;
    }
    try {
      NoteShareService.removeTree(VaultRegistry.get(), sessionId);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '分享预览临时文件清理失败');
    }
  }

  private async shareImage(previewImage: ShareImagePreviewImage, title: string, registry: VaultRegistry): Promise<void> {
    if (previewImage.uri.length === 0) {
      throw new Error('长图文件无效，请重新生成');
    }
    // 2026-11-15 冷启动优化：systemShare 走 SystemShareDevice 动态 import，点分享才加载。
    const deviceModule: ESObject = await import('../model/SystemShareDevice');
    const showSheet: (uri: string, title: string,
      context: common.UIAbilityContext) => Promise<void> = deviceModule.showImageShareSheet;
    await showSheet(previewImage.uri, title, registry.abilityContext());
  }

  private async openShareDialog(scope: ShareLinkScope, path: string, targetVaultId: string = this.currentVaultId,
    vaultNoteCount: number = -1, focusReturnId: string = ''): Promise<void> {
    const registry: VaultRegistry = VaultRegistry.get();
    const entries: VaultEntry[] = registry.list();
    let vault: VaultEntry | null = null;
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].id === targetVaultId) {
        vault = entries[i];
        break;
      }
    }
    if (vault === null) {
      promptAction.showToast({ message: '这个知识库已不存在' });
      return;
    }
    const notePath: string = vault.id === this.currentVaultId ? this.activeFilePath() : '';
    if (scope === 'note' && notePath.length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    const folderPath: string = this.sharePathForScope('folder', scope, path, notePath);
    const noteName: string = notePath.substring(notePath.lastIndexOf('/') + 1);
    // v1.96（B 方案）：按当前宽度偏好预估笔记渲染高度，超过长图拒绝线（约 61.44:1 高宽比）
    // 就不展示「长图」行——避免超长笔记点了才发现生成不了。估算是下界、读取失败 fail-open
    // （不隐藏），生成阶段沿用 v1.90 报错引导兜底。
    let hideImageOption: boolean = false;
    // v1.96（96.4）：「文件」行按正文预判显示具体格式，对齐原型 v2 shareFileLabel
    // （renderShareOptions 按 s.zip 动态显示）——含非远端图片引用必为 ZIP，无引用必为
    // 纯 Markdown；读取失败 fail-open 保留合并标签。生成逻辑与失败报错零改动（v0.8 8.3）。
    let fileOptionLabel: string = 'Markdown / ZIP';
    let fileOptionDetail: string = '按本地图片情况生成 Markdown 文件或 ZIP。';
    if (focusReturnId.length === 0 && notePath.length > 0) {
      const captureWidthVp: number = this.shareLayoutWidthVp(this.shareCaptureWidthId,
        this.activeSharePaneWidthVp());
      try {
        const noteMarkdown: string = await this.noteMarkdownForShare(vault.id, notePath);
        hideImageOption = NoteImageShareEstimate.exceedsLongImageLimit(noteMarkdown, captureWidthVp,
          this.shareWatermarkEnabled, this.shareWatermarkSignature);
        // 同一份正文快照同时驱动长图估算与文件行预判，不二次读取。
        if (NoteShareService.hasLocalImageRefs(noteMarkdown)) {
          fileOptionLabel = 'ZIP 压缩包';
          fileOptionDetail = '保留目录关系，包含引用的本地图片。';
        } else {
          fileOptionLabel = '原始笔记文件';
          fileOptionDetail = '可用其他笔记应用打开并继续编辑。';
        }
        // 只记数值不记内容（埋点红线硬约束 16）；真机漏判排查用。
        hilog.info(DOMAIN, 'ShareDbg',
          'v196 len=%{public}d w=%{public}d est=%{public}d max=%{public}d hide=%{public}d',
          noteMarkdown.length, captureWidthVp,
          Math.round(NoteImageShareEstimate.estimateHeightVp(noteMarkdown, captureWidthVp)),
          Math.round(NoteImageShareEstimate.maxHeightVp(captureWidthVp)),
          hideImageOption ? 1 : 0);
      } catch (error) {
        hideImageOption = false;
        hilog.warn(DOMAIN, 'ShareDbg', 'v196 estimate failed (fail-open)');
      }
    }
    this.shareFileOptionLabel = fileOptionLabel;
    const noteOptions: ShareFormatOption[] = [];
    if (!hideImageOption) {
      noteOptions.push({
        value: 'image', label: '长图',
        detail: '整篇笔记生成一张图片。', icon: 'image'
      });
    }
    if (NotePdfEngineService.isSupported()) {
      noteOptions.push({
        value: 'pdf', label: 'PDF 文档',
        detail: 'A4 竖版逐页排版，适合打印与通用阅读。', icon: 'doc'
      });
    }
    noteOptions.push({
      value: 'file', label: fileOptionLabel,
      detail: fileOptionDetail, icon: 'doc'
    });
    noteOptions.push({
      value: 'text', label: '文本',
      detail: '预览并编辑本次分享文本，不写回笔记。', icon: 'message'
    });
    const folderOptions: ShareFormatOption[] = [
      { value: 'zip', label: 'ZIP 文件', detail: '保留目录结构，并补齐引用的本地图片。', icon: 'archive' }
    ];
    const vaultOptions: ShareFormatOption[] = [
      { value: 'zip', label: 'ZIP 文件', detail: '打包当前知识库中的可分享文件。', icon: 'archive' }
    ];
    const noteOption: ShareScopeOption = {
      scope: 'note',
      path: notePath,
      label: '笔记',
      title: '分享笔记',
      itemName: noteName,
      description: '当前笔记及其引用的库内图片，不包含链接到的其他笔记。',
      summary: '当前编辑内容',
      notice: '',
      available: notePath.length > 0,
      options: noteOptions
    };
    const folderOption: ShareScopeOption = {
      scope: 'folder',
      path: folderPath,
      label: '文件夹',
      title: '分享文件夹',
      itemName: folderPath.length > 0 ? folderPath : '知识库根目录',
      description: '递归包含所选文件夹中的文件，并补齐笔记引用的库内图片。',
      summary: '递归文件与图片',
      notice: '',
      available: true,
      options: folderOptions
    };
    const vaultOption: ShareScopeOption = {
      scope: 'vault',
      path: '',
      label: '知识库',
      title: '分享知识库',
      itemName: vault.id,
      description: '排除隐藏项、回收站、缓存、草稿、凭据及内部状态。',
      summary: focusReturnId.length > 0 && vaultNoteCount >= 0
        ? vaultNoteCount.toString() + ' 篇笔记' : '当前库的可分享文件',
      notice: '',
      available: true,
      options: vaultOptions
    };
    const folderScopeDistinct: boolean = folderPath.length > 0;
    const scopeOptions: ShareScopeOption[] = focusReturnId.length > 0
      ? [vaultOption]
      : folderScopeDistinct ? [noteOption, folderOption, vaultOption] : [noteOption, vaultOption];
    for (let i: number = 0; i < scopeOptions.length; i++) {
      if (vault.type === 'git' && focusReturnId.length === 0) {
        try {
          const linkResult = ShareLinkService.build(vault, scopeOptions[i].scope, scopeOptions[i].path);
          scopeOptions[i].options.push({
            value: 'link',
            label: '远端网页链接',
            detail: '来自已配置的 Git 远端和跟踪分支。',
            icon: 'share'
          });
          scopeOptions[i].notice = linkResult.accessNotice;
        } catch (error) {
          const err = error as BusinessError;
          const linkNoticeReason: string = err.message ?? '';
          scopeOptions[i].notice = linkNoticeReason.length > 0
            ? '远端链接准备失败：' + linkNoticeReason : '远端链接准备失败；仍可分享本地文件。';
        }
      }
    }

    const shareSheet: boolean = isShareSheetLayout(this.isSingleScreenLayout(), this.windowHeightVp);
    let focusRestoreScheduled: boolean = false;
    const restoreShareTriggerFocus = (): void => {
      if (focusReturnId.length === 0 || focusRestoreScheduled) {
        return;
      }
      focusRestoreScheduled = true;
      setTimeout((): void => {
        FocusRequest.safely(this.getUIContext(), focusReturnId);
      }, 0);
    };
    this.shareNoteCtl = new CustomDialogController({
      builder: ShareNoteDialog({
        scopeOptions: scopeOptions,
        initialScope: scope,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        singleScreen: shareSheet,
        onConfirm: (targetScope: ShareLinkScope, targetPath: string, format: string, itemName: string): void => {
          void this.prepareShare(targetScope, targetPath, format, itemName, vault as VaultEntry,
            vaultNoteCount, focusReturnId);
        },
        onDismiss: restoreShareTriggerFocus
      }),
      autoCancel: true,
      cancel: restoreShareTriggerFocus,
      alignment: shareSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      customStyle: true
    });
    this.shareNoteCtl.open();
  }

  build() {
    // 长图捕获层：被父级不透明工作区完全遮住，挂载/卸载不再闪到笔记页；
    // 组件截图只截目标自身内容，遮住它的兄弟节点不会进入快照（见 api_notes.md）。
    if (this.shareCaptureActive) {
      Stack({ alignContent: Alignment.TopStart }) {
        PreviewWebView({
          bridge: this.shareCaptureBridge,
          componentId: this.shareCaptureComponentId,
          hideScrollBar: true,
          themeOverride: this.shareCapturePdfMode ? 'light' : this.shareCaptureTheme,
          onReadAsset: (relPath: string): string => {
            return this.readVaultAsset(relPath);
          },
          onReady: (): void => {
            this.resolveShareCaptureReady();
          },
          // v1.94：交出捕获层 Web 的 controller，供 ArkWeb 官方 createPdf 生成矢量 PDF。
          onControllerReady: (controller: webview.WebviewController): void => {
            this.shareCaptureController = controller;
          },
          onError: (msg: string): void => {
            hilog.error(DOMAIN, TAG, '分享预览加载错误');
            this.rejectShareCaptureReady(new Error('分享预览加载失败，请重试'));
          }
        })
          .width(this.shareCapturePdfMode ? this.pdfPageWidthVp :
            (this.shareCaptureWidthVp > 0 ? this.shareCaptureWidthVp : '100%'))
          .height(this.shareCapturePdfMode ? this.pdfPageHeightVp : '100%')
      }
      // v1.93（93.1）：PDF 模式下捕获层本身也用页尺寸（而非窗口尺寸），且不裁剪——
      // 固定大页时组件尺寸超出窗口，靠超界渲染拿真实视口；长图模式仍是 100%×100%。
      .width(this.shareCapturePdfMode ? this.pdfPageWidthVp : '100%')
      .height(this.shareCapturePdfMode ? this.pdfPageHeightVp : '100%')
      .clip(false)
    }
  }
}
