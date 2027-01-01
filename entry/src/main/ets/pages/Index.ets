/**
 * Index.ets —— 三形态布局总装 + 库模型接线（v0.1 骨架 / v0.2 视觉基线）
 *
 * 为什么三栏自绘而不用 FoldSplitContainer（api_notes.md A2-bis）：
 * ① 它的「三分栏」不是三列横排，是「侧列贯穿 + 另两栏上下堆叠」，横排列只有 2 个；
 * ② 分栏比例只有预设枚举 LAYOUT_1V1 / LAYOUT_3V2 / LAYOUT_2V3，无 1:1:1；
 * ③ 它为双折叠悬停态设计，三折叠三屏态不在其模型内。
 * （2026-10-18 官方答复亦确认：布局适配优先基于响应式断点，精确对齐折痕非官方要求）
 *
 * 断点只用 windowSizeChange + px2vp（api_notes.md A3 ✅），不用 getFoldDisplayMode 做分支。
 * 布局矩阵：
 *   sm：单栏（编辑 / 预览二选一，顶部分段控件切换）+ 抽屉侧栏
 *   md：侧栏 | 编辑 各 50%；收起 → 编辑 | 预览 各 50%
 *   lg：侧栏 | 编辑 | 预览 各 1/3；收起 → 编辑 2/3（跨第一条折痕，红警示）| 预览 1/3
 *
 * v0.2 §3.5：本文件视觉全部走 token —— 颜色 `$r('app.color.*')`（深色自动切另一套）、
 * 数值 `Space/Radius/FontSize/Size/Motion`（common/Tokens.ets）、图标 `Icon()`（common/Icons.ets）。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { ColorMetrics, KeyboardAvoidMode, LengthMetrics, promptAction, router } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { Breakpoint } from '../model/Breakpoint';
import { FocusRequest } from '../common/FocusRequest';
import { SAMPLE_VAULT_ID, VaultEntry } from '../model/Vault';
import { VaultRegistry } from '../model/VaultRegistry';
import { VaultAccess, VaultDirChild, VaultFileStat } from '../model/VaultAccess';
import { snapshotFingerprint, snapshotHasFile } from '../model/ExternalVaultSnapshot';
import { AgentMemoryStore } from '../model/AgentMemoryStore';
import { AgentRuntime } from '../model/AgentRuntime';
import { NotePathMutationResult, NoteService } from '../model/NoteService';
import { QuickNoteDiscardInput, quickNoteDir, quickNoteName, shouldDiscardQuickNote } from '../model/QuickNoteLogic';
import { isCopyableNotePath } from '../model/CopyNoteLogic';
import { paneLocationText, paneTitleAccessibility } from '../model/PaneTitleText';
import { WorkspaceEditGuard } from '../model/WorkspaceEditGuard';
import { FileTree, FavoriteStore } from '../model/FileTree';
import { WikiLinkCandidate, WikiLinkParser, WikiLinkResolution } from '../model/WikiLinkParser';
import { WikiLinkService, WikiLinkUpdateReport, WikiLinkGraphSnapshot } from '../model/WikiLinkService';
import { GraphData, GraphEdge, KnowledgeGraphService } from '../model/KnowledgeGraphService';
import { MarkdownImageParts, MarkdownInlineParser } from '../model/MarkdownInlineParser';
import { VaultSidebar } from '../components/VaultSidebar';
import { ChapterEntry, parseChapterEntries } from '../model/ChapterOutline';
import { VaultManagerView } from '../components/VaultManagerView';
import {
  countNonWhitespace,
  currentWeekFlagsOf,
  emptyStatsModel,
  todayDayIndexMondayZero,
  VaultStatsModel,
  VaultStatsScanOutcome
} from '../model/VaultStatsService';
import { scanVaultStatsFor } from '../model/VaultStatsFlow';
import { VaultStatsPage } from '../components/VaultStatsPage';
import { KnowledgeGraphPage } from '../components/KnowledgeGraphPage';
import {
  TodoTask,
  TodoToggleResult,
  locateTodoTaskOffset,
  todoLineStartOffset,
  todoLocalDate,
  toggleTodoTaskInText
} from '../model/TodoTasks';
import { TodoScanOutcome } from '../model/TodoScanService';
import { scanTodoFor } from '../model/TodoScanFlow';
import { TodoPage } from '../components/TodoPage';
import { ContinuePage } from '../components/ContinuePage';
import { ContinueNoteRow, ContinueWorkspaceLogic } from '../model/ContinueWorkspaceLogic';
import { ContinueLaterStore } from '../model/ContinueLaterStore';
import { ContinueWorkspaceData, ContinueWorkspaceService } from '../model/ContinueWorkspaceService';
import { SettingsView } from '../components/SettingsView';
import { ReleaseHistoryView } from '../components/ReleaseHistoryView';
import { WorkspaceMoreMenuButton } from '../components/WorkspaceMoreMenu';
import { PaneMoreMenuButton } from '../components/PaneMoreMenu';
import { WorkspaceStatusBar } from '../components/WorkspaceStatusBar';
import { WorkspaceUndoBar } from '../components/WorkspaceUndoBar';
import { WorkspaceEmptyPane } from '../components/WorkspaceEmptyPane';
  import { CreateVaultDialog, DeleteVaultDialog, DowngradeVaultDialog, RenameVaultDialog, UpgradeVaultDialog } from '../components/VaultDialogs';
import { ImportVaultDialog } from '../components/ImportVaultDialog';
import { GitSyncDialog } from '../components/GitSyncDialog';
import { EditorMismatchDialog } from '../components/EditorMismatchDialog';
import { buildEditorMismatchDiffRows } from '../model/EditorMismatchDiff';
import {
  CreateNoteDialog,
  DeletePathDialog,
  MovePathDialog,
  PurgeTrashDialog,
  RenamePathDialog,
  TrashPreviewDialog
} from '../components/NoteDialogs';
import { CaptureDialogControl, CaptureNoteDialog } from '../components/CaptureNoteDialog';
import { CaptureDraft } from '../model/CaptureNoteLogic';
import { NoteHistoryDialog } from '../components/NoteHistoryDialog';
import { NoteHistoryEntry, NoteHistorySaveResult, NoteHistoryService } from '../model/NoteHistoryService';
import { NoteLintDialog } from '../components/NoteLintDialog';
import { NoteLint, NoteLintReport } from '../model/NoteLint';
import { QuickSwitcher } from '../components/QuickSwitcher';
import { KeyboardShortcutsSheet } from '../components/KeyboardShortcutsSheet';
import { PresentationExitDialog } from '../components/PresentationExitDialog';
import { PresentationLogic } from '../model/PresentationLogic';
import { TrashService, UndoSnap, TrashItem, PurgeAllOutcome } from '../model/TrashService';
import { RecentOpenStore } from '../model/RecentOpenStore';
import {
  formatRecentErrorFeedback,
  RecentErrorCategory,
  RecentErrorNextStep,
  RecentErrorOperation,
  RecentErrorOutcome,
  RecentErrorPhase,
  RecentErrorStore
} from '../model/RecentErrorStore';
import { GitCredentialStore } from '../git/GitCredentialStore';
import { GitNativeService } from '../git/GitNativeService';
import { GitImportService } from '../model/GitImportService';
import { EditorBridge, EditorSnapshot, EditorWebView } from '../components/EditorWebView';
import { EditorNoteSession } from '../model/EditorNoteSession';
import {
  isSameBlockPanelTarget,
  PreviewBlockAnchor,
  PreviewBridge,
  PreviewCodeEditRequest,
  PreviewEditHistoryAction,
  PreviewImageActionAnchor,
  PreviewWebView
} from '../components/PreviewWebView';
import { AgentWorkspace } from '../components/AgentWorkspace';
import { StartupMask } from '../components/StartupMask';
import { VaultImagePaneView } from '../components/VaultImagePaneView';
import { Icon } from '../common/Icons';
import { noteDisplayName, noteDisplayNameOfPath } from '../common/NoteDisplayName';
import { imageFileExtension, noteFolderForPath, parentDirectoryOf } from '../common/NotePath';
import { copyPlainText } from '../common/Clipboard';
import { staleSaveNoticeKey, tableGridCellFocusId } from '../common/WorkspaceKeys';
import { imageToolbarItemWidth } from '../common/WorkspaceUi';
import { shareLayoutWidthVp } from '../common/ShareLayout';
import { recordArea } from '../common/PopupGeometry';
import { waitForPreviewReady } from '../common/PreviewReady';
import { resolveImageSourceRange } from '../common/ImageAnchor';
import { vaultAbsolutePathFor } from '../common/VaultPaths';
import { searchVaultImages as searchVaultImagesInVault } from '../model/VaultImageSearchFlow';
import { handleImageOcrRequest as handleImageOcrRequestFlow } from '../model/ImageOcrFlow';
import {
  buildCloudVaultRows,
  buildVaultManagerShareSummaries,
  CloudVaultRow,
  VaultManagerShareSummary
} from '../model/VaultManagerSummaries';
import { FontSize, ImmersiveReading, Motion, Radius, ScreenSaver, Shadow, Size, Space, Weight } from '../common/Tokens';
import { SplitLayoutStore } from '../model/SplitLayoutStore';
import { EditorPreferenceStore } from '../model/EditorPreferenceStore';
import {
  DEFAULT_FORMAT_DOCK_ACTIONS,
  FormatDockActionId,
  normalizeFormatDockActions,
  reorderFormatDockActions,
  toggleFormatDockActionVisibility
} from '../model/FormatDockPolicy';
import { VaultStatsPreferenceStore } from '../model/VaultStatsPreferenceStore';
import { ScreenSaverPreferenceStore } from '../model/ScreenSaverPreferenceStore';
import { AppThemePreferenceStore } from '../model/AppThemePreferenceStore';
import {
  APP_SYSTEM_THEME_STORAGE_KEY,
  APP_THEME_MODE_STORAGE_KEY,
  AppTheme,
  AppThemeMode,
  colorModeForAppThemeMode,
  normalizeAppThemeMode,
  readSystemAppTheme,
  resolveAppThemeForMode
} from '../common/AppTheme';
import { XiaoyiEntryPreferenceStore } from '../model/XiaoyiEntryPreferenceStore';
import { DEFAULT_EDITOR_EXPERIENCE, EditorExperienceMode } from '../model/EditorExperiencePolicy';
import { EditorExperienceStore } from '../model/EditorExperienceStore';
import { PreviewFollowAnchor, PreviewFollowPair, resolvePreviewFollowPair } from '../model/PreviewFollowPolicy';
import {
  restoreWorkspacePane,
  WorkspaceSession,
  workspaceSessionPaths,
  WorkspaceSessionStore
} from '../model/WorkspaceSessionStore';
import {
  clampContentRatio,
  clampNavigationWidth,
  contentMinVp,
  DEFAULT_CONTENT_RATIO,
  DEFAULT_NAV_RATIO,
  isSingleLandscapeWindow,
  MAX_NAV_RATIO,
  MdPaneWidths,
  mdPaneWidths,
  MIN_NAV_RATIO,
  NAV_COLLAPSE_ARM_VP,
  NAV_DOCK_PULL_VP,
  navigationWidth,
  navMinVp
} from '../model/PaneLayout';
import { SplitHandle } from '../components/SplitHandle';
import { NavDockHandle } from '../components/NavDockHandle';
import { NoteImageService } from '../model/NoteImageService';
import { NoteShareService } from '../model/NoteShareService';
import { NoteDraftRecovery, NoteDraftService } from '../model/NoteDraftService';
import { shouldShowSaveFeedback } from '../model/SaveFeedbackPolicy';
import { FullTextSearchService } from '../model/FullTextSearchService';
import { ApplicationBackupOutcome, ApplicationBackupService } from '../model/ApplicationBackupService';
import { AgentConfigStore } from '../model/AgentConfigStore';
import { SearchOutcome, TagCountRow } from '../model/SearchStore';
import { CrossVaultSearchOutcome, CrossVaultSearchService } from '../model/CrossVaultSearchService';
import { CoreVisionService, SuperResPreview } from '../model/CoreVisionService';
import { CoreVisionLogic, VisionInputError } from '../model/CoreVisionLogic';
import { VisionImageHit } from '../model/CoreVisionTypes';
import { ImageReferenceScan } from '../model/ImageReferenceScan';
import { VisionIndexSync } from '../model/VisionIndexSync';
import { BridgeCodec } from '../common/BridgeCodec';
import { textSearchImage } from '@kit.CoreVisionKit';
import {
  ExternalDirectoryGrant,
  ExternalDirectorySelection,
  ExternalVaultAuthorizationService
} from '../model/ExternalVaultAuthorization';
import { createExternalVaultAuthorization } from '../model/ExternalVaultAuthorizationDevice';
import { GitImportDraft, GitImportOutcome } from '../model/GitImportDraftStore';
import { LaunchShortcutPayload, LaunchShortcutService } from '../model/LaunchShortcutService';
import {
  ZipChooseOutcome,
  ZipImportOutcome
} from '../model/ZipImportService';
import { ZipImportFlow } from '../model/ZipImportFlow';
import fileIo from '@ohos.file.fs';
import fileUri from '@ohos.file.fileuri';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { util } from '@kit.ArkTS';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { blockPanelTitleFor, BlockPropertyPanel, PanelImageReplaceContext } from '../components/BlockPropertyPanel';
import { ShareFlowApi, ShareFlowPanel } from '../components/ShareFlowPanel';
import { FormatDockPanel } from '../components/FormatDockPanel';
import { BlockToolbarAction, PreviewBlockToolbarAnchor } from '../components/PreviewBlockToolbarAnchor';
import { ImageToolbarAction, PreviewImageToolbarAnchor } from '../components/PreviewImageToolbarAnchor';
import { ImmersiveTicket, SystemBarAppearance, SystemBarColors, SystemBarController } from
  '../model/SystemBarController';
// v2.38 华为云空间同步（特性开关默认关；仅装配/路由/入口可见性三处允许读开关，见 CloudFeature.ets）
import {
  cloudEntryVisible,
  cloudRouteReachable,
  cloudStorageOptionEnabled,
  cloudSyncFeatureEnabled,
  setCloudSyncFeatureEnabled
} from '../model/CloudFeature';
import { CloudFeaturePreferenceStore } from '../model/CloudFeaturePreferenceStore';
import { CloudSyncPage } from '../components/CloudSyncPage';
import { CloudSyncSnapshot, initialCloudSyncSnapshot } from '../model/CloudSyncState';
import { CloudSyncService } from '../model/CloudSyncService';
import { createDeviceCloudSyncPorts, DeviceCloudSyncPorts } from '../model/CloudSyncDevice';
import { openSystemCloudSettings as openSystemCloudSettingsFlow } from '../model/CloudSettingsFlow';
import { VaultPathResolver } from '../model/VaultPathResolver';
import {
  CLOUD_STORAGE_CLOUD,
  CLOUD_STORAGE_LOCAL,
  CloudStorageChoice,
  cloudConnectedSummary,
  cloudPillText,
  cloudPillTone
} from '../model/CloudUiText';
import { VaultMigrationDialog } from '../components/VaultMigrationDialog';
import {
  MIGRATION_TO_CLOUD,
  MigrationJournal,
  MigrationSweepPlan,
  MigrationTreeStats,
  migrationEntryAvailability
} from '../model/VaultMigration';
import {
  MigrationRunHooks,
  MigrationRunResult,
  VaultMigrationService
} from '../model/VaultMigrationService';

const DOMAIN: number = 0x0000;
const TAG: string = 'Index';
const EXTERNAL_VAULT_POLL_MS: number = 5000;
/** v1.71：文件树拖拽 payload 的 MIME（与 FileTreeView / AgentWorkspace 同族定义，不跨文件 import）。 */
const NOTE_REF_MIME: string = 'ApplicationDefinedType';
/** 控制 Git 导入与同步入口；远端链接分享保持可用。 */
const GIT_ENTRY_UI_ENABLED: boolean = true;
/**
 * 工作区 Web 延迟挂载（性能修复 2026-11-15）：冷启动实测（模拟器）ArkWeb 初始化 +
 * 渲染进程 fork 占 ~1.5s，且 WMS 首帧会等可见 Web surface 的首帧，把 4 个工作区 Web
 * （左右栏编辑器 / 预览）全拖进冷启动关键路径。延后挂载让首帧只渲染启动遮罩；
 * 恢复期下发的内容在桥接指令队列里不丢（EditorWebView markReady 按序补发），
 * v0.9 9.12 的遮罩语义（等可见内容就绪再一帧展示）不变。
 * 取值依据（x86 模拟器）：aboutToAppear→首帧提交实测 577–931ms，delay=1000 时
 * 定时器与首帧最薄仅差 15ms，1500 可保住余量（最薄 ~515ms）；首帧 2.59s→1.74s，
 * 内容就绪约 +0.5s（遮罩内，不可交互期不变）。XT2 真机数值待用户实测后再调。
 *
 * v2.43（2026-12-11）：冷启动点击跳过启动页时，StartupMask.onColdStartSkip 直接走
 * mountWorkspaceWebs() 提前挂载并清掉本定时器——用户主动跳过即要求立即进入工作区，
 * 此时首帧（启动遮罩）已提交，不再有 WMS 等可见 Web 首帧的问题；未点击的自然淡出
 * 路径仍严格按本延迟挂载，首帧优化零变化。
 */
const WORKSPACE_WEB_MOUNT_DELAY_MS: number = 1500;

/** 两段文本首个不同字符的位置；一方是另一方前缀时返回较短一方的长度。 */
function firstEditorMismatchIndex(expected: string, actual: string): number {
  const limit: number = Math.min(expected.length, actual.length);
  let index: number = 0;
  while (index < limit && expected.charCodeAt(index) === actual.charCodeAt(index)) {
    index++;
  }
  return index;
}

/**
 * 保存前校验失败的结构化差异描述（2026-11-15 切笔记误弹「内容不一致」诊断引入）：
 * 只输出长度、首个差异位与两侧码点数字，不输出笔记内容本身（隐私红线，仓库手册硬约束 16）。
 * 口径与 TrashService.describeTextMismatch 一致（v1.34 回收站校验先例）。
 */
function describeEditorTextMismatch(baseline: string, editor: string): string {
  const index: number = firstEditorMismatchIndex(baseline, editor);
  if (index === baseline.length && index === editor.length) {
    return '内容一致';
  }
  if (index === baseline.length || index === editor.length) {
    return '基线 ' + baseline.length + ' 字符，编辑器 ' + editor.length + ' 字符（一方是另一方的前缀）';
  }
  return '基线 ' + baseline.length + ' 字符，编辑器 ' + editor.length + ' 字符，首个差异在第 ' + index +
    ' 位（基线 U+' + baseline.charCodeAt(index).toString(16) +
    '，编辑器 U+' + editor.charCodeAt(index).toString(16) + '）';
}

/**
 * 「以编辑区为准」一次性放行键（v1.70 AC-01）：pane + 库 + 路径。
 * 仅下一次对应栏的保存尝试有效，保存结束即清除（见 saveEditorMismatchFromEditor）。
 */
function editorMismatchApprovalKeyOf(pane: string, vaultId: string, path: string): string {
  return pane + '\u0000' + vaultId + '\u0000' + path;
}

/**
 * 编辑器内容与基线的等价归一（2026-11-15 BOM 误报修复）：
 * 剥掉开头 U+FEFF + CRLF→LF 后比较。Web 侧 TextDecoder 已改 ignoreBOM:true 无损解码，
 * 这里再兜一层 ArkTS 侧豁免（Web 修复未覆盖的存量窗口 / 竞态同样安全）。
 * 原 CRLF-only 内联比较（v1.60）被本函数取代。
 */
function normalizeForEditorCompare(text: string): string {
  let normalized: string = text;
  if (normalized.length > 0 && normalized.charCodeAt(0) === 0xfeff) {
    normalized = normalized.substring(1);
  }
  return normalized.replace(/\r\n/g, '\n');
}

/** 保存前校验的等价判断（v1.70 AC-01）：BOM / CRLF 口径差不构成「内容不一致」。 */
function isEditorTextEquivalent(baseline: string, editor: string): boolean {
  return normalizeForEditorCompare(baseline) === normalizeForEditorCompare(editor);
}

/** PaneHead 的按引用传参载体（@Builder 按值传参不随状态刷新，实测标题停在初始值） */
interface PaneHeadParam {
  pane: string;
}

interface AnchoredPopupLayout {
  placement: Placement;
  offsetX: number;
  offsetY: number;
  width: number;
  maxHeight: number;
}

interface TableEditUndoState {
  pane: string;
  vaultId: string;
  path: string;
  requestId: number;
  documentRevision: number;
  expectedContent: string;
}

/** v2.9 链接跳转返回历史的单条记录：pane = 跳转发生时来源笔记所在栏。 */
interface NoteNavEntry {
  pane: string;
  path: string;
}

/**
 * v2.15 15.2/15.3：查看器图片工具请求上下文 —— requestId 配对，
 * 超分「增强预览 → 确认保存」两阶段之间持有增强 PixelMap 的内存句柄。
 */
class ImageToolRequestContext {
  pane: string;
  vaultId: string;
  notePath: string;
  /** 发起增强时的原图库内相对路径（web 侧 vaultRelB64 解码产物，与引用扫描同口径）。 */
  imageRelPath: string;
  /** CoreVisionService 暂存的增强结果句柄；确认 / 取消 / 失败时归还。 */
  pixelMapId: number;

  constructor(pane: string, vaultId: string, notePath: string, imageRelPath: string, pixelMapId: number) {
    this.pane = pane;
    this.vaultId = vaultId;
    this.notePath = notePath;
    this.imageRelPath = imageRelPath;
    this.pixelMapId = pixelMapId;
  }
}

/** v2.9 链接跳转返回历史上限：超出丢最旧一条（会话级内存态，不持久化）。 */
const NOTE_NAV_LIMIT = 50;

/** 窗口宽度档位标签；不把断点直接解释成物理屏幕形态。 */
function formLabelOf(bp: string, widthVp: number, heightVp: number): string {
  if (isSingleLandscapeWindow(widthVp, heightVp)) {
    return '单屏横向窗口';
  }
  if (bp === Breakpoint.SM) {
    return '窄窗口';
  }
  if (bp === Breakpoint.MD) {
    return '中宽窗口';
  }
  return '宽窗口';
}

/** 单屏态分段控件的单个按钮 */
@Extend(Text)
function segItem(active: boolean) {
  .fontSize(FontSize.body3)
  .fontColor(active ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
  .fontWeight(active ? FontWeight.Medium : FontWeight.Normal)
  .height(Size.segItemH)
  .padding({ left: Space.s3, right: Space.s3 })
  .textAlign(TextAlign.Center)
  .borderRadius(Radius.full)
  .backgroundColor(active ? $r('app.color.bg_card') : Color.Transparent)
}

@Entry
@Component
struct Index {
  /** 断点档位（EntryAbility 写入 AppStorage；@Watch 在档位变化时收敛抽屉态） */
  @StorageProp('breakpoint') @Watch('onBreakpointChanged') breakpoint: string = Breakpoint.SM;
  /** 窗口宽度 vp（状态栏显示用） */
  @StorageProp('windowWidthVp') windowWidthVp: number = 0;
  /** 窗口当前高度 vp，Agent 矮窗口输入区按真实尺寸收敛。 */
  @StorageProp('windowHeightVp') windowHeightVp: number = 0;
  /** 系统软键盘底部避让高度（px，由 EntryAbility 发布）。 */
  @StorageProp('keyboardInsetPx') @Watch('onFormatKeyboardInsetChanged') keyboardInsetPx: number = 0;
  /** display.getFoldStatus() 读数（调试用，-1 = 没取到；api_notes A1） */
  @StorageProp('foldStatus') foldStatus: number = -1;
  /**
   * 折痕中心 x（**px**，多条逗号分隔；'-' = 没取到。api_notes A2 采集通道，不参与布局）。
   * 存 px 而不是 vp：官方提醒 px2vp 应在 UI 上下文换算，故在页面侧 statusRightText() 里转。
   */
  @StorageProp('creasePx') creasePx: string = '-';
  /**
   * 系统字号缩放系数（EntryAbility 启动与 onFontSizeScaleUpdated 回调发布，api_notes AA1/AA2）。
   * v1.39 39.2/39.7：分栏下限按 k=clamp(值,1,1.45) 放大；只钳制布局，不改写已保存比例（39.3）。
   */
  @StorageProp('fontSizeScale') fontSizeScale: number = 1;
  /**
   * v1.56 56.2/56.4：接收系统分享的载荷通道。EntryAbility 在 onCreate / onNewWant
   * 解析 sendData want 后把 JSON 写进 `incomingShare`（receivedAt 时间戳保证同内容
   * 重复分享也触发 @Watch）；aboutToAppear 兜「早到」（冷启动解析先于页面挂载完成），
   * @Watch 兜「晚到」，消费后清空键防重复弹层。
   */
  @StorageProp('incomingShare') @Watch('onIncomingShareChanged') incomingShareJson: string = '';
  /**
   * v2.0 2.0.2：静态快捷方式动作通道（api_notes AO1）。EntryAbility 在 onCreate /
   * onNewWant 解析 shortcuts want 后把 JSON 写进 `launchShortcut`（receivedAt 时间戳
   * 保证同动作重复点击也触发 @Watch）；aboutToAppear 兜「早到」（冷启动解析先于页面
   * 挂载完成），@Watch 兜「晚到」，消费后清空键防重复（与 v1.56 incomingShare 同构）。
   */
  @StorageProp('launchShortcut') @Watch('onLaunchShortcutChanged') launchShortcutJson: string = '';
  /** 57.7：底部导航条避让高度（px，EntryAbility 随 avoidAreaChange 动态发布）；状态条 offset 进条带用。 */
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;
  /**
   * v2.34 34.1：顶部状态栏避让高度（px，EntryAbility 随 TYPE_SYSTEM avoidAreaChange 动态发布）。
   * 三折叠三形态高度未记载，一律动态值页面侧 px2vp，禁止硬编码（api_notes AV3，Size.statusbarH 仅设计参考）。
   */
  @StorageProp('statusBarHeightPx') statusBarHeightPx: number = 0;
  /**
   * v2.42：系统栏是否处于 App 主动隐藏的沉浸态（hidden 档）。
   * 常显（full / statusOnly）时 ArkUI 默认安全区避让已把控件放到安全区内沿，
   * 手动再叠加 clearance 会双重下让（顶栏多移一个状态栏高度）；仅沉浸态默认避让回收，
   * 才需要 statusBarClearanceVp() 手动下让。键由 SystemBarController 经端口发布。
   */
  @StorageProp('systemBarsImmersive') systemBarsImmersive: boolean = false;
  /** 库列表（单一数据源 VaultRegistry；CRUD 后 refreshFromRegistry） */
  @State vaults: VaultEntry[] = [];
  @State vaultManagerShareSummaries: VaultManagerShareSummary[] = [];
  /** 当前库 id */
  @State @Watch('onFormatContextChanged') currentVaultId: string = '';
  @State private vaultSwitchInProgress: boolean = false;
  /** 当前库内 Markdown 笔记数量（随注册表和文件树刷新） */
  @State currentVaultNoteCount: number = 0;
  /** 当前 Git 库相对 origin/xt2 的本地超前提交数（仅前台查询，不触发网络）。 */
  @State gitAheadCommitCount: number = 0;
  /** v0.4 快切面板及当前库候选/最近打开项 */
  @State quickSwitchOpen: boolean = false;
  @State quickSwitchFiles: string[] = [];
  @State recentOpenPaths: string[] = [];
  @State leftLastClosedPath: string = '';
  @State rightLastClosedPath: string = '';
  @State private quickSwitchTargetPane: string = 'left';
  // v2.82 82.2：一键新建防重入（创建进行中按钮不响应，一次点击最多建一篇）。
  @State private quickNoteCreating: boolean = false;
  // v2.82 82.3：本会话经顶栏一键新建的路径，仅内存、不持久化、不做启动补删。
  private quickNotePaths: string[] = [];
  // v2.115：复制为新笔记防重入（一次点击最多建一篇副本）。
  private copyNoteBusy: boolean = false;
  @State paneCloseHovered: string = '';
  private recentOpenStore: RecentOpenStore | null = null;
  private recentErrorStore: RecentErrorStore | null = null;
  private favoriteStore: FavoriteStore | null = null;
  /** v2.76：稍后再看按库清单（file_tree_state 同店独立键）。 */
  private laterStore: ContinueLaterStore | null = null;
  @State laterPaths: string[] = [];
  /** sm 抽屉开关（瞬态 @State：UIAbility 折叠切换不重建则存活，api_notes A4 ✅） */
  @State drawerOpen: boolean = false;
  /** md/lg 侧栏收起态（瞬态 @State） */
  @State @Watch('onFormatContextChanged') sidebarCollapsed: boolean = false;
  /** 次级视图（库管理 / 设置与关于）整体替换内容区；'note' = 笔记主视图（原型 setView 模型） */
  @State @Watch('onFormatContextChanged') topView: string = 'note';
  @State agentKitSlotBuilder: WrappedBuilder<[() => void]> | null = null;
  @State showXiaoyiDialogEntry: boolean = false;
  @State vaultManagerReturnView: string = 'note';
  /** v1.58：统计缓存供应用菜单与 Agent 引用栏读取；打开弹窗时重算，不落盘。 */
  @State vaultStatsModel: VaultStatsModel = emptyStatsModel();
  @State vaultStatsScanning: boolean = true;
  @State vaultStatsFailed: boolean = false;
  // ===== v2.74 全库待办：扫描结果、页面状态与侧栏计数（不落盘、不持久化） =====
  @State todoTasks: TodoTask[] = [];
  @State todoHasNotes: boolean = false;
  @State todoLoading: boolean = false;
  @State todoRefreshing: boolean = false;
  @State todoFailedCount: number = 0;
  @State todoScanFailed: boolean = false;
  @State todoBusyTaskId: string = '';
  @State todoErrorMessage: string = '';
  @State todoNoticeMessage: string = '';
  @State todoUpdatedLabel: string = '';
  @State todoToday: string = '';
  /** 侧栏入口的当前库未完成数；-1 = 尚未扫描 / 未知（不显示数字，不伪装成 0）。 */
  @State todoCount: number = -1;
  private todoScanGeneration: number = 0;
  private todoCountGeneration: number = 0;
  private todoCountTimer: number = -1;
  // ===== v2.76 继续写工作台：页面状态、代次与可选待办摘要 =====
  @State continueRecentRows: ContinueNoteRow[] = [];
  @State continueFavoriteRows: ContinueNoteRow[] = [];
  @State continueLaterRows: ContinueNoteRow[] = [];
  @State continueCandidates: string[] = [];
  @State continueTotalNotes: number = 0;
  @State continueLoading: boolean = false;
  @State continueRefreshing: boolean = false;
  @State continueFailed: boolean = false;
  @State continueUpdatedLabel: string = '';
  @State continueTodoCount: number = -1;
  @State continueTodoLoading: boolean = false;
  @State continueTodoFailed: boolean = false;
  private continueGeneration: number = 0;
  private continueTodoGeneration: number = 0;
  @State gitsyncReturnView: string = 'note';
  @State gitsyncEntryId: string = '';
  /**
   * v2.38 华为云空间同步。特性开关是运行时配置（preferences 持久化，设置 → 通用 翻转）：
   * 冷启动从 CloudFeaturePreferenceStore 读回并注入 CloudFeature 模块态，本 @State 是
   * UI 侧的同源镜像，驱动入口卡 / 段选 / 路由的条件渲染；装配、路由、入口可见性三处只认它。
   */
  @State cloudFeatureOn: boolean = cloudSyncFeatureEnabled();
  /** 云特性偏好持久化（懒初始化，null = 尚未读盘，setter 先 ensure 再写）。 */
  private cloudFeaturePreferenceStore: CloudFeaturePreferenceStore | null = null;
  @State cloudReturnView: string = 'note';
  /** 云同步状态机快照副本：triggerSync 后从服务回灌，驱动 CloudSyncPage 与入口卡刷新。 */
  @State cloudSyncSnapshot: CloudSyncSnapshot = initialCloudSyncSnapshot();
  /** 云空间库清单（装配层过滤 rootKind='cloud' 后映射，组件不直接读注册表）。 */
  @State cloudVaultRows: CloudVaultRow[] = [];
  /** 服务懒装配：特性关时永远为 null，不 new 任何设备端口（关闭态零真机依赖）。 */
  private cloudService: CloudSyncService | null = null;
  /** v2.93：迁移服务与云服务同生命周期，特性关闭时释放引用。 */
  private migrationService: VaultMigrationService | null = null;
  private migrationDialogCtl: CustomDialogController | null = null;
  private migrationSweepTask: Promise<number> | null = null;
  @State private migrationPendingIds: string[] = [];
  @State private migrationPendingDirections: string[] = [];
  /** v2.13 13.10：知识图谱入口传入的中心笔记（'' = 全库视角，无中心）。 */
  @State graphEntryCenterPath: string = '';
  @State graphReturnView: string = 'note';
  /** v2.13 验收反馈：当前库存在至少一条双链才显示图谱入口（默认 true，空闲确认无链才隐藏）。 */
  @State vaultHasWikiLinks: boolean = true;
  private wikiLinkPresenceTimer: number = -1;
  @State settingsReturnView: string = 'note';
  @State settingsCategory: string = 'general';
  @State settingsDetail: boolean = false;
  @State settingsPrivacyPolicyOpen: boolean = false;
  @State agentTitle: string = '新对话';
  @State agentHamburgerSeq: number = 0;
  @State agentRenameSeq: number = 0;
  @State moreMenuOpen: boolean = false;
  /** v2.34 34.2：左 / 右栏标题行「⋯」菜单当前打开的栏（'' = 全关）。 */
  @State paneMoreMenuPane: string = '';
  /** v1.65 65.2：屏保 / 台历覆盖层开关；false 时不挂载，工作区状态完全不变。 */
  @State screenSaverOpen: boolean = false;
  @State focusMoreMenuOnAppear: boolean = false;
  @State formatMenuOpen: boolean = false;
  @State formatMenuPane: string = 'left';
  @State tableGridOpen: boolean = false;
  @State tableGridPane: string = 'left';
  @State tableGridFocusedRows: number = 1;
  @State tableGridFocusedColumns: number = 1;
  @State formatPopupPlacement: Placement = Placement.Top;
  @State formatPopupOffsetX: number = 0;
  @State formatPopupOffsetY: number = -Space.s2;
  @State formatMenuWidth: number = Size.formatMenuW;
  @State formatMenuMaxHeight: number =
    Size.touch * 6 + Space.s2 * 6 + Size.touch + Space.s6 * 2 + Size.touch + Space.s2;
  /** Aa 面板打开时被压制的选区所在栏位与模式（pane 为空 = 未压制）；关面板按此还原选区 UI */
  private formatSelectionSuppressedPane: string = '';
  private formatSelectionSuppressedMode: string = '';
  private leftFormatPaneArea: number[] = [0, 0, 0, 0];
  private rightFormatPaneArea: number[] = [0, 0, 0, 0];
  private leftFormatAnchorArea: number[] = [0, 0, 0, 0];
  private rightFormatAnchorArea: number[] = [0, 0, 0, 0];
  private formatWindowArea: number[] = [0, 0, 0, 0];
  @State blockToolbarOpen: boolean = false;
  @State blockToolbarPane: string = 'left';
  // v2.49 49.2：图片跟手浮条状态（与块 / 表格浮条互斥，独立通道）。
  @State imageToolbarOpen: boolean = false;
  @State imageToolbarPane: string = 'left';
  @State imageToolbarPlacement: Placement = Placement.BottomLeft;
  @State imageToolbarOffsetX: number = 0;
  @State imageToolbarOffsetY: number = Space.s2;
  @State imageToolbarWidth: number = 0;
  @State imageToolbarMaxHeight: number = 0;
  private leftImageToolbarPaneArea: number[] = [0, 0, 0, 0];
  private rightImageToolbarPaneArea: number[] = [0, 0, 0, 0];
  // v2.49 真机修复：锚点必须是 @State。PreviewImageToolbar 的 Builder 门控
  // hasImageToolbarForPane 依赖锚点非空，普通 private 字段赋值不触发 Builder 重算，
  // 表现为 Web 选中蓝框正常、imageToolbarOpen 被置 true 但浮条不渲染（对照块浮条
  // leftBlockAnchor/rightBlockAnchor 均为 @State）。
  @State leftImageAnchor: PreviewImageActionAnchor | null = null;
  @State rightImageAnchor: PreviewImageActionAnchor | null = null;
  private imageToolbarActions: ImageToolbarAction[] = [];
  @State blockToolbarPlacement: Placement = Placement.BottomLeft;
  @State blockToolbarOffsetX: number = 0;
  @State blockToolbarOffsetY: number = Space.s2;
  @State blockToolbarWidth: number = 0;
  @State blockToolbarMaxHeight: number = 0;
  private leftBlockToolbarPaneArea: number[] = [0, 0, 0, 0];
  private rightBlockToolbarPaneArea: number[] = [0, 0, 0, 0];
  private blockToolbarActions: BlockToolbarAction[] = [];
  @State leftBlockPanelOpen: boolean = false;
  @State rightBlockPanelOpen: boolean = false;
  @State blockPanelPane: string = 'left';
  @State blockPanelTitle: string = '当前块';
  @State blockPanelSubtitle: string = '';
  @State blockPanelAnchor: PreviewBlockAnchor | null = null;
  @State pushedAnchor: PreviewBlockAnchor | null = null;
  @State pushedAnchorSeq: number = 0;
  @State pushedAnchorMode: string = 'open';
  @State blockPanelPlacement: Placement = Placement.Bottom;
  @State blockPanelWidth: number = Size.blockPanelW;
  @State blockPanelMaxHeight: number = Size.menuMaxH;
  @State blockPanelHostX: number = 0;
  @State blockPanelHostY: number = 0;
  @State blockPanelSourceVaultId: string = '';
  @State blockPanelSourcePath: string = '';
  private blockPanelRestoreFocus: boolean = false;
  private blockPanelPendingAction: boolean = false;
  private leftCodePreviewEditing: boolean = false;
  private rightCodePreviewEditing: boolean = false;
  private leftCodeEditPending: boolean = false;
  private rightCodeEditPending: boolean = false;
  @State blockSourceEditing: boolean = false;
  private formatMenuSourceVaultId: string = '';
  private formatMenuSourcePath: string = '';
  @State navigationRatio: number = -1;
  @State contentRatio: number = DEFAULT_CONTENT_RATIO;
  @State sidebarProgress: number = 1;
  @State drawerProgress: number = 0;
  @State splitDragging: boolean = false;
  /** v2.20 拖到底收起：目录调节条越过最小宽度 48vp 的待收起态。 */
  @State navCollapseArmed: boolean = false;
  /** v2.20 左缘停靠把手：向右拖出超 8vp 的拉出中状态（期间保持收起态、进度视为 1）。 */
  @State navPulling: boolean = false;
  /** 首次工作区快照完成前关闭隐式布局动画，避免冷启动先展开再收起。 */
  @State navigationAnimationsEnabled: boolean = false;
  /** 冷启动恢复期间先遮住默认工作区，待会话与当前可见内容就绪后一帧展示。 */
  @State workspaceInitialRenderReady: boolean = false;
  /** 工作区 4 个 Web 是否已挂载：延后 WORKSPACE_WEB_MOUNT_DELAY_MS 触发，见常量注释。 */
  @State workspaceWebsMounted: boolean = false;
  private workspaceWebMountTimer: number = -1;
  private layoutBreakpoint: string = '';
  private splitLayoutStore: SplitLayoutStore | null = null;
  private editorPreferenceStore: EditorPreferenceStore | null = null;
  private vaultStatsPreferenceStore: VaultStatsPreferenceStore | null = null;
  private screenSaverPreferenceStore: ScreenSaverPreferenceStore | null = null;
  private appThemePreferenceStore: AppThemePreferenceStore | null = null;
  private xiaoyiEntryPreferenceStore: XiaoyiEntryPreferenceStore | null = null;
  /** P5：三家非关键 preferences 的空闲加载定时器，-1 表示无在途任务。 */
  private deferredPreferenceTimer: number = -1;
  private editorExperienceStore: EditorExperienceStore | null = null;
  private agentKitLoadStarted: boolean = false;
  private readonly agentKitUnavailableInSimulator: boolean =
    deviceInfo.productModel.toLowerCase().indexOf('emulator') >= 0;
  private readonly xiaoyiDialogClosed = (): void => {
    void this.refreshWorkspaceAfterXiaoyi();
  };

  private workspaceSessionStore: WorkspaceSessionStore | null = null;
  private pendingWorkspaceSession: WorkspaceSession | null = null;
  private workspaceSessionRestoreStarted: boolean = false;
  private workspaceSessionRestoring: boolean = false;
  private workspaceSessionSavingEnabled: boolean = false;
  private workspaceSessionSaveTimer: number = -1;
  private workspaceSessionSaveFailureRecorded: boolean = false;
  private workspaceOpenRequests: number = 0;
  private paneCloseRequestSequence: number = 0;
  private leftCloseRequestId: number = 0;
  private rightCloseRequestId: number = 0;
  private leftOpenRequestId: number = 0;
  private rightOpenRequestId: number = 0;
  /** 空栏待聚焦栏位（L-20：目标行 onAppear 挂树后再请求，取代 setTimeout(0) 时序猜测，v1.46 46.5）。 */
  private pendingEmptyPaneFocus: string = '';
  /**
   * 「编辑器当前持有的文档」的配对账本（2026-11-08 跨笔记串写重构，见 EditorNoteSession）。
   * 会话在 setContent 完成后立刻创建，保存链校验 revision 一致才允许落盘；
   * 取代了旧的 committedXxxPath / committedXxxVaultId / lastSavedText / rightLastSavedText 六字段。
   */
  private leftSession: EditorNoteSession | null = null;
  private rightSession: EditorNoteSession | null = null;
  private sharedEditabilityGeneration: number = 0;
  private pendingRestoredChapterOffset: number = -1;
  @State sidebarTab: string = 'files';
  private leftEditorScrollTop: number = 0;
  private leftPreviewScrollTop: number = 0;
  private rightEditorScrollTop: number = 0;
  private rightPreviewScrollTop: number = 0;
  private navigationDragStart: number = 0;
  private contentDragStart: number = 0;
  private navigationRatioAtDragStart: number = -1;
  private contentRatioAtDragStart: number = DEFAULT_CONTENT_RATIO;
  /**
   * 当前打开文件的**库内相对路径**（如 `docs/架构.md`）。
   *
   * 为什么放在这里而不是放在文件树组件里（需求 1.4）：
   * 折叠父目录只改变「哪些行可见」，不应连带改变正在编辑的文件。
   * 若当前文件由树持有，折叠动作会导致它被清掉（或被迫写例外逻辑绕过清理）。
   * 放在总装页还有一个额外好处：侧栏选中态、编辑区标题、以后的预览来源共用同一份状态，
   * 不存在三处各记一份然后不同步的可能。
   */
  @State @Watch('onFormatContextChanged') currentFilePath: string = '';
  /** v2 的第二栏单独记住笔记；同篇双编辑仍通过现有 NoteService 保存到同一文件。 */
  @State @Watch('onFormatContextChanged') rightFilePath: string = '';
  @State rightPaneIntentionallyEmpty: boolean = false;
  @State @Watch('onFormatContextChanged') rightEditing: boolean = false;
  @State showLineNumbers: boolean = false;
  /** v1.58 开关：写作统计总开关（默认开）。关闭时隐藏入口并跳过后台重算。 */
  @State statsEnabled: boolean = false;
  /** v1.65 65.5：名言轮换间隔（应用级偏好，0 = 不轮换）。 */
  @State screenSaverIntervalMs: number = ScreenSaver.defaultIntervalMs;
  /** v2.67：显示主题三态（跟随系统 / 浅色 / 深色），默认跟随系统。 */
  @State appThemeMode: AppThemeMode = 'system';
  @State followPreviewEnabled: boolean = true;
  @State experienceMode: EditorExperienceMode = DEFAULT_EDITOR_EXPERIENCE;
  /** v2.81 81.2：简单模式栏头长按位置气泡的所在栏（空串 = 都不显示）。 */
  @State paneLocationPopupPane: string = '';
  /**
   * v2.36：格式栏七颗动作的「可见且有序」序列（Aa 固定首位不进本数组）。
   * 空数组是合法的全隐藏态；设置页完整七行由 ALL_FORMAT_DOCK_ACTIONS 补全隐藏项得到。
   */
  @State formatDockActions: FormatDockActionId[] = DEFAULT_FORMAT_DOCK_ACTIONS.slice();
  private leftSimplePreviewCommit: Promise<void> = Promise.resolve();
  private rightSimplePreviewCommit: Promise<void> = Promise.resolve();
  /**
   * 该栏预览里存在「还没回写进编辑器」的改动。预览可编辑时的每次编辑都会异步回写，
   * 回写完清标记；切换编辑模式时只有带标记的栏才必须同步成功，没有改动就不该拦住用户。
   */
  private leftSimplePreviewDirty: boolean = false;
  private rightSimplePreviewDirty: boolean = false;
  private previewFollowPairKey: string = '';
  private previewFollowPane: string = '';
  @State @Watch('onFormatContextChanged') activePane: string = 'left';
  @State @Watch('onFormatContextChanged') referenceVisible: boolean = true;
  @State @Watch('onFormatContextChanged') focused: boolean = false;
  /** 专注模式下临时展开的文件导航（汉堡切换）；退出专注即重置，不进会话快照 */
  @State focusNavigationOpen: boolean = false;
  /** v2.68 BB-02：快捷键速查面板。纯界面状态，不持久化，也不写入日志。 */
  @State keyboardShortcutsOpen: boolean = false;
  /**
   * v2.34 34.2/34.3 沉浸阅读：沉浸栏（'left' | 'right'），空串 = 未进入。
   * 不持久化、不进会话快照（需求文档 §4）；进入前布局（导航 / 分栏 / 专注）一律不改，
   * 退出只清本状态，布局自然恢复。
   */
  @State immersivePane: string = '';
  /** 进入沉浸时的激活栏，用于退出后焦点回到对应栏标题（34.2）。 */
  private immersiveEnteredActivePane: string = '';
  /** 进入沉浸时若为专业模式源码编辑，记录已代切预览，「编辑」退出时据此切回编辑。 */
  private immersiveSwitchedToPreview: boolean = false;
  /** 系统栏沉浸票：进入取票、退出精确回收（SystemBarController 引用计数，34.3/34.6 护栏）。 */
  private immersiveBarTicket: ImmersiveTicket | null = null;
  /** 34.6：知识图谱整页场景票（深空表面，内容色 light），与沉浸阅读票独立记账。 */
  private graphBarTicket: ImmersiveTicket | null = null;
  /** 34.6：图片查看器场景票（任一预览 Web 打开即取票，全部关闭才回收，防多查看器交错串票）。 */
  private imageViewerBarTicket: ImmersiveTicket | null = null;
  /**
   * v2.34 34.4：浮动工具显隐。进入沉浸时 false（只出底部 2.4s 提示），
   * 轻点正文非交互位置切换；显示时状态栏一并出现，3.5s 无操作自动隐藏（焦点在工具内不隐藏）。
   */
  @State immersiveChromeVisible: boolean = false;
  /** 底部「轻点屏幕显示工具」进入提示，2.4s 后自动消失（34.3）。 */
  @State immersiveHintVisible: boolean = false;
  /** 工具自动隐藏计时器（3.5s）与进入提示计时器（2.4s），-1 = 无。 */
  private immersiveChromeTimer: number = -1;
  private immersiveHintTimer: number = -1;
  /** 沉浸阅读缩放百分比（50–200，步进复用该栏预览缩放，34.4 底部 A−/A+）。 */
  @State immersiveZoomPercent: number = 100;
  /** 沉浸阅读滚动进度（0–100，由预览 Web 滚动回调第二参上报，34.4 底部进度条）。 */
  @State immersiveProgressPercent: number = 0;
  /**
   * 34.4 沉浸内浅/深色切换：空串 = 跟随 appTheme；'light'/'dark' 时覆盖沉浸栏预览 Web 主题。
   * 只作用于沉浸会话，退出即清空，不写设置项 / 存储键（需求 §4 明确不做）。
   */
  @State immersiveThemeOverride: string = '';
  /** v2.86 演示状态：与 immersivePane 同层级；记录来源以便退出时回到进入前状态。 */
  @State presentationPane: string = '';
  private presentationSource: string = 'note';
  @State presentationPageIndex: number = 0;
  @State presentationPageCount: number = 1;
  @State presentationHasH2: boolean = true;
  @State presentationZoomPercent: number = PresentationLogic.START_ZOOM_MIN;
  @State presentationThemeOverride: string = '';
  @State presentationChromeVisible: boolean = false;
  @State presentationHintVisible: boolean = false;
  @State presentationScrollable: boolean = false;
  @State presentationAtBottom: boolean = true;
  @State presentationBoundaryPulse: string = '';
  private presentationBaseZoomPercent: number = 100;
  private presentationHintTimer: number = -1;
  private presentationBoundaryTimer: number = -1;
  private presentationNoHeadingHintShown: boolean = false;
  private presentationExitCtl: CustomDialogController | null = null;
  @State leftPaneWidthVp: number = 0;
  @State rightPaneWidthVp: number = 0;
  @State leftComposing: boolean = false;
  @State rightComposing: boolean = false;
  /** v1.30 30.1：简单模式各栏正文编辑焦点（web 侧可编辑块聚焦/失焦跟踪） */
  @State leftSimpleTextFocus: boolean = false;
  @State rightSimpleTextFocus: boolean = false;
  /** v1.30 30.1：停靠格式栏失焦隐藏去抖定时器（组合输入期间不收起） */
  private leftSimpleFocusHideTimer: number = -1;
  private rightSimpleFocusHideTimer: number = -1;
  @State rightEditorDirty: boolean = false;
  @State rightEditorLen: number = 0;
  /**
   * v2.65 实时格式检查：各栏当前正文的问题数（-1 = 尚无结果 / 空栏，0 = 干净）
   * 与结果归属键（库 + 相对路径）。结果只覆盖正文，不持久化、不进埋点。
   */
  @State leftLintCount: number = -1;
  @State rightLintCount: number = -1;
  private leftLintKey: string = '';
  private rightLintKey: string = '';
  private leftLintTimer: number = -1;
  private rightLintTimer: number = -1;
  private leftLintSeq: number = 0;
  private rightLintSeq: number = 0;
  @State leftCodeBlockActive: boolean = false;
  @State rightCodeBlockActive: boolean = false;
  @State leftBlockAnchor: PreviewBlockAnchor | null = null;
  @State rightBlockAnchor: PreviewBlockAnchor | null = null;
  /**
   * v2.21 21.2：栏顶层图片视图的库内相对路径（空 = 无图片视图）。
   * 生命周期：打开任意笔记（loadFile / loadRightFile 入口）、切库、关栏即清空；
   * 不持久化、不进最近打开与会话恢复（需求文档 §4 明确不做）。
   */
  @State leftImageRelPath: string = '';
  @State rightImageRelPath: string = '';
  @State rightImagePickerBusy: boolean = false;
  @State chapterEntries: ChapterEntry[] = [];
  @State selectedChapterIndex: number = -1;
  @State chapterPath: string = '';
  private rightEditorBridge: EditorBridge = new EditorBridge();
  private rightPreviewBridge: PreviewBridge = new PreviewBridge();
  private rightSaveTimer: number = -1;
  private rightLastPreviewText: string = '';
  @State backlinkPaths: string[] = [];
  @State backlinksExpanded: boolean = false;
  @State backlinksPane: string = 'left';
  @State backlinksLoading: boolean = false;
  @State backlinksFailed: boolean = false;
  /** v2.9 链接跳转返回历史栈：点双链 / 库内链接跳转前压入来源笔记，切库清空 */
  private noteNavStack: NoteNavEntry[] = [];
  /**
   * M0.5 spike：Web 编辑器（CodeMirror 6）的桥接句柄与「最近一次内容长度」。
   * bridge 由本页创建并传给 EditorWebView（对象引用共享，页面 ready 时内部 bind）。
   * editorLen 只用于观察击键是否过桥，-1 表示尚未有过编辑。
   */
  @State editorLen: number = -1;
  private editorBridge: EditorBridge = new EditorBridge();
  /**
   * 文件树重扫信号（每次 +1 触发一次 rescan）。
   * 为什么不用「更聪明」的方案：树组件自己不知道外部什么时候改了磁盘
   * （没有文件监听），用显式信号换确定性和简单性。
   */
  @State treeSeq: number = 0;
  /**
   * v2.11 标签过滤态（211.6）：当前筛选标签的书写形式，单一真源在页面（本字段），
   * FileTreeView 经 @Prop 镜像、切换回调上报回这里。会话内存态：不持久化、
   * 切库清空；标签值是笔记内容，不进日志/埋点（硬约束 16）。
   */
  @State activeTagFilter: string = '';
  /**
   * v2.11 走查修订（2026-11-30）：当前过滤是否从「标签」页签进入（点标签行
   * 自动切「文件」页签的对称回程）。清除过滤时据此决定是否切回「标签」页签；
   * 预览 chip 来源（handleNoteTagClick）不置位，清除后留在「文件」页签。
   * 会话内存态：不持久化、切库清空。
   */
  private tagFilterFromTagsPanel: boolean = false;
  /**
   * v2.11 标签页签数据（211.3 改稿二）：tagCounts 由本页统一查询（noteCount
   * 降序 + tag zh 升序）经 VaultSidebar 传入标签面板，FileTreeView 不再持有
   * 标签聚合数据。标签值不进日志/埋点（硬约束 16）。
   */
  @State tagRows: TagCountRow[] = [];
  /** v2.11 标签聚合异步防串号：切库后旧请求结果丢弃。 */
  private tagLoadSeq: number = 0;
  /**
   * 冷启动优化 P1（2026-12-09）：同一库的标签聚合在途去重。启动时
   * refreshFromRegistry 与工作区会话恢复可能对同一 vaultId 连续触发
   * refreshTagRows，而 FullTextSearchService.tagCounts 的 inflight 只去重
   * build/reconcile、不去重最终聚合查询；同库在途时第二次直接复用，避免
   * 重复 RDB 查询与回调链。空串 = 无在途请求。
   */
  private tagRowsInFlightVaultId: string = '';
  /**
   * 需要树展开到可见的目标路径。建完笔记置位 → 树展开它的父目录 → 立刻看得见。
   */
  @State revealPath: string = '';
  /** v1.71 正文栏拖拽悬停高亮（'left' / 'right' / ''，71.2 drop 前栏高亮）。 */
  @State paneDropOver: string = '';
  /** v1.71 主树拖拽会话源：onTreeDragStart 记录，onTreeDragEnd 清空；只供事件回调读取。 */
  private treeDragPath: string = '';
  private treeDragIsDir: boolean = false;
  /**
   * v1.71 修复（API26 模拟器实测 2026-11-16）：ArkWeb 原生接管栏内拖放（chromium
   * allow_op=-1 全拒），栏根级 onDrop 收不到 Web 区域事件（AceDrag 实测日志：落点
   * "TargetNode is Web"）。拖拽会话期间两栏挂全尺寸透明护盾层（容器 Stack 末位 =
   * z 序最高，抢先命中测试），替栏根接管 Web 区域的 enter/leave/drop；会话外不挂载，
   * Web 交互零影响。@State 驱动 onTreeDragStart/End 中途挂载（拖拽悬停目标按指针
   * 移动动态重算，中途挂载可被后续悬停事件发现）。
   */
  @State treeDragActive: boolean = false;
  /** 回收站视图重扫信号（删除 / 恢复 / 撤销后 +1，TrashView 重 list） */
  @State trashSeq: number = 0;
  /**
   * 5 秒撤销条（1.7）：滑到底 / 确认删除把文件移入回收站后弹出。
   * - undoVisible / undoMsg 驱动 UI；undoSnap 是恢复快照（非 @State：不驱动渲染）；
   * - undoTimer 5 秒自动消失（原型 showToast 的 toastTimer）；
   * - 撤销执行 TrashService.restore；失败（原位置重名）toast 原因，条照样收起。
   */
  @State undoVisible: boolean = false;
  @State undoMsg: string = '';
  private undoSnap: UndoSnap | null = null;
  private tableEditUndoState: TableEditUndoState | null = null;
  private undoTimer: number = -1;
  /** 单屏态「编辑 / 预览」二选一（v0.2 §3.4-3.3）。
   * 只有一块屏放不下两栏；md/lg 两栏同时可见，这个状态不参与布局。
   */
  @State @Watch('onFormatContextChanged') smMode: string = 'edit';

  /**
   * M2 自动保存（2.3）：编辑器 onChange → 防抖落盘。
   * - `saveTimer`：-1 表示无待触发计时器；切换/后台时清零并立刻 flush。
   * - 「已落盘或已加载」的内容镜像在 EditorNoteSession.baseline 里（跳过无变化的冗余写，
   *   也防止 Web 的 setContent 回灌 change 事件被误判成新编辑而重写一遍）。
   * ⚠️ 切文件 / 新建 / 删除当前文件前必须先 flush 旧文件 —— 否则防抖触发时编辑器已是
   * 新文件内容，却写进旧路径，造成数据损坏（实现见 loadFile / doCreateNote / doDeletePath）。
   */
  private saveTimer: number = -1;
  @State editorDirty: boolean = false;
  @State imagePickerBusy: boolean = false;
  /** v2.14 14.6：拍照模态进行中（左右栏共享一个相机入口状态）。 */
  @State cameraPickerBusy: boolean = false;
  @State saveFeedbackMounted: boolean = false;
  @State saveFeedbackOpacity: number = 0;
  private saveFeedbackTimer: number = -1;
  private saveFeedbackFadeTimer: number = -1;
  private saveFeedbackRevision: number = 0;
  private externalVaultPollTimer: number = -1;
  private externalVaultPolling: boolean = false;
  private externalVaultSnapshotId: string = '';
  private externalVaultSnapshotKey: string = '';
  private externalVaultAccessErrorShown: boolean = false;
  private externalVaultNoteReadErrorKeys: string[] = [];
  private staleSaveNoticeKeys: string[] = [];
  private editorMismatchDialogOpen: boolean = false;
  /** 编辑不一致双栏对照弹窗控制器（v1.70 70.1）：每次触发重建，关闭即置空。 */
  private editorMismatchDiffCtl: CustomDialogController | null = null;
  /** 「以编辑区为准」一次性放行键（v1.70 AC-01）：仅下一次对应栏保存尝试有效，保存结束即清除。 */
  private editorMismatchApprovalKey: string = '';
  private lastDraftRecoveryNoticeKey: string = '';
  /** v2.15 图片工具：requestId → 请求上下文（超分两阶段之间持有增强结果句柄）。 */
  private imageToolContexts: Map<number, ImageToolRequestContext> = new Map();

  /**
   * M3 预览（3.1/3.2）：marked 渲染器跑在 PreviewWebView 里，本页做「编辑 → 预览」联动。
   * - `previewBridge`：内容 / 笔记目录 / 主题下发句柄（就绪前进队列不丢）；
   * - `lastPreviewText`：已推给预览的内容镜像，跳过无变化的重复渲染；
   * - `previewTimer`：联动防抖 500ms —— 编辑器 change 事件（Web 侧已 300ms 防抖）
   *   到达后不立刻拉全量内容过桥，攒 500ms 再一次，避免连续击键反复渲染。
   */
  private previewBridge: PreviewBridge = new PreviewBridge();
  private lastPreviewText: string = '';
  private previewTimer: number = -1;

  /** 对话框控制器：每次拉起重建（传新鲜目标参数），不复用旧实例防参数过期 */
  private createDialogCtl: CustomDialogController | null = null;
  /** v1.81：写作统计独立页的返回视图与焦点返还目标（Appbar 返回 / 系统返回共用）。 */
  private statsReturnView: string = 'note';
  private statsFocusReturnId: string = '';
  /** 冷启动 / 切库后的空闲扫描定时器：统计不进首帧关键路径。 */
  private statsIdleTimer: number = -1;
  private importVaultCtl: CustomDialogController | null = null;
  private restoreImportTriggerFocus: () => void = () => {};
  @State private importVaultDialogBusy: boolean = false;
  private gitSyncBusy: boolean = false;
  private pendingExternalDirectory: ExternalDirectorySelection | null = null;
  /** v1.36 ZIP 导入流程编排（重构分析 1.4 抽取）：暂存解析结果与流程状态在 ZipImportFlow 内部。 */
  private zipImportFlow: ZipImportFlow | null = null;
  private renameDialogCtl: CustomDialogController | null = null;
  private deleteDialogCtl: CustomDialogController | null = null;
  private downgradeDialogCtl: CustomDialogController | null = null;
  private upgradeDialogCtl: CustomDialogController | null = null;
  private createNoteCtl: CustomDialogController | null = null;
  /** v2.79 随手记面板：锁定目标库与按库内存草稿，不持久化、不写日志。 */
  private captureCtl: CustomDialogController | null = null;
  private captureControl: CaptureDialogControl | null = null;
  private captureVaultId: string = '';
  private captureDrafts: Map<string, CaptureDraft> = new Map<string, CaptureDraft>();
  private captureSaving: boolean = false;
  /** 删除确认（文件/目录）对话框 controller（2026-10-18 方案 A 配套） */
  private deletePathCtl: CustomDialogController | null = null;
  /** 回收站永久删除确认 controller（47.3） */
  private purgeTrashCtl: CustomDialogController | null = null;
  /** 清空回收站确认 controller（55.2） */
  private purgeAllTrashCtl: CustomDialogController | null = null;
  /** 回收站条目只读预览 controller（74.2） */
  private trashPreviewCtl: CustomDialogController | null = null;
  /** 版本历史弹窗 controller（v2.17 17.3）：打开时锁定库与路径，随激活栏。 */
  private noteHistoryCtl: CustomDialogController | null = null;
  private noteHistoryVaultId: string = '';
  private noteHistoryRelPath: string = '';
  /** 「与当前一致」比对基线（弹窗 reload 时刷新；session 基线优先，读盘兜底）。 */
  private noteHistoryCompareBase: string = '';
  /** 快照正文缓存（避免「与当前一致」逐行渲染反复读同一文件）。 */
  private noteHistorySnapshotCache: Map<string, string> = new Map();
  /** 格式检查弹窗 controller（v2.65 65.3）：打开时锁定库 / 路径 / 所在栏。 */
  private noteLintCtl: CustomDialogController | null = null;
  private noteLintVaultId: string = '';
  private noteLintRelPath: string = '';
  private noteLintPane: string = '';
  /** 重命名 / 移动对话框 controller（1.6 左滑操作条） */
  private renamePathCtl: CustomDialogController | null = null;
  private movePathCtl: CustomDialogController | null = null;
  /** v1.68 拆分：分享域子组件 API（ShareFlowPanel 挂载后经 onApiReady 回传持有）。 */
  private shareFlowApi: ShareFlowApi | null = null;
  private applicationBackupService: ApplicationBackupService | null = null;
  private applicationDataSnapshotInProgress: boolean = false;

  aboutToAppear(): void {
    // v1.46 46.6 修复真机双重避让时固定了 RESIZE，但 RESIZE 把键盘起落变成一次
    // 全窗口 resize：三栏 + 两个 Web 每次全部重排（中文输入法弹起整页「刷新弹一遍」）。
    // 改 OFFSET_WITH_CARET（since 14 ≤ 24）：窗口尺寸不动、无全页重排，页面上抬由
    // 系统动画完成，且光标变化时系统持续把光标行调整到可见区（真机效果待验收）。
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET_WITH_CARET);
      hilog.info(DOMAIN, TAG, '键盘避让模式固定为 OFFSET_WITH_CARET');
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, '设置键盘避让模式失败，错误码 %{public}d %{public}s', err.code, err.message);
    }
    this.previewBridge.onBlockAnchorChange = (anchor: PreviewBlockAnchor | null): void => {
      this.onBlockAnchorChange('left', anchor);
    };
    this.rightPreviewBridge.onBlockAnchorChange = (anchor: PreviewBlockAnchor | null): void => {
      this.onBlockAnchorChange('right', anchor);
    };
    // v2.49 49.1：图片动作锚点独立通道，与锁块浮条互不污染。
    this.previewBridge.onImageActionAnchorChange = (anchor: PreviewImageActionAnchor | null): void => {
      this.onImageActionAnchorChange('left', anchor);
    };
    this.rightPreviewBridge.onImageActionAnchorChange = (anchor: PreviewImageActionAnchor | null): void => {
      this.onImageActionAnchorChange('right', anchor);
    };
    this.previewBridge.onContentReplacing = (): void => {
      this.onPreviewContentReplacing('left');
    };
    this.rightPreviewBridge.onContentReplacing = (): void => {
      this.onPreviewContentReplacing('right');
    };
    // 冷启动优化 P5（2026-12-09，XT2 insight profile）：小艺入口 / 统计开关 / 屏保
    // 间隔三家 preferences 均非首帧关键状态（默认值 false / defaultIntervalMs，首帧
    // 渲染不读取持久值），其打开 + 读取从首帧关键路径移到空闲任务，见
    // scheduleDeferredPreferenceLoad()。setter 内部各自先 ensure*，晚初始化不影响写。
    this.scheduleDeferredPreferenceLoad();
    this.refreshFromRegistry();
    // v2.15 15.4：文搜图索引同步失败 → RecentError（不阻塞附件落库主链路；不带路径，硬约束 16）。
    VisionIndexSync.setFailureListener((kind: string, code: number): void => {
      this.recordBackgroundFailure('note', 'save', 'unknown', 'completed_with_warning', 'retry', code,
        kind === 'insert' ? '附件图片写入文搜图索引失败，可在下次落库时重建'
          : '附件图片移出文搜图索引失败');
    });
    this.ensureEditorPreferenceStore();
    this.showLineNumbers = (this.editorPreferenceStore as EditorPreferenceStore).showLineNumbers();
    this.followPreviewEnabled = (this.editorPreferenceStore as EditorPreferenceStore).followPreview();
    this.formatDockActions = (this.editorPreferenceStore as EditorPreferenceStore).formatDockActions();
    // P5：vaultStats / screenSaver 两家的打开 + 读取已并入 scheduleDeferredPreferenceLoad()。
    this.ensureEditorExperienceStore();
    this.experienceMode = (this.editorExperienceStore as EditorExperienceStore).load();
    // v2.67：显示主题需在首帧前就位（不等延迟偏好）；EntryAbility 已负责发布有效主题与 setColorMode。
    this.ensureAppThemePreferenceStore();
    this.appThemeMode = (this.appThemePreferenceStore as AppThemePreferenceStore).load();
    AppStorage.setOrCreate(APP_THEME_MODE_STORAGE_KEY, this.appThemeMode);
    this.synchronizePreviewFollowContext();
    this.ensureRecentOpenStore();
    this.refreshRecentOpenPaths();
    this.ensureSplitLayoutStore();
    const splitState = (this.splitLayoutStore as SplitLayoutStore).load();
    this.navigationRatio = splitState.navigationRatio;
    this.contentRatio = splitState.contentRatio;
    this.syncNavigationForBreakpoint();
    this.ensureWorkspaceSessionStore();
    this.pendingWorkspaceSession = (this.workspaceSessionStore as WorkspaceSessionStore).load();
    // Restore the session and read note files while ArkWeb initializes; bridges
    // retain the initial content in memory until their first page is ready.
    void this.initializeWorkspaceSession();
    // 性能修复（2026-11-15）：工作区 Web 延后到首帧提交之后再挂载，
    // 见 WORKSPACE_WEB_MOUNT_DELAY_MS 注释。v2.43：冷启动点击跳过会提前触发同一个
    // 幂等挂载入口（mountWorkspaceWebs），定时器到点与跳过两条路径互不去重失效。
    this.workspaceWebMountTimer = setTimeout((): void => {
      this.workspaceWebMountTimer = -1;
      this.mountWorkspaceWebs();
    }, WORKSPACE_WEB_MOUNT_DELAY_MS);
    this.startExternalVaultPolling();
    this.cleanupZipImportStaging();
    // v2.0 2.0.2：冷启动快捷方式——EntryAbility 的动作可能早于页面挂载就已写进
    // AppStorage（@Watch 不触发），这里兜底消费一次（同 ShareFlowPanel 惯例）。
    const launchShortcutRaw: string = AppStorage.get<string>(LaunchShortcutService.STORAGE_KEY) ?? '';
    if (launchShortcutRaw.length > 0) {
      setTimeout((): void => {
        this.consumeLaunchShortcut();
      }, 0);
    }
    // v1.58 §5：统计缓存的首次扫描排到空闲时机，不进入启动页首帧关键路径。
    this.scheduleIdleStatsRefresh();
    // v2.13 验收反馈：冷启动同样空闲确认库内有无双链（图谱入口显隐）。
    this.scheduleWikiLinkPresenceRefresh();
  }

  /**
   * 工作区 Web 挂载的唯一幂等入口（v2.43）：延迟定时器到点与冷启动点击跳过
   * （StartupMask.onColdStartSkip）都走这里。已挂载则直接返回；跳过路径抢先触发时
   * 清掉未到点的延迟定时器，避免定时器回调二次置位（@State 赋同值虽无副作用，
   * 显式清定时器保证两条路径语义互斥、日志只打一次）。
   * 跳过发生在首帧（启动遮罩）提交之后，不再有 WMS 等可见 Web surface 首帧的问题，
   * 提前挂载只是把 ArkWeb 初始化与 240ms 淡出动画并行，桥接队列补发逻辑不变。
   */
  private mountWorkspaceWebs(): void {
    if (this.workspaceWebsMounted) {
      return;
    }
    if (this.workspaceWebMountTimer >= 0) {
      clearTimeout(this.workspaceWebMountTimer);
      this.workspaceWebMountTimer = -1;
    }
    this.workspaceWebsMounted = true;
    hilog.info(DOMAIN, TAG, '工作区 Web 完成挂载');
  }

  aboutToDisappear(): void {
    if (this.workspaceWebMountTimer >= 0) {
      clearTimeout(this.workspaceWebMountTimer);
      this.workspaceWebMountTimer = -1;
    }
    // P5：回收未执行的空闲偏好加载，避免页面销毁后回填 @State。
    if (this.deferredPreferenceTimer >= 0) {
      clearTimeout(this.deferredPreferenceTimer);
      this.deferredPreferenceTimer = -1;
    }
    this.clearNoteLintTimer('left');
    this.clearNoteLintTimer('right');
    // 让销毁前已发出、尚未返回的正文读取作废（返回后校验请求代次会拒绝回填）。
    this.leftLintSeq += 1;
    this.rightLintSeq += 1;
    // v2.34 34.3/34.6 护栏：页面销毁无条件回收沉浸票，避免系统栏被遗留隐藏。
    this.releaseImmersiveSystemBars();
    this.releaseGraphSystemBars();
    this.handleImageViewerBars(false);
    this.immersivePane = '';
  }

  private async loadAgentKitSlot(): Promise<void> {
    if (this.agentKitUnavailableInSimulator || this.agentKitLoadStarted) {
      return;
    }
    this.agentKitLoadStarted = true;
    try {
      const agentModule: ESObject = await import('../components/AgentKitSlot');
      const getAgentKitSlotBuilder: () => WrappedBuilder<[() => void]> =
        agentModule.getAgentKitSlotBuilder as () => WrappedBuilder<[() => void]>;
      this.agentKitSlotBuilder = getAgentKitSlotBuilder();
    } catch (error) {
      this.agentKitLoadStarted = false;
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '加载 AgentKit 入口失败，错误码 %{public}d', err.code);
    }
  }

  private ensureSplitLayoutStore(): void {
    if (this.splitLayoutStore === null) {
      this.splitLayoutStore = new SplitLayoutStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureEditorPreferenceStore(): void {
    if (this.editorPreferenceStore === null) {
      this.editorPreferenceStore = new EditorPreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureVaultStatsPreferenceStore(): void {
    if (this.vaultStatsPreferenceStore === null) {
      this.vaultStatsPreferenceStore = new VaultStatsPreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureEditorExperienceStore(): void {
    if (this.editorExperienceStore === null) {
      this.editorExperienceStore = new EditorExperienceStore(VaultRegistry.get().abilityContext());
    }
  }

  private async selectEditorExperience(mode: EditorExperienceMode): Promise<void> {
    if (mode === this.experienceMode) {
      return;
    }
    if (this.workspaceOpenRequests > 0) {
      promptAction.showToast({ message: '笔记正在切换，请稍后再切换编辑模式' });
      return;
    }
    if (this.leftComposing || this.rightComposing) {
      promptAction.showToast({ message: '请先完成当前输入，再切换编辑模式' });
      return;
    }
    const targetVaultId: string = this.currentVaultId;
    const targetLeftPath: string = this.currentFilePath;
    const targetRightPath: string = this.rightFilePath;
    const targetLeftRequestId: number = this.leftOpenRequestId;
    const targetRightRequestId: number = this.rightOpenRequestId;
    if (this.experienceMode === 'simple') {
      const syncFailure: string = await this.flushSimplePreviewChanges();
      if (syncFailure.length > 0) {
        promptAction.showToast({ message: '简单模式的正文尚未同步：' + syncFailure + '，编辑模式未更改' });
        return;
      }
    }
    if (this.workspaceOpenRequests > 0 || targetVaultId !== this.currentVaultId ||
      targetLeftPath !== this.currentFilePath || targetRightPath !== this.rightFilePath ||
      targetLeftRequestId !== this.leftOpenRequestId || targetRightRequestId !== this.rightOpenRequestId) {
      promptAction.showToast({ message: '笔记正在切换，请稍后再切换编辑模式' });
      return;
    }
    if (!await this.flushWorkspaceSaves()) {
      if (this.leftComposing || this.rightComposing) {
        promptAction.showToast({ message: '请先完成当前输入，再切换编辑模式' });
      } else {
        promptAction.showToast({ message: '笔记状态尚未就绪，编辑模式未更改' });
      }
      return;
    }
    if (targetVaultId !== this.currentVaultId || targetLeftPath !== this.currentFilePath ||
      targetRightPath !== this.rightFilePath || targetLeftRequestId !== this.leftOpenRequestId ||
      targetRightRequestId !== this.rightOpenRequestId) {
      promptAction.showToast({ message: '笔记正在切换，请稍后再切换编辑模式' });
      return;
    }
    if (this.leftComposing || this.rightComposing) {
      promptAction.showToast({ message: '请先完成当前输入，再切换编辑模式' });
      return;
    }
    this.leftOpenRequestId++;
    this.rightOpenRequestId++;
    this.ensureEditorExperienceStore();
    this.experienceMode = mode;
    // 同步已经收尾（或确认无需同步），清掉标记，避免下次切回简单模式时拿旧标记拦人。
    this.setSimplePreviewDirty('left', false);
    this.setSimplePreviewDirty('right', false);
    void this.refreshPreviewsForExperienceMode();
    void this.refreshSharedEditability();
    if (!(this.editorExperienceStore as EditorExperienceStore).save(mode)) {
      promptAction.showToast({ message: '模式已切换，但偏好保存失败；重启后无法保证保留本次选择' });
    }
  }

  private isCurrentSimplePreviewTarget(pane: string, notePath: string, vaultId: string,
    requestId: number): boolean {
    return pane === 'right'
      ? this.isCurrentRightOpenTarget(notePath, vaultId, requestId)
      : this.isCurrentLeftOpenTarget(notePath, vaultId, requestId);
  }

  private async commitSimplePreviewContent(pane: string, content: string, vaultId: string,
    notePath: string, requestId: number): Promise<boolean> {
    if (this.experienceMode !== 'simple' || vaultId.length === 0 || notePath.length === 0 ||
      !this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
      return false;
    }
    const editor = this.editorBridgeForPane(pane);
    // 预览回写必须对着「本会话记录的那次加载」：会话缺失/路径不符 → 拒绝，
    // 防止预览内容被回写进另一篇笔记的编辑器正文（跨笔记串写防线，见 EditorNoteSession）。
    const session: EditorNoteSession | null = pane === 'right' ? this.rightSession : this.leftSession;
    if (session === null || !session.isFor(vaultId, notePath)) {
      return false;
    }
    // 编辑器当前内容只用于「内容没变就跳过回写」这一个优化：
    // 拿不到（页面不可见时 ArkWeb 可能不回内容）不该判成同步失败，直接按有差异走回写。
    let hasCurrent: boolean = false;
    let current: string = '';
    let currentRevision: number = -1;
    try {
      const snapshot: EditorSnapshot = await editor.getContentSnapshot();
      current = snapshot.text;
      currentRevision = snapshot.revision;
      hasCurrent = true;
    } catch {
      hilog.warn(DOMAIN, TAG, '读取编辑器内容失败，按有差异处理预览回写');
    }
    if (this.experienceMode !== 'simple' ||
      !this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
      return false;
    }
    if (hasCurrent && currentRevision !== session.revision) {
      // 编辑器持有的正文不属于会话记录的加载代次（加载被取代/撕裂）——拒绝回写。
      return false;
    }
    if (hasCurrent && current === content) {
      this.setSimplePreviewDirty(pane, false);
      return true;
    }
    await editor.replaceContentFromPreview(content);
    if (this.experienceMode !== 'simple' ||
      !this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
      return false;
    }
    this.setSimplePreviewDirty(pane, false);
    this.resetSaveFeedback();
    WorkspaceEditGuard.mark(pane, vaultId, notePath);
    this.applyNoteLintContent(pane, vaultId, notePath, content);
    if (pane === 'right') {
      this.rightEditorDirty = true;
      this.rightEditorLen = content.length;
      this.scheduleRightSave();
      void this.syncRightContentToLeft();
    } else {
      this.editorDirty = true;
      this.editorLen = content.length;
      this.scheduleSave();
      void this.syncLeftContentToRight();
    }
    return true;
  }

  private setSimplePreviewDirty(pane: string, dirty: boolean): void {
    if (pane === 'right') {
      this.rightSimplePreviewDirty = dirty;
    } else {
      this.leftSimplePreviewDirty = dirty;
    }
  }

  private simplePreviewDirty(pane: string): boolean {
    return pane === 'right' ? this.rightSimplePreviewDirty : this.leftSimplePreviewDirty;
  }

  /**
   * 把预览里最后一次（可能还在防抖里没上报的）编辑回写进编辑器源码。
   * @returns 空串＝同步完成；非空＝失败原因，直接进 toast，用户能看出卡在哪一栏哪一步。
   */
  private async flushSimplePreviewPane(pane: string): Promise<string> {
    const label: string = pane === 'right' ? '右栏' : '左栏';
    const notePath: string = this.paneFilePath(pane);
    if (notePath.length === 0) {
      return '';
    }
    const vaultId: string = this.currentVaultId;
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
      return label + '笔记目标已变化';
    }
    if (!this.simplePreviewEditable(pane)) {
      return '';
    }
    const preview: PreviewBridge = this.previewBridgeForPane(pane);
    if (!preview.ready) {
      await waitForPreviewReady(preview);
      if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
        return label + '笔记目标已变化';
      }
    }
    if (!preview.ready) {
      return this.simplePreviewDirty(pane) ? label + '预览尚未就绪，未能同步正文' : '';
    }
    const dirty: boolean = this.simplePreviewDirty(pane);
    try {
      await (pane === 'right' ? this.rightSimplePreviewCommit : this.leftSimplePreviewCommit);
      if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
        return label + '笔记目标已变化';
      }
      let content: string = '';
      try {
        content = await preview.requestEditableContent();
      } catch {
        if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
          return label + '笔记目标已变化';
        }
        hilog.warn(DOMAIN, TAG, '%{public}s预览未回传正文', label);
        return dirty ? label + '预览未回传正文（页面可能不可见）' : '';
      }
      if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
        return label + '笔记目标已变化';
      }
      if (!await this.commitSimplePreviewContent(pane, content, vaultId, notePath, requestId)) {
        return label + '正文回写编辑器失败';
      }
      return this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)
        ? '' : label + '笔记目标已变化';
    } catch (error) {
      if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
        return label + '笔记目标已变化';
      }
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '%{public}s预览同步异常，错误码 %{public}d', label, err?.code ?? -1);
      return label + '预览同步异常（code=' + (err?.code ?? -1).toString() + '）';
    }
  }

  private async flushSimplePreviewChanges(): Promise<string> {
    for (const pane of ['left', 'right']) {
      const error: string = await this.flushSimplePreviewPane(pane);
      if (error.length > 0) {
        return error;
      }
    }
    return '';
  }

  private handleSimplePreviewEdit(pane: string, content: string): void {
    const vaultId: string = this.currentVaultId;
    const notePath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    if (this.experienceMode !== 'simple' || this.workspaceOpenRequests > 0 || notePath.length === 0 ||
      !this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId)) {
      return;
    }
    this.setSimplePreviewDirty(pane, true);
    const previous = pane === 'right' ? this.rightSimplePreviewCommit : this.leftSimplePreviewCommit;
    const next = previous.then(async (): Promise<void> => {
      await this.commitSimplePreviewContent(pane, content, vaultId, notePath, requestId);
    }).catch((): void => {
      hilog.warn(DOMAIN, TAG, '简单模式正文同步失败');
    });
    if (pane === 'right') {
      this.rightSimplePreviewCommit = next;
    } else {
      this.leftSimplePreviewCommit = next;
    }
  }

  private async refreshPreviewsForExperienceMode(): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const leftPath: string = this.currentFilePath;
    const rightPath: string = this.rightFilePath;
    const leftRequestId: number = this.leftOpenRequestId;
    const rightRequestId: number = this.rightOpenRequestId;
    if (leftPath.length > 0 && this.editorBridge.ready) {
      try {
        const content: string = await this.editorBridge.getContent();
        if (this.isCurrentLeftOpenTarget(leftPath, vaultId, leftRequestId)) {
          this.pushPreview(content, true);
        }
      } catch {
        hilog.warn(DOMAIN, TAG, '切换编辑模式后刷新左侧预览失败');
      }
    }
    if (rightPath.length > 0 && this.rightEditorBridge.ready) {
      try {
        const content: string = await this.rightEditorBridge.getContent();
        if (this.isCurrentRightOpenTarget(rightPath, vaultId, rightRequestId)) {
          this.pushRightPreview(content, true);
        }
      } catch {
        hilog.warn(DOMAIN, TAG, '切换编辑模式后刷新右侧预览失败');
      }
    }
  }

  private setShowLineNumbers(show: boolean): void {
    this.showLineNumbers = show;
    this.ensureEditorPreferenceStore();
    (this.editorPreferenceStore as EditorPreferenceStore).saveShowLineNumbers(show);
  }

  private setStatsEnabled(enabled: boolean): void {
    this.statsEnabled = enabled;
    this.ensureVaultStatsPreferenceStore();
    (this.vaultStatsPreferenceStore as VaultStatsPreferenceStore).saveStatsEnabled(enabled);
    if (!enabled) {
      // 关闭时丢弃进行中的统计数据，避免菜单、Agent 引用栏或弹窗引用过期结果。
      this.vaultStatsModel = emptyStatsModel();
      this.vaultStatsScanning = false;
      this.vaultStatsFailed = false;
    } else {
      // 开启时立即排一次空闲扫描，菜单与 Agent 引用栏无需等冷启动或切库即有数。
      this.scheduleIdleStatsRefresh();
    }
  }

  // ===== v2.38 云空间特性开关（运行时配置，preferences 持久化）=====

  private ensureCloudFeaturePreferenceStore(): void {
    if (this.cloudFeaturePreferenceStore === null) {
      this.cloudFeaturePreferenceStore =
        new CloudFeaturePreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  /**
   * 设置页开关回调：持久化 + 同步 CloudFeature 模块态 + 刷新 UI 镜像。
   * 关闭时若云同步服务已懒装配，拆订阅并释放，保证关闭态零回调、零设备端口常驻。
   */
  private setCloudSyncFeatureEnabled(enabled: boolean): void {
    this.ensureCloudFeaturePreferenceStore();
    (this.cloudFeaturePreferenceStore as CloudFeaturePreferenceStore).saveCloudSyncEnabled(enabled);
    setCloudSyncFeatureEnabled(enabled);
    this.cloudFeatureOn = enabled;
    if (!enabled) {
      if (this.cloudService !== null) {
        this.cloudService.detach();
        this.cloudService = null;
      }
      this.migrationService = null;
      this.migrationPendingIds = [];
      this.migrationPendingDirections = [];
    }
    if (enabled) {
      // 用户 m07424：系统侧应用级云同步开关无代开 API，打开应用内开关后必须主动带路，
      // 直接跳转系统云空间，不让用户自己猜入口；跳转失败由降级链 toast 手动路径。
      void this.openSystemCloudSettings();
    }
  }

  private ensureScreenSaverPreferenceStore(): void {
    if (this.screenSaverPreferenceStore === null) {
      this.screenSaverPreferenceStore = new ScreenSaverPreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureAppThemePreferenceStore(): void {
    if (this.appThemePreferenceStore === null) {
      this.appThemePreferenceStore = new AppThemePreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  /** 读取系统真实明暗（api_notes BA1）；外观服务异常时用最近一次已记录值兜底。 */
  private currentSystemTheme(): AppTheme {
    const tracked: AppTheme | undefined = AppStorage.get<AppTheme>(APP_SYSTEM_THEME_STORAGE_KEY);
    if (tracked === 'light' || tracked === 'dark') {
      return readSystemAppTheme(tracked);
    }
    return readSystemAppTheme('light');
  }

  /** 把三态偏好应用到应用级颜色模式；失败返回 false，由调用方给出可恢复提示。 */
  private applyAppThemeColorMode(mode: AppThemeMode): boolean {
    try {
      VaultRegistry.get().abilityContext().getApplicationContext().setColorMode(colorModeForAppThemeMode(mode));
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '应用显示主题失败 code=%{public}d', err.code);
      return false;
    }
  }

  /**
   * v2.67：设置页选择显示主题。先更新有效主题（Web 主题 / 资源限定词即时跟随），
   * 再调用 setColorMode；持久化失败不回滚当前会话，但明确提示重启后的不确定性。
   */
  private setAppThemeMode(mode: AppThemeMode): void {
    if (normalizeAppThemeMode(mode) !== mode || mode === this.appThemeMode) {
      return;
    }
    this.ensureAppThemePreferenceStore();
    const saved: boolean = (this.appThemePreferenceStore as AppThemePreferenceStore).save(mode);
    this.appThemeMode = mode;
    const systemTheme: AppTheme = this.currentSystemTheme();
    AppStorage.setOrCreate(APP_THEME_MODE_STORAGE_KEY, mode);
    AppStorage.setOrCreate(APP_SYSTEM_THEME_STORAGE_KEY, systemTheme);
    AppStorage.setOrCreate('appTheme', resolveAppThemeForMode(mode, systemTheme));
    const applied: boolean = this.applyAppThemeColorMode(mode);
    let message: string = '';
    if (!saved && !applied) {
      message = '显示主题已切换，但偏好保存和系统主题应用失败；重启后可能无法保留本次选择。';
    } else if (!saved) {
      message = '显示主题已切换，但偏好保存失败；重启后无法保证保留本次选择。';
    } else if (!applied) {
      message = '显示主题已切换，但系统主题应用失败；如界面未变化，请重试或重启应用。';
    }
    if (message.length > 0) {
      promptAction.showToast({ message });
    }
  }

  private ensureXiaoyiEntryPreferenceStore(): void {
    if (this.xiaoyiEntryPreferenceStore === null) {
      this.xiaoyiEntryPreferenceStore = new XiaoyiEntryPreferenceStore(VaultRegistry.get().abilityContext());
    }
  }

  /**
   * 冷启动优化 P5：把小艺入口、统计开关、屏保间隔三家 preferences 的打开 + 首读
   * 排到首帧提交后的空闲任务（setTimeout 0，与 workspaceWebMountTimer 同一惯例）。
   * 三者首帧都有安全默认值（false / false / ScreenSaver.defaultIntervalMs），且
   * 持久值只在设置面板、统计扫描、屏保等用户进入后的路径消费，晚一拍不影响首帧；
   * 各家 setter 先 ensure* 再写，用户在空闲任务前改设置也不会落到 null store。
   * 读得小艺入口开启后再按需动态加载 AgentKitSlot（原 aboutToAppear 行为平移）。
   */
  private scheduleDeferredPreferenceLoad(): void {
    if (this.deferredPreferenceTimer >= 0) {
      clearTimeout(this.deferredPreferenceTimer);
    }
    this.deferredPreferenceTimer = setTimeout((): void => {
      this.deferredPreferenceTimer = -1;
      this.ensureXiaoyiEntryPreferenceStore();
      this.showXiaoyiDialogEntry = (this.xiaoyiEntryPreferenceStore as XiaoyiEntryPreferenceStore).load();
      if (this.showXiaoyiDialogEntry) {
        void this.loadAgentKitSlot();
      }
      this.ensureVaultStatsPreferenceStore();
      this.statsEnabled = (this.vaultStatsPreferenceStore as VaultStatsPreferenceStore).statsEnabled();
      // v2.38 云特性开关：读偏好 → 注入 CloudFeature 模块态 → 同步 UI 镜像（默认 false 安全缺省）。
      this.ensureCloudFeaturePreferenceStore();
      const cloudEnabled: boolean =
        (this.cloudFeaturePreferenceStore as CloudFeaturePreferenceStore).cloudSyncEnabled();
      setCloudSyncFeatureEnabled(cloudEnabled);
      this.cloudFeatureOn = cloudEnabled;
      this.ensureScreenSaverPreferenceStore();
      this.screenSaverIntervalMs = (this.screenSaverPreferenceStore as ScreenSaverPreferenceStore).intervalMs();
      // statsEnabled 在空闲任务才确定：若为开启，此时补排首次统计扫描（原本在
      // aboutToAppear 尾部的 scheduleIdleStatsRefresh 因默认 false 直接 return）。
      if (this.statsEnabled) {
        this.scheduleIdleStatsRefresh();
      }
    }, 0);
  }

  private setShowXiaoyiDialogEntry(show: boolean): void {
    this.ensureXiaoyiEntryPreferenceStore();
    if (!(this.xiaoyiEntryPreferenceStore as XiaoyiEntryPreferenceStore).save(show)) {
      promptAction.showToast({ message: '小艺入口设置保存失败，当前状态未更改。' });
      return;
    }
    this.showXiaoyiDialogEntry = show;
    if (show) {
      void this.loadAgentKitSlot();
    }
  }

  /** v1.65 65.1：右上角菜单进入屏保 / 台历；工作区保持挂载，只叠一层全屏覆盖。 */
  private openScreenSaver(): void {
    this.screenSaverOpen = true;
  }

  /** 组件淡出完成后回调：卸载覆盖层并回到笔记工作区。 */
  private closeScreenSaver(): void {
    this.screenSaverOpen = false;
    this.topView = 'note';
  }

  private setScreenSaverInterval(ms: number): void {
    if (!ScreenSaver.isValidInterval(ms)) {
      return;
    }
    this.screenSaverIntervalMs = ms;
    this.ensureScreenSaverPreferenceStore();
    (this.screenSaverPreferenceStore as ScreenSaverPreferenceStore).saveIntervalMs(ms);
  }

  private currentPreviewFollowPair(): PreviewFollowPair | null {
    return resolvePreviewFollowPair({
      topView: this.topView,
      vaultId: this.currentVaultId,
      leftPath: this.currentFilePath,
      rightPath: this.rightFilePath,
      leftEditing: this.smMode === 'edit',
      rightEditing: this.rightEditing,
      bothPanesVisible: this.experienceMode === 'professional' &&
        !this.isSingleScreenLayout() && this.isReferenceShown()
    });
  }

  private previewBridgeForPane(pane: string): PreviewBridge {
    return pane === 'right' ? this.rightPreviewBridge : this.previewBridge;
  }

  private editorBridgeForPane(pane: string): EditorBridge {
    return pane === 'right' ? this.rightEditorBridge : this.editorBridge;
  }

  private synchronizePreviewFollowContext(): PreviewFollowPair | null {
    const pair: PreviewFollowPair | null = this.currentPreviewFollowPair();
    if (!this.followPreviewEnabled || pair === null) {
      if (this.previewFollowPane.length > 0) {
        this.previewBridgeForPane(this.previewFollowPane).cancelSourceFollow();
      }
      this.previewFollowPairKey = '';
      this.previewFollowPane = '';
      return null;
    }
    if (pair.key !== this.previewFollowPairKey) {
      if (this.previewFollowPane.length > 0) {
        this.previewBridgeForPane(this.previewFollowPane).cancelSourceFollow();
      }
      this.previewBridgeForPane(pair.previewPane).cancelSourceFollow();
      this.previewFollowPairKey = pair.key;
      this.previewFollowPane = pair.previewPane;
      this.editorBridgeForPane(pair.sourcePane).reportVisibleSourceAnchor();
    }
    return pair;
  }

  private handlePreviewFollowSourceScroll(pane: string, anchor: PreviewFollowAnchor): void {
    const pair: PreviewFollowPair | null = this.synchronizePreviewFollowContext();
    if (pair === null || pair.sourcePane !== pane) {
      return;
    }
    this.previewBridgeForPane(pair.previewPane).expandHeadingFoldsForLine(anchor.line);
    this.previewBridgeForPane(pair.previewPane).scrollToSourceLine(anchor);
  }

  private setPreviewFollowEnabled(enabled: boolean): void {
    this.followPreviewEnabled = enabled;
    this.ensureEditorPreferenceStore();
    (this.editorPreferenceStore as EditorPreferenceStore).saveFollowPreview(enabled);
    this.synchronizePreviewFollowContext();
  }

  // ── v2.36 格式栏按钮自定义：设置页只操作完整七行（ALL_FORMAT_DOCK_ACTIONS 顺序），
  //    持久化与格式栏渲染只持「可见且有序」序列；显隐切换不改可见项相对顺序。 ──

  /** 显隐切换：序列计算外移 FormatDockPolicy，null = 已在序列中无变化、不保存。 */
  private setFormatDockActionVisible(id: FormatDockActionId, visible: boolean): void {
    const next: FormatDockActionId[] | null =
      toggleFormatDockActionVisibility(this.formatDockActions, id, visible);
    if (next === null) {
      return;
    }
    this.saveFormatDockActions(next);
  }

  /**
   * v2.39 拖拽重排：ForEach.onMove 回调原始/目标索引（索引与可见有序序列同源），
   * 纯函数 splice 出新序列后走统一保存；越界 / 同位由 Policy 兜底。
   */
  private reorderFormatDockAction(from: number, to: number): void {
    const next: FormatDockActionId[] =
      reorderFormatDockActions(this.formatDockActions, from, to) as FormatDockActionId[];
    this.saveFormatDockActions(next);
  }

  /** 恢复出厂：七颗全显示且按默认序列。 */
  private resetFormatDockActions(): void {
    this.saveFormatDockActions(DEFAULT_FORMAT_DOCK_ACTIONS.slice());
  }

  private saveFormatDockActions(actions: FormatDockActionId[]): void {
    const normalized: FormatDockActionId[] = normalizeFormatDockActions(actions);
    this.formatDockActions = normalized;
    this.ensureEditorPreferenceStore();
    (this.editorPreferenceStore as EditorPreferenceStore).saveFormatDockActions(normalized);
  }

  private shouldShowPreviewFollowToggle(pane: string): boolean {
    const pair: PreviewFollowPair | null = this.currentPreviewFollowPair();
    return pair !== null && pair.previewPane === pane;
  }

  private ensureWorkspaceSessionStore(): void {
    if (this.workspaceSessionStore === null) {
      this.workspaceSessionStore = new WorkspaceSessionStore(VaultRegistry.get().abilityContext());
    }
  }

  /** 页面出现时先恢复会话与笔记；可见 Web 面板就绪后再揭示首屏。 */
  private async initializeWorkspaceSession(): Promise<void> {
    if (this.workspaceSessionRestoreStarted) {
      return;
    }
    this.workspaceSessionRestoreStarted = true;
    try {
      const session: WorkspaceSession | null = this.pendingWorkspaceSession;
      if (session === null) {
        const registry: VaultRegistry = VaultRegistry.get();
        const initialNotePath: string = registry.firstInstallNotePath();
        if (initialNotePath.length > 0 && registry.currentId() === SAMPLE_VAULT_ID) {
          this.currentFilePath = initialNotePath;
          if (await this.readAndPush(initialNotePath)) {
            if (this.flushWorkspaceSessionSave()) {
              registry.markFirstInstallNoteOpened();
            }
          } else {
            this.currentFilePath = '';
            await this.readAndPush('');
          }
          return;
        }
        await this.readAndPush(this.currentFilePath);
        return;
      }

      this.workspaceSessionRestoring = true;
      this.workspaceSessionSavingEnabled = false;
      let leftOpened: boolean = false;
      let rightOpened: boolean = false;
      try {
        const registry: VaultRegistry = VaultRegistry.get();
        const hasVault: boolean = registry.list().some((entry: VaultEntry): boolean => entry.id === session.vaultId);
        if (!hasVault) {
          this.rightPaneIntentionallyEmpty = false;
          leftOpened = await restoreWorkspacePane('', async (path: string): Promise<boolean> =>
            await this.readAndPush(path, false), async (): Promise<void> => {
              this.currentFilePath = '';
              await this.readAndPush('', false);
            });
          rightOpened = await restoreWorkspacePane('', async (path: string): Promise<boolean> =>
            await this.readRightAndPush(path), async (): Promise<void> => {
              this.rightFilePath = '';
              await this.readRightAndPush('');
            });
          return;
        }
        if (registry.currentId() !== session.vaultId) {
          registry.setCurrent(session.vaultId);
          this.refreshFromRegistry();
        }

        const opened: boolean = await this.applyWorkspaceSession(session);
        leftOpened = opened;
        rightOpened = opened;
      } catch (error) {
        leftOpened = false;
        rightOpened = false;
      this.currentFilePath = '';
      this.rightFilePath = '';
      // v2.21 21.2：切库即关两栏图片视图（图片态不跨库，需求文档 §3 21.2 生命周期）。
      this.leftImageRelPath = '';
      this.rightImageRelPath = '';
      this.rightPaneIntentionallyEmpty = false;
        this.sidebarTab = 'files';
        this.pendingRestoredChapterOffset = -1;
        this.leftSession = null;
        this.rightSession = null;
        await restoreWorkspacePane('', async (path: string): Promise<boolean> =>
          await this.readAndPush(path, false), async (): Promise<void> => {
            await this.readAndPush('', false);
          });
        await restoreWorkspacePane('', async (path: string): Promise<boolean> =>
          await this.readRightAndPush(path), async (): Promise<void> => {
            await this.readRightAndPush('');
          });
      } finally {
        this.workspaceSessionRestoring = false;
        this.workspaceSessionSavingEnabled = leftOpened || rightOpened;
        if (this.workspaceSessionSavingEnabled) {
          this.scheduleWorkspaceSessionSave();
        }
      }
    } finally {
      try {
        await this.waitForInitialWorkspaceSurfaces();
      } catch (error) {
        // 首屏恢复不能因某个可见 Web 面板异常而永久停在启动遮罩下。
      }
      this.navigationAnimationsEnabled = true;
      this.workspaceInitialRenderReady = true;
      // v2.93：首屏恢复完成后再补完上次已提交但未收尾的迁移，避免与启动读盘竞争。
      void this.sweepCommittedMigrations();
    }
  }

  /**
   * 会话恢复主体（冷启动与切库共用，v1.47 47.4 抽取）：按快照还原工作区状态与
   * 左右栏笔记，含单屏可见栏过滤、滚动位置与章节选择。调用方需置
   * workspaceSessionRestoring = true 包裹，结束后自行恢复保存开关。
   */
  private async applyWorkspaceSession(session: WorkspaceSession): Promise<boolean> {
    const registry: VaultRegistry = VaultRegistry.get();
    const validPaths: string[] = FileTree.allNotesOf(registry.accessFor(session.vaultId));
    const desiredPaths = workspaceSessionPaths(session, this.isSingleScreenLayout(), validPaths);
    const leftPath: string = desiredPaths.leftPath;
    const rightPath: string = desiredPaths.rightPath;

    this.referenceVisible = session.referenceVisible;
    this.focused = session.focused;
    this.setSidebarCollapsed(session.sidebarCollapsed);
    this.setDrawerOpen(this.breakpoint === Breakpoint.SM && session.drawerOpen);
    this.smMode = session.leftMode;
    this.rightEditing = session.rightEditing;
    this.activePane = session.activePane;
    this.rightPaneIntentionallyEmpty = session.rightPaneIntentionallyEmpty;
    this.sidebarTab = session.sidebarTab;
    this.selectedChapterIndex = -1;
    this.chapterPath = '';
    this.pendingRestoredChapterOffset = session.selectedChapterOffset;
    this.currentFilePath = leftPath;
    this.rightFilePath = rightPath;
    this.leftSession = null;
    this.rightSession = null;
    this.leftEditorScrollTop = session.leftEditorScrollTop;
    this.leftPreviewScrollTop = session.leftPreviewScrollTop;
    this.rightEditorScrollTop = session.rightEditorScrollTop;
    this.rightPreviewScrollTop = session.rightPreviewScrollTop;
    if (this.isSingleScreenLayout()) {
      if (session.activePane === 'right') {
        this.leftEditorScrollTop = 0;
        this.leftPreviewScrollTop = 0;
      } else {
        this.rightEditorScrollTop = 0;
        this.rightPreviewScrollTop = 0;
      }
    }

    const leftOpened: boolean = await restoreWorkspacePane(leftPath,
      async (path: string): Promise<boolean> => await this.readAndPush(path, false),
      async (): Promise<void> => {
        this.currentFilePath = '';
        await this.readAndPush('', false);
      });
    const rightOpened: boolean = await restoreWorkspacePane(rightPath,
      async (path: string): Promise<boolean> => await this.readRightAndPush(path),
      async (): Promise<void> => {
        this.rightFilePath = '';
        await this.readRightAndPush('');
      });
    this.restoreWorkspaceScrollPositions();
    this.applyRestoredChapterSelection();
    return leftOpened || rightOpened;
  }

  private async waitForInitialWorkspaceSurfaces(): Promise<void> {
    // 2026-11-15 冷启动优化（trace：双 WebView 拖住启动遮罩 ready）：只等
    // active pane 的 surface；active pane 不可见时回退到 left→right，两个
    // pane 都不可见则立即放行。
    let pane: string = this.activePane;
    if (!this.notePaneVisible(pane)) {
      pane = this.notePaneVisible('left') ? 'left' : 'right';
      if (!this.notePaneVisible(pane)) {
        return;
      }
    }
    if (pane === 'left') {
      await (this.experienceMode === 'simple'
        ? this.previewBridge.waitUntilReady()
        : this.smMode === 'edit' ? this.editorBridge.waitUntilReady() : this.previewBridge.waitUntilReady());
    } else {
      await (this.experienceMode === 'simple'
        ? this.rightPreviewBridge.waitUntilReady()
        : this.rightEditing ? this.rightEditorBridge.waitUntilReady() : this.rightPreviewBridge.waitUntilReady());
    }
  }

  private handleInitialWorkspaceSurfaceError(pane: string, surface: string): void {
    if (this.workspaceInitialRenderReady || !this.notePaneVisible(pane)) {
      return;
    }
    const expectedSurface: string = pane === 'right'
      ? (this.experienceMode === 'simple' || !this.rightEditing ? 'preview' : 'edit')
      : (this.experienceMode === 'simple' || this.smMode === 'preview' ? 'preview' : 'edit');
    if (surface !== expectedSurface) {
      return;
    }
    // A visible Web error also starts restoration so the normal gate can
    // resolve this failed surface and wait for any other visible pane.
    if (!this.workspaceSessionRestoreStarted) {
      void this.initializeWorkspaceSession();
    }
  }

  private restoreWorkspaceScrollPositions(): void {
    let restoreFailed: boolean = false;
    try {
      this.editorBridge.restoreScrollTop(this.leftEditorScrollTop);
      this.previewBridge.restoreScrollTop(this.leftPreviewScrollTop);
    } catch (error) {
      restoreFailed = true;
      hilog.warn(DOMAIN, TAG, '恢复左栏滚动位置失败');
    }
    try {
      this.rightEditorBridge.restoreScrollTop(this.rightEditorScrollTop);
      this.rightPreviewBridge.restoreScrollTop(this.rightPreviewScrollTop);
    } catch (error) {
      restoreFailed = true;
      hilog.warn(DOMAIN, TAG, '恢复右栏滚动位置失败');
    }
    if (restoreFailed) {
      this.recordBackgroundFailure('workspace', 'restore', 'unknown', 'completed_with_warning',
        'check_status');
    }
  }

  private applyRestoredChapterSelection(): void {
    const path: string = this.activeFilePath();
    if (path.length === 0) {
      this.pendingRestoredChapterOffset = -1;
      this.selectedChapterIndex = -1;
      this.sidebarTab = 'files';
      return;
    }
    if (this.chapterPath !== path) {
      return;
    }
    if (this.pendingRestoredChapterOffset >= 0) {
      this.selectedChapterIndex = -1;
      for (let i: number = 0; i < this.chapterEntries.length; i++) {
        if (this.chapterEntries[i].offset === this.pendingRestoredChapterOffset) {
          this.selectedChapterIndex = this.chapterEntries[i].index;
          break;
        }
      }
      this.pendingRestoredChapterOffset = -1;
    }
    if (this.sidebarTab === 'chapters' && this.chapterEntries.length === 0) {
      this.sidebarTab = 'files';
    }
  }

  private updateWorkspaceScroll(pane: string, mode: string, top: number): void {
    if (this.workspaceSessionRestoring) {
      return;
    }
    const safeTop: number = Number.isFinite(top) ? Math.max(0, top) : 0;
    if (pane === 'right') {
      if (mode === 'edit') {
        this.rightEditorScrollTop = safeTop;
        this.rightEditorBridge.rememberScrollTop(safeTop);
      } else {
        this.rightPreviewScrollTop = safeTop;
        this.rightPreviewBridge.rememberScrollTop(safeTop);
      }
    } else if (mode === 'edit') {
      this.leftEditorScrollTop = safeTop;
      this.editorBridge.rememberScrollTop(safeTop);
    } else {
      this.leftPreviewScrollTop = safeTop;
      this.previewBridge.rememberScrollTop(safeTop);
    }
    this.scheduleWorkspaceSessionSave();
  }

  private scheduleWorkspaceSessionSave(): void {
    if (this.applicationDataSnapshotInProgress || !this.workspaceSessionSavingEnabled ||
      this.workspaceSessionRestoring || this.topView !== 'note' ||
      this.workspaceOpenRequests > 0 || this.currentVaultId.length === 0) {
      return;
    }
    if (this.workspaceSessionSaveTimer !== -1) {
      clearTimeout(this.workspaceSessionSaveTimer);
    }
    this.workspaceSessionSaveTimer = setTimeout((): void => {
      this.workspaceSessionSaveTimer = -1;
      this.saveWorkspaceSessionNow();
    }, 450);
  }

  private flushWorkspaceSessionSave(force: boolean = false): boolean {
    if (this.applicationDataSnapshotInProgress) {
      return false;
    }
    if (this.workspaceSessionSaveTimer !== -1) {
      clearTimeout(this.workspaceSessionSaveTimer);
      this.workspaceSessionSaveTimer = -1;
    }
    return this.saveWorkspaceSessionNow(force);
  }

  private stopWorkspaceSessionSaving(): void {
    this.workspaceSessionSavingEnabled = false;
    if (this.workspaceSessionSaveTimer !== -1) {
      clearTimeout(this.workspaceSessionSaveTimer);
      this.workspaceSessionSaveTimer = -1;
    }
  }

  private saveWorkspaceSessionNow(force: boolean = false): boolean {
    if (this.applicationDataSnapshotInProgress || !this.workspaceSessionSavingEnabled ||
      this.workspaceSessionRestoring || (!force && this.topView !== 'note') ||
      this.workspaceOpenRequests > 0 || this.currentVaultId.length === 0) {
      return false;
    }
    const chapterOffset: number = this.chapterPath === this.activeFilePath() && this.selectedChapterIndex >= 0 &&
      this.selectedChapterIndex < this.chapterEntries.length
      ? this.chapterEntries[this.selectedChapterIndex].offset : -1;
    const session: WorkspaceSession = {
      schemaVersion: 1,
      vaultId: this.currentVaultId,
      leftPath: this.leftSession !== null ? this.leftSession.path : '',
      rightPath: this.rightSession !== null ? this.rightSession.path : '',
      leftMode: this.smMode,
      rightEditing: this.rightEditing,
      activePane: this.activePane,
      rightPaneIntentionallyEmpty: this.rightPaneIntentionallyEmpty,
      referenceVisible: this.referenceVisible,
      sidebarCollapsed: this.sidebarCollapsed,
      drawerOpen: this.drawerOpen,
      focused: this.focused,
      sidebarTab: this.sidebarTab,
      selectedChapterOffset: chapterOffset,
      leftEditorScrollTop: this.leftEditorScrollTop,
      leftPreviewScrollTop: this.leftPreviewScrollTop,
      rightEditorScrollTop: this.rightEditorScrollTop,
      rightPreviewScrollTop: this.rightPreviewScrollTop
    };
    this.ensureWorkspaceSessionStore();
    const saved: boolean = (this.workspaceSessionStore as WorkspaceSessionStore).save(session);
    if (saved) {
      this.workspaceSessionSaveFailureRecorded = false;
    } else {
      hilog.warn(DOMAIN, TAG, '工作区会话保存失败');
      if (!this.workspaceSessionSaveFailureRecorded) {
        this.workspaceSessionSaveFailureRecorded = true;
        this.recordBackgroundFailure('workspace', 'save', 'storage_failure', 'not_completed', 'check_status');
      }
    }
    return saved;
  }

  private isSingleLandscape(): boolean {
    return isSingleLandscapeWindow(this.windowWidthVp, this.windowHeightVp);
  }

  private workspaceGutter(): number {
    if (this.breakpoint === Breakpoint.SM || (this.windowHeightVp > 0 && this.windowHeightVp < 480)) {
      return Space.s2;
    }
    return this.breakpoint === Breakpoint.MD ? Space.s3 : Space.s5;
  }

  private appbarHeightVp(): number {
    return this.breakpoint === Breakpoint.SM || (this.windowHeightVp > 0 && this.windowHeightVp < 480)
      ? Size.appbarH : Size.appbarWideH;
  }

  private isSingleScreenLayout(): boolean {
    return this.breakpoint === Breakpoint.SM || this.isSingleLandscape();
  }

  private noteNavigationWidth(): number {
    const contentPanes: number = this.breakpoint === Breakpoint.LG && !this.isSingleLandscape() ? 2 : 1;
    const ratio: number = this.navigationRatio < 0 && this.breakpoint === Breakpoint.MD
      ? 0.38 : this.navigationRatio;
    return navigationWidth(this.windowWidthVp, ratio, contentPanes, 0,
      this.fontSizeScale, this.contentRatio);
  }

  private drawerNavigationWidth(): number {
    return Math.min(Size.drawerW, this.windowWidthVp);
  }

  private agentNavigationWidth(): number {
    return navigationWidth(this.windowWidthVp, this.navigationRatio, 1, 1, this.fontSizeScale);
  }

  private noteContentWidth(): number {
    if (typeof this.presentationPane === 'string' && this.presentationPane.length > 0) {
      return this.windowWidthVp;
    }
    const progress: number = this.noteNavigationProgress();
    const navWidth: number = this.noteNavigationWidth() * progress;
    return Math.max(0, this.windowWidthVp - navWidth);
  }

  /**
   * v2.71 71.1：小艺 Agent 槽位宽度预算（vp）。系统 FunctionComponent 不会按原型胶囊收紧，
   * 三屏都会把 Git 同步等固定按钮挤出顶栏；这里只收缩 Agent 槽位，宽屏封顶 120vp，
   * 并从顶栏实际内容宽度中为库名和全部固定按钮留位。
   */
  private agentEntrySlotWidth(): number {
    const maxWidth: number = Size.touch * 2 + Space.s6;
    const minWidth: number = Size.touch;
    const minTitleWidth: number = Size.touch;
    const sidePadding: number = Space.s1 * 2;
    const slotMargins: number = Space.s1 * 2;
    const titleMargins: number = (this.isSingleScreenLayout() ? Space.s1 : Space.s2) * 2;
    const alwaysButtons: number = Size.touch * 3;
    // 非单屏按最坏情况同时给 Git 同步和分享留位，不因当前库 / 当前笔记未显示而放宽 Agent。
    const optionalButtons: number = this.isSingleScreenLayout() ? 0 : Size.touch * 2;
    const available: number = this.noteContentWidth() - sidePadding - slotMargins - titleMargins
      - alwaysButtons - optionalButtons - minTitleWidth;
    return Math.max(minWidth, Math.min(maxWidth, available));
  }

  private noteNavigationProgress(): number {
    if (this.navPulling) {
      return 1;
    }
    if (this.focused) {
      return this.focusNavigationOpen ? 1 : 0;
    }
    return this.sidebarProgress;
  }

  private noteContentRatio(): number {
    return clampContentRatio(this.contentRatio, this.noteContentWidth(), this.fontSizeScale);
  }

  private settingsPaneWidthSummary(): string {
    const totalWidth: number = this.windowWidthVp;
    if (totalWidth <= 0) {
      return '—';
    }
    const singleScreenLayout: boolean = this.isSingleScreenLayout();
    const mdWidths: MdPaneWidths = this.mdPaneWidth();
    const navigationVisible: boolean = this.focused
      ? this.focusNavigationOpen
      : !singleScreenLayout && !this.sidebarCollapsed;
    const sidebarWidth: number = navigationVisible
      ? this.noteNavigationWidth() * this.noteNavigationProgress() : 0;
    const contentWidth: number = Math.max(0, totalWidth - sidebarWidth);
    let leftWidth: number = contentWidth;
    let rightWidth: number = 0;
    if (singleScreenLayout || this.focused) {
      leftWidth = this.activePane === 'left' ? contentWidth : 0;
      rightWidth = this.activePane === 'right' ? contentWidth : 0;
    } else if (this.breakpoint === Breakpoint.MD) {
      leftWidth = this.referenceVisible ? mdWidths.left : contentWidth;
      rightWidth = this.referenceVisible ? mdWidths.right : 0;
    } else if (this.breakpoint === Breakpoint.LG && this.referenceVisible) {
      leftWidth = contentWidth * this.noteContentRatio();
      rightWidth = contentWidth - leftWidth;
    }
    const percent = (width: number): string => (width / totalWidth * 100).toFixed(1) + '%';
    return '目录 ' + percent(sidebarWidth) + ' · 左栏 ' + percent(leftWidth) + ' · 右栏 ' + percent(rightWidth);
  }

  /**
   * md（物理双屏）等屏布局的三段宽度：NoteBody 的两栏宽度、
   * settingsPaneWidthSummary 的「当前栏宽」共用同一算法，
   * 避免「显示的数字」和「实际的栏宽」两套结果。
   *
   * ⚠️ 这里以前是硬编码「右栏 = 窗口宽 × 50% ×(1-目录进度)」，完全不读 contentRatio，
   * 所以设置页的「恢复等分栏宽」在双屏下点了毫无变化（2026-11-02 修复）。
   */
  private mdPaneWidth(): MdPaneWidths {
    return mdPaneWidths(this.windowWidthVp, this.noteNavigationWidth(),
      this.sidebarProgress, this.contentRatio, this.fontSizeScale);
  }

  private activeSharePaneWidthVp(): number {
    const pane: string = this.experienceMode === 'simple' ? this.simpleWorkspacePane() : this.activePane;
    const measuredWidth: number = pane === 'right' ? this.rightPaneWidthVp : this.leftPaneWidthVp;
    if (measuredWidth > 0) {
      return measuredWidth;
    }
    const layoutWidth: Length = this.notePaneWidth(pane);
    return typeof layoutWidth === 'number' && layoutWidth > 0 ? layoutWidth : this.noteContentWidth();
  }

  /**
   * 正文分隔条是否可用：双屏（md）与三屏（lg）都能拖动左右栏比例。
   * md 以前只有硬编码 50%，既不能拖，设置页的「恢复等分栏宽」也就无从恢复。
   * v1.38：单屏布局（小屏 / 单屏横屏）不显示；目录右侧可用区域不足两栏最小宽
   * 时隐藏（38.1 / 38.3）。v1.39 39.2：最小宽随系统字号按 k=clamp(值,1,1.45) 放大。
   */
  private contentHandleVisible(): boolean {
    return (this.breakpoint === Breakpoint.LG || this.breakpoint === Breakpoint.MD) &&
      !this.focused && this.referenceVisible && !this.isSingleScreenLayout() &&
      this.noteContentWidth() >= contentMinVp(this.fontSizeScale) * 2;
  }

  private splitHandlePrimary(kind: string): string {
    if (kind === 'nav') {
      const total: number = this.windowWidthVp;
      const navigation: number = this.noteNavigationWidth();
      const navigationPercent: number = total > 0 ? Math.round(navigation / total * 100) : 0;
      return '目录 ' + navigationPercent + '% · 内容 ' + (100 - navigationPercent) + '%';
    }
    const total: number = this.noteContentWidth();
    const left: number = total * this.noteContentRatio();
    const leftPercent: number = total > 0 ? Math.round(left / total * 100) : 0;
    return '左栏 ' + leftPercent + '% · 右栏 ' + (100 - leftPercent) + '%';
  }

  private splitHandleWidths(kind: string): string {
    if (kind === 'nav') {
      const navigation: number = this.noteNavigationWidth();
      return '目录 ' + Math.round(navigation) + 'vp · 内容 ' +
        Math.round(Math.max(0, this.windowWidthVp - navigation)) + 'vp';
    }
    const total: number = this.noteContentWidth();
    const left: number = total * this.noteContentRatio();
    return '左栏 ' + Math.round(left) + 'vp · 右栏 ' + Math.round(Math.max(0, total - left)) + 'vp';
  }

  private splitHandleStatus(kind: string): string {
    if (kind === 'nav') {
      const total: number = this.windowWidthVp;
      const multiPane: boolean = this.breakpoint === Breakpoint.LG && !this.isSingleLandscape();
      const panes: number = multiPane ? 2 : 1;
      const splitters: number = multiPane ? 2 : 1;
      const navigation: number = this.noteNavigationWidth();
      const navMin: number = navMinVp(this.fontSizeScale);
      const contentMin: number = contentMinVp(this.fontSizeScale);
      const defaultRatio: number = this.breakpoint === Breakpoint.MD ? 0.38 : DEFAULT_NAV_RATIO;
      const defaultWidth: number = navigationWidth(total, defaultRatio, panes, 0,
        this.fontSizeScale, this.contentRatio);
      if (Math.abs(navigation - defaultWidth) <= 1) {
        return '默认比例';
      }
      const minimum: number = clampNavigationWidth(0, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      const maximum: number = clampNavigationWidth(total, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      if (navigation <= minimum + 1) {
        return total * MIN_NAV_RATIO < navMin
          ? '最小宽度 · 目录至少 ' + navMin + 'vp'
          : '最小比例 ' + Math.round(MIN_NAV_RATIO * 100) + '%';
      }
      if (navigation >= maximum - 1) {
        // v1.39 39.5：三栏时右侧按正文 / 参考比例收紧，边界文案按栏说明。
        const reservedRight: number = panes > 1
          ? Math.max(contentMin / Math.max(0.05, this.contentRatio),
            contentMin / Math.max(0.05, 1 - this.contentRatio))
          : contentMin;
        const contentLimit: number = total - reservedRight - splitters * Space.s4;
        return contentLimit < total * MAX_NAV_RATIO
          ? '最大宽度 · ' + (panes > 1 ? '正文与参考' : '正文') + '至少 ' + contentMin + 'vp'
          : '最大比例 ' + Math.round(MAX_NAV_RATIO * 100) + '%';
      }
      return '';
    }
    const total: number = this.noteContentWidth();
    const contentMin: number = contentMinVp(this.fontSizeScale);
    const left: number = total * this.noteContentRatio();
    if (total < contentMin * 2) {
      return '窗口不足，无法两栏各 ' + contentMin + 'vp';
    }
    if (Math.abs(left - total * DEFAULT_CONTENT_RATIO) <= 1) {
      return '默认比例';
    }
    if (left <= contentMin + 1) {
      return '最小宽度 · 正文至少 ' + contentMin + 'vp';
    }
    if (left >= total - contentMin - 1) {
      return '最大宽度 · 参考至少 ' + contentMin + 'vp';
    }
    return '';
  }

  private notePaneWidth(pane: string): Length {
    if (this.isPresentationActive()) {
      return pane === this.presentationPane ? '100%' : 0;
    }
    if (this.isSingleScreenLayout() || this.focused) {
      return this.activePane === pane ? '100%' : 0;
    }
    if (this.breakpoint === Breakpoint.MD) {
      const widths: MdPaneWidths = this.mdPaneWidth();
      if (pane === 'right') {
        return this.referenceVisible ? widths.right : 0;
      }
      return this.referenceVisible ? widths.left : this.noteContentWidth();
    }
    if (pane === 'right') {
      return this.referenceVisible ? this.noteContentWidth() * (1 - this.noteContentRatio()) : 0;
    }
    return this.referenceVisible
      ? this.noteContentWidth() * this.noteContentRatio() : '100%';
  }

  private notePaneVisible(pane: string): boolean {
    if (this.isPresentationActive()) {
      return pane === this.presentationPane;
    }
    if (this.isSingleScreenLayout() || this.focused) {
      return this.activePane === pane;
    }
    if (this.breakpoint === Breakpoint.MD) {
      return pane === 'left' || this.referenceVisible;
    }
    return pane === 'left' || this.referenceVisible;
  }

  private startNavigationDrag(agent: boolean): void {
    this.splitDragging = true;
    this.navigationDragStart = agent ? this.agentNavigationWidth() : this.noteNavigationWidth();
    if (!agent) {
      this.navigationRatioAtDragStart = this.navigationRatio;
    }
  }

  private updateNavigationDrag(offsetX: number, agent: boolean, altPressed: boolean = false): void {
    if (this.windowWidthVp <= 0 || (!agent && this.sidebarCollapsed)) {
      return;
    }
    const panes: number = !agent && this.breakpoint === Breakpoint.LG ? 2 : 1;
    const splitters: number = !agent && this.breakpoint === Breakpoint.LG ? 2 : 1;
    let candidate: number = this.navigationDragStart + offsetX;
    const minimum: number = clampNavigationWidth(0, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    const maximum: number = clampNavigationWidth(
      this.windowWidthVp, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    if (!agent && !altPressed) {
      const defaultRatio: number = this.breakpoint === Breakpoint.MD ? 0.38 : DEFAULT_NAV_RATIO;
      const defaultWidth: number = navigationWidth(this.windowWidthVp, defaultRatio, panes, 0,
        this.fontSizeScale, this.contentRatio);
      if (defaultWidth >= minimum && defaultWidth <= maximum &&
        Math.abs(candidate - defaultWidth) <= 10) {
        candidate = defaultWidth;
      }
    }
    if (!agent) {
      // v2.20 拖到底收起：原始目标低于最小宽度 48vp 进入待收起，宽度仍钳在最小值。
      this.navCollapseArmed = candidate < minimum - NAV_COLLAPSE_ARM_VP;
    }
    const width: number = clampNavigationWidth(candidate, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    this.navigationRatio = width / this.windowWidthVp;
  }

  private endNavigationDrag(): void {
    if (this.navCollapseArmed) {
      // v2.20 待收起松手：收起目录并恢复拖动前比例（不保存最小宽度）。
      this.navCollapseArmed = false;
      this.navigationRatio = this.navigationRatioAtDragStart;
      this.splitDragging = false;
      this.setSidebarCollapsed(true);
      return;
    }
    this.endSplitDrag();
  }

  private startContentDrag(): void {
    const width: number = this.noteContentWidth();
    this.splitDragging = true;
    this.contentRatioAtDragStart = this.contentRatio;
    this.contentDragStart = Math.max(0, width) * this.noteContentRatio();
  }

  private updateContentDrag(offsetX: number, altPressed: boolean = false): void {
    const width: number = this.noteContentWidth();
    if (width <= 0) {
      return;
    }
    let candidate: number = clampContentRatio((this.contentDragStart + offsetX) / width, width,
      this.fontSizeScale);
    const defaultWidth: number = width * DEFAULT_CONTENT_RATIO;
    const candidateWidth: number = width * candidate;
    if (!altPressed && width >= contentMinVp(this.fontSizeScale) * 2 &&
      Math.abs(candidateWidth - defaultWidth) <= 10) {
      candidate = DEFAULT_CONTENT_RATIO;
    }
    this.contentRatio = candidate;
  }

  private cancelNavigationDrag(): void {
    this.navigationRatio = this.navigationRatioAtDragStart;
    this.navCollapseArmed = false;
    this.splitDragging = false;
  }

  private cancelContentDrag(): void {
    this.contentRatio = this.contentRatioAtDragStart;
    this.splitDragging = false;
  }

  private adjustSplitByKeyboard(kind: string, deltaVp: number): void {
    if (kind === 'nav') {
      const total: number = this.windowWidthVp;
      if (total <= 0 || this.sidebarCollapsed) {
        return;
      }
      const multiPane: boolean = this.breakpoint === Breakpoint.LG;
      const panes: number = multiPane ? 2 : 1;
      const splitters: number = multiPane ? 2 : 1;
      const minimum: number = clampNavigationWidth(0, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      // v2.20 键盘收起：已在最小宽度再按 ← 时收起目录，等同汉堡收起。
      if (deltaVp < 0 && this.noteNavigationWidth() <= minimum + 0.5) {
        this.setSidebarCollapsed(true);
        return;
      }
      const width: number = clampNavigationWidth(
        this.noteNavigationWidth() + deltaVp, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      this.navigationRatio = width / total;
    } else {
      const total: number = this.noteContentWidth();
      if (total <= 0) {
        return;
      }
      const width: number = total * this.noteContentRatio();
      this.contentRatio = clampContentRatio((width + deltaVp) / total, total, this.fontSizeScale);
    }
    this.endSplitDrag();
  }

  private setSplitKeyboardLimit(kind: string, maximum: boolean): void {
    if (kind === 'nav') {
      const total: number = this.windowWidthVp;
      if (total <= 0 || this.sidebarCollapsed) {
        return;
      }
      const multiPane: boolean = this.breakpoint === Breakpoint.LG;
      const panes: number = multiPane ? 2 : 1;
      const splitters: number = multiPane ? 2 : 1;
      const minimum: number = clampNavigationWidth(0, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      const maximumWidth: number = clampNavigationWidth(total, total, panes, splitters,
        this.fontSizeScale, this.contentRatio);
      // v2.20 键盘收起：已在最小宽度再按 Home 时收起目录，等同汉堡收起。
      if (!maximum && this.noteNavigationWidth() <= minimum + 0.5) {
        this.setSidebarCollapsed(true);
        return;
      }
      this.navigationRatio = (maximum ? maximumWidth : minimum) / total;
    } else {
      const total: number = this.noteContentWidth();
      if (total <= 0) {
        return;
      }
      this.contentRatio = maximum
        ? clampContentRatio(1, total, this.fontSizeScale)
        : clampContentRatio(0, total, this.fontSizeScale);
    }
    this.endSplitDrag();
  }

  private endSplitDrag(): void {
    this.splitDragging = false;
    this.saveSplitLayout();
    this.scheduleWorkspaceSessionSave();
  }

  private saveSplitLayout(): void {
    this.ensureSplitLayoutStore();
    (this.splitLayoutStore as SplitLayoutStore).save({
      navigationRatio: this.navigationRatio,
      contentRatio: this.contentRatio
    });
  }

  private resetSplitLayout(): void {
    const alreadyDefault: boolean = this.navigationRatio < 0 &&
      Math.abs(this.contentRatio - DEFAULT_CONTENT_RATIO) < 0.001;
    this.navigationRatio = -1;
    this.contentRatio = DEFAULT_CONTENT_RATIO;
    this.ensureSplitLayoutStore();
    (this.splitLayoutStore as SplitLayoutStore).reset();
    this.scheduleWorkspaceSessionSave();
    // 重置发生在设置页（内容区被整体替换），栏宽变化当场看不见，必须给反馈，
    // 否则「点了没反应」和「点了没生效」无法区分。
    promptAction.showToast({ message: alreadyDefault ? '栏宽已是等分' : '已恢复等分栏宽' });
  }

  /** v2.20 左缘停靠把手：目录收起（非单屏、非专注、笔记工作区）时挂载。 */
  private navDockHandleVisible(): boolean {
    return !this.isSingleScreenLayout() && !this.focused && this.sidebarCollapsed &&
      this.topView === 'note';
  }

  /** v2.20 停靠把手点按 / 键盘展开：回到收起前保存的目录宽度。 */
  private expandNavFromDock(): void {
    if (this.focused || !this.sidebarCollapsed) {
      return;
    }
    this.setSidebarCollapsed(false);
  }

  private startNavPullOut(): void {
    if (this.windowWidthVp <= 0 || !this.sidebarCollapsed || this.focused) {
      return;
    }
    this.splitDragging = true;
    this.navigationRatioAtDragStart = this.navigationRatio;
    this.navPulling = true;
    const panes: number = this.breakpoint === Breakpoint.LG ? 2 : 1;
    const splitters: number = this.breakpoint === Breakpoint.LG ? 2 : 1;
    const minimum: number = clampNavigationWidth(0, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    this.navigationRatio = minimum / this.windowWidthVp;
  }

  private updateNavPullOut(offsetX: number): void {
    if (this.windowWidthVp <= 0 || !this.sidebarCollapsed || this.focused) {
      return;
    }
    const panes: number = this.breakpoint === Breakpoint.LG ? 2 : 1;
    const splitters: number = this.breakpoint === Breakpoint.LG ? 2 : 1;
    const minimum: number = clampNavigationWidth(0, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    // 目录以最小宽度出现，跟手加宽；拖回最小宽度左侧 48vp 同样可松手收回。
    const candidate: number = minimum + offsetX - NAV_DOCK_PULL_VP;
    this.navCollapseArmed = candidate < minimum - NAV_COLLAPSE_ARM_VP;
    const width: number = clampNavigationWidth(candidate, this.windowWidthVp, panes, splitters,
      this.fontSizeScale, this.contentRatio);
    this.navPulling = true;
    this.navigationRatio = width / this.windowWidthVp;
  }

  private endNavPullOut(): void {
    if (!this.navPulling) {
      return;
    }
    this.splitDragging = false;
    this.navPulling = false;
    if (this.navCollapseArmed) {
      this.navCollapseArmed = false;
      this.navigationRatio = this.navigationRatioAtDragStart;
      this.setSidebarCollapsed(true);
      return;
    }
    this.setSidebarCollapsed(false);
    this.endSplitDrag();
  }

  private cancelNavPullOut(): void {
    if (!this.navPulling) {
      return;
    }
    this.splitDragging = false;
    this.navPulling = false;
    this.navCollapseArmed = false;
    this.navigationRatio = this.navigationRatioAtDragStart;
  }

  private setSidebarCollapsed(collapsed: boolean): void {
    this.sidebarCollapsed = collapsed;
    this.sidebarProgress = collapsed ? 0 : 1;
    this.scheduleWorkspaceSessionSave();
  }

  /**
   * 抽屉 / 分栏运动的动画参数（v2.26 转场合规，需求池 AL-07/AL-08）。
   * - 首屏未就绪（navigationAnimationsEnabled=false）或正在拖拽分栏（splitDragging）：
   *   duration 0 + 线性，属性直跟，不套弹簧物理，保证拖拽跟手不被拖慢（沿用旧 duration:0 语义）；
   * - 松手归位 / 抽屉开合：弹簧曲线 Motion.springStandard。弹簧时长由物理参数决定、忽略 duration
   *   （api_notes AU1），故该分支不传 duration。
   * 抽屉的左右平移经 AL-08 裁定为「组件运动」而非页面转场，页面级切换另走 topView 纯淡入淡出。
   */
  private workspaceMotionParams(): AnimateParam {
    if (!this.navigationAnimationsEnabled || this.splitDragging) {
      return { duration: 0, curve: Curve.Linear };
    }
    return { curve: Motion.springStandard };
  }

  /**
   * 顶层页面（topView）淡入淡出动画参数（v2.26，需求池 AL-06/AL-07）。
   * 首屏工作区未就绪前不做淡入（duration 0，避免开屏遮罩下空跑 opacity 动画）；
   * 就绪后纯 opacity + 弹簧，无平移/位移。弹簧忽略 duration（api_notes AU1）。
   */
  private topViewMotionParams(): AnimateParam {
    if (!this.navigationAnimationsEnabled) {
      return { duration: 0, curve: Curve.Linear };
    }
    return { curve: Motion.springStandard };
  }

  private setDrawerOpen(open: boolean): void {
    this.drawerOpen = open;
    this.drawerProgress = open ? 1 : 0;
    this.scheduleWorkspaceSessionSave();
  }

  private closeNoteNavigation(): void {
    if (this.breakpoint === Breakpoint.SM) {
      this.setDrawerOpen(false);
    } else if (this.isSingleLandscape()) {
      this.setSidebarCollapsed(true);
    }
  }

  private singleScreenNavigationOpen(): boolean {
    if (!this.isSingleScreenLayout()) {
      return false;
    }
    if (this.breakpoint === Breakpoint.SM) {
      return this.drawerOpen;
    }
    return this.focused ? this.focusNavigationOpen : !this.sidebarCollapsed;
  }

  private closeSingleScreenNavigationFromScrim(): void {
    if (!this.singleScreenNavigationOpen()) {
      return;
    }
    if (this.breakpoint === Breakpoint.SM) {
      this.setDrawerOpen(false);
    } else if (this.focused) {
      this.focusNavigationOpen = false;
    } else {
      this.setSidebarCollapsed(true);
    }
    setTimeout((): void => {
      FocusRequest.safely(this.getUIContext(), 'workspace-navigation-button');
    }, 0);
  }

  private ensureRecentOpenStore(): void {
    if (this.recentOpenStore === null) {
      this.recentOpenStore = new RecentOpenStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureRecentErrorStore(): void {
    if (this.recentErrorStore === null) {
      this.recentErrorStore = new RecentErrorStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureFavoriteStore(): void {
    if (this.favoriteStore === null) {
      this.favoriteStore = new FavoriteStore(VaultRegistry.get().abilityContext());
    }
  }

  private ensureLaterStore(): void {
    if (this.laterStore === null) {
      this.laterStore = new ContinueLaterStore(VaultRegistry.get().abilityContext());
    }
  }

  /** v2.76：把当前库稍后再看清单读进 @State，供菜单 / 工作台行同步刷新。 */
  private refreshLaterPaths(): void {
    this.ensureLaterStore();
    this.laterPaths = this.currentVaultId.length > 0
      ? (this.laterStore as ContinueLaterStore).load(this.currentVaultId) : [];
  }

  private isLaterNote(relPath: string): boolean {
    return relPath.length > 0 && this.laterPaths.indexOf(relPath) >= 0;
  }

  /** v2.76：稍后再看只对在线 Markdown 笔记可用（复用复制门禁的库 / 在线口径）。 */
  private laterNoteEnabled(relPath: string): boolean {
    return this.copyNoteBlockedReason(relPath).length === 0;
  }

  /** v2.76：笔记「更多」菜单切换稍后再看；不改正文 / mtime，不调用保存链路。 */
  private toggleLaterNote(relPath: string): void {
    const reason: string = this.copyNoteBlockedReason(relPath);
    if (reason.length > 0) {
      promptAction.showToast({ message: reason });
      return;
    }
    this.ensureLaterStore();
    const added: boolean = (this.laterStore as ContinueLaterStore).toggle(this.currentVaultId, relPath);
    this.refreshLaterPaths();
    promptAction.showToast({
      message: (added ? '已加入稍后再看：' : '已移出稍后再看：') + noteDisplayNameOfPath(relPath)
    });
  }

  /** v2.76：工作台行内「移出」——只改清单并即时刷新当前列表。 */
  private removeLaterFromContinue(relPath: string): void {
    if (this.topView !== 'continue' || relPath.length === 0) {
      return;
    }
    this.ensureLaterStore();
    const changed: boolean = (this.laterStore as ContinueLaterStore).remove(this.currentVaultId, relPath);
    if (!changed) {
      return;
    }
    this.refreshLaterPaths();
    promptAction.showToast({ message: '已移出稍后再看：' + noteDisplayNameOfPath(relPath) });
    void this.loadContinueWorkspace(true);
  }

  /** 97.2「⋯」菜单项状态：激活栏笔记是否已收藏（菜单打开时求值一次）。 */
  private isFavoriteNote(relPath: string): boolean {
    if (this.currentVaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    this.ensureFavoriteStore();
    return (this.favoriteStore as FavoriteStore).load(this.currentVaultId).indexOf(relPath) >= 0;
  }

  /**
   * 97.2「⋯」菜单收藏切换：作用于激活栏笔记，写 FavoriteStore 后重扫文件树，
   * 星标与收藏区随之同步（树行键 `|fav` + 收藏区 reload）。toast 同左滑入口。
   * v2.34 34.2：栏「⋯」菜单可对指定栏笔记收藏，抽出 relPath 入参版本。
   */
  private toggleFavoriteActiveNote(): void {
    this.toggleFavoriteNote(this.activeFilePath());
  }

  /** 34.2：对指定相对路径（栏当前笔记）切换收藏；空路径 / 未选库静默。 */
  private toggleFavoriteNote(relPath: string): void {
    if (this.currentVaultId.length === 0 || relPath.length === 0) {
      return;
    }
    this.ensureFavoriteStore();
    const store: FavoriteStore = this.favoriteStore as FavoriteStore;
    const current: string[] = store.load(this.currentVaultId);
    const next: string[] = [];
    let found: boolean = false;
    for (let i: number = 0; i < current.length; i++) {
      if (current[i] === relPath) {
        found = true;
      } else {
        next.push(current[i]);
      }
    }
    if (!found) {
      next.push(relPath);
    }
    store.save(this.currentVaultId, next);
    promptAction.showToast({
      message: (found ? '已取消收藏：' : '已收藏：') + noteDisplayNameOfPath(relPath)
    });
    this.refreshFileTree();
  }

  private recordFailureFeedback(operation: RecentErrorOperation, phase: RecentErrorPhase,
    category: RecentErrorCategory, outcome: RecentErrorOutcome, nextStep: RecentErrorNextStep,
    detail: string, code?: number, message?: string): string {
    this.recordBackgroundFailure(operation, phase, category, outcome, nextStep, code, message);
    return formatRecentErrorFeedback(operation, phase, category, outcome, nextStep) + detail;
  }

  private recordBackgroundFailure(operation: RecentErrorOperation, phase: RecentErrorPhase,
    category: RecentErrorCategory, outcome: RecentErrorOutcome, nextStep: RecentErrorNextStep,
    code?: number, message?: string): void {
    this.ensureRecentErrorStore();
    (this.recentErrorStore as RecentErrorStore).recordFailure(operation, phase, category, outcome, nextStep, code, message);
  }

  private showFailureFeedback(operation: RecentErrorOperation, phase: RecentErrorPhase,
    category: RecentErrorCategory, outcome: RecentErrorOutcome, nextStep: RecentErrorNextStep,
    detail: string, code?: number, message?: string): void {
    promptAction.showToast({
      message: this.recordFailureFeedback(operation, phase, category, outcome, nextStep, detail, code, message)
    });
  }

  /** 从注册表刷新库列表与当前库（切库/新建/改名/删除后调用） */
  private refreshFromRegistry(): void {
    const reg: VaultRegistry = VaultRegistry.get();
    const previousVaultId: string = this.currentVaultId;
    this.vaults = reg.list();
    if (this.currentVaultId !== reg.currentId()) {
      this.resetSaveFeedback();
    }
    this.currentVaultId = reg.currentId();
    this.refreshLaterPaths();
    if (previousVaultId !== this.currentVaultId) {
      // v2.74：库切换 = 换数据域。作废旧库的扫描 / 计数回包，待办页若开着立刻按新库重扫。
      this.todoScanGeneration++;
      this.todoCountGeneration++;
      this.todoTasks = [];
      this.todoHasNotes = false;
      this.todoFailedCount = 0;
      this.todoScanFailed = false;
      this.todoLoading = false;
      this.todoRefreshing = false;
      this.todoBusyTaskId = '';
      this.todoUpdatedLabel = '';
      this.todoErrorMessage = '';
      this.todoNoticeMessage = '';
      this.todoCount = -1;
      if (this.topView === 'todo') {
        this.todoToday = todoLocalDate(Date.now());
        void this.scanTodo(this.currentVaultId, false);
      } else {
        this.scheduleTodoCountRefresh(1200);
      }
      // v2.76：库切换 = 换数据域；作废工作台与待办摘要回包，若工作台开着立刻按新库重取。
      this.continueGeneration++;
      this.continueTodoGeneration++;
      this.continueRecentRows = [];
      this.continueFavoriteRows = [];
      this.continueLaterRows = [];
      this.continueCandidates = [];
      this.continueTotalNotes = 0;
      this.continueUpdatedLabel = '';
      this.continueFailed = false;
      this.continueLoading = false;
      this.continueRefreshing = false;
      this.continueTodoCount = -1;
      this.continueTodoFailed = false;
      this.continueTodoLoading = false;
      if (this.topView === 'continue') {
        void this.loadContinueWorkspace(false);
        void this.loadContinueTodo();
      }
    }
    this.refreshCurrentVaultNoteCount();
    void this.refreshGitAheadCommitCount();
    // v2.11：启动 / 切库 / 库列表变化时重载标签页签数据（211.3 改稿二）。
    this.refreshTagRows();
    if (this.topView === 'vaults') {
      this.refreshVaultManagerShareSummaries();
    }
    this.refreshMigrationPending();
  }

  private refreshVaultManagerShareSummaries(): void {
    // 构建逻辑外移 model/VaultManagerSummaries，此处只做 @State 回填。
    this.vaultManagerShareSummaries = buildVaultManagerShareSummaries(VaultRegistry.get());
  }

  /**
   * v1.68 拆分：分享保存收尾（原 saveSharedNote 后半段，父级工作区操作持真源）。
   * 跨库保存先 switchVault；切换未完成返回 false（子组件只 toast，不盲目打开，
   * 避免把笔记开进错库）。成功：打开 + revealPath + 刷新树 + 单屏收抽屉。
   */
  private async finishSaveShareNote(vaultId: string, target: string): Promise<boolean> {
    if (vaultId !== this.currentVaultId) {
      await this.switchVault(vaultId);
      if (this.currentVaultId !== vaultId) {
        return false;
      }
    }
    this.onSelectFile(target, 'left', true);
    this.revealPath = target;
    this.refreshFileTree();
    if (this.breakpoint === Breakpoint.SM) {
      this.setDrawerOpen(false);
      this.smMode = 'edit';
    }
    return true;
  }

  private refreshCurrentVaultNoteCount(): void {
    const paths: string[] = this.currentVaultId.length > 0
      ? FileTree.allNotesOf(VaultRegistry.get().accessFor(this.currentVaultId)) : [];
    this.currentVaultNoteCount = paths.length;
    this.refreshRecentOpenPaths(paths);
  }

  private refreshRecentOpenPaths(validPaths?: string[]): void {
    if (this.currentVaultId.length === 0) {
      this.recentOpenPaths = [];
      this.leftLastClosedPath = '';
      this.rightLastClosedPath = '';
      return;
    }
    const paths: string[] = validPaths === undefined
      ? FileTree.allNotesOf(VaultRegistry.get().accessFor(this.currentVaultId)) : validPaths;
    this.ensureRecentOpenStore();
    const store: RecentOpenStore = this.recentOpenStore as RecentOpenStore;
    this.recentOpenPaths = store.load(this.currentVaultId, paths);
    this.leftLastClosedPath = store.loadClosed(this.currentVaultId, 'left', paths);
    this.rightLastClosedPath = store.loadClosed(this.currentVaultId, 'right', paths);
  }

  private recordPaneOpened(vaultId: string, path: string, pane: string): void {
    if (vaultId.length === 0 || path.length === 0) {
      return;
    }
    this.ensureRecentOpenStore();
    const store: RecentOpenStore = this.recentOpenStore as RecentOpenStore;
    store.record(vaultId, path);
    store.clearClosed(vaultId, pane);
    this.refreshRecentOpenPaths();
  }

  /** 文件树内容变化时同步更新计数，并通知侧栏重扫。 */
  private refreshFileTree(): void {
    this.refreshCurrentVaultNoteCount();
    this.treeSeq++;
    // v2.11：笔记内容变化连带重载标签页签数据（211.3 改稿二上提）。
    this.refreshTagRows();
    void this.refreshBacklinks();
    void this.refreshActiveChaptersFromBridge();
    // v2.74：新建 / 删除 / 改名 / 移动 / 拉取后，侧栏「待办」未完成数延迟对齐当前库。
    this.scheduleTodoCountRefresh(500);
  }

  private startExternalVaultPolling(): void {
    if (this.externalVaultPolling) {
      return;
    }
    this.externalVaultPolling = true;
    this.externalVaultSnapshotId = '';
    this.externalVaultSnapshotKey = '';
    this.scheduleExternalVaultPoll();
  }

  private stopExternalVaultPolling(): void {
    this.externalVaultPolling = false;
    if (this.externalVaultPollTimer !== -1) {
      clearTimeout(this.externalVaultPollTimer);
      this.externalVaultPollTimer = -1;
    }
    this.externalVaultSnapshotId = '';
    this.externalVaultSnapshotKey = '';
  }

  private scheduleExternalVaultPoll(): void {
    if (!this.externalVaultPolling || this.externalVaultPollTimer !== -1) {
      return;
    }
    this.externalVaultPollTimer = setTimeout((): void => {
      this.externalVaultPollTimer = -1;
      void this.pollExternalVault();
    }, EXTERNAL_VAULT_POLL_MS);
  }

  private async pollExternalVault(): Promise<void> {
    try {
      if (this.externalVaultPolling && this.topView === 'note' && this.currentVaultId.length > 0) {
        const vaultId: string = this.currentVaultId;
        // 轮询是检测「应用外改动」（文件管理器 / 同步客户端直接写目录）的唯一入口，
        // 必须绕过 VaultAccess 的 TTL 快照缓存强制重扫，否则外部变化最长要等 TTL 到期才可见。
        const snapshot: VaultDirChild[] = VaultRegistry.get().accessFor(vaultId).snapshot(true);
        const key: string = snapshotFingerprint(snapshot);
        if (this.externalVaultSnapshotId === vaultId && this.externalVaultSnapshotKey !== key) {
          this.refreshFileTree();
        }
        this.externalVaultSnapshotId = vaultId;
        this.externalVaultSnapshotKey = key;
        this.externalVaultAccessErrorShown = false;

        const leftPath: string = this.currentFilePath;
        const rightPath: string = this.rightFilePath;
        if (leftPath.length > 0) {
          await this.refreshOpenVaultNote(vaultId, leftPath, 'left', snapshot);
        }
        if (rightPath.length > 0 && rightPath !== leftPath) {
          await this.refreshOpenVaultNote(vaultId, rightPath, 'right', snapshot);
        }
      }
    } catch (error) {
      if (!this.externalVaultAccessErrorShown) {
        this.externalVaultAccessErrorShown = true;
        promptAction.showToast({ message: '知识库暂时无法访问，请检查目录是否仍可用以及授权状态' });
      }
    } finally {
      this.scheduleExternalVaultPoll();
    }
  }

  private async refreshOpenVaultNote(vaultId: string, path: string, pane: string,
    snapshot: VaultDirChild[]): Promise<void> {
    const shared: boolean = this.currentFilePath === path && this.rightFilePath === path;
    const editor: EditorBridge = shared ? this.sharedNoteEditor()
      : pane === 'right' ? this.rightEditorBridge : this.editorBridge;
    if (!editor.ready) {
      return;
    }
    const inSnapshot: boolean = snapshotHasFile(snapshot, path);
    const externalText: string | null = inSnapshot
      ? NoteService.tryReadNote(VaultRegistry.get(), vaultId, path) : null;
    let editorText: string;
    try {
      editorText = await editor.getContent();
    } catch (error) {
      return;
    }
    if (vaultId !== this.currentVaultId || this.topView !== 'note' ||
      (pane === 'right' ? this.rightFilePath : this.currentFilePath) !== path) {
      return;
    }

    const leftSessionForNote: EditorNoteSession | null = this.leftSession;
    const rightSessionForNote: EditorNoteSession | null = this.rightSession;
    const leftBaseline: string = leftSessionForNote !== null && leftSessionForNote.isFor(vaultId, path)
      ? leftSessionForNote.baseline : '';
    const rightBaseline: string = rightSessionForNote !== null && rightSessionForNote.isFor(vaultId, path)
      ? rightSessionForNote.baseline : '';
    const baseline: string = shared ? leftBaseline
      : pane === 'right' ? rightBaseline : leftBaseline;
    const localDirty: boolean = shared
      ? this.editorDirty || this.rightEditorDirty || this.leftComposing || this.rightComposing ||
        editorText !== baseline
      : pane === 'right'
        ? this.rightEditorDirty || this.rightComposing || editorText !== baseline
        : this.editorDirty || this.leftComposing || editorText !== baseline;
    if (!inSnapshot || externalText === null) {
      if (inSnapshot) {
        const readErrorKey: string = staleSaveNoticeKey(vaultId, path);
        if (this.externalVaultNoteReadErrorKeys.indexOf(readErrorKey) < 0) {
          this.externalVaultNoteReadErrorKeys.push(readErrorKey);
          promptAction.showToast({ message: '知识库笔记读取失败，请检查目录授权后重试' });
        }
        return;
      }
      if (localDirty) {
        this.showStaleSaveConflict(vaultId, path,
          '当前笔记已在外部删除或移动；本地未保存内容仍保留在编辑器中。请先复制内容，再决定如何处理。');
        return;
      }
      await this.clearMissingOpenVaultNote(vaultId, path, pane);
      promptAction.showToast({ message: '当前笔记已在外部删除或移动，已清除失效的编辑目标' });
      return;
    }
    this.clearExternalVaultNoteReadError(vaultId, path);
    if (externalText === baseline) {
      this.clearStaleSaveNotice(vaultId, path);
      return;
    }
    if (localDirty) {
      this.showStaleSaveConflict(vaultId, path,
        '笔记已在外部变化；本地未保存内容仍保留，保存会被阻止以保护外部版本。请先复制本地内容再处理。');
      return;
    }

    if (pane === 'right') {
      await this.readRightAndPush(path);
    } else {
      await this.readAndPush(path, false);
      if (this.rightFilePath === path && this.currentFilePath === path) {
        await this.readRightAndPush(path);
      }
    }
    this.clearStaleSaveNotice(vaultId, path);
    promptAction.showToast({ message: '打开的笔记已从外部更新并重新载入' });
  }

  private async clearMissingOpenVaultNote(vaultId: string, path: string, pane: string): Promise<void> {
    if (pane === 'right') {
      if (vaultId === this.currentVaultId && this.rightFilePath === path) {
        this.rightFilePath = '';
        await this.readRightAndPush('');
      }
      return;
    }
    if (vaultId !== this.currentVaultId || this.currentFilePath !== path) {
      return;
    }
    this.currentFilePath = '';
    if (this.rightFilePath === path) {
      this.rightFilePath = '';
      await this.readRightAndPush('');
    }
    await this.readAndPush('', false);
  }

  private clearStaleSaveNotice(vaultId: string, path: string): void {
    const key: string = staleSaveNoticeKey(vaultId, path);
    const index: number = this.staleSaveNoticeKeys.indexOf(key);
    if (index >= 0) {
      this.staleSaveNoticeKeys.splice(index, 1);
    }
  }

  private clearExternalVaultNoteReadError(vaultId: string, path: string): void {
    const key: string = staleSaveNoticeKey(vaultId, path);
    const index: number = this.externalVaultNoteReadErrorKeys.indexOf(key);
    if (index >= 0) {
      this.externalVaultNoteReadErrorKeys.splice(index, 1);
    }
  }

  /**
   * 「编辑内容与笔记不一致」恢复弹窗（v1.70 70.1 双栏 diff 升级，2026-11-15）：
   * git diff 式左右对照大弹窗替代旧 promptAction 纯文本小窗；
   * 差异行构建见 model/EditorMismatchDiff，壳见 components/EditorMismatchDialog。
   */
  private showEditorMismatchRecovery(vaultId: string, path: string, pane: string,
    baseline: string, editor: string): void {
    if (this.editorMismatchDialogOpen) {
      hilog.warn(DOMAIN, TAG, '编辑恢复弹窗已在展示，跳过重复触发');
      return;
    }
    this.editorMismatchDialogOpen = true;
    const sheet: boolean = this.isSingleScreenLayout();
    this.editorMismatchDiffCtl = new CustomDialogController({
      builder: EditorMismatchDialog({
        summary: describeEditorTextMismatch(baseline, editor),
        rows: buildEditorMismatchDiffRows(baseline, editor),
        leftHead: '笔记版本 · ' + baseline.split('\n').length + ' 行',
        rightHead: '编辑区版本 · ' + editor.split('\n').length + ' 行',
        singleScreen: sheet,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onKeepPage: (): void => {
          this.closeEditorMismatchDialog();
        },
        onUseNote: (): void => {
          this.closeEditorMismatchDialog();
          void this.reloadStaleVaultNote(vaultId, path);
        },
        onUseEditor: (): void => {
          this.closeEditorMismatchDialog();
          this.saveEditorMismatchFromEditor(vaultId, path, pane);
        }
      }),
      cancel: (): void => {
        this.editorMismatchDialogOpen = false;
      },
      autoCancel: true,
      alignment: sheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      customStyle: true,
      onWillDismiss: (action: DismissDialogAction): void => {
        action.dismiss();
        this.editorMismatchDialogOpen = false;
      }
    });
    this.editorMismatchDiffCtl.open();
  }

  /** 关闭编辑不一致弹窗并复位防重入标记（三出口与遮罩/关闭按钮共用）。 */
  private closeEditorMismatchDialog(): void {
    if (this.editorMismatchDiffCtl !== null) {
      this.editorMismatchDiffCtl.close();
      this.editorMismatchDiffCtl = null;
    }
    this.editorMismatchDialogOpen = false;
  }

  /**
   * 「以编辑区为准」出口（v1.70 AC-01）：置一次性放行键后重触发对应栏保存。
   * 放行只跳过「不一致即弹窗拒写」这一层；会话身份、revision、恢复草稿快照与
   * STALE_CONTENT 磁盘校验全部保持。保存结束（无论成败）即清除放行键。
   */
  private saveEditorMismatchFromEditor(vaultId: string, path: string, pane: string): void {
    const approvalKey: string = editorMismatchApprovalKeyOf(pane, vaultId, path);
    this.editorMismatchApprovalKey = approvalKey;
    const retry: Promise<boolean> = pane === 'right'
      ? this.flushRightSave(path, vaultId)
      : this.flushSave(path, vaultId);
    const clearApproval = (): void => {
      if (this.editorMismatchApprovalKey === approvalKey) {
        this.editorMismatchApprovalKey = '';
      }
    };
    void retry.then(clearApproval, clearApproval);
  }

  private showStaleSaveConflict(vaultId: string, path: string, message: string): void {
    const key: string = staleSaveNoticeKey(vaultId, path);
    if (this.staleSaveNoticeKeys.indexOf(key) >= 0) {
      return;
    }
    this.staleSaveNoticeKeys.push(key);
    void this.getUIContext().getPromptAction().showDialog({
      title: '笔记已在编辑器外发生变化',
      message: message + '\n\n重新载入会丢弃当前编辑器中的未保存内容；如需保留，请先复制本地内容。',
      buttons: [
        { text: '继续保留', color: $r('app.color.text_secondary') },
        { text: '放弃本地内容并重载', color: $r('app.color.brand') }
      ]
    }).then((result): void => {
      if (result.index === 1) {
        void this.reloadStaleVaultNote(vaultId, path);
      }
    });
  }

  private async reloadStaleVaultNote(vaultId: string, path: string): Promise<void> {
    if (vaultId !== this.currentVaultId || this.topView !== 'note' ||
      (this.currentFilePath !== path && this.rightFilePath !== path)) {
      hilog.warn(DOMAIN, TAG,
        '重新载入被跳过：vault不一致=%{public}s 视图=%{public}s 路径不匹配=%{public}s',
        String(vaultId !== this.currentVaultId), this.topView,
        String(this.currentFilePath !== path && this.rightFilePath !== path));
      return;
    }
    const externalText: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, path);
    if (externalText === null) {
      hilog.warn(DOMAIN, TAG, '重新载入失败：目标笔记已不存在或无法读取');
      await this.clearMissingOpenVaultNote(vaultId, path,
        this.currentFilePath === path ? 'left' : 'right');
      promptAction.showToast({ message: '笔记已不存在或无法读取，请从文件树重新选择' });
      return;
    }
    if (this.currentFilePath === path) {
      await this.readAndPush(path, false);
    }
    if (this.rightFilePath === path) {
      await this.readRightAndPush(path);
    }
    this.clearStaleSaveNotice(vaultId, path);
    promptAction.showToast({ message: '已载入外部版本' });
  }

  private handleEditorSaveError(vaultId: string, path: string, error: Object): void {
    const err = error as Error;
    const message: string = err.message ?? JSON.stringify(error);
    if (message.indexOf('STALE_CONTENT：') === 0 || message.indexOf('STALE_CONTENT:') === 0) {
      hilog.warn(DOMAIN, TAG, '保存因笔记版本已变化而拒绝，保留本地编辑器内容');
      this.recentErrorStore = this.recentErrorStore ??
        new RecentErrorStore(VaultRegistry.get().abilityContext());
      (this.recentErrorStore as RecentErrorStore).recordFailure(
        'note', 'save', 'conflict', 'not_completed', 'check_status');
      this.showStaleSaveConflict(vaultId, path,
        '写入前发现笔记内容已变化；本次本地编辑未保存，也没有覆盖外部版本。');
      return;
    }
    this.toastRegistryError('保存失败', error, 'note', 'save');
  }

  /** Keep a recoverable snapshot in the app-private store before attempting the vault write. */
  private async persistEditorDraftSnapshot(vaultId: string, path: string,
    baseText: string, content: string): Promise<boolean> {
    try {
      const persisted: boolean = await NoteDraftService.persist(VaultRegistry.get(), vaultId,
        path, baseText, content);
      if (!persisted) {
        this.showFailureFeedback('note', 'save', 'storage_failure', 'not_completed', 'retry',
          '恢复草稿未能安全写入；正式笔记未保存，当前编辑仍保留。请稍后重试。');
      }
      return persisted;
    } catch (error) {
      this.showFailureFeedback('note', 'save', 'unknown', 'not_completed', 'retry',
        '恢复草稿写入失败；正式笔记尚未保存，当前编辑仍保留。请稍后重试。');
      return false;
    }
  }

  /** The formal note is already safe; a stale private draft can be cleaned on the next open. */
  private async clearEditorDraftAfterSave(vaultId: string, path: string, content: string): Promise<void> {
    try {
      await NoteDraftService.clearIfMatches(VaultRegistry.get(), vaultId, path, content);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '笔记已保存，恢复草稿清理将在后续重试');
      this.showFailureFeedback('note', 'restore', 'storage_failure', 'completed_with_warning', 'retry',
        '笔记已保存；恢复草稿清理未完成，重开时可能再次提示恢复。');
    }
  }

  private reportDraftRecovery(vaultId: string, path: string, recovery: NoteDraftRecovery): void {
    if (!recovery.recovered && !recovery.conflict) {
      return;
    }
    const state: string = recovery.recovered ? 'restored' : 'conflict';
    const key: string = vaultId + '\u0000' + path + '\u0000' + state + '\u0000' +
      this.leftOpenRequestId.toString() + ':' + this.rightOpenRequestId.toString();
    if (key === this.lastDraftRecoveryNoticeKey) {
      return;
    }
    this.lastDraftRecoveryNoticeKey = key;
    promptAction.showToast({ message: recovery.recovered
      ? '已恢复上次未保存的修改' : '恢复草稿无法安全应用，已保留草稿' });
  }

  private async refreshBacklinks(): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const targetPath: string = this.activeFilePath();
    const targetPane: string = this.activePane;
    this.backlinkPaths = [];
    this.backlinksFailed = false;
    if (vaultId.length === 0 || targetPath.length === 0) {
      this.backlinksLoading = false;
      return;
    }
    this.backlinksLoading = true;
    try {
      const paths: string[] = await WikiLinkService.backlinks(VaultRegistry.get(), vaultId, targetPath);
      if (vaultId === this.currentVaultId && targetPane === this.activePane && targetPath === this.activeFilePath()) {
        this.backlinkPaths = paths;
        this.backlinksLoading = false;
      }
    } catch (error) {
      if (vaultId === this.currentVaultId && targetPane === this.activePane && targetPath === this.activeFilePath()) {
        this.backlinksLoading = false;
        this.backlinksFailed = true;
      }
    }
  }

  private toggleBacklinks(pane: string): void {
    this.setActivePane(pane);
    const samePaneExpanded: boolean = this.backlinksExpanded && this.backlinksPane === pane;
    this.backlinksPane = pane;
    this.backlinksExpanded = !samePaneExpanded;
  }

  /** 档位变化：抽屉语义只在 sm；切到 md/lg 强制收抽屉，防止回 sm 时意外打开 */
  private onBreakpointChanged(): void {
    this.moreMenuOpen = false;
    this.paneMoreMenuPane = '';
    this.closeFormatMenu();
    this.closeBlockPropertyPanel(false);
    this.blockToolbarOpen = false;
    if (this.breakpoint !== Breakpoint.SM) {
      this.setDrawerOpen(false);
    }
    this.syncNavigationForBreakpoint();
    if (this.topView === 'note' && this.isSingleScreenLayout()) {
      this.settleSingleScreenPanes();
    }
    this.synchronizePreviewFollowContext();
    if (this.topView === 'note' && this.currentFilePath.length > 0) {
      void this.refreshAfterBreakpointChange(this.currentFilePath, this.currentVaultId);
    }
  }

  private syncNavigationForBreakpoint(): void {
    const enteredBreakpoint: boolean = this.layoutBreakpoint !== this.breakpoint;
    this.layoutBreakpoint = this.breakpoint;
    if (enteredBreakpoint && this.breakpoint === Breakpoint.MD && this.referenceVisible && !this.focused) {
      this.setSidebarCollapsed(true);
    }
  }

  private async refreshAfterBreakpointChange(path: string, vaultId: string): Promise<void> {
    if (path !== this.currentFilePath || vaultId !== this.currentVaultId) {
      return;
    }
    await this.flushSave(path, vaultId);
  }

  /** v2.68 BB-02：所有全局键先经过同一入口，避免面板或既有浮层打开时从背后触发动作。 */
  private hasKeyboardShortcutBlocker(includeImmersive: boolean): boolean {
    return this.keyboardShortcutsOpen || this.quickSwitchOpen || this.drawerOpen || this.moreMenuOpen ||
      this.paneMoreMenuPane.length > 0 || this.formatMenuOpen || this.tableGridOpen || this.blockToolbarOpen ||
      this.imageToolbarOpen || this.leftBlockPanelOpen || this.rightBlockPanelOpen || this.focusNavigationOpen ||
      this.screenSaverOpen || this.settingsPrivacyPolicyOpen || this.editorMismatchDialogOpen ||
      (includeImmersive && this.immersivePane.length > 0);
  }

  /** Ctrl+1 / Ctrl+2：复用双栏显隐逻辑，保证屏幕变窄或专注模式下目标栏真实可见。 */
  private focusPaneByKeyboardShortcut(pane: string): void {
    if (pane === 'right' && !this.isReferenceShown()) {
      this.toggleReference();
    }
    this.setActivePane(pane);
  }

  /** Ctrl+E：只切专业模式的当前栏；简单模式始终保持所见即所得，不新增第三套模式状态。 */
  private toggleEditingByKeyboardShortcut(): void {
    if (this.experienceMode !== 'professional') {
      return;
    }
    const pane: string = this.activePane;
    const editing: boolean = pane === 'right' ? !this.rightEditing : this.smMode !== 'edit';
    if (pane === 'right') {
      if (this.rightFilePath.length === 0) {
        return;
      }
      this.rightEditing = editing;
      if (editing) {
        void this.syncLeftContentToRight();
      } else {
        void this.syncRightContentToLeft();
      }
    } else {
      if (this.currentFilePath.length === 0) {
        return;
      }
      this.smMode = editing ? 'edit' : 'preview';
      if (!editing) {
        void this.updatePreviewFromEditor();
      }
    }
    this.scheduleWorkspaceSessionSave();
    void this.refreshSharedEditability();
  }

  /** Ctrl+= / Ctrl+- / Ctrl+0：普通模式写当前预览桥；沉浸中复用既有缩放状态与计时器。 */
  private adjustReadingZoomByKeyboardShortcut(action: string): void {
    if (this.isPresentationActive()) {
      if (action === 'zoom-in') {
        this.stepPresentationZoom(PresentationLogic.ZOOM_STEP);
      } else if (action === 'zoom-out') {
        this.stepPresentationZoom(-PresentationLogic.ZOOM_STEP);
      } else if (action === 'zoom-reset') {
        this.presentationZoomPercent = PresentationLogic.START_ZOOM_MIN;
        this.previewBridgeForPane(this.presentationPane).setPreviewZoomPercent(this.presentationZoomPercent);
      }
      return;
    }
    const immersive: boolean = this.immersivePane.length > 0;
    const pane: string = immersive ? this.immersivePane : this.activePane;
    const current: number = immersive ? this.immersiveZoomPercent :
      this.previewBridgeForPane(pane).currentPreviewZoomPercent();
    let delta: number = ImmersiveReading.zoomStep;
    if (action === 'zoom-out') {
      delta = -ImmersiveReading.zoomStep;
    } else if (action === 'zoom-reset') {
      delta = 100 - current;
    }
    if (immersive) {
      this.stepImmersiveZoom(delta);
      return;
    }
    const next: number = Math.max(ImmersiveReading.zoomMin, Math.min(ImmersiveReading.zoomMax, current + delta));
    if (next !== current) {
      this.previewBridgeForPane(pane).setPreviewZoomPercent(next);
    }
  }

  /** v2.68 68.3：根组件 keyboardShortcut 回调；Ctrl+/ 始终可切换，其他键不得穿透浮层或跨界执行。 */
  private handleGlobalKeyboardShortcut(action: string): void {
    if (this.isPresentationActive()) {
      if (PresentationLogic.shouldBlockShortcut(action, true)) {
        return;
      }
      if (this.topView === 'note') {
        this.adjustReadingZoomByKeyboardShortcut(action);
      }
      return;
    }
    if (action === 'shortcuts') {
      this.keyboardShortcutsOpen = !this.keyboardShortcutsOpen;
      return;
    }
    const zoomAction: boolean = action === 'zoom-in' || action === 'zoom-out' || action === 'zoom-reset';
    if (this.hasKeyboardShortcutBlocker(!zoomAction)) {
      return;
    }
    if (action === 'zoom-in' || action === 'zoom-out' || action === 'zoom-reset') {
      if (this.topView === 'note') {
        this.adjustReadingZoomByKeyboardShortcut(action);
      }
      return;
    }
    if (this.topView !== 'note') {
      return;
    }
    switch (action) {
      case 'new-note':
        this.openCreateNoteDialog();
        break;
      case 'quick-switch':
        this.openQuickSwitcher();
        break;
      case 'toggle-reference':
        this.toggleReference();
        break;
      case 'toggle-sidebar':
        this.onHamburger();
        break;
      case 'focus-left':
        this.focusPaneByKeyboardShortcut('left');
        break;
      case 'focus-right':
        this.focusPaneByKeyboardShortcut('right');
        break;
      case 'open-settings':
        this.openSettings('note', 'general');
        break;
      case 'toggle-editing':
        this.toggleEditingByKeyboardShortcut();
        break;
      case 'immersive':
        this.enterImmersiveReading(this.activePane);
        break;
      default:
        break;
    }
  }

  /**
   * 系统返回键/侧滑返回拦截（需求 2.7b；api_notes I-1 / I3.1 已真机核实：侧滑同样触发）。
   * 按优先级依次消费：① 快切/抽屉；② 工作区导航；③ 次级视图；④ 图片查看器；⑤ sm 预览态；
   * ⑥ 链接跳转返回历史（v2.9）；都不是则返 false 走系统默认（退出应用）。
   */
  onBackPress(): boolean {
    // v2.86：演示中返回键 / 返回手势 / Esc 先弹结束确认，确认后才退出。
    if (this.isPresentationActive()) {
      this.requestPresentationExit();
      return true;
    }
    // v2.79：随手记面板打开时，返回键 / Esc 先走未提交输入确认，不直接关闭丢稿。
    if (this.captureCtl) {
      this.requestCloseCapture();
      return true;
    }
    // v2.68 BB-02：速查面板最优先消费 Esc，关闭后原界面与焦点留在原位。
    if (this.keyboardShortcutsOpen) {
      this.keyboardShortcutsOpen = false;
      return true;
    }
    // v2.34 34.2：沉浸阅读消费系统返回键，置于消费链最前置。
    // 设计 §3.1 两级：浮动工具可见时先收工具，再按才退出沉浸。
    if (this.immersivePane.length > 0) {
      if (this.immersiveChromeVisible) {
        this.hideImmersiveChrome();
        return true;
      }
      this.exitImmersiveReading(false);
      return true;
    }
    if (this.moreMenuOpen) {
      this.moreMenuOpen = false;
      return true;
    }
    if (this.paneMoreMenuPane.length > 0) {
      this.paneMoreMenuPane = '';
      return true;
    }
    if (this.quickSwitchOpen) {
      this.quickSwitchOpen = false;
      return true;
    }
    if (this.drawerOpen) {
      this.setDrawerOpen(false);
      return true;
    }
    if (this.topView === 'note' && this.focused && this.focusNavigationOpen) {
      this.focusNavigationOpen = false;
      return true;
    }
    if (this.topView === 'note' && !this.focused && this.breakpoint !== Breakpoint.SM &&
      !this.sidebarCollapsed) {
      this.setSidebarCollapsed(true);
      return true;
    }
    if (this.topView !== 'note') {
      this.leaveSecondaryView();
      return true;
    }
    const activePreview: PreviewBridge = this.activePane === 'right'
      ? this.rightPreviewBridge : this.previewBridge;
    if (activePreview.closeImageViewer()) {
      return true;
    }
    if (this.experienceMode === 'professional' && this.breakpoint === Breakpoint.SM && this.smMode === 'preview') {
      this.smMode = 'edit';
      this.scheduleWorkspaceSessionSave();
      return true;
    }
    if (this.goBackNoteNav()) {
      return true;
    }
    return false;
  }

  /** Ctrl+Shift+Enter 无对应 FunctionKey，走根 onKeyEvent；Esc 也只在此兜底到统一返回链。 */
  private handleRootKeyEvent(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (this.isPresentationActive()) {
      const shift: boolean = event.getModifierKeyState !== undefined && event.getModifierKeyState(['Shift']);
      const ctrl: boolean = event.getModifierKeyState !== undefined && event.getModifierKeyState(['Ctrl']);
      const action: string = PresentationLogic.keyAction(event.keyCode, shift, ctrl);
      if (action === 'exit') {
        this.requestPresentationExit();
        return true;
      }
      if (action === 'next' || action === 'prev' || action === 'first' || action === 'last') {
        this.previewBridgeForPane(this.presentationPane).presentationCommand(action);
        return true;
      }
      if (action === 'zoom-in' || action === 'zoom-out' || action === 'zoom-reset') {
        this.adjustReadingZoomByKeyboardShortcut(action);
        return true;
      }
      if (action === 'enter') {
        return true;
      }
      if (event.keyCode === PresentationLogic.KEY_SPACE || event.keyCode === PresentationLogic.KEY_PAGE_UP ||
        event.keyCode === PresentationLogic.KEY_PAGE_DOWN || event.keyCode === PresentationLogic.KEY_DPAD_UP ||
        event.keyCode === PresentationLogic.KEY_DPAD_DOWN || event.keyCode === PresentationLogic.KEY_DPAD_LEFT ||
        event.keyCode === PresentationLogic.KEY_DPAD_RIGHT) {
        return true;
      }
    } else if (event.keyCode === PresentationLogic.KEY_F5 && this.topView === 'note') {
      this.enterPresentation(this.immersivePane.length > 0 ? this.immersivePane : this.activeNotePane());
      return true;
    }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      if (this.keyboardShortcutsOpen) {
        this.keyboardShortcutsOpen = false;
        return true;
      }
      return this.onBackPress();
    }
    if (this.keyboardShortcutsOpen) {
      return false;
    }
    const ctrlPressed: boolean = event.getModifierKeyState !== undefined && event.getModifierKeyState(['Ctrl']);
    const shiftPressed: boolean = event.getModifierKeyState !== undefined && event.getModifierKeyState(['Shift']);
    if (event.keyCode === KeyCode.KEYCODE_ENTER && ctrlPressed && shiftPressed) {
      this.handleGlobalKeyboardShortcut('immersive');
      return true;
    }
    return false;
  }

  /** 页面隐藏（应用退到后台）：立刻落盘，兜底「杀进程重进内容还在」（2.3） */
  onPageHide(): void {
    this.stopExternalVaultPolling();
    if (this.topView === 'note' || this.topView === 'continue') {
      void this.flushWorkspaceSaves().then((): void => {
        this.resetSaveFeedback();
        this.flushWorkspaceSessionSave();
      });
    }
  }

  private leaveSecondaryView(): void {
    if (this.topView === 'history') {
      this.topView = 'settings';
    } else if (this.topView === 'settings') {
      if (this.settingsPrivacyPolicyOpen) {
        this.settingsPrivacyPolicyOpen = false;
        return;
      }
      if (this.isSingleScreenLayout() && this.settingsDetail) {
        this.settingsDetail = false;
        return;
      }
      this.topView = this.settingsReturnView;
      this.focusMoreMenuOnAppear = this.settingsReturnView === 'note';
    } else if (this.topView === 'vaults') {
      this.topView = this.vaultManagerReturnView;
    } else if (this.topView === 'stats') {
      this.returnFromVaultStats();
    } else if (this.topView === 'gitsync') {
      this.returnFromGitSync();
    } else if (this.topView === 'cloudsync') {
      this.returnFromCloudSync();
    } else if (this.topView === 'graph') {
      this.returnFromGraph();
    } else if (this.topView === 'todo') {
      this.returnFromTodo();
    } else if (this.topView === 'continue') {
      this.returnFromContinue();
    } else {
      this.topView = 'note';
    }
    this.scheduleWorkspaceSessionSave();
  }

  private returnFromSettings(): void {
    this.settingsDetail = false;
    this.settingsPrivacyPolicyOpen = false;
    this.topView = this.settingsReturnView;
    this.focusMoreMenuOnAppear = this.settingsReturnView === 'note';
    this.scheduleWorkspaceSessionSave();
  }

  /**
   * v2.9：笔记历史入栈（2026-12-06 行为修订：从「仅双链跳转」扩到**所有**笔记打开）。
   * 由 loadFile / loadRightFile 在打开成功路径统一压入被替换的旧笔记（pushNav=false
   * 的弹栈回跳不压，防往返乒乓）；连续相同 (pane, path) 去重，超上限丢最旧。
   */
  private pushNoteNav(pane: string, path: string): void {
    if (path.length === 0) {
      return;
    }
    const top: NoteNavEntry | undefined =
      this.noteNavStack.length > 0 ? this.noteNavStack[this.noteNavStack.length - 1] : undefined;
    if (top !== undefined && top.pane === pane && top.path === path) {
      return;
    }
    this.noteNavStack.push({ pane: pane, path: path });
    while (this.noteNavStack.length > NOTE_NAV_LIMIT) {
      this.noteNavStack.shift();
    }
  }

  /**
   * v2.9：系统返回消费链末端回上一笔记；目标已删除 / 改名则跳过继续弹，栈空返 false。
   * 弹栈回跳以 pushNav=false 加载，不再把「被离开的笔记」压回栈（否则往返乒乓弹不完）。
   */
  private goBackNoteNav(): boolean {
    while (this.noteNavStack.length > 0) {
      const entry: NoteNavEntry | undefined = this.noteNavStack.pop();
      if (entry === undefined) {
        continue;
      }
      if (!WikiLinkService.files(VaultRegistry.get(), this.currentVaultId).includes(entry.path)) {
        continue;
      }
      if (entry.pane === 'right') {
        void this.loadRightFile(entry.path, false);
      } else {
        void this.loadFile(entry.path, false);
      }
      return true;
    }
    return false;
  }

  private async openVaultManager(fromView: string): Promise<void> {
    if (fromView === 'note' && !await this.flushWorkspaceSaves()) {
      return;
    }
    this.vaultManagerReturnView = fromView;
    this.topView = 'vaults';
    this.refreshFromRegistry();
    if (this.cloudFeatureOn) {
      const cloud: CloudSyncService | null = this.ensureCloudService();
      if (cloud !== null) {
        this.ensureMigrationService();
        this.cloudSyncSnapshot = cloud.currentSnapshot();
        this.refreshMigrationPending();
      }
    }
    await this.sweepCommittedMigrations();
  }

  /**
   * v1.81 81.7：打开「写作统计」独立页（topView 切换，与设置 / 同步页同范式），
   * 取代 v1.58 半模态 / 弹窗。进入时若不在扫描中则重扫一次，保证数字新鲜；
   * 扫描结果同时更新菜单缓存与 Agent 引用栏。
   */
  private async openVaultStats(fromView: string, focusReturnId: string): Promise<void> {
    if (!this.statsEnabled) {
      return;
    }
    if (fromView === 'note' && !await this.flushWorkspaceSaves()) {
      return;
    }
    this.moreMenuOpen = false;
    this.statsReturnView = this.topView === 'note' ? 'note' : this.topView;
    this.statsFocusReturnId = focusReturnId;
    if (!this.vaultStatsScanning) {
      this.vaultStatsScanning = true;
      this.vaultStatsFailed = false;
      void this.scanVaultStats(this.currentVaultId);
    }
    this.topView = 'stats';
    this.scheduleWorkspaceSessionSave();
  }

  /** v1.81：退出写作统计页，回到进入前的视图并还原焦点。 */
  private returnFromVaultStats(): void {
    this.topView = this.statsReturnView;
    this.focusMoreMenuOnAppear = this.statsReturnView === 'note';
    this.scheduleWorkspaceSessionSave();
    const focusReturnId: string = this.statsFocusReturnId;
    if (focusReturnId.length > 0) {
      setTimeout((): void => { FocusRequest.safely(this.getUIContext(), focusReturnId); }, 0);
    }
  }

  /**
   * v2.13 13.10：打开「知识图谱」全屏页（topView 切换，与统计 / 同步页同范式）。
   * 两个入口：「⋯」应用组（全库视角，centerPath=''）与笔记组「在图谱中查看」
   * （以当前笔记为中心）。进入前冲刷未落盘编辑，保证图谱读到最新内容；
   * 快照构建失败由页面自行呈现空态，此处不拦截。
   */
  private async openKnowledgeGraph(centerPath: string): Promise<void> {
    if (this.topView === 'note' && !await this.flushWorkspaceSaves()) {
      return;
    }
    this.moreMenuOpen = false;
    this.graphReturnView = this.topView === 'note' ? 'note' : this.topView;
    this.graphEntryCenterPath = centerPath;
    this.topView = 'graph';
    this.requestGraphSystemBars();
    this.scheduleWorkspaceSessionSave();
  }

  /** v2.13：退出知识图谱页，回到进入前的视图。 */
  private returnFromGraph(): void {
    this.releaseGraphSystemBars();
    this.topView = this.graphReturnView;
    this.scheduleWorkspaceSessionSave();
  }

  // ===== v2.74 全库待办：入口、扫描、写回与回原文定位 =====

  /**
   * 打开「全库待办」独立页（topView 切换，与统计 / 图谱页同范式；页面自绘页头与返回）。
   * 进入前冲刷简单模式预览回写与未落盘编辑：扫描读到的必须是最新笔记内容。
   */
  private async openTodoPage(): Promise<void> {
    if (this.topView !== 'note') {
      return;
    }
    if (this.experienceMode === 'simple') {
      const syncFailure: string = await this.flushSimplePreviewChanges();
      if (syncFailure.length > 0) {
        promptAction.showToast({ message: '简单模式的正文尚未同步：' + syncFailure + '，待办未打开' });
        return;
      }
    }
    if (!await this.flushWorkspaceSaves()) {
      promptAction.showToast({ message: '笔记状态尚未就绪，待办未打开' });
      return;
    }
    this.moreMenuOpen = false;
    this.todoBusyTaskId = '';
    this.clearTodoFeedback();
    this.todoTasks = [];
    this.todoHasNotes = false;
    this.todoFailedCount = 0;
    this.todoScanFailed = false;
    this.todoLoading = true;
    this.todoRefreshing = false;
    this.todoUpdatedLabel = '';
    this.todoToday = todoLocalDate(Date.now());
    this.topView = 'todo';
    this.scheduleWorkspaceSessionSave();
    await this.scanTodo(this.currentVaultId, false);
  }

  /** v2.74：退出全库待办页，回到之前的笔记；作废在途扫描回包。 */
  private returnFromTodo(): void {
    this.todoScanGeneration++;
    this.todoLoading = false;
    this.todoRefreshing = false;
    this.todoBusyTaskId = '';
    this.clearTodoFeedback();
    this.topView = 'note';
    this.scheduleWorkspaceSessionSave();
    this.scheduleTodoCountRefresh(0);
  }

  // ===== v2.76 继续写工作台：入口、读取、刷新、回看与待办摘要 =====

  /** 打开「继续写」轻量工作台（topView 切换，与待办 / 统计页同范式；不触发布局外的保存 / 重载）。 */
  private openContinueWorkspace(): void {
    if (this.topView !== 'note') {
      return;
    }
    this.moreMenuOpen = false;
    this.paneMoreMenuPane = '';
    this.continueGeneration++;
    this.continueTodoGeneration++;
    this.continueRecentRows = [];
    this.continueFavoriteRows = [];
    this.continueLaterRows = [];
    this.continueCandidates = [];
    this.continueTotalNotes = 0;
    this.continueLoading = false;
    this.continueRefreshing = false;
    this.continueFailed = false;
    this.continueUpdatedLabel = '';
    this.continueTodoCount = -1;
    this.continueTodoLoading = false;
    this.continueTodoFailed = false;
    this.topView = 'continue';
    this.scheduleWorkspaceSessionSave();
    void this.loadContinueWorkspace(false);
    void this.loadContinueTodo();
  }

  /** 退出继续写工作台，回打开前的笔记与位置；作废在途读取回包。 */
  private returnFromContinue(): void {
    this.continueGeneration++;
    this.continueTodoGeneration++;
    this.continueLoading = false;
    this.continueRefreshing = false;
    this.continueTodoLoading = false;
    this.topView = 'note';
    this.scheduleWorkspaceSessionSave();
  }

  /** 读取当前库工作台快照；晚回结果按库与代次丢弃，失败保留旧列表并显示各区错误。 */
  private async loadContinueWorkspace(keepOld: boolean): Promise<void> {
    const generation: number = ++this.continueGeneration;
    const vaultId: string = this.currentVaultId;
    if (this.topView === 'continue' && vaultId === this.currentVaultId) {
      if (keepOld && this.continueUpdatedLabel.length > 0) {
        this.continueRefreshing = true;
      } else {
        this.continueLoading = true;
      }
    }
    this.ensureFavoriteStore();
    this.ensureLaterStore();
    const data: ContinueWorkspaceData = await ContinueWorkspaceService.loadFor(VaultRegistry.get(), vaultId,
      this.favoriteStore as FavoriteStore, this.laterStore as ContinueLaterStore);
    if (generation !== this.continueGeneration || vaultId !== this.currentVaultId) {
      return;
    }
    this.continueLoading = false;
    this.continueRefreshing = false;
    if (data.failed) {
      this.continueFailed = true;
      if (!keepOld) {
        this.continueRecentRows = [];
        this.continueFavoriteRows = [];
        this.continueLaterRows = [];
        this.continueCandidates = [];
        this.continueTotalNotes = 0;
      }
      return;
    }
    this.continueFailed = false;
    this.continueRecentRows = data.recent;
    this.continueFavoriteRows = data.favorites;
    this.continueLaterRows = data.later;
    this.continueCandidates = data.candidates;
    this.continueTotalNotes = data.totalNotes;
    this.continueUpdatedLabel = '更新于 ' + this.todoClockLabel(Date.now());
    this.refreshLaterPaths();
  }

  /** v2.76 可选待办摘要：复用 v2.74 scanTodoFor 数据口径，只取当前库未完成数量。 */
  private async loadContinueTodo(): Promise<void> {
    const generation: number = ++this.continueTodoGeneration;
    const vaultId: string = this.currentVaultId;
    if (vaultId.length === 0) {
      this.continueTodoLoading = false;
      this.continueTodoFailed = false;
      this.continueTodoCount = -1;
      return;
    }
    if (this.topView === 'continue' && vaultId === this.currentVaultId) {
      this.continueTodoLoading = true;
    }
    const outcome: TodoScanOutcome = await scanTodoFor(VaultRegistry.get(), vaultId);
    if (generation !== this.continueTodoGeneration || vaultId !== this.currentVaultId) {
      return;
    }
    this.continueTodoLoading = false;
    if (outcome.failed) {
      this.continueTodoFailed = true;
      this.continueTodoCount = -1;
      return;
    }
    this.continueTodoFailed = false;
    this.continueTodoCount = outcome.tasks.length;
  }

  /** 工作台手动刷新 / 重试：保留旧列表，按当前库重取；读取中不重入。 */
  private refreshContinuePage(): void {
    if (this.topView !== 'continue' || this.continueLoading || this.continueRefreshing) {
      return;
    }
    void this.loadContinueWorkspace(true);
    void this.loadContinueTodo();
  }

  /** 工作台点行 / 回看打开笔记：走既有 onSelectFile 链路（含未保存稿保护）。 */
  private openContinueNote(relPath: string): void {
    if (this.topView !== 'continue' || relPath.length === 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    let exists: boolean = false;
    try {
      const meta: VaultFileStat | null = VaultRegistry.get().accessFor(vaultId).stat(relPath);
      exists = meta !== null && meta !== undefined && !meta.isDir;
    } catch (error) {
      exists = false;
    }
    if (!exists) {
      promptAction.showToast({ message: '这篇笔记已不在当前库中，列表将更新' });
      void this.loadContinueWorkspace(true);
      return;
    }
    this.continueGeneration++;
    this.continueTodoGeneration++;
    this.continueLoading = false;
    this.continueRefreshing = false;
    this.continueTodoLoading = false;
    this.topView = 'note';
    this.scheduleWorkspaceSessionSave();
    this.onSelectFile(relPath, this.activePane, true);
  }

  /** 回看一篇旧笔记：从当时候选池随机取一篇，消失则安全提示并刷新。 */
  private pickOlderFromContinue(): void {
    if (this.topView !== 'continue') {
      return;
    }
    if (this.continueCandidates.length === 0 || this.continueFailed) {
      return;
    }
    const picked: string = ContinueWorkspaceLogic.pickOld(this.continueCandidates, Math.random());
    if (picked.length === 0) {
      return;
    }
    this.openContinueNote(picked);
  }

  /** 待办摘要点击：回工作区后走既有全库待办打开链路。 */
  private openTodoFromContinue(): void {
    if (this.topView !== 'continue') {
      return;
    }
    this.continueGeneration++;
    this.continueTodoGeneration++;
    this.continueLoading = false;
    this.continueRefreshing = false;
    this.continueTodoLoading = false;
    this.topView = 'note';
    this.scheduleWorkspaceSessionSave();
    void this.openTodoPage();
  }

  /**
   * 扫描当前库未完成任务并回填页面状态。
   * 过期 / 跨库结果按 currentVaultId + 代次丢弃；不把旧库或旧代次的结果显示到当前域。
   * keepList=true 的「刷新」保留旧清单可读（todoRefreshing）；首读走骨架（todoLoading）。
   */
  private async scanTodo(vaultId: string, keepList: boolean): Promise<void> {
    const generation: number = ++this.todoScanGeneration;
    if (this.topView === 'todo' && vaultId === this.currentVaultId) {
      if (keepList && this.todoUpdatedLabel.length > 0) {
        this.todoRefreshing = true;
      } else {
        this.todoLoading = true;
      }
    }
    const outcome: TodoScanOutcome = await scanTodoFor(VaultRegistry.get(), vaultId);
    if (generation !== this.todoScanGeneration || vaultId !== this.currentVaultId) {
      return;
    }
    this.todoLoading = false;
    this.todoRefreshing = false;
    if (outcome.failed) {
      this.todoScanFailed = true;
      this.todoTasks = [];
      this.todoHasNotes = false;
      this.todoFailedCount = 0;
      this.todoCount = -1;
      if (this.topView === 'todo') {
        this.todoUpdatedLabel = '';
      }
      return;
    }
    this.todoScanFailed = false;
    this.todoTasks = outcome.tasks;
    this.todoHasNotes = outcome.totalNotes > 0;
    this.todoFailedCount = outcome.failedCount;
    this.todoCount = outcome.tasks.length;
    if (this.topView === 'todo') {
      this.todoUpdatedLabel = '更新于 ' + this.todoClockLabel(Date.now());
    }
  }

  /** 待办页刷新 / 重试读取入口（刷新中与写回中防重入；保留旧清单）。 */
  private async refreshTodoPage(): Promise<void> {
    if (this.topView !== 'todo' || this.todoLoading || this.todoRefreshing ||
      this.todoBusyTaskId.length > 0) {
      return;
    }
    this.clearTodoFeedback();
    this.todoToday = todoLocalDate(Date.now());
    await this.scanTodo(this.currentVaultId, true);
  }

  /** 进入待办页 / 切换库时清空上一次的写回提示。 */
  private clearTodoFeedback(): void {
    this.todoErrorMessage = '';
    this.todoNoticeMessage = '';
  }

  private todoShortText(text: string): string {
    const limit: number = 24;
    return text.length > limit ? text.substring(0, limit) + '…' : text;
  }

  private todoClockLabel(nowMs: number): string {
    const date: Date = new Date(nowMs);
    return date.getHours().toString().padStart(2, '0') + ':' +
      date.getMinutes().toString().padStart(2, '0');
  }

  /** 最新正文 → 1-based 行号（仅用于预览滚动定位）。 */
  private todoLineAtOffset(content: string, offset: number): number {
    let line: number = 1;
    const limit: number = Math.max(0, Math.min(offset, content.length));
    for (let i: number = 0; i < limit; i++) {
      if (content.charAt(i) === '\n') {
        line++;
      }
    }
    return line;
  }

  /**
   * 侧栏「待办」入口的未完成数：延迟去抖后在后台扫当前库。
   * 待办页打开时由页面自己的 scanTodo 负责（这里直接跳过，避免两套回包互相覆盖）。
   */
  private scheduleTodoCountRefresh(delayMs: number = 0): void {
    if (this.todoCountTimer !== -1) {
      clearTimeout(this.todoCountTimer);
    }
    this.todoCountTimer = setTimeout((): void => {
      this.todoCountTimer = -1;
      if (this.topView === 'todo') {
        return;
      }
      void this.refreshTodoCount();
    }, delayMs);
  }

  private async refreshTodoCount(): Promise<void> {
    const vaultId: string = this.currentVaultId;
    if (vaultId.length === 0) {
      this.todoCount = -1;
      return;
    }
    const generation: number = ++this.todoCountGeneration;
    const outcome: TodoScanOutcome = await scanTodoFor(VaultRegistry.get(), vaultId);
    if (generation !== this.todoCountGeneration || vaultId !== this.currentVaultId ||
      this.topView === 'todo') {
      return;
    }
    this.todoCount = outcome.failed ? -1 : outcome.tasks.length;
  }

  /** 笔记保存成功后的待办联动：待办页打开时重扫；否则空闲更新侧栏未完成数。 */
  private onTodoSourceMayHaveChanged(): void {
    if (this.topView === 'todo') {
      void this.scanTodo(this.currentVaultId, true);
    } else {
      this.scheduleTodoCountRefresh(1800);
    }
  }

  /**
   * 74.3 / D4：从待办页勾选完成。
   * 先取最新可信正文：来源笔记正被编辑器持有则用编辑器最新 buffer（含未保存编辑），否则读磁盘；
   * 用纯逻辑只替换那一个 `[ ]` 标记，再经 NoteService.saveNote 的 expectedContent 前置校验
   * 在既有写队列里落盘（AtomicFile + STALE 冲突保护）。成功后用既有 readAndPush /
   * readRightAndPush 刷新打开中的编辑器与预览；失败不先改编辑器与列表（任务保持未完成），
   * 显示原因并重扫列表。
   */
  private async toggleTodoFromPage(task: TodoTask): Promise<void> {
    if (this.topView !== 'todo' || this.todoBusyTaskId.length > 0 || this.currentVaultId.length === 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const path: string = task.path;
    this.clearTodoFeedback();
    this.todoBusyTaskId = task.id;
    const leftOpen: boolean = this.currentFilePath === path && this.leftSession !== null &&
      this.leftSession.isFor(vaultId, path) && this.editorBridge.ready;
    const rightOpen: boolean = this.rightFilePath === path && this.rightSession !== null &&
      this.rightSession.isFor(vaultId, path) && this.rightEditorBridge.ready;
    let latestText: string = '';
    try {
      if (leftOpen && rightOpen) {
        latestText = (await this.sharedNoteEditor().getContentSnapshot()).text;
      } else if (leftOpen) {
        latestText = (await this.editorBridge.getContentSnapshot()).text;
      } else if (rightOpen) {
        latestText = (await this.rightEditorBridge.getContentSnapshot()).text;
      }
    } catch (_error) {
      this.finishTodoToggleFailure('这一条没有改成已完成：未能读取打开中的笔记，未写入任何内容。请稍后重试。', vaultId);
      return;
    }
    if (vaultId !== this.currentVaultId) {
      this.todoBusyTaskId = '';
      return;
    }
    if (!leftOpen && !rightOpen) {
      const diskText: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, path);
      if (diskText === null) {
        this.finishTodoToggleFailure('这一条没有改成已完成：来源笔记读取失败，未写入任何内容。', vaultId);
        return;
      }
      latestText = diskText;
    }
    const toggle: TodoToggleResult = toggleTodoTaskInText(latestText, task);
    if (!toggle.applied) {
      this.finishTodoToggleFailure('这一条没有改成已完成：原笔记内容已经变化，请刷新后再试。', vaultId);
      return;
    }
    try {
      await NoteService.saveNote(VaultRegistry.get(), vaultId, path, toggle.text, latestText);
    } catch (error) {
      const message: string = error instanceof Error ? error.message : '';
      const conflict: boolean = message.indexOf('STALE_CONTENT') >= 0;
      this.finishTodoToggleFailure(conflict
        ? '这一条没有改成已完成：保存时发现原笔记刚刚有了新改动。为避免覆盖，你的勾选没有写入。'
        : '这一条没有改成已完成：保存失败，原笔记未改动。请稍后重试。', vaultId);
      return;
    }
    if (vaultId !== this.currentVaultId) {
      this.todoBusyTaskId = '';
      return;
    }
    // 保存成功：清理已落盘的恢复草稿、记一次自动历史快照，并刷新打开中的编辑器与预览。
    await this.clearEditorDraftAfterSave(vaultId, path, toggle.text);
    if (leftOpen || rightOpen) {
      // 编辑器最新 buffer 已整段落盘（含本次勾选）：旧基线草稿被本次保存取代，
      // 清掉它可避免随后重载编辑器时误报「恢复草稿无法安全应用」。
      try {
        await NoteDraftService.discardPath(VaultRegistry.get(), vaultId, path);
      } catch (_error) {
        // 草稿清理失败不阻断已成功的正式保存；下次打开仍走既有恢复流程。
      }
    }
    void NoteHistoryService.saveSnapshot(VaultRegistry.get(), vaultId, path, toggle.text, 'auto')
      .catch((error: BusinessError): void => {
        hilog.warn(DOMAIN, TAG, '待办写回后自动历史留档失败 code=%{public}d', error.code);
      });
    this.todoBusyTaskId = '';
    if (vaultId === this.currentVaultId) {
      const leftHolds: boolean = this.currentFilePath === path;
      const rightHolds: boolean = this.rightFilePath === path;
      if (leftHolds) {
        await this.readAndPush(path, false);
      }
      if (rightHolds) {
        await this.readRightAndPush(path);
      }
    }
    this.todoNoticeMessage = '已完成「' + this.todoShortText(task.text) + '」；只改了这一行，其余原文未动。';
    if (this.topView === 'todo' && vaultId === this.currentVaultId) {
      await this.scanTodo(vaultId, true);
    } else {
      this.scheduleTodoCountRefresh(0);
    }
  }

  /** 写回失败统一收口：保持未完成（不先移出列表）、显示原因并重扫最新原文。 */
  private finishTodoToggleFailure(message: string, vaultId: string): void {
    this.todoBusyTaskId = '';
    this.todoErrorMessage = message;
    this.todoNoticeMessage = '';
    if (vaultId === this.currentVaultId && this.topView === 'todo') {
      void this.scanTodo(vaultId, true);
    }
  }

  /** 等 onSelectFile 的异步加载收尾（打开请求归零且目标路径就位）；失败超时返回 false。 */
  private async waitForTodoSourceOpen(pane: string, path: string, vaultId: string): Promise<boolean> {
    for (let i: number = 0; i < 80; i++) {
      if (this.currentVaultId !== vaultId || this.topView !== 'note') {
        return false;
      }
      if (this.workspaceOpenRequests === 0 && this.paneFilePath(pane) === path) {
        return true;
      }
      await new Promise<void>((resolve: () => void): void => {
        setTimeout(resolve, 50);
      });
    }
    return false;
  }

  /**
   * 74.3 / D3：从待办条目回原文。复用既有打开 / 切栏链路（onSelectFile → loadFile / loadRightFile），
   * 打开后以最新正文（打开中的编辑器 buffer 优先，否则磁盘）重新定位同文案任务并滚动到可见；
   * 不选中任务文字、不改原文。内容已变 / 唯一性不明时只打开笔记并提示未定位。
   */
  private async openTodoTaskSource(task: TodoTask): Promise<void> {
    if (this.topView !== 'todo' || this.currentVaultId.length === 0 || this.todoBusyTaskId.length > 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const path: string = task.path;
    if (!NoteService.exists(VaultRegistry.get(), vaultId, path)) {
      this.todoErrorMessage = '来源笔记已不在当前库，这条待办可能已经移动或删除。';
      this.todoNoticeMessage = '';
      await this.scanTodo(vaultId, true);
      return;
    }
    let pane: string = 'left';
    if (this.currentFilePath === path) {
      pane = 'left';
    } else if (this.rightFilePath === path) {
      pane = 'right';
    } else {
      pane = this.experienceMode === 'simple'
        ? this.simpleWorkspacePane() : (this.activePane === 'right' ? 'right' : 'left');
    }
    // 离开待办页：作废在途扫描回包、清理本页瞬时提示，回之前的笔记工作区。
    this.todoScanGeneration++;
    this.todoLoading = false;
    this.todoRefreshing = false;
    this.clearTodoFeedback();
    this.topView = 'note';
    this.scheduleWorkspaceSessionSave();
    this.onSelectFile(path, pane, false);
    const opened: boolean = await this.waitForTodoSourceOpen(pane, path, vaultId);
    if (!opened) {
      if (this.currentVaultId === vaultId && this.topView === 'note') {
        promptAction.showToast({ message: '来源笔记未能打开，请稍后重试' });
      }
      return;
    }
    // 让出一帧，等编辑器 / 预览接收本次内容并完成首屏排版。
    await new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, 0);
    });
    if (this.currentVaultId !== vaultId || this.topView !== 'note') {
      return;
    }
    const editor: EditorBridge = pane === 'right' ? this.rightEditorBridge : this.editorBridge;
    let content: string = '';
    let fromEditor: boolean = false;
    if (editor.ready) {
      try {
        content = await editor.getContent();
        fromEditor = true;
      } catch (_error) {
        fromEditor = false;
      }
    }
    if (!fromEditor) {
      const diskText: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, path);
      if (diskText === null) {
        promptAction.showToast({ message: '来源笔记读取失败，未能定位到这条待办' });
        return;
      }
      content = diskText;
    }
    const offset: number = locateTodoTaskOffset(content, task);
    if (offset < 0) {
      promptAction.showToast({ message: '原文内容已变化，未能定位到这条待办' });
      return;
    }
    const anchorLine: number = this.todoLineAtOffset(content, offset);
    const lineStart: number = todoLineStartOffset(content, offset);
    const simpleMode: boolean = this.experienceMode === 'simple';
    const editorVisible: boolean = simpleMode ? false
      : (pane === 'right' ? this.rightEditing : this.smMode === 'edit');
    if (editorVisible) {
      editor.scrollToOffset(lineStart);
    } else {
      const preview: PreviewBridge = pane === 'right' ? this.rightPreviewBridge : this.previewBridge;
      preview.expandHeadingFoldsForLine(anchorLine);
      const target: PreviewFollowAnchor = {
        line: anchorLine,
        lineProgress: 0,
        viewportRatio: 0.4,
        atStart: false,
        atEnd: false
      };
      preview.scrollToSourceLine(target);
    }
  }

  /** 34.6：知识图谱整页隐藏系统栏，深空表面内容色用 light；先回收旧票防重入。 */
  private requestGraphSystemBars(): void {
    this.releaseGraphSystemBars();
    const appearance: SystemBarAppearance = {
      contentStyle: 'light',
      statusBarColor: SystemBarColors.transparent
    };
    this.graphBarTicket = SystemBarController.get().enter('hidden', appearance);
  }

  /** 34.6：图谱关闭成对回收，异常路径（onSelectFile 退出 / 返回键）都过这里。 */
  private releaseGraphSystemBars(): void {
    if (this.graphBarTicket !== null) {
      SystemBarController.get().exit(this.graphBarTicket);
      this.graphBarTicket = null;
    }
  }

  /**
   * 34.6：预览 Web 图片查看器开合 → 系统栏成对显隐。
   * 两个预览 Web 共用一个票：任一打开即取票隐藏，全部关闭（或沉浸阅读接管）才回收。
   */
  private handleImageViewerBars(open: boolean): void {
    if (open) {
      if (this.imageViewerBarTicket === null) {
        const appearance: SystemBarAppearance = {
          contentStyle: 'default',
          statusBarColor: SystemBarColors.transparent
        };
        this.imageViewerBarTicket = SystemBarController.get().enter('hidden', appearance);
      }
    } else if (this.imageViewerBarTicket !== null) {
      SystemBarController.get().exit(this.imageViewerBarTicket);
      this.imageViewerBarTicket = null;
    }
  }

  /**
   * v2.13 验收反馈：空闲复查当前库是否存在双链（复用双链索引，分块构建不卡 UI），
   * 决定「知识图谱」两处菜单入口的显隐；索引构建失败不隐藏入口（图谱页自带失败态）。
   */
  private scheduleWikiLinkPresenceRefresh(): void {
    if (this.wikiLinkPresenceTimer >= 0) {
      clearTimeout(this.wikiLinkPresenceTimer);
    }
    this.wikiLinkPresenceTimer = setTimeout((): void => {
      this.wikiLinkPresenceTimer = -1;
      const vaultId: string = this.currentVaultId;
      WikiLinkService.hasLinks(VaultRegistry.get(), vaultId).then((has: boolean): void => {
        if (this.currentVaultId === vaultId) {
          this.vaultHasWikiLinks = has;
        }
      });
    }, 0);
  }

  /**
   * v2.13 13.10：图谱数据回调——双链索引导出快照，再经纯逻辑层构图。
   * WikiLinkGraphEdge 与 GraphEdge 是两个名字的接口（arkts-no-structural-typing，
   * api_notes T9），逐条拷贝成 GraphEdge 后交给 buildData；失败给 null 走页面空态。
   */
  private loadGraphDataForGraph(): Promise<GraphData | null> {
    return WikiLinkService.graphSnapshot(VaultRegistry.get(), this.currentVaultId)
      .then((snapshot: WikiLinkGraphSnapshot): GraphData | null => {
        if (snapshot.failed) {
          return null;
        }
        const edges: GraphEdge[] = [];
        for (let i = 0; i < snapshot.edges.length; i++) {
          edges.push({ source: snapshot.edges[i].source, target: snapshot.edges[i].target });
        }
        return KnowledgeGraphService.buildData(snapshot.files, edges, snapshot.mtimes);
      });
  }

  /**
   * 扫描当前库并回填统计缓存（52.1：分块读取不阻塞 UI）。
   * 弹窗与空闲刷新共用这一次扫描；切库后的过期结果按 vaultId 丢弃。
   * 重构分析 1.4：扫描流程（取 access + 委托 + 异常收敛）外移 model/VaultStatsFlow.ets，
   * 此处只留 @State 回填与过期丢弃。
   */
  private async scanVaultStats(vaultId: string): Promise<VaultStatsScanOutcome> {
    const outcome: VaultStatsScanOutcome = await scanVaultStatsFor(VaultRegistry.get(), vaultId);
    if (this.currentVaultId === vaultId) {
      this.vaultStatsFailed = outcome.failed;
      this.vaultStatsModel = outcome.model !== null ? outcome.model : emptyStatsModel();
      this.vaultStatsScanning = false;
    }
    return outcome;
  }

  /** v1.58 §5：冷启动 / 切库后把首次扫描排到空闲时机，不进首帧关键路径。 */
  private scheduleIdleStatsRefresh(): void {
    if (!this.statsEnabled) {
      return;
    }
    if (this.statsIdleTimer >= 0) {
      clearTimeout(this.statsIdleTimer);
    }
    this.vaultStatsModel = emptyStatsModel();
    this.vaultStatsFailed = false;
    this.vaultStatsScanning = true;
    this.statsIdleTimer = setTimeout((): void => {
      this.statsIdleTimer = -1;
      void this.scanVaultStats(this.currentVaultId);
    }, 0);
  }

  /** Agent 引用栏连写条本周圆点（最后一周 7 天；未来日为 false）。 */
  private statsWeekFlags(): boolean[] {
    return currentWeekFlagsOf(this.vaultStatsModel.weeks);
  }

  /** 首页角标仅查询本地 Git 状态；失败或非 Git 库时清掉旧数值，不做后台同步。
   *  2026-11-15 起 GitNativeService 动态加载 libgit2_napi.so（冷启动优化），本方法随之异步化。 */
  private async refreshGitAheadCommitCount(): Promise<void> {
    const entry: VaultEntry | null = VaultRegistry.get().currentEntry();
    if (entry === null || entry.type !== 'git') {
      this.gitAheadCommitCount = 0;
      return;
    }
    try {
      const repositoryPath: string = VaultRegistry.get().vaultDirOf(entry.id);
      const state = await GitNativeService.repositoryState(repositoryPath, entry.pushBranch ?? 'xt2');
      this.gitAheadCommitCount = state.trackingKnown && state.aheadCount > 0 ? state.aheadCount : 0;
    } catch (_error) {
      this.gitAheadCommitCount = 0;
    }
  }

  private gitAheadBadgeLabel(): string {
    return this.gitAheadCommitCount > 99 ? '99+' : this.gitAheadCommitCount.toString();
  }

  /** 导入成功后复用正式切库保护；克隆与失败清理由 GitImportService 统一处理。 */
  private async importGitAndSwitch(draft: GitImportDraft,
    onProgress: (stage: string) => void): Promise<GitImportOutcome> {
    const outcome: GitImportOutcome = await GitImportService.run(draft, onProgress);
    if (outcome.status !== 'success') {
      return outcome;
    }
    onProgress('正在切换知识库…');
    await this.switchVault(outcome.vaultId);
    const switched: boolean = this.currentVaultId === outcome.vaultId;
    if (switched) {
      this.topView = 'note';
    }
    onProgress('导入完成');
    const toastMessage: string = switched ? '已导入 ' + outcome.vaultId
      : '已导入 ' + outcome.vaultId + '，切换未完成，可从知识库列表进入';
    try {
      promptAction.showToast({ message: outcome.warning.length > 0
        ? toastMessage + '；' + outcome.warning : toastMessage });
    } catch (_toastError) {
      // 提示组件异常不能把已完成登记 / 切库误报成 Git 导入失败。
    }
    return outcome;
  }

  private async openGitSyncDialog(): Promise<void> {
    if (!await this.flushWorkspaceSaves()) {
      promptAction.showToast({ message: '当前笔记未保存，暂不能打开 Git 同步' });
      return;
    }
    this.moreMenuOpen = false;
    const entry: VaultEntry | null = VaultRegistry.get().currentEntry();
    if (entry === null || entry.type !== 'git') {
      promptAction.showToast({ message: '当前库不是 Git 库' });
      return;
    }
    // v1.76：同步从 CustomDialog 浮窗改为全屏页（topView 切换，与设置页同范式）。
    this.gitSyncBusy = false;
    this.gitsyncReturnView = this.topView === 'note' ? 'note' : this.topView;
    this.gitsyncEntryId = entry.id;
    this.topView = 'gitsync';
    this.scheduleWorkspaceSessionSave();
  }

  /** v1.76：退出同步全屏页，回到进入前的视图并还原焦点。 */
  private returnFromGitSync(): void {
    if (this.gitSyncBusy) {
      return;
    }
    this.topView = this.gitsyncReturnView;
    this.focusMoreMenuOnAppear = this.gitsyncReturnView === 'note';
    this.scheduleWorkspaceSessionSave();
    const focusId: string = this.isSingleScreenLayout()
      ? 'workspace-more-button' : 'git-sync-button';
    setTimeout((): void => { FocusRequest.safely(this.getUIContext(), focusId); }, 0);
  }

  // ===== v2.38 华为云空间同步（特性开关默认关；关闭态不进任何方法体的真机分支）=====

  /**
   * 懒装配云同步服务（38.1 装配隔离）。仅在特性打开且路由可达时调用：
   * 关闭态本方法不被任何入口触达，设备端口（@ohos.file.cloudSync）永不被 new。
   * 三端口共用同一个 VaultPathResolver，保证 cloudFileDir/vaults 拼接规则只有一份（硬约束14）。
   */
  private ensureCloudService(): CloudSyncService | null {
    if (!this.cloudFeatureOn || !cloudRouteReachable()) {
      return null;
    }
    if (this.cloudService !== null) {
      return this.cloudService;
    }
    const context: common.UIAbilityContext = VaultRegistry.get().abilityContext();
    const resolver: VaultPathResolver = new VaultPathResolver(context);
    const ports: DeviceCloudSyncPorts = createDeviceCloudSyncPorts(resolver);
    const service: CloudSyncService =
      new CloudSyncService(ports.syncPort, ports.cachePort, ports.manifestPort);
    service.attach();
    this.cloudService = service;
    this.cloudSyncSnapshot = service.currentSnapshot();
    return service;
  }

  /** v2.93：迁移服务与云服务同生命周期，特性关闭时 ensureCloudService 返回 null。 */
  private ensureMigrationService(): VaultMigrationService | null {
    if (!this.cloudFeatureOn) {
      return null;
    }
    const cloud: CloudSyncService | null = this.ensureCloudService();
    if (cloud === null) {
      return null;
    }
    if (this.migrationService === null) {
      this.migrationService = new VaultMigrationService(
        VaultRegistry.get().abilityContext(), VaultRegistry.get(), cloud);
    }
    return this.migrationService;
  }

  /** 刷新卡片上的「继续迁移」标记：有 journal 的库不论 pre/post-commit 都显示续跑入口。 */
  private refreshMigrationPending(): void {
    const service: VaultMigrationService | null = this.migrationService;
    const ids: string[] = [];
    const directions: string[] = [];
    if (service !== null) {
      const entries: VaultEntry[] = VaultRegistry.get().list();
      for (let i: number = 0; i < entries.length; i++) {
        const journal: MigrationJournal | null = service.journalOf(entries[i].id);
        if (journal !== null) {
          ids.push(entries[i].id);
          directions.push(journal.direction);
        }
      }
    }
    this.migrationPendingIds = ids;
    this.migrationPendingDirections = directions;
  }

  /** 单飞 sweep：启动 / 进库管理 / 迁移弹窗前都可能触发，避免并发重复执行同一批 journal。 */
  private sweepCommittedMigrations(): Promise<number> {
    if (this.migrationSweepTask !== null) {
      return this.migrationSweepTask;
    }
    const task: Promise<number> = this.runMigrationSweep();
    this.migrationSweepTask = task;
    task.then((): void => {
      if (this.migrationSweepTask === task) {
        this.migrationSweepTask = null;
      }
    }, (): void => {
      if (this.migrationSweepTask === task) {
        this.migrationSweepTask = null;
      }
    });
    return task;
  }

  private async runMigrationSweep(): Promise<number> {
    if (!this.cloudFeatureOn) {
      return 0;
    }
    const service: VaultMigrationService | null = this.ensureMigrationService();
    if (service === null) {
      return 0;
    }
    let completed: number = 0;
    try {
      completed = await service.sweepCommitted();
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'migration sweep failed');
      this.refreshMigrationPending();
      return 0;
    }
    this.refreshMigrationPending();
    if (completed > 0) {
      this.refreshFromRegistry();
      this.refreshCloudVaultRows();
      if (this.currentVaultId.length > 0) {
        try {
          await this.refreshWorkspaceAfterPull();
        } catch (error) {
          hilog.warn(DOMAIN, TAG, 'workspace refresh after migration sweep failed');
        }
      }
    }
    return completed;
  }

  /**
   * 引导用户跳转「系统云空间设置」（v2.38 增补，用户 m07424：开关打开后必须主动带路）。
   * 系统侧应用级云同步开关无代开 API（AN5），只能把用户送到系统页面手动打开。
   * 设备侧降级链流程已外移 model/CloudSettingsFlow.ets（重构分析 1.4 延伸），
   * 此处保留同名薄委托，两个触发点（设置开关 / 云同步页回调）接线不变。
   */
  private async openSystemCloudSettings(): Promise<void> {
    await openSystemCloudSettingsFlow(VaultRegistry.get());
  }

  /** 从注册表筛云库并映射为 CloudSyncPage 的行模型（含篇数，取不到给 0）。 */
  private refreshCloudVaultRows(): void {
    // 筛选 / 映射外移 model/VaultManagerSummaries，此处只做 @State 回填。
    this.cloudVaultRows =
      buildCloudVaultRows(VaultRegistry.get(), this.vaultManagerShareSummaries);
  }

  /** 打开云同步全屏页（库管理入口卡进入；仿 openGitSyncDialog 的视图栈范式）。 */
  private openCloudSync(): void {
    if (!cloudEntryVisible()) {
      return; // 双保险：入口可见性门控（正常流程下入口卡不渲染，点不到）
    }
    const service: CloudSyncService | null = this.ensureCloudService();
    if (service === null) {
      promptAction.showToast({ message: '当前版本未启用华为云空间同步' });
      return;
    }
    this.refreshCloudVaultRows();
    this.cloudReturnView = this.topView === 'note' ? 'note' : this.topView;
    this.topView = 'cloudsync';
    this.scheduleWorkspaceSessionSave();
  }

  /** 退出云同步全屏页，回到进入前的视图。 */
  private returnFromCloudSync(): void {
    this.topView = this.cloudReturnView;
    this.scheduleWorkspaceSessionSave();
  }

  /** 「立即同步 / 重试 / 重新检测」意图：节流与状态机都在服务内，Index 只回灌快照。 */
  private async triggerCloudSync(): Promise<void> {
    const service: CloudSyncService | null = this.ensureCloudService();
    if (service === null) {
      return;
    }
    await service.triggerSync();
    this.cloudSyncSnapshot = service.currentSnapshot();
  }

  private migrationEntryById(id: string): VaultEntry | null {
    const entries: VaultEntry[] = VaultRegistry.get().list();
    for (let i: number = 0; i < entries.length; i++) {
      if (entries[i].id === id) {
        return entries[i];
      }
    }
    return null;
  }

  /** v2.93：库卡片迁移入口 → 确认 / 进度 / 失败续跑弹窗（迁移引擎只在 service 内运行）。 */
  private async openMigrationDialog(id: string): Promise<void> {
    if (!this.cloudFeatureOn) {
      return;
    }
    const pendingIndex: number = this.migrationPendingIds.indexOf(id);
    const pendingDirection: string = pendingIndex >= 0 &&
      pendingIndex < this.migrationPendingDirections.length
      ? this.migrationPendingDirections[pendingIndex] : '';
    if (!await this.flushWorkspaceSaves()) {
      promptAction.showToast({ message: '当前笔记未保存，暂不能迁移知识库' });
      return;
    }
    // 打开库管理页时的 sweep 可能仍在收尾；等它结束后再决定是继续弹窗还是已经完成。
    if (this.migrationSweepTask !== null) {
      try {
        await this.migrationSweepTask;
      } catch (error) {
        // sweep 自身已捕获错误，这里只防御 Promise 链异常。
      }
    }
    const service: VaultMigrationService | null = this.ensureMigrationService();
    if (service === null) {
      return;
    }
    const entry: VaultEntry | null = this.migrationEntryById(id);
    if (entry === null) {
      return;
    }
    const journal: MigrationJournal | null = service.journalOf(id);
    if (pendingDirection.length > 0 && journal === null) {
      // 刚被 sweep 自动补完：不要按翻转后的 rootKind 反向再发起一次迁移。
      promptAction.showToast({
        message: pendingDirection === MIGRATION_TO_CLOUD ? '已迁移到华为云空间' : '已迁回本机'
      });
      this.refreshFromRegistry();
      this.refreshCloudVaultRows();
      return;
    }
    const cloudReady: boolean = this.cloudFeatureOn && this.cloudSyncSnapshot.status !== 'disabled';
    const entryRootKind: string = entry.rootKind !== undefined ? entry.rootKind : 'sandbox';
    const directionFromKind: string = migrationEntryAvailability(
      entryRootKind, entry.type, this.cloudFeatureOn, cloudReady).direction;
    const direction: string = journal !== null ? journal.direction
      : (pendingDirection.length > 0 ? pendingDirection : directionFromKind);
    if (direction.length === 0 || direction === 'none') {
      return;
    }
    if (journal === null && service.targetOccupied(id, direction)) {
      promptAction.showToast({ message: '目标位置已有同名内容，请先重命名后再迁移' });
      return;
    }
    const stats: MigrationTreeStats = service.sourceStats(id, direction);
    const plan: MigrationSweepPlan = service.planFor(id);
    this.migrationDialogCtl = new CustomDialogController({
      builder: VaultMigrationDialog({
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        vaultId: id,
        vaultName: entry.id,
        migrationDirection: direction,
        fileCount: stats.fileCount,
        totalBytes: stats.totalBytes,
        pendingStage: plan.stage,
        onRun: (vaultId: string, runDirection: string,
          hooks: MigrationRunHooks): Promise<MigrationRunResult> => {
          return service.migrate(vaultId, runDirection, hooks);
        },
        onAbandon: async (vaultId: string, cancelled: boolean): Promise<void> => {
          await service.abandon(vaultId);
          this.refreshFromRegistry();
          this.refreshCloudVaultRows();
          promptAction.showToast({
            message: cancelled ? '已取消迁移，原库未受影响' : '已放弃迁移，原库未受影响'
          });
        },
        onFailureStage: (vaultId: string): string => {
          return service.planFor(vaultId).stage;
        },
        onCompleted: async (vaultId: string, runDirection: string,
          result: MigrationRunResult): Promise<void> => {
          if (result.completed) {
            await this.finishMigrationSuccess(vaultId, runDirection);
          }
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.migrationDialogCtl.open();
  }

  private async finishMigrationSuccess(vaultId: string, runDirection: string): Promise<void> {
    this.refreshMigrationPending();
    this.refreshVaultManagerShareSummaries();
    this.refreshFromRegistry();
    this.refreshCloudVaultRows();
    if (this.currentVaultId === vaultId) {
      try {
        await this.refreshWorkspaceAfterPull();
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'workspace refresh after migration failed');
      }
    }
    promptAction.showToast({
      message: runDirection === MIGRATION_TO_CLOUD ? '已迁移到华为云空间' : '已迁回本机'
    });
  }

  /** 云同步页「新建云空间库」：回库管理并拉起新建对话框（预选云空间由对话框内状态承接）。 */
  private createCloudVaultFromSyncPage(): void {
    this.topView = 'vaults';
    this.openCreateDialog(CLOUD_STORAGE_CLOUD);
  }

  /** 统一导入入口：文件树选择器与库管理页共用。 */
  private async openImportVaultDialog(focusReturnId: string): Promise<void> {
    if (!await this.flushWorkspaceSaves()) {
      promptAction.showToast({ message: '当前笔记未保存，暂不能导入知识库' });
      return;
    }
    this.pendingExternalDirectory = null;
    this.importVaultDialogBusy = false;
    const importOpenedVaultId: string = this.currentVaultId;
    const importSheet: boolean = this.isSingleScreenLayout();
    let focusRestored: boolean = false;
    const restoreImportFocus = (): void => {
      if (focusRestored || focusReturnId.length === 0) {
        return;
      }
      focusRestored = true;
      setTimeout((): void => {
        const targetId: string = this.currentVaultId !== importOpenedVaultId
          ? 'workspace-navigation-button' : focusReturnId;
        FocusRequest.safely(this.getUIContext(), targetId);
      }, 0);
    };
    this.restoreImportTriggerFocus = restoreImportFocus;
    const clearImportDialogState = (): void => {
      this.pendingExternalDirectory = null;
      this.cleanupZipImportState();
      restoreImportFocus();
    };
    this.importVaultCtl = new CustomDialogController({
      builder: ImportVaultDialog({
        singleScreen: importSheet,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onChooseDirectory: (): Promise<string | null> => this.chooseExternalDirectory(),
        onAssociateDirectory: (): Promise<boolean> => this.associateExternalDirectory(),
        onChooseZip: (): Promise<ZipChooseOutcome> => this.chooseZipBackup(),
        onImportZip: (name: string, onProgress: (done: number, total: number) => void): Promise<ZipImportOutcome> =>
          this.importZipBackup(name, onProgress),
        onImportGit: (draft: GitImportDraft, onProgress: (stage: string) => void): Promise<GitImportOutcome> =>
          this.importGitAndSwitch(draft, onProgress),
        // 取消 clone 与预览 ID 直接走服务（原薄包装已外移收口，静默失败语义在服务内）。
        onCancelGitImport: (): void => { void GitNativeService.cancelClone().catch((): void => {}); },
        onPreviewGitVaultId: (remote: string): string => GitImportService.previewVaultId(remote),
        onBusyChange: (busy: boolean): void => { this.importVaultDialogBusy = busy; },
        onCancel: clearImportDialogState
      }),
      cancel: (): void => {
        if (!this.importVaultDialogBusy) {
          clearImportDialogState();
        }
      },
      autoCancel: true,
      alignment: importSheet ? DialogAlignment.Bottom : DialogAlignment.Center,
      customStyle: true,
      onWillDismiss: (action: DismissDialogAction): void => {
        if (!this.importVaultDialogBusy) {
          action.dismiss();
        }
      }
    });
    this.importVaultCtl.open();
  }

  /** 返回选中目录的展示名交给弹窗自己显示；取消返回 null，失败提示后返回 null。 */
  private async chooseExternalDirectory(): Promise<string | null> {
    const authorization: ExternalVaultAuthorizationService =
      createExternalVaultAuthorization(VaultRegistry.get().abilityContext());
    let selection: ExternalDirectorySelection | null = null;
    try {
      selection = await authorization.pickDirectory();
    } catch (_error) {
      this.pendingExternalDirectory = null;
      this.showFailureFeedback('authorization', 'permission', 'unknown', 'not_completed', 'restore_permission',
        '目录尚未关联；请重新选择目录或检查系统授权后重试。');
      throw new Error('目录授权未完成');
    }
    if (selection === null) {
      return null;
    }
    this.pendingExternalDirectory = selection;
    return selection.displayName.length > 0 ? selection.displayName : '已选择目录';
  }

  /** 返回是否关联成功；失败时弹窗保持打开，可换目录重试。 */
  private async associateExternalDirectory(): Promise<boolean> {
    const selection: ExternalDirectorySelection | null = this.pendingExternalDirectory;
    if (selection === null) {
      return false;
    }
    const authorization: ExternalVaultAuthorizationService =
      createExternalVaultAuthorization(VaultRegistry.get().abilityContext());
    let grant: ExternalDirectoryGrant | null = null;
    let registered: VaultEntry | null = null;
    let revokeFailed: boolean = false;
    try {
      grant = await authorization.persistSelection(selection);
      registered = VaultRegistry.get().registerExternal(grant.displayName, grant.uri, grant.grantedAt);
    } catch (error) {
      if (grant !== null) {
        try {
          await authorization.revoke(grant.uri);
        } catch (_revokeError) {
          revokeFailed = true;
        }
      }
      const detail: string = revokeFailed
        ? '知识库未确认登记；授权回收状态未确认，外部笔记未改写。请检查授权和库列表后再处理。'
        : '知识库未完成登记；请重新选择目录后重试，外部笔记未改写。';
      this.pendingExternalDirectory = null;
      this.showFailureFeedback('authorization', 'permission', 'unknown', 'status_unknown', 'check_status', detail);
      return false;
    }

    this.pendingExternalDirectory = null;
    this.importVaultDialogBusy = false;
    this.importVaultCtl?.close();
    this.refreshFromRegistry();
    promptAction.showToast({ message: '目录已关联为知识库' });
    if (registered !== null) {
      void this.switchVault(registered.id);
    }
    this.restoreImportTriggerFocus();
    return true;
  }

  private zipImport(): ZipImportFlow {
    if (this.zipImportFlow === null) {
      this.zipImportFlow = new ZipImportFlow(VaultRegistry.get());
    }
    return this.zipImportFlow;
  }

  /** 36.6：启动时清理上次进程退出可能残留的 ZIP 暂存目录（cacheDir 下，App 私有）。 */
  private cleanupZipImportStaging(): void {
    this.zipImport().cleanupZipImportStaging();
  }

  /** 36.6：换 ZIP / 关闭弹窗时清理暂存文件与解析结果。 */
  private cleanupZipImportState(): void {
    this.zipImport().cleanupZipImportState();
  }

  /** 36.1/36.2：选 ZIP → 暂存复制 → 解析预览；取消 / 失败 / 成功三态回填弹窗。 */
  private async chooseZipBackup(): Promise<ZipChooseOutcome> {
    return this.zipImport().chooseZipBackup();
  }

  /** 36.3–36.7：确认导入成功后 toast + 切库（UI 副作用留在页面层）。 */
  private async importZipBackup(name: string,
    onProgress: (done: number, total: number) => void): Promise<ZipImportOutcome> {
    const outcome: ZipImportOutcome = await this.zipImport().importZipBackup(name, onProgress);
    if (outcome.status === 'ok' && outcome.result !== null) {
      promptAction.showToast({ message: '已导入 ' + outcome.result.noteCount.toString() + ' 篇笔记' });
      void this.switchVault(outcome.result.vaultId);
    }
    return outcome;
  }

  private async openAgent(): Promise<void> {
    if (this.topView !== 'note' || !await this.flushWorkspaceSaves()) {
      return;
    }
    this.moreMenuOpen = false;
    this.topView = 'agent';
  }

  private openSettings(fromView: string, initialTab: string): void {
    this.moreMenuOpen = false;
    this.focusMoreMenuOnAppear = fromView === 'note';
    this.settingsReturnView = fromView;
    this.settingsCategory = initialTab;
    this.settingsDetail = this.isSingleScreenLayout() && fromView === 'agent';
    this.settingsPrivacyPolicyOpen = false;
    this.topView = 'settings';
  }

  private openAgentNote(path: string): void {
    void this.loadAgentNote(path);
  }

  private appBackupService(): ApplicationBackupService {
    if (this.applicationBackupService === null) {
      const registry: VaultRegistry = VaultRegistry.get();
      this.applicationBackupService = new ApplicationBackupService(registry.abilityContext(), registry);
    }
    return this.applicationBackupService;
  }

  private async exportApplicationBackup(): Promise<ApplicationBackupOutcome> {
    if (!await this.flushWorkspaceSaves()) {
      return { status: 'failed', detail: '编辑中的笔记尚未安全保存，备份未生成。请重试。', preview: null };
    }
    this.flushWorkspaceSessionSave(true);
    this.applicationDataSnapshotInProgress = true;
    try {
      return await this.appBackupService().exportToSystemSave();
    } finally {
      this.applicationDataSnapshotInProgress = false;
      this.reschedulePendingNoteSaves();
      this.scheduleWorkspaceSessionSave();
    }
  }

  private async prepareForApplicationRestore(): Promise<boolean> {
    this.cancelPendingNoteSaves();
    if (!await this.flushWorkspaceSaves()) {
      this.reschedulePendingNoteSaves();
      return false;
    }
    this.flushWorkspaceSessionSave(true);
    this.stopWorkspaceSessionSaving();
    this.applicationDataSnapshotInProgress = true;
    return true;
  }

  private applicationRestoreFailed(status: string): void {
    if (status === 'recovery_required') {
      return;
    }
    this.applicationDataSnapshotInProgress = false;
    FullTextSearchService.resumeAfterBackupRestoreFailure();
    this.workspaceSessionSavingEnabled = this.settingsReturnView === 'note';
    this.reschedulePendingNoteSaves();
    this.scheduleWorkspaceSessionSave();
  }

  private async applicationRestoreCompleted(): Promise<void> {
    const registry: VaultRegistry = VaultRegistry.get();
    registry.reloadAfterBackupRestore();
    AgentConfigStore.reloadAfterBackupRestore(registry.abilityContext());
    AgentMemoryStore.reloadAfterBackupRestore(registry);
    AgentRuntime.reloadAfterBackupRestore(registry);
    await FullTextSearchService.resetAfterBackupRestore();

    this.splitLayoutStore = null;
    this.editorPreferenceStore = null;
    this.vaultStatsPreferenceStore = null;
    this.cloudFeaturePreferenceStore = null;
    this.screenSaverPreferenceStore = null;
    this.xiaoyiEntryPreferenceStore = null;
    this.editorExperienceStore = null;
    this.appThemePreferenceStore = null;
    this.recentOpenStore = null;
    this.recentErrorStore = null;
    this.workspaceSessionStore = null;
    this.refreshFromRegistry();
    const appContext = registry.abilityContext();
    const xiaoyiStore: XiaoyiEntryPreferenceStore = new XiaoyiEntryPreferenceStore(appContext);
    this.xiaoyiEntryPreferenceStore = xiaoyiStore;
    this.showXiaoyiDialogEntry = xiaoyiStore.load();
    const editorStore: EditorPreferenceStore = new EditorPreferenceStore(appContext);
    this.editorPreferenceStore = editorStore;
    this.showLineNumbers = editorStore.showLineNumbers();
    this.followPreviewEnabled = editorStore.followPreview();
    this.formatDockActions = editorStore.formatDockActions();
    const statsStore: VaultStatsPreferenceStore = new VaultStatsPreferenceStore(appContext);
    this.vaultStatsPreferenceStore = statsStore;
    this.statsEnabled = statsStore.statsEnabled();
    const cloudFeatureStore: CloudFeaturePreferenceStore = new CloudFeaturePreferenceStore(appContext);
    this.cloudFeaturePreferenceStore = cloudFeatureStore;
    const cloudEnabledAfterRestore: boolean = cloudFeatureStore.cloudSyncEnabled();
    setCloudSyncFeatureEnabled(cloudEnabledAfterRestore);
    this.cloudFeatureOn = cloudEnabledAfterRestore;
    const screenSaverStore: ScreenSaverPreferenceStore = new ScreenSaverPreferenceStore(appContext);
    this.screenSaverPreferenceStore = screenSaverStore;
    this.screenSaverIntervalMs = screenSaverStore.intervalMs();
    const experienceStore: EditorExperienceStore = new EditorExperienceStore(appContext);
    this.editorExperienceStore = experienceStore;
    this.experienceMode = experienceStore.load();
    // v2.67：恢复的备份里也包含外观主题；重建偏好并立即重新应用，避免停留在备份前的模式。
    const themeStore: AppThemePreferenceStore = new AppThemePreferenceStore(appContext);
    this.appThemePreferenceStore = themeStore;
    const restoredThemeMode: AppThemeMode = themeStore.load();
    this.appThemeMode = restoredThemeMode;
    AppStorage.setOrCreate(APP_THEME_MODE_STORAGE_KEY, restoredThemeMode);
    const restoredSystemTheme: AppTheme = this.currentSystemTheme();
    AppStorage.setOrCreate(APP_SYSTEM_THEME_STORAGE_KEY, restoredSystemTheme);
    AppStorage.setOrCreate('appTheme', resolveAppThemeForMode(restoredThemeMode, restoredSystemTheme));
    this.applyAppThemeColorMode(restoredThemeMode);
    const splitStore: SplitLayoutStore = new SplitLayoutStore(appContext);
    this.splitLayoutStore = splitStore;
    const splitState = splitStore.load();
    this.navigationRatio = splitState.navigationRatio;
    this.contentRatio = splitState.contentRatio;
    const sessionStore: WorkspaceSessionStore = new WorkspaceSessionStore(appContext);
    this.workspaceSessionStore = sessionStore;
    this.resetOpenNotesAfterVaultRemoval();
    this.workspaceSessionRestoreStarted = true;
    this.pendingWorkspaceSession = sessionStore.load();
    this.ensureRecentOpenStore();
    this.refreshRecentOpenPaths();
    await this.readAndPush('', false);
    await this.readRightAndPush('');
    this.treeSeq++;
    this.trashSeq++;
    this.topView = 'vaults';
    this.refreshVaultManagerShareSummaries();
    this.applicationDataSnapshotInProgress = false;
    if (this.showXiaoyiDialogEntry) {
      void this.loadAgentKitSlot();
    }
    this.scheduleIdleStatsRefresh();
    // v2.13 验收反馈：备份恢复后同样确认双链存在性（图谱入口显隐）。
    this.scheduleWikiLinkPresenceRefresh();
    promptAction.showToast({
      message: '应用备份已恢复。外部目录请重新检查授权，Git 库请重新填写令牌。'
    });
  }

  private async loadAgentNote(path: string): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const text: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, path);
    if (text === null) {
      this.showFailureFeedback('note', 'read', 'unknown', 'not_completed', 'reopen_note',
        '目标笔记未打开；当前笔记仍保留。请从文件树重新选择或重试。');
      return;
    }
    // Agent 页打开期间 Web 编辑器已卸载；不能 flush 它持有的旧内容覆盖 Agent 写入。
    this.resetSaveFeedback();
    this.currentFilePath = path;
    // 清掉旧会话：readAndPush 完成前任何保存都拒绝（无会话=无写入目标），防旧账本串写。
    this.leftSession = null;
    WorkspaceEditGuard.clear('left', this.currentVaultId, path);
    this.editorDirty = false;
    this.topView = 'note';
    await this.readAndPush(path);
    this.recordPaneOpened(vaultId, path, 'left');
  }

  /**
   * 返回本页（router.back from 导入页等）：注册表的当前库可能已被外部切换
   * （v0.3 导入完成自动切库）—— 与本地 currentVaultId 不一致时对齐上下文。
   */
  onPageShow(): void {
    this.startExternalVaultPolling();
    const regId: string = VaultRegistry.get().currentId();
    if (regId.length > 0 && regId !== this.currentVaultId) {
      void this.adoptExternalVaultSwitch();
      return;
    }
    void this.refreshGitAheadCommitCount();
    if (this.topView === 'todo') {
      // v2.74：从后台回到待办页时刷新，保留旧列表可读，过期回包仍按库 / 代次丢弃。
      this.todoToday = todoLocalDate(Date.now());
      void this.scanTodo(this.currentVaultId, true);
    } else if (this.topView === 'continue') {
      // v2.76：从后台回到工作台时保留旧列表重取当前库，晚回结果按库 / 代次丢弃。
      void this.loadContinueWorkspace(true);
      void this.loadContinueTodo();
    } else {
      this.scheduleTodoCountRefresh(800);
    }
  }

  /** 外部入口切换了当前库：落盘旧库编辑后按 switchVault 的恢复序列对齐本页状态。 */
  private async adoptExternalVaultSwitch(): Promise<void> {
    try {
      if (!await this.flushWorkspaceSaves()) {
        return;
      }
      // v2.82 82.3：外部入口切库同属「切换库」离开点，此刻 currentVaultId 仍是旧库。
      const leavingVaultId: string = this.currentVaultId;
      const leavingLeft: string = this.currentFilePath;
      const leavingRight: string = this.rightFilePath;
      await this.discardQuickNoteIfBlank(leavingVaultId, leavingLeft);
      await this.discardQuickNoteIfBlank(leavingVaultId, leavingRight);
      this.ensureWorkspaceSessionStore();
      // v1.47 47.4：与 switchVault 一致，切库后恢复目标库自己的工作区会话。
      // 注意此刻本页 currentVaultId 还是旧库，目标库以注册表为准。
      const targetSession: WorkspaceSession | null =
        (this.workspaceSessionStore as WorkspaceSessionStore).loadFor(VaultRegistry.get().currentId());
      this.leftOpenRequestId++;
      this.rightOpenRequestId++;
      this.stopWorkspaceSessionSaving();
      this.refreshFromRegistry();
      this.currentFilePath = '';
      this.rightFilePath = '';
      this.rightPaneIntentionallyEmpty = false;
      this.quickSwitchOpen = false;
      this.quickSwitchFiles = [];
      this.recentOpenPaths = [];
      // 直接写 drawerOpen 会让 drawerProgress 悬停在 1：抽屉视觉开着但
      // .enabled(drawerOpen) 已禁用 → 文件列表点任何东西都无反应。必须走同步器。
      this.setDrawerOpen(false);
      this.smMode = 'edit';
      if (targetSession === null) {
        await this.readAndPush('');
        await this.readRightAndPush('');
      } else {
        this.workspaceSessionRestoring = true;
        try {
          await this.applyWorkspaceSession(targetSession);
        } finally {
          this.workspaceSessionRestoring = false;
        }
      }
      this.workspaceSessionSavingEnabled = true;
      this.flushWorkspaceSessionSave(true);
    } catch (error) {
      this.toastRegistryError('切换库失败', error, 'vault', 'switch');
    }
  }

  /** 当前库名（显示名 = 目录名 = id；注册表兜底） */
  private currentVaultName(): string {
    return this.currentVaultId.length > 0 ? this.currentVaultId : '（无库）';
  }

  private currentFileName(): string {
    if (this.currentFilePath.length === 0) {
      return '';
    }
    return this.currentFilePath.substring(this.currentFilePath.lastIndexOf('/') + 1);
  }

  private currentNoteName(): string {
    return noteDisplayName(this.currentFileName());
  }

  private activeNotePane(): string {
    return this.experienceMode === 'simple' ? this.simpleWorkspacePane() : this.activePane;
  }

  private activeFilePath(): string {
    const pane: string = this.activeNotePane();
    return pane === 'right' ? this.rightFilePath : this.currentFilePath;
  }

  /** v2.21 21.2：活动栏顶层图片路径（图片视图盖住栏笔记时，树选中态跟随图片行）。 */
  private activePaneImagePath(): string {
    const pane: string = this.activeNotePane();
    return pane === 'right' ? this.rightImageRelPath : this.leftImageRelPath;
  }

  private activeNoteMenuScopeLabel(): string {
    if (!this.isSingleScreenLayout() && this.isReferenceShown() &&
      this.currentFilePath.length > 0 && this.rightFilePath.length > 0) {
      return '当前笔记 · ' + (this.activeNotePane() === 'right' ? '右栏' : '左栏');
    }
    return '当前笔记';
  }

  private activeEditorBridge(): EditorBridge {
    const pane: string = this.experienceMode === 'simple' ? this.simpleWorkspacePane() : this.activePane;
    return pane === 'right' ? this.rightEditorBridge : this.editorBridge;
  }

  private sharedNoteEditor(): EditorBridge {
    if (this.leftComposing) {
      return this.editorBridge;
    }
    if (this.rightComposing || this.rightEditorDirty ||
      (this.experienceMode === 'simple' ? this.simpleWorkspacePane() === 'right' :
        this.rightEditing && this.activePane === 'right')) {
      return this.rightEditorBridge;
    }
    return this.editorBridge;
  }

  private updateChapterEntries(text: string, path: string): void {
    if (path.length === 0 || path !== this.activeFilePath()) {
      return;
    }
    if (path !== this.chapterPath) {
      this.selectedChapterIndex = -1;
      this.chapterPath = path;
    }
    this.chapterEntries = parseChapterEntries(text);
    if (this.selectedChapterIndex >= this.chapterEntries.length) {
      this.selectedChapterIndex = -1;
    }
  }

  private async refreshActiveChaptersFromBridge(): Promise<void> {
    const pane: string = this.activePane;
    const path: string = this.activeFilePath();
    if (path.length === 0) {
      this.chapterPath = '';
      this.chapterEntries = [];
      this.selectedChapterIndex = -1;
      return;
    }
    const bridge: EditorBridge = this.activeEditorBridge();
    if (!bridge.ready) {
      return;
    }
    try {
      const text: string = await bridge.getContent();
      if (pane === this.activePane && path === this.activeFilePath()) {
        this.updateChapterEntries(text, path);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '更新章节导航失败');
    }
  }

  private selectChapter(index: number): void {
    if (index < 0 || index >= this.chapterEntries.length) {
      return;
    }
    const chapter: ChapterEntry = this.chapterEntries[index];
    this.selectedChapterIndex = index;
    // v2.113：章节跳转命中折叠段自动展开，避免只跳到标题而正文仍收起。
    if (this.experienceMode === 'simple') {
      const bridge: PreviewBridge = this.previewBridgeForPane(this.simpleWorkspacePane());
      bridge.expandAllHeadingFolds();
      bridge.scrollToHeading(index);
    } else if (this.activePane === 'right') {
      if (this.rightEditing) {
        this.rightEditorBridge.scrollToOffset(chapter.offset);
      } else {
        this.rightPreviewBridge.expandAllHeadingFolds();
        this.rightPreviewBridge.scrollToHeading(index);
      }
    } else if (this.smMode === 'edit') {
      this.editorBridge.scrollToOffset(chapter.offset);
    } else {
      this.previewBridge.expandAllHeadingFolds();
      this.previewBridge.scrollToHeading(index);
    }
    this.closeNoteNavigation();
    this.scheduleWorkspaceSessionSave();
  }

  private setSidebarTab(tab: string): void {
    // v2.11：三值页签（文件 / 标签 / 章节，211.3 改稿二），未知值回落文件。
    this.sidebarTab = tab === 'chapters' ? 'chapters'
      : (tab === 'tags' ? 'tags' : 'files');
    this.scheduleWorkspaceSessionSave();
  }

  private editorBridgeForPath(path: string): EditorBridge {
    if (path.length > 0 && path === this.currentFilePath && path === this.rightFilePath) {
      return this.sharedNoteEditor();
    }
    if (path.length > 0 && path === this.currentFilePath) {
      return this.editorBridge;
    }
    if (path.length > 0 && path === this.rightFilePath) {
      return this.rightEditorBridge;
    }
    return this.activeEditorBridge();
  }

  private setActivePane(pane: string, preserveEmpty: boolean = false): void {
    const nextPane: string = pane === 'right' ? 'right' : 'left';
    const paneChanged: boolean = this.activePane !== nextPane;
    this.activePane = nextPane;
    this.scheduleWorkspaceSessionSave();
    void this.refreshSharedEditability();
    void this.refreshActiveChaptersFromBridge();
    void this.refreshBacklinks();
    if (paneChanged && !preserveEmpty && !this.rightPaneIntentionallyEmpty && this.activePane === 'right' &&
      this.rightFilePath.length === 0 && this.currentFilePath.length > 0) {
      void this.loadRightFile(this.currentFilePath);
    }
  }

  private recordPaneWidth(pane: string, widthVp: number): void {
    if (pane === 'right') {
      if (Math.abs(this.rightPaneWidthVp - widthVp) >= 1) {
        this.rightPaneWidthVp = widthVp;
      }
    } else if (Math.abs(this.leftPaneWidthVp - widthVp) >= 1) {
      this.leftPaneWidthVp = widthVp;
    }
  }

  /** Same-note editing has one active caret; the other editor stays read-only and mirrors content. */
  private async refreshSharedEditability(): Promise<void> {
    const generation: number = ++this.sharedEditabilityGeneration;
    const sharedNote: boolean = this.currentFilePath.length > 0 && this.currentFilePath === this.rightFilePath;
    const simplePane: string = this.simpleWorkspacePane();
    const leftRequested: boolean = this.experienceMode === 'simple'
      ? simplePane === 'left' : this.smMode === 'edit';
    const rightRequested: boolean = this.experienceMode === 'simple'
      ? simplePane === 'right' : this.rightEditing;
    const leftEditable: boolean = this.leftComposing || (!this.vaultSwitchInProgress && leftRequested &&
      (!sharedNote || (!this.rightComposing && (this.experienceMode === 'simple'
        ? simplePane === 'left' : this.activePane === 'left'))));
    const rightEditable: boolean = this.rightComposing || (!this.vaultSwitchInProgress && rightRequested &&
      (!sharedNote || (!this.leftComposing && (this.experienceMode === 'simple'
        ? simplePane === 'right' : this.activePane === 'right'))));

    // Revoke the old editor first so a same-note pane switch never leaves two active carets.
    if (!leftEditable && this.editorBridge.ready) {
      await this.editorBridge.setEditable(false);
      if (generation !== this.sharedEditabilityGeneration) {
        return;
      }
      this.editorBridge.blur();
    }
    if (!rightEditable && this.rightEditorBridge.ready) {
      await this.rightEditorBridge.setEditable(false);
      if (generation !== this.sharedEditabilityGeneration) {
        return;
      }
      this.rightEditorBridge.blur();
    }
    if (leftEditable && this.editorBridge.ready) {
      await this.editorBridge.setEditable(true);
      if (generation !== this.sharedEditabilityGeneration) {
        return;
      }
    }
    if (rightEditable && this.rightEditorBridge.ready) {
      await this.rightEditorBridge.setEditable(true);
    }
  }

  private toggleActivePane(): void {
    const nextPane: string = this.activePane === 'left' ? 'right' : 'left';
    if (nextPane === 'right') {
      this.referenceVisible = true;
      if (this.breakpoint === Breakpoint.MD) {
        this.setSidebarCollapsed(true);
      }
    }
    this.setActivePane(nextPane);
  }

  private toggleReference(): void {
    const show: boolean = this.focused || !this.isReferenceShown();
    if (this.focused) {
      this.focused = false;
      this.focusNavigationOpen = false;
    }
    this.referenceVisible = show;
    this.scheduleWorkspaceSessionSave();
    if (show && this.breakpoint === Breakpoint.MD) {
      this.setSidebarCollapsed(true);
    }
    if (show && this.breakpoint === Breakpoint.SM) {
      this.setActivePane('right');
    } else if (!show) {
      // 关闭双栏：收起后单屏只显示左栏，先把只在右栏的笔记带到左栏（2026-11-16）。
      this.promoteRightNoteToLeft();
      if (this.activePane === 'right') {
        this.setActivePane('left');
      }
    }
  }

  /**
   * 左栏为空、笔记只在右栏：把右栏笔记带到左栏，避免收起双栏 / 折叠回单屏后落在空栏
   * （用户走查反馈 2026-11-16、2026-11-17）。
   * loadFile 内部会先落盘右栏未保存内容再从磁盘读，内容不丢。
   */
  private promoteRightNoteToLeft(): void {
    if (this.currentFilePath.length === 0 && this.rightFilePath.length > 0) {
      void this.loadFile(this.rightFilePath);
    }
  }

  /**
   * 折叠 / 收窄回单屏（断点变化路径，区别于分栏按钮的 toggleReference）：
   * 单屏只渲染活动栏（notePaneWidth），活动栏为空而另一栏有笔记时收敛，避免整屏空白
   * （用户走查反馈 2026-11-17；编辑器仅在 note 视图挂载，调用方需按 topView 门控）。
   */
  private settleSingleScreenPanes(): void {
    this.promoteRightNoteToLeft();
    if (this.activePane === 'right' && this.rightFilePath.length === 0 &&
      this.currentFilePath.length > 0) {
      this.setActivePane('left');
    }
  }

  private isReferenceShown(): boolean {
    if (!this.referenceVisible || this.focused) {
      return false;
    }
    if (this.breakpoint === Breakpoint.SM) {
      return this.activePane === 'right';
    }
    if (this.breakpoint === Breakpoint.MD) {
      return this.sidebarCollapsed;
    }
    return true;
  }

  private canToggleFocus(): boolean {
    if (this.focused) {
      return true;
    }
    const bothPanesOpen: boolean = this.currentFilePath.length > 0 && this.rightFilePath.length > 0;
    if (this.isSingleScreenLayout() || !bothPanesOpen) {
      return false;
    }
    return this.isReferenceShown();
  }

  private toggleFocus(): void {
    if (!this.focused && !this.canToggleFocus()) {
      return;
    }
    this.focused = !this.focused;
    if (!this.focused) {
      this.focusNavigationOpen = false;
    }
    this.scheduleWorkspaceSessionSave();
    this.moreMenuOpen = false;
  }

  /**
   * v2.34 34.2/34.3：进入沉浸阅读。
   * - 目标栏非法（非 left/right）回落到激活栏；该栏无打开笔记则拒绝（原型同行为 toast）。
   * - 不改导航 / 分栏 / 专注任何布局，只记状态 + 隐藏系统栏；专业模式源码编辑先代切预览（34.5）。
   * - 系统栏走票据：同一时间只允许一张沉浸阅读票，重复进入先回收旧票。
   * - 进入即显示 2.4 秒提示，浮动工具默认隐藏（首次轻点正文才出现，34.4）。
   */
  enterImmersiveReading(rawPane: string): void {
    if (this.topView !== 'note') {
      return;
    }
    const pane: string = rawPane === 'right' ? 'right' : (rawPane === 'left' ? 'left' : this.activeNotePane());
    if (this.paneFilePath(pane).length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    this.moreMenuOpen = false;
    this.paneMoreMenuPane = '';
    this.setActivePane(pane, true);
    this.immersiveEnteredActivePane = pane;

    // 34.5：专业模式源码编辑进入沉浸先切到预览；简单模式预览即正文，无需切换。
    this.immersiveSwitchedToPreview = false;
    if (this.experienceMode === 'professional') {
      if (pane === 'right') {
        if (this.rightEditing) {
          this.rightEditing = false;
          this.immersiveSwitchedToPreview = true;
          void this.syncRightContentToLeft();
        }
      } else if (this.smMode === 'edit') {
        this.smMode = 'preview';
        this.immersiveSwitchedToPreview = true;
        void this.updatePreviewFromEditor();
      }
    }

    // 34.4：缩放起点沿用该栏当前预览缩放；浮工具默认隐藏，提示胶囊先亮。
    this.immersiveZoomPercent = this.previewBridgeForPane(pane).currentPreviewZoomPercent();
    this.immersiveProgressPercent = 0;
    this.immersiveThemeOverride = '';
    this.immersiveChromeVisible = false;
    this.immersivePane = pane;
    // 34.5：Web 侧进入沉浸只读（禁编辑放光标，保留任务框写回与长按选字）。
    this.previewBridgeForPane(pane).setImmersiveReading(true);
    this.requestImmersiveSystemBars();
    this.showImmersiveHint();
  }

  /** 34.2：退出沉浸阅读。enterEdit=true 时「编辑」退出并进入编辑态（34.4 顶部胶囊）。 */
  exitImmersiveReading(enterEdit: boolean = false): void {
    const pane: string = this.immersivePane.length > 0 ? this.immersivePane : this.immersiveEnteredActivePane;
    if (pane.length === 0) {
      return;
    }
    this.clearImmersiveTimers();
    this.immersiveHintVisible = false;
    this.immersiveChromeVisible = false;
    this.immersiveThemeOverride = '';
    this.releaseImmersiveSystemBars();
    // 34.5：退出沉浸，Web 侧恢复 editable 决定的可编辑性（bind 重放也以 immersive=false 为准）。
    this.previewBridgeForPane(pane).setImmersiveReading(false);
    this.immersivePane = '';
    this.setActivePane(pane, true);

    if (enterEdit) {
      if (this.experienceMode === 'professional') {
        if (pane === 'right') {
          this.rightEditing = true;
          void this.syncLeftContentToRight();
        } else {
          this.smMode = 'edit';
        }
      } else {
        // 简单模式：聚焦首个可编辑块（34.4），由预览 Web 侧承接。
        this.previewBridgeForPane(pane).focusFirstEditableBlock();
      }
    }
    this.immersiveSwitchedToPreview = false;

    // 34.2：焦点回到该栏标题；pane-title-* 可能未挂载（栏被关闭），走安全收焦。
    setTimeout((): void => {
      FocusRequest.safely(this.getUIContext(), 'pane-title-' + pane);
    }, 0);
  }

  // ===== v2.86 演示状态：进入 / 退出确认 / 翻页 / 缩放 / 拦截 =====

  /** 演示中状态统一入口（D5 要求的集中状态，不在各处散判）。 */
  private isPresentationActive(): boolean {
    return this.presentationPane.length > 0;
  }

  /** 进入演示：从笔记（先进沉浸只读）或从沉浸阅读浮动工具直接切换；不写任何文件。 */
  enterPresentation(rawPane: string): void {
    if (this.topView !== 'note' || this.isPresentationActive()) {
      return;
    }
    let pane: string = rawPane === 'right' ? 'right' : (rawPane === 'left' ? 'left' : this.activeNotePane());
    if (this.immersivePane.length > 0) {
      pane = this.immersivePane;
      this.presentationSource = 'immersive';
    }
    if (this.paneFilePath(pane).length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    this.moreMenuOpen = false;
    this.paneMoreMenuPane = '';
    if (this.immersivePane.length === 0) {
      this.enterImmersiveReading(pane);
      if (this.immersivePane.length === 0) {
        return;
      }
      pane = this.immersivePane;
      this.presentationSource = 'note';
    }
    this.presentationBaseZoomPercent = this.immersiveZoomPercent;
    this.presentationPane = pane;
    this.presentationPageIndex = 0;
    this.presentationPageCount = 1;
    this.presentationHasH2 = true;
    this.presentationScrollable = false;
    this.presentationAtBottom = true;
    this.presentationBoundaryPulse = '';
    this.presentationNoHeadingHintShown = false;
    this.presentationZoomPercent = PresentationLogic.startZoomPercent(this.presentationBaseZoomPercent);
    this.presentationThemeOverride = this.immersiveThemeOverride;
    this.presentationChromeVisible = false;
    this.presentationHintVisible = false;
    this.immersiveChromeVisible = false;
    this.immersiveHintVisible = false;
    this.clearImmersiveTimers();
    this.closeNoteNavigation();
    const bridge: PreviewBridge = this.previewBridgeForPane(pane);
    bridge.setPreviewZoomPercent(this.presentationZoomPercent);
    bridge.setPresentationMode(true);
  }

  /** 返回键 / 返回手势 / Esc / 浮动工具「结束演示」统一先弹确认。 */
  requestPresentationExit(): void {
    if (!this.isPresentationActive() || this.presentationExitCtl !== null) {
      return;
    }
    this.presentationExitCtl = new CustomDialogController({
      builder: PresentationExitDialog({
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        onContinue: (): void => {
          this.presentationExitCtl = null;
        },
        onEnd: (): void => {
          this.presentationExitCtl = null;
          this.exitPresentation();
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      cancel: (): void => {
        this.presentationExitCtl = null;
      },
      customStyle: true
    });
    this.presentationExitCtl.open();
  }

  /** 确认结束后退出：回到进入前状态（沉浸阅读进入的回沉浸；否则回原布局），恢复字号并还焦点。 */
  private exitPresentation(): void {
    const pane: string = this.presentationPane;
    if (pane.length === 0) {
      return;
    }
    const source: string = this.presentationSource;
    this.clearPresentationTimers();
    const bridge: PreviewBridge = this.previewBridgeForPane(pane);
    bridge.setPresentationMode(false);
    bridge.setPreviewZoomPercent(this.presentationBaseZoomPercent);
    this.presentationPane = '';
    this.presentationPageIndex = 0;
    this.presentationPageCount = 1;
    this.presentationHasH2 = true;
    this.presentationChromeVisible = false;
    this.presentationHintVisible = false;
    this.presentationThemeOverride = '';
    this.presentationBoundaryPulse = '';
    this.presentationScrollable = false;
    this.presentationAtBottom = true;
    this.presentationSource = 'note';
    if (source === 'note') {
      this.exitImmersiveReading(false);
    } else {
      this.immersiveZoomPercent = this.presentationBaseZoomPercent;
      bridge.setPreviewZoomPercent(this.immersiveZoomPercent);
      setTimeout((): void => {
        FocusRequest.safely(this.getUIContext(), 'pane-title-' + pane);
      }, 0);
    }
  }

  /** Web 演示状态回报：按当前演示栏校验，只接收页数 / 页码 / 可滚动等非内容字段。 */
  private handlePresentationState(pane: string, payload: string): void {
    if (this.presentationPane !== pane) {
      return;
    }
    let parsed: Record<string, Object>;
    try {
      parsed = JSON.parse(payload) as Record<string, Object>;
    } catch (error) {
      return;
    }
    const countRaw: Object = parsed['pageCount'];
    const indexRaw: Object = parsed['pageIndex'];
    const count: number = typeof countRaw === 'number' && (countRaw as number) > 0
      ? Math.floor(countRaw as number) : 1;
    const index: number = typeof indexRaw === 'number'
      ? PresentationLogic.clampPageIndex(Math.floor(indexRaw as number), count) : 0;
    this.presentationPageCount = count;
    this.presentationPageIndex = index;
    const hasH2Raw: Object = parsed['hasH2'];
    if (typeof hasH2Raw === 'boolean') {
      this.presentationHasH2 = hasH2Raw as boolean;
    }
    const scrollableRaw: Object = parsed['scrollable'];
    if (typeof scrollableRaw === 'boolean') {
      this.presentationScrollable = scrollableRaw as boolean;
    }
    const atBottomRaw: Object = parsed['atBottom'];
    if (typeof atBottomRaw === 'boolean') {
      this.presentationAtBottom = atBottomRaw as boolean;
    }
    const boundaryRaw: Object = parsed['boundary'];
    const boundary: string = typeof boundaryRaw === 'string' ? boundaryRaw as string : '';
    if (boundary === 'next' || boundary === 'prev') {
      this.pulsePresentationBoundary(boundary);
    }
    if (!this.presentationHasH2 && !this.presentationNoHeadingHintShown) {
      this.presentationNoHeadingHintShown = true;
      this.showPresentationNoHeadingHint();
    }
  }

  private pulsePresentationBoundary(direction: string): void {
    if (this.presentationBoundaryTimer >= 0) {
      clearTimeout(this.presentationBoundaryTimer);
    }
    this.presentationBoundaryPulse = direction;
    this.presentationBoundaryTimer = setTimeout((): void => {
      this.presentationBoundaryTimer = -1;
      this.presentationBoundaryPulse = '';
    }, 180);
  }

  private showPresentationNoHeadingHint(): void {
    if (this.presentationHintTimer >= 0) {
      clearTimeout(this.presentationHintTimer);
    }
    this.presentationHintVisible = true;
    this.presentationHintTimer = setTimeout((): void => {
      this.presentationHintTimer = -1;
      this.presentationHintVisible = false;
    }, PresentationLogic.NO_HEADING_HINT_MS);
  }

  private clearPresentationTimers(): void {
    if (this.presentationHintTimer >= 0) {
      clearTimeout(this.presentationHintTimer);
      this.presentationHintTimer = -1;
    }
    if (this.presentationBoundaryTimer >= 0) {
      clearTimeout(this.presentationBoundaryTimer);
      this.presentationBoundaryTimer = -1;
    }
  }

  private togglePresentationChrome(): void {
    if (!this.isPresentationActive()) {
      return;
    }
    this.presentationChromeVisible = !this.presentationChromeVisible;
  }

  private stepPresentationZoom(delta: number): void {
    if (!this.isPresentationActive()) {
      return;
    }
    const next: number = PresentationLogic.stepZoom(this.presentationZoomPercent, delta);
    if (next === this.presentationZoomPercent) {
      return;
    }
    this.presentationZoomPercent = next;
    this.previewBridgeForPane(this.presentationPane).setPreviewZoomPercent(next);
  }

  private presentationEffectiveTheme(): string {
    const base: string = AppStorage.get<string>('appTheme') === 'dark' ? 'dark' : 'light';
    return this.presentationThemeOverride.length > 0 ? this.presentationThemeOverride : base;
  }

  private togglePresentationTheme(): void {
    if (!this.isPresentationActive()) {
      return;
    }
    this.presentationThemeOverride = this.presentationEffectiveTheme() === 'dark' ? 'light' : 'dark';
  }

  /** 34.4：轻点正文非交互位——工具显示中则收起，否则唤出并启动 3.5 秒自动隐藏计时。 */
  toggleImmersiveChrome(): void {
    if (this.isPresentationActive()) {
      this.togglePresentationChrome();
      return;
    }
    if (this.immersivePane.length === 0) {
      return;
    }
    if (this.immersiveChromeVisible) {
      this.hideImmersiveChrome();
    } else {
      this.showImmersiveChrome();
    }
  }

  /** 34.4：唤出浮动工具 + 状态栏（导航条仍隐），并重置自动隐藏计时。 */
  private showImmersiveChrome(): void {
    if (this.immersivePane.length === 0) {
      return;
    }
    this.immersiveChromeVisible = true;
    this.applyImmersiveChromeBars(true);
    this.armImmersiveChromeTimer();
  }

  /** 34.4：收起浮动工具，系统栏回到全隐；取消自动隐藏计时。 */
  private hideImmersiveChrome(): void {
    this.cancelImmersiveChromeTimer();
    if (!this.immersiveChromeVisible) {
      return;
    }
    this.immersiveChromeVisible = false;
    this.applyImmersiveChromeBars(false);
  }

  /**
   * 34.4：手指/焦点停在浮工具内时暂停自动隐藏；离开后重新计时。
   * ArkUI 无原生 hover 保留语义，由胶囊 onTouch DOWN/UP 与 onHover 共同驱动。
   */
  keepImmersiveChrome(): void {
    this.cancelImmersiveChromeTimer();
  }

  /** 34.4：浮工具失焦/松手后重新计时。 */
  resumeImmersiveChromeTimer(): void {
    if (this.immersiveChromeVisible) {
      this.armImmersiveChromeTimer();
    }
  }

  private armImmersiveChromeTimer(): void {
    this.cancelImmersiveChromeTimer();
    this.immersiveChromeTimer = setTimeout((): void => {
      this.immersiveChromeTimer = -1;
      this.hideImmersiveChrome();
    }, ImmersiveReading.chromeAutoHideMs);
  }

  private cancelImmersiveChromeTimer(): void {
    if (this.immersiveChromeTimer >= 0) {
      clearTimeout(this.immersiveChromeTimer);
      this.immersiveChromeTimer = -1;
    }
  }

  /** 34.3：进入提示胶囊，2.4 秒后自动消失（设计 §3.2）。 */
  private showImmersiveHint(): void {
    if (this.immersiveHintTimer >= 0) {
      clearTimeout(this.immersiveHintTimer);
      this.immersiveHintTimer = -1;
    }
    this.immersiveHintVisible = true;
    this.immersiveHintTimer = setTimeout((): void => {
      this.immersiveHintTimer = -1;
      this.immersiveHintVisible = false;
    }, ImmersiveReading.hintDurationMs);
  }

  private clearImmersiveTimers(): void {
    this.cancelImmersiveChromeTimer();
    if (this.immersiveHintTimer >= 0) {
      clearTimeout(this.immersiveHintTimer);
      this.immersiveHintTimer = -1;
    }
  }

  /** 34.4：A−/A+ 步进（50%–200%，每档 25%），直接作用于沉浸栏的预览桥。 */
  stepImmersiveZoom(delta: number): void {
    const pane: string = this.immersivePane;
    if (pane.length === 0) {
      return;
    }
    const next: number = Math.max(ImmersiveReading.zoomMin,
      Math.min(ImmersiveReading.zoomMax, this.immersiveZoomPercent + delta));
    if (next === this.immersiveZoomPercent) {
      return;
    }
    this.immersiveZoomPercent = next;
    this.previewBridgeForPane(pane).setPreviewZoomPercent(next);
    this.armImmersiveChromeTimer();
  }

  /** 34.4：沉浸顶部胶囊字数（非空白字符）；仅本地 UI 展示，不进埋点/日志（硬约束 16）。 */
  private immersiveWordCount(): number {
    const pane: string = this.immersivePane;
    if (pane.length === 0) {
      return 0;
    }
    const session: EditorNoteSession | null = pane === 'right' ? this.rightSession : this.leftSession;
    if (session !== null && session.isFor(this.currentVaultId, this.paneFilePath(pane))) {
      return countNonWhitespace(session.baseline);
    }
    const text: string = NoteService.readNote(VaultRegistry.get(), this.currentVaultId, this.paneFilePath(pane));
    return countNonWhitespace(text);
  }

  /** 34.4：预计阅读分钟数，按 400 字/分钟向上取整；0 字时返回 0。 */
  private immersiveReadingMinutes(): number {
    const words: number = this.immersiveWordCount();
    if (words <= 0) {
      return 0;
    }
    return Math.max(1, Math.ceil(words / ImmersiveReading.wordsPerMinute));
  }

  /** 34.4：只在沉浸栏匹配时接收预览 Web 上报的阅读进度（0–100），非沉浸会话忽略。 */
  private handleImmersiveScrollProgress(pane: string, progressPercent?: number): void {
    if (this.immersivePane !== pane || progressPercent === undefined || !Number.isFinite(progressPercent)) {
      return;
    }
    this.immersiveProgressPercent = Math.max(0, Math.min(100, Math.round(progressPercent)));
  }

  /** 34.4：沉浸内浅/深色切换；不写设置项，退出沉浸即还原（需求 §4）。 */
  toggleImmersiveTheme(): void {
    const base: string = AppStorage.get<string>('appTheme') === 'dark' ? 'dark' : 'light';
    const current: string = this.immersiveThemeOverride.length > 0 ? this.immersiveThemeOverride : base;
    this.immersiveThemeOverride = current === 'dark' ? 'light' : 'dark';
    this.armImmersiveChromeTimer();
  }

  /** 沉浸栏预览 Web 的主题覆盖值（空串回落到组件自身 appTheme 跟随逻辑）；演示优先。 */
  private immersiveThemeForPane(pane: string): string {
    if (this.presentationPane === pane) {
      return this.presentationThemeOverride;
    }
    return this.immersivePane === pane ? this.immersiveThemeOverride : '';
  }

  /** 34.3：沉浸阅读期间系统栏全隐；外观沿用默认（工具胶囊显示时由 34.4 再切 statusOnly）。 */
  private requestImmersiveSystemBars(): void {
    this.releaseImmersiveSystemBars();
    const appearance: SystemBarAppearance = {
      contentStyle: 'default',
      statusBarColor: SystemBarColors.transparent
    };
    this.immersiveBarTicket = SystemBarController.get().enter('hidden', appearance);
  }

  private releaseImmersiveSystemBars(): void {
    if (this.immersiveBarTicket !== null) {
      SystemBarController.get().exit(this.immersiveBarTicket);
      this.immersiveBarTicket = null;
    }
  }

  /** 34.4：浮动工具显隐联动系统栏——工具显示时状态栏一并出现（导航条仍隐藏）。 */
  private applyImmersiveChromeBars(chromeVisible: boolean): void {
    if (this.immersiveBarTicket === null) {
      return;
    }
    const controller: SystemBarController = SystemBarController.get();
    controller.exit(this.immersiveBarTicket);
    const appearance: SystemBarAppearance = {
      contentStyle: 'default',
      statusBarColor: SystemBarColors.transparent
    };
    this.immersiveBarTicket = controller.enter(chromeVisible ? 'statusOnly' : 'hidden', appearance);
  }

  private previewActiveNoteInOtherPane(pane: string): void {
    const sourcePath: string = pane === 'left' ? this.currentFilePath : this.rightFilePath;
    if (sourcePath.length === 0) {
      return;
    }
    if (pane === 'left') {
      this.rightEditing = false;
      this.referenceVisible = true;
      if (this.breakpoint === Breakpoint.MD) {
        this.setSidebarCollapsed(true);
      }
      this.setActivePane('right');
      void this.loadRightFile(sourcePath);
    } else {
      this.smMode = 'preview';
      this.setActivePane('left');
      void this.loadFile(sourcePath);
    }
  }

  private isPaneEditable(pane: string): boolean {
    if (this.vaultSwitchInProgress) {
      return false;
    }
    if (this.experienceMode === 'simple') {
      return this.previewBridgeForPane(pane).ready && this.simplePreviewEditable(pane) &&
        this.paneFilePath(pane).length > 0;
    }
    const sharedNote: boolean = this.currentFilePath.length > 0 && this.currentFilePath === this.rightFilePath;
    if (pane === 'right') {
      return this.rightEditorBridge.ready && (this.rightComposing || (this.rightEditing &&
        (!sharedNote || (!this.leftComposing && this.activePane === 'right'))));
    }
    return this.editorBridge.ready && (this.leftComposing || (this.smMode === 'edit' &&
      (!sharedNote || (!this.rightComposing && this.activePane === 'left'))));
  }

  /** v1.30 30.1：web 侧正文焦点变化 → 停靠格式栏显隐（失焦 250ms 去抖 + 组合输入保护） */
  private setSimpleTextFocus(pane: string, focused: boolean): void {
    if (focused) {
      this.clearSimpleFocusHideTimer(pane);
      this.applySimpleTextFocus(pane, true);
      return;
    }
    this.scheduleSimpleFocusHide(pane);
  }

  private applySimpleTextFocus(pane: string, focused: boolean): void {
    if (pane === 'right') {
      this.rightSimpleTextFocus = focused;
    } else {
      this.leftSimpleTextFocus = focused;
    }
  }

  private clearSimpleFocusHideTimer(pane: string): void {
    if (pane === 'right') {
      if (this.rightSimpleFocusHideTimer !== -1) {
        clearTimeout(this.rightSimpleFocusHideTimer);
        this.rightSimpleFocusHideTimer = -1;
      }
    } else if (this.leftSimpleFocusHideTimer !== -1) {
      clearTimeout(this.leftSimpleFocusHideTimer);
      this.leftSimpleFocusHideTimer = -1;
    }
  }

  private scheduleSimpleFocusHide(pane: string): void {
    this.clearSimpleFocusHideTimer(pane);
    const timerId: number = setTimeout((): void => {
      this.clearSimpleFocusHideTimer(pane);
      const composing: boolean = pane === 'right' ? this.rightComposing : this.leftComposing;
      if (composing) {
        this.scheduleSimpleFocusHide(pane);
        return;
      }
      this.applySimpleTextFocus(pane, false);
    }, 250);
    if (pane === 'right') {
      this.rightSimpleFocusHideTimer = timerId;
    } else {
      this.leftSimpleFocusHideTimer = timerId;
    }
  }

  /** v1.30 30.1/30.6：停靠格式栏可见 = 该栏正文聚焦，或该栏 Aa 面板/表格网格持焦 */
  private simpleFormatBarVisible(pane: string): boolean {
    if (this.experienceMode !== 'simple') {
      return false;
    }
    if ((this.formatMenuOpen && this.formatMenuPane === pane) ||
      (this.tableGridOpen && this.tableGridPane === pane)) {
      return true;
    }
    return pane === 'right' ? this.rightSimpleTextFocus : this.leftSimpleTextFocus;
  }

  /** v1.30 30.4：完成编辑 —— 收键盘、结束编辑焦点、收起停靠栏，焦点移到该栏路径行 */
  private finishSimpleEditingFor(pane: string): void {
    this.previewBridgeForPane(pane).finishSimpleEditing();
    this.clearSimpleFocusHideTimer(pane);
    this.applySimpleTextFocus(pane, false);
    // pane-title-* 仅在 PaneTitle 且该栏有文件路径时挂载，目标可缺失：必须走安全收焦
    //（裸调 requestFocus 抛 150003 未捕获曾致闪退，DFX JSCrash 2026-11-08，同 2026-11-06 focusEmptyPane）。
    FocusRequest.safely(this.getUIContext(), 'pane-title-' + pane);
  }

  private isImagePickerBusy(pane: string): boolean {
    // v2.14 14.6：拍照模态打开期间相册入口同样禁用（互斥，避免并发导入附件）。
    return this.cameraPickerBusy ||
      (pane === 'right' ? this.rightImagePickerBusy : this.imagePickerBusy);
  }

  /** v2.14 14.6：拍照入口忙碌 = 相机模态进行中，或该栏已有图片导入在进行。 */
  private isCameraBusy(pane: string): boolean {
    return this.cameraPickerBusy || this.isImagePickerBusy(pane);
  }

  private paneFilePath(pane: string): string {
    return pane === 'right' ? this.rightFilePath : this.currentFilePath;
  }

  private onFormatContextChanged(): void {
    if (this.topView !== 'note') {
      this.resetSaveFeedback();
    }
    if (this.tableGridOpen && (this.topView !== 'note' ||
      this.currentVaultId !== this.formatMenuSourceVaultId ||
      this.paneFilePath(this.tableGridPane) !== this.formatMenuSourcePath ||
      !this.isPaneEditable(this.tableGridPane))) {
      this.tableGridOpen = false;
    }
    this.synchronizePreviewFollowContext();
    if (this.isBlockPropertyPanelOpen()) {
      if (this.topView !== 'note' || this.activePane !== this.blockPanelPane ||
        this.currentVaultId !== this.blockPanelSourceVaultId ||
        this.paneFilePath(this.blockPanelPane) !== this.blockPanelSourcePath ||
        !this.isPaneEditable(this.blockPanelPane)) {
        this.closeBlockPropertyPanel(false);
      } else {
        this.updateBlockPropertyPanelLayout(this.blockPanelPane);
      }
    }
    if (this.formatMenuOpen) {
      this.updateFormatPopupLayout(this.formatMenuPane);
    }
    this.updateBlockToolbarLayout(this.activePane);
  }

  private async refreshWorkspaceAfterXiaoyi(): Promise<void> {
    if (this.topView !== 'note' || this.currentVaultId.length === 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const leftPath: string = this.currentFilePath;
    const rightPath: string = this.rightFilePath;
    if (leftPath.length > 0 && !WorkspaceEditGuard.isUnsaved(vaultId, leftPath)) {
      const current: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, leftPath);
      if (current === null) {
        this.currentFilePath = '';
        await this.readAndPush('');
      } else if (current !== this.sessionBaselineFor(vaultId, leftPath, 'left')) {
        await this.readAndPush(leftPath);
      }
    }
    if (rightPath.length > 0 && rightPath === leftPath && leftPath.length > 0 &&
      !WorkspaceEditGuard.isUnsaved(vaultId, rightPath)) {
      const current: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, rightPath);
      if (current === null) {
        this.rightFilePath = '';
        await this.readRightAndPush('');
      } else if (current !== this.sessionBaselineFor(vaultId, rightPath, 'right')) {
        await this.readRightAndPush(rightPath);
      }
    } else if (rightPath.length > 0 && rightPath !== leftPath &&
      !WorkspaceEditGuard.isUnsaved(vaultId, rightPath)) {
      const current: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, rightPath);
      if (current === null) {
        this.rightFilePath = '';
        await this.readRightAndPush('');
      } else if (current !== this.sessionBaselineFor(vaultId, rightPath, 'right')) {
        await this.readRightAndPush(rightPath);
      }
    }
  }

  /**
   * Git 拉取快进合并后刷新工作区（v1.73）：全文索引对账失效（下次搜索 hash 对账自愈）、
   * 刷新文件树与双链、重读打开栏（复用 xiaoyi 外部变更链路，跳过未保存栏）。
   */
  private async refreshWorkspaceAfterPull(): Promise<void> {
    const vaultId: string = this.currentVaultId;
    if (vaultId.length === 0) {
      return;
    }
    FullTextSearchService.invalidateReconcile(vaultId);
    this.refreshFileTree();
    await this.refreshWorkspaceAfterXiaoyi();
  }

  /**
   * v2.47：丢弃本地改动并对齐远端成功后的工作区刷新。与 pull 的区别：用户已显式确认
   * 本地未提交内容作废，因此先清掉该库全部未保存守卫并作废崩溃恢复草稿，保证打开栏
   * 强制按磁盘新内容重读、旧会话基线在 readAndPush 中重建，不残留可恢复的旧编辑。
   */
  private async refreshWorkspaceAfterDiscard(): Promise<void> {
    const vaultId: string = this.currentVaultId;
    if (vaultId.length === 0) {
      return;
    }
    WorkspaceEditGuard.clearVault(vaultId);
    try {
      await NoteDraftService.discardVault(VaultRegistry.get(), vaultId);
    } catch (_error) {
      // 草稿清理失败不阻断对齐结果：正式笔记内容已与远端一致，草稿仅影响崩溃恢复路径。
    }
    FullTextSearchService.invalidateReconcile(vaultId);
    this.refreshFileTree();
    await this.refreshWorkspaceAfterXiaoyi();
  }

  private resetSaveFeedback(): void {
    this.saveFeedbackRevision++;
    this.hideSaveFeedback();
  }

  private hideSaveFeedback(): void {
    if (this.saveFeedbackTimer !== -1) {
      clearTimeout(this.saveFeedbackTimer);
      this.saveFeedbackTimer = -1;
    }
    if (this.saveFeedbackFadeTimer !== -1) {
      clearTimeout(this.saveFeedbackFadeTimer);
      this.saveFeedbackFadeTimer = -1;
    }
    this.saveFeedbackOpacity = 0;
    this.saveFeedbackMounted = false;
  }

  private showSaveFeedback(): void {
    this.hideSaveFeedback();
    this.saveFeedbackMounted = true;
    this.saveFeedbackOpacity = 1;
    this.saveFeedbackTimer = setTimeout((): void => {
      this.saveFeedbackTimer = -1;
      this.saveFeedbackOpacity = 0;
      this.saveFeedbackFadeTimer = setTimeout((): void => {
        this.saveFeedbackFadeTimer = -1;
        this.saveFeedbackMounted = false;
      }, Motion.durBase);
    }, 3500);
  }

  private onFormatKeyboardInsetChanged(): void {
    if (this.formatMenuOpen) {
      this.updateFormatPopupLayout(this.formatMenuPane);
    }
    if (this.blockToolbarOpen) {
      this.updateBlockToolbarLayout(this.blockToolbarPane);
    }
    if (this.imageToolbarOpen) {
      this.updateImageToolbarLayout(this.imageToolbarPane);
    }
    if (this.isBlockPropertyPanelOpen()) {
      this.updateBlockPropertyPanelLayout(this.blockPanelPane);
    }
  }

  private keyboardInsetVp(): number {
    return px2vp(Math.max(0, this.keyboardInsetPx));
  }

  private recordFormatPaneArea(pane: string, area: Area): void {
    recordArea(pane === 'right' ? this.rightFormatPaneArea : this.leftFormatPaneArea, area);
    if (this.formatMenuOpen && this.formatMenuPane === pane) {
      this.updateFormatPopupLayout(pane);
    }
  }

  private recordFormatAnchorArea(pane: string, area: Area): void {
    recordArea(pane === 'right' ? this.rightFormatAnchorArea : this.leftFormatAnchorArea, area);
    if (this.formatMenuOpen && this.formatMenuPane === pane) {
      this.updateFormatPopupLayout(pane);
    }
  }

  private recordFormatWindowArea(area: Area): void {
    recordArea(this.formatWindowArea, area);
    if (this.formatMenuOpen) {
      this.updateFormatPopupLayout(this.formatMenuPane);
    }
    if (this.blockToolbarOpen) {
      this.updateBlockToolbarLayout(this.blockToolbarPane);
    }
    if (this.imageToolbarOpen) {
      this.updateImageToolbarLayout(this.imageToolbarPane);
    }
    if (this.isBlockPropertyPanelOpen()) {
      this.updateBlockPropertyPanelLayout(this.blockPanelPane);
    }
  }

  private onBlockAnchorChange(pane: string, anchor: PreviewBlockAnchor | null): void {
    if (pane === 'right') {
      this.rightBlockAnchor = anchor;
    } else {
      this.leftBlockAnchor = anchor;
    }
    if (this.isBlockPropertyPanelOpen() && pane === this.blockPanelPane) {
      if (anchor !== null) {
        if (this.blockPanelAnchor !== null &&
          (anchor.from !== this.blockPanelAnchor.from || anchor.to !== this.blockPanelAnchor.to)) {
          this.closeBlockPropertyPanel(false);
        } else {
          const currentAnchor: PreviewBlockAnchor | null = this.blockPanelAnchor;
          let panelAnchor: PreviewBlockAnchor = anchor;
          if (currentAnchor !== null && currentAnchor.tapType.length > 0 && anchor.tapType.length === 0) {
            panelAnchor = {
              type: anchor.type,
              tapType: currentAnchor.tapType,
              from: anchor.from,
              to: anchor.to,
              inlineItems: anchor.inlineItems.length > 0 ? anchor.inlineItems : currentAnchor.inlineItems,
              inlineSafe: anchor.inlineSafe,
              inlineIndex: currentAnchor.inlineIndex,
              itemFrom: currentAnchor.itemFrom,
              itemTo: currentAnchor.itemTo,
              codeLanguage: anchor.codeLanguage,
              codeLanguageFrom: anchor.codeLanguageFrom,
              codeLanguageTo: anchor.codeLanguageTo,
              codeLanguageSelectable: anchor.codeLanguageSelectable,
              codeLanguages: anchor.codeLanguages,
              codeEditable: anchor.codeEditable,
              tableRow: anchor.tableRow,
              tableColumn: anchor.tableColumn,
              tableRows: anchor.tableRows,
              tableColumns: anchor.tableColumns,
              tableStructureEditable: anchor.tableStructureEditable,
              x: anchor.x,
              y: anchor.y,
              width: anchor.width,
              height: anchor.height
            };
          }
          this.blockPanelAnchor = panelAnchor;
          this.pushedAnchor = panelAnchor;
          this.pushedAnchorMode = 'merge';
          this.pushedAnchorSeq++;
          this.blockPanelTitle = this.blockSourceEditing ? '以源码编辑' : blockPanelTitleFor(panelAnchor);
          this.blockPanelSubtitle = '';
          this.updateBlockPropertyPanelLayout(pane);
        }
      }
    }
    if (pane !== this.activePane) {
      return;
    }
    this.blockToolbarPane = pane;
    this.updateBlockToolbarLayout(pane);
  }

  // ===================== v2.49 49.2 图片跟手浮条（与块 / 表格浮条互斥） =====================

  private imageAnchorForPane(pane: string): PreviewImageActionAnchor | null {
    return pane === 'right' ? this.rightImageAnchor : this.leftImageAnchor;
  }

  private onImageActionAnchorChange(pane: string, anchor: PreviewImageActionAnchor | null): void {
    if (anchor === null) {
      // Web 侧选中态已撤（点别处 / Esc / 滚动 / 重渲染）：仅在本栏确实持有选中态时收起浮条，
      // 并通知 Web 清描边（Web 自己点别处时也会清，这里是 Esc / 重渲染等路径的兜底）。
      // 注意必须先读旧状态再赋值，否则 hadAnchor 恒为 false。
      const hadAnchor: boolean = this.imageAnchorForPane(pane) !== null;
      const hadToolbar: boolean = this.imageToolbarOpen && this.imageToolbarPane === pane;
      if (pane === 'right') {
        this.rightImageAnchor = null;
      } else {
        this.leftImageAnchor = null;
      }
      if (hadToolbar) {
        this.imageToolbarOpen = false;
      }
      if (hadAnchor || hadToolbar) {
        this.previewBridgeForPane(pane).clearImageSelection();
      }
      return;
    }
    if (pane === 'right') {
      this.rightImageAnchor = anchor;
    } else {
      this.leftImageAnchor = anchor;
    }
    if (pane !== this.activePane) {
      return;
    }
    this.imageToolbarPane = pane;
    this.updateImageToolbarLayout(pane);
  }

  /** 与 hasBlockToolbarForPane 同口径门控（49.2 需求）：简单模式 + 活动栏可编辑 + 格式栏未开。 */
  private hasImageToolbarForPane(pane: string): boolean {
    const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
    return this.experienceMode === 'simple' && this.topView === 'note' && this.activePane === pane &&
      !this.formatMenuOpen && this.isPaneEditable(pane) && anchor !== null &&
      !this.blockToolbarOpen && !this.isBlockPropertyPanelOpen() &&
      (pane !== 'right' || this.notePaneVisible(pane));
  }

  private imageToolbarAnchorGeometry(pane: string): number[] {
    const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
    const paneArea: number[] = pane === 'right'
      ? this.rightImageToolbarPaneArea : this.leftImageToolbarPaneArea;
    if (anchor === null) {
      return [0, 0, 0, 0];
    }
    return [anchor.x - paneArea[0], anchor.y - paneArea[1], anchor.width, anchor.height];
  }

  private recordImageToolbarPaneArea(pane: string, area: Area): void {
    recordArea(pane === 'right' ? this.rightImageToolbarPaneArea : this.leftImageToolbarPaneArea, area);
    if (this.imageToolbarOpen && this.imageToolbarPane === pane) {
      this.updateImageToolbarLayout(pane);
    }
  }

  /**
   * 文字胶囊按钮自然宽度（vp）：对齐原型 `.block-bar button`
   * （min-width 48、padding 0 8、caption 12px）。汉字按字号等宽估算，至少满足 48 触控区。
   */
  private updateImageToolbarLayout(pane: string): void {
    if (!this.hasImageToolbarForPane(pane)) {
      this.imageToolbarOpen = false;
      return;
    }
    const anchor: PreviewImageActionAnchor = this.imageAnchorForPane(pane) as PreviewImageActionAnchor;
    const paneArea: number[] = pane === 'right'
      ? this.rightImageToolbarPaneArea : this.leftImageToolbarPaneArea;
    if (paneArea[2] <= 0 || paneArea[3] <= 0) {
      return;
    }
    const anchorArea: number[] = [anchor.x, anchor.y, anchor.width, anchor.height];
    // 动作数组（本地图：查看/替换/删除；外链图：查看/删除）+ 尾部固定「更多」；文字按钮按字数取宽。
    const actions: ImageToolbarAction[] = this.buildImageToolbarActions(pane, anchor);
    let contentWidth: number = imageToolbarItemWidth('更多');
    for (const action of actions) {
      contentWidth += imageToolbarItemWidth(action.label);
    }
    const naturalWidth: number = contentWidth + Space.s2 * actions.length + Space.s4 * 2;
    const naturalHeight: number = Size.touch + Space.s4 * 2;
    const layout: AnchoredPopupLayout | null = this.calculateAnchoredPopupLayout(
      pane, paneArea, anchorArea, naturalWidth, naturalHeight, anchor.x);
    if (layout === null) {
      this.imageToolbarOpen = false;
      return;
    }
    this.imageToolbarPane = pane;
    this.imageToolbarPlacement = layout.placement;
    this.imageToolbarOffsetX = layout.offsetX;
    this.imageToolbarOffsetY = layout.offsetY;
    this.imageToolbarWidth = layout.width;
    this.imageToolbarMaxHeight = layout.maxHeight;
    this.imageToolbarActions = actions;
    this.imageToolbarOpen = true;
  }

  private buildImageToolbarActions(pane: string, anchor: PreviewImageActionAnchor): ImageToolbarAction[] {
    const actions: ImageToolbarAction[] = [];
    actions.push({
      id: 'image-view',
      label: '查看大图',
      danger: false,
      accessibilityText: '查看大图',
      onActivate: (): void => {
        this.previewBridgeForPane(pane).openSelectedImageViewer();
      }
    });
    if (!anchor.remote) {
      actions.push({
        id: 'image-replace',
        label: '替换图片',
        danger: false,
        accessibilityText: '替换图片',
        onActivate: (): void => {
          void this.replaceImageFromToolbar(pane);
        }
      });
    }
    actions.push({
      id: 'image-delete',
      label: '删除',
      danger: true,
      accessibilityText: '删除图片',
      onActivate: (): void => {
        void this.confirmImageDelete(pane);
      }
    });
    return actions;
  }

  private closeImageToolbar(restoreFocus: boolean): void {
    const pane: string = this.imageToolbarPane;
    this.imageToolbarOpen = false;
    this.previewBridgeForPane(pane).clearImageSelection();
    if (restoreFocus) {
      const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
      if (anchor !== null && anchor.from >= 0) {
        this.previewBridgeForPane(pane).focusBlock(anchor.from, anchor.to);
      }
    }
  }

  // ---------------- v2.49 49.2/49.3 图片动作实现（更多 / 替换 / 两级删除） ----------------

  /** 「更多」：用图片信号内嵌的完整块锚点打开标准块属性面板图片段。 */
  private openImageBlockPanel(pane: string): void {
    const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
    if (anchor === null || anchor.blockAnchor === null) {
      promptAction.showToast({ message: '图片所在段落已变化，请重新点按图片' });
      return;
    }
    const blockAnchor: PreviewBlockAnchor = anchor.blockAnchor;
    if (!this.hasBlockPropertyPanelForPane(pane, blockAnchor)) {
      promptAction.showToast({ message: '当前笔记已变化，请重新打开图片操作' });
      return;
    }
    this.openBlockPropertyPanel(pane, blockAnchor);
  }

  /**
   * 「替换图片」：按图片锚点构造 PanelImageReplaceContext 后复用 v2.15 已验证的
   * pickImageForCurrentNote(pane, true, context) 管线。上下文不依赖块属性面板开态，
   * replaceInlineSource 走本类的图片区间回写方法（与面板同口径校验）。
   */
  private async replaceImageFromToolbar(pane: string): Promise<void> {
    const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
    if (anchor === null || anchor.remote) {
      promptAction.showToast({ message: '图片已变化，请重新点按图片' });
      return;
    }
    const range: number[] = resolveImageSourceRange(pane, anchor);
    if (range[0] < 0) {
      return;
    }
    const notePath: string = this.paneFilePath(pane);
    const flushError: string = await this.flushSimplePreviewChanges();
    if (flushError.length > 0) {
      promptAction.showToast({ message: flushError });
      return;
    }
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      promptAction.showToast({ message: '读取笔记内容失败，请重试' });
      return;
    }
    const from: number = range[0];
    const to: number = range[1];
    if (to > source.length || from < 0 || to <= from) {
      promptAction.showToast({ message: '图片已变化，请重新点按图片' });
      return;
    }
    const raw: string = source.substring(from, to);
    const parts: MarkdownImageParts | null = MarkdownInlineParser.parseImage(raw);
    if (parts === null) {
      promptAction.showToast({ message: '图片语法已变化，请重新点按图片' });
      return;
    }
    // 与块面板同源的锚点对象（tapType='image'），pickImageForCurrentNote 用作标识；
    // 浮条链路不打开块面板，门控由 validateStillCurrent 承担，不读 blockPanel* 状态。
    const blockAnchor: PreviewBlockAnchor | null = anchor.blockAnchor;
    if (blockAnchor === null) {
      promptAction.showToast({ message: '图片所在段落已变化，请重新点按图片' });
      return;
    }
    const gateVaultId: string = this.currentVaultId;
    const gateNotePath: string = notePath;
    const gateRequestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    const context: PanelImageReplaceContext = {
      anchor: blockAnchor,
      raw: raw,
      parts: parts,
      replaceInlineSource: (expected: string, replacement: string, failToast: string): Promise<boolean> =>
        this.replaceImageInlineSource(pane, anchor, expected, replacement, failToast),
      onImageReplaced: (_replacement: string): void => {
        this.imageToolbarOpen = false;
        this.previewBridgeForPane(pane).clearImageSelection();
      },
      // picker 选图 / 导入两个异步间隙后都回调：用户切库 / 切笔记 / 关栏 / 失编则放弃替换。
      validateStillCurrent: (): boolean => {
        const currentRequestId: number = pane === 'right' ?
          this.rightOpenRequestId : this.leftOpenRequestId;
        return this.experienceMode === 'simple' && this.topView === 'note' &&
          this.activePane === pane && this.isPaneEditable(pane) &&
          this.currentVaultId === gateVaultId && this.paneFilePath(pane) === gateNotePath &&
          currentRequestId === gateRequestId && this.imageAnchorForPane(pane) === anchor;
      }
    };
    await this.pickImageForCurrentNote(pane, true, context);
  }

  /**
   * 图片行内区间回写（不经过块属性面板）：flush → 取源码 → 区间与 expected 双重校验 →
   * editor.replaceBlockSource → 标脏 + 调度保存。失败 toast 由调用方文案决定。
   */
  private async replaceImageInlineSource(pane: string, anchor: PreviewImageActionAnchor,
    expectedSource: string, replacement: string, failureMessage: string): Promise<boolean> {
    const notePath: string = this.paneFilePath(pane);
    const vaultId: string = this.currentVaultId;
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    if (!this.isCurrentSimplePreviewTarget(pane, notePath, vaultId, requestId) || !this.isPaneEditable(pane)) {
      promptAction.showToast({ message: failureMessage });
      return false;
    }
    const flushError: string = await this.flushSimplePreviewChanges();
    if (flushError.length > 0) {
      promptAction.showToast({ message: flushError });
      return false;
    }
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      promptAction.showToast({ message: failureMessage });
      return false;
    }
    const range: number[] = resolveImageSourceRange(pane, anchor);
    const from: number = range[0];
    const to: number = range[1];
    if (from < 0 || to > source.length || to <= from || source.substring(from, to) !== expectedSource) {
      promptAction.showToast({ message: '这一项已经变化，请重新点按图片' });
      return false;
    }
    const revision: number = editor.currentDocumentRevision;
    let applied: boolean = false;
    try {
      applied = await editor.replaceBlockSource(from, to, expectedSource, replacement, revision, 'input', false);
    } catch {
      applied = false;
    }
    if (!applied) {
      promptAction.showToast({ message: failureMessage });
      return false;
    }
    WorkspaceEditGuard.mark(pane, vaultId, notePath);
    this.setSimplePreviewDirty(pane, true);
    if (pane === 'right') {
      this.scheduleRightSave();
    } else {
      this.scheduleSave();
    }
    return true;
  }

  /** 「删除图片」：鸿蒙 showDialog 两级选择（外链图裁剪为两按钮）。 */
  private async confirmImageDelete(pane: string): Promise<void> {
    const anchor: PreviewImageActionAnchor | null = this.imageAnchorForPane(pane);
    if (anchor === null) {
      return;
    }
    if (anchor.remote) {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: '删除图片',
        message: '移除此处的图片引用？网络 / data 图片不涉及库内附件文件。',
        buttons: [
          { text: '取消', color: $r('app.color.text_secondary') },
          { text: '移除引用', color: $r('app.color.brand') }
        ]
      });
      if (result.index !== 1) {
        return;
      }
      await this.removeImageReferenceOnly(pane, anchor);
      return;
    }
    // 本地图：先全库计数（同步 IO，笔记规模内可接受；读取失败的笔记跳过=保守高估）。
    let referenceCount: number = 0;
    try {
      referenceCount = TrashService.countImageReferences(VaultRegistry.get(),
        this.currentVaultId, anchor.vaultRelPath);
    } catch {
      referenceCount = 0;
    }
    const canDeleteFile: boolean = referenceCount <= 1;
    const message: string = canDeleteFile
      ? '「移除引用」只删笔记里的图片语法、保留附件；「移入回收站」会同时把附件文件移入回收站，可在回收站恢复。'
      : '该图片还被 ' + referenceCount + ' 处引用，不能删除附件文件，只能移除当前这一处引用。';
    const result = await this.getUIContext().getPromptAction().showDialog({
      title: '删除图片',
      message: message,
      buttons: canDeleteFile
        ? [
          { text: '取消', color: $r('app.color.text_secondary') },
          { text: '仅移除引用', color: $r('app.color.text_secondary') },
          { text: '移入回收站', color: $r('app.color.brand') }
        ]
        : [
          { text: '取消', color: $r('app.color.text_secondary') },
          { text: '仅移除引用', color: $r('app.color.brand') }
        ]
    });
    if (result.index === 0 || result.index === -1) {
      return;
    }
    if (result.index === 1) {
      await this.removeImageReferenceOnly(pane, anchor);
      return;
    }
    // index === 2：先移除引用，成功后附件入回收站（引用移除失败不碰文件，需求 49.3）。
    await this.removeImageReferenceAndMoveToTrash(pane, anchor);
  }

  /** 仅移除 Markdown 引用：成功后关浮条、清选中、toast。 */
  private async removeImageReferenceOnly(pane: string, anchor: PreviewImageActionAnchor): Promise<void> {
    const range: number[] = resolveImageSourceRange(pane, anchor);
    if (range[0] < 0) {
      return;
    }
    const flushError: string = await this.flushSimplePreviewChanges();
    if (flushError.length > 0) {
      promptAction.showToast({ message: flushError });
      return;
    }
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      promptAction.showToast({ message: '删除图片失败，请重试' });
      return;
    }
    const from: number = range[0];
    const to: number = range[1];
    if (to > source.length || from < 0 || to <= from) {
      promptAction.showToast({ message: '图片已变化，请重新点按图片' });
      return;
    }
    const raw: string = source.substring(from, to);
    const applied: boolean = await this.replaceImageInlineSource(pane, anchor, raw, '', '删除图片失败，请重试');
    if (!applied) {
      return;
    }
    this.imageToolbarOpen = false;
    this.previewBridgeForPane(pane).clearImageSelection();
    promptAction.showToast({ message: '已移除图片引用' });
  }

  /** 移除引用 + 附件入回收站 + 5 秒撤销条（撤销同时还原文件与引用）。 */
  private async removeImageReferenceAndMoveToTrash(pane: string,
    anchor: PreviewImageActionAnchor): Promise<void> {
    const range: number[] = resolveImageSourceRange(pane, anchor);
    if (range[0] < 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const notePath: string = this.paneFilePath(pane);
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    const flushError: string = await this.flushSimplePreviewChanges();
    if (flushError.length > 0) {
      promptAction.showToast({ message: flushError });
      return;
    }
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    const revisionBefore: number = editor.currentDocumentRevision;
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      promptAction.showToast({ message: '删除图片失败，请重试' });
      return;
    }
    const from: number = range[0];
    const to: number = range[1];
    if (to > source.length || from < 0 || to <= from) {
      promptAction.showToast({ message: '图片已变化，请重新点按图片' });
      return;
    }
    const raw: string = source.substring(from, to);
    const applied: boolean = await this.replaceImageInlineSource(pane, anchor, raw, '', '删除图片失败，请重试');
    if (!applied) {
      return;
    }
    // 引用移除成功后再动文件；moveBinaryToTrash 失败时引用已移除（toast 说明，不自动回滚文本，
    // 与块面板「先文本后文件」的失败隔离口径一致，用户可经撤销之外的手动重新插入恢复）。
    let trashRel: string = '';
    try {
      trashRel = await TrashService.moveBinaryToTrash(VaultRegistry.get(), vaultId, anchor.vaultRelPath);
    } catch (error) {
      this.toastRegistryError('附件移入回收站失败（图片引用已移除）', error);
      this.imageToolbarOpen = false;
      this.previewBridgeForPane(pane).clearImageSelection();
      return;
    }
    this.refreshFileTree();
    this.trashSeq++;
    this.imageToolbarOpen = false;
    this.previewBridgeForPane(pane).clearImageSelection();
    const name: string = anchor.vaultRelPath.substring(anchor.vaultRelPath.lastIndexOf('/') + 1);
    const snap: UndoSnap = {
      vaultId: vaultId,
      relPath: trashRel,
      wasCurrent: false,
      wasRight: false,
      isBinary: true,
      imageRaw: raw,
      imageNotePath: notePath,
      imageFrom: from,
      imageTo: to,
      imagePane: pane,
      imageRequestId: requestId,
      imageRevision: revisionBefore
    };
    this.showUndo('已移入回收站：「' + name + '」', snap);
  }

  private onPreviewContentReplacing(pane: string): void {
    if (pane === this.blockPanelPane) {
      this.blockPanelPendingAction = false;
      if (this.isBlockPropertyPanelOpen()) {
        this.closeBlockPropertyPanel(false);
      } else {
        this.blockPanelRestoreFocus = false;
      }
    }
    this.onBlockAnchorChange(pane, null);
    // v2.49 49.2：内容重渲染（切笔记 / 重载）让图片锚点与 Web 选中态整体失效，收浮条并撤描边。
    this.onImageActionAnchorChange(pane, null);
  }

  private onCodeBlockEditingChange(pane: string, editing: boolean): void {
    if (pane === 'right') {
      this.rightCodePreviewEditing = editing;
    } else {
      this.leftCodePreviewEditing = editing;
    }
  }

  private async handlePreviewCodeBlockEdit(pane: string, request: PreviewCodeEditRequest): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const path: string = this.paneFilePath(pane);
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    const preview: PreviewBridge = this.previewBridgeForPane(pane);
    const revision: number = editor.currentDocumentRevision;
    if (this.experienceMode !== 'simple' || path.length === 0 ||
      !this.isCurrentSimplePreviewTarget(pane, path, vaultId, requestId) ||
      !Number.isInteger(request.from) || !Number.isInteger(request.to) || request.from < 0 ||
      request.to < request.from || (request.userEvent !== 'input.type' && request.userEvent !== 'input')) {
      preview.completeCodeBlockEdit(request.id, false);
      return;
    }
    let expectedAfter: string = '';
    if (request.historyIsolated || request.refreshPreview || request.showUndo) {
      let before: string = '';
      try {
        before = await editor.getContent();
      } catch {
        preview.completeCodeBlockEdit(request.id, false);
        promptAction.showToast({ message: '无法确认当前笔记，未应用表格操作' });
        return;
      }
      if (!this.isCurrentSimplePreviewTarget(pane, path, vaultId, requestId) ||
        editor.currentDocumentRevision !== revision || request.to > before.length ||
        before.slice(request.from, request.to) !== request.expectedSource) {
        preview.completeCodeBlockEdit(request.id, false);
        promptAction.showToast({ message: '内容已变化，未应用表格操作' });
        return;
      }
      expectedAfter = before.slice(0, request.from) + request.replacement + before.slice(request.to);
    }
    if (pane === 'right') {
      this.rightCodeEditPending = true;
    } else {
      this.leftCodeEditPending = true;
    }
    let applied: boolean = false;
    try {
      applied = await editor.replaceBlockSource(request.from, request.to, request.expectedSource,
        request.replacement, revision, request.userEvent, false, request.historyIsolated);
    } catch {
      hilog.warn(DOMAIN, TAG, '简单模式块内容回写失败');
    }
    if (!this.isCurrentSimplePreviewTarget(pane, path, vaultId, requestId) ||
      editor.currentDocumentRevision !== revision) {
      applied = false;
    }
    preview.completeCodeBlockEdit(request.id, applied);
    if (pane === 'right') {
      this.rightCodeEditPending = false;
    } else {
      this.leftCodeEditPending = false;
    }
    if (!applied && this.isCurrentSimplePreviewTarget(pane, path, vaultId, requestId)) {
      promptAction.showToast({ message: '内容已变化，未应用编辑' });
      return;
    }
    if (applied && request.refreshPreview) {
      let content: string = '';
      try {
        content = await editor.getContent();
      } catch {
        if (pane === 'right') {
          void this.syncRightContentToLeft();
        } else {
          this.schedulePreviewUpdate();
        }
        if (request.showUndo) {
          this.showUndo(`${request.undoMessage}；无法确认撤销目标`, null);
        }
        return;
      }
      if (!this.isCurrentSimplePreviewTarget(pane, path, vaultId, requestId) ||
        editor.currentDocumentRevision !== revision) {
        return;
      }
      if (pane === 'right') {
        this.pushRightPreview(content, true);
      } else {
        this.pushPreview(content, true);
      }
      if (request.focusTableFrom >= 0 && request.focusTableTo >= request.focusTableFrom) {
        preview.focusTableCell(request.focusTableFrom, request.focusTableTo,
          request.focusTableRow, request.focusTableColumn);
      }
      if (request.showUndo) {
        if (content === expectedAfter) {
          this.showUndo(request.undoMessage, null);
          this.tableEditUndoState = {
            pane: pane,
            vaultId: vaultId,
            path: path,
            requestId: requestId,
            documentRevision: revision,
            expectedContent: expectedAfter
          };
        } else {
          this.showUndo(`${request.undoMessage}；内容已变化，无法撤销`, null);
        }
      }
    }
  }

  private recordBlockToolbarPaneArea(pane: string, area: Area): void {
    recordArea(pane === 'right' ? this.rightBlockToolbarPaneArea : this.leftBlockToolbarPaneArea, area);
    if (this.blockToolbarOpen && this.blockToolbarPane === pane) {
      this.updateBlockToolbarLayout(pane);
    }
    if (this.isBlockPropertyPanelOpen() && this.blockPanelPane === pane) {
      this.updateBlockPropertyPanelLayout(pane);
    }
  }

  private blockToolbarAnchorGeometry(pane: string): number[] {
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    const paneArea: number[] = pane === 'right'
      ? this.rightBlockToolbarPaneArea : this.leftBlockToolbarPaneArea;
    if (anchor === null) {
      return [0, 0, 0, 0];
    }
    return [anchor.x - paneArea[0], anchor.y - paneArea[1], anchor.width, anchor.height];
  }

  private toggleTableGrid(pane: string): void {
    if (this.tableGridOpen && this.tableGridPane === pane) {
      this.tableGridOpen = false;
      return;
    }
    if (this.experienceMode !== 'simple' || !this.isPaneEditable(pane)) {
      return;
    }
    this.setActivePane(pane);
    this.tableGridPane = pane;
    this.formatMenuSourceVaultId = this.currentVaultId;
    this.formatMenuSourcePath = this.paneFilePath(pane);
    this.tableGridFocusedRows = 1;
    this.tableGridFocusedColumns = 1;
    this.tableGridOpen = true;
  }

  private onTableGridCellKey(pane: string, rows: number, columns: number, event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    let nextRows: number = rows;
    let nextColumns: number = columns;
    if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      nextRows = Math.max(1, rows - 1);
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      nextRows = Math.min(8, rows + 1);
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT) {
      nextColumns = Math.max(1, columns - 1);
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT) {
      nextColumns = Math.min(6, columns + 1);
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER ||
      event.keyCode === KeyCode.KEYCODE_DPAD_CENTER) {
      this.insertTableFromGrid(pane, rows, columns);
      return true;
    } else if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      this.tableGridOpen = false;
      return true;
    } else {
      return false;
    }
    this.tableGridFocusedRows = nextRows;
    this.tableGridFocusedColumns = nextColumns;
    FocusRequest.safely(this.getUIContext(), tableGridCellFocusId(pane, nextRows, nextColumns));
    return true;
  }

  private insertTableFromGrid(pane: string, rows: number, columns: number): void {
    if (!this.tableGridOpen || this.tableGridPane !== pane ||
      this.currentVaultId !== this.formatMenuSourceVaultId ||
      this.paneFilePath(pane) !== this.formatMenuSourcePath || !this.isPaneEditable(pane)) {
      this.tableGridOpen = false;
      promptAction.showToast({ message: '笔记已变化，请重新选择插入位置' });
      return;
    }
    this.tableGridOpen = false;
    this.previewBridgeForPane(pane).insertTable(rows, columns);
  }

  private onFormatMenuKey(pane: string, event: KeyEvent): void {
    if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      this.closeFormatMenu(true);
    }
  }

  private hasBlockToolbarForPane(pane: string): boolean {
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    const tableActions: boolean = anchor !== null &&
      anchor.type === 'table' && anchor.tableStructureEditable;
    return this.experienceMode === 'simple' && this.topView === 'note' && this.activePane === pane &&
      !this.formatMenuOpen && this.isPaneEditable(pane) && anchor !== null &&
      (tableActions || (this.blockToolbarActions.length > 0 && anchor.type !== 'code')) &&
      (pane !== 'right' || this.notePaneVisible(pane));
  }

  private applyTableStructureOperation(pane: string, type: string, side: string): void {
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    if (anchor === null || anchor.type !== 'table' || !anchor.tableStructureEditable ||
      !this.isPaneEditable(pane)) {
      return;
    }
    this.previewBridgeForPane(pane).applyTableStructureOperation(type, side, anchor.tableRow,
      anchor.tableColumn, anchor.from, anchor.to);
  }

  private tableToolbarForPane(pane: string): boolean {
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    return anchor !== null && anchor.type === 'table' && anchor.tableStructureEditable;
  }

  private tableToolbarCanDeleteRow(pane: string): boolean {
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    return anchor !== null && anchor.type === 'table' && anchor.tableRow > 0;
  }

  private hasBlockPropertyPanelForPane(pane: string, requestedAnchor: PreviewBlockAnchor | null = null): boolean {
    const anchor: PreviewBlockAnchor | null = requestedAnchor !== null
      ? requestedAnchor : pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    return this.experienceMode === 'simple' && this.topView === 'note' &&
      this.isPaneEditable(pane) && anchor !== null && (pane !== 'right' || this.notePaneVisible(pane));
  }

  private isBlockPropertyPanelOpen(): boolean {
    return this.leftBlockPanelOpen || this.rightBlockPanelOpen;
  }

  private blockPanelAnchorGeometry(pane: string): number[] {
    const paneArea: number[] = pane === 'right'
      ? this.rightBlockToolbarPaneArea : this.leftBlockToolbarPaneArea;
    if (this.breakpoint === Breakpoint.SM) {
      return [0, 0, Space.s1, Space.s1];
    }
    return [this.blockPanelHostX - paneArea[0], this.blockPanelHostY - paneArea[1], Space.s1, Space.s1];
  }


  private updateBlockPropertyPanelLayout(pane: string): void {
    if (!this.isBlockPropertyPanelOpen() || pane !== this.blockPanelPane ||
      this.breakpoint === Breakpoint.SM) {
      return;
    }
    const anchor: PreviewBlockAnchor | null = this.blockPanelAnchor;
    if (anchor === null) {
      this.closeBlockPropertyPanel(false);
      return;
    }
    const paneArea: number[] = pane === 'right'
      ? this.rightBlockToolbarPaneArea : this.leftBlockToolbarPaneArea;
    const anchorArea: number[] = [anchor.x, anchor.y, anchor.width, anchor.height];
    const panelWidth: number = this.blockSourceEditing ? Size.blockSourceW : Size.blockPanelW;
    const layout: AnchoredPopupLayout | null = this.calculateAnchoredPopupLayout(
      pane, paneArea, anchorArea, panelWidth, Size.menuMaxH, anchor.x);
    if (layout === null) {
      this.closeBlockPropertyPanel(false);
      return;
    }
    const minX: number = paneArea[0] + Space.s2;
    const maxX: number = paneArea[0] + paneArea[2] - Space.s2 - layout.width;
    this.blockPanelHostX = Math.max(minX, Math.min(anchor.x + layout.offsetX, maxX));
    this.blockPanelHostY = anchor.y + layout.offsetY;
    this.blockPanelPlacement = layout.placement;
    this.blockPanelWidth = layout.width;
    this.blockPanelMaxHeight = Math.min(Size.menuMaxH, layout.maxHeight);
  }

  private blockPanelSheetTitle(): SheetTitleOptions {
    if (this.blockPanelSubtitle.length > 0) {
      return { title: this.blockPanelTitle, subtitle: this.blockPanelSubtitle };
    }
    return { title: this.blockPanelTitle };
  }

  private blockPanelSheetOptions(): SheetOptions {
    if (this.breakpoint === Breakpoint.SM) {
      const frontmatter: boolean = this.blockPanelAnchor?.type === 'frontmatter';
      if (frontmatter) {
        return {
          detents: [SheetSize.MEDIUM, SheetSize.LARGE],
          width: '100%',
          preferType: SheetType.BOTTOM,
          dragBar: true,
          showClose: true,
          backgroundColor: $r('app.color.bg_secondary'),
          title: this.blockPanelSheetTitle(),
          onDisappear: (): void => { this.onBlockPropertyPanelDisappear(); }
        };
      }
      return {
        height: SheetSize.MEDIUM,
        width: '100%',
        preferType: SheetType.BOTTOM,
        dragBar: true,
        showClose: true,
        title: this.blockPanelSheetTitle(),
        onDisappear: (): void => { this.onBlockPropertyPanelDisappear(); }
      };
    }
    return {
      height: SheetSize.FIT_CONTENT,
      width: this.blockPanelWidth,
      preferType: SheetType.POPUP,
      dragBar: false,
      showClose: true,
      title: this.blockPanelSheetTitle(),
      placement: this.blockPanelPlacement,
      maskColor: Color.Transparent,
      onDisappear: (): void => { this.onBlockPropertyPanelDisappear(); }
    };
  }

  private closeFormatMenu(restoreEditor: boolean = false): void {
    const pane: string = this.formatMenuPane;
    if (this.formatMenuOpen) {
      this.restoreSuppressedPaneSelectionUi();
    }
    this.formatMenuOpen = false;
    if (restoreEditor) {
      const bridge: EditorBridge = pane === 'right' ? this.rightEditorBridge : this.editorBridge;
      bridge.focus();
    }
  }

  private closeBlockPropertyPanel(restoreFocus: boolean = true): void {
    this.blockPanelRestoreFocus = restoreFocus;
    this.leftBlockPanelOpen = false;
    this.rightBlockPanelOpen = false;
    this.blockPanelSubtitle = '';
    this.resetBlockSourceEditor();
  }

  private resetBlockSourceEditor(): void {
    this.blockSourceEditing = false;
  }

  private async copyTextToPasteboard(content: string, label: string): Promise<void> {
    // 样板收口 common/Clipboard.copyPlainText（重构分析 2.4 相邻去重）
    await copyPlainText(content, `已复制${label}`, `复制${label}失败，请重试`);
  }

  private async copyCodeTextToPasteboard(content: string): Promise<void> {
    await this.copyTextToPasteboard(content, '代码');
  }

  private isCurrentBlockSourceTarget(pane: string, vaultId: string, path: string, requestId: number,
    documentRevision: number): boolean {
    return this.isBlockPropertyPanelOpen() && this.blockPanelPane === pane && this.activePane === pane &&
      this.topView === 'note' && this.experienceMode === 'simple' && this.currentVaultId === vaultId &&
      this.paneFilePath(pane) === path && this.isPaneEditable(pane) &&
      (pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId) === requestId &&
      this.editorBridgeForPane(pane).currentDocumentRevision === documentRevision;
  }



  private closeBlockPanelForContentAction(): void {
    this.blockPanelPendingAction = true;
    this.closeBlockPropertyPanel(false);
  }

  private onBlockPropertyPanelDisappear(): void {
    this.blockPanelSubtitle = '';
    if (this.blockPanelPendingAction) {
      this.blockPanelPendingAction = false;
      const anchor: PreviewBlockAnchor | null = this.blockPanelAnchor;
      const pane: string = this.blockPanelPane;
      if (anchor !== null && this.activePane === pane && this.topView === 'note' &&
        this.experienceMode === 'simple' && this.currentVaultId === this.blockPanelSourceVaultId &&
        this.paneFilePath(pane) === this.blockPanelSourcePath && this.isPaneEditable(pane)) {
        this.previewBridgeForPane(pane).activateLockedContent(anchor.from, anchor.to, anchor.inlineIndex);
      }
      this.blockPanelRestoreFocus = false;
      return;
    }
    const restoreFocus: boolean = this.blockPanelRestoreFocus;
    this.blockPanelRestoreFocus = false;
    if (restoreFocus) {
      this.restoreBlockPanelFocus();
    }
  }

  private restoreBlockPanelFocus(): void {
    const anchor: PreviewBlockAnchor | null = this.blockPanelAnchor;
    const pane: string = this.blockPanelPane;
    if (anchor === null || this.activePane !== pane || this.topView !== 'note' ||
      this.experienceMode !== 'simple' || !this.isPaneEditable(pane) ||
      this.currentVaultId !== this.blockPanelSourceVaultId || this.paneFilePath(pane) !== this.blockPanelSourcePath) {
      return;
    }
    this.previewBridgeForPane(pane).focusBlock(anchor.from, anchor.to);
  }

  private restoreBlockFocus(pane: string, anchor: PreviewBlockAnchor | null): void {
    if (anchor !== null) {
      this.previewBridgeForPane(pane).focusBlock(anchor.from, anchor.to);
    }
  }

  private closeBlockToolbar(restoreFocus: boolean): void {
    const pane: string = this.blockToolbarPane;
    const anchor: PreviewBlockAnchor | null = pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    this.blockToolbarOpen = false;
    if (restoreFocus) {
      this.restoreBlockFocus(pane, anchor);
    }
  }


  private calculateAnchoredPopupLayout(
    pane: string,
    paneArea: number[],
    anchorArea: number[],
    maxWidth: number,
    naturalHeight: number,
    defaultPopupLeft: number
  ): AnchoredPopupLayout | null {
    const paneX: number = paneArea[0];
    const paneY: number = paneArea[1];
    const paneWidth: number = paneArea[2];
    const paneHeight: number = paneArea[3];
    const anchorX: number = anchorArea[0];
    const anchorY: number = anchorArea[1];
    const anchorWidth: number = anchorArea[2];
    const anchorHeight: number = anchorArea[3];
    if (paneWidth <= 0 || paneHeight <= 0 || anchorWidth <= 0 || anchorHeight <= 0) {
      return null;
    }

    const windowWidth: number = this.formatWindowArea[2];
    const windowHeight: number = this.formatWindowArea[3];
    const visibleLeft: number = Math.max(paneX, windowWidth > 0 ? this.formatWindowArea[0] : paneX);
    const visibleTop: number = Math.max(paneY, windowHeight > 0 ? this.formatWindowArea[1] : paneY);
    const visibleRight: number = Math.min(paneX + paneWidth,
      windowWidth > 0 ? this.formatWindowArea[0] + windowWidth : paneX + paneWidth);
    const visibleBottom: number = Math.min(paneY + paneHeight,
      windowHeight > 0 ? this.formatWindowArea[1] + windowHeight : paneY + paneHeight);
    const keyboardSafeBottom: number = Math.max(visibleTop, visibleBottom - this.keyboardInsetVp());
    const gap: number = Space.s2;
    const safeAnchorTop: number = Math.max(visibleTop, Math.min(anchorY, keyboardSafeBottom));
    const safeAnchorBottom: number = Math.max(visibleTop,
      Math.min(anchorY + anchorHeight, keyboardSafeBottom));
    const width: number = Math.min(maxWidth, visibleRight - visibleLeft - gap * 2);
    const above: number = Math.max(0, safeAnchorTop - visibleTop - gap * 2);
    const below: number = Math.max(0, keyboardSafeBottom - safeAnchorBottom - gap * 2);
    const showAbove: boolean = above >= naturalHeight || above >= below;
    const availableHeight: number = showAbove ? above : below;
    if (width <= 0 || availableHeight <= 0) {
      return null;
    }

    const minLeft: number = visibleLeft + gap;
    const maxLeft: number = visibleRight - gap - width;
    const minCenterX: number = minLeft + width / 2;
    const maxCenterX: number = maxLeft + width / 2;
    const centerX: number = Math.max(minCenterX, Math.min(anchorX + anchorWidth / 2, maxCenterX));
    const left: number = centerX - width / 2;
    const windowLeft: number = windowWidth > 0 ? this.formatWindowArea[0] : paneX;
    const windowRight: number = windowWidth > 0 ? windowLeft + windowWidth : paneX + paneWidth;
    const defaultPopupLeftInWindow: number = Math.max(windowLeft + gap,
      Math.min(defaultPopupLeft, windowRight - gap - width));
    return {
      placement: showAbove ? Placement.TopLeft : Placement.BottomLeft,
      offsetX: left - defaultPopupLeftInWindow,
      offsetY: showAbove
        ? safeAnchorTop - anchorY - gap
        : safeAnchorBottom - anchorY - anchorHeight + gap,
      width: width,
      maxHeight: availableHeight
    };
  }

  private updateFormatPopupLayout(pane: string): void {
    if (!this.formatMenuOpen || pane !== this.formatMenuPane) {
      return;
    }
    if (this.topView !== 'note' || this.activePane !== pane ||
      this.currentVaultId !== this.formatMenuSourceVaultId ||
      this.paneFilePath(pane) !== this.formatMenuSourcePath || !this.isPaneEditable(pane) ||
      (pane === 'right' && !this.notePaneVisible(pane))) {
      this.closeFormatMenu();
      return;
    }

    const paneArea: number[] = pane === 'right' ? this.rightFormatPaneArea : this.leftFormatPaneArea;
    const anchorArea: number[] = pane === 'right' ? this.rightFormatAnchorArea : this.leftFormatAnchorArea;
    const paneWidth: number = paneArea[2];
    const paneHeight: number = paneArea[3];
    const anchorX: number = anchorArea[0];
    const anchorWidth: number = anchorArea[2];
    const anchorHeight: number = anchorArea[3];
    if (paneWidth <= 0 || paneHeight <= 0 || anchorWidth <= 0 || anchorHeight <= 0) {
      return;
    }

    const naturalHeight: number =
      Size.touch * 6 + Space.s2 * 6 + Size.touch + Space.s6 * 2 + Size.touch + Space.s2;
    const gap: number = Space.s2;
    const defaultPopupLeft: number = pane === 'right' ? anchorX - anchorWidth + gap : anchorX;
    const layout: AnchoredPopupLayout | null = this.calculateAnchoredPopupLayout(
      pane, paneArea, anchorArea, Size.formatMenuW, naturalHeight, defaultPopupLeft);
    if (layout === null) {
      this.closeFormatMenu();
      return;
    }

    this.formatPopupPlacement = layout.placement;
    this.formatPopupOffsetX = layout.offsetX;
    this.formatPopupOffsetY = layout.offsetY;
    if (Math.abs(this.formatMenuWidth - layout.width) >= 0.5) {
      this.formatMenuWidth = layout.width;
    }
    if (Math.abs(this.formatMenuMaxHeight - layout.maxHeight) >= 0.5) {
      this.formatMenuMaxHeight = layout.maxHeight;
    }
  }

  private updateBlockToolbarLayout(pane: string): void {
    if (!this.hasBlockToolbarForPane(pane)) {
      this.blockToolbarOpen = false;
      return;
    }
    const anchor: PreviewBlockAnchor = pane === 'right'
      ? this.rightBlockAnchor as PreviewBlockAnchor
      : this.leftBlockAnchor as PreviewBlockAnchor;
    const paneArea: number[] = pane === 'right'
      ? this.rightBlockToolbarPaneArea : this.leftBlockToolbarPaneArea;
    if (paneArea[2] <= 0 || paneArea[3] <= 0) {
      return;
    }
    const anchorArea: number[] = [anchor.x, anchor.y, anchor.width, anchor.height];
    const actionCount: number = anchor.type === 'table'
      ? 4 : Math.min(4, this.blockToolbarActions.length) + 1;
    const naturalWidth: number = actionCount * Size.touch + Space.s2 * Math.max(0, actionCount - 1) +
      Space.s4 * 2;
    const naturalHeight: number = Size.touch + Space.s4 * 2;
    const layout: AnchoredPopupLayout | null = this.calculateAnchoredPopupLayout(
      pane, paneArea, anchorArea, naturalWidth, naturalHeight, anchor.x);
    if (layout === null) {
      this.blockToolbarOpen = false;
      return;
    }
    this.blockToolbarPane = pane;
    this.blockToolbarPlacement = layout.placement;
    this.blockToolbarOffsetX = layout.offsetX;
    this.blockToolbarOffsetY = layout.offsetY;
    this.blockToolbarWidth = layout.width;
    this.blockToolbarMaxHeight = layout.maxHeight;
    this.blockToolbarOpen = true;
  }

  private applyEditorFormat(kind: string, pane: string): void {
    if (!this.isPaneEditable(pane)) {
      return;
    }
    if (this.experienceMode === 'simple') {
      if (kind === 'inlineCode' || kind === 'code' || kind === 'link') {
        promptAction.showToast({ message: '此格式请在专业模式编辑' });
        return;
      }
      this.previewBridgeForPane(pane).applyFormat(kind);
      return;
    }
    const bridge: EditorBridge = pane === 'right' ? this.rightEditorBridge : this.editorBridge;
    bridge.applyFormat(kind);
  }

  private appBarTitle(): string {
    if (this.topView === 'note') {
      if (this.breakpoint === Breakpoint.SM) {
        return this.drawerOpen ? '' : this.currentVaultName();
      }
      const navigationVisible: boolean = this.focused
        ? this.focusNavigationOpen : !this.sidebarCollapsed;
      return navigationVisible ? '' : this.currentVaultName();
    }
    if (this.topView === 'vaults') {
      return '笔记库';
    }
    if (this.topView === 'history') {
      return '版本记录';
    }
    if (this.topView === 'agent') {
      return this.agentTitle;
    }
    if (this.topView === 'gitsync') {
      return '同步到 Git';
    }
    if (this.topView === 'cloudsync') {
      return '华为云空间同步';
    }
    if (this.topView === 'stats') {
      return '写作统计';
    }
    if (this.topView === 'graph') {
      return '知识图谱';
    }
    return '设置与关于';
  }

  /**
   * 选中文件。
   * 单屏态额外做两件事：关抽屉 + 回编辑态 —— 在只有一个栏位的地方点了文件，
   * 默认意图是「看/改它」，而不是开抽屉也不看 preview。
   */
  /** v2.21 21.2：文件树点按图片行 → 当前活动栏顶层原生图片视图（不动两栏笔记状态）。 */
  private openVaultImage(relPath: string): void {
    if (this.activePane === 'right') {
      this.rightImageRelPath = relPath;
    } else {
      this.leftImageRelPath = relPath;
    }
  }

  private onSelectFile(relPath: string, targetPane: string = this.activePane, returnFocus: boolean = false): void {
    const pane: string = targetPane === 'right' ? 'right' : 'left';
    // v2.82 82.3：同栏换笔记是「离开」点，先静默清理本会话的空一键笔记（异步、不阻塞切换）。
    const leavingPath: string = this.paneFilePath(pane);
    if (leavingPath.length > 0 && leavingPath !== relPath) {
      void this.discardQuickNoteIfBlank(this.currentVaultId, leavingPath);
    }
    if (pane !== this.activePane) {
      this.setActivePane(pane, true);
    }
    if (this.isSingleScreenLayout()) {
      this.setDrawerOpen(false);
      if (this.isSingleLandscape()) {
        this.setSidebarCollapsed(true);
      }
      this.smMode = 'edit';
    }
    // v2.21 21.2 缺陷修复：点当前栏已打开的同一篇不整段重载，但必须关掉可能盖在
    // 栏顶层的图片视图（需求 §3 21.2「打开任意笔记时图片视图同步关闭」）。原先
    // 文件树侧把同路径点击整个吞掉，onSelectFile 不执行，图片视图退不掉。
    if (pane === 'right') {
      if (relPath === this.rightFilePath) {
        this.rightImageRelPath = '';
        if (returnFocus) {
          this.focusPaneBody(pane);
        }
        return;
      }
    } else if (relPath === this.currentFilePath) {
      this.leftImageRelPath = '';
      if (returnFocus) {
        this.focusPaneBody(pane);
      }
      return;
    }
    const vaultId: string = this.currentVaultId;
    const opening: Promise<void> = pane === 'right'
      ? this.loadRightFile(relPath) : this.loadFile(relPath);
    const requestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
    if (returnFocus) {
      void opening.then((): void => {
        const currentPath: string = this.paneFilePath(pane);
        const currentRequestId: number = pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId;
        if (this.currentVaultId === vaultId && currentPath === relPath && currentRequestId === requestId) {
          this.focusPaneBody(pane);
        }
      });
    }
  }

  private async closePaneNote(paneName: string): Promise<void> {
    const pane: string = paneName === 'right' ? 'right' : 'left';
    const path: string = this.paneFilePath(pane);
    const vaultId: string = this.currentVaultId;
    if (this.topView !== 'note' || path.length === 0 || vaultId.length === 0) {
      return;
    }
    if ((pane === 'right' ? this.rightCloseRequestId : this.leftCloseRequestId) > 0) {
      return;
    }
    if (this.workspaceOpenRequests > 0) {
      promptAction.showToast({ message: '笔记正在切换，请稍后再关闭' });
      return;
    }
    const sharedNote: boolean = path === (pane === 'right' ? this.currentFilePath : this.rightFilePath);
    const composing: boolean = pane === 'right' ? this.rightComposing : this.leftComposing;
    if (composing || (sharedNote && (this.leftComposing || this.rightComposing))) {
      promptAction.showToast({ message: '请先完成当前输入，再关闭笔记' });
      return;
    }

    const leftRequestId: number = this.leftOpenRequestId;
    const rightRequestId: number = this.rightOpenRequestId;
    const previousRightEmpty: boolean = this.rightPaneIntentionallyEmpty;
    const closeId: number = ++this.paneCloseRequestSequence;
    if (pane === 'right') {
      this.rightCloseRequestId = closeId;
    } else {
      this.leftCloseRequestId = closeId;
    }
    const isCurrentClose = (): boolean => this.currentVaultId === vaultId &&
      this.paneFilePath(pane) === path && this.leftOpenRequestId === leftRequestId &&
      this.rightOpenRequestId === rightRequestId && this.workspaceOpenRequests === 0 &&
      (pane === 'right' ? this.rightCloseRequestId : this.leftCloseRequestId) === closeId;
    let transition: number = -1;
    let clearRequestId: number = 0;
    let pointerCleared: boolean = false;
    let clearCommitted: boolean = false;

    try {
      if (this.experienceMode === 'simple') {
        const savePane: string = sharedNote ? this.simpleWorkspacePane() : pane;
        const previewError: string = await this.flushSimplePreviewPane(savePane);
        if (!isCurrentClose()) {
          return;
        }
        if (previewError.length > 0) {
          this.showFailureFeedback('note', 'bridge', 'unknown', 'not_completed', 'retry',
            '笔记仍保持打开；' + previewError + '。请检查内容后重试。');
          return;
        }
      }

      let saved: boolean = false;
      if (pane === 'right') {
        saved = await this.flushRightSave(path, vaultId, false);
      } else {
        const source: EditorBridge = sharedNote ? this.sharedNoteEditor() : this.editorBridge;
        saved = await this.flushSave(path, vaultId, source, false);
      }
      if (!saved || !isCurrentClose()) {
        return;
      }

      this.setActivePane(pane, true);
      if (this.formatMenuOpen && this.formatMenuPane === pane) {
        this.closeFormatMenu();
      }
      if (this.tableGridOpen && this.tableGridPane === pane) {
        this.tableGridOpen = false;
      }
      if (this.blockPanelPane === pane && this.isBlockPropertyPanelOpen()) {
        this.closeBlockPropertyPanel(false);
      }
      if (this.blockToolbarPane === pane) {
        this.closeBlockToolbar(false);
      }
      if (this.backlinksPane === pane) {
        this.backlinksExpanded = false;
        this.backlinksPane = '';
      }
      this.paneCloseHovered = '';

      const bridge: EditorBridge = pane === 'right' ? this.rightEditorBridge : this.editorBridge;
      transition = bridge.beginDocumentTransition();
      if (pane === 'right') {
        clearRequestId = ++this.rightOpenRequestId;
        this.rightFilePath = '';
        // v2.21 21.2：栏清空即关图片视图（需求文档 §3 21.2 生命周期）。
        this.rightImageRelPath = '';
        this.rightPaneIntentionallyEmpty = true;
      } else {
        clearRequestId = ++this.leftOpenRequestId;
        this.currentFilePath = '';
        this.leftImageRelPath = '';
      }
      pointerCleared = true;
      const cleared: boolean = pane === 'right'
        ? await this.readRightAndPush('', clearRequestId, vaultId)
        : await this.readAndPush('', false, clearRequestId, vaultId, this.rightOpenRequestId);
      const clearStillCurrent: boolean = this.currentVaultId === vaultId &&
        this.paneFilePath(pane).length === 0 &&
        (pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId) === clearRequestId;
      if (!clearStillCurrent) {
        return;
      }
      if (!cleared) {
        if (pane === 'right') {
          this.rightFilePath = path;
          this.rightPaneIntentionallyEmpty = false;
          this.rightEditorBridge.restoreDocumentTransition(transition);
          void this.readRightAndPush(path, clearRequestId, vaultId);
        } else {
          this.currentFilePath = path;
          this.editorBridge.restoreDocumentTransition(transition);
          void this.readAndPush(path, false, clearRequestId, vaultId, this.rightOpenRequestId);
        }
        this.showFailureFeedback('note', 'bridge', 'unknown', 'not_completed', 'reopen_note',
          '笔记已保存，但栏位未能清空；原笔记仍保留，请重试关闭。');
        return;
      }

      clearCommitted = true;
      // v2.82 82.3：关闭该栏笔记也是「离开」点。
      void this.discardQuickNoteIfBlank(vaultId, path);
      this.ensureRecentOpenStore();
      const store: RecentOpenStore = this.recentOpenStore as RecentOpenStore;
      store.recordClosed(vaultId, pane, path);
      try {
        this.refreshRecentOpenPaths();
      } catch (error) {
        hilog.warn(DOMAIN, TAG, '关闭后刷新最近笔记失败');
      }
      if (!this.flushWorkspaceSessionSave(true)) {
        this.showFailureFeedback('workspace', 'save', 'storage_failure', 'not_completed', 'check_status',
          '笔记已保存并关闭，但空栏状态未能写入工作区会话；重启后可能恢复旧布局。请检查存储状态。');
      }
      this.focusEmptyPane(pane);
    } catch (error) {
      const clearStillCurrent: boolean = pointerCleared && this.currentVaultId === vaultId &&
        this.paneFilePath(pane).length === 0 &&
        (pane === 'right' ? this.rightOpenRequestId : this.leftOpenRequestId) === clearRequestId;
      if (!clearCommitted && clearStillCurrent) {
        if (pane === 'right') {
          this.rightFilePath = path;
          this.rightPaneIntentionallyEmpty = previousRightEmpty;
          this.rightEditorBridge.restoreDocumentTransition(transition);
          try {
            await this.readRightAndPush(path, clearRequestId, vaultId);
          } catch (restoreError) {
            hilog.warn(DOMAIN, TAG, '关闭失败后恢复右栏内容失败');
          }
        } else {
          this.currentFilePath = path;
          this.editorBridge.restoreDocumentTransition(transition);
          try {
            await this.readAndPush(path, false, clearRequestId, vaultId, this.rightOpenRequestId);
          } catch (restoreError) {
            hilog.warn(DOMAIN, TAG, '关闭失败后恢复左栏内容失败');
          }
        }
      }
      if (clearCommitted) {
        hilog.error(DOMAIN, TAG, '栏位已关闭，但关闭后的状态更新失败');
        this.showFailureFeedback('workspace', 'save', 'storage_failure', 'not_completed', 'check_status',
          '笔记已关闭，但工作区状态更新失败；重启后可能恢复旧布局。请检查存储状态。');
      } else if (clearStillCurrent || isCurrentClose()) {
        this.showFailureFeedback('note', 'save', 'unknown', 'not_completed', 'retry',
          '笔记未关闭，当前内容仍保留。请检查保存状态后重试。');
      }
    } finally {
      if (pane === 'right' && this.rightCloseRequestId === closeId) {
        this.rightCloseRequestId = 0;
      } else if (pane === 'left' && this.leftCloseRequestId === closeId) {
        this.leftCloseRequestId = 0;
      }
    }
  }

  private focusEmptyPane(pane: string): void {
    // L-19 结论2 / L-20：零延迟定时器不保证目标挂树（2026-11-06 DFX JSCrash 实证），
    // 事件驱动才是可靠模式——目标已挂载立即请求；否则记待聚焦栏位，
    // 由目标行 onAppear 挂树后经 consumeEmptyPaneFocus 补齐（v1.46 46.5）。
    const focusId: string = this.emptyPaneFocusId(pane);
    try {
      if (this.getUIContext().getAttachedFrameNodeById(focusId) !== null) {
        FocusRequest.safely(this.getUIContext(), focusId);
        return;
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '空栏焦点预查询失败，转由挂载事件补齐');
    }
    this.pendingEmptyPaneFocus = pane;
  }

  private emptyPaneFocusId(pane: string): string {
    // 与 EmptyPane 渲染分支对齐：空库不渲染「重新打开」行，只能聚焦「新建笔记」
    //（DFX JSCrash 2026-11-06：空库 + 有最近关闭路径时曾指向必然不存在的
    // pane-empty-reopen-*，requestFocus 抛 150003 未捕获导致闪退；
    // 2026-11-08 起全应用收口 FocusRequest.safely，见 common/FocusRequest.ets）。
    return this.currentVaultNoteCount > 0 && this.paneLastClosedPath(pane).length > 0
      ? 'pane-empty-reopen-' + pane : 'pane-empty-new-' + pane;
  }

  private consumeEmptyPaneFocus(pane: string, focusId: string): void {
    if (this.pendingEmptyPaneFocus !== pane || this.emptyPaneFocusId(pane) !== focusId) {
      return; // 无待聚焦，或同栏其他动作先挂树（目标为 reopen 时 new 行不抢焦点）
    }
    this.pendingEmptyPaneFocus = '';
    FocusRequest.safely(this.getUIContext(), focusId);
  }

  private focusPaneBody(pane: string): void {
    const editing: boolean = this.experienceMode === 'professional' &&
      (pane === 'right' ? this.rightEditing : this.smMode === 'edit');
    if (editing) {
      (pane === 'right' ? this.rightEditorBridge : this.editorBridge).focus();
      return;
    }
    FocusRequest.safely(this.getUIContext(),
      pane === 'right' ? 'note-right-preview-web' : 'note-left-preview-web');
  }

  private paneLastClosedPath(pane: string): string {
    return pane === 'right' ? this.rightLastClosedPath : this.leftLastClosedPath;
  }

  private paneEmptyTitleSize(pane: string): number {
    return pane === 'right' ? Size.paneEmptyTitleRight :
      (this.isSingleScreenLayout() ? Size.paneEmptyTitleSingle : Size.paneEmptyTitleWide);
  }

  private paneRecentPaths(pane: string): string[] {
    const closedPath: string = this.paneLastClosedPath(pane);
    const paths: string[] = [];
    for (const path of this.recentOpenPaths) {
      if (path !== closedPath && paths.length < 4) {
        paths.push(path);
      }
    }
    return paths;
  }

  private openNoteNavigation(): void {
    if (this.focused) {
      this.focusNavigationOpen = true;
    } else if (this.breakpoint === Breakpoint.SM) {
      this.setDrawerOpen(true);
    } else {
      this.setSidebarCollapsed(false);
    }
  }

  private openFileInOtherPane(relPath: string): void {
    const targetPane: string = this.activePane === 'left' ? 'right' : 'left';
    this.activePane = targetPane;
    if (this.isSingleScreenLayout()) {
      this.setDrawerOpen(false);
      this.smMode = 'edit';
    }
    if (targetPane === 'right') {
      void this.loadRightFile(relPath);
    } else {
      void this.loadFile(relPath);
    }
  }

  /** 打开快切时重新扫描当前库，候选与目录展开状态无关。 */
  private openQuickSwitcher(targetPane: string = this.activePane): void {
    if (this.topView !== 'note' || this.currentVaultId.length === 0) {
      return;
    }
    const pane: string = targetPane === 'right' ? 'right' : 'left';
    if (pane !== this.activePane) {
      this.setActivePane(pane, true);
    }
    this.quickSwitchTargetPane = pane;
    const registry: VaultRegistry = VaultRegistry.get();
    const files: string[] = FileTree.allNotesOf(registry.accessFor(this.currentVaultId));
    this.ensureRecentOpenStore();
    const store: RecentOpenStore = this.recentOpenStore as RecentOpenStore;
    this.quickSwitchFiles = files;
    this.recentOpenPaths = store.load(this.currentVaultId, files);
    this.quickSwitchOpen = true;
  }

  /** v1.35 35.4：点开其他库的搜索结果先按现有流程切换到该库，成功后再打开笔记；失败停留原库。 */
  private async selectQuickSwitchFile(vaultId: string, relPath: string): Promise<void> {
    if (vaultId !== this.currentVaultId) {
      if (this.vaultSwitchInProgress) {
        promptAction.showToast({ message: '正在切换知识库，请稍候' });
        return;
      }
      await this.switchVault(vaultId);
      if (this.currentVaultId !== vaultId) {
        // switchVault 内部已给出失败原因并回滚到原库；不打开笔记。
        return;
      }
    }
    // v2.113：搜索命中打开时展开目标栏可能残留的折叠段（同篇重新打开也不例外）。
    this.previewBridgeForPane(this.quickSwitchTargetPane).expandAllHeadingFolds();
    this.quickSwitchOpen = false;
    this.onSelectFile(relPath, this.quickSwitchTargetPane, true);
  }

  private isCurrentLeftOpenTarget(path: string, vaultId: string, requestId: number = -1): boolean {
    return path === this.currentFilePath && vaultId === this.currentVaultId &&
      (requestId < 0 || requestId === this.leftOpenRequestId);
  }

  private isCurrentRightOpenTarget(path: string, vaultId: string, requestId: number = -1): boolean {
    return vaultId === this.currentVaultId && (requestId < 0 || requestId === this.rightOpenRequestId) &&
      (path.length === 0 || path === this.rightFilePath);
  }

  /** 取某栏会话的已落盘基线；会话缺失或不属于该笔记时返回 null（调用方按「状态未知」处理）。 */
  private sessionBaselineFor(vaultId: string, path: string, pane: string): string | null {
    const session: EditorNoteSession | null = pane === 'right' ? this.rightSession : this.leftSession;
    return session !== null && session.isFor(vaultId, path) ? session.baseline : null;
  }

  /**
   * 读取笔记全文并下发给 Web 编辑器（M0.5 spike 的加载路径）。
   * 读文件在 ArkTS 侧做（组件不碰 IO，硬约束 14）；读取失败返回 false，由切换方保留当前笔记并提示。
   * ⚠️ **先记会话基线再下发给编辑器**：若 Web 的 setContent 回灌一个 change
   * 事件，guard 才能识别「内容没变」跳过冗余写（否则会被当成新编辑重写一遍）。
   */
  private async readAndPush(relPath: string, initializeRight: boolean = true, requestId: number = -1,
    requestVaultId: string = '', rightRequestId: number = -1): Promise<boolean> {
    const targetVaultId: string = requestVaultId.length > 0 ? requestVaultId : this.currentVaultId;
    const effectiveRequestId: number = requestId < 0 ? this.leftOpenRequestId : requestId;
    const effectiveRightRequestId: number = rightRequestId < 0 ? this.rightOpenRequestId : rightRequestId;
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    let text: string | null = '';
    if (targetVaultId.length > 0 && relPath.length > 0) {
      text = NoteService.tryReadNote(VaultRegistry.get(), targetVaultId, relPath);
      if (text === null) {
        return false;
      }
    }
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    let displayText: string = text;
    let draftRecovered: boolean = false;
    if (targetVaultId.length > 0 && relPath.length > 0) {
      try {
        const recovery: NoteDraftRecovery = await NoteDraftService.recover(
          VaultRegistry.get(), targetVaultId, relPath, text);
        if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
          return false;
        }
        displayText = recovery.content;
        draftRecovered = recovery.recovered;
        this.reportDraftRecovery(targetVaultId, relPath, recovery);
      } catch (error) {
        if (this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
          this.showFailureFeedback('note', 'restore', 'unknown', 'status_unknown', 'check_status',
            '正式笔记已打开，但恢复草稿未能读取；草稿状态未确认。请先检查笔记，再重试恢复。');
        }
      }
    }
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    WorkspaceEditGuard.clear('left', targetVaultId, relPath);
    if (!this.workspaceSessionRestoring &&
      !(this.leftSession !== null && this.leftSession.isFor(targetVaultId, relPath))) {
      this.leftEditorScrollTop = 0;
      this.leftPreviewScrollTop = 0;
    }
    this.clearStaleSaveNotice(targetVaultId, relPath);
    this.editorDirty = false;
    this.editorLen = displayText.length;
    this.editorBridge.setNoteContext(targetVaultId, relPath.indexOf('/') >= 0
      ? relPath.substring(0, relPath.lastIndexOf('/')) : '');
    const contentRevision: number = await this.editorBridge.setContent(displayText);
    // 会话镜像编辑器现实：无条件创建（即使本次加载随后被取代）。撕裂窗口内的保存
    // 由 revision 校验拒绝 —— 不一致只会导致少存一次，绝不会存错文件（见 EditorNoteSession）。
    this.leftSession = new EditorNoteSession(targetVaultId, relPath, text, contentRevision);
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    this.applyNoteLintContent('left', targetVaultId, relPath, displayText);
    this.editorDirty = draftRecovered;
    if (relPath.length > 0 && relPath === this.rightFilePath) {
      // 同一篇笔记双栏打开：左栏加载后右栏的磁盘基线同步更新（仅当右会话仍属于该笔记）。
      if (this.rightSession !== null && this.rightSession.isFor(targetVaultId, relPath)) {
        this.rightSession.baseline = text;
      }
      this.rightEditorDirty = draftRecovered;
    }
    // M3 联动：文件加载后预览同步本页内容 + 告知笔记目录（相对图片引用的解析基准）
    this.previewBridge.clearHeadingFolds();
    this.previewBridge.clearReadingCover();
    this.previewBridge.resetDocument();
    this.previewBridge.setNoteDir(relPath.indexOf('/') >= 0 ? relPath.substring(0, relPath.lastIndexOf('/')) : '');
    this.pushPreview(displayText, true);
    if (!this.workspaceSessionRestoring) {
      // 34.5：沉浸阅读中双链本栏跳转按设计「回到顶部」，不复用离开旧笔记时的滚动位置。
      const resetToTop: boolean = this.immersivePane === 'left';
      this.editorBridge.restoreScrollTop(resetToTop ? 0 : this.leftEditorScrollTop);
      this.previewBridge.restoreScrollTop(resetToTop ? 0 : this.leftPreviewScrollTop);
    }
    // v1.88：右栏为空时不再把左栏笔记自动镜像过去（用户反馈双栏空态点击后两栏同开），
    // 文件名点击只在激活栏打开（原型 selectNote）；仅保留同篇双栏的右栏基线同步。
    if (initializeRight && this.rightFilePath === relPath && relPath.length > 0) {
      if (effectiveRightRequestId === this.rightOpenRequestId) {
        await this.readRightAndPush(relPath, effectiveRightRequestId, targetVaultId);
      }
    }
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    if (this.activePane === 'left') {
      this.updateChapterEntries(displayText, relPath);
    }
    await this.refreshSharedEditability();
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    await this.refreshActiveChaptersFromBridge();
    if (!this.isCurrentLeftOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    this.applyRestoredChapterSelection();
    if (!this.workspaceSessionRestoring && relPath.length > 0 && this.topView === 'note') {
      this.workspaceSessionSavingEnabled = true;
    }
    this.scheduleWorkspaceSessionSave();
    if (draftRecovered) {
      this.scheduleSave();
    }
    void this.refreshBacklinks();
    return true;
  }

  private async readRightAndPush(relPath: string, requestId: number = -1,
    requestVaultId: string = ''): Promise<boolean> {
    const targetVaultId: string = requestVaultId.length > 0 ? requestVaultId : this.currentVaultId;
    const effectiveRequestId: number = requestId < 0 ? this.rightOpenRequestId : requestId;
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    let text: string | null = '';
    if (targetVaultId.length > 0 && relPath.length > 0) {
      text = NoteService.tryReadNote(VaultRegistry.get(), targetVaultId, relPath);
      if (text === null) {
        return false;
      }
    }
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    let displayText: string = text;
    let draftRecovered: boolean = false;
    if (targetVaultId.length > 0 && relPath.length > 0) {
      try {
        const recovery: NoteDraftRecovery = await NoteDraftService.recover(
          VaultRegistry.get(), targetVaultId, relPath, text);
        if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
          return false;
        }
        displayText = recovery.content;
        draftRecovered = recovery.recovered;
        this.reportDraftRecovery(targetVaultId, relPath, recovery);
      } catch (error) {
        if (this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
          this.showFailureFeedback('note', 'restore', 'unknown', 'status_unknown', 'check_status',
            '正式笔记已打开，但恢复草稿未能读取；草稿状态未确认。请先检查笔记，再重试恢复。');
        }
      }
    }
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    if (!this.workspaceSessionRestoring &&
      !(this.rightSession !== null && this.rightSession.isFor(targetVaultId, relPath))) {
      this.rightEditorScrollTop = 0;
      this.rightPreviewScrollTop = 0;
    }
    this.clearStaleSaveNotice(targetVaultId, relPath);
    WorkspaceEditGuard.clear('right', targetVaultId, relPath);
    this.rightEditorDirty = false;
    this.rightEditorLen = displayText.length;
    this.rightEditorBridge.setNoteContext(targetVaultId, relPath.indexOf('/') >= 0
      ? relPath.substring(0, relPath.lastIndexOf('/')) : '');
    const contentRevision: number = await this.rightEditorBridge.setContent(displayText);
    // 同 readAndPush：会话无条件镜像编辑器现实，保存链用 revision 校验兜底。
    this.rightSession = new EditorNoteSession(targetVaultId, relPath, text, contentRevision);
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    this.applyNoteLintContent('right', targetVaultId, relPath, displayText);
    this.rightEditorDirty = draftRecovered;
    this.rightPreviewBridge.clearHeadingFolds();
    this.rightPreviewBridge.clearReadingCover();
    this.rightPreviewBridge.resetDocument();
    this.rightPreviewBridge.setNoteDir(relPath.indexOf('/') >= 0 ? relPath.substring(0, relPath.lastIndexOf('/')) : '');
    this.pushRightPreview(displayText, true);
    if (!this.workspaceSessionRestoring) {
      // 34.5：沉浸阅读中双链本栏跳转按设计「回到顶部」，不复用离开旧笔记时的滚动位置。
      const resetToTop: boolean = this.immersivePane === 'right';
      this.rightEditorBridge.restoreScrollTop(resetToTop ? 0 : this.rightEditorScrollTop);
      this.rightPreviewBridge.restoreScrollTop(resetToTop ? 0 : this.rightPreviewScrollTop);
    }
    if (this.activePane === 'right') {
      this.updateChapterEntries(displayText, relPath);
    }
    await this.refreshSharedEditability();
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    await this.refreshActiveChaptersFromBridge();
    if (!this.isCurrentRightOpenTarget(relPath, targetVaultId, effectiveRequestId)) {
      return false;
    }
    if (relPath.length > 0) {
      this.rightPaneIntentionallyEmpty = false;
    }
    this.applyRestoredChapterSelection();
    if (!this.workspaceSessionRestoring && relPath.length > 0 && this.topView === 'note') {
      this.workspaceSessionSavingEnabled = true;
    }
    this.scheduleWorkspaceSessionSave();
    if (draftRecovered) {
      if (relPath === this.currentFilePath) {
        this.scheduleSave();
      } else {
        this.scheduleRightSave();
      }
    }
    return true;
  }

  /**
   * 右栏打开笔记。pushNav（默认 true）时打开成功把被替换的旧右栏笔记压入返回历史
   * （v2.9，2026-12-06 扩到所有打开路径）；goBackNoteNav 弹栈回跳传 false 防乒乓。
   */
  private async loadRightFile(relPath: string, pushNav: boolean = true): Promise<void> {
    // v2.21 21.2：右栏打开笔记（含点当前右栏同一篇，越过下方同路径早退）即关图片视图。
    this.rightImageRelPath = '';
    const previousPath: string = this.rightFilePath;
    const vaultId: string = this.currentVaultId;
    if (relPath === previousPath) {
      return;
    }
    const requestId: number = ++this.rightOpenRequestId;
    const documentTransition: number = this.rightEditorBridge.beginDocumentTransition();
    this.workspaceOpenRequests++;
    try {
      this.resetSaveFeedback();
      if (!await this.flushRightSave(previousPath, vaultId, false)) {
        this.rightEditorBridge.restoreDocumentTransition(documentTransition);
        return;
      }
      if (!this.isCurrentRightOpenTarget('', vaultId, requestId)) {
        return;
      }
      this.resetSaveFeedback();
      this.rightFilePath = relPath;
      if (!await this.readRightAndPush(relPath, requestId, vaultId)) {
        if (this.isCurrentRightOpenTarget(relPath, vaultId, requestId)) {
          this.rightFilePath = previousPath;
          this.rightEditorBridge.restoreDocumentTransition(documentTransition);
          this.showFailureFeedback('note', 'read', 'unknown', 'not_completed', 'reopen_note',
            '右栏目标笔记未打开；原右栏笔记仍保留。请重新选择或重试。');
        }
        return;
      }
      if (!this.isCurrentRightOpenTarget(relPath, vaultId, requestId)) {
        return;
      }
      if (pushNav && previousPath.length > 0 && previousPath !== relPath) {
        this.pushNoteNav('right', previousPath);
      }
      this.recordPaneOpened(vaultId, relPath, 'right');
    } finally {
      this.workspaceOpenRequests = Math.max(0, this.workspaceOpenRequests - 1);
      this.scheduleWorkspaceSessionSave();
    }
  }

  private async flushRightSave(targetPath: string = this.rightFilePath,
    targetVaultId: string = this.currentVaultId, showFeedback: boolean = true): Promise<boolean> {
    if (this.applicationDataSnapshotInProgress) {
      return true;
    }
    if (this.rightSaveTimer !== -1) {
      clearTimeout(this.rightSaveTimer);
      this.rightSaveTimer = -1;
    }
    if (targetPath.length === 0 || targetVaultId.length === 0 || !this.rightEditorBridge.ready) {
      return true;
    }
    // 双栏真共享（左栏也持有该笔记的活动会话）才委托单一活动编辑器；左栏无会话时
    // currentFilePath 与 targetPath 相等可能只是 loadFile 打开同笔记前预写了路径，
    // 此时右栏是唯一持有者，须走右栏自身会话——否则 sharedNoteEditor 落到空左栏，
    // 会话守卫静默拒绝（return false 无提示），loadFile 回滚后表现为点击无响应。
    if (targetPath === this.currentFilePath && targetVaultId === this.currentVaultId &&
      this.leftSession !== null && this.leftSession.isFor(targetVaultId, targetPath)) {
      return await this.flushSave(targetPath, targetVaultId, this.sharedNoteEditor(), showFeedback);
    }
    // 会话即写入许可：右栏没有「本笔记」的活动会话 → 拒绝（编辑器内容身份未确认）。
    const session: EditorNoteSession | null = this.rightSession;
    if (session === null || !session.isFor(targetVaultId, targetPath)) {
      return false;
    }
    const savedText: string = session.baseline;
    if (this.rightComposing) {
      return false;
    }
    const feedbackRevision: number = this.saveFeedbackRevision;
    let text: string = '';
    let textRevision: number = -1;
    try {
      const snapshot: EditorSnapshot = await this.rightEditorBridge.getContentSnapshot();
      text = snapshot.text;
      textRevision = snapshot.revision;
    } catch (error) {
      this.showFailureFeedback('note', 'bridge', 'unknown', 'not_completed', 'retry',
        '未能读取右栏编辑内容；本次未写入文件，当前编辑仍保留。请稍后重试。');
      return false;
    }
    if (this.rightComposing || (targetPath.length > 0 && targetPath === this.currentFilePath &&
      targetPath === this.rightFilePath && this.leftComposing)) {
      return false;
    }
    // 内容身份校验（防串写核心）：编辑器回包的 revision 必须与创建会话那次 setContent
    // 下发的 revision 一致，且回包期间会话未被换掉，才允许把正文写入 targetPath。
    if (this.rightSession !== session || textRevision !== session.revision) {
      return false;
    }
    if (text !== savedText && !this.rightEditorDirty) {
      if (isEditorTextEquivalent(savedText, text)) {
        return true;
      }
      // 「以编辑区为准」一次性放行（v1.70 AC-01）：跳过弹窗拒写，落进下方正常保存路径；
      // 放行键由 saveEditorMismatchFromEditor 在保存结束清除。
      if (this.editorMismatchApprovalKey !==
        editorMismatchApprovalKeyOf('right', targetVaultId, targetPath)) {
        hilog.error(DOMAIN, TAG,
          '右栏保存前校验失败：编辑器内容与最近保存版本不一致且无未保存标记，触发编辑恢复弹窗，差异：%{public}s',
          describeEditorTextMismatch(savedText, text));
        this.showEditorMismatchRecovery(targetVaultId, targetPath, 'right', savedText, text);
        return false;
      }
    }
    if (text === savedText) {
      if (targetPath === this.rightFilePath && targetVaultId === this.currentVaultId) {
        WorkspaceEditGuard.clear('right', targetVaultId, targetPath);
        this.rightEditorDirty = false;
      }
      return true;
    }
    try {
      if (!await this.persistEditorDraftSnapshot(targetVaultId, targetPath, savedText, text)) {
        return false;
      }
      if (this.rightSession !== session) {
        return false;
      }
      await NoteService.saveNote(VaultRegistry.get(), targetVaultId, targetPath, text, savedText);
      await this.clearEditorDraftAfterSave(targetVaultId, targetPath, text);
      if (this.rightSession !== session) {
        WorkspaceEditGuard.clear('right', targetVaultId, targetPath);
        return true;
      }
      this.clearStaleSaveNotice(targetVaultId, targetPath);
      if (targetPath === this.rightFilePath && targetVaultId === this.currentVaultId) {
        session.baseline = text;
        WorkspaceEditGuard.clear('right', targetVaultId, targetPath);
        this.rightEditorDirty = false;
      }
      if (targetPath === this.currentFilePath && targetVaultId === this.currentVaultId) {
        if (this.leftSession !== null && this.leftSession.isFor(targetVaultId, targetPath)) {
          this.leftSession.baseline = text;
        }
        this.editorDirty = false;
        void this.refreshBacklinks();
      }
      if (shouldShowSaveFeedback({
        contentReadSucceeded: true,
        writeSucceeded: true,
        feedbackEnabled: showFeedback,
        saveRevisionCurrent: feedbackRevision === this.saveFeedbackRevision,
        noteViewActive: this.topView === 'note',
        targetCurrent: targetPath === this.rightFilePath && targetVaultId === this.currentVaultId
      })) {
        this.showSaveFeedback();
      }
      this.onTodoSourceMayHaveChanged();
      return true;
    } catch (error) {
      this.handleEditorSaveError(targetVaultId, targetPath, error);
      return false;
    }
  }

  private scheduleRightSave(): void {
    if (this.applicationDataSnapshotInProgress) {
      return;
    }
    if (this.rightFilePath.length === 0) {
      return;
    }
    if (this.rightFilePath === this.currentFilePath) {
      if (this.saveTimer !== -1) {
        clearTimeout(this.saveTimer);
      }
      this.saveTimer = setTimeout((): void => {
        this.saveTimer = -1;
        void this.flushRightSave();
      }, 800);
      return;
    }
    if (this.rightSaveTimer !== -1) {
      clearTimeout(this.rightSaveTimer);
    }
    this.rightSaveTimer = setTimeout((): void => {
      this.rightSaveTimer = -1;
      void this.flushRightSave();
    }, 800);
  }

  private pushRightPreview(text: string, force: boolean = false): void {
    if (!force && text === this.rightLastPreviewText) {
      return;
    }
    this.rightLastPreviewText = text;
    this.rightPreviewBridge.setHeadingFoldNote(this.currentVaultId, 'right', this.rightFilePath);
    this.rightPreviewBridge.setReadingCoverNote(this.currentVaultId, 'right', this.rightFilePath);
    if (this.currentVaultId.length > 0 && this.rightFilePath.length > 0) {
      const files: string[] = WikiLinkService.files(VaultRegistry.get(), this.currentVaultId);
      const rendered = WikiLinkParser.renderForPreviewWithSourceMap(text, this.rightFilePath, files);
      this.rightPreviewBridge.setContent(rendered.markdown, text, rendered.edits);
    } else {
      this.rightPreviewBridge.setContent(text, text);
    }
  }

  private async syncLeftContentToRight(): Promise<void> {
    if (this.currentFilePath.length === 0 || this.rightFilePath !== this.currentFilePath ||
      !this.editorBridge.ready) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const targetPath: string = this.currentFilePath;
    const leftRequestId: number = this.leftOpenRequestId;
    const rightRequestId: number = this.rightOpenRequestId;
    const isCurrentMirrorTarget = (): boolean => this.currentVaultId === vaultId &&
      this.currentFilePath === targetPath && this.rightFilePath === targetPath &&
      this.leftOpenRequestId === leftRequestId && this.rightOpenRequestId === rightRequestId;
    try {
      // 镜像前置校验：源会话必须仍属于本笔记，读到的正文才可信为本笔记内容。
      const sourceSession: EditorNoteSession | null = this.leftSession;
      if (sourceSession === null || !sourceSession.isFor(vaultId, targetPath)) {
        return;
      }
      const snapshot: EditorSnapshot = await this.editorBridge.getContentSnapshot();
      if (snapshot.revision !== sourceSession.revision || this.leftSession !== sourceSession ||
        !isCurrentMirrorTarget()) {
        return;
      }
      const text: string = snapshot.text;
      this.pushRightPreview(text);
      this.updateChapterEntries(text, targetPath);
      if (this.rightEditorBridge.ready && !this.rightComposing) {
        const mirrorRevision: number = await this.rightEditorBridge.setContent(text);
        if (!isCurrentMirrorTarget()) {
          return;
        }
        // 会话镜像编辑器现实：右栏编辑器已持有新代次内容，右会话对象未换则记入新 revision。
        if (this.rightSession !== null && this.rightSession.isFor(vaultId, targetPath)) {
          this.rightSession.revision = mirrorRevision;
        }
        WorkspaceEditGuard.clear('right', vaultId, targetPath);
        this.rightEditorDirty = false;
        this.applyNoteLintContent('right', vaultId, targetPath, text);
      }
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '双栏同步右栏失败');
    }
  }

  private async syncRightContentToLeft(): Promise<void> {
    if (this.rightFilePath.length === 0 || this.rightFilePath !== this.currentFilePath ||
      !this.rightEditorBridge.ready) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const targetPath: string = this.currentFilePath;
    const leftRequestId: number = this.leftOpenRequestId;
    const rightRequestId: number = this.rightOpenRequestId;
    const isCurrentMirrorTarget = (): boolean => this.currentVaultId === vaultId &&
      this.currentFilePath === targetPath && this.rightFilePath === targetPath &&
      this.leftOpenRequestId === leftRequestId && this.rightOpenRequestId === rightRequestId;
    try {
      // 镜像前置校验（2026-11-08 跨笔记串写主防线）：源会话必须仍属于本笔记，
      // 且编辑器回包 revision 与会话记录一致 —— 否则源栏持有的是别的笔记的正文，拒绝镜像。
      const sourceSession: EditorNoteSession | null = this.rightSession;
      if (sourceSession === null || !sourceSession.isFor(vaultId, targetPath)) {
        return;
      }
      const snapshot: EditorSnapshot = await this.rightEditorBridge.getContentSnapshot();
      if (snapshot.revision !== sourceSession.revision || this.rightSession !== sourceSession ||
        !isCurrentMirrorTarget()) {
        return;
      }
      const text: string = snapshot.text;
      this.pushPreview(text);
      if (!this.rightCodePreviewEditing && !this.rightCodeEditPending) {
        this.pushRightPreview(text);
      }
      if (this.editorBridge.ready && !this.leftComposing) {
        const mirrorRevision: number = await this.editorBridge.setContent(text);
        if (!isCurrentMirrorTarget()) {
          return;
        }
        if (this.leftSession !== null && this.leftSession.isFor(vaultId, targetPath)) {
          this.leftSession.revision = mirrorRevision;
        }
        WorkspaceEditGuard.mark('left', vaultId, targetPath);
        this.editorDirty = true;
        this.applyNoteLintContent('left', vaultId, targetPath, text);
      }
      if (!isCurrentMirrorTarget()) {
        return;
      }
      WorkspaceEditGuard.clear('right', vaultId, targetPath);
      this.rightEditorDirty = false;
      this.updateChapterEntries(text, targetPath);
    } catch (error) {
      hilog.warn(DOMAIN, TAG, '双栏同步左栏失败');
    }
  }

  private onLeftCompositionChange(composing: boolean): void {
    this.leftComposing = composing;
    void this.refreshSharedEditability();
  }

  private onRightCompositionChange(composing: boolean): void {
    this.rightComposing = composing;
    void this.refreshSharedEditability();
  }

  /**
   * 切换当前打开的文件（M2 协同 2.3）。
   *
   * ⚠️ **顺序（2026-10-18 修 bug 后定案）**：先把 `currentFilePath` 指向新文件，
   * 再去 flush 旧文件（用捕获的 `prev` 作写入目标），最后加载新内容。
   * 之前写成「先 await flushSave() 再赋值」有两个错：
   *  1. flush 是跨进程 Web 调用（getContent → runJavaScript），一抛错/卡住，
   *     `currentFilePath` 和 readAndPush 就永远不执行 —— 用户表现是「点了文件没反应、
   *     左下角文件名一直停在第一篇」（loadFile 是 void 调用，异常被静默吞掉）。
   *  2. UI（侧栏选中态 / 底部状态栏 / 编辑区标题）都被一次异步 IO 拖住才更新。
   * 改成先切指针后 flush，UI 立刻跟上；flush 用捕获的 prev 写旧内容，**不会串到新路径**。
   */
  /**
   * 左栏打开笔记。pushNav（默认 true）时打开成功把被替换的旧左栏笔记压入返回历史
   * （v2.9，2026-12-06 扩到所有打开路径）；goBackNoteNav 弹栈回跳传 false 防乒乓。
   */
  private async loadFile(relPath: string, pushNav: boolean = true): Promise<void> {
    // v2.21 21.2：左栏打开任意笔记即关图片视图（需求文档 §3 21.2 生命周期）。
    this.leftImageRelPath = '';
    this.workspaceOpenRequests++;
    try {
      this.resetSaveFeedback();
      const prev: string = this.currentFilePath;
      const vaultId: string = this.currentVaultId;
      const requestId: number = ++this.leftOpenRequestId;
      const rightRequestId: number = this.rightOpenRequestId;
      const documentTransition: number = this.editorBridge.beginDocumentTransition();
      const rightSharesPrevious: boolean = this.rightFilePath === prev && prev.length > 0;
      const rightIsActiveEditor: boolean = rightSharesPrevious && !this.leftComposing &&
        (this.rightComposing || this.rightEditorDirty || (this.rightEditing && this.activePane === 'right'));
      this.currentFilePath = relPath;
      if (rightIsActiveEditor && !await this.flushRightSave(prev, vaultId)) {
        if (this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
          hilog.warn(DOMAIN, TAG, '共享笔记右栏保存失败，回滚本次左栏打开操作');
          this.currentFilePath = prev;
          this.editorBridge.restoreDocumentTransition(documentTransition);
          this.scheduleSave();
        }
        return;
      }
      if (!this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
        return;
      }
      if (!rightIsActiveEditor && !await this.flushSave(prev, vaultId)) {
        if (this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
          hilog.warn(DOMAIN, TAG, '旧笔记保存失败，回滚本次打开操作，新笔记未加载');
          this.currentFilePath = prev;
          this.editorBridge.restoreDocumentTransition(documentTransition);
          this.scheduleSave();
        }
        return;
      }
      if (!this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
        return;
      }
      if (!rightSharesPrevious && this.rightFilePath.length > 0 &&
        !await this.flushRightSave(this.rightFilePath, vaultId)) {
        if (this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
          hilog.warn(DOMAIN, TAG, '右栏笔记保存失败，回滚本次左栏打开操作');
          this.currentFilePath = prev;
          this.editorBridge.restoreDocumentTransition(documentTransition);
          this.scheduleSave();
        }
        return;
      }
      if (!this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
        return;
      }
      if (!await this.readAndPush(relPath, true, requestId, vaultId, rightRequestId)) {
        if (!this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
          return;
        }
        hilog.warn(DOMAIN, TAG, '目标笔记加载失败，回滚本次打开操作');
        this.currentFilePath = prev;
        this.editorBridge.restoreDocumentTransition(documentTransition);
        this.showFailureFeedback('note', 'read', 'unknown', 'not_completed', 'reopen_note',
          '目标笔记未打开；原笔记仍保留。请从文件树重新选择或重试。');
        return;
      }
      if (!this.isCurrentLeftOpenTarget(relPath, vaultId, requestId)) {
        return;
      }
      if (pushNav && prev.length > 0 && prev !== relPath) {
        this.pushNoteNav('left', prev);
      }
      this.recordPaneOpened(vaultId, relPath, 'left');
    } finally {
      this.workspaceOpenRequests = Math.max(0, this.workspaceOpenRequests - 1);
      this.scheduleWorkspaceSessionSave();
    }
  }

  /**
   * 立刻把编辑器当前内容落盘（防抖到点 / 切文件前 / 后台时调用）。
   *
   * @param targetPath 写入目标，缺省为 `currentFilePath`。切文件时由 loadFile 传入**旧路径**：
   *   那时指针已经指向新文件，但编辑器里还是旧内容，必须写回旧路径。
   *
   * ⚠️ **本函数约定「永不抛错」**：它是尽力而为的保存，调用方（loadFile 切文件、
   *   doDeletePath 删除、onPageHide 后台兜底）都排在关键动作之前，一旦抛出就会
   *   连带把「打开文件 / 删除」整个动作吞掉（void 调用 + 静默 rejection）。
   *   所以 getContent 与 saveNote 两处 IO 都各自包 try/catch。
   */
  private async flushSave(targetPath: string | null = null, targetVaultId: string = '',
    sourceBridge: EditorBridge | null = null, showFeedback: boolean = true): Promise<boolean> {
    if (this.applicationDataSnapshotInProgress) {
      return true;
    }
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    const path: string = targetPath === null ? this.currentFilePath : targetPath;
    const vaultId: string = targetVaultId.length > 0 ? targetVaultId : this.currentVaultId;
    const feedbackRevision: number = this.saveFeedbackRevision;
    const source: EditorBridge = sourceBridge === null ? this.editorBridge : sourceBridge;
    if (vaultId.length === 0 || path.length === 0) {
      return true;
    }
    // 编辑器未就绪时 getContent 返回 ''，此时落盘会把真实文件清空 —— 必须跳过
    if (!source.ready) {
      return true;
    }
    const sourceIsRight: boolean = source === this.rightEditorBridge;
    // 会话即写入许可：源栏没有「本笔记」的活动会话 → 拒绝（编辑器内容身份未确认）。
    const session: EditorNoteSession | null = sourceIsRight ? this.rightSession : this.leftSession;
    if (session === null || !session.isFor(vaultId, path)) {
      return false;
    }
    const expectedText: string = session.baseline;
    const sharedNoteCompositionActive: boolean = path === this.currentFilePath &&
      path === this.rightFilePath && (this.leftComposing || this.rightComposing);
    const sourceCompositionActive: boolean = source === this.rightEditorBridge
      ? this.rightComposing : this.leftComposing;
    if (sharedNoteCompositionActive || sourceCompositionActive) {
      // IME 的 compositionend 与最终 input/change 可能不是同一时刻；不要把候选串写盘。
      // 提交后的 change 事件会重新安排自动保存。
      return false;
    }
    let text: string = '';
    let textRevision: number = -1;
    try {
      const snapshot: EditorSnapshot = await source.getContentSnapshot();
      text = snapshot.text;
      textRevision = snapshot.revision;
    } catch (error) {
      // 拉不到内容：放弃这次保存（拿空串落盘会清空文件），但绝不让异常外泄挡住调用方
      const fetchError = error as Error;
      hilog.warn(DOMAIN, TAG, 'flushSave 拉取编辑器内容失败，跳过保存：%{public}s',
        fetchError.message ?? 'unknown');
      this.showFailureFeedback('note', 'bridge', 'unknown', 'not_completed', 'retry',
        '未能读取编辑器内容；本次未写入文件，当前编辑仍保留。请稍后重试。');
      return false;
    }
    const sharedNoteCompositionStarted: boolean = path === this.currentFilePath &&
      path === this.rightFilePath && (this.leftComposing || this.rightComposing);
    const sourceCompositionStarted: boolean = source === this.rightEditorBridge
      ? this.rightComposing : this.leftComposing;
    if (sharedNoteCompositionStarted || sourceCompositionStarted) {
      return false;
    }
    // 内容身份校验（防串写核心，见 EditorNoteSession）：编辑器回包的 revision 必须与
    // 创建会话那次 setContent 下发的 revision 一致，且回包期间会话未被换掉。
    if ((sourceIsRight ? this.rightSession : this.leftSession) !== session ||
      textRevision !== session.revision) {
      return false;
    }
    const sourceDirty: boolean = sourceIsRight ? this.rightEditorDirty : this.editorDirty;
    const sharedNoteDirty: boolean = path === this.currentFilePath && path === this.rightFilePath &&
      (this.editorDirty || this.rightEditorDirty);
    const pane: string = sourceIsRight ? 'right' : 'left';
    if (text !== expectedText && !sourceDirty && !sharedNoteDirty) {
      if (isEditorTextEquivalent(expectedText, text)) {
        return true;
      }
      // 「以编辑区为准」一次性放行（v1.70 AC-01）：跳过弹窗拒写，落进下方正常保存路径；
      // 放行键由 saveEditorMismatchFromEditor 在保存结束清除。
      if (this.editorMismatchApprovalKey !== editorMismatchApprovalKeyOf(pane, vaultId, path)) {
        hilog.error(DOMAIN, TAG,
          '保存前校验失败（pane=%{public}s）：编辑器内容与最近保存版本不一致且无未保存标记，触发编辑恢复弹窗，差异：%{public}s',
          pane,
          describeEditorTextMismatch(expectedText, text));
        this.showEditorMismatchRecovery(vaultId, path, pane, expectedText, text);
        return false;
      }
    }
    if (text === expectedText) {
      WorkspaceEditGuard.clear('left', vaultId, path);
      if (path === this.currentFilePath && vaultId === this.currentVaultId) {
        this.editorDirty = false;
        if (path === this.rightFilePath) {
          WorkspaceEditGuard.clear('right', vaultId, path);
          this.rightEditorDirty = false;
        }
      }
      return true;
    }
    try {
      if (!await this.persistEditorDraftSnapshot(vaultId, path, expectedText, text)) {
        return false;
      }
      if ((sourceIsRight ? this.rightSession : this.leftSession) !== session) {
        return false;
      }
      await NoteService.saveNote(VaultRegistry.get(), vaultId, path, text, expectedText);
      await this.clearEditorDraftAfterSave(vaultId, path, text);
      // v2.17 17.3：保存成功后自动留档历史快照（fire-and-forget，不阻断保存链）。
      // auto 节流（同笔记 10 分钟）在服务层按持久化 index 判定，这里无需再拦。
      void NoteHistoryService.saveSnapshot(VaultRegistry.get(), vaultId, path, text, 'auto')
        .catch((error: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, '自动历史留档失败 code=%{public}d message=%{public}s',
            error.code, error.message);
        });
      if ((sourceIsRight ? this.rightSession : this.leftSession) !== session) {
        WorkspaceEditGuard.clear('left', vaultId, path);
        return true;
      }
      this.clearStaleSaveNotice(vaultId, path);
      // 保存成功：源会话基线推进到新落盘内容（会话对象未变，直接改 baseline）。
      session.baseline = text;
      WorkspaceEditGuard.clear('left', vaultId, path);
      if (path === this.currentFilePath && vaultId === this.currentVaultId) {
        this.editorDirty = false;
        if (path === this.rightFilePath) {
          const sharedRightSession: EditorNoteSession | null = this.rightSession;
          if (sharedRightSession !== null && sharedRightSession.isFor(vaultId, path)) {
            sharedRightSession.baseline = text;
          }
          WorkspaceEditGuard.clear('right', vaultId, path);
          this.rightEditorDirty = false;
          const mirror: EditorBridge = source === this.rightEditorBridge
            ? this.editorBridge : this.rightEditorBridge;
          if (mirror.ready && !this.leftComposing && !this.rightComposing) {
            const mirrorRevision: number = await mirror.setContent(text);
            // 镜像编辑器已持有新代次内容；其会话对象未换且仍属于本笔记则记入新 revision。
            const mirrorSession: EditorNoteSession | null = mirror === this.editorBridge
              ? this.leftSession : this.rightSession;
            if (mirrorSession !== null && mirrorSession.isFor(vaultId, path)) {
              mirrorSession.revision = mirrorRevision;
            }
          }
          this.pushPreview(text);
          this.pushRightPreview(text);
        }
        void this.refreshBacklinks();
      }
      if (shouldShowSaveFeedback({
        contentReadSucceeded: true,
        writeSucceeded: true,
        feedbackEnabled: showFeedback,
        saveRevisionCurrent: feedbackRevision === this.saveFeedbackRevision,
        noteViewActive: this.topView === 'note',
        targetCurrent: path === this.currentFilePath && vaultId === this.currentVaultId
      })) {
        this.showSaveFeedback();
      }
      this.onTodoSourceMayHaveChanged();
      return true;
    } catch (error) {
      this.handleEditorSaveError(vaultId, path, error);
      return false;
    }
  }

  /** Persist visible workspace content without creating two writers for a shared note. */
  private async flushWorkspaceSaves(): Promise<boolean> {
    if (this.currentFilePath.length > 0 && this.currentFilePath === this.rightFilePath) {
      return await this.flushSave(this.currentFilePath, this.currentVaultId, this.sharedNoteEditor());
    }
    if (!await this.flushSave()) {
      return false;
    }
    return await this.flushRightSave();
  }

  /** 编辑器有改动：防抖 800ms 后再落盘，避免每次击键都写盘 */
  private scheduleSave(): void {
    if (this.applicationDataSnapshotInProgress || this.currentFilePath.length === 0) {
      return;
    }
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
    }
    this.saveTimer = setTimeout((): void => {
      this.saveTimer = -1;
      void this.flushSave();
    }, 800);
  }

  // ===== M3 预览联动（3.2 编辑/预览实时联动） =====

  /** 把文本推给预览渲染（相同内容跳过；预览未就绪时进其内部队列不丢） */
  private pushPreview(text: string, force: boolean = false): void {
    if (!force && text === this.lastPreviewText) {
      return;
    }
    this.lastPreviewText = text;
    this.previewBridge.setHeadingFoldNote(this.currentVaultId, 'left', this.currentFilePath);
    this.previewBridge.setReadingCoverNote(this.currentVaultId, 'left', this.currentFilePath);
    if (this.currentVaultId.length > 0 && this.currentFilePath.length > 0) {
      const files: string[] = WikiLinkService.files(VaultRegistry.get(), this.currentVaultId);
      const rendered = WikiLinkParser.renderForPreviewWithSourceMap(text, this.currentFilePath, files);
      this.previewBridge.setContent(rendered.markdown, text, rendered.edits);
    } else {
      this.previewBridge.setContent(text, text);
    }
  }

  private provideWikiLinkCompletions(id: number, query: string, pane: string = 'left'): void {
    let candidates: WikiLinkCandidate[] = [];
    if (this.currentVaultId.length > 0) {
      candidates = WikiLinkParser.completionCandidates(query,
        WikiLinkService.files(VaultRegistry.get(), this.currentVaultId));
    }
    const bridge: EditorBridge = pane === 'right' ? this.rightEditorBridge : this.editorBridge;
    bridge.setLinkCandidatesResult(id, JSON.stringify(candidates));
  }

  private provideRightWikiLinkCompletions(id: number, query: string): void {
    this.provideWikiLinkCompletions(id, query, 'right');
  }

  private async handleWikiLinkClick(target: string, pane: string = 'left'): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const sourcePath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || sourcePath.length === 0) {
      return;
    }
    const registry: VaultRegistry = VaultRegistry.get();
    const resolution: WikiLinkResolution = WikiLinkParser.resolve(target, sourcePath,
      WikiLinkService.files(registry, vaultId));
    if (resolution.status === 'resolved') {
      // v2.9 返回历史：入栈已收敛到 loadFile / loadRightFile 成功路径（2026-12-06）。
      if (pane === 'right') {
        void this.loadRightFile(resolution.path);
      } else {
        void this.loadFile(resolution.path);
      }
      return;
    }
    if (resolution.status === 'ambiguous') {
      promptAction.showToast({ message: '目标不唯一，请在链接中补全 .md 或 .markdown' });
      return;
    }
    if (resolution.status === 'invalid') {
      promptAction.showToast({ message: '链接路径无效' });
      return;
    }
    const result = await this.getUIContext().getPromptAction().showDialog({
      title: '目标笔记尚未创建',
      message: '是否创建「' + resolution.path + '」？',
      buttons: [
        { text: '取消', color: $r('app.color.text_secondary') },
        { text: '创建笔记', color: $r('app.color.brand') }
      ]
    });
    if (result.index !== 1) {
      return;
    }
    const currentSourcePath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId !== this.currentVaultId || sourcePath !== currentSourcePath) {
      promptAction.showToast({ message: '当前笔记已变化，请重新打开链接' });
      return;
    }
    const latest: WikiLinkResolution = WikiLinkParser.resolve(target, sourcePath,
      WikiLinkService.files(registry, vaultId));
    if (latest.status === 'resolved') {
      if (pane === 'right') {
        void this.loadRightFile(latest.path);
      } else {
        void this.loadFile(latest.path);
      }
      return;
    }
    if (latest.status !== 'missing') {
      promptAction.showToast({ message: latest.status === 'ambiguous'
        ? '目标不唯一，请在链接中补全扩展名' : '链接路径无效' });
      return;
    }
    try {
      if (NoteService.normalizeRelPath(latest.path) !== latest.path) {
        promptAction.showToast({ message: '链接路径包含不支持的文件名' });
        return;
      }
      const createdPath: string = NoteService.createNote(registry, vaultId, latest.path);
      this.revealPath = createdPath;
      this.refreshFileTree();
      if (this.breakpoint === Breakpoint.SM) {
        this.setDrawerOpen(false);
        this.smMode = 'edit';
      }
      if (pane === 'right') {
        await this.loadRightFile(createdPath);
      } else {
        await this.loadFile(createdPath);
      }
    } catch (error) {
      this.toastRegistryError('创建链接目标失败', error, 'file', 'create');
    }
  }

  /**
   * v2.11 标签过滤态唯一写入口（211.6）：侧栏药丸 / 过滤条 / 预览 chip 都经
   * 回调改这里，FileTreeView 经 @Prop 镜像。会话内存态，不进工作区快照。
   * 走查修订（2026-11-30）：过滤自「标签」页签进入时记来源，清除过滤回
   * 「标签」页签（与点行自动切「文件」页签对称）；chip 来源清除后留在
   * 「文件」页签。
   */
  private setTagFilter(tag: string, fromTagsPanel: boolean = false): void {
    if (tag.length > 0) {
      this.tagFilterFromTagsPanel = fromTagsPanel;
      this.activeTagFilter = tag;
      return;
    }
    const returnToTagsPanel: boolean = this.tagFilterFromTagsPanel;
    this.tagFilterFromTagsPanel = false;
    this.activeTagFilter = '';
    if (returnToTagsPanel && this.sidebarTab !== 'tags') {
      this.setSidebarTab('tags');
    }
  }

  /**
   * 冷启动优化 P3：读标签快照做首帧占位。快照只在「当前仍停在同一库、同一聚合
   * 代次、面板仍为空」时回填——真实聚合一旦先返回，快照结果即被丢弃，杜绝旧数据
   * 覆盖新数据。快照沿用与真实结果相同的排序，保证视觉顺序稳定。
   */
  private loadTagSnapshot(vaultId: string): void {
    const seq: number = this.tagLoadSeq;
    FullTextSearchService.cachedTagCounts(VaultRegistry.get(), vaultId)
      .then((rows: TagCountRow[] | null): void => {
        if (rows === null || rows.length === 0) {
          return;
        }
        if (vaultId !== this.currentVaultId || seq !== this.tagLoadSeq || this.tagRows.length > 0) {
          return;
        }
        const sorted: TagCountRow[] = [];
        for (let i = 0; i < rows.length; i++) {
          sorted.push(rows[i]);
        }
        sorted.sort((a: TagCountRow, b: TagCountRow): number => {
          if (a.noteCount !== b.noteCount) {
            return a.noteCount > b.noteCount ? -1 : 1;
          }
          const byName: number = a.tag.localeCompare(b.tag, 'zh');
          if (byName !== 0) {
            return byName;
          }
          return a.tagKey < b.tagKey ? -1 : 1;
        });
        if (this.tagRows.length === 0) {
          this.tagRows = sorted;
        }
      })
      .catch((): void => {});
  }

  /**
   * v2.11 标签页签数据加载（211.3 改稿二）：tagCounts 聚合（内部与正文搜索同款
   * ensure 流程）→ noteCount 降序、tag zh 升序。聚合里查不到过滤中的标签 =
   * 已被删光 / 改写：防御性退出过滤回完整树（211.6）。失败 / 空集 = 空态文案，
   * 不阻塞文件树与搜索既有行为。标签值不进日志（硬约束 16）。
   * P1 加同库在途去重 + 等值短路，P3 在真实聚合前先打标签快照占位。
   */
  private refreshTagRows(): void {
    const vaultId: string = this.currentVaultId;
    if (vaultId.length === 0) {
      this.tagRows = [];
      this.tagRowsInFlightVaultId = '';
      return;
    }
    // 冷启动优化 P3：真实聚合（建库 / 对账）可能耗时数秒，先用上一次成功聚合的
    // 快照做首帧占位；真实结果回来后按 seq 守卫覆盖。仅当前面板为空才填，避免
    // 切库瞬间用旧库快照闪一下。快照读取本身不登记在途去重。
    if (this.tagRows.length === 0) {
      this.loadTagSnapshot(vaultId);
    }
    // 冷启动优化 P1：同库聚合在途时复用，不发起第二次 RDB 聚合查询。
    if (this.tagRowsInFlightVaultId === vaultId) {
      return;
    }
    this.tagRowsInFlightVaultId = vaultId;
    const seq: number = ++this.tagLoadSeq;
    const registry: VaultRegistry = VaultRegistry.get();
    FullTextSearchService.tagCounts(registry, vaultId)
      .then((rows: TagCountRow[]): void => {
        // 只清自己登记的标记：切库后新请求可能已把标记换成别的 vaultId。
        if (this.tagRowsInFlightVaultId === vaultId) {
          this.tagRowsInFlightVaultId = '';
        }
        if (seq !== this.tagLoadSeq || vaultId !== this.currentVaultId) {
          return; // 异步期间已切库 / 已重扫：丢弃本次结果
        }
        const sorted: TagCountRow[] = [];
        for (let i = 0; i < rows.length; i++) {
          sorted.push(rows[i]);
        }
        sorted.sort((a: TagCountRow, b: TagCountRow): number => {
          if (a.noteCount !== b.noteCount) {
            return a.noteCount > b.noteCount ? -1 : 1;
          }
          const byName: number = a.tag.localeCompare(b.tag, 'zh');
          if (byName !== 0) {
            return byName;
          }
          return a.tagKey < b.tagKey ? -1 : 1;
        });
        // 冷启动优化 P1：结果与当前展示等值（同序、同键、同计数）则不赋值，
        // 省掉一次 @State 驱动的 VaultSidebar / TagsPanelView 重渲染。
        if (!this.tagRowsEqual(sorted)) {
          this.tagRows = sorted;
        }
        if (this.activeTagFilter.length > 0) {
          const key: string = this.activeTagFilter.toLowerCase();
          let found: boolean = false;
          for (let i = 0; i < sorted.length; i++) {
            if (sorted[i].tagKey === key) {
              found = true;
              break;
            }
          }
          if (!found) {
            // 过滤中的标签被删光 / 索引暂不可用：退出过滤回完整树（211.6 防御）。
            this.setTagFilter('');
          }
        }
      })
      .catch((): void => {
        if (this.tagRowsInFlightVaultId === vaultId) {
          this.tagRowsInFlightVaultId = '';
        }
        if (seq === this.tagLoadSeq && vaultId === this.currentVaultId) {
          if (this.tagRows.length > 0) {
            this.tagRows = [];
          }
        }
      });
  }

  /**
   * 冷启动优化 P1：标签聚合结果等值比较。长度、逐项 tagKey 与 noteCount 全一致
   * 即视为等值（sorted 已按 noteCount/名称/tagKey 定序，顺序不同本身就是变化）。
   * 不比较展示名 tag：同一 tagKey 的书写形式改写属于罕见事件，下一次真实数据
   * 变化（计数 / 顺序）时自然刷新。
   */
  private tagRowsEqual(next: TagCountRow[]): boolean {
    const prev: TagCountRow[] = this.tagRows;
    if (prev.length !== next.length) {
      return false;
    }
    for (let i = 0; i < next.length; i++) {
      if (prev[i].tagKey !== next[i].tagKey || prev[i].noteCount !== next[i].noteCount) {
        return false;
      }
    }
    return true;
  }

  /**
   * 预览标签 chip 点击（v2.11 · 211.4）：按小写匹配当前库标签聚合，命中取书写
   * 形置过滤并导航到文件页签；未命中静默忽略。导航链：退专注 → 文件页签 →
   * 单屏开抽屉 → 置过滤。标签值不进日志/埋点（硬约束 16）。
   */
  private handleNoteTagClick(tag: string): void {
    const vaultId: string = this.currentVaultId;
    if (tag.length === 0 || vaultId.length === 0) {
      return;
    }
    const registry: VaultRegistry = VaultRegistry.get();
    FullTextSearchService.tagCounts(registry, vaultId)
      .then((rows: TagCountRow[]): void => {
        if (vaultId !== this.currentVaultId) {
          return; // 异步期间已切库：丢弃本次结果
        }
        const key: string = tag.toLowerCase();
        let matched: string = '';
        for (let i = 0; i < rows.length; i++) {
          if (rows[i].tagKey === key) {
            matched = rows[i].tag;
            break;
          }
        }
        if (matched.length === 0) {
          return; // 未命中当前库标签集合：静默忽略（211.4）
        }
        if (this.focused) {
          this.focused = false;
          this.focusNavigationOpen = false;
          this.moreMenuOpen = false;
          this.scheduleWorkspaceSessionSave();
        }
        this.setSidebarTab('files');
        if (this.breakpoint === Breakpoint.SM) {
          this.setDrawerOpen(true);
        }
        this.setTagFilter(matched);
      })
      .catch((): void => {});
  }

  /** 预览里点击库内普通 Markdown 链接：解析目标笔记后打开；外链/锚点不在此处理。 */
  private handleVaultLinkClick(href: string, pane: string = 'left'): void {
    const vaultId: string = this.currentVaultId;
    const sourcePath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || sourcePath.length === 0 || href.length === 0) {
      return;
    }
    const registry: VaultRegistry = VaultRegistry.get();
    const resolution: WikiLinkResolution = WikiLinkParser.resolveMarkdownLink(href, sourcePath,
      WikiLinkService.files(registry, vaultId));
    if (resolution.status === 'resolved') {
      if (pane === 'right') {
        void this.loadRightFile(resolution.path);
      } else {
        void this.loadFile(resolution.path);
      }
      return;
    }
    const fragmentAt: number = href.indexOf('#');
    const target: string = (fragmentAt > 0 ? href.substring(0, fragmentAt) : href).trim();
    if (resolution.status === 'missing' &&
      (target.endsWith('.md') || target.endsWith('.markdown'))) {
      promptAction.showToast({ message: '目标笔记不存在' });
    }
  }

  /** 编辑器有改动：防抖 500ms 后从编辑器拉全量内容渲染预览 */
  private schedulePreviewUpdate(): void {
    if (this.previewTimer !== -1) {
      clearTimeout(this.previewTimer);
    }
    this.previewTimer = setTimeout((): void => {
      this.previewTimer = -1;
      void this.updatePreviewFromEditor();
    }, 500);
  }

  /**
   * 从编辑器拉当前内容 → 推给预览。编辑器未就绪时退回左栏会话基线
   * （已加载内容的镜像），保证预览永远有东西可渲染而不是空白。
   */
  private async updatePreviewFromEditor(force: boolean = false): Promise<void> {
    if (!this.editorBridge.ready) {
      this.pushPreview(this.leftSession !== null ? this.leftSession.baseline : '', force);
      return;
    }
    let text: string = '';
    try {
      text = await this.editorBridge.getContent();
    } catch (_error) {
      hilog.warn(DOMAIN, TAG, '预览拉取编辑器内容失败');
      return;
    }
    this.pushPreview(text, force);
  }

  /**
   * 读库内图片 → data URI，供 PreviewWebView 和简单模式编辑器的 readAsset 桥使用。
   * 返回空串 = 图片不存在 / 不支持，Web 侧显示图片占位。
   */
  private readVaultAsset(relPath: string): string {
    return this.readVaultAssetFor(this.currentVaultId, relPath);
  }

  private readVaultAssetFor(vaultId: string, relPath: string): string {
    if (vaultId.length === 0 || vaultId !== this.currentVaultId || relPath.length === 0) {
      return '';
    }
    try {
      return NoteService.readAssetDataUri(VaultRegistry.get(), vaultId, relPath);
    } catch (error) {
      return '';
    }
  }

  /** Select one Gallery image, copy it into the current vault, and insert its relative Markdown path. */
  private async pickImageForCurrentNote(pane: string = 'left',
    replaceSelectedImage: boolean = false, context: PanelImageReplaceContext | null = null): Promise<void> {
    const isRight: boolean = pane === 'right';
    const notePath: string = isRight ? this.rightFilePath : this.currentFilePath;
    const editorBridge: EditorBridge = isRight ? this.rightEditorBridge : this.editorBridge;
    const previewBridge: PreviewBridge = isRight ? this.rightPreviewBridge : this.previewBridge;
    const imageAnchor: PreviewBlockAnchor | null = replaceSelectedImage && context !== null ? context.anchor : null;
    const imageRaw: string = replaceSelectedImage && context !== null ? context.raw : '';
    const imageParts: MarkdownImageParts | null = replaceSelectedImage && context !== null ? context.parts : null;
    const requestId: number = isRight ? this.rightOpenRequestId : this.leftOpenRequestId;
    const documentRevision: number = editorBridge.currentDocumentRevision;
    // v2.49 49.2：浮条链路用 context.validateStillCurrent 做锚点有效性门控（不依赖面板开态）；
    // 块面板链路（无该回调）保持原 isCurrentBlockSourceTarget + blockPanelAnchor 比对口径。
    const hasToolbarGate: boolean = context !== null && context.validateStillCurrent !== undefined;
    const imageStillCurrent = (): boolean => {
      if (hasToolbarGate && context !== null && context.validateStillCurrent !== undefined) {
        return context.validateStillCurrent();
      }
      return this.isCurrentBlockSourceTarget(pane, this.blockPanelSourceVaultId, notePath,
          requestId, documentRevision) &&
        (imageAnchor !== null && isSameBlockPanelTarget(this.blockPanelAnchor, imageAnchor));
    };
    if (this.imagePickerBusy || this.rightImagePickerBusy || this.cameraPickerBusy) {
      return;
    }
    if (replaceSelectedImage && (imageAnchor === null || imageParts === null || imageRaw.length === 0 ||
      imageAnchor.tapType !== 'image' ||
      (hasToolbarGate
        ? !(context !== null && context.validateStillCurrent !== undefined && context.validateStillCurrent())
        : (pane !== this.blockPanelPane ||
          !this.isCurrentBlockSourceTarget(pane, this.blockPanelSourceVaultId, notePath,
            requestId, documentRevision))))) {
      promptAction.showToast({ message: '图片已变化，请重新点按图片' });
      return;
    }
    if (this.currentVaultId.length === 0 || notePath.length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    if (this.experienceMode === 'simple' ? !previewBridge.ready : !editorBridge.ready) {
      promptAction.showToast({ message: '编辑器尚未就绪，请稍后重试' });
      return;
    }

    if (isRight) {
      this.rightImagePickerBusy = true;
    } else {
      this.imagePickerBusy = true;
    }
    const vaultId: string = this.currentVaultId;
    const registry: VaultRegistry = VaultRegistry.get();
    try {
      const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      options.isPhotoTakingSupported = false;
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(options);
      const uri: string = NoteImageService.selectedUri(result.photoUris);
      if (uri.length === 0) {
        return;
      }
      const currentPath: string = isRight ? this.rightFilePath : this.currentFilePath;
      if (vaultId !== this.currentVaultId || notePath !== currentPath) {
        promptAction.showToast({ message: '当前笔记已变化，未导入图片' });
        return;
      }
      if (replaceSelectedImage && (imageAnchor === null || !imageStillCurrent())) {
        promptAction.showToast({ message: '图片已变化，未替换' });
        return;
      }

      const imported = await NoteImageService.importPickedImage(registry, registry.abilityContext(),
        vaultId, notePath, uri);
      const currentPathAfterImport: string = isRight ? this.rightFilePath : this.currentFilePath;
      if (vaultId !== this.currentVaultId || notePath !== currentPathAfterImport) {
        NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
        promptAction.showToast({ message: '笔记已切换，图片未插入' });
        return;
      }
      if (replaceSelectedImage && (imageAnchor === null || !imageStillCurrent())) {
        NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
        promptAction.showToast({ message: '图片已变化，未替换' });
        return;
      }
      if (replaceSelectedImage) {
        const importedParts: MarkdownImageParts | null =
          MarkdownInlineParser.parseImage(imported.markdownReference);
        if (imageParts === null || importedParts === null) {
          NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
          promptAction.showToast({ message: '新图片引用无效，未替换原图片' });
          return;
        }
        let replacement: string = MarkdownInlineParser.replaceImageAlt(
          imported.markdownReference, importedParts, imageParts.alt);
        let replacementParts: MarkdownImageParts | null = MarkdownInlineParser.parseImage(replacement);
        if (replacementParts !== null && imageParts.width.length > 0) {
          const withWidth: string | null = MarkdownInlineParser.replaceImageWidth(
            replacement, replacementParts, imageParts.width);
          if (withWidth === null) {
            NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
            promptAction.showToast({ message: '原图片宽度写法不支持，未替换图片' });
            return;
          }
          replacement = withWidth;
        }
        // v2.50 50.1：引用改写前先对旧图做全库引用计数（必须在 replaceInlineSource 之前——
        // 自动保存防抖未落盘，改写后读盘仍可能见到旧引用而误判）。远程 / data / blob 图跳过。
        const oldDestination: string = imageParts.destination;
        const oldIsRemote: boolean = NoteShareService.isRemoteImage(oldDestination);
        let oldVaultPath: string = '';
        let canCleanupOld: boolean = false;
        // 替换前的全库引用计数（替换后 scheduleSave 防抖未落盘，不能再二次读盘计数）。
        let oldReferenceCount: number = 0;
        if (!oldIsRemote) {
          oldVaultPath = ImageReferenceScan.resolveReference(
            parentDirectoryOf(notePath), oldDestination);
          if (oldVaultPath.length > 0) {
            try {
              // 当前这一处替换后即零引用，判据与 v2.49 删除链路 canDeleteFile = count <= 1 一致。
              oldReferenceCount = TrashService.countImageReferences(registry, vaultId, oldVaultPath);
              canCleanupOld = oldReferenceCount <= 1;
            } catch {
              // 计数异常按不可清理处理：宁可留下孤儿文件，也不带撤销兜底地误删。
              canCleanupOld = false;
            }
          }
        }
        const revisionBeforeReplace: number = editorBridge.currentDocumentRevision;
        const applied: boolean = context !== null
          ? await context.replaceInlineSource(imageRaw, replacement, '替换图片失败，请重试') : false;
        if (!applied) {
          NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
          return;
        }
        if (context !== null) {
          context.onImageReplaced(replacement);
        }
        // v2.50 50.1：替换成功后自动清理零引用旧图（入回收站 + 5 秒撤销条）；多引用保留并提示。
        if (!oldIsRemote && oldVaultPath.length > 0) {
          if (canCleanupOld) {
            let trashRel: string = '';
            try {
              trashRel = await TrashService.moveBinaryToTrash(registry, vaultId, oldVaultPath);
            } catch (error) {
              // 先文本后文件的失败隔离：引用已替换，不回滚文本（与 v2.49 删除链路同口径）。
              this.toastRegistryError('旧附件移入回收站失败（图片已替换）', error);
            }
            if (trashRel.length > 0) {
              this.refreshFileTree();
              this.trashSeq++;
              const oldName: string =
                oldVaultPath.substring(oldVaultPath.lastIndexOf('/') + 1);
              const snap: UndoSnap = {
                vaultId: vaultId,
                relPath: trashRel,
                wasCurrent: false,
                wasRight: false,
                isBinary: true,
                imageReplace: true,
                imageRaw: imageRaw,
                imageReplacementRaw: replacement,
                imageNewAssetPath: imported.assetPath,
                imageNotePath: notePath,
                imagePane: pane,
                imageRequestId: requestId,
                imageRevision: revisionBeforeReplace
              };
              this.showUndo('已移入回收站：「' + oldName + '」', snap);
            }
          } else if (oldReferenceCount > 1) {
            promptAction.showToast({
              message: '该图片还被 ' + oldReferenceCount + ' 处引用，已保留附件文件'
            });
          }
        }
        // v2.15 15.4：替换成功，附件入文搜图索引（静默失败，不阻塞主链路）。
        VisionIndexSync.indexImageSilently(registry, vaultId, imported.assetPath);
        return;
      }
      if (this.experienceMode === 'simple') {
        previewBridge.insertText(imported.markdownReference);
      } else {
        editorBridge.insertText(imported.markdownReference);
      }
      // v2.15 15.4：插入成功，附件入文搜图索引（静默失败，不阻塞主链路）。
      VisionIndexSync.indexImageSilently(registry, vaultId, imported.assetPath);
    } catch (error) {
      this.showFailureFeedback('note', 'create', 'unknown', 'status_unknown', 'check_status',
        '图片导入或引用插入未完成；请重新打开笔记并检查附件后，再决定是否重试。');
    } finally {
      if (isRight) {
        this.rightImagePickerBusy = false;
      } else {
        this.imagePickerBusy = false;
      }
    }
  }

  /**
   * v2.14 14.2：Web 编辑/预览粘贴命中剪贴板图片（Route A，api_notes AS2）——
   * base64 字节解码后按 v1.3 图片管线落库并插入 Markdown 引用。
   * dataB64 空串 = Web 侧读取失败（toast 指向相册入口）。
   * 图片内容 / 文件名不进任何日志（硬约束 16）。
   */
  private async handlePastedImage(pane: string, mime: string, fileName: string,
    dataB64: string): Promise<void> {
    const isRight: boolean = pane === 'right';
    const notePath: string = isRight ? this.rightFilePath : this.currentFilePath;
    const editorBridge: EditorBridge = isRight ? this.rightEditorBridge : this.editorBridge;
    const previewBridge: PreviewBridge = isRight ? this.rightPreviewBridge : this.previewBridge;
    if (this.currentVaultId.length === 0 || notePath.length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    if (this.experienceMode === 'simple' ? !previewBridge.ready : !editorBridge.ready) {
      promptAction.showToast({ message: '编辑器尚未就绪，请稍后重试' });
      return;
    }
    if (this.isImagePickerBusy(pane)) {
      return;
    }
    if (dataB64.length === 0) {
      promptAction.showToast({ message: '粘贴图片失败，可改用「插入图片」从相册插入' });
      return;
    }
    const extension: string = NoteImageService.extensionForPastedImage(mime, fileName);
    if (extension.length === 0) {
      promptAction.showToast({ message: '暂不支持此图片格式' });
      return;
    }
    let bytes: Uint8Array = new Uint8Array(0);
    try {
      const helper: util.Base64Helper = new util.Base64Helper();
      bytes = helper.decodeSync(dataB64);
    } catch (error) {
      promptAction.showToast({ message: '粘贴图片失败，可改用「插入图片」从相册插入' });
      return;
    }
    if (bytes.length === 0) {
      promptAction.showToast({ message: '粘贴图片失败，可改用「插入图片」从相册插入' });
      return;
    }
    if (isRight) {
      this.rightImagePickerBusy = true;
    } else {
      this.imagePickerBusy = true;
    }
    const vaultId: string = this.currentVaultId;
    const registry: VaultRegistry = VaultRegistry.get();
    try {
      const imported = await NoteImageService.importInMemoryImage(registry, vaultId, notePath,
        bytes, extension, fileName);
      const currentPathAfterImport: string = isRight ? this.rightFilePath : this.currentFilePath;
      if (vaultId !== this.currentVaultId || notePath !== currentPathAfterImport) {
        NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
        promptAction.showToast({ message: '笔记已切换，图片未插入' });
        return;
      }
      if (this.experienceMode === 'simple') {
        previewBridge.insertText(imported.markdownReference);
      } else {
        editorBridge.insertText(imported.markdownReference);
      }
      // v2.15 15.4：插入成功，附件入文搜图索引（静默失败，不阻塞主链路）。
      VisionIndexSync.indexImageSilently(registry, vaultId, imported.assetPath);
    } catch (error) {
      this.showFailureFeedback('note', 'create', 'unknown', 'status_unknown', 'check_status',
        '粘贴图片未插入；正文未变化，可重试或改用「插入图片」。');
    } finally {
      if (isRight) {
        this.rightImagePickerBusy = false;
      } else {
        this.imagePickerBusy = false;
      }
    }
  }

  /**
   * v2.14 14.6：cameraPicker 系统相机拍照直落当前笔记附件目录（免相机权限、零新增权限）。
   * 取消（resultCode = -1）正文零改动；saveUri 用沙箱临时文件 + fileUri.getUriFromPath
   * （官方样例形态），拍完字节走 importInMemoryImage 落库，临时文件 finally 清理。
   */
  private async takePhotoForCurrentNote(pane: string): Promise<void> {
    const isRight: boolean = pane === 'right';
    const notePath: string = isRight ? this.rightFilePath : this.currentFilePath;
    const editorBridge: EditorBridge = isRight ? this.rightEditorBridge : this.editorBridge;
    const previewBridge: PreviewBridge = isRight ? this.rightPreviewBridge : this.previewBridge;
    if (this.cameraPickerBusy || this.imagePickerBusy || this.rightImagePickerBusy) {
      return;
    }
    if (this.currentVaultId.length === 0 || notePath.length === 0) {
      promptAction.showToast({ message: '请先打开一篇笔记' });
      return;
    }
    if (this.experienceMode === 'simple' ? !previewBridge.ready : !editorBridge.ready) {
      promptAction.showToast({ message: '编辑器尚未就绪，请稍后重试' });
      return;
    }
    this.cameraPickerBusy = true;
    const vaultId: string = this.currentVaultId;
    const registry: VaultRegistry = VaultRegistry.get();
    const tempPath: string = registry.abilityContext().cacheDir +
      '/camera-picker-' + Date.now() + '.jpg';
    hilog.info(DOMAIN, TAG, '拍照插入开始 pane=%{public}s', pane);
    try {
      // saveUri 前置：预建已存在的可写空文件（官方要求文件存在，否则保存失败）。
      const tempFile: fileIo.File = fileIo.openSync(tempPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      fileIo.closeSync(tempFile);
      // PickerProfile 必须用带类型标注的对象字面量构造（官方开发指南形态）：
      // 真机上 new PickerProfile() 返回的实例属性只读，逐项赋值抛
      // 「Cannot assign to read only property」（XT2 实测，见 api_notes AS3）。
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_UNSPECIFIED,
        saveUri: fileUri.getUriFromPath(tempPath)
      };
      const result: cameraPicker.PickerResult = await cameraPicker.pick(registry.abilityContext(),
        [cameraPicker.PickerMediaType.PHOTO], profile);
      if (result.resultCode !== 0) {
        hilog.warn(DOMAIN, TAG, 'cameraPicker 非零返回 resultCode=%{public}d', result.resultCode);
        return;
      }
      const stat: fileIo.Stat = fileIo.statSync(tempPath);
      if (!stat.isFile() || stat.size <= 0) {
        hilog.warn(DOMAIN, TAG, 'cameraPicker 临时文件为空 isFile=%{public}s size=%{public}d',
          stat.isFile() ? 'true' : 'false', stat.size);
        // v2.20 20.3：拍照专用失败反馈，直显原因、不套 v1.34 通用模板。
        this.recordBackgroundFailure('note', 'create', 'unknown', 'status_unknown', 'check_status');
        promptAction.showToast({
          message: '拍照未完成：相机没有写入照片文件，请重试',
          duration: 3000
        });
        return;
      }
      const currentPath: string = isRight ? this.rightFilePath : this.currentFilePath;
      if (vaultId !== this.currentVaultId || notePath !== currentPath) {
        promptAction.showToast({ message: '当前笔记已变化，未导入照片' });
        return;
      }
      const file: fileIo.File = fileIo.openSync(tempPath, fileIo.OpenMode.READ_ONLY);
      try {
        // v2.20 20.2：readSync 要求 ArrayBuffer（传 Uint8Array 真机 EINVAL 13900020）；
        // 用返回值截取实际读取长度，短读不静默产出截断字节。
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        const read: number = fileIo.readSync(file.fd, buffer);
        const bytes: Uint8Array = new Uint8Array(buffer, 0, read);
        const imported = await NoteImageService.importInMemoryImage(registry, vaultId, notePath,
          bytes, 'jpg', '');
        const currentPathAfterImport: string = isRight ? this.rightFilePath : this.currentFilePath;
        if (vaultId !== this.currentVaultId || notePath !== currentPathAfterImport) {
          NoteImageService.removeImportedImage(registry, vaultId, imported.assetPath);
          promptAction.showToast({ message: '笔记已切换，图片未插入' });
          return;
        }
        if (this.experienceMode === 'simple') {
          previewBridge.insertText(imported.markdownReference);
        } else {
          editorBridge.insertText(imported.markdownReference);
        }
        // v2.15 15.4：插入成功，附件入文搜图索引（静默失败，不阻塞主链路）。
        VisionIndexSync.indexImageSilently(registry, vaultId, imported.assetPath);
      } finally {
        fileIo.closeSync(file);
      }
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '拍照插入失败 code=%{public}d message=%{public}s',
        err.code ?? -1, err.message ?? '');
      // v2.20 20.3：诊断记录保留（v1.34 最近错误不回退）；toast 直显真实原因 + code，
      // 展示 3s——沿 v1.36/V-01「失败文案携带底层错误」先例。
      this.recordBackgroundFailure('note', 'create', 'unknown', 'status_unknown', 'check_status',
        err.code, err.message);
      const detail: string = err.message && err.message.length > 0 ? err.message : '未知错误';
      promptAction.showToast({
        message: '拍照未完成：' + detail + '（code ' + (err.code ?? -1) + '）',
        duration: 3000
      });
    } finally {
      this.cameraPickerBusy = false;
      try {
        if (fileIo.accessSync(tempPath)) {
          fileIo.unlinkSync(tempPath);
        }
      } catch (error) {
        // 临时文件清理失败可忽略（cacheDir 由系统回收）。
      }
    }
  }

  /** v2.15 15.2：查看器「提取文字」—— 识别 → 结果回推（正文零改动；失败通用文案）。 */
  private async handleImageOcrRequest(pane: string, requestId: number, relPath: string): Promise<void> {
    // 门控 / 路径解析 / 识别 / 回推流程外移 model/ImageOcrFlow，此处只解析 pane 上下文。
    await handleImageOcrRequestFlow(VaultRegistry.get(), this.previewBridgeForPane(pane),
      requestId, this.currentVaultId, this.paneFilePath(pane), relPath);
  }

  /** v2.15 15.3：查看器「增强清晰度」—— 增强预览回推（原文件不动；确认保存为第二阶段）。 */
  private async handleImageSuperResRequest(pane: string, requestId: number,
    relPath: string): Promise<void> {
    const bridge: PreviewBridge = this.previewBridgeForPane(pane);
    const vaultId: string = this.currentVaultId;
    const notePath: string = this.paneFilePath(pane);
    if (vaultId.length === 0 || notePath.length === 0) {
      bridge.deliverImageSuperResResult(requestId, false, '', BridgeCodec.encode('当前笔记不可用'));
      return;
    }
    const absPath: string | null = vaultAbsolutePathFor(VaultRegistry.get(), vaultId, relPath);
    if (absPath === null || absPath.length === 0) {
      bridge.deliverImageSuperResResult(requestId, false, '', BridgeCodec.encode('图片不可用，无法增强'));
      return;
    }
    try {
      const preferPng: boolean = imageFileExtension(relPath) === 'png';
      const preview: SuperResPreview = await CoreVisionService.enhanceImage(absPath, preferPng);
      this.imageToolContexts.set(requestId,
        new ImageToolRequestContext(pane, vaultId, notePath, relPath, preview.pixelMapId));
      bridge.deliverImageSuperResResult(requestId, true, preview.dataUri, '');
    } catch (error) {
      // 本地门槛拒绝（如边长 ≥ 2048px，VisionInputError）给确定性原因；
      // 系统超时 / 引擎失败仍提示可重试。原图与引用零变化（增强结果未落盘）。
      let message: string = '增强失败，原图未变化，可重试';
      if (error instanceof VisionInputError) {
        message = CoreVisionLogic.superResFailureMessage(error as Object);
      }
      bridge.deliverImageSuperResResult(requestId, false, '', BridgeCodec.encode(message));
    }
  }

  /**
   * v2.15 15.3：确认保存增强结果 —— 引用扫描在写附件**之前**（无引用直接失败，
   * 零半状态）→ v1.3 管线落库 → saveNoteIfUnchanged 更新引用（AtomicFile + STALE 守卫）
   * → 入文搜图索引 → 刷新工作区。任何一步失败清理刚写的附件，原图与引用保持零变化。
   */
  private async handleEnhancedImageConfirm(requestId: number): Promise<void> {
    const context: ImageToolRequestContext | undefined = this.imageToolContexts.get(requestId);
    if (context === undefined) {
      // 未知请求（上下文已被取消 / 清理），无配对面可回。
      return;
    }
    this.imageToolContexts.delete(requestId);
    const bridge: PreviewBridge = this.previewBridgeForPane(context.pane);
    const registry: VaultRegistry = VaultRegistry.get();
    if (context.vaultId !== this.currentVaultId ||
      context.notePath !== this.paneFilePath(context.pane)) {
      void CoreVisionService.discardEnhancedPixelMap(context.pixelMapId);
      bridge.deliverEnhancedImageSaved(requestId, false,
        BridgeCodec.encode('当前笔记已变化，未保存增强图'));
      return;
    }
    if (WorkspaceEditGuard.isUnsaved(context.vaultId, context.notePath)) {
      // 未保存编辑在后续自动保存时会覆盖引用更新，先拒绝（用户保存后可重试）。
      void CoreVisionService.discardEnhancedPixelMap(context.pixelMapId);
      bridge.deliverEnhancedImageSaved(requestId, false,
        BridgeCodec.encode('当前笔记有未保存的修改，请先保存后再保存增强图'));
      return;
    }
    let importedAssetPath: string = '';
    try {
      const expected: string | null = NoteService.tryReadNote(registry, context.vaultId, context.notePath);
      if (expected === null) {
        void CoreVisionService.discardEnhancedPixelMap(context.pixelMapId);
        bridge.deliverEnhancedImageSaved(requestId, false,
          BridgeCodec.encode('当前笔记读取失败，未保存增强图'));
        return;
      }
      const noteDir: string = parentDirectoryOf(context.notePath);
      if (!ImageReferenceScan.isReferenced(expected, noteDir, context.imageRelPath)) {
        // 引用扫描先行：磁盘上已无该图引用，写附件只会制造孤儿 → 直接失败，不落任何文件。
        void CoreVisionService.discardEnhancedPixelMap(context.pixelMapId);
        bridge.deliverEnhancedImageSaved(requestId, false,
          BridgeCodec.encode('图片引用已变化，未保存增强图'));
        return;
      }
      const preferPng: boolean = imageFileExtension(context.imageRelPath) === 'png';
      const bytes: Uint8Array =
        await CoreVisionService.takeEnhancedBytes(context.pixelMapId, preferPng);
      if (bytes.length === 0) {
        bridge.deliverEnhancedImageSaved(requestId, false,
          BridgeCodec.encode('增强结果已失效，请重新增强'));
        return;
      }
      const imported = await NoteImageService.importEnhancedImage(registry, context.vaultId,
        context.notePath, bytes, preferPng ? 'png' : 'jpg');
      importedAssetPath = imported.assetPath;
      const newContent: string = ImageReferenceScan.updateReferences(expected, noteDir,
        context.imageRelPath, imported.assetPath);
      await NoteService.saveNoteIfUnchanged(registry, context.vaultId, context.notePath,
        expected, newContent);
      VisionIndexSync.indexImageSilently(registry, context.vaultId, imported.assetPath);
      await this.refreshWorkspaceAfterXiaoyi();
      bridge.deliverEnhancedImageSaved(requestId, true, BridgeCodec.encode('已保存增强图并更新引用'));
    } catch (error) {
      if (importedAssetPath.length > 0) {
        // 保存引用失败：清掉刚写的附件半成品，原图与原引用保持零变化。
        NoteImageService.removeImportedImage(registry, context.vaultId, importedAssetPath);
      }
      this.recordBackgroundFailure('note', 'save', 'unknown', 'not_completed', 'retry');
      bridge.deliverEnhancedImageSaved(requestId, false,
        BridgeCodec.encode('保存增强图失败，原图与引用未变化，可重试'));
    }
  }

  /** v2.15 15.3：取消保存增强结果 —— 释放暂存 PixelMap，原图与引用零变化。 */
  private handleEnhancedImageCancel(requestId: number): void {
    const context: ImageToolRequestContext | undefined = this.imageToolContexts.get(requestId);
    if (context === undefined) {
      return;
    }
    this.imageToolContexts.delete(requestId);
    void CoreVisionService.discardEnhancedPixelMap(context.pixelMapId);
  }

  /**
   * v2.15 15.2：OCR「插入笔记」—— 走既有 insertText 链路（简单模式预览、专业模式编辑器），
   * 保证插入的文本与编辑 / 保存来自同一编辑状态。
   */
  private insertOcrTextIntoPane(pane: string, text: string): void {
    if (text.length === 0) {
      return;
    }
    const vaultId: string = this.currentVaultId;
    const notePath: string = this.paneFilePath(pane);
    if (vaultId.length === 0 || notePath.length === 0) {
      promptAction.showToast({ message: '当前笔记不可用，未插入' });
      return;
    }
    const editorBridge: EditorBridge = this.editorBridgeForPane(pane);
    const previewBridge: PreviewBridge = this.previewBridgeForPane(pane);
    if (this.experienceMode === 'simple' ? !previewBridge.ready : !editorBridge.ready) {
      promptAction.showToast({ message: '编辑器尚未就绪，请稍后重试' });
      return;
    }
    const insertion: string = '\n' + text + '\n';
    if (this.experienceMode === 'simple') {
      previewBridge.insertText(insertion);
    } else {
      editorBridge.insertText(insertion);
    }
  }

  /**
   * v2.15 15.4：文搜图检索当前库。去重 / 限量 / 引用笔记补全的整理流程已外移
   * model/VaultImageSearchFlow.ets（重构分析 6.5 延伸），此处只注入当前库 id。
   * 失败抛错，由快切面板降级提示。
   */
  private async searchVaultImages(query: string): Promise<VisionImageHit[]> {
    return searchVaultImagesInVault(VaultRegistry.get(), this.currentVaultId, query);
  }

  /** 状态栏右侧读数：形态 · vp · FS:N（有折痕时追加 · C:x,y，px 在此换算成 vp） */
  private statusRightText(): string {
    let s: string = formLabelOf(this.breakpoint, this.windowWidthVp, this.windowHeightVp) +
      ' · ' + Math.round(this.windowWidthVp) + '×' + Math.round(this.windowHeightVp) + 'vp' +
      ' · FS:' + this.foldStatus;
    if (this.creasePx !== '-') {
      s += ' · C:' + this.creaseVpText();
    }
    return s;
  }

  /** 折痕 px 串 → vp 串（页面侧换算，UI 上下文里 px2vp 才可靠） */
  private creaseVpText(): string {
    const parts: string[] = this.creasePx.split(',');
    let out: string = '';
    for (let i = 0; i < parts.length; i++) {
      const px: number = parseInt(parts[i], 10);
      out += (i === 0 ? '' : ',') + (isNaN(px) ? '?' : Math.round(px2vp(px)).toString());
    }
    return out;
  }

  /** 顶栏汉堡只控制当前工作区导航。 */
  private onHamburger(): void {
    if (this.topView === 'agent') {
      this.agentHamburgerSeq++;
      return;
    }
    // 专注下点汉堡只推入/收回文件列表，保持专注单栏（v1.8 语义修正：
    // 退出专注恢复进入前布局只走右上角专注入口，汉堡不再顺带退出专注）。
    if (this.focused) {
      this.focusNavigationOpen = !this.focusNavigationOpen;
      return;
    }
    if (this.breakpoint === Breakpoint.SM) {
      this.setDrawerOpen(!this.drawerOpen);
    } else {
      if (this.breakpoint === Breakpoint.MD && this.sidebarCollapsed && this.activePane === 'right') {
        this.setActivePane('left');
      }
      this.setSidebarCollapsed(!this.sidebarCollapsed);
    }
  }

  // ===== 库操作（对话框确认后执行；失败 toast + 日志，注册表不落半状态） =====

  private doSwitchVault(id: string): void {
    void this.switchVault(id);
  }

  /** 单屏文件导航切库后留在文件列表；宽屏沿用原导航收起处理。 */
  private switchVaultFromNavigation(id: string): void {
    if (!this.isSingleScreenLayout()) {
      this.closeNoteNavigation();
    }
    this.doSwitchVault(id);
  }

  private async switchVault(id: string): Promise<void> {
    const previousVaultId: string = this.currentVaultId;
    const previousFilePath: string = this.currentFilePath;
    const previousRightFilePath: string = this.rightFilePath;
    const previousRightEmpty: boolean = this.rightPaneIntentionallyEmpty;
    const previousSmMode: string = this.smMode;
    const previousRightEditing: boolean = this.rightEditing;
    const previousActivePane: string = this.activePane;
    const previousReferenceVisible: boolean = this.referenceVisible;
    const previousFocused: boolean = this.focused;
    const previousSidebarTab: string = this.sidebarTab;
    const previousSidebarCollapsed: boolean = this.sidebarCollapsed;
    const previousDrawerOpen: boolean = this.drawerOpen;
    const previousLeftEditorScrollTop: number = this.leftEditorScrollTop;
    const previousLeftPreviewScrollTop: number = this.leftPreviewScrollTop;
    const previousRightEditorScrollTop: number = this.rightEditorScrollTop;
    const previousRightPreviewScrollTop: number = this.rightPreviewScrollTop;
    const sessionSavingWasEnabled: boolean = this.workspaceSessionSavingEnabled;
    if (this.vaultSwitchInProgress || id === previousVaultId) {
      return;
    }
    this.vaultSwitchInProgress = true;
    try {
      await this.refreshSharedEditability();
      const editorMounted: boolean = this.topView === 'note';
      if (editorMounted && !await this.flushWorkspaceSaves()) {
        return;
      }
      // v2.82 82.3：切库离开旧库，两栏空一键笔记一并清理（仍用旧库 id 解析路径）。
      await this.discardQuickNoteIfBlank(previousVaultId, previousFilePath);
      await this.discardQuickNoteIfBlank(previousVaultId, previousRightFilePath);
      this.ensureWorkspaceSessionStore();
      // v1.47 47.4：切库前先取目标库自己的工作区会话，切过去后按它恢复。
      const targetSession: WorkspaceSession | null =
        (this.workspaceSessionStore as WorkspaceSessionStore).loadFor(id);
      this.leftOpenRequestId++;
      this.rightOpenRequestId++;
      this.stopWorkspaceSessionSaving();
      VaultRegistry.get().setCurrent(id);
      this.refreshFromRegistry();
      this.currentFilePath = '';
      this.rightFilePath = '';
      this.rightPaneIntentionallyEmpty = false;
      this.quickSwitchOpen = false;
      this.quickSwitchFiles = [];
      this.noteNavStack = [];
      this.recentOpenPaths = [];
      // v2.11：标签过滤是库内状态，切库即清（211.6），目标库不继承旧库的过滤。
      this.activeTagFilter = '';
      this.tagFilterFromTagsPanel = false;
      this.smMode = 'edit';
      if (targetSession === null) {
        if (!await this.readAndPush('') || !await this.readRightAndPush('')) {
          throw new Error('工作区清理未完成');
        }
      } else {
        // 目标库有上次的工作区：恢复左右栏笔记、单屏编辑/预览、激活栏等状态。
        this.workspaceSessionRestoring = true;
        try {
          await this.applyWorkspaceSession(targetSession);
        } finally {
          this.workspaceSessionRestoring = false;
        }
      }
      this.workspaceSessionSavingEnabled = true;
      this.flushWorkspaceSessionSave(true);
      // 统计按当前库显示，切库后空闲重算（旧库的过期结果按 vaultId 丢弃）。
      this.scheduleIdleStatsRefresh();
      // v2.13 验收反馈：切库后重查双链存在性（新库可能一条链接都没有）。
      this.scheduleWikiLinkPresenceRefresh();
    } catch (error) {
      const registry: VaultRegistry = VaultRegistry.get();
      let registryCurrentId: string = registry.currentId();
      if (registryCurrentId === id && previousVaultId.length > 0) {
        try {
          registry.setCurrent(previousVaultId);
          this.refreshFromRegistry();
          if (this.currentVaultId !== previousVaultId) {
            throw new Error('原知识库恢复失败');
          }
          this.currentFilePath = previousFilePath;
          this.rightFilePath = previousRightFilePath;
          this.rightPaneIntentionallyEmpty = previousRightEmpty;
          this.smMode = previousSmMode;
          this.rightEditing = previousRightEditing;
          this.activePane = previousActivePane;
          this.referenceVisible = previousReferenceVisible;
          this.focused = previousFocused;
          this.sidebarTab = previousSidebarTab;
          this.setSidebarCollapsed(previousSidebarCollapsed);
          this.setDrawerOpen(previousDrawerOpen);
          this.leftEditorScrollTop = previousLeftEditorScrollTop;
          this.leftPreviewScrollTop = previousLeftPreviewScrollTop;
          this.rightEditorScrollTop = previousRightEditorScrollTop;
          this.rightPreviewScrollTop = previousRightPreviewScrollTop;
          const leftRequestId: number = ++this.leftOpenRequestId;
          const rightRequestId: number = ++this.rightOpenRequestId;
          this.workspaceSessionRestoring = true;
          let leftRestored: boolean = false;
          let rightRestored: boolean = false;
          try {
            leftRestored = await this.readAndPush(previousFilePath, false,
              leftRequestId, previousVaultId, rightRequestId);
            rightRestored = await this.readRightAndPush(previousRightFilePath,
              rightRequestId, previousVaultId);
          } finally {
            this.workspaceSessionRestoring = false;
          }
          this.restoreWorkspaceScrollPositions();
          if (!leftRestored || !rightRestored) {
            throw new Error('原工作区恢复失败');
          }
          this.workspaceSessionSavingEnabled = sessionSavingWasEnabled;
          if (sessionSavingWasEnabled) {
            this.scheduleWorkspaceSessionSave();
          }
          this.showFailureFeedback('vault', 'switch', 'unknown', 'not_completed', 'retry',
            '切换知识库未完成；已恢复原知识库和已保存笔记。请检查目标知识库后再重试。');
          return;
        } catch (restoreError) {
          this.refreshFromRegistry();
          this.currentFilePath = '';
          this.rightFilePath = '';
          this.rightPaneIntentionallyEmpty = false;
          this.leftSession = null;
          this.rightSession = null;
          this.editorDirty = false;
          this.rightEditorDirty = false;
          this.workspaceSessionSavingEnabled = false;
          this.showFailureFeedback('vault', 'switch', 'unknown', 'status_unknown', 'check_status',
            '切换知识库未完成；已保存笔记未覆盖，但工作区恢复未完成。请检查当前知识库，并从文件树重新打开笔记。');
          return;
        }
      }
      if (sessionSavingWasEnabled && registryCurrentId === previousVaultId &&
        this.currentVaultId === previousVaultId) {
        this.workspaceSessionSavingEnabled = true;
        this.scheduleWorkspaceSessionSave();
      }
      this.toastRegistryError('切换库失败', error, 'vault', 'switch');
    } finally {
      this.vaultSwitchInProgress = false;
      void this.refreshSharedEditability();
    }
  }

  private doCreateVault(name: string, storage: CloudStorageChoice = CLOUD_STORAGE_LOCAL): void {
    try {
      const reg: VaultRegistry = VaultRegistry.get();
      // v2.38：存储位置分流。云库走 createCloudVault（内部再做开关门控，关闭态直接抛错）。
      const entry: VaultEntry = storage === CLOUD_STORAGE_CLOUD
        ? reg.createCloudVault(name)
        : reg.createLocal(name);
      if (storage === CLOUD_STORAGE_CLOUD) {
        // 云库清单即时刷新，入口卡/云同步页计数保持一致。
        this.refreshCloudVaultRows();
      }
      // 原型行为：新建后自动切到新库（doCreate → switchVault）
      void this.switchVault(entry.id);
    } catch (error) {
      this.toastRegistryError('新建库失败', error, 'vault', 'create');
    }
  }

  private doRenameVault(id: string, name: string): void {
    try {
      const reg: VaultRegistry = VaultRegistry.get();
      const before: VaultEntry | undefined = this.vaults.find((v: VaultEntry): boolean => v.id === id);
      const renamed: VaultEntry = reg.rename(id, name);
      // Git 库令牌按 alias `vault:<id>:token` 存（Asset Store Kit）——改名 = 换 id，迁移到新 alias
      if (before !== undefined && before.type === 'git') {
        try {
          GitCredentialStore.migrateToken(id, renamed.id);
        } catch (_error) {
          hilog.warn(DOMAIN, TAG, '令牌迁移失败');
          promptAction.showToast({ message: '改名成功，但令牌迁移失败，下次同步需重新填写' });
        }
      }
      this.refreshFromRegistry();
      if (this.currentVaultId === renamed.id && id !== renamed.id) {
        this.scheduleWorkspaceSessionSave();
      }
      // v1.47 47.4：库改名换 id 时迁移每库工作区会话（含 latest 指向修正）。
      if (id !== renamed.id) {
        try {
          this.ensureWorkspaceSessionStore();
          (this.workspaceSessionStore as WorkspaceSessionStore).retargetVault(id, renamed.id);
        } catch (sessionError) {
          hilog.warn(DOMAIN, TAG, '工作区会话随库改名迁移失败');
        }
      }
    } catch (error) {
      this.toastRegistryError('改名失败', error, 'vault', 'rename');
    }
  }

  private async doDeleteVault(id: string): Promise<void> {
    const deletingCurrent: boolean = id === this.currentVaultId;
    const wasSessionSavingEnabled: boolean = this.workspaceSessionSavingEnabled;
    if (deletingCurrent) {
      this.stopWorkspaceSessionSaving();
      // 删库过程中先摘掉笔记防抖写盘定时器：库目录一旦被 removeVaultTree 删掉，
      // 定时器再触发就会拿旧路径写盘，accessFor(旧库) 会抛「库不存在」把界面卡死。
      // 删除失败时由下方 reschedulePendingNoteSaves() 排回去，不丢未保存改动。
      this.cancelPendingNoteSaves();
    }
    try {
      const reg: VaultRegistry = VaultRegistry.get();
      const target: VaultEntry | undefined = this.vaults.find((v: VaultEntry): boolean => v.id === id);
      const vaultKey: string = reg.vaultKeyOf(id);
      const removed: boolean = await AgentRuntime.deleteVaultWithCleanup(id,
        async (): Promise<void> => {
          await AgentMemoryStore.removeVaultData(id);
          // 外部目录授权释放是异步的，必须待在会被 await 的 cleanup 里。
          // 放进 removeVault 会让该回调变成 async 却没人 await，
          // removed=true 先返回、注册表还没移除，UI 拿旧 currentVaultId 清工作区就错序。
          if (target !== undefined && target.rootKind === 'external' && target.rootUri !== undefined) {
            const authorization: ExternalVaultAuthorizationService =
              createExternalVaultAuthorization(reg.abilityContext());
            await authorization.release(target.rootUri);
          }
        },
        (): void => {
          // v2.15 15.4：整库删除前清文搜图索引 —— 必须赶在 reg.remove 之前收口
          //（注册表移除后 accessFor(id) 即失效，路径无法再解析；索引失败不阻塞删库）。
          try {
            VisionIndexSync.deleteImagesSilently(reg, id,
              VisionIndexSync.imageRelPathsUnder(reg.accessFor(id).snapshot(), '', true));
          } catch (_indexError) {
            hilog.warn(DOMAIN, TAG, '删库前清理文搜图索引失败');
          }
          AgentRuntime.forgetVault(id, reg);
          reg.remove(id);
          // 注册表已移除该库。必须**同步**、且赶在 refreshFromRegistry() 触发重渲染之前
          // 清掉已打开的笔记状态：否则下一帧渲染拿旧库 id 的 currentFilePath 去
          // accessFor() 会抛「库不存在」把界面卡死。等 await 返回再清就来不及了。
          if (deletingCurrent) {
            this.resetOpenNotesAfterVaultRemoval();
          }
          // v1.47 47.4：删库时清理其每库工作区会话，避免 Preferences 键泄漏。
          try {
            this.ensureWorkspaceSessionStore();
            (this.workspaceSessionStore as WorkspaceSessionStore).removeFor(id);
          } catch (sessionError) {
            hilog.warn(DOMAIN, TAG, '删除库的工作区会话清理失败');
          }
          // v1.40：此时注册表已无该库，必须直接给稳定 vaultKey（40.9）。
          FullTextSearchService.discardVaultKey(vaultKey);
          // 移除 Git 库：令牌随库清理（只删本地副本与凭据，远端仓库不受影响）。
          // v2.12：降级残留的 local+remote 库也清，防 AssetStoreKit 孤儿 alias。
          if (target !== undefined && (target.type === 'git' || target.remote !== undefined)) {
            GitCredentialStore.removeToken(id);
          }
          this.refreshFromRegistry();
        });
      if (!removed) {
        if (deletingCurrent && this.currentVaultId === id && wasSessionSavingEnabled) {
          this.workspaceSessionSavingEnabled = true;
        }
        if (deletingCurrent) {
          this.reschedulePendingNoteSaves();
        }
        promptAction.showToast({ message: '该库的 Agent 正在运行或删除；稍后再试。' });
      } else if (deletingCurrent) {
        // 当前库已删：注册表把 currentVaultId 回落到别的库（或空串），但左右栏打开的
        // 笔记、编辑器会话与 Web 内容仍属于被删库。不清理，后续渲染 / 预览重算 /
        // 自动保存都会拿旧路径去 accessFor()，抛「库不存在」把界面卡死。
        // 清理失败只记日志，不改变删除成功的结果。
        try {
          await this.restoreWorkspaceAfterVaultRemoval();
        } catch (workspaceError) {
          hilog.warn(DOMAIN, TAG, '删库后重建工作区失败');
        }
      }
    } catch (error) {
      try {
        await AgentMemoryStore.flushVault(id);
      } catch (persistError) {
        // Keep the deletion error visible; a later user edit can retry the conversation save.
      }
      if (deletingCurrent) {
        // 删除失败（库仍在）或 reg.remove 已落地但后续清理抛错（库已不在、currentVaultId
        // 已回落）时都要恢复会话保存，否则本页之后再也不会自动保存工作区会话。
        if (wasSessionSavingEnabled || this.currentVaultId !== id) {
          this.workspaceSessionSavingEnabled = true;
        }
        this.reschedulePendingNoteSaves();
      }
      this.toastRegistryError('删除失败', error, 'vault', 'delete');
    }
  }

  /** 摘掉左右栏的防抖写盘定时器；删库期间避免把内容写进已删除的库。 */
  private cancelPendingNoteSaves(): void {
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    if (this.rightSaveTimer !== -1) {
      clearTimeout(this.rightSaveTimer);
      this.rightSaveTimer = -1;
    }
  }

  /** 删除未执行/失败，库仍在：把被摘掉的防抖写盘排回去，不让未保存改动丢掉。 */
  private reschedulePendingNoteSaves(): void {
    this.scheduleSave();
    this.scheduleRightSave();
  }

  /**
   * 删除当前库后**同步**清空已打开笔记的全部 UI 状态。
   *
   * 必须在 reg.remove(id) 之后、refreshFromRegistry() 之前调用：注册表一移除，
   * currentFilePath / rightFilePath、leftSession / rightSession 与常驻 Web 组件里
   * 的正文仍属于被删库，下一帧渲染或预览重算会拿旧库 id 调
   * VaultRegistry.accessFor()，而它对已删除的库直接抛「库不存在: id」→ 界面卡死。
   *
   * 与 switchVault / adoptExternalVaultSwitch 的切库清理同构（作废在途请求、清两栏、
   * 清面板），差别是删库**不 flush 旧库编辑** —— 库目录已删，写回无意义且会抛错。
   */
  private resetOpenNotesAfterVaultRemoval(): void {
    // 作废在途的异步打开/关闭，避免删库期间的旧结果回灌到已清理的工作区。
    this.leftOpenRequestId++;
    this.rightOpenRequestId++;
    this.cancelPendingNoteSaves();
    this.stopWorkspaceSessionSaving();

    this.currentFilePath = '';
    this.rightFilePath = '';
    this.rightPaneIntentionallyEmpty = false;
    this.quickSwitchOpen = false;
    this.quickSwitchFiles = [];
    this.noteNavStack = [];
    this.recentOpenPaths = [];
    this.leftLastClosedPath = '';
    this.rightLastClosedPath = '';
    this.smMode = 'edit';
    this.leftSession = null;
    this.rightSession = null;
    this.editorDirty = false;
    this.rightEditorDirty = false;
    this.chapterEntries = [];
    this.selectedChapterIndex = -1;
    this.chapterPath = '';
    this.closeFormatMenu(false);
    this.closeBlockPropertyPanel(false);
    this.tableGridOpen = false;
    this.backlinksExpanded = false;
    this.backlinksPane = '';
    this.paneCloseHovered = '';
  }

  /**
   * 删库成功、注册表已刷新后重建工作区：优先按回落库自己的会话恢复，
   * 没有会话（或恢复失败）则把常驻编辑器 / 预览推空。
   * 只改 ArkTS 状态不够，Web 组件仍显示被删库的笔记正文，必须显式推内容。
   */
  private async restoreWorkspaceAfterVaultRemoval(): Promise<void> {
    const nextVaultId: string = this.currentVaultId;
    let targetSession: WorkspaceSession | null = null;
    if (nextVaultId.length > 0) {
      try {
        this.ensureWorkspaceSessionStore();
        targetSession = (this.workspaceSessionStore as WorkspaceSessionStore).loadFor(nextVaultId);
      } catch (sessionError) {
        targetSession = null;
        hilog.warn(DOMAIN, TAG, '删库后读取回落库工作区会话失败');
      }
    }

    let restored: boolean = false;
    if (targetSession !== null) {
      this.workspaceSessionRestoring = true;
      try {
        restored = await this.applyWorkspaceSession(targetSession);
      } catch (sessionError) {
        restored = false;
        hilog.warn(DOMAIN, TAG, '删库后恢复回落库工作区失败');
      } finally {
        this.workspaceSessionRestoring = false;
      }
    }
    if (!restored) {
      // 空路径不读盘，也不会访问已删除的库。
      this.currentFilePath = '';
      this.rightFilePath = '';
      await this.readAndPush('', false);
      await this.readRightAndPush('');
    }
    this.workspaceSessionSavingEnabled = true;
    if (restored) {
      this.flushWorkspaceSessionSave(true);
    }
  }

  /**
   * v2.82 D1：没有当前库、或当前库列举失败（外部授权失效 / 目录被移走）时，
   * 一键新建按钮禁用并给出原因。snapshotReport 有 TTL 缓存，不反复冲击 Native。
   */
  private quickNoteBlockedReason(): string {
    if (this.currentVaultId.length === 0) {
      return '还没有笔记本';
    }
    try {
      const report = VaultRegistry.get().accessFor(this.currentVaultId).snapshotReport();
      if (report.failed) {
        return '当前知识库不可用';
      }
    } catch (_error) {
      return '当前知识库不可用';
    }
    return '';
  }

  private quickNoteButtonHint(): string {
    const reason: string = this.quickNoteBlockedReason();
    return reason.length > 0 ? reason : '在当前文件夹新建笔记并直接开始写';
  }

  /**
   * v2.79 随手记：入口 / 面板 / 事务编排。
   * 目标库在打开面板时锁定并记入 captureVaultId，草稿按库留在内存 Map；
   * 保存经 NoteService.captureNote（锁定 VaultAccess + AtomicFile 不覆盖），
   * 成功后只刷新文件树，不跳转、不重载当前笔记、不触碰当前编辑器 buffer。
   */
  private captureEnabled(): boolean {
    return this.quickNoteBlockedReason().length === 0;
  }

  private captureHint(): string {
    const reason: string = this.quickNoteBlockedReason();
    return reason.length > 0 ? reason : '随手记：在当前库快速记一条';
  }

  private captureDraftFor(vaultId: string): CaptureDraft {
    let draft: CaptureDraft | undefined = this.captureDrafts.get(vaultId);
    if (draft === undefined) {
      draft = { title: '', body: '' };
      this.captureDrafts.set(vaultId, draft);
    }
    return draft;
  }

  private requestCloseCapture(): void {
    this.captureControl?.requestClose();
  }

  private openCaptureDialog(): void {
    if (this.captureCtl !== null) {
      return;
    }
    const reason: string = this.quickNoteBlockedReason();
    if (reason.length > 0) {
      promptAction.showToast({ message: reason });
      return;
    }
    const vaultId: string = this.currentVaultId;
    const draft: CaptureDraft = this.captureDraftFor(vaultId);
    this.captureVaultId = vaultId;
    this.moreMenuOpen = false;
    this.captureCtl = new CustomDialogController({
      builder: CaptureNoteDialog({
        initialTitle: draft.title,
        initialBody: draft.body,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onDraftChange: (title: string, body: string): void => {
          this.onCaptureDraftChange(title, body);
        },
        onSave: (title: string, body: string,
          done: (relPath: string, error: string) => void): void => {
          void this.onCaptureSave(title, body, done);
        },
        onOpenSaved: (relPath: string): void => {
          this.onCaptureOpenSaved(relPath);
        },
        onClosed: (): void => {
          this.captureCtl = null;
          this.captureControl = null;
        },
        onControlReady: (control: CaptureDialogControl): void => {
          this.captureControl = control;
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      // 关闭 / 返回键先走面板自己的「放弃输入」确认链，不直接 dismiss。
      autoCancel: false,
      cancel: (): void => {
        this.requestCloseCapture();
      },
      onWillDismiss: (action: DismissDialogAction): void => {
        this.requestCloseCapture();
      },
      customStyle: true
    });
    this.captureCtl.open();
  }

  private onCaptureDraftChange(title: string, body: string): void {
    const vaultId: string = this.captureVaultId;
    if (vaultId.length === 0) {
      return;
    }
    const draft: CaptureDraft = this.captureDraftFor(vaultId);
    draft.title = title;
    draft.body = body;
  }

  /** 可读错误仅限操作 / 类别，不复制正文、标题或底层绝对路径。 */
  private captureErrorMessage(error: Object): string {
    const message: string = (error as Error).message ?? '';
    if (message.indexOf('随手记') >= 0 && message.indexOf('文件夹') >= 0) {
      return '「随手记」名称已被占用，无法保存';
    }
    if (message.indexOf('CREATE_CONFLICT') >= 0) {
      return '保存冲突，请重试';
    }
    return '保存失败，请检查知识库是否可写后重试';
  }

  private async onCaptureSave(title: string, body: string,
    done: (relPath: string, error: string) => void): Promise<void> {
    if (this.captureSaving) {
      return;
    }
    const vaultId: string = this.captureVaultId;
    if (vaultId.length === 0 || vaultId !== this.currentVaultId) {
      done('', '知识库已切换，这条没有保存');
      return;
    }
    this.captureSaving = true;
    try {
      const actual: string = await NoteService.captureNote(
        VaultRegistry.get(), vaultId, title, body, new Date());
      // 只刷新树以列出新文件：不设 revealPath、不打开、不重载当前笔记、不动编辑器 buffer。
      this.refreshFileTree();
      done(actual, '');
    } catch (error) {
      done('', this.captureErrorMessage(error));
    } finally {
      this.captureSaving = false;
    }
  }

  private onCaptureOpenSaved(relPath: string): void {
    if (relPath.length === 0 || this.captureVaultId !== this.currentVaultId) {
      promptAction.showToast({ message: '知识库已切换，无法打开这条笔记' });
      return;
    }
    // 走既有 onSelectFile → loadFile 的未保存原文确认流程，不直接替换 buffer。
    this.onSelectFile(relPath, this.activePane, true);
  }

  /**
   * v2.82 82.2：顶栏一键新建（D3）。顺序固定：
   * ① 先确认能切走当前笔记 —— 保护提示里取消时不留空文件；
   * ② 求当前文件夹 + 时间戳名，经唯一 VaultAccess 解析器校验目录（硬约束 14）；
   * ③ 复用 NoteService.createNote → onSelectFile → 刷新树 / sm 收抽屉进编辑态；
   * ④ 按编辑模式聚焦正文。创建中防重入，点击时锁定 vaultId，异步途中切库则不打开 / 不聚焦。
   */
  private async onQuickNoteTap(): Promise<void> {
    if (this.quickNoteCreating) {
      return;
    }
    const reason: string = this.quickNoteBlockedReason();
    if (reason.length > 0) {
      promptAction.showToast({ message: reason });
      return;
    }
    const vaultId: string = this.currentVaultId;
    this.quickNoteCreating = true;
    try {
      const canLeave: boolean = this.activePane === 'right'
        ? await this.flushRightSave(this.rightFilePath, vaultId, false)
        : await this.flushSave(this.currentFilePath, vaultId, this.sharedNoteEditor(), false);
      // 保护未通过（保存冲突 / composition / 不一致弹窗）或异步期间库被切换：不建文件。
      if (!canLeave || this.currentVaultId !== vaultId) {
        return;
      }
      const reg: VaultRegistry = VaultRegistry.get();
      const dir: string = quickNoteDir(this.activeFilePath(), (candidate: string): boolean => {
        const stat: VaultFileStat | null = reg.accessFor(vaultId).stat(candidate);
        return stat !== null && stat.isDir;
      });
      const name: string = quickNoteName(new Date());
      const raw: string = dir.length > 0 ? dir + '/' + name : name;
      const actual: string = NoteService.createNote(reg, vaultId, NoteService.normalizeRelPath(raw));
      if (this.currentVaultId !== vaultId) {
        return;
      }
      this.quickNotePaths.push(actual);
      this.onSelectFile(actual, this.activePane, true);
      this.revealPath = actual;
      this.refreshFileTree();
      if (this.breakpoint === Breakpoint.SM) {
        this.setDrawerOpen(false);
        this.smMode = 'edit';
      }
      this.focusQuickNoteBody(this.activePane);
    } catch (error) {
      this.toastRegistryError('新建笔记失败', error, 'file', 'create');
    } finally {
      this.quickNoteCreating = false;
    }
  }

  /**
   * v2.82 D3：简单模式聚焦首个可编辑块，专业模式聚焦编辑器。
   * 不用 requestFocus 强抢（目标不存在会同步抛错，api_notes L-19 / L-20）；
   * ArkWeb 内程序化聚焦能否连带拉起软键盘未记载，光标在正文即可由用户点一下输入。
   */
  private focusQuickNoteBody(pane: string): void {
    if (this.experienceMode === 'professional') {
      (pane === 'right' ? this.rightEditorBridge : this.editorBridge).focus();
      return;
    }
    this.previewBridgeForPane(pane).focusFirstEditableBlock();
  }

  /** v2.82 82.3：改名 / 移动成功后路径已变，不再是一键新建的清理对象。 */
  private forgetQuickNotePath(path: string): void {
    const idx: number = this.quickNotePaths.indexOf(path);
    if (idx >= 0) {
      this.quickNotePaths.splice(idx, 1);
    }
  }

  /**
   * v2.82 82.3（D4）：离开本会话一键新建、且始终没写过字的空笔记时静默清理。
   * 判定交给纯逻辑 shouldDiscardQuickNote；删除交 deleteNoteIfUnchanged 在保存队列里
   * 复核「内容仍等于预期」，期间被写入（UNDO_CONFLICT）则放弃，静默保留、不进回收站。
   */
  private async discardQuickNoteIfBlank(vaultId: string, path: string): Promise<void> {
    if (vaultId.length === 0 || path.length === 0 || this.quickNotePaths.indexOf(path) < 0) {
      return;
    }
    const reg: VaultRegistry = VaultRegistry.get();
    const diskContent: string | null = NoteService.tryReadNote(reg, vaultId, path);
    const input: QuickNoteDiscardInput = {
      createdByQuickNote: true,
      pathUnchanged: true,
      hasUnsavedChanges: WorkspaceEditGuard.isUnsaved(vaultId, path),
      diskContent: diskContent
    };
    if (!shouldDiscardQuickNote(input)) {
      return;
    }
    try {
      await NoteService.deleteNoteIfUnchanged(reg, vaultId, path, diskContent ?? '');
      this.forgetQuickNotePath(path);
      this.refreshFileTree();
    } catch (_error) {
      // 删除失败 / UNDO_CONFLICT：文件里有用户内容或状态已变，静默保留。
    }
  }

  /**
   * v2.115 D1：复制为新笔记的入口门禁。只对在线 `.md` / `.markdown` 笔记可用：
   * 未打开笔记、附件 / 图片行、非 Markdown 路径与库不可用（快照失败或授权失效）都给出
   * 原因并禁用；回收站条目不在文件树 / 当前笔记链路里，走不到本方法。
   * 只读存储的写入失败由 copyNoteAsNew 原子写抛错、toastRegistryError 呈现，不留半成品。
   */
  private copyNoteBlockedReason(sourcePath: string): string {
    if (this.currentVaultId.length === 0) {
      return '还没有笔记本';
    }
    if (sourcePath.length === 0) {
      return '请先打开一篇笔记';
    }
    if (!isCopyableNotePath(sourcePath)) {
      return '只能复制 Markdown 笔记';
    }
    try {
      const report = VaultRegistry.get().accessFor(this.currentVaultId).snapshotReport();
      if (report.failed) {
        return '当前知识库不可用';
      }
    } catch (_error) {
      return '当前知识库不可用';
    }
    return '';
  }

  /** v2.115：来源笔记是否正开在工作区某栏（打开状态才优先读编辑器正文）。 */
  private copyNoteSourceOpen(sourcePath: string): boolean {
    if (this.topView !== 'note') {
      return false;
    }
    if (sourcePath === this.currentFilePath) {
      return true;
    }
    return !this.isSingleScreenLayout() && sourcePath === this.rightFilePath;
  }

  /**
   * v2.115 D3：取待复制正文（含 frontmatter，逐字，不做任何改写）。打开的笔记优先读
   * 编辑器正文（含未保存修改；不触发保存、不写原笔记 / 不改其 mtime，简单模式先把预览
   * 待同步编辑回写进编辑器桥，与分享取正文同口径）；未打开或桥未就绪时直接读盘。
   */
  private async copyNoteSourceMarkdown(vaultId: string, sourcePath: string): Promise<string> {
    if (this.copyNoteSourceOpen(sourcePath)) {
      if (this.experienceMode === 'simple') {
        await this.flushSimplePreviewChanges();
      }
      const bridge: EditorBridge = this.editorBridgeForPath(sourcePath);
      if (bridge.ready) {
        try {
          const live: string = await bridge.getContent();
          if (this.currentVaultId === vaultId) {
            return live;
          }
        } catch (_error) {
          // 编辑器桥读取失败：回落读盘，保持只读不改原笔记。
        }
      }
    }
    const text: string | null = NoteService.tryReadNote(VaultRegistry.get(), vaultId, sourcePath);
    if (text === null) {
      throw new Error('无法读取原笔记');
    }
    return text;
  }

  /**
   * v2.115 115.2：复制为新笔记。顺序：
   * ① 前置门禁（在线 Markdown 笔记 + 库可用）→ ② 取正文（不保存原笔记）→
   * ③ `NoteService.copyNoteAsNew`（同目录「篇名 副本」/ 同名序号 + 冲突重试 +
   * `AtomicFile` 原子写；失败不留半成品）→ ④ 在来源栏打开副本、刷新文件树并定位、
   * 按模式沿用新建笔记的聚焦行为。创建中防重入；点击时锁定 vaultId，异步途中切库不打开。
   * 不复制收藏 / 置顶 / 稍后再看 / 历史版本（新路径天然无这些关系），不复制附件文件。
   */
  private async onCopyNoteTap(sourcePath: string, targetPane: string): Promise<void> {
    if (this.copyNoteBusy) {
      return;
    }
    const reason: string = this.copyNoteBlockedReason(sourcePath);
    if (reason.length > 0) {
      promptAction.showToast({ message: reason });
      return;
    }
    const vaultId: string = this.currentVaultId;
    const pane: string = targetPane === 'right' ? 'right' : 'left';
    this.copyNoteBusy = true;
    try {
      const content: string = await this.copyNoteSourceMarkdown(vaultId, sourcePath);
      if (this.currentVaultId !== vaultId) {
        return;
      }
      const created: string = await NoteService.copyNoteAsNew(VaultRegistry.get(), vaultId,
        sourcePath, content);
      if (this.currentVaultId !== vaultId) {
        return;
      }
      this.onSelectFile(created, pane, true);
      this.revealPath = created;
      this.refreshFileTree();
      this.focusQuickNoteBody(pane);
    } catch (error) {
      this.toastRegistryError('复制笔记失败', error, 'file', 'create');
    } finally {
      this.copyNoteBusy = false;
    }
  }

  /** v2.114：阅读遮挡只在非编辑的在线 Markdown 预览栏生效；编辑态 / 无笔记禁用。 */
  private readingCoverAvailable(pane: string): boolean {
    if (this.copyNoteBlockedReason(this.paneFilePath(pane)).length > 0) {
      return false;
    }
    if (this.experienceMode === 'simple') {
      return !this.isPaneEditable(pane);
    }
    return pane === 'right' ? !this.rightEditing : this.smMode !== 'edit';
  }

  private readingCoverBridge(pane: string): PreviewBridge {
    return this.experienceMode === 'simple'
      ? this.previewBridgeForPane(this.simpleWorkspacePane())
      : this.previewBridgeForPane(pane);
  }

  private onToggleReadingCover(pane: string): void {
    const bridge: PreviewBridge = this.readingCoverBridge(pane);
    bridge.setReadingCoverEnabled(!bridge.isReadingCoverEnabled());
  }

  /**
   * 新建笔记（顺序不能乱）：
   * 1. `normalizeRelPath` —— 消毒 + 补 `.md`（非法输入在这一步就抛错，不会落到磁盘）；
   * 2. `createNote` —— 逐级补建父目录 + 写空文件，重名自动加后缀；
   * 3. 置 currentFilePath / revealPath / treeSeq —— 让用户立刻看到刚建的那篇。
   * 失败一律 toast，且**不改动任何 UI 状态**（笔记没建成就不该「选中」它）。
   */
  private doCreateNote(rawName: string, targetPane: string = 'left'): void {
    if (this.currentVaultId.length === 0) {
      promptAction.showToast({ message: '还没有笔记本' });
      return;
    }
    try {
      const reg: VaultRegistry = VaultRegistry.get();
      const rel: string = NoteService.normalizeRelPath(rawName);
      const actual: string = NoteService.createNote(reg, this.currentVaultId, rel);
      // 新笔记是空文件：沿用目标栏的加载与保存保护。
      this.onSelectFile(actual, targetPane, true);
      this.revealPath = actual;
      this.refreshFileTree();
      if (this.breakpoint === Breakpoint.SM) {
        this.setDrawerOpen(false);
        this.smMode = 'edit';
      }
    } catch (error) {
      this.toastRegistryError('新建笔记失败', error, 'file', 'create');
    }
  }

  /**
   * 新建空文件夹（2026-10-18 方案 A：显式「新建文件夹」类型）。
   * 顺序：normalizeDirPath（消毒、不补 .md）→ createFolder（逐级补建父目录、
   * 重名加后缀）→ 记住新文件夹（下次新建默认进里面，与原型 lastDir 同策略）。
   * 不动 currentFilePath：建文件夹不该抢走用户正在编辑的笔记。
   */
  private doCreateFolder(rawName: string): void {
    if (this.currentVaultId.length === 0) {
      promptAction.showToast({ message: '还没有笔记本' });
      return;
    }
    try {
      const reg: VaultRegistry = VaultRegistry.get();
      const rel: string = NoteService.normalizeDirPath(rawName);
      const actual: string = NoteService.createFolder(reg, this.currentVaultId, rel);
      // （2026-10-18 用户拍板：头部「＋」= 根目录入口，不再记忆上次目录）
      this.revealPath = actual;
      this.refreshFileTree();
      if (this.breakpoint === Breakpoint.SM) {
        this.setDrawerOpen(false);
      }
    } catch (error) {
      this.toastRegistryError('新建文件夹失败', error, 'file', 'create');
    }
  }

  /**
   * 删除文件或整棵目录（1.6 起**只用于目录**：文件删除走 doTrashFile 进回收站）。
   * ⚠️ 不可恢复（目录整棵子树不进回收站，原型语义）—— 调用方必须先过确认框。
   * 删的是正在编辑的文件（或其子孙）时清空编辑器：留着已不存在文件的标题比空着更坏。
   */
  private async doDeletePath(relPath: string): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    // 删的是当前打开的文件（或其父目录）时：先落盘编辑，再删（删完文件就不复存在，
    // 且必须在 deletePath 之前 await 完，否则 flushSave 的 getContent 在文件已删后
    // 写回会 recreate 一个本该消失的文件）。
    const isCurrent: boolean = this.currentFilePath === relPath
      || this.currentFilePath.startsWith(relPath + '/');
    const isRightCurrent: boolean = this.rightFilePath === relPath
      || this.rightFilePath.startsWith(relPath + '/');
    try {
      if (isCurrent || isRightCurrent) {
        if (!await this.flushWorkspaceSaves()) {
          return;
        }
        this.resetSaveFeedback();
      }
      if (isCurrent) {
        this.currentFilePath = '';
      }
      if (isRightCurrent) {
        this.rightFilePath = '';
      }
      await NoteService.deletePath(VaultRegistry.get(), this.currentVaultId, relPath);
      // v2.17：目录整棵删除不进回收站 → 该子树的历史快照一并清除（失败只记日志）。
      void NoteHistoryService.discardPath(VaultRegistry.get(), this.currentVaultId, relPath, true)
        .catch((error: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, '目录历史清理失败 code=%{public}d', error.code);
        });
      // 删除已成功——先如实刷新树；「清空视图」的 web 桥异常不再误报「删除失败」（v1.85 缺陷2）。
      this.revealPath = '';
      this.refreshFileTree();
    } catch (error) {
      this.toastRegistryError('删除失败', error, 'file', 'delete');
      return;
    }
    if (isCurrent) {
      try {
        await this.readAndPush('');
      } catch (error) {
        this.logPaneClearFailure('左', error);
      }
    }
    if (isRightCurrent) {
      try {
        await this.readRightAndPush('');
      } catch (error) {
        this.logPaneClearFailure('右', error);
      }
    }
  }

  /** 注册表操作失败：真实错误码与异常原文进日志和诊断记录；用户提示保持固定阶段与状态说明。 */
  private toastRegistryError(prefix: string, error: Object,
    operation: RecentErrorOperation = 'file', phase: RecentErrorPhase = 'delete'): void {
    const err = error as BusinessError;
    const code: number = typeof err?.code === 'number' ? err.code : -1;
    const message: string = err?.message ?? '';
    hilog.warn(DOMAIN, TAG, '%{public}s code=%{public}d message=%{public}s', prefix, code, message);
    let nextStep: RecentErrorNextStep = 'check_status';
    let detail: string = '操作结果未确认；请先检查当前知识库和文件列表，再决定是否重试。';
    switch (prefix) {
      case '保存失败':
        operation = 'note';
        phase = 'save';
        nextStep = 'retry';
        detail = '当前编辑和恢复草稿仍保留；正式笔记保存结果未确认。请先核对笔记，再重试保存。';
        break;
      case '切换库失败':
        operation = 'vault';
        phase = 'switch';
        detail = '请先检查当前知识库和已打开笔记，再决定是否重试。';
        break;
      case '新建库失败':
        operation = 'vault';
        phase = 'create';
        detail = '新建结果未确认；请检查知识库列表后再决定是否重试。';
        break;
      case '改名失败':
        operation = 'vault';
        phase = 'rename';
        detail = '改名结果未确认；请检查知识库列表和当前库后再决定是否重试。';
        break;
      case '停止同步失败':
        operation = 'vault';
        phase = 'downgrade';
        detail = '停止同步结果未确认；该库仍保持 Git 态，请检查知识库列表后再决定是否重试。';
        break;
      case '恢复同步失败':
        operation = 'vault';
        phase = 'upgrade';
        detail = '恢复同步结果未确认；该库仍保持本机库状态，请检查知识库列表后再决定是否重试。';
        break;
      case '新建笔记失败':
        operation = 'file';
        phase = 'create';
        detail = '笔记创建结果未确认；请刷新文件列表并检查目标后再决定是否重试。';
        break;
      case '新建文件夹失败':
        operation = 'file';
        phase = 'create';
        detail = '文件夹创建结果未确认；请刷新文件列表并检查目标后再决定是否重试。';
        break;
      case '创建链接目标失败':
        operation = 'file';
        phase = 'create';
        detail = '链接目标创建结果未确认；请检查文件列表后再决定是否重试。';
        break;
      case '重命名失败':
        operation = 'file';
        phase = 'rename';
        detail = '重命名结果未确认；请刷新文件列表并检查原位置和新位置。';
        break;
      case '移动失败':
        operation = 'file';
        phase = 'move';
        detail = '移动结果未确认；请刷新文件列表并检查原位置和目标位置。';
        break;
      case '删除失败':
        detail = operation === 'vault'
          ? '知识库删除结果未确认；请检查知识库列表和本地数据后再决定是否重试。'
          : '文件操作结果未确认；请刷新文件列表和回收站，确认目标位置后再决定是否重试。';
        break;
    }
    this.showFailureFeedback(operation, phase, 'unknown', 'status_unknown', nextStep, detail, code, message);
  }

  // ===== 1.7 回收站：删除入站 + 5 秒撤销条 =====

  /**
   * 把文件移入回收站（滑到底直接删 / 删除确认框的「确认删除」，文件分支）。
   * 顺序：删的是当前文件 → 先 flush 落盘再移（与 doDeletePath 同一条铁律）；
   * 然后把正式笔记复制校验到沙箱回收站，再经 VaultAccess 移除源笔记 → 刷树/回收站。
   * 快照记 wasCurrent：撤销后若是「删的正是这篇」就重新加载它（原型 snap.wasCurrent）。
   */
  private async doTrashFile(relPath: string): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    const wasCurrent: boolean = this.currentFilePath === relPath;
    const wasRight: boolean = this.rightFilePath === relPath;
    try {
      if (wasCurrent || wasRight) {
        if (!await this.flushWorkspaceSaves()) {
          return;
        }
        this.resetSaveFeedback();
      }
      const reg: VaultRegistry = VaultRegistry.get();
      let trashedIsDir: boolean = false;
      try {
        const beforeStat: VaultFileStat | null = reg.accessFor(this.currentVaultId).stat(relPath);
        trashedIsDir = beforeStat !== null && beforeStat !== undefined && beforeStat.isDir;
      } catch (statError) {
        trashedIsDir = false;
      }
      const trashRel: string = await TrashService.moveToTrash(reg, this.currentVaultId, relPath);
      // v2.76：进回收站后从稍后再看清理（回收 / 永久删除不再显示，新同名文件不复活）。
      this.ensureLaterStore();
      if ((this.laterStore as ContinueLaterStore).removeForPath(this.currentVaultId, relPath, trashedIsDir)) {
        this.refreshLaterPaths();
      }
      if (wasCurrent) {
        this.currentFilePath = '';
      }
      if (wasRight) {
        this.rightFilePath = '';
      }
      // 回收站迁移已成功——先如实刷树与撤销条。旧版把后面「清空视图」的 web 桥
      // 异常一并算进「删除失败」，导致已成功的删除被误报为失败（v1.85 缺陷2）。
      this.refreshFileTree();
      this.trashSeq++;
      const name: string = relPath.substring(relPath.lastIndexOf('/') + 1);
      const snap: UndoSnap = {
        vaultId: this.currentVaultId, relPath: trashRel, wasCurrent: wasCurrent, wasRight: wasRight
      };
      this.showUndo('已移入回收站：「' + name + '」', snap);
    } catch (error) {
      this.toastRegistryError('删除失败', error, 'file', 'delete');
      return;
    }
    if (wasCurrent) {
      try {
        await this.readAndPush('');
      } catch (error) {
        // 删除本身已成功：清空左侧视图失败只记日志，不再误报「删除失败」。
        this.logPaneClearFailure('左', error);
      }
    }
    if (wasRight) {
      try {
        await this.readRightAndPush('');
      } catch (error) {
        this.logPaneClearFailure('右', error);
      }
    }
  }

  /** 删除/移动成功后清空某侧视图失败：仅记录，不影响已成功操作的反馈（v1.85 缺陷2）。 */
  private logPaneClearFailure(side: string, error: Object): void {
    const err = error as BusinessError;
    const code: number = typeof err?.code === 'number' ? err.code : -1;
    hilog.warn(DOMAIN, TAG, '操作已成功但清空%{public}s侧视图失败 code=%{public}d message=%{public}s',
      side, code, err?.message ?? '');
  }

  /** 撤销条：弹出（snap 为 null = 无按钮的纯提示条，原型 showToast 的无 undoFn 分支） */
  private showUndo(msg: string, snap: UndoSnap | null): void {
    this.undoMsg = msg;
    this.undoSnap = snap;
    this.tableEditUndoState = null;
    this.undoVisible = true;
    if (this.undoTimer !== -1) {
      clearTimeout(this.undoTimer);
    }
    this.undoTimer = setTimeout((): void => {
      this.undoTimer = -1;
      this.undoVisible = false;
      this.tableEditUndoState = null;
    }, Motion.snack);
  }

  /** 撤销条：收起（点撤销 / 5 秒到点 / 新条覆盖旧条前） */
  private hideUndo(): void {
    if (this.undoTimer !== -1) {
      clearTimeout(this.undoTimer);
      this.undoTimer = -1;
    }
    this.undoVisible = false;
  }

  /** 撤销条「撤销」：从回收站恢复；原位置重名 → 换一条无按钮提示条告知原因（原型同款） */
  private async undoTrashRestore(): Promise<void> {
    const snap: UndoSnap | null = this.undoSnap;
    this.hideUndo();
    if (snap === null) {
      return;
    }
    try {
      // v2.49 49.4：图片附件撤销走二进制通道（字节还原），文本笔记走原文本通道。
      if (snap.isBinary === true || VisionIndexSync.isImagePath(snap.relPath)) {
        await TrashService.restoreBinary(VaultRegistry.get(), snap.vaultId, snap.relPath);
      } else {
        await TrashService.restore(VaultRegistry.get(), snap.vaultId, snap.relPath);
      }
      this.refreshFileTree();
      this.trashSeq++;
      // v2.50 50.2：替换清理快照——旧文件已还原，把笔记引用从新图换回旧图并对称清理新图。
      if (snap.isBinary === true && snap.imageReplace === true) {
        const reverted: boolean = await this.revertImageReplacementAfterUndo(snap);
        if (!reverted) {
          this.showUndo('图片文件已恢复，但笔记内容已变化，未自动换回引用', null);
        }
        return;
      }
      // v2.49 49.4：图片快照带引用现场时，文件还原后尝试把 Markdown 引用插回原笔记原位置。
      if (snap.isBinary === true && snap.imageRaw !== undefined && snap.imageRaw.length > 0 &&
        snap.imageNotePath !== undefined && snap.imagePane !== undefined &&
        snap.imageFrom !== undefined && snap.imageTo !== undefined) {
        const reinserted: boolean = await this.reinsertImageReferenceAfterUndo(snap);
        if (!reinserted) {
          this.showUndo('图片文件已恢复，但笔记内容已变化，未自动插回引用', null);
        }
        return;
      }
      // 删的正是当时在编辑的那篇 → 撤销后重新加载（内容就是删除前 flush 落盘的那份）
      if (snap.vaultId === this.currentVaultId) {
        if (snap.wasCurrent) {
          void this.loadFile(snap.relPath);
        } else if (snap.wasRight) {
          void this.loadRightFile(snap.relPath);
        }
      }
    } catch (error) {
      const err = error as BusinessError;
      const code: number = typeof err.code === 'number' ? err.code : -1;
      const reason: string = err.message ?? '原因未确定';
      this.showUndo(this.recordFailureFeedback('file', 'restore_trash', 'unknown',
        'status_unknown', 'check_status', reason, code, reason), null);
    }
  }

  /**
   * v2.49 49.4：图片附件从回收站还原后，把删除时移除的 Markdown 引用插回原笔记原位置。
   * 仅在「同一库 / 同一打开会话 / 同栏仍可编辑 / 文档 revision 未变 / 插入点仍在界内 /
   * 引用未被重新插回」时执行；任一结构条件不满足 → 返回 false，由调用方转无按钮提示条。
   */
  private async reinsertImageReferenceAfterUndo(snap: UndoSnap): Promise<boolean> {
    const pane: string = snap.imagePane ?? 'left';
    const notePath: string = snap.imageNotePath ?? '';
    const requestId: number = snap.imageRequestId ?? -1;
    const revisionBefore: number = snap.imageRevision ?? -1;
    const from: number = snap.imageFrom ?? -1;
    const to: number = snap.imageTo ?? -1;
    const imageRaw: string = snap.imageRaw ?? '';
    if (notePath.length === 0 || imageRaw.length === 0 || from < 0 || to < from) {
      return false;
    }
    // 结构条件 1：仍是当时那篇打开目标（库 / 路径 / 会话 requestId 全部一致）。
    if (!this.isCurrentSimplePreviewTarget(pane, notePath, snap.vaultId, requestId)) {
      return false;
    }
    if (!this.isPaneEditable(pane) || this.experienceMode !== 'simple') {
      return false;
    }
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    // 结构条件 2：revision 未变 = 文档在 5 秒窗口内没有后续编辑。
    if (editor.currentDocumentRevision !== revisionBefore) {
      return false;
    }
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      return false;
    }
    // 结构条件 3：原区间仍在界内，且删除后该区间现为空（from===to 的纯插入点）。
    if (from > source.length || to > source.length) {
      return false;
    }
    // 结构条件 4：同一段引用未被用户手动重新插回（防重复插入）。
    if (source.includes(imageRaw)) {
      return false;
    }
    let applied: boolean = false;
    try {
      applied = await editor.replaceBlockSource(from, from, '', imageRaw, revisionBefore, 'input', false);
    } catch {
      return false;
    }
    if (!applied) {
      return false;
    }
    WorkspaceEditGuard.mark(pane, snap.vaultId, notePath);
    this.setSimplePreviewDirty(pane, true);
    if (pane === 'right') {
      this.scheduleRightSave();
    } else {
      this.scheduleSave();
    }
    promptAction.showToast({ message: '已恢复图片文件并插回引用' });
    return true;
  }

  /**
   * v2.50 50.2：替换清理的撤销——旧图已由 restoreBinary 还原，把笔记引用从新图换回旧图，
   * 并把替换引入的新图对称移入回收站。与 reinsertImageReferenceAfterUndo 的空插入点语义不同：
   * 此处原位置被新引用占据，需先定位新引用区间再整体替换。
   * 结构条件（任一不满足返回 false，调用方转无按钮提示条）：同库 / 同笔记 / 同打开会话 /
   * 同栏可编辑且简单模式 / 文档 revision 未变 / 源码含新引用且不含旧引用。
   */
  private async revertImageReplacementAfterUndo(snap: UndoSnap): Promise<boolean> {
    const pane: string = snap.imagePane ?? 'left';
    const notePath: string = snap.imageNotePath ?? '';
    const requestId: number = snap.imageRequestId ?? -1;
    const revisionBefore: number = snap.imageRevision ?? -1;
    const oldRaw: string = snap.imageRaw ?? '';
    const newRaw: string = snap.imageReplacementRaw ?? '';
    const newAssetPath: string = snap.imageNewAssetPath ?? '';
    if (notePath.length === 0 || oldRaw.length === 0 || newRaw.length === 0) {
      return false;
    }
    // 结构条件 1：仍是替换时那篇打开目标（库 / 路径 / 会话 requestId 全部一致）。
    if (!this.isCurrentSimplePreviewTarget(pane, notePath, snap.vaultId, requestId)) {
      return false;
    }
    if (!this.isPaneEditable(pane) || this.experienceMode !== 'simple') {
      return false;
    }
    const editor: EditorBridge = this.editorBridgeForPane(pane);
    // 结构条件 2：revision 未变 = 文档在 5 秒窗口内没有后续编辑。
    if (editor.currentDocumentRevision !== revisionBefore) {
      return false;
    }
    let source: string = '';
    try {
      source = await editor.getContent();
    } catch {
      return false;
    }
    // 结构条件 3：新引用仍在且旧引用未被手动换回（防重复 / 防定位错）。
    const hitFrom: number = source.indexOf(newRaw);
    if (hitFrom < 0 || source.includes(oldRaw)) {
      return false;
    }
    const hitTo: number = hitFrom + newRaw.length;
    let applied: boolean = false;
    try {
      applied = await editor.replaceBlockSource(hitFrom, hitTo, newRaw, oldRaw,
        revisionBefore, 'input', false);
    } catch {
      return false;
    }
    if (!applied) {
      return false;
    }
    WorkspaceEditGuard.mark(pane, snap.vaultId, notePath);
    this.setSimplePreviewDirty(pane, true);
    if (pane === 'right') {
      this.scheduleRightSave();
    } else {
      this.scheduleSave();
    }
    // 新图随撤销变回孤儿，最佳努力对称入回收站；失败只提示，不影响旧图恢复主结果。
    if (newAssetPath.length > 0) {
      try {
        await TrashService.moveBinaryToTrash(VaultRegistry.get(), snap.vaultId, newAssetPath);
        this.refreshFileTree();
        this.trashSeq++;
      } catch (error) {
        this.toastRegistryError('新附件移入回收站失败（原图片已恢复）', error);
      }
    }
    promptAction.showToast({ message: '已恢复原图片' });
    return true;
  }

  private async undoTableEdit(): Promise<void> {
    const state: TableEditUndoState | null = this.tableEditUndoState;
    this.hideUndo();
    this.tableEditUndoState = null;
    if (state === null || !this.isCurrentSimplePreviewTarget(
      state.pane, state.path, state.vaultId, state.requestId)) {
      this.showUndo('笔记已变化，未撤销表格转换', null);
      return;
    }
    const editor: EditorBridge = this.editorBridgeForPane(state.pane);
    const revision: number = editor.currentDocumentRevision;
    if (revision !== state.documentRevision) {
      this.showUndo('笔记已变化，未撤销表格转换', null);
      return;
    }
    let undone: boolean = false;
    try {
      undone = await editor.undoHistoryIfContentMatches(state.expectedContent, revision);
    } catch {
      this.showUndo('撤销未完成，当前内容仍保留', null);
      return;
    }
    if (!this.isCurrentSimplePreviewTarget(state.pane, state.path, state.vaultId, state.requestId) ||
      editor.currentDocumentRevision !== revision) {
      return;
    }
    if (!undone) {
      this.showUndo('内容已变化，未撤销表格转换', null);
      return;
    }
    try {
      const content: string = await editor.getContent();
      if (!this.isCurrentSimplePreviewTarget(state.pane, state.path, state.vaultId, state.requestId) ||
        editor.currentDocumentRevision !== revision) {
        return;
      }
      if (state.pane === 'right') {
        this.pushRightPreview(content, true);
      } else {
        this.pushPreview(content, true);
      }
    } catch {
      if (state.pane === 'right') {
        void this.syncRightContentToLeft();
      } else {
        this.schedulePreviewUpdate();
      }
    }
  }

  /** 回收站视图「恢复」（1.8）：与撤销共用 TrashService.restore；失败 toast 真实原因 */
  private async doRestoreFromTrash(relPath: string): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    try {
      // v2.49 49.4：回收站图片附件走二进制还原通道，文本笔记走原通道。
      if (VisionIndexSync.isImagePath(relPath)) {
        await TrashService.restoreBinary(VaultRegistry.get(), this.currentVaultId, relPath);
      } else {
        await TrashService.restore(VaultRegistry.get(), this.currentVaultId, relPath);
      }
      this.refreshFileTree();
      this.trashSeq++;
    } catch (error) {
      const err = error as BusinessError;
      const code: number = typeof err.code === 'number' ? err.code : -1;
      const reason: string = err.message ?? '原因未确定';
      this.showFailureFeedback('file', 'restore_trash', 'unknown', 'status_unknown', 'check_status',
        reason, code, reason);
    }
  }

  /**
   * 回收站条目只读预览（74.2/74.3）：点行主体打开 TrashPreviewDialog。
   * 读取失败（条目被并发处理 / IO 错误）不打开弹窗，toast 透出真实原因；
   * 弹窗内「恢复 / 永久删除」各自走既有链，预览本身只读不落盘。
   */
  private openTrashPreviewDialog(relPath: string): void {
    if (this.currentVaultId.length === 0) {
      return;
    }
    // v2.49 49.4：回收站图片附件是二进制，不支持文本只读预览（readTrashText 会失败）；
    // 行内「恢复 / 永久删除」动作照常可用，这里只提示并阻断弹窗。
    if (VisionIndexSync.isImagePath(relPath)) {
      promptAction.showToast({ message: '图片附件不支持文本预览，可用列表中的「恢复」还原' });
      return;
    }
    let content: string = '';
    try {
      content = TrashService.readTrashText(VaultRegistry.get(), this.currentVaultId, relPath);
    } catch (error) {
      const err = error as BusinessError;
      promptAction.showToast({ message: err.message ?? '回收站条目读取失败；原因未确定' });
      this.trashSeq++;
      return;
    }
    const display: string = noteDisplayNameOfPath(relPath);
    const slash: number = relPath.lastIndexOf('/');
    const origin: string = slash >= 0 ? relPath.substring(0, slash) : '根目录';
    this.trashPreviewCtl = new CustomDialogController({
      builder: TrashPreviewDialog({
        noteName: display,
        origin: origin,
        markdown: content,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onRestore: (): void => {
          void this.doRestoreFromTrash(relPath);
        },
        onPurge: (): void => {
          this.openPurgeTrashDialog(relPath);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.trashPreviewCtl.open();
  }

  // ===== v2.17 版本历史（17.3 接线）：弹窗数据源 / 恢复 / 手动留档 / 删除 =====

  /**
   * 打开版本历史弹窗（v2.17 17.3）：入口在「⋯」菜单，目标 = 指定栏当前笔记。
   * 打开时锁定库与路径（弹窗存活期间切换笔记不影响已打开的列表）。
   */
  private openNoteHistoryDialog(pane: string): void {
    const vaultId: string = this.currentVaultId;
    const relPath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return;
    }
    this.noteHistoryVaultId = vaultId;
    this.noteHistoryRelPath = relPath;
    this.noteHistoryCtl = new CustomDialogController({
      builder: NoteHistoryDialog({
        noteName: noteDisplayNameOfPath(relPath),
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        loadEntries: (): NoteHistoryEntry[] => this.reloadNoteHistoryEntries(),
        readSnapshot: (entry: NoteHistoryEntry): string => this.readNoteHistorySnapshot(entry),
        entryMatchesCurrent: (entry: NoteHistoryEntry): boolean => this.noteHistoryMatchesCurrent(entry),
        loadCurrentWordCount: (): number => countNonWhitespace(this.noteHistoryCurrentContent()),
        onRestore: (entry: NoteHistoryEntry): Promise<boolean> => this.restoreNoteHistoryEntry(entry),
        onDeleteSnapshot: (entry: NoteHistoryEntry): Promise<boolean> => this.deleteNoteHistoryEntry(entry),
        onSaveCurrent: (): Promise<boolean> => this.saveCurrentNoteHistory(),
        notifyFailure: (message: string): void => {
          promptAction.showToast({ message: message });
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.noteHistoryCtl.open();
  }

  // ===== v2.65 格式检查（lint，实时）：编辑时自动扫描，状态栏轻量提示 =====

  /** 结果归属键：库 + 笔记相对路径；库或路径变化即视为旧结果，不参与展示。 */
  private noteLintKeyOf(vaultId: string, relPath: string): string {
    return vaultId + '\n' + relPath;
  }

  private clearNoteLintTimer(pane: string): void {
    if (pane === 'right') {
      if (this.rightLintTimer !== -1) {
        clearTimeout(this.rightLintTimer);
        this.rightLintTimer = -1;
      }
      return;
    }
    if (this.leftLintTimer !== -1) {
      clearTimeout(this.leftLintTimer);
      this.leftLintTimer = -1;
    }
  }

  /** 该栏正在显示的笔记的问题数；-1 = 尚无结果 / 空栏 / 结果属于其他笔记。 */
  private noteLintCountForPane(pane: string): number {
    const vaultId: string = this.currentVaultId;
    const relPath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return -1;
    }
    const key: string = this.noteLintKeyOf(vaultId, relPath);
    if (pane === 'right') {
      return this.rightLintKey === key ? this.rightLintCount : -1;
    }
    return this.leftLintKey === key ? this.leftLintCount : -1;
  }

  private activeLintCount(): number {
    return this.noteLintCountForPane(this.activePane === 'right' ? 'right' : 'left');
  }

  private activeLintLabel(): string {
    const count: number = this.activeLintCount();
    return count > 0 ? count.toString() + ' 处格式问题' : '格式正常';
  }

  private activeLintA11y(): string {
    const count: number = this.activeLintCount();
    return count > 0 ? '格式检查发现 ' + count.toString() + ' 处问题，点击查看明细' : '格式正常';
  }

  /**
   * 记下一份正文的扫描结果（加载 / 预览回写 / 双栏镜像已有正文时调用，免去再向编辑器取一次）。
   * 只保存问题数量，明细留给弹窗现算；扫描异常静默置为「无结果」，不打扰编辑。
   */
  private applyNoteLintContent(pane: string, vaultId: string, relPath: string, content: string): void {
    this.clearNoteLintTimer(pane);
    let count: number = -1;
    try {
      const access: VaultAccess = VaultRegistry.get().accessFor(vaultId);
      const report: NoteLintReport = NoteLint.scan(content, relPath,
        (vaultPath: string): boolean => access.exists(vaultPath));
      count = report.issues.length;
    } catch (error) {
      count = -1;
    }
    const key: string = this.noteLintKeyOf(vaultId, relPath);
    if (pane === 'right') {
      this.rightLintSeq += 1;
      this.rightLintKey = key;
      this.rightLintCount = count;
    } else {
      this.leftLintSeq += 1;
      this.leftLintKey = key;
      this.leftLintCount = count;
    }
  }

  /**
   * 编辑器 onChange 后调用：本次自动保存 / 预览更新已各自防抖，这里等它们排队后再取最新正文重扫。
   * 计时器只保留最后一个；真正扫描时再校验库 / 路径 / 请求代次，过期结果直接丢弃。
   */
  private scheduleNoteLint(pane: string): void {
    this.clearNoteLintTimer(pane);
    const vaultId: string = this.currentVaultId;
    const relPath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return;
    }
    const bridge: EditorBridge = this.editorBridgeForPane(pane);
    if (!bridge.ready) {
      return;
    }
    if (pane === 'right') {
      this.rightLintTimer = setTimeout((): void => {
        this.rightLintTimer = -1;
        void this.runNoteLint('right');
      }, 200);
      return;
    }
    this.leftLintTimer = setTimeout((): void => {
      this.leftLintTimer = -1;
      void this.runNoteLint('left');
    }, 200);
  }

  private async runNoteLint(pane: string): Promise<void> {
    const vaultId: string = this.currentVaultId;
    const relPath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return;
    }
    if (pane === 'right') {
      this.rightLintSeq += 1;
    } else {
      this.leftLintSeq += 1;
    }
    const seq: number = pane === 'right' ? this.rightLintSeq : this.leftLintSeq;
    const bridge: EditorBridge = this.editorBridgeForPane(pane);
    if (!bridge.ready) {
      return;
    }
    let content: string = '';
    try {
      content = await bridge.getContent();
    } catch (error) {
      return;
    }
    if (this.currentVaultId !== vaultId || this.paneFilePath(pane) !== relPath) {
      return;
    }
    if ((pane === 'right' ? this.rightLintSeq : this.leftLintSeq) !== seq) {
      return;
    }
    this.applyNoteLintContent(pane, vaultId, relPath, content);
  }

  /**
   * 打开格式问题明细弹窗（v2.65 65.2）：入口是状态栏的「N 处格式问题」，目标 = 激活栏当前笔记。
   * 打开时锁定库 / 路径 / 所在栏（弹窗存活期间切换笔记不影响已打开的明细目标）。
   */
  private openNoteLintDialog(pane: string): void {
    const vaultId: string = this.currentVaultId;
    const relPath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return;
    }
    this.noteLintVaultId = vaultId;
    this.noteLintRelPath = relPath;
    this.noteLintPane = pane;
    this.noteLintCtl = new CustomDialogController({
      builder: NoteLintDialog({
        noteName: noteDisplayNameOfPath(relPath),
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        loadReport: (): Promise<NoteLintReport> => this.buildNoteLintReport(),
        notifyFailure: (message: string): void => {
          promptAction.showToast({ message: message });
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.noteLintCtl.open();
  }

  /**
   * 格式检查内容源：所在栏仍显示锁定笔记且编辑器 bridge 就绪 → 取编辑器当前内容（含未保存修改）；
   * 否则读盘兜底。只读扫描，不写任何文件（硬约束 15 只读不涉及写入）。
   */
  private async buildNoteLintReport(): Promise<NoteLintReport> {
    const vaultId: string = this.noteLintVaultId;
    const relPath: string = this.noteLintRelPath;
    const pane: string = this.noteLintPane;
    if (vaultId.length === 0 || relPath.length === 0) {
      throw new Error('note lint target missing');
    }
    const bridge: EditorBridge = this.editorBridgeForPane(pane);
    const panePath: string = pane === 'right' ? this.rightFilePath : this.currentFilePath;
    let content: string = '';
    if (bridge.ready && panePath === relPath && this.currentVaultId === vaultId) {
      content = await bridge.getContent();
    } else {
      content = NoteService.readNote(VaultRegistry.get(), vaultId, relPath);
    }
    const access: VaultAccess = VaultRegistry.get().accessFor(vaultId);
    return NoteLint.scan(content, relPath, (vaultPath: string): boolean => access.exists(vaultPath));
  }

  /** 弹窗列表数据源：刷新「与当前一致」比对基线后读历史列表（倒序）。 */
  private reloadNoteHistoryEntries(): NoteHistoryEntry[] {
    if (this.noteHistoryVaultId.length === 0 || this.noteHistoryRelPath.length === 0) {
      return [];
    }
    this.noteHistoryCompareBase = this.noteHistoryCurrentContent();
    this.noteHistorySnapshotCache = new Map();
    return NoteHistoryService.list(VaultRegistry.get(), this.noteHistoryVaultId, this.noteHistoryRelPath);
  }

  /** 「与当前一致」基线：优先最近保存会话基线（编辑器在途内容已含），读盘兜底。 */
  private noteHistoryCurrentContent(): string {
    const session: EditorNoteSession | null = this.noteHistoryRelPath === this.rightFilePath
      ? this.rightSession : this.leftSession;
    if (session !== null && session.isFor(this.noteHistoryVaultId, this.noteHistoryRelPath)) {
      return session.baseline;
    }
    return NoteService.readNote(VaultRegistry.get(), this.noteHistoryVaultId, this.noteHistoryRelPath);
  }

  /** 行内「与当前一致」判定：字数粗筛 + 快照正文细比（缓存，避免逐行渲染反复读文件）。 */
  private noteHistoryMatchesCurrent(entry: NoteHistoryEntry): boolean {
    if (this.noteHistoryCompareBase.length === 0) {
      return false;
    }
    if (entry.wordCount !== countNonWhitespace(this.noteHistoryCompareBase)) {
      return false;
    }
    const cached: string | undefined = this.noteHistorySnapshotCache.get(entry.id);
    if (cached !== undefined) {
      return cached === this.noteHistoryCompareBase;
    }
    let text: string = '';
    try {
      text = NoteHistoryService.readSnapshot(VaultRegistry.get(), this.noteHistoryVaultId,
        this.noteHistoryRelPath, entry.id);
    } catch (error) {
      return false;
    }
    this.noteHistorySnapshotCache.set(entry.id, text);
    return text === this.noteHistoryCompareBase;
  }

  private readNoteHistorySnapshot(entry: NoteHistoryEntry): string {
    return NoteHistoryService.readSnapshot(VaultRegistry.get(), this.noteHistoryVaultId,
      this.noteHistoryRelPath, entry.id);
  }

  /**
   * 恢复所选版本（v2.17 §17.3 需求链）：先把在途编辑落盘 → 恢复前自动留档当前内容
   * （pre_restore，不节流）→ AtomicFile 写目标版本 → 刷新打开该笔记的栏 → toast。
   * 写入走 NoteService.saveNote（统一库访问层 + 原子写，硬约束 14 / 15）。
   */
  private async restoreNoteHistoryEntry(entry: NoteHistoryEntry): Promise<boolean> {
    const vaultId: string = this.noteHistoryVaultId;
    const relPath: string = this.noteHistoryRelPath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    let target: string = '';
    try {
      target = NoteHistoryService.readSnapshot(VaultRegistry.get(), vaultId, relPath, entry.id);
    } catch (error) {
      return false;
    }
    try {
      if (!await this.flushWorkspaceSaves()) {
        return false;
      }
      const currentText: string = NoteService.readNote(VaultRegistry.get(), vaultId, relPath);
      if (currentText === target) {
        promptAction.showToast({ message: '所选版本与当前内容一致' });
        return true;
      }
      if (currentText.length > 0) {
        await NoteHistoryService.saveSnapshot(VaultRegistry.get(), vaultId, relPath,
          currentText, 'pre_restore');
      }
      await NoteService.saveNote(VaultRegistry.get(), vaultId, relPath, target, null);
      if (relPath === this.currentFilePath) {
        await this.readAndPush(relPath);
      } else if (relPath === this.rightFilePath) {
        await this.readRightAndPush(relPath);
      }
      promptAction.showToast({ message: '已恢复到所选版本，原内容已自动留档' });
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, '恢复历史版本失败 code=%{public}d message=%{public}s',
        err.code, err.message);
      return false;
    }
  }

  /** 「保存当前版本」（manual 来源，不节流）：先落盘在途编辑再留档。 */
  private async saveCurrentNoteHistory(): Promise<boolean> {
    const vaultId: string = this.noteHistoryVaultId;
    const relPath: string = this.noteHistoryRelPath;
    if (vaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    try {
      if (!await this.flushWorkspaceSaves()) {
        return false;
      }
      const text: string = NoteService.readNote(VaultRegistry.get(), vaultId, relPath);
      // v2.63：同内容去重时服务只推进最新条目的保存时间，toast 区分两种结果。
      const saveResult: NoteHistorySaveResult = await NoteHistoryService.saveSnapshot(
        VaultRegistry.get(), vaultId, relPath, text, 'manual');
      promptAction.showToast({
        message: saveResult === 'deduped' ? '内容与最新版本一致，已更新保存时间' : '已保存当前版本'
      });
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, '手动历史留档失败 code=%{public}d message=%{public}s',
        err.code, err.message);
      return false;
    }
  }

  private async deleteNoteHistoryEntry(entry: NoteHistoryEntry): Promise<boolean> {
    try {
      return await NoteHistoryService.deleteSnapshot(VaultRegistry.get(), this.noteHistoryVaultId,
        this.noteHistoryRelPath, entry.id);
    } catch (error) {
      return false;
    }
  }

  /** 回收站视图「永久删除」（47.3）：确认弹窗即唯一保护，确认后真删，不进撤销。 */
  private openPurgeTrashDialog(relPath: string): void {    const display: string = noteDisplayNameOfPath(relPath);
    const slash: number = relPath.lastIndexOf('/');
    const origin: string = slash >= 0 ? relPath.substring(0, slash) : '根目录';
    this.purgeTrashCtl = new CustomDialogController({
      builder: PurgeTrashDialog({
        noteName: display,
        origin: origin,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => {
          void this.doPurgeFromTrash(relPath);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.purgeTrashCtl.open();
  }

  private async doPurgeFromTrash(relPath: string): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    const display: string = relPath.substring(relPath.lastIndexOf('/') + 1);
    try {
      await TrashService.purge(VaultRegistry.get(), this.currentVaultId, relPath);
      this.trashSeq++;
      // 97.3：永久删除后清理收藏关系（trash relPath 与原库路径同镜像，可直接匹配；
      // 补齐 v1.55 55.3 登记的收藏空操作遗留）。
      this.ensureFavoriteStore();
      (this.favoriteStore as FavoriteStore).removePaths(this.currentVaultId, [relPath]);
      // v2.76：永久删除同步清理稍后再看脏项。
      this.ensureLaterStore();
      if ((this.laterStore as ContinueLaterStore).removeForPath(this.currentVaultId, relPath, true)) {
        this.refreshLaterPaths();
      }
      // v2.17：永久删除 → 历史一并清除（回收站移动/恢复不动历史，路径未变）。
      void NoteHistoryService.discardPath(VaultRegistry.get(), this.currentVaultId, relPath, false)
        .catch((error: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, '永久删除后历史清理失败 code=%{public}d', error.code);
        });
      promptAction.showToast({ message: '已永久删除：' + display });
    } catch (error) {
      const err = error as BusinessError;
      const code: number = typeof err.code === 'number' ? err.code : -1;
      const reason: string = err.message ?? '原因未确定';
      this.showFailureFeedback('file', 'purge_trash', 'unknown', 'status_unknown', 'check_status',
        reason, code, reason);
    }
  }

  /**
   * 「清空回收站」（55.1/55.2）：入口在回收站展开时的底部操作行。
   * 快照在**打开弹窗那一刻**取（55.5：打开期间新进回收站的笔记不在本次范围）；
   * 确认弹窗是唯一保护 —— 确认后逐条永久删除，不进撤销（与 v1.47 单条口径一致）。
   */
  private openEmptyTrashDialog(): void {
    if (this.currentVaultId.length === 0) {
      return;
    }
    const items: TrashItem[] = TrashService.list(VaultRegistry.get(), this.currentVaultId);
    if (items.length === 0) {
      return;
    }
    const relPaths: string[] = items.map((item: TrashItem): string => item.relPath);
    const titles: string[] = items.slice(0, 3).map((item: TrashItem): string => noteDisplayName(item.name));
    // 库名 = 目录名 = 显示名（Vault.ets：显示名与目录名不分离），即当前库 id。
    const vaultName: string = this.currentVaultId;
    this.purgeAllTrashCtl = new CustomDialogController({
      builder: PurgeTrashDialog({
        emptyAll: true,
        vaultName: vaultName,
        emptyCount: items.length,
        emptyTitles: titles,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => {
          void this.doEmptyTrash(relPaths);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.purgeAllTrashCtl.open();
  }

  /**
   * 确认清空后执行（55.3/55.4）：范围固定为弹窗打开时的快照；任一条失败不回滚
   * 已成功的，失败条目保留在回收站；toast 按成功 / 部分失败分流。
   */
  private async doEmptyTrash(relPaths: string[]): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    const outcome: PurgeAllOutcome = await TrashService.purgeAll(VaultRegistry.get(),
      this.currentVaultId, relPaths);
    this.refreshFileTree();
    this.trashSeq++;
    // 97.3：清空成功的条目同步移出收藏（失败条目仍在回收站，关系保留待恢复）。
    if (outcome.succeeded.length > 0) {
      this.ensureFavoriteStore();
      (this.favoriteStore as FavoriteStore).removePaths(this.currentVaultId, outcome.succeeded);
      // v2.76：清空成功条目同步移出稍后再看。
      this.ensureLaterStore();
      if ((this.laterStore as ContinueLaterStore).removePaths(this.currentVaultId, outcome.succeeded)) {
        this.refreshLaterPaths();
      }
      // v2.17：清空成功的条目历史一并清除（失败条目仍在回收站，历史保留待恢复）。
      for (let i: number = 0; i < outcome.succeeded.length; i++) {
        void NoteHistoryService.discardPath(VaultRegistry.get(), this.currentVaultId,
          outcome.succeeded[i], false)
          .catch((error: BusinessError): void => {
            hilog.warn(DOMAIN, TAG, '清空回收站后历史清理失败 code=%{public}d', error.code);
          });
      }
    }
    if (outcome.failed.length === 0) {
      promptAction.showToast({ message: '已清空回收站：永久删除 ' + outcome.succeeded.length + ' 篇笔记' });
      return;
    }
    promptAction.showToast({ message: '已永久删除 ' + outcome.succeeded.length + ' 篇，' +
      outcome.failed.length + ' 篇未能删除，可稍后重试' });
  }

  // ===== 1.6 左滑三档：重命名 / 移动 =====

  /**
   * 重命名文件/目录（只改最后一段）。正在编辑的文件被改名 → 指针跟着走
   * （内容不动、只换标题；后续自动保存写到新路径）；父目录被改名 → 前缀替换。
   */
  private async doRenamePath(relPath: string, isDir: boolean, newName: string): Promise<void> {
    if (this.currentVaultId.length === 0) {
      return;
    }
    try {
      if (!await this.flushWorkspaceSaves()) {
        return;
      }
      const previousCurrent: string = this.currentFilePath;
      const mutation: NotePathMutationResult = await NoteService.renamePath(VaultRegistry.get(),
        this.currentVaultId, relPath, newName, isDir);
      // v2.82 82.3：改名成功后路径已变，不再按空一键笔记清理（用户显式保留）。
      this.forgetQuickNotePath(relPath);
      this.ensureRecentOpenStore();
      (this.recentOpenStore as RecentOpenStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      // 97.3（54.3 口径）：改名后收藏关系跟随新路径（与 Pin 陈旧条目口径 50.4 有意不同）。
      this.ensureFavoriteStore();
      (this.favoriteStore as FavoriteStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      // v2.76：稍后再看随改名 / 移动更新到新路径（同收藏 retarget 口径）。
      this.ensureLaterStore();
      (this.laterStore as ContinueLaterStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      this.refreshLaterPaths();
      // v2.17：历史快照跟随新路径（同收藏 retarget 口径；目标已有历史由服务层合并）。
      void NoteHistoryService.retarget(VaultRegistry.get(), this.currentVaultId,
        relPath, mutation.path, isDir)
        .catch((error: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, '改名后历史跟随失败 code=%{public}d', error.code);
        });
      this.retargetCurrent(relPath, mutation.path, isDir);
      this.retargetRight(relPath, mutation.path, isDir);
      this.refreshFileTree();
      let reloaded: boolean = false;
      if (this.currentFilePath !== previousCurrent ||
        mutation.referenceUpdates.updatedPaths.indexOf(this.currentFilePath) >= 0) {
        await this.readAndPush(this.currentFilePath);
        reloaded = true;
      }
      if (!reloaded) {
        await this.updatePreviewFromEditor(true);
      }
      this.showReferenceUpdateFailures(mutation.referenceUpdates);
    } catch (error) {
      this.toastRegistryError('重命名失败', error, 'file', 'rename');
    }
  }

  /**
   * 移动文件/目录到目标目录；revealPath 展开新位置的父目录，移完立刻看得见。
   * v1.71 起返回实际落地路径：'' = 失败 / 前置拦截；等于原路径 = no-op（目标即当前位置）。
   */
  private async doMovePath(relPath: string, isDir: boolean, destDir: string): Promise<string> {
    if (this.currentVaultId.length === 0) {
      return '';
    }
    try {
      if (!await this.flushWorkspaceSaves()) {
        return '';
      }
      const previousCurrent: string = this.currentFilePath;
      const mutation: NotePathMutationResult = await NoteService.movePath(VaultRegistry.get(),
        this.currentVaultId, relPath, destDir, isDir);
      // v2.82 82.3：移动成功后路径已变，不再按空一键笔记清理。
      this.forgetQuickNotePath(relPath);
      this.ensureRecentOpenStore();
      (this.recentOpenStore as RecentOpenStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      // 97.3（54.3 口径）：移动后收藏关系跟随新路径。
      this.ensureFavoriteStore();
      (this.favoriteStore as FavoriteStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      // v2.76：稍后再看随改名 / 移动更新到新路径（同收藏 retarget 口径）。
      this.ensureLaterStore();
      (this.laterStore as ContinueLaterStore).retarget(this.currentVaultId, relPath, mutation.path, isDir);
      this.refreshLaterPaths();
      // v2.17：历史快照跟随新路径（同收藏 retarget 口径；目标已有历史由服务层合并）。
      void NoteHistoryService.retarget(VaultRegistry.get(), this.currentVaultId,
        relPath, mutation.path, isDir)
        .catch((error: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, '移动后历史跟随失败 code=%{public}d', error.code);
        });
      this.retargetCurrent(relPath, mutation.path, isDir);
      this.retargetRight(relPath, mutation.path, isDir);
      this.revealPath = mutation.path;
      this.refreshFileTree();
      let reloaded: boolean = false;
      if (this.currentFilePath !== previousCurrent ||
        mutation.referenceUpdates.updatedPaths.indexOf(this.currentFilePath) >= 0) {
        await this.readAndPush(this.currentFilePath);
        reloaded = true;
      }
      if (!reloaded) {
        await this.updatePreviewFromEditor(true);
      }
      this.showReferenceUpdateFailures(mutation.referenceUpdates);
      return mutation.path;
    } catch (error) {
      this.toastRegistryError('移动失败', error, 'file', 'move');
      return '';
    }
  }

  /**
   * v1.71 拖拽移动的完成反馈（71.3）：目标重名沿用加后缀不覆盖策略，toast 点名实际新路径；
   * no-op（拖回原目录）与失败不提示。「移动」对话框路径保持原静默行为（reveal 已可见）。
   */
  private async doDragMovePath(relPath: string, isDir: boolean, destDir: string): Promise<void> {
    const name: string = relPath.substring(relPath.lastIndexOf('/') + 1);
    const expected: string = destDir.length > 0 ? destDir + '/' + name : name;
    const actual: string = await this.doMovePath(relPath, isDir, destDir);
    if (actual.length === 0 || actual === relPath) {
      return;
    }
    promptAction.showToast({
      message: actual === expected ? '已移动到「' + actual + '」' : '目标已有同名，已移动为「' + actual + '」'
    });
  }

  /** v1.71 主树拖起时记录会话源（71.2）：仅笔记进栏打开，文件夹拖拽不启用栏落点。 */
  private onTreeDragStart(relPath: string, isDir: boolean): void {
    this.treeDragPath = relPath;
    this.treeDragIsDir = isDir;
    this.treeDragActive = true;
  }

  private onTreeDragEnd(): void {
    this.treeDragPath = '';
    this.treeDragIsDir = false;
    this.paneDropOver = '';
    this.treeDragActive = false;
  }

  /** v1.71 栏落点门槛（71.2 / 71.3）：拖的是笔记、双栏布局、目标栏可见才响应；单屏不响应栏落点。 */
  private paneAcceptsTreeNoteDrag(pane: string): boolean {
    if (this.treeDragPath.length === 0 || this.treeDragIsDir || this.isSingleScreenLayout()) {
      return false;
    }
    return this.notePaneVisible(pane);
  }

  private onPaneDragEnter(pane: string): void {
    if (this.paneAcceptsTreeNoteDrag(pane)) {
      this.paneDropOver = pane;
    }
  }

  private onPaneDragLeave(pane: string): void {
    if (this.paneDropOver === pane) {
      this.paneDropOver = '';
    }
  }

  /** v1.71 drop 到正文栏 = 在该栏打开这篇笔记（71.2），复用既有栏打开链路并归还焦点。 */
  private onPaneDrop(pane: string): void {
    const relPath: string = this.treeDragPath;
    const accept: boolean = this.paneAcceptsTreeNoteDrag(pane);
    this.paneDropOver = '';
    if (accept && relPath.length > 0) {
      this.onSelectFile(relPath, pane, true);
    }
  }

  private showReferenceUpdateFailures(report: WikiLinkUpdateReport): void {
    if (!report.scanFailed && report.failedPaths.length === 0) {
      return;
    }
    void this.getUIContext().getPromptAction().showDialog({
      title: '目标已移动，双链需检查',
      message: report.scanFailed
        ? '无法读取当前库的 Markdown 文件列表，未能扫描双链；请检查与该目标相关的链接。'
        : '以下笔记需要检查：\n' + report.failedPaths.join('\n'),
      buttons: [{ text: '知道了', color: $r('app.color.text_primary') }]
    });
  }

  /**
   * 改名/移动后把 currentFilePath 指到新路径（文件 = 等值替换；目录 = 前缀替换）。
   * 只处理「正在编辑的正是被改的文件或其子孙」的情况，其他不动。
   */
  private retargetCurrent(oldRel: string, newRel: string, isDir: boolean): void {
    if (this.currentFilePath.length === 0 || oldRel === newRel) {
      return;
    }
    if (!isDir) {
      if (this.currentFilePath === oldRel) {
        this.resetSaveFeedback();
        this.currentFilePath = newRel;
        this.scheduleNoteLint('left');
      }
      return;
    }
    if (this.currentFilePath === oldRel || this.currentFilePath.startsWith(oldRel + '/')) {
      this.resetSaveFeedback();
      this.currentFilePath = newRel + this.currentFilePath.substring(oldRel.length);
      this.scheduleNoteLint('left');
    }
  }

  private retargetRight(oldRel: string, newRel: string, isDir: boolean): void {
    if (this.rightFilePath.length === 0 || oldRel === newRel) {
      return;
    }
    if (!isDir) {
      if (this.rightFilePath === oldRel) {
        this.resetSaveFeedback();
        this.rightFilePath = newRel;
        this.scheduleNoteLint('right');
      }
      return;
    }
    if (this.rightFilePath === oldRel || this.rightFilePath.startsWith(oldRel + '/')) {
      this.resetSaveFeedback();
      this.rightFilePath = newRel + this.rightFilePath.substring(oldRel.length);
      this.scheduleNoteLint('right');
    }
  }

  // ===== 对话框拉起（每次新建 controller 传新鲜参数） =====

  /**
   * 拉起新建库对话框。preselect 用于云同步页「新建云空间库」预选云空间；
   * 库管理页常规入口不传（默认本机）。特性关时 showStorageChoice=false，对话框回退旧形态。
   */
  private openCreateDialog(preselect?: CloudStorageChoice): void {
    this.createDialogCtl = new CustomDialogController({
      builder: CreateVaultDialog({
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        showStorageChoice: this.cloudFeatureOn,
        cloudOptionEnabled: this.cloudFeatureOn && cloudStorageOptionEnabled(),
        initialStorage: preselect !== undefined ? preselect : CLOUD_STORAGE_LOCAL,
        onConfirm: (name: string, storage: CloudStorageChoice): void => {
          this.doCreateVault(name, storage);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.createDialogCtl.open();
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // v1.68 拆分：分享域子组件放最底层——长图捕获层在其 build 内部，被下方不透明
      // 工作区完全遮住，挂载/卸载不再闪到笔记页；组件截图只截目标自身内容，
      // 遮住它的兄弟节点不会进入快照（见 api_notes.md）。
      ShareFlowPanel({
        currentVaultId: this.currentVaultId,
        topView: this.topView,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onApiReady: (api: ShareFlowApi): void => {
          this.shareFlowApi = api;
        },
        activeFilePath: (): string => {
          return this.activeFilePath();
        },
        editorBridgeForPath: (path: string): EditorBridge => {
          return this.editorBridgeForPath(path);
        },
        isSingleScreenLayout: (): boolean => {
          return this.isSingleScreenLayout();
        },
        activeSharePaneWidthVp: (): number => {
          return this.activeSharePaneWidthVp();
        },
        shareLayoutWidthVp: (widthId: string, paneWidthVp: number): number => {
          return shareLayoutWidthVp(widthId, paneWidthVp);
        },
        readVaultAsset: (relPath: string): string => {
          return this.readVaultAsset(relPath);
        },
        saveShareNoteToVault: (vaultId: string, target: string): Promise<boolean> => {
          return this.finishSaveShareNote(vaultId, target);
        },
        refreshVaultManagerShareSummaries: (): void => {
          this.refreshVaultManagerShareSummaries();
        }
      })
      Column() {
        this.NoteWorkspaceShell()
      }
        .width('100%')
        .height('100%')
        .visibility(this.topView === 'note' ? Visibility.Visible : Visibility.Hidden)
        // v2.26 AL-06：常驻工作区不卸载（保 Web 挂载，硬约束 8），visibility 切换不触发 transition，
        // 故用纯 opacity 隐式动画做淡入淡出；首屏就绪前 duration 0 不空跑。
        .opacity(this.topView === 'note' ? 1 : 0)
        .animation(this.topViewMotionParams())

      if (this.topView === 'graph') {
        // v2.13 13.10：图谱页自带深空底与自绘顶栏，绕过 Appbar 全屏沉浸。
        Column() {
          this.GraphPane()
        }
        .width('100%')
        .height('100%')
        // v2.26 AL-06/AL-07：if/else 增删组件，纯淡入淡出 + 弹簧，无平移/位移。
        .transition(Motion.fadeTransition)
      } else if (this.topView === 'todo') {
        // v2.74：全库待办独立页绕过 Appbar（页头含返回 / 库名 / 刷新，由 TodoPage 自绘并处理安全区）。
        Column() {
          this.TodoPane()
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_page'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .transition(Motion.fadeTransition)
      } else if (this.topView === 'continue') {
        // v2.76：继续写工作台独立页绕过 Appbar（自绘页头与安全区；工作区保持挂载不卸载）。
        Column() {
          this.ContinuePane()
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_page'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .transition(Motion.fadeTransition)
      } else if (this.topView !== 'note') {
        Column() {
          this.Appbar()
          // 次级页面覆盖在工作区上方，工作区 Web 编辑器保持挂载。
          Stack({ alignContent: Alignment.Bottom }) {
            if (this.topView === 'vaults') {
              this.ManagerView()
            } else if (this.topView === 'history') {
              ReleaseHistoryView()
            } else if (this.topView === 'settings') {
              this.SettingsPane()
            } else if (this.topView === 'agent') {
              this.AgentPane()
            } else if (this.topView === 'gitsync') {
              this.GitSyncPane()
            } else if (this.topView === 'cloudsync') {
              this.CloudSyncPane()
            } else if (this.topView === 'stats') {
              this.StatsPane()
            }
            if (this.undoVisible) {
              WorkspaceUndoBar({
                message: this.undoMsg,
                tableUndoAvailable: this.tableEditUndoState !== null,
                trashUndoAvailable: this.undoSnap !== null,
                onUndoTableEdit: (): void => { void this.undoTableEdit(); },
                onUndoTrashRestore: (): void => { void this.undoTrashRestore(); }
              })
            }
          }
          .layoutWeight(1)
          .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_page'))
        // v2.34 34.1：次级页表面延伸进状态栏铺色；顶部由 Appbar 的 statusBarClearanceVp 避让。
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        // v2.26 AL-06/AL-07：次级页 if/else 增删，纯淡入淡出 + 弹簧，无平移/位移。
        .transition(Motion.fadeTransition)
      }
      if (this.quickSwitchOpen && this.topView === 'note') {
        QuickSwitcher({
          filePaths: this.quickSwitchFiles,
          recentPaths: this.recentOpenPaths,
          singleScreen: this.isSingleScreenLayout(),
          windowWidthVp: this.windowWidthVp,
          windowHeightVp: this.windowHeightVp,
          vaultCount: this.vaults.length,
          currentVaultId: this.currentVaultId,
          searchContent: (query: string,
            onProgress: (completed: number, total: number) => void): Promise<SearchOutcome> => {
            return FullTextSearchService.searchDetailed(
              VaultRegistry.get(), this.currentVaultId, query, onProgress);
          },
          searchAllVaults: (query: string, mode: string,
            onVaultStart: (vaultName: string) => void): Promise<CrossVaultSearchOutcome> => {
            return CrossVaultSearchService.run(VaultRegistry.get(), this.vaults,
              this.currentVaultId, query, mode, onVaultStart);
          },
          // v2.15 15.4：文搜图检索当前库（scope=vaultId，不做跨库）。
          searchImages: (query: string): Promise<VisionImageHit[]> => {
            return this.searchVaultImages(query);
          },
          cancelAllVaultSearch: (): void => {
            CrossVaultSearchService.cancel();
          },
          onSelect: (vaultId: string, relPath: string): void => {
            void this.selectQuickSwitchFile(vaultId, relPath);
          },
          onClose: (): void => {
            this.quickSwitchOpen = false;
          }
        })
          .width('100%')
          .height('100%')
      }
      // v1.41 启动页品牌遮罩：常驻挂载，ready 后组件内部 240ms 淡出并隐藏。
      // v2.43：冷启动点击跳过即提前挂载工作区 Web（mountWorkspaceWebs 幂等，
      // 自然淡出路径不触发该回调，延迟挂载对未点击用户零变化）。
      StartupMask({
        ready: this.workspaceInitialRenderReady,
        onColdStartSkip: (): void => { this.mountWorkspaceWebs(); }
      })
      // v1.65 65.2：屏保 / 台历覆盖层。条件渲染，退出即销毁并清理全部定时器 / 循环。
      if (this.screenSaverOpen) {
        StartupMask({
          ready: false,
          screenSaver: true,
          quoteIntervalMs: this.screenSaverIntervalMs,
          onExit: (): void => { this.closeScreenSaver(); }
        })
      }
      // v2.68 BB-02：有条件挂载，关闭即销毁；在任意视图与屏保之上查看，不拥有持久化状态。
      if (this.keyboardShortcutsOpen) {
        KeyboardShortcutsSheet({
          singleScreenLayout: this.isSingleScreenLayout(),
          onClose: (): void => { this.keyboardShortcutsOpen = false; }
        })
          .width('100%')
          .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    // 页面底色双向延伸到系统安全区：v1.57 底部手势条；v2.34 34.1 顶部状态栏融合。
    // 仅延伸渲染边界铺底色，交互控件由各表面按 statusBarClearanceVp / navClearanceVp 显式避让。
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.recordFormatWindowArea(newArea);
    })
    // v2.68 BB-02：全局导航键只走原生挂载链，编辑与历史键留在各 Web 编辑器内部。
    .keyboardShortcut('/', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('shortcuts');
    })
    .keyboardShortcut('n', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('new-note');
    })
    .keyboardShortcut('p', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('quick-switch');
    })
    .keyboardShortcut('\\', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('toggle-reference');
    })
    .keyboardShortcut('l', [ModifierKey.CTRL, ModifierKey.SHIFT], (): void => {
      this.handleGlobalKeyboardShortcut('toggle-sidebar');
    })
    .keyboardShortcut('1', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('focus-left');
    })
    .keyboardShortcut('2', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('focus-right');
    })
    .keyboardShortcut(',', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('open-settings');
    })
    .keyboardShortcut('e', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('toggle-editing');
    })
    .keyboardShortcut('=', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('zoom-in');
    })
    .keyboardShortcut('-', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('zoom-out');
    })
    .keyboardShortcut('0', [ModifierKey.CTRL], (): void => {
      this.handleGlobalKeyboardShortcut('zoom-reset');
    })
    .onKeyEvent((event: KeyEvent): boolean => {
      return this.handleRootKeyEvent(event);
    })
  }

  /** v1.56 56.2：@Watch 入口（热启动 / 冷启动晚到的分享载荷）。 */
  private onIncomingShareChanged(): void {
    if (this.incomingShareJson.length > 0) {
      setTimeout((): void => {
        this.shareFlowApi?.consumeIncomingShare();
      }, 0);
    }
  }

  /** v2.0 2.0.2：@Watch 入口（热启动 / 冷启动晚到的快捷方式动作）。 */
  private onLaunchShortcutChanged(): void {
    if (this.launchShortcutJson.length > 0) {
      setTimeout((): void => {
        this.consumeLaunchShortcut();
      }, 0);
    }
  }

  /**
   * v2.0 2.0.2：消费静态快捷方式动作。先取值并清空键防重复，再回笔记主视图
   * （关屏保 / 次级视图回落 / 关抽屉与更多菜单），最后按动作打开对应入口：
   * new_note → 新建笔记对话框（与侧栏「＋」同链）、search → 快切搜索
   * （与侧栏搜索同链）。载荷不合法（脏数据）静默忽略，不打断当前界面。
   */
  private consumeLaunchShortcut(): void {
    const raw: string = AppStorage.get<string>(LaunchShortcutService.STORAGE_KEY) ?? '';
    AppStorage.setOrCreate(LaunchShortcutService.STORAGE_KEY, '');
    if (raw.length === 0) {
      return;
    }
    let payload: LaunchShortcutPayload | null = null;
    try {
      payload = JSON.parse(raw) as LaunchShortcutPayload;
    } catch (_error) {
      payload = null;
    }
    if (payload === null || !LaunchShortcutService.isValidPayload(payload)) {
      hilog.warn(DOMAIN, TAG, '%{public}s', '忽略非法的快捷方式载荷');
      return;
    }
    const action: string = payload.action;
    hilog.info(DOMAIN, TAG, '消费静态快捷方式动作 action=%{public}s', action);
    if (this.screenSaverOpen) {
      this.closeScreenSaver();
    }
    if (this.topView !== 'note') {
      this.topView = 'note';
    }
    this.closeNoteNavigation();
    this.drawerOpen = false;
    this.moreMenuOpen = false;
    if (action === LaunchShortcutService.ACTION_NEW_NOTE) {
      this.openCreateNoteDialog();
    } else if (action === LaunchShortcutService.ACTION_SEARCH) {
      this.openQuickSwitcher();
    }
  }

  /**
   * 打开新建（笔记 / 文件夹）对话框。
   * @param initialDir 预选目录：目录行 + 按钮入口传点击的目录；空串 = 目录树头部「＋」入口，
   *        **固定为 vault 根目录**（2026-10-18 用户拍板：移除底部「新建笔记」按钮，头部「＋」
   *        作为根目录创建入口，与文件夹行尾「＋」（指定目录）两级入口一致，不再记忆上次目录）。
   */
  private openCreateNoteDialog(initialDir: string = '', targetPane: string = 'left'): void {
    // 目录选择器的候选：全量目录（不受展开状态影响）
    let dirs: string[] = [];
    try {
      dirs = FileTree.allDirsOf(VaultRegistry.get().accessFor(this.currentVaultId));
    } catch (_error) {
      hilog.warn(0x0001, 'Index', '列目录失败');
      dirs = [];
    }
    this.createNoteCtl = new CustomDialogController({
      builder: CreateNoteDialog({
        vaultId: this.currentVaultId,
        dirs: dirs,
        initialDir: initialDir,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (rawName: string, createType: string): void => {
          // 2026-10-18 方案 A：对话框内「笔记 / 文件夹」切换，落到不同的创建方法
          if (createType === 'folder') {
            this.doCreateFolder(rawName);
          } else {
            this.doCreateNote(rawName, targetPane);
          }
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.createNoteCtl.open();
  }

  /**
   * 打开删除确认框（1.6 左滑操作条的「删除」按钮；2026-10-18 方案 A 起目录/文件共用）。
   * 语义分流（原型 note-del 文案）：文件 → 移入回收站 + 5 秒撤销；目录 → 永久删除确认。
   */
  private openDeletePathDialog(relPath: string, isDir: boolean): void {
    this.deletePathCtl = new CustomDialogController({
      builder: DeletePathDialog({
        relPath: relPath,
        isDir: isDir,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => {
          if (isDir) {
            void this.doDeletePath(relPath);
          } else {
            void this.doTrashFile(relPath);
          }
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.deletePathCtl.open();
  }

  /**
   * 打开重命名对话框（1.6 左滑操作条的「重命名」；原型 note-rename / dir-rename）。
   * 文件预填去掉 .md 的名字（确认时 NoteService.renamePath 自动补回）。
   */
  private openRenamePathDialog(relPath: string, isDir: boolean): void {
    const name: string = relPath.substring(relPath.lastIndexOf('/') + 1);
    const initial: string = isDir ? name : noteDisplayName(name);
    this.renamePathCtl = new CustomDialogController({
      builder: RenamePathDialog({
        relPath: relPath,
        isDir: isDir,
        initialName: initial,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (newName: string): void => {
          this.doRenamePath(relPath, isDir, newName);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.renamePathCtl.open();
  }

  /**
   * 打开移动对话框（1.6 左滑操作条的「移动」；原型 note-move / dir-move）。
   * 目录目标：候选目录剔除自身与子孙（移进自己内部 = 目录消失）；文件目标：全量目录。
   */
  private openMovePathDialog(relPath: string, isDir: boolean): void {
    let dirs: string[] = [];
    try {
      const all: string[] = FileTree.allDirsOf(VaultRegistry.get().accessFor(this.currentVaultId));
      if (isDir) {
        for (let i = 0; i < all.length; i++) {
          const d: string = all[i];
          if (d !== relPath && !d.startsWith(relPath + '/')) {
            dirs.push(d);
          }
        }
      } else {
        dirs = all;
      }
    } catch (_error) {
      hilog.warn(DOMAIN, TAG, '列目录失败');
      dirs = [];
    }
    this.movePathCtl = new CustomDialogController({
      builder: MovePathDialog({
        relPath: relPath,
        isDir: isDir,
        dirs: dirs,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (destDir: string): void => {
          this.doMovePath(relPath, isDir, destDir);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.movePathCtl.open();
  }

  private openRenameDialog(id: string): void {
    this.renameDialogCtl = new CustomDialogController({
      builder: RenameVaultDialog({
        initialName: id,
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (name: string): void => {
          this.doRenameVault(id, name);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.renameDialogCtl.open();
  }

  private openDeleteDialog(id: string): void {
    this.deleteDialogCtl = new CustomDialogController({
      builder: DeleteVaultDialog({
        vaultId: id,
        isExternal: this.vaults.some((vault: VaultEntry): boolean =>
          vault.id === id && vault.rootKind === 'external'),
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => {
          void this.doDeleteVault(id);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.deleteDialogCtl.open();
  }

  private openDowngradeDialog(id: string): void {
    const target: VaultEntry | undefined = this.vaults.find((v: VaultEntry): boolean => v.id === id);
    this.downgradeDialogCtl = new CustomDialogController({
      builder: DowngradeVaultDialog({
        vaultId: id,
        remote: target !== undefined && target.remote !== undefined ? target.remote : '',
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (removeGit: boolean): void => {
          void this.doDowngradeVault(id, removeGit);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.downgradeDialogCtl.open();
  }

  private async doDowngradeVault(id: string, removeGit: boolean): Promise<void> {
    try {
      const cleaned: boolean = VaultRegistry.get().downgradeGitVaultToLocal(id, removeGit);
      this.refreshFromRegistry();
      if (cleaned) {
        promptAction.showToast({ message: '已停止同步' });
      } else {
        promptAction.showToast({ message: '已停止同步；本地 Git 历史清理失败，已保留' });
      }
    } catch (error) {
      this.toastRegistryError('停止同步失败', error, 'vault', 'downgrade');
    }
  }

  /** v2.18：打开「恢复同步」确认弹窗（v2.12 软降级库专用）。 */
  private openUpgradeDialog(id: string): void {
    const target: VaultEntry | undefined = this.vaults.find((v: VaultEntry): boolean => v.id === id);
    this.upgradeDialogCtl = new CustomDialogController({
      builder: UpgradeVaultDialog({
        vaultId: id,
        remote: target !== undefined && target.remote !== undefined ? target.remote : '',
        singleScreen: this.isSingleScreenLayout(),
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => {
          void this.doUpgradeVault(id);
        }
      }),
      alignment: this.isSingleScreenLayout() ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.upgradeDialogCtl.open();
  }

  /** v2.18：注册表 type 弹回 'git'；同步入口 / 角标 / 分享远端链接随 type 自动恢复。 */
  private async doUpgradeVault(id: string): Promise<void> {
    try {
      VaultRegistry.get().upgradeLocalVaultToGit(id);
      this.refreshFromRegistry();
      promptAction.showToast({ message: '已恢复同步' });
    } catch (error) {
      this.toastRegistryError('恢复同步失败', error, 'vault', 'upgrade');
    }
  }

  // ===== 视觉构件 =====

  /** 顶栏图标按钮：视觉 22，热区 48（4.x 修正 v0.1 的 32×32 不足）；bgColor 用于按下态底色（v2 #showRef[aria-pressed=true] 的 --blue-soft） */
  @Builder
  IconButton(name: string, color: ResourceColor, onTap: () => void, bgColor: ResourceColor = Color.Transparent) {
    Row() {
      Icon(name, Space.s5, color)
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(bgColor)
    .onClick(onTap)
  }

  @Builder
  NoteNavigationToggleButton() {
    Row() {
      Icon('menu', Space.s5, $r('app.color.text_secondary'))
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(Color.Transparent)
    .focusable(true)
    .id('workspace-navigation-button')
    .accessibilityText('展开或收起笔记列表')
    .onClick((): void => {
      this.onHamburger();
    })
  }

  @Builder
  FocusModeButton() {
    Row() {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，图标名+色必须走 if 分支，不能写成三元实参
      if (this.focused) {
        Icon('columns', Space.s5, $r('app.color.brand'))
      } else {
        Icon('focus', Space.s5, $r('app.color.text_secondary'))
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(this.focused ? $r('app.color.brand_bg') : Color.Transparent)
    .accessibilityText(this.focused ? '退出专注模式' : '进入专注模式')
    .accessibilityTextHint(this.focused ? '恢复目录和参考栏' : '隐藏目录和参考栏，聚焦当前笔记')
    .onClick((): void => {
      this.toggleFocus();
    })
  }

  @Builder
  ReferencePaneButton() {
    Row() {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，选中色必须走 if 分支，不能写成三元实参
      if (this.isReferenceShown()) {
        Icon('columns', Space.s5, $r('app.color.brand'))
      } else {
        Icon('columns', Space.s5, $r('app.color.text_secondary'))
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(this.isReferenceShown() ? $r('app.color.brand_bg') : Color.Transparent)
    .accessibilityText(this.isReferenceShown() ? '关闭双栏' : '打开双栏')
    .accessibilityTextHint('显示或收起右侧参考栏')
    .onClick((): void => {
      this.toggleReference();
    })
  }

  /**
   * v2.82 82.2（D5）：顶栏常驻「新建笔记」按钮，单屏 / 双栏 / 三栏笔记视图都显示，
   * 位置在 WorkspaceLayoutButton / 更多菜单之前。图标用 Icons.ets 既有 `plus`，
   * 热区沿用顶栏 IconButton 的 Size.touch，颜色只用 token；库不可用 / 创建中禁用并说明。
   */
  @Builder
  QuickNoteButton() {
    Row() {
      Icon('plus', Space.s5, $r('app.color.text_secondary'))
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(Color.Transparent)
    .opacity(this.quickNoteBlockedReason().length > 0 || this.quickNoteCreating ? 0.4 : 1)
    .onClick((): void => {
      void this.onQuickNoteTap();
    })
    .id('quick-note-button')
    .accessibilityText('新建笔记')
    .accessibilityTextHint(this.quickNoteButtonHint())
  }

  @Builder
  WorkspaceLayoutButton() {
    if (this.canToggleFocus()) {
      this.FocusModeButton()
    } else if (!this.isSingleScreenLayout()) {
      this.ReferencePaneButton()
    }
  }

  @Builder
  GitAheadBadge() {
    if (this.gitAheadCommitCount > 0) {
      Text(this.gitAheadBadgeLabel())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.on_brand'))
        .padding({ left: Space.s1, right: Space.s1, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.brand'))
    }
  }

  @Builder
  GitSyncButton() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Row() {
        Icon('sync', Space.s5, $r('app.color.text_secondary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Radius.icon)
      this.GitAheadBadge()
    }
    .width(Size.touch)
    .height(Size.touch)
    .onClick((): void => {
      void this.openGitSyncDialog();
    })
    .id('git-sync-button')
    // v1.10 读屏：纯图标按钮补名称与待推送状态
    .accessibilityText('Git 同步')
    .accessibilityTextHint(this.gitAheadCommitCount > 0
      ? '有 ' + this.gitAheadCommitCount.toString() + ' 个提交待推送' : '打开同步窗口')
  }

  private isPaneModeSelected(pane: string, label: string): boolean {
    const editing: boolean = pane === 'right' ? this.rightEditing : this.smMode === 'edit';
    return label === '编辑' ? editing : !editing;
  }

  private simpleWorkspacePane(): string {
    return this.activePane === 'right' ? 'right' : 'left';
  }

  private simplePreviewEditable(pane: string): boolean {
    if (this.experienceMode !== 'simple' || this.vaultSwitchInProgress) {
      return false;
    }
    const sameNote: boolean = this.currentFilePath.length > 0 &&
      this.currentFilePath === this.rightFilePath;
    return !sameNote || this.activePane === pane;
  }

  @Builder
  PaneModeButton(pane: string, label: string) {
    Row() {
      Text(label)
        .fontSize(FontSize.body2)
        .fontWeight(this.isPaneModeSelected(pane, label) ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.isPaneModeSelected(pane, label)
          ? $r('app.color.brand') : $r('app.color.text_secondary'))
    }
    .height(Space.s8)
    .padding({ left: Space.s3, right: Space.s3 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .backgroundColor(this.isPaneModeSelected(pane, label)
      ? $r('app.color.brand_bg') : Color.Transparent)
    .border({
      width: 1,
      color: this.isPaneModeSelected(pane, label) ? $r('app.color.brand') : Color.Transparent
    })
    .focusable(true)
    .onClick((): void => {
      this.setActivePane(pane);
      const editing: boolean = label === '编辑';
      if (pane === 'right') {
        this.rightEditing = editing;
        if (editing) {
          void this.syncLeftContentToRight();
        } else {
          void this.syncRightContentToLeft();
        }
      } else {
        this.smMode = editing ? 'edit' : 'preview';
        if (!editing) {
          void this.updatePreviewFromEditor();
        }
      }
      this.scheduleWorkspaceSessionSave();
      void this.refreshSharedEditability();
    })
  }

  /** 每栏只保留编辑 / 预览切换；笔记操作统一由顶栏更多菜单承载。 */
  @Builder
  PaneHead($$: PaneHeadParam) {
    Row({ space: Space.s1 }) {
      Row({ space: Space.s1 }) {
        this.PaneModeButton($$.pane, '编辑')
        this.PaneModeButton($$.pane, '预览')
      }
      .padding(Space.s1)
      .borderRadius(Radius.full)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 1, color: $r('app.color.line') })

    }
    .width('100%')
    .height(Size.touch)
    // v2.44：左内距 Space.s3（12vp）+ 胶囊自身 Space.s1（4vp）= 胶囊边框左缘 16vp = K；
    // 右侧保留断点 gutter。PaneTitle 路径文字恒 Space.s4=16vp，三条可见内容落同一关键线。
    .padding({ left: Space.s3, right: this.workspaceGutter() })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 2 }, color: this.activePane === $$.pane
      ? $r('app.color.brand') : $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /** v2.81 81.2（D2）：简单模式栏头长按弹出的只读位置气泡，无操作按钮。 */
  @Builder
  PaneLocationHint(pane: string) {
    Text(paneLocationText(this.paneFilePath(pane)))
      .fontSize(FontSize.caption)
      .fontColor($r('app.color.text_primary'))
      .padding(Space.s2)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(Radius.control)
      .border({ width: 1, color: $r('app.color.line') })
  }

  @Builder
  PaneTitle($$: PaneHeadParam) {
    if (this.paneFilePath($$.pane).length > 0) {
      Row() {
        Text(this.experienceMode === 'simple'
          ? noteDisplayNameOfPath(this.paneFilePath($$.pane)) : this.paneFilePath($$.pane))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .accessibilityText(this.experienceMode === 'simple'
            ? paneTitleAccessibility(noteDisplayNameOfPath(this.paneFilePath($$.pane)),
              this.paneFilePath($$.pane)) : '')
          .gesture(LongPressGesture().onAction((): void => {
            if (this.experienceMode === 'simple') {
              this.paneLocationPopupPane = $$.pane;
            }
          }))
          .bindPopup(this.paneLocationPopupPane === $$.pane && this.experienceMode === 'simple', {
            builder: this.PaneLocationHint($$.pane),
            placement: Placement.Bottom,
            enableArrow: false,
            mask: false,
            autoCancel: true,
            popupColor: Color.Transparent,
            onWillDismiss: (action: DismissPopupAction): void => {
              action.dismiss();
              this.paneLocationPopupPane = '';
            }
          })
        Row() {
          // v2.34 34.2：栏「⋯」菜单（双栏时对该栏生效，含沉浸阅读等栏级动作）。
          // 单屏无栏级语义，对齐原型 .window.phone #leftMore/#rightMore{display:none}，
          // 只保留顶栏 workspace-more-button 一个入口，避免右上角出现两个「⋯」。
          if (!this.isSingleScreenLayout()) {
            this.PaneMoreButton($$.pane)
          }
          Row() {
            Icon('close', Space.s5, $r('app.color.text_secondary'))
          }
          .width(Size.paneClose)
          .height(Size.paneClose)
          .justifyContent(FlexAlign.Center)
          .borderRadius(Radius.full)
          .backgroundColor(this.paneCloseHovered === $$.pane
            ? ($$.pane === 'right' ? $r('app.color.bg_tertiary') : $r('app.color.bg_secondary'))
            : Color.Transparent)
          .focusable(true)
          .enabled($$.pane === 'right' ? this.rightCloseRequestId === 0 : this.leftCloseRequestId === 0)
          .id('pane-close-' + $$.pane)
          .onHover((isHover: boolean): void => {
            this.paneCloseHovered = isHover ? $$.pane : '';
          })
          .onClick((): void => { void this.closePaneNote($$.pane); })
          .accessibilityText('关闭笔记：' + noteDisplayNameOfPath(this.paneFilePath($$.pane)))
        }
        .height(Size.paneClose)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(Size.touch)
      .padding({ left: Space.s4, right: Space.s1 })
      .alignItems(VerticalAlign.Center)
      // v1.30 30.4：「完成编辑」后焦点移到该栏路径行
      .focusable(true)
      // v1.32 32.8：程序化聚焦的非交互元素仅键盘遍历时显示品牌蓝焦点环（原型 [tabindex="-1"]:focus-visible）
      .focusBox({
        strokeWidth: LengthMetrics.vp(2),
        strokeColor: ColorMetrics.resourceColor($r('app.color.brand'))
      })
      .id('pane-title-' + $$.pane)
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
    }
  }

  /**
   * v2.34 34.2 / v2.73：栏标题行「⋯」菜单——Index 只做接线，菜单实现在 PaneMoreMenu.ets。
   */
  @Builder
  PaneMoreButton(pane: string) {
    PaneMoreMenuButton({
      pane: pane,
      menuOpen: this.paneMoreMenuPane === pane,
      followToggleShown: this.shouldShowPreviewFollowToggle(pane),
      followPreviewEnabled: this.followPreviewEnabled,
      previewInOtherShown: this.experienceMode === 'professional' && !this.isSingleScreenLayout() &&
        this.paneFilePath(pane).length > 0,
      paneFavorite: this.isFavoriteNote(this.paneFilePath(pane)),
      paneLater: this.isLaterNote(this.paneFilePath(pane)),
      laterEnabled: this.laterNoteEnabled(this.paneFilePath(pane)),
      copyNoteEnabled: this.copyNoteBlockedReason(this.paneFilePath(pane)).length === 0,
      readingCoverAvailable: this.readingCoverAvailable(pane),
      readingCoverOn: this.readingCoverBridge(pane).isReadingCoverEnabled(),
      backlinksShown: this.backlinksExpanded && this.backlinksPane === pane,
      hasWikiLinks: this.vaultHasWikiLinks,
      onMenuOpenChange: (open: boolean): void => { this.paneMoreMenuPane = open ? pane : ''; },
      onToggleFavorite: (): void => { this.toggleFavoriteNote(this.paneFilePath(pane)); },
      onToggleLater: (): void => { this.toggleLaterNote(this.paneFilePath(pane)); },
      onCopyNote: (): void => { void this.onCopyNoteTap(this.paneFilePath(pane), pane); },
      onToggleReadingCover: (): void => { this.onToggleReadingCover(pane); },
      onToggleBacklinks: (): void => { this.toggleBacklinks(pane); },
      onOpenGraph: (): void => { void this.openKnowledgeGraph(this.paneFilePath(pane)); },
      onEnterImmersive: (): void => { this.enterImmersiveReading(pane); },
      onEnterPresentation: (): void => { this.enterPresentation(pane); },
      onOpenNoteHistory: (): void => { this.openNoteHistoryDialog(pane); },
      onPreviewInOtherPane: (): void => { this.previewActiveNoteInOtherPane(pane); },
      onSetPreviewFollow: (enabled: boolean): void => { this.setPreviewFollowEnabled(enabled); }
    })
  }

  @Builder
  EmptyPane(pane: string) {
    WorkspaceEmptyPane({
      pane: pane,
      noteCount: this.currentVaultNoteCount,
      singleScreen: this.isSingleScreenLayout(),
      titleSize: this.paneEmptyTitleSize(pane),
      topInset: Math.min(this.windowHeightVp * Size.paneEmptyTopRatio, Size.paneEmptyTopMax),
      active: this.activePane === pane,
      lastClosedPath: this.paneLastClosedPath(pane),
      recentPaths: this.paneRecentPaths(pane),
      otherPanePath: pane === 'right' ? this.currentFilePath : this.rightFilePath,
      onActivate: (): void => { this.setActivePane(pane, true); },
      onNewNote: (): void => {
        this.setActivePane(pane, true);
        this.openCreateNoteDialog('', pane);
      },
      onOpenPath: (path: string): void => { this.onSelectFile(path, pane, true); },
      onFocusRequest: (focusId: string): void => { this.consumeEmptyPaneFocus(pane, focusId); }
    })
  }

  /** 57.7：导航条避让高度（vp）；布局区不进安全区（AE4），固定内容压条带靠 offset。 */
  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  /**
   * v2.34 34.1：顶部状态栏避让高度（vp）；顶栏 / 侧栏头部据此下让出状态栏几何区。
   * v2.42：门控为仅沉浸态生效——系统栏常显时 ArkUI 默认安全区已完成避让，
   * 返回 0 交给默认安全区单独负责，消除「默认避让 + 手动叠加」的双重下让；
   * App 主动隐藏系统栏（沉浸阅读 hidden 档）后默认避让回收，才返回动态高度。
   */
  private statusBarClearanceVp(): number {
    if (!this.systemBarsImmersive) {
      return 0;
    }
    return px2vp(Math.max(0, this.statusBarHeightPx));
  }

  @Builder
  NoteWorkspaceContent() {
    // 57.7：根改 Bottom Stack——内容列（Appbar+正文）铺满布局区（底=安全区下沿 2152），
    // 状态条整条 offset 压进底部手势条条带（AE4：offset 渲染+命中同步位移），
    // 上边界线与文字落到物理下沿；NoteBody 相应多吃一个避让高度。
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // v2.34 34.3：沉浸阅读时隐藏原生顶栏，页面上推铺满；浮工具由沉浸层自绘。
        Column() {
          this.Appbar()
        }
        .visibility(this.immersivePane.length === 0 ? Visibility.Visible : Visibility.Hidden)
        Stack({ alignContent: Alignment.BottomStart }) {
          this.NoteBody()
        }
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')

      // 34.3：沉浸期隐藏底部状态条，避免与沉浸进度条并存。
      Column() {
        WorkspaceStatusBar({
          saveFeedbackMounted: this.saveFeedbackMounted,
          saveFeedbackOpacity: this.saveFeedbackOpacity,
          lintCount: this.activeLintCount(),
          lintLabel: this.activeLintLabel(),
          lintA11y: this.activeLintA11y(),
          charCountText: (this.activePane === 'right' ? this.rightEditorLen : Math.max(0, this.editorLen)).toString() + ' 字',
          offsetY: this.navClearanceVp(),
          onOpenLint: (): void => {
            this.openNoteLintDialog(this.activePane === 'right' ? 'right' : 'left');
          }
        })
      }
      .visibility(this.immersivePane.length === 0 ? Visibility.Visible : Visibility.Hidden)
    }
    .layoutWeight(1)
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
    // v2.34 34.1：工作区表面双向延伸（含状态栏）；Appbar 已按 statusBarClearanceVp 把内容下让。
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  NoteWorkspaceShell() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.isSingleScreenLayout()) {
        Stack({ alignContent: Alignment.TopStart }) {
          Column() {
            this.NoteNavigation(this.breakpoint === Breakpoint.SM)
          }
          .width(this.drawerNavigationWidth())
          .height('100%')
          .backgroundColor($r('app.color.bg_navigation'))
          // v2.34 34.1：侧栏抽屉表面双向延伸（含状态栏），内部 VaultSidebar 已做顶部内容避让。
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
          .translate({ x: -this.drawerNavigationWidth() *
            (1 - (this.breakpoint === Breakpoint.SM ? this.drawerProgress : this.noteNavigationProgress())) })
          .enabled(this.breakpoint === Breakpoint.SM ? this.drawerOpen : !this.sidebarCollapsed)
          .animation(this.workspaceMotionParams())

          Stack({ alignContent: Alignment.TopStart }) {
            Column() {
              this.NoteWorkspaceContent()
            }
            .width('100%')
            .height('100%')
            .translate({ x: this.drawerNavigationWidth() *
              (this.breakpoint === Breakpoint.SM ? this.drawerProgress : this.noteNavigationProgress()) })
            .animation(this.workspaceMotionParams())

            // 关闭态立即退让命中测试，视觉透明度仍随导航动画淡出。
            Column() {}
              .width('100%')
              .height('100%')
              .translate({ x: this.drawerNavigationWidth() *
                (this.breakpoint === Breakpoint.SM ? this.drawerProgress : this.noteNavigationProgress()) })
              .backgroundColor($r('app.color.mask'))
              // v2.34 34.1：侧栏遮罩双向铺满（含状态栏区域），避免顶部透出未遮挡内容。
              .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
              .opacity(this.singleScreenNavigationOpen() ? 1 : 0)
              .hitTestBehavior(this.singleScreenNavigationOpen() ? HitTestMode.Block : HitTestMode.None)
              .focusable(false)
              .accessibilityLevel('no')
              .animation(this.workspaceMotionParams())
              .onClick((): void => {
                this.closeSingleScreenNavigationFromScrim();
              })
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
      } else {
        Row() {
          Column() {
            this.NoteNavigation(false)
          }
          .width(this.noteNavigationWidth())
          .height('100%')
          .visibility(this.isPresentationActive() ? Visibility.None : Visibility.Visible)
          .backgroundColor($r('app.color.bg_navigation'))
          // v2.34 34.1：常驻侧栏表面双向延伸（含状态栏），内部 VaultSidebar 已做顶部内容避让。
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
          .margin({ left: -this.noteNavigationWidth() * (1 - this.noteNavigationProgress()) })
          .enabled(this.focused ? this.focusNavigationOpen : !this.sidebarCollapsed)
          .opacity(this.navCollapseArmed ? 0.4 : 1)
          .animation(this.workspaceMotionParams())

          SplitHandle({
            enhanced: true,
            gripCenterOffsetY: this.appbarHeightVp() / 2,
            collapseArmed: this.navCollapseArmed,
            readoutPrimary: this.splitHandlePrimary('nav'),
            readoutWidths: this.splitHandleWidths('nav'),
            readoutStatus: this.splitHandleStatus('nav'),
            dragAllowed: (): boolean => !this.splitDragging,
            railDimmed: this.splitDragging,
            keyboardAdjusted: (deltaVp: number): void => {
              this.adjustSplitByKeyboard('nav', deltaVp);
            },
            keyboardToLimit: (maximum: boolean): void => {
              this.setSplitKeyboardLimit('nav', maximum);
            },
            dragStarted: (): void => { this.startNavigationDrag(false); },
            dragUpdated: (offsetX: number, altPressed: boolean): void => {
              this.updateNavigationDrag(offsetX, false, altPressed);
            },
            dragEnded: (): void => { this.endNavigationDrag(); },
            dragCancelled: (): void => { this.cancelNavigationDrag(); },
            resetRequested: (): void => { this.resetSplitLayout(); }
          })
            .width(Space.s4 * this.noteNavigationProgress())
            .margin({ left: -Space.s2 * this.noteNavigationProgress(),
              right: -Space.s2 * this.noteNavigationProgress() })
            .zIndex(4)
            .enabled(this.focused ? this.focusNavigationOpen : !this.sidebarCollapsed)
            .visibility(this.noteNavigationProgress() > 0 && this.immersivePane.length === 0
              ? Visibility.Visible : Visibility.Hidden)
            .id('nav-split-handle')
            .animation(this.workspaceMotionParams())

          Column() {
            this.NoteWorkspaceContent()
          }
          .width(this.noteContentWidth())
          .height('100%')
          .animation(this.workspaceMotionParams())
        }
        .width('100%')
        .height('100%')
      }

      if (this.navDockHandleVisible() && this.immersivePane.length === 0) {
        NavDockHandle({
          expandRequested: (): void => { this.expandNavFromDock(); },
          pullStarted: (): void => { this.startNavPullOut(); },
          pullUpdated: (offsetX: number): void => { this.updateNavPullOut(offsetX); },
          pullEnded: (): void => { this.endNavPullOut(); },
          pullCancelled: (): void => { this.cancelNavPullOut(); }
        })
          // 拉出期间把手保持挂载（手势不因卸载中断），视觉上让位给拉出的目录。
          .opacity(this.navPulling ? 0 : 1)
          .position({ x: 0, y: '50%' })
          .markAnchor({ y: Size.navDockH / 2 })
          .zIndex(6)
          .id('nav-dock-handle')
      }

      if (this.undoVisible && this.immersivePane.length === 0) {
        WorkspaceUndoBar({
          message: this.undoMsg,
          tableUndoAvailable: this.tableEditUndoState !== null,
          trashUndoAvailable: this.undoSnap !== null,
          onUndoTableEdit: (): void => { void this.undoTableEdit(); },
          onUndoTrashRestore: (): void => { void this.undoTrashRestore(); }
        })
      }

      // v2.34 34.3/34.4：沉浸阅读浮层（提示胶囊 + 轻点出现的浮动工具）。
      if (this.immersivePane.length > 0 && !this.isPresentationActive()) {
        this.ImmersiveReadingOverlay()
      }
      if (this.isPresentationActive()) {
        this.PresentationOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    // v2.34 34.1：工作区外壳双向延伸（含状态栏）；顶部内容由 Appbar / VaultSidebar 显式避让。
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  /**
   * v2.34 34.3/34.4：沉浸阅读浮层。挂载于 NoteWorkspaceShell 根 Stack 末位，
   * 只在沉浸会话存在；自身不铺底色（正文保持可见），仅承载提示胶囊与轻点出现的浮动工具。
   * 正文轻点切换工具的完整拦截由 34.5 在 ArkWeb 侧实现，本层先提供空白处点击通道。
   */
  @Builder
  ImmersiveReadingOverlay() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 34.5：正文轻点（非交互位）由 ArkWeb 内捕获 click → onImmersiveChromeToggle 上抛，
      // 本浮层根节点 HitTestMode.Transparent 不截获触摸，只承载上下胶囊，避免与 Web 双触发切换。
      // 顶部浮动胶囊：退出 · 标题/字数/分钟 · 编辑；随 chrome 显隐。
      Column() {
        Row({ space: Space.s2 }) {
          this.ImmersiveIconButton('back', '退出沉浸阅读', (): void => {
            this.exitImmersiveReading(false);
          })
          Column() {
            Text(noteDisplayNameOfPath(this.paneFilePath(this.immersivePane)))
              .fontSize(FontSize.body2)
              .fontWeight(Weight.medium)
              .fontColor($r('app.color.snack_text'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(`${this.immersiveWordCount()} 字 · 约 ${this.immersiveReadingMinutes()} 分钟`)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.snack_text'))
              .opacity(0.72)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .margin({ left: Space.s2, right: Space.s2 })
          Text('演示')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .id('immersive-presentation-button')
            .onClick((): void => {
              this.enterPresentation(this.immersivePane);
            })
            .accessibilityText('进入演示')
          Text('编辑')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .onClick((): void => {
              this.exitImmersiveReading(true);
            })
            .accessibilityText('退出沉浸并进入编辑')
        }
        .padding({ left: Space.s2, right: Space.s3, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .margin({ top: this.statusBarClearanceVp() + Space.s2 })
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
          offsetX: 0, offsetY: 0 })
        .onTouch((event: TouchEvent): void => {
          // 手指落在工具内期间暂停自动隐藏，抬起后重新计时（设计 §3.3）。
          if (event.type === TouchType.Down) {
            this.keepImmersiveChrome();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.resumeImmersiveChromeTimer();
          }
        })
      }
      .width('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .opacity(this.immersiveChromeVisible ? 1 : 0)
      .hitTestBehavior(this.immersiveChromeVisible ? HitTestMode.Default : HitTestMode.None)
      .animation({ duration: Motion.durBase, curve: Motion.navCurve })

      // 底部：进入提示胶囊（2.4s）与浮动工具胶囊（A−/进度/A+/主题），互不同时争抢注意。
      Column() {
        if (this.immersiveHintVisible) {
          Text('轻点屏幕显示工具 · Esc 退出')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.snack_text'))
            .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
            .borderRadius(Radius.full)
            .backgroundColor($r('app.color.snack_bg'))
            .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
              offsetX: 0, offsetY: 0 })
        }
        Row({ space: Space.s3 }) {
          this.ImmersiveZoomButton('A−', '缩小字号', (): void => {
            this.stepImmersiveZoom(-ImmersiveReading.zoomStep);
          })
          Row({ space: Space.s2 }) {
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width(ImmersiveReading.progressTrack)
                .height(Space.s1)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.snack_text'))
                .opacity(0.28)
              Column()
                .width(ImmersiveReading.progressTrack * this.immersiveProgressPercent / 100)
                .height(Space.s1)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.snack_text'))
            }
            Text(`${this.immersiveProgressPercent}%`)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.snack_text'))
              .width(Space.s10)
              .textAlign(TextAlign.Center)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          this.ImmersiveZoomButton('A+', '放大字号', (): void => {
            this.stepImmersiveZoom(ImmersiveReading.zoomStep);
          })
          this.ImmersiveIconButton('theme', '切换浅色或深色', (): void => {
            this.toggleImmersiveTheme();
          })
        }
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
          offsetX: 0, offsetY: 0 })
        .margin({ bottom: this.navClearanceVp() + Space.s4 })
        .opacity(this.immersiveChromeVisible ? 1 : 0)
        .hitTestBehavior(this.immersiveChromeVisible ? HitTestMode.Default : HitTestMode.None)
        .animation({ duration: Motion.durBase, curve: Motion.navCurve })
        .onTouch((event: TouchEvent): void => {
          // 手指落在工具内期间暂停自动隐藏，抬起后重新计时（设计 §3.3）。
          if (event.type === TouchType.Down) {
            this.keepImmersiveChrome();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.resumeImmersiveChromeTimer();
          }
        })
      }
      .width('100%')
      .height('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .justifyContent(FlexAlign.End)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    // 浮层只在沉浸期挂载；透明层不拦截长按选字（ArkWeb 自身手势优先级，34.5 复核）。
    .hitTestBehavior(HitTestMode.Transparent)
  }

  /** 34.4 浮层图标按钮：深底胶囊内的 40vp 圆形点击区。 */
  @Builder
  ImmersiveIconButton(icon: string, label: string, onTap: () => void) {
    Column() {
      Icon(icon, ImmersiveReading.chromeIcon, $r('app.color.snack_text'))
    }
    .width(ImmersiveReading.chromeButton)
    .height(ImmersiveReading.chromeButton)
    .borderRadius(Radius.full)
    .justifyContent(FlexAlign.Center)
    .onClick((): void => {
      onTap();
      this.armImmersiveChromeTimer();
    })
    .accessibilityText(label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  /** 34.4 浮层字号按钮：A−/A+ 文案按钮。 */
  @Builder
  ImmersiveZoomButton(label: string, tip: string, onTap: () => void) {
    Text(label)
      .fontSize(FontSize.body1)
      .fontWeight(Weight.medium)
      .fontColor($r('app.color.snack_text'))
      .width(ImmersiveReading.chromeButton)
      .height(ImmersiveReading.chromeButton)
      .borderRadius(Radius.full)
      .textAlign(TextAlign.Center)
      .onClick((): void => {
        onTap();
        this.armImmersiveChromeTimer();
      })
      .accessibilityText(tip)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  /** v2.86：演示浮层——轻点出现的浮动工具（结束演示 · 页码 · A− / A+ · 浅 / 深色）+ 底部页码 + 无 H2 提示。 */
  @Builder
  PresentationOverlay() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.presentationChromeVisible) {
        Row({ space: Space.s2 }) {
          Text('结束演示')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .focusable(true)
            .id('presentation-end-button')
            .onClick((): void => { this.requestPresentationExit(); })
            .accessibilityText('结束演示')
          Text(PresentationLogic.pageLabel(this.presentationPageIndex, this.presentationPageCount))
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.snack_text'))
            .padding({ left: Space.s2, right: Space.s2 })
            .accessibilityText('第 ' + PresentationLogic.pageLabel(this.presentationPageIndex, this.presentationPageCount))
          Text('A−')
            .fontSize(FontSize.body1)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .width(ImmersiveReading.chromeButton)
            .height(ImmersiveReading.chromeButton)
            .textAlign(TextAlign.Center)
            .borderRadius(Radius.full)
            .focusable(true)
            .id('presentation-zoom-out')
            .onClick((): void => { this.stepPresentationZoom(-PresentationLogic.ZOOM_STEP); })
            .accessibilityText('缩小演示字号')
          Text('A+')
            .fontSize(FontSize.body1)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .width(ImmersiveReading.chromeButton)
            .height(ImmersiveReading.chromeButton)
            .textAlign(TextAlign.Center)
            .borderRadius(Radius.full)
            .focusable(true)
            .id('presentation-zoom-in')
            .onClick((): void => { this.stepPresentationZoom(PresentationLogic.ZOOM_STEP); })
            .accessibilityText('放大演示字号')
          Text(this.presentationEffectiveTheme() === 'dark' ? '深色' : '浅色')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .focusable(true)
            .id('presentation-theme-button')
            .onClick((): void => { this.togglePresentationTheme(); })
            .accessibilityText('切换演示浅色或深色')
        }
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 0 })
        .margin({ top: this.statusBarClearanceVp() + Space.s2, right: Space.s4 })
      }

      Column() {
        Text(PresentationLogic.pageLabel(this.presentationPageIndex, this.presentationPageCount))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .translate({
            x: this.presentationBoundaryPulse === 'next' ? -Space.s1
              : (this.presentationBoundaryPulse === 'prev' ? Space.s1 : 0)
          })
          .animation({ duration: Motion.durFast, curve: Motion.navCurve })
          .id('presentation-page-indicator')
          .accessibilityText('第 ' + PresentationLogic.pageLabel(this.presentationPageIndex,
            this.presentationPageCount))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.End)
      .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
      .hitTestBehavior(HitTestMode.None)

      if (this.presentationHintVisible) {
        Column() {
          Text('这篇笔记没有二级标题，整篇作为一页显示；用『## 标题』即可分页')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.snack_text'))
            .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
            .borderRadius(Radius.full)
            .backgroundColor($r('app.color.snack_bg'))
            .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 0 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .alignItems(HorizontalAlign.Center)
        .padding({ bottom: Space.s8 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  NoteBody() {
    Row() {
      Column() {
        this.LeftWorkspacePane(false)
      }
      .width(this.notePaneWidth('left'))
      .height('100%')
      // v2.34 34.3：右栏沉浸时整列隐藏，宽度计算保持原状（退出即还原）。
      .visibility(this.notePaneVisible('left') && this.immersivePane !== 'right'
        ? Visibility.Visible : Visibility.Hidden)

      SplitHandle({
        enhanced: true,
        readoutPrimary: this.splitHandlePrimary('content'),
        readoutWidths: this.splitHandleWidths('content'),
        readoutStatus: this.splitHandleStatus('content'),
        dragAllowed: (): boolean => !this.splitDragging,
        railDimmed: this.splitDragging,
        keyboardAdjusted: (deltaVp: number): void => {
          this.adjustSplitByKeyboard('content', deltaVp);
        },
        keyboardToLimit: (maximum: boolean): void => {
          this.setSplitKeyboardLimit('content', maximum);
        },
        dragStarted: (): void => { this.startContentDrag(); },
        dragUpdated: (offsetX: number, altPressed: boolean): void => {
          this.updateContentDrag(offsetX, altPressed);
        },
        dragEnded: (): void => { this.endSplitDrag(); },
        dragCancelled: (): void => { this.cancelContentDrag(); },
        resetRequested: (): void => { this.resetSplitLayout(); }
      })
        .width(this.contentHandleVisible() && this.immersivePane.length === 0 ? Space.s4 : 0)
        .margin(this.contentHandleVisible() && this.immersivePane.length === 0
          ? { left: -Space.s2, right: -Space.s2 } : { left: 0, right: 0 })
        .zIndex(4)
        .enabled(this.contentHandleVisible() && this.immersivePane.length === 0)
        .visibility(this.contentHandleVisible() && this.immersivePane.length === 0
          ? Visibility.Visible : Visibility.Hidden)
        .id('content-split-handle')

      Column() {
        this.RightWorkspacePane()
      }
      .width(this.notePaneWidth('right'))
      .height('100%')
      .enabled(this.notePaneWidth('right') !== 0)
      // v2.34 34.3：左栏沉浸时右列整列隐藏。
      .visibility(this.notePaneVisible('right') && this.immersivePane !== 'left'
        ? Visibility.Visible : Visibility.Hidden)
    }
    .width('100%')
    .height('100%')
  }

  /**
   * 顶栏（需求 2.7，贴合设计稿）：
   *  - 笔记视图 = 汉堡（sm 抽屉 / md+lg 收起唤回）+ 形态对应标题 + 右上「同步 + 设置」图标；
   *  - 次级视图（库管理 / 设置与关于）= 左上角换返回箭头 + 标题「笔记库」/「设置与关于」，
   *    右上图标收敛（设计稿：同步图标仅在笔记视图显示、设置图标在设置视图隐藏）；
   *  - 库管理入口不放在顶栏（侧栏下拉「管理库…」+ 底部「管理库」已覆盖，避免重复）。
   * v0.2 §3.5：高度 56vp、标题 20fp/700、图标热区 48、颜色走 token。
   */
  @Builder
  Appbar() {
    Row() {
      if (this.topView !== 'note' && this.topView !== 'agent') {
        // 次级视图顶栏返回是硬要求（api_notes I3），不依赖系统返回可否拦截
        this.IconButton('back', $r('app.color.text_primary'), (): void => {
          if (this.topView === 'settings') {
            if (this.settingsPrivacyPolicyOpen) {
              this.settingsPrivacyPolicyOpen = false;
            } else if (this.isSingleScreenLayout() && this.settingsDetail &&
              this.settingsReturnView !== 'agent') {
              this.settingsDetail = false;
            } else {
              this.returnFromSettings();
            }
          } else {
            this.leaveSecondaryView();
          }
        })
      } else {
        if (this.topView === 'note') {
          this.NoteNavigationToggleButton()
        } else {
          this.IconButton('menu', $r('app.color.text_secondary'), (): void => {
            this.onHamburger();
          })
        }
        if (this.topView === 'agent') {
          this.IconButton('doc', $r('app.color.text_secondary'), (): void => {
            this.moreMenuOpen = false;
            this.topView = 'note';
          })
        }
      }
      // v2 的顶栏只显示当前库名；目录可见时留出标题空间但不重复显示库名。
      Text(this.appBarTitle())
        .fontSize(this.topView === 'note' ? FontSize.caption : FontSize.body1)
        .fontWeight(this.topView === 'note' ? FontWeight.Normal : FontWeight.Medium)
        .fontColor(this.topView === 'note' ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({
          left: this.isSingleScreenLayout() ? Space.s1 : Space.s2,
          right: this.isSingleScreenLayout() ? Space.s1 : Space.s2
        })
        .gesture(TapGesture({ count: 2 }).onAction((): void => {
          if (this.topView === 'agent') {
            this.agentRenameSeq++;
          }
        }))
      if (this.topView === 'note') {
        if (this.showXiaoyiDialogEntry && this.agentKitSlotBuilder !== null) {
          Row() {
            this.agentKitSlotBuilder.builder(this.xiaoyiDialogClosed)
          }
          .width(this.agentEntrySlotWidth())
          .clip(true)
          .margin({ left: Space.s1, right: Space.s1 })
        }
        if (!this.isSingleScreenLayout()) {
          if (GIT_ENTRY_UI_ENABLED && VaultRegistry.get().currentIsGitVault()) {
            this.GitSyncButton()
          }
          if (this.activeFilePath().length > 0) {
            this.IconButton('share', $r('app.color.text_secondary'), (): void => {
              this.shareFlowApi?.openShareNoteDialog();
            })
          }
        }
        this.QuickNoteButton()
        this.WorkspaceLayoutButton()
        this.MoreMenuButton()
      } else if (this.topView === 'agent') {
        this.IconButton('settings', $r('app.color.text_secondary'), (): void => {
          this.openSettings('agent', 'agent');
        })
      }
    }
    .width('100%')
    // v2.34 34.1：顶栏表面延伸进状态栏后方（根 Stack TOP expandSafeArea 铺色），
    // 控件整体下让出状态栏几何区；视觉行高仍是 appbarHeightVp，顶部多出 statusBarClearance。
    .height(this.appbarHeightVp() + this.statusBarClearanceVp())
    // v2.44：水平内距恒 Space.s1（4vp），与原型 .topbar 对齐。48vp 触控容器左缘 = 4vp，
    // 内部 20vp 图标居中 → 字形左缘 = 4 + (48-20)/2 = 18vp，逼近统一关键线 K=16vp；
    // 2vp 残差是原生图标 20vp 与原型 24px 的既有视觉尺寸差，4vp 栅格内最优，禁止散写硬凑。
    .padding({
      left: Space.s1,
      right: Space.s1,
      top: this.statusBarClearanceVp()
    })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /**
   * v1.31 / v2.73：顶栏更多菜单——Index 只做接线，菜单实现在 WorkspaceMoreMenu.ets。
   */
  @Builder
  MoreMenuButton() {
    WorkspaceMoreMenuButton({
      menuOpen: this.moreMenuOpen,
      focusOnAppear: this.focusMoreMenuOnAppear,
      singleScreen: this.isSingleScreenLayout(),
      experienceMode: this.experienceMode,
      scopeLabel: this.activeNoteMenuScopeLabel(),
      hasActiveNote: this.activeFilePath().length > 0,
      activeFavorite: this.isFavoriteNote(this.activeFilePath()),
      activeLater: this.isLaterNote(this.activeFilePath()),
      laterEnabled: this.laterNoteEnabled(this.activeFilePath()),
      copyNoteEnabled: this.copyNoteBlockedReason(this.activeFilePath()).length === 0,
      readingCoverAvailable: this.readingCoverAvailable(this.activeNotePane()),
      readingCoverOn: this.readingCoverBridge(this.activeNotePane()).isReadingCoverEnabled(),
      captureEnabled: this.captureEnabled(),
      activeBacklinksShown: this.backlinksExpanded && this.backlinksPane === this.activeNotePane(),
      hasWikiLinks: this.vaultHasWikiLinks,
      followPreviewEnabled: this.followPreviewEnabled,
      showFollowToggle: this.shouldShowPreviewFollowToggle(this.activeNotePane()),
      canSwitchActiveNote: this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&
        this.rightFilePath.length > 0 && this.currentFilePath !== this.rightFilePath,
      switchTargetName: this.activeNotePane() === 'left'
        ? noteDisplayNameOfPath(this.rightFilePath) : noteDisplayNameOfPath(this.currentFilePath),
      statsEnabled: this.statsEnabled,
      statsScanning: this.vaultStatsScanning,
      statsFailed: this.vaultStatsFailed,
      statsStreakDays: this.vaultStatsModel.streakDays,
      showGitEntry: GIT_ENTRY_UI_ENABLED && VaultRegistry.get().currentIsGitVault(),
      gitAheadCommitCount: this.gitAheadCommitCount,
      gitAheadLabel: this.gitAheadBadgeLabel(),
      onMenuOpenChange: (open: boolean): void => { this.moreMenuOpen = open; },
      onFocusHandled: (): void => { this.focusMoreMenuOnAppear = false; },
      onWikiLinksRefresh: (): void => { this.scheduleWikiLinkPresenceRefresh(); },
      onShareNote: (): void => { this.shareFlowApi?.openShareNoteDialog(); },
      onToggleFavorite: (): void => { this.toggleFavoriteActiveNote(); },
      onToggleLater: (): void => { this.toggleLaterNote(this.activeFilePath()); },
      onCopyNote: (): void => { void this.onCopyNoteTap(this.activeFilePath(), this.activeNotePane()); },
      onToggleReadingCover: (): void => { this.onToggleReadingCover(this.activeNotePane()); },
      onOpenCapture: (): void => { this.openCaptureDialog(); },
      onToggleBacklinks: (): void => { this.toggleBacklinks(this.activeNotePane()); },
      onOpenGraphFromNote: (): void => { void this.openKnowledgeGraph(this.activeFilePath()); },
      onOpenGraphGlobal: (): void => { void this.openKnowledgeGraph(''); },
      onEnterImmersive: (): void => { this.enterImmersiveReading(this.activeNotePane()); },
      onEnterPresentation: (): void => { this.enterPresentation(this.activeNotePane()); },
      onOpenNoteHistory: (): void => { this.openNoteHistoryDialog(this.activeNotePane()); },
      onPreviewInOtherPane: (): void => { this.previewActiveNoteInOtherPane(this.activeNotePane()); },
      onSetPreviewFollow: (enabled: boolean): void => { this.setPreviewFollowEnabled(enabled); },
      onSwitchActivePane: (): void => { this.toggleActivePane(); },
      onSelectExperience: (mode: EditorExperienceMode): void => { void this.selectEditorExperience(mode); },
      onOpenStats: (): void => { void this.openVaultStats('note', 'workspace-more-button'); },
      onOpenScreenSaver: (): void => { this.openScreenSaver(); },
      onOpenSettings: (): void => { this.openSettings('note', 'general'); },
      onOpenGitSync: (): void => { void this.openGitSyncDialog(); },
      gitAheadBadge: (): void => { this.GitAheadBadge(); }
    })
  }

  @Builder
  NoteNavigation(asDrawer: boolean) {
    VaultSidebar({
      asDrawer: asDrawer,
      compact: this.isSingleLandscape(),
      vaults: this.vaults,
      currentVaultId: this.currentVaultId,
      noteCount: this.currentVaultNoteCount,
      sidebarTab: this.sidebarTab,
      currentFilePath: this.activeFilePath(),
      currentImagePath: this.activePaneImagePath(),
      chapters: this.chapterEntries,
      selectedChapterIndex: this.selectedChapterIndex,
      refreshSeq: this.treeSeq,
      trashRefreshSeq: this.trashSeq,
      revealPath: this.revealPath,
      tagFilter: this.activeTagFilter,
      tagRows: this.tagRows,
      todoCount: this.todoCount,
      onSwitchVault: (id: string): void => {
        this.switchVaultFromNavigation(id);
      },
      onManageVaults: (): void => {
        this.closeNoteNavigation();
        void this.openVaultManager('note');
      },
      onOpenSearch: (): void => {
        this.closeNoteNavigation();
        this.openQuickSwitcher();
      },
      onOpenContinue: (): void => {
        this.closeNoteNavigation();
        this.openContinueWorkspace();
      },
      onOpenTodo: (): void => {
        this.closeNoteNavigation();
        void this.openTodoPage();
      },
      onImportVault: (): void => {
        void this.openImportVaultDialog('vault-switcher-trigger');
      },
      onCreateNote: (): void => {
        this.closeNoteNavigation();
        this.openCreateNoteDialog();
      },
      captureEnabled: this.captureEnabled(),
      captureHint: this.captureHint(),
      onOpenCapture: (): void => {
        this.closeNoteNavigation();
        this.openCaptureDialog();
      },
      onCreateInDir: (dirRelPath: string): void => {
        this.closeNoteNavigation();
        this.openCreateNoteDialog(dirRelPath);
      },
      onRenamePath: (relPath: string, isDir: boolean): void => {
        this.closeNoteNavigation();
        this.openRenamePathDialog(relPath, isDir);
      },
      onMovePath: (relPath: string, isDir: boolean): void => {
        this.closeNoteNavigation();
        this.openMovePathDialog(relPath, isDir);
      },
      onDeletePath: (relPath: string, isDir: boolean): void => {
        this.closeNoteNavigation();
        this.openDeletePathDialog(relPath, isDir);
      },
      onSharePath: (relPath: string, isDir: boolean): void => {
        this.closeNoteNavigation();
        this.shareFlowApi?.openSharePath(relPath, isDir);
      },
      onCopyPath: (relPath: string): void => {
        this.closeNoteNavigation();
        void this.onCopyNoteTap(relPath, this.activePane);
      },
      onSwipeDelete: (relPath: string): void => {
        this.closeNoteNavigation();
        void this.doTrashFile(relPath);
      },
      onRestoreTrash: (relPath: string): void => {
        void this.doRestoreFromTrash(relPath);
      },
      onPurgeTrash: (relPath: string): void => {
        this.openPurgeTrashDialog(relPath);
      },
      onPurgeAllTrash: (): void => {
        this.openEmptyTrashDialog();
      },
      onPreviewTrash: (relPath: string): void => {
        this.openTrashPreviewDialog(relPath);
      },
      onSelectFile: (relPath: string): void => { this.onSelectFile(relPath); },
      onOpenImage: (relPath: string): void => { this.openVaultImage(relPath); },
      onSidebarTabChange: (tab: string): void => { this.setSidebarTab(tab); },
      onSelectChapter: (index: number): void => { this.selectChapter(index); },
      onOpenOtherPane: (relPath: string): void => { this.openFileInOtherPane(relPath); },
      onTreeDragStart: (relPath: string, isDir: boolean): void => { this.onTreeDragStart(relPath, isDir); },
      onTreeDragEnd: (): void => { this.onTreeDragEnd(); },
      onDragMovePath: (relPath: string, isDir: boolean, destDir: string): void => {
        void this.doDragMovePath(relPath, isDir, destDir);
      },
      onTagFilterChange: (tag: string, fromTagsPanel: boolean): void => { this.setTagFilter(tag, fromTagsPanel); },
      // v2.20 20.6：抽屉内点按非交互空白收起，与遮罩同一条链（单横屏覆盖态行为一致，
      // md / lg 嵌入形态在收起方法的前置守卫里天然 no-op）。
      onSidebarBlankTap: (): void => { this.closeSingleScreenNavigationFromScrim(); }
    })
  }

  @Builder
  LeftWorkspacePane(showHingeWarning: boolean) {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.EditorPane(showHingeWarning)
      }
      .width('100%')
      .height('100%')
      .visibility(this.experienceMode === 'professional' && this.smMode === 'edit'
        ? Visibility.Visible : Visibility.Hidden)
      Column() {
        this.PreviewPane()
      }
      .width('100%')
      .height('100%')
      .visibility(this.experienceMode === 'simple' || this.smMode === 'preview'
        ? Visibility.Visible : Visibility.Hidden)

      if (this.currentFilePath.length === 0 && this.activePane === 'left') {
        Row() {}
          .width('100%')
          .height(Size.paneSelectionIndicator)
          .backgroundColor($r('app.color.brand'))
          .hitTestBehavior(HitTestMode.None)
      }

      // v2.21 21.2：左栏顶层图片视图（盖编辑器 / 预览，左栏笔记打开状态不动）。
      if (this.leftImageRelPath.length > 0) {
        VaultImagePaneView({
          vaultId: this.currentVaultId,
          relPath: this.leftImageRelPath,
          onClose: (): void => { this.leftImageRelPath = ''; }
        })
          .width('100%')
          .height('100%')
      }

      // v1.71 修复：左栏拖拽护盾（见 treeDragActive 声明处注释）——根 Stack 末位、
      // 会话期间全尺寸透明，替栏根接管编辑器/预览 Web 区域的落点。
      if (this.treeDragActive) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .allowDrop([NOTE_REF_MIME])
          .onDragEnter((event: DragEvent): void => { this.onPaneDragEnter('left'); })
          .onDragLeave((event: DragEvent): void => { this.onPaneDragLeave('left'); })
          .onDrop((event: DragEvent): void => { this.onPaneDrop('left'); })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
    .onClick((): void => { this.setActivePane('left', true); })
    // v1.71 拖笔记进栏打开（71.2）：左栏根作为 drop 目标，悬停高亮由 paneAcceptsTreeNoteDrag
    // 门控（单屏 / 文件夹拖拽 / 会话外不响应）。边框常驻只换色，避免高亮出现时布局位移。
    .allowDrop([NOTE_REF_MIME])
    .onDragEnter((event: DragEvent): void => { this.onPaneDragEnter('left'); })
    .onDragLeave((event: DragEvent): void => { this.onPaneDragLeave('left'); })
    .onDrop((event: DragEvent): void => { this.onPaneDrop('left'); })
    .border({ width: 1, color: this.paneDropOver === 'left' ? $r('app.color.brand') : Color.Transparent })
  }

  /**
   * Aa 面板避让系统选区 UI（faqs-arkui-669 思路）：开面板时清当前栏位 Web 的 DOM 选区，
   * 隐藏与面板重叠的选区手柄/胶囊菜单；Web 侧保留编辑选区（简单模式 savedEditableSelection、
   * 专业模式 CodeMirror state），关面板时还原。
   */
  private suppressPaneSelectionUi(pane: string): void {
    if (this.experienceMode === 'simple') {
      this.previewBridgeForPane(pane).suppressSelectionUI();
    } else {
      this.editorBridgeForPane(pane).suppressSelectionUI();
    }
    this.formatSelectionSuppressedPane = pane;
    this.formatSelectionSuppressedMode = this.experienceMode;
  }

  private applyFormatHistoryAction(action: PreviewEditHistoryAction): void {
    const pane: string = this.formatMenuPane;
    if (!this.isPaneEditable(pane) || this.currentVaultId !== this.formatMenuSourceVaultId ||
      this.paneFilePath(pane) !== this.formatMenuSourcePath) {
      this.closeFormatMenu();
      return;
    }
    this.previewBridgeForPane(pane).editHistory(action);
  }

  /** 关闭 Aa 面板后按开面板时记录的栏位/模式还原选区 UI；未压制时是空操作 */
  private restoreSuppressedPaneSelectionUi(): void {
    const pane: string = this.formatSelectionSuppressedPane;
    if (pane.length === 0) {
      return;
    }
    const mode: string = this.formatSelectionSuppressedMode;
    this.formatSelectionSuppressedPane = '';
    this.formatSelectionSuppressedMode = '';
    if (mode === 'simple') {
      this.previewBridgeForPane(pane).restoreSelectionUI();
    } else {
      this.editorBridgeForPane(pane).restoreSelectionUI();
    }
  }

  private toggleFormatMenu(pane: string): void {
    if (this.formatMenuOpen && this.formatMenuPane === pane) {
      this.closeFormatMenu();
      return;
    }
    if (this.formatMenuOpen) {
      // 面板开着但切换了栏位：先按旧栏位还原选区 UI，再压制新栏位
      this.restoreSuppressedPaneSelectionUi();
      this.formatMenuOpen = false;
    }
    if (!this.isPaneEditable(pane)) {
      return;
    }
    this.setActivePane(pane);
    this.blockToolbarOpen = false;
    this.formatMenuPane = pane;
    this.formatMenuSourceVaultId = this.currentVaultId;
    this.formatMenuSourcePath = this.paneFilePath(pane);
    this.formatMenuWidth = Size.formatMenuW;
    this.formatMenuMaxHeight =
      Size.touch * 6 + Space.s2 * 6 + Size.touch + Space.s6 * 2 + Size.touch + Space.s2;
    this.formatMenuOpen = true;
    this.suppressPaneSelectionUi(pane);
    this.updateFormatPopupLayout(pane);
  }

  @Builder
  private panelContent(pane: string) {
    BlockPropertyPanel({
      sheetSide: pane,
      blockPanelPane: this.blockPanelPane,
      blockPanelSourceVaultId: this.blockPanelSourceVaultId,
      blockPanelSourcePath: this.blockPanelSourcePath,
      blockPanelMaxHeight: this.blockPanelMaxHeight,
      blockPanelFillSheet: this.breakpoint === Breakpoint.SM &&
        this.blockPanelAnchor?.type === 'frontmatter',
      blockSourceEditing: this.blockSourceEditing,
      currentVaultId: this.currentVaultId,
      leftOpenRequestId: this.leftOpenRequestId,
      rightOpenRequestId: this.rightOpenRequestId,
      pushedAnchor: this.pushedAnchor,
      pushedAnchorSeq: this.pushedAnchorSeq,
      pushedAnchorMode: this.pushedAnchorMode,
      onCloseRequest: (restoreFocus: boolean): void => { this.closeBlockPropertyPanel(restoreFocus); },
      onContentActionClose: (): void => { this.closeBlockPanelForContentAction(); },
      onAnchorChange: (anchor: PreviewBlockAnchor): void => {
        if (this.blockPanelAnchor !== anchor) {
          this.blockPanelAnchor = anchor;
        }
      },
      onTitleChange: (title: string): void => { this.blockPanelTitle = title; },
      onSubtitleChange: (subtitle: string): void => { this.blockPanelSubtitle = subtitle; },
      onSourceEditingChange: (editing: boolean): void => { this.blockSourceEditing = editing; },
      onDirtyChange: (pane: string, dirty: boolean): void => {
        if (pane === 'right') {
          this.rightEditorDirty = dirty;
        } else {
          this.editorDirty = dirty;
        }
      },
      isDirty: (pane: string): boolean => pane === 'right' ? this.rightEditorDirty : this.editorDirty,
      isCurrentTarget: (pane: string, vaultId: string, path: string, requestId: number, documentRevision: number): boolean =>
        this.isCurrentBlockSourceTarget(pane, vaultId, path, requestId, documentRevision),
      requestRelayout: (pane: string): void => { this.updateBlockPropertyPanelLayout(pane); },
      editorBridgeFor: (pane: string): EditorBridge => this.editorBridgeForPane(pane),
      previewBridgeFor: (pane: string): PreviewBridge => this.previewBridgeForPane(pane),
      scheduleSaveFor: (pane: string): void => {
        if (pane === 'right') {
          this.scheduleRightSave();
        } else {
          this.scheduleSave();
        }
      },
      flushSimplePreview: (): Promise<string> => this.flushSimplePreviewChanges(),
      paneFileFor: (pane: string): string => this.paneFilePath(pane),
      onResetSaveFeedback: (): void => { this.resetSaveFeedback(); },
      recordFailure: (operation: RecentErrorOperation, phase: RecentErrorPhase, category: RecentErrorCategory, outcome: RecentErrorOutcome, nextStep: RecentErrorNextStep, code?: number, message?: string): void =>
        this.recordBackgroundFailure(operation, phase, category, outcome, nextStep, code, message),
      isImagePickerBusyFor: (pane: string): boolean => pane === 'right' ? this.rightImagePickerBusy : this.imagePickerBusy,
      pickImage: (pane: string, replaceSelectedImage: boolean, context: PanelImageReplaceContext | null): void => {
        void this.pickImageForCurrentNote(pane, replaceSelectedImage, context);
      },
      applyTableOp: (pane: string, type: string, side: string): void => { this.applyTableStructureOperation(pane, type, side); },
      openNoteInOtherPane: (relPath: string): void => { this.openFileInOtherPane(relPath); }
    })
  }

  @Builder
  PreviewBlockPanel(pane: string) {
    if (pane === 'right') {
      Blank()
        .width(Math.max(Space.s1, this.blockPanelAnchorGeometry(pane)[2]))
        .height(Math.max(Space.s1, this.blockPanelAnchorGeometry(pane)[3]))
        .position({
          x: this.blockPanelAnchorGeometry(pane)[0],
          y: this.blockPanelAnchorGeometry(pane)[1]
        })
        .hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.rightBlockPanelOpen, this.panelContent('right'), this.blockPanelSheetOptions())
    } else {
      Blank()
        .width(Math.max(Space.s1, this.blockPanelAnchorGeometry(pane)[2]))
        .height(Math.max(Space.s1, this.blockPanelAnchorGeometry(pane)[3]))
        .position({
          x: this.blockPanelAnchorGeometry(pane)[0],
          y: this.blockPanelAnchorGeometry(pane)[1]
        })
        .hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.leftBlockPanelOpen, this.panelContent('left'), this.blockPanelSheetOptions())
    }
  }

  @Builder
  PreviewBlockToolbar(pane: string) {
    if (this.hasBlockToolbarForPane(pane)) {
      PreviewBlockToolbarAnchor({
        pane: pane,
        blockToolbarOpen: this.blockToolbarOpen,
        blockToolbarPane: this.blockToolbarPane,
        blockToolbarPlacement: this.blockToolbarPlacement,
        blockToolbarOffsetX: this.blockToolbarOffsetX,
        blockToolbarOffsetY: this.blockToolbarOffsetY,
        blockToolbarWidth: this.blockToolbarWidth,
        blockToolbarMaxHeight: this.blockToolbarMaxHeight,
        blockToolbarActions: this.blockToolbarActions,
        blockToolbarAnchorGeometry: (pane: string): number[] => this.blockToolbarAnchorGeometry(pane),
        closeBlockToolbar: (restoreFocus: boolean): void => { this.closeBlockToolbar(restoreFocus); },
        openBlockPropertyPanel: (pane: string): void => { this.openBlockPropertyPanel(pane); },
        applyTableStructureOperation: (pane: string, type: string, side: string): void => {
          this.applyTableStructureOperation(pane, type, side);
        },
        tableToolbarForPane: (pane: string): boolean => this.tableToolbarForPane(pane),
        tableToolbarCanDeleteRow: (pane: string): boolean => this.tableToolbarCanDeleteRow(pane)
      })
    }
  }

  @Builder
  PreviewImageToolbar(pane: string) {
    if (this.hasImageToolbarForPane(pane)) {
      PreviewImageToolbarAnchor({
        pane: pane,
        imageToolbarActions: this.imageToolbarActions,
        imageToolbarOpen: this.imageToolbarOpen,
        imageToolbarPane: this.imageToolbarPane,
        imageToolbarPlacement: this.imageToolbarPlacement,
        imageToolbarOffsetX: this.imageToolbarOffsetX,
        imageToolbarOffsetY: this.imageToolbarOffsetY,
        imageToolbarWidth: this.imageToolbarWidth,
        imageToolbarMaxHeight: this.imageToolbarMaxHeight,
        imageToolbarAnchorGeometry: (targetPane: string): number[] =>
          this.imageToolbarAnchorGeometry(targetPane),
        closeImageToolbar: (restoreFocus: boolean): void => {
          this.closeImageToolbar(restoreFocus);
        },
        openImageBlockPanel: (targetPane: string): void => {
          this.openImageBlockPanel(targetPane);
        }
      })
    }
  }

  private openBlockPropertyPanel(pane: string, tappedAnchor: PreviewBlockAnchor | null = null): void {
    if (!this.hasBlockPropertyPanelForPane(pane, tappedAnchor)) {
      return;
    }
    const anchor: PreviewBlockAnchor | null = tappedAnchor !== null
      ? tappedAnchor : pane === 'right' ? this.rightBlockAnchor : this.leftBlockAnchor;
    if (anchor === null) {
      return;
    }
    this.setActivePane(pane);
    this.blockToolbarOpen = false;
    this.closeFormatMenu();
    this.blockPanelPane = pane;
    this.blockPanelAnchor = anchor;
    this.pushedAnchor = anchor;
    this.pushedAnchorMode = 'open';
    this.pushedAnchorSeq++;
    this.blockPanelTitle = blockPanelTitleFor(anchor);
    this.blockPanelSubtitle = '';
    this.blockPanelSourceVaultId = this.currentVaultId;
    this.blockPanelSourcePath = this.paneFilePath(pane);
    this.blockPanelRestoreFocus = true;
    this.blockPanelPendingAction = false;
    this.blockSourceEditing = false;
    this.blockPanelWidth = Size.blockPanelW;
    this.blockPanelMaxHeight = Size.menuMaxH;
    this.leftBlockPanelOpen = pane === 'left';
    this.rightBlockPanelOpen = pane === 'right';
    this.updateBlockPropertyPanelLayout(pane);
  }

  @Builder
  ProfFormatDock(pane: string) {
    this.FormatDockHost(pane, 'prof')
  }

  @Builder
  private FormatDockHost(pane: string, dockKind: string) {
    FormatDockPanel({
      pane: pane,
      dockKind: dockKind,
      formatMenuOpen: this.formatMenuOpen,
      formatMenuPane: this.formatMenuPane,
      formatPopupPlacement: this.formatPopupPlacement,
      formatPopupOffsetX: this.formatPopupOffsetX,
      formatPopupOffsetY: this.formatPopupOffsetY,
      formatMenuWidth: this.formatMenuWidth,
      formatMenuMaxHeight: this.formatMenuMaxHeight,
      tableGridOpen: this.tableGridOpen,
      tableGridPane: this.tableGridPane,
      tableGridFocusedRows: this.tableGridFocusedRows,
      tableGridFocusedColumns: this.tableGridFocusedColumns,
      experienceMode: this.experienceMode,
      formatDockActions: this.formatDockActions,
      leftPaneWidthVp: this.leftPaneWidthVp,
      rightPaneWidthVp: this.rightPaneWidthVp,
      leftCodeBlockActive: this.leftCodeBlockActive,
      rightCodeBlockActive: this.rightCodeBlockActive,
      isPaneEditable: (pane: string): boolean => this.isPaneEditable(pane),
      paneFilePath: (pane: string): string => this.paneFilePath(pane),
      isImagePickerBusy: (pane: string): boolean => this.isImagePickerBusy(pane),
      isCameraBusy: (pane: string): boolean => this.isCameraBusy(pane),
      toggleFormatMenu: (pane: string): void => { this.toggleFormatMenu(pane); },
      closeFormatMenu: (restoreEditor?: boolean): void => { this.closeFormatMenu(restoreEditor); },
      applyEditorFormat: (kind: string, pane: string): void => { this.applyEditorFormat(kind, pane); },
      recordFormatAnchorArea: (pane: string, area: Area): void => { this.recordFormatAnchorArea(pane, area); },
      onFormatMenuKey: (pane: string, event: KeyEvent): void => { this.onFormatMenuKey(pane, event); },
      toggleTableGrid: (pane: string): void => { this.toggleTableGrid(pane); },
      insertTableFromGrid: (pane: string, rows: number, columns: number): void => {
        this.insertTableFromGrid(pane, rows, columns);
      },
      onTableGridCellKey: (pane: string, rows: number, columns: number, event: KeyEvent): boolean =>
        this.onTableGridCellKey(pane, rows, columns, event),
      tableGridCellFocusId: (pane: string, rows: number, columns: number): string =>
        tableGridCellFocusId(pane, rows, columns),
      pickImageForCurrentNote: (pane: string): void => { void this.pickImageForCurrentNote(pane); },
      takePhotoForCurrentNote: (pane: string): void => { void this.takePhotoForCurrentNote(pane); },
      applyFormatHistoryAction: (action: PreviewEditHistoryAction): void => {
        this.applyFormatHistoryAction(action);
      },
      isSingleScreenLayout: (): boolean => this.isSingleScreenLayout(),
      finishSimpleEditingFor: (pane: string): void => { this.finishSimpleEditingFor(pane); },
      recordPaneWidth: (pane: string, widthVp: number): void => { this.recordPaneWidth(pane, widthVp); }
    })
  }

  @Builder
  SimpleFormatDock(pane: string) {
    this.FormatDockHost(pane, 'simple')
  }

  @Builder
  RightWorkspacePane() {
    // v2.21 21.2：Stack 外壳——右栏顶层图片视图与栏内容同尺寸叠放（本版唯一新增层，
    // 下方 Column 主体保持原缩进未动）。
    Stack() {
      Column() {
      if (this.rightFilePath.length === 0 && this.activePane === 'right') {
        Row() {}
          .width('100%')
          .height(Size.paneSelectionIndicator)
          .backgroundColor($r('app.color.brand'))
          .hitTestBehavior(HitTestMode.None)
      }
      // v2.34 34.3：沉浸阅读期间统一隐藏栏头/栏标题/反链/格式栏，浮工具由沉浸层承载。
      if (this.experienceMode === 'professional' && this.rightFilePath.length > 0 &&
        this.immersivePane !== 'right') {
        this.PaneHead({ pane: 'right' })
      }
      if (this.immersivePane !== 'right') {
        this.PaneTitle({ pane: 'right' })
      }
      if (this.rightFilePath.length > 0 && !this.rightEditing &&
        this.backlinksExpanded && this.backlinksPane === 'right' && this.immersivePane !== 'right') {
        this.BacklinkPanel()
      }
      // v1.46 46.9：格式栏停靠内容区顶部 —— OFFSET_WITH_CARET 只保证光标可见，栏底停靠会被键盘盖住
      if (this.experienceMode === 'simple' && this.rightFilePath.length > 0 &&
        this.simpleFormatBarVisible('right') && this.immersivePane !== 'right') {
        this.SimpleFormatDock('right')
      }
      // v1.32 32.2：专业模式停靠格式栏 —— 仅源码编辑时出现，预览时隐藏
      if (this.experienceMode === 'professional' && this.rightEditing &&
        this.rightFilePath.length > 0 && this.immersivePane !== 'right') {
        this.ProfFormatDock('right')
      }
      Stack({ alignContent: Alignment.Bottom }) {
        Stack() {
          if (this.workspaceWebsMounted) {
          EditorWebView({
            bridge: this.rightEditorBridge,
            showLineNumbers: this.showLineNumbers,
            experienceMode: this.experienceMode,
            onSaveShortcut: (): void => { void this.flushRightSave(); },
            onReadAsset: (vaultId: string, relPath: string): string => {
              return this.readVaultAssetFor(vaultId, relPath);
            },
            onChange: (len: number): void => {
              // §3.2 2026-11-15 修订：编辑器内输入即激活所属栏，文件树当前笔记高亮跟随输入光标所在栏
              if (this.activePane !== 'right') {
                this.setActivePane('right', true);
              }
              this.resetSaveFeedback();
              WorkspaceEditGuard.mark('right', this.currentVaultId, this.rightFilePath);
              this.rightEditorDirty = true;
              this.rightEditorLen = len;
              this.scheduleRightSave();
              this.scheduleNoteLint('right');
              void this.syncRightContentToLeft();
              if (this.activePane === 'right') {
                void this.refreshActiveChaptersFromBridge();
              }
            },
            onScrollPositionChange: (top: number): void => {
              this.updateWorkspaceScroll('right', 'edit', top);
            },
            onSourceScrollChange: (anchor: PreviewFollowAnchor): void => {
              this.handlePreviewFollowSourceScroll('right', anchor);
            },
            onCompositionChange: (composing: boolean): void => {
              this.onRightCompositionChange(composing);
            },
            onCodeBlockStateChange: (active: boolean): void => {
              this.rightCodeBlockActive = active;
            },
            onLinkCompletion: (id: number, query: string): void => {
              this.provideRightWikiLinkCompletions(id, query);
            },
            // v2.14 14.2：粘贴命中剪贴板图片（右栏专业模式源码视图）
            onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
              void this.handlePastedImage('right', mime, fileName, dataB64);
            },
            onReady: (): void => {
              if (!this.workspaceSessionRestoreStarted) {
                void this.initializeWorkspaceSession();
              } else if (this.workspaceInitialRenderReady) {
                void this.readRightAndPush(this.rightFilePath);
              }
            },
            onError: (msg: string): void => {
              hilog.error(DOMAIN, TAG, '右栏编辑器 Web 加载失败');
              this.handleInitialWorkspaceSurfaceError('right', 'edit');
            }
          })
            .width('100%')
            .height('100%')
            .visibility(this.experienceMode === 'professional' && this.rightEditing
              ? Visibility.Visible : Visibility.Hidden)
          }
          if (this.workspaceWebsMounted) {
          PreviewWebView({
            bridge: this.rightPreviewBridge,
            editable: this.simplePreviewEditable('right'),
            // v1.30 30.5：该栏编辑聚焦时隐藏缩放控件，结束编辑恢复；34.3 沉浸期统一隐藏
            zoomControlsVisible: this.immersivePane !== 'right' && this.rightFilePath.length > 0 &&
              (this.experienceMode === 'simple' ? !this.rightSimpleTextFocus : !this.rightEditing),
            themeOverride: this.immersiveThemeForPane('right'),
            componentId: 'note-right-preview-web',
            onReadAsset: (relPath: string): string => { return this.readVaultAsset(relPath); },
            onScrollPositionChange: (top: number, progressPercent?: number): void => {
              this.updateWorkspaceScroll('right', 'preview', top);
              this.handleImmersiveScrollProgress('right', progressPercent);
            },
            onImageViewerStateChange: (open: boolean): void => {
              this.handleImageViewerBars(open);
            },
            onImmersiveChromeToggle: (): void => {
              this.toggleImmersiveChrome();
            },
            onPresentationState: (payload: string): void => {
              this.handlePresentationState('right', payload);
            },
            onReady: (): void => {
              if (!this.workspaceSessionRestoreStarted) {
                void this.initializeWorkspaceSession();
              }
            },
            onWikiLinkClick: (target: string): void => { void this.handleWikiLinkClick(target, 'right'); },
            onVaultLinkClick: (href: string): void => { this.handleVaultLinkClick(href, 'right'); },
            onNoteTagClick: (tag: string): void => { this.handleNoteTagClick(tag); },
            // v2.15 图片 AI 工具箱（15.2/15.3）
            onImageOcrRequest: (requestId: number, relPath: string): void => {
              void this.handleImageOcrRequest('right', requestId, relPath);
            },
            onImageSuperResRequest: (requestId: number, relPath: string): void => {
              void this.handleImageSuperResRequest('right', requestId, relPath);
            },
            onEnhancedImageConfirm: (requestId: number): void => {
              void this.handleEnhancedImageConfirm(requestId);
            },
            onEnhancedImageCancel: (requestId: number): void => {
              this.handleEnhancedImageCancel(requestId);
            },
            onOcrCopy: (text: string): void => {
              void this.copyTextToPasteboard(text, '文字');
            },
            onOcrInsert: (text: string): void => {
              this.insertOcrTextIntoPane('right', text);
            },
            // v2.14 14.2：粘贴命中剪贴板图片（右栏简单模式预览）
            onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
              void this.handlePastedImage('right', mime, fileName, dataB64);
            },
            onEditableContentChange: (content: string): void => {
              this.handleSimplePreviewEdit('right', content);
            },
            onCompositionChange: (composing: boolean): void => {
              this.onRightCompositionChange(composing);
            },
            onSimpleTextFocusChange: (focused: boolean): void => {
              this.setSimpleTextFocus('right', focused);
            },
            onCodeBlockEdit: (request: PreviewCodeEditRequest): void => {
              void this.handlePreviewCodeBlockEdit('right', request);
            },
            onTableActionMessage: (message: string): void => {
              promptAction.showToast({ message: message });
            },
            onCodeBlockEditingChange: (editing: boolean): void => {
              this.onCodeBlockEditingChange('right', editing);
            },
            onCopyCodeBlockContent: (content: string): void => {
              void this.copyCodeTextToPasteboard(content);
            },
            onCodeBlockCopyFailed: (): void => {
              promptAction.showToast({ message: '代码块已变化，未能复制' });
            },
            onSimpleFormatUnsupported: (): void => {
              promptAction.showToast({ message: '表格单元格仅支持加粗和斜体' });
            },
            onLockedContentTap: (anchor: PreviewBlockAnchor | null): void => {
              this.openBlockPropertyPanel('right', anchor);
            },
            onError: (msg: string): void => {
              hilog.error(DOMAIN, TAG, '右栏预览 Web 失败');
              this.recordBackgroundFailure('editor_preview', 'bridge', 'unknown', 'status_unknown', 'retry');
              this.handleInitialWorkspaceSurfaceError('right', 'preview');
            }
          })
            .width('100%')
            .height('100%')
            .visibility(this.experienceMode === 'simple' || !this.rightEditing
              ? Visibility.Visible : Visibility.Hidden)
          }
        this.PreviewBlockPanel('right')
        this.PreviewBlockToolbar('right')
        this.PreviewImageToolbar('right')
          if (this.rightFilePath.length === 0) {
            this.EmptyPane('right')
          }

          // v1.71 修复：右栏拖拽护盾（见 treeDragActive 声明处注释）——Web 容器
          // Stack 末位、会话期间全尺寸透明，抢先接管 ArkWeb 的栏内落点。
          if (this.treeDragActive) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .allowDrop([NOTE_REF_MIME])
              .onDragEnter((event: DragEvent): void => { this.onPaneDragEnter('right'); })
              .onDragLeave((event: DragEvent): void => { this.onPaneDragLeave('right'); })
              .onDrop((event: DragEvent): void => { this.onPaneDrop('right'); })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_card'))
        .onAreaChange((oldArea: Area, newArea: Area) => {
          this.recordBlockToolbarPaneArea('right', newArea);
          this.recordImageToolbarPaneArea('right', newArea);
        })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.recordFormatPaneArea('right', newArea);
    })
    .onClick((): void => { this.setActivePane('right', true); })
    // v1.71 拖笔记进栏打开（71.2）：右栏根作为 drop 目标，与左栏同款门控与高亮。
    .allowDrop([NOTE_REF_MIME])
    .onDragEnter((event: DragEvent): void => { this.onPaneDragEnter('right'); })
    .onDragLeave((event: DragEvent): void => { this.onPaneDragLeave('right'); })
    .onDrop((event: DragEvent): void => { this.onPaneDrop('right'); })
    .border({ width: 1, color: this.paneDropOver === 'right' ? $r('app.color.brand') : Color.Transparent })

      // v2.21 21.2：右栏顶层图片视图（盖 PaneTitle 与 Web，右栏笔记打开状态不动）。
      if (this.rightImageRelPath.length > 0) {
        VaultImagePaneView({
          vaultId: this.currentVaultId,
          relPath: this.rightImageRelPath,
          onClose: (): void => { this.rightImageRelPath = ''; }
        })
          .width('100%')
          .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }

  /**
   * 编辑区占位（真实编辑器 v0.2 M2 接入）。
   * showHingeWarning：lg 收起态专用——编辑区扩到 2/3 会跨第一条折痕。
   * 警示线位置 = 编辑区宽的 50%：第一条折痕在整体 1/3 处，编辑区占 2/3，1/3 ÷ 2/3 = 50%。
   * 折痕实际坐标只做读数（api_notes A2：真机返回不可用 / 模拟器可用），**不进布局算式**。
   */
  @Builder
  EditorPane(showHingeWarning: boolean) {
    Column() {
      // v2.34 34.3：沉浸入口已强制切预览，此栏沉浸时不可见，门控与预览栏保持一致。
      if (this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&
        this.immersivePane !== 'left') {
        this.PaneHead({ pane: 'left' })
      }
      if (this.immersivePane !== 'left') {
        this.PaneTitle({ pane: 'left' })
      }
      // v1.32 32.2 / v1.46 46.9：专业模式停靠格式栏 —— 仅源码编辑时出现，停靠内容区顶部
      if (this.experienceMode === 'professional' && this.smMode === 'edit' &&
        this.currentFilePath.length > 0 && this.immersivePane !== 'left') {
        this.ProfFormatDock('left')
      }

      Stack({ alignContent: Alignment.Bottom }) {
        Stack() {
        // M0.5 spike：CodeMirror 6 跑在 Web 组件里（web/mdeditor → rawfile/mdeditor/index.html）。
        // 内容由本页在「选中文件 / 切库」时读好下发；组件本身不碰文件 IO（硬约束 14）。
        if (this.workspaceWebsMounted) {
        EditorWebView({
          bridge: this.editorBridge,
          showLineNumbers: this.showLineNumbers,
          experienceMode: this.experienceMode,
          onSaveShortcut: (): void => { void this.flushSave(); },
          onReadAsset: (vaultId: string, relPath: string): string => {
            return this.readVaultAssetFor(vaultId, relPath);
          },
          onChange: (len: number): void => {
            // 编辑中：记长度（观察击键是否过桥正常）+ 触发防抖自动保存（M2 2.3）
            // §3.2 2026-11-15 修订：编辑器内输入即激活所属栏，文件树当前笔记高亮跟随输入光标所在栏
            if (this.activePane !== 'left') {
              this.setActivePane('left', true);
            }
            this.resetSaveFeedback();
            WorkspaceEditGuard.mark('left', this.currentVaultId, this.currentFilePath);
            this.editorDirty = true;
            if (len !== this.editorLen) {
              this.editorLen = len;
            }
            this.scheduleSave();
            this.scheduleNoteLint('left');
            if (!this.leftCodePreviewEditing && !this.leftCodeEditPending) {
              this.schedulePreviewUpdate();
            }
            void this.syncLeftContentToRight();
            if (this.activePane === 'left') {
              void this.refreshActiveChaptersFromBridge();
            }
          },
          onScrollPositionChange: (top: number): void => {
            this.updateWorkspaceScroll('left', 'edit', top);
          },
          onSourceScrollChange: (anchor: PreviewFollowAnchor): void => {
            this.handlePreviewFollowSourceScroll('left', anchor);
          },
          onCompositionChange: (composing: boolean): void => {
            this.onLeftCompositionChange(composing);
          },
          onCodeBlockStateChange: (active: boolean): void => {
            this.leftCodeBlockActive = active;
          },
          onLinkCompletion: (id: number, query: string): void => {
            this.provideWikiLinkCompletions(id, query);
          },
          // v2.14 14.2：粘贴命中剪贴板图片（左栏专业模式源码视图）
          onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
            void this.handlePastedImage('left', mime, fileName, dataB64);
          },
          onReady: (): void => {
            // 页面就绪后补一次内容加载：EditorWebView 的指令队列保证此前收到的
            // setContent 不丢。Web 容器因窗口尺寸变化重建时只重读，不先 flush 空 WebView，
            // 避免把当前笔记覆盖为空文件。
            if (!this.workspaceSessionRestoreStarted) {
              void this.initializeWorkspaceSession();
            } else if (this.workspaceInitialRenderReady) {
              void this.readAndPush(this.currentFilePath, false);
            }
          },
          onError: (msg: string): void => {
            hilog.error(DOMAIN, TAG, '编辑器 Web 加载失败');
            this.handleInitialWorkspaceSurfaceError('left', 'edit');
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.experienceMode === 'professional' && this.smMode === 'edit'
            ? Visibility.Visible : Visibility.Hidden)
        }

        if (showHingeWarning) {
          // 被内容横跨的折痕：红色虚线竖标（零宽 Column + 左边框）
          Column()
            .width(0)
            .height('100%')
            .border({ width: { left: 2 }, color: $r('app.color.danger'), style: BorderStyle.Dashed })
            .position({ x: '50%' })
          Text('被内容横跨')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.danger'))
            .position({ x: '50%', y: Space.s3 })
            .translate({ x: Space.s1 })
        }
        if (this.currentFilePath.length === 0) {
          this.EmptyPane('left')
        }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_card'))
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.recordFormatPaneArea('left', newArea);
    })
  }

  /**
   * 预览区（M3 3.1/3.2）：marked 渲染器跑在 Web 组件里（web/mdpreview → rawfile）。
   * 内容由本页在「加载文件 / 编辑器变化（500ms 防抖）/ 切预览」时推送；
   * 本地图片经 readVaultAsset 桥换 data URI。组件不碰文件 IO（硬约束 14）。
   */
  @Builder
  PreviewPane() {
    Column() {
      // v2.34 34.3：沉浸阅读期隐藏栏头/栏标题/反链/格式栏。
      if (this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&
        this.immersivePane !== 'left') {
        this.PaneHead({ pane: 'left' })
      }
      if (this.immersivePane !== 'left') {
        this.PaneTitle({ pane: 'left' })
      }
      if (this.currentFilePath.length > 0 && this.backlinksExpanded && this.backlinksPane === 'left' &&
        this.immersivePane !== 'left') {
        this.BacklinkPanel()
      }
      // v1.30 30.1/30.2 / v1.46 46.9：简单模式停靠格式栏 —— 仅编辑聚焦时出现，停靠内容区顶部
      if (this.experienceMode === 'simple' && this.currentFilePath.length > 0 &&
        this.simpleFormatBarVisible('left') && this.immersivePane !== 'left') {
        this.SimpleFormatDock('left')
      }
      Stack() {
        if (this.workspaceWebsMounted) {
        PreviewWebView({
          bridge: this.previewBridge,
          editable: this.simplePreviewEditable('left'),
          // v1.30 30.5：该栏编辑聚焦时隐藏缩放控件，结束编辑恢复；34.3 沉浸期统一隐藏
          zoomControlsVisible: this.immersivePane !== 'left' && this.currentFilePath.length > 0 &&
            (this.experienceMode === 'simple' ? !this.leftSimpleTextFocus : this.smMode === 'preview'),
          themeOverride: this.immersiveThemeForPane('left'),
          componentId: 'note-left-preview-web',
          onReadAsset: (relPath: string): string => {
            return this.readVaultAsset(relPath);
          },
          onScrollPositionChange: (top: number, progressPercent?: number): void => {
            this.updateWorkspaceScroll('left', 'preview', top);
            this.handleImmersiveScrollProgress('left', progressPercent);
          },
          onImageViewerStateChange: (open: boolean): void => {
            this.handleImageViewerBars(open);
          },
          onImmersiveChromeToggle: (): void => {
            this.toggleImmersiveChrome();
          },
          onPresentationState: (payload: string): void => {
            this.handlePresentationState('left', payload);
          },
          onReady: (): void => {
            if (!this.workspaceSessionRestoreStarted) {
              void this.initializeWorkspaceSession();
            }
          },
          onWikiLinkClick: (target: string): void => {
            void this.handleWikiLinkClick(target);
          },
          onVaultLinkClick: (href: string): void => {
            this.handleVaultLinkClick(href);
          },
          onNoteTagClick: (tag: string): void => {
            this.handleNoteTagClick(tag);
          },
          // v2.15 图片 AI 工具箱（15.2/15.3）
          onImageOcrRequest: (requestId: number, relPath: string): void => {
            void this.handleImageOcrRequest('left', requestId, relPath);
          },
          onImageSuperResRequest: (requestId: number, relPath: string): void => {
            void this.handleImageSuperResRequest('left', requestId, relPath);
          },
          onEnhancedImageConfirm: (requestId: number): void => {
            void this.handleEnhancedImageConfirm(requestId);
          },
          onEnhancedImageCancel: (requestId: number): void => {
            this.handleEnhancedImageCancel(requestId);
          },
          onOcrCopy: (text: string): void => {
            void this.copyTextToPasteboard(text, '文字');
          },
          onOcrInsert: (text: string): void => {
            this.insertOcrTextIntoPane('left', text);
          },
          // v2.14 14.2：粘贴命中剪贴板图片（左栏简单模式预览）
          onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
            void this.handlePastedImage('left', mime, fileName, dataB64);
          },
          onEditableContentChange: (content: string): void => {
            this.handleSimplePreviewEdit('left', content);
          },
          onCompositionChange: (composing: boolean): void => {
            this.onLeftCompositionChange(composing);
          },
          onSimpleTextFocusChange: (focused: boolean): void => {
            this.setSimpleTextFocus('left', focused);
          },
          onCodeBlockEdit: (request: PreviewCodeEditRequest): void => {
            void this.handlePreviewCodeBlockEdit('left', request);
          },
          onTableActionMessage: (message: string): void => {
            promptAction.showToast({ message: message });
          },
          onCodeBlockEditingChange: (editing: boolean): void => {
            this.onCodeBlockEditingChange('left', editing);
          },
          onCopyCodeBlockContent: (content: string): void => {
            void this.copyCodeTextToPasteboard(content);
          },
          onCodeBlockCopyFailed: (): void => {
            promptAction.showToast({ message: '代码块已变化，未能复制' });
          },
          onSimpleFormatUnsupported: (): void => {
            promptAction.showToast({ message: '表格单元格仅支持加粗和斜体' });
          },
          onLockedContentTap: (anchor: PreviewBlockAnchor | null): void => {
            this.openBlockPropertyPanel('left', anchor);
          },
          onError: (msg: string): void => {
            hilog.error(DOMAIN, TAG, '预览 Web 失败');
            this.recordBackgroundFailure('editor_preview', 'bridge', 'unknown', 'status_unknown', 'retry');
            this.handleInitialWorkspaceSurfaceError('left', 'preview');
          }
        })
          .width('100%')
          .height('100%')
        }
        this.PreviewBlockPanel('left')
        this.PreviewBlockToolbar('left')
        this.PreviewImageToolbar('left')
        if (this.currentFilePath.length === 0) {
          this.EmptyPane('left')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .onAreaChange((oldArea: Area, newArea: Area) => {
        this.recordBlockToolbarPaneArea('left', newArea);
        this.recordImageToolbarPaneArea('left', newArea);
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  BacklinkPanel() {
    Column() {
      Row({ space: Space.s2 }) {
        Text('反链')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)
        Text(this.backlinkPaths.length.toString())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
        Blank()
        Text(this.backlinksExpanded ? '收起' : '展开')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.brand'))
      }
      .width('100%')
      .height(Size.buttonH)
      .padding({ left: Space.s4, right: Space.s4 })
      .onClick((): void => { this.backlinksExpanded = false; })

      if (this.backlinksExpanded) {
        if (this.backlinksLoading) {
          Text('正在读取反链…')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else if (this.backlinksFailed) {
          Text('反链读取失败')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else if (this.backlinkPaths.length === 0) {
          Text(this.activeFilePath().length === 0 ? '选择笔记后可查看反链' : '暂无来源笔记')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else {
          Scroll() {
            Column() {
              ForEach(this.backlinkPaths, (path: string): void => {
                Row() {
                  Text(path)
                    .fontSize(FontSize.caption)
                    .fontColor($r('app.color.text_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .height(Space.s8)
                .padding({ left: Space.s4, right: Space.s4 })
                .onClick((): void => {
                  this.onSelectFile(path);
                })
              }, (path: string): string => path)
            }
            .width('100%')
          }
          .height(Size.itemH * 2)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  /** 库管理视图：整体替换内容区；返回走顶栏 ‹ 与 onBackPress，组件不自带（2.7c） */
  @Builder
  ManagerView() {
    VaultManagerView({
      vaults: this.vaults,
      currentVaultId: this.currentVaultId,
      shareSummaries: this.vaultManagerShareSummaries,
      onSetCurrent: (id: string): void => {
        this.doSwitchVault(id);
      },
      onShare: (id: string, focusId: string): void => {
        this.shareFlowApi?.openShareVaultFromManager(id, focusId);
      },
      onRename: (id: string): void => {
        this.openRenameDialog(id);
      },
      onDelete: (id: string): void => {
        this.openDeleteDialog(id);
      },
      onDowngrade: (id: string): void => {
        this.openDowngradeDialog(id);
      },
      onUpgrade: (id: string): void => {
        this.openUpgradeDialog(id);
      },
      onCreate: (): void => {
        this.openCreateDialog();
      },
      onImportVault: (): void => {
        void this.openImportVaultDialog('vault-manager-import-button');
      },
      // v2.38 38.4：云空间入口卡（整块在组件内按 cloudEntryVisible 门控，关闭态零渲染）
      cloudEntryVisible: cloudEntryVisible(),
      cloudPillText: cloudPillText(this.cloudSyncSnapshot.status),
      cloudPillTone: cloudPillTone(this.cloudSyncSnapshot.status),
      cloudEntrySummary: cloudConnectedSummary(this.cloudSyncSnapshot, this.cloudVaultRows.length),
      cloudFeatureEnabled: this.cloudFeatureOn,
      cloudStateReady: this.cloudFeatureOn && this.cloudSyncSnapshot.status !== 'disabled',
      migrationPendingIds: this.migrationPendingIds,
      migrationPendingDirections: this.migrationPendingDirections,
      onMigrate: (id: string): void => { void this.openMigrationDialog(id); },
      onOpenCloudSync: (): void => { this.openCloudSync(); }
    })
  }

  /** v1.76：Git 同步全屏页（顶栏由 Appbar 提供；组件内左状态/清单 + 右逐行差异 + 底部操作）。 */
  @Builder
  GitSyncPane() {
    GitSyncDialog({
      vaultId: this.gitsyncEntryId,
      singleScreen: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onBusyChange: (busy: boolean): void => { this.gitSyncBusy = busy; },
      onDismiss: (): void => { this.returnFromGitSync(); },
      onPulled: (): void => { void this.refreshWorkspaceAfterPull(); },
      onDiscarded: (): void => { void this.refreshWorkspaceAfterDiscard(); }
    })
      .width('100%')
      .height('100%')
  }

  /** v2.38：华为云空间同步全屏页（顶栏由 Appbar 提供；组件纯渲染，服务在 Index 装配）。 */
  @Builder
  CloudSyncPane() {
    CloudSyncPage({
      snapshot: this.cloudSyncSnapshot,
      cloudVaults: this.cloudVaultRows,
      singleScreen: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onTriggerSync: (): void => { void this.triggerCloudSync(); },
      onCreateCloudVault: (): void => { this.createCloudVaultFromSyncPage(); },
      onOpenSystemCloudSettings: (): void => { void this.openSystemCloudSettings(); }
    })
      .width('100%')
      .height('100%')
  }

  /** v1.81：写作统计全屏页（顶栏返回由 Appbar 承担；概览 / 年度 / 成就三视角互斥）。 */
  @Builder
  StatsPane() {
    VaultStatsPage({
      vaultName: this.currentVaultName(),
      model: this.vaultStatsModel,
      scanFailed: this.vaultStatsFailed,
      scanning: this.vaultStatsScanning,
      singleScreen: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp
    })
      .width('100%')
      .height('100%')
  }

  /** v2.13 13.10：知识图谱全屏页（自绘顶栏 + Canvas 星图；数据 / 详情 / 打开笔记全走回调）。 */
  @Builder
  GraphPane() {
    KnowledgeGraphPage({
      vaultName: this.currentVaultName(),
      singleScreen: this.isSingleScreenLayout(),
      currentNotePath: this.activeFilePath(),
      entryCenterPath: this.graphEntryCenterPath,
      loadGraphData: (): Promise<GraphData | null> => {
        return this.loadGraphDataForGraph();
      },
      readNoteText: (path: string): string => {
        return NoteService.readNote(VaultRegistry.get(), this.currentVaultId, path);
      },
      onOpenNote: (path: string): void => {
        // v2.13 缺陷修复（2026-12-06）：13.4「双击 / 打开笔记 = 直接打开并退出图谱」。
        // 首版只 onSelectFile 选了文件却没切 topView，图谱全屏页不退出、看不到笔记。
        this.onSelectFile(path, this.activePane, true);
        this.returnFromGraph();
      },
      onBack: (): void => {
        this.returnFromGraph();
      }
    })
      .width('100%')
      .height('100%')
  }

  /** v2.74：全库待办独立页（自绘页头；扫描 / 写回 / 回原文由 Index 装配，组件纯渲染）。 */
  @Builder
  TodoPane() {
    TodoPage({
      vaultName: this.currentVaultName(),
      tasks: this.todoTasks,
      hasNotes: this.todoHasNotes,
      loading: this.todoLoading,
      refreshing: this.todoRefreshing,
      failedCount: this.todoFailedCount,
      scanFailed: this.todoScanFailed,
      busyTaskId: this.todoBusyTaskId,
      errorMessage: this.todoErrorMessage,
      noticeMessage: this.todoNoticeMessage,
      updatedLabel: this.todoUpdatedLabel,
      today: this.todoToday,
      singleScreen: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp,
      onBack: (): void => { this.returnFromTodo(); },
      onRefresh: (): void => { void this.refreshTodoPage(); },
      onRetryFailed: (): void => { void this.refreshTodoPage(); },
      onToggle: (task: TodoTask): void => { void this.toggleTodoFromPage(task); },
      onOpenTask: (task: TodoTask): void => { void this.openTodoTaskSource(task); }
    })
      .width('100%')
      .height('100%')
  }

  /** v2.76：继续写轻量工作台独立页（自绘页头；数据 / 打开 / 移除 / 随机回看与待办摘要由 Index 装配）。 */
  @Builder
  ContinuePane() {
    ContinuePage({
      vaultName: this.currentVaultName(),
      recentRows: this.continueRecentRows,
      favoriteRows: this.continueFavoriteRows,
      laterRows: this.continueLaterRows,
      candidatesCount: this.continueCandidates.length,
      totalNotes: this.continueTotalNotes,
      loading: this.continueLoading,
      refreshing: this.continueRefreshing,
      failed: this.continueFailed,
      updatedLabel: this.continueUpdatedLabel,
      todoAvailable: this.currentVaultId.length > 0,
      todoLoading: this.continueTodoLoading,
      todoFailed: this.continueTodoFailed,
      todoCount: this.continueTodoCount,
      singleScreen: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp,
      onBack: (): void => { this.returnFromContinue(); },
      onRefresh: (): void => { this.refreshContinuePage(); },
      onOpenNote: (path: string): void => { this.openContinueNote(path); },
      onRemoveLater: (path: string): void => { this.removeLaterFromContinue(path); },
      onPickOlder: (): void => { this.pickOlderFromContinue(); },
      onRetryTodo: (): void => { void this.loadContinueTodo(); },
      onOpenTodo: (): void => { this.openTodoFromContinue(); }
    })
      .width('100%')
      .height('100%')
  }

  /** 设置与关于视图：整体替换内容区；返回走顶栏 ‹ 与 onBackPress（2.7c 同级） */
  @Builder
  SettingsPane() {
    SettingsView({
      breakpoint: this.breakpoint,
      singleScreenLayout: this.isSingleScreenLayout(),
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      paneWidthSummary: this.settingsPaneWidthSummary(),
      currentVaultId: this.currentVaultId,
      currentVaultNoteCount: this.currentVaultNoteCount,
      vaults: this.vaults,
      showLineNumbers: this.showLineNumbers,
      showXiaoyiDialogEntry: this.showXiaoyiDialogEntry,
      statsEnabled: this.statsEnabled,
      screenSaverIntervalMs: this.screenSaverIntervalMs,
      appThemeMode: this.appThemeMode,
      experienceMode: this.experienceMode,
      selectedCategory: this.settingsCategory,
      showCategoryList: this.isSingleScreenLayout() && !this.settingsDetail,
      showPrivacyPolicy: this.settingsPrivacyPolicyOpen,
      onSelectCategory: (category: string): void => {
        this.settingsCategory = category;
        if (category !== 'about') {
          this.settingsPrivacyPolicyOpen = false;
        }
        if (this.isSingleScreenLayout()) {
          this.settingsDetail = true;
        }
      },
      onOpenPrivacyPolicy: (): void => { this.settingsPrivacyPolicyOpen = true; },
      onClosePrivacyPolicy: (): void => { this.settingsPrivacyPolicyOpen = false; },
      onOpenHistory: (): void => { this.topView = 'history'; },
      onOpenKeyboardShortcuts: (): void => { this.keyboardShortcutsOpen = true; },
      onExportCurrentVault: (focusId: string): void => {
        this.shareFlowApi?.openShareVaultFromManager(this.currentVaultId, focusId);
      },
      onExportApplicationBackup: (): Promise<ApplicationBackupOutcome> => {
        return this.exportApplicationBackup();
      },
      onChooseApplicationBackup: (): Promise<ApplicationBackupOutcome> => {
        return this.appBackupService().chooseBackup();
      },
      onPrepareApplicationRestore: (): Promise<boolean> => this.prepareForApplicationRestore(),
      onRestoreApplicationBackup: (): Promise<ApplicationBackupOutcome> => {
        return this.appBackupService().restoreBackup();
      },
      onApplicationRestoreCompleted: (): Promise<void> => this.applicationRestoreCompleted(),
      onApplicationRestoreFailed: (status: string): void => this.applicationRestoreFailed(status),
      onCancelApplicationBackup: (): void => this.applicationBackupService?.cancelPending(),
      onResetSplit: (): void => { this.resetSplitLayout(); },
      onShowLineNumbersChange: (show: boolean): void => { this.setShowLineNumbers(show); },
      onShowXiaoyiDialogEntryChange: (show: boolean): void => { this.setShowXiaoyiDialogEntry(show); },
      onStatsEnabledChange: (enabled: boolean): void => { this.setStatsEnabled(enabled); },
      cloudSyncFeatureEnabled: this.cloudFeatureOn,
      onCloudSyncFeatureChange: (enabled: boolean): void => { this.setCloudSyncFeatureEnabled(enabled); },
      onScreenSaverIntervalChange: (ms: number): void => { this.setScreenSaverInterval(ms); },
      onAppThemeModeChange: (mode: AppThemeMode): void => { this.setAppThemeMode(mode); },
      onExperienceModeChange: (mode: EditorExperienceMode): void => { void this.selectEditorExperience(mode); },
      // v2.39 格式栏按钮自定义：完整七行显隐 / 拖拽重排 / 恢复默认，动作 id 由 Policy 约束。
      formatDockActions: this.formatDockActions,
      onFormatDockActionVisibleChange: (id: FormatDockActionId, visible: boolean): void => {
        this.setFormatDockActionVisible(id, visible);
      },
      onFormatDockActionReorder: (from: number, to: number): void => {
        this.reorderFormatDockAction(from, to);
      },
      onFormatDockReset: (): void => { this.resetFormatDockActions(); }
    })
  }

  @Builder
  AgentPane() {
    AgentWorkspace({
      vaultId: this.currentVaultId,
      vaults: this.vaults,
      noteCount: this.currentVaultNoteCount,
      breakpoint: this.breakpoint,
      singleLandscape: this.isSingleLandscape(),
      navToggleSeq: this.agentHamburgerSeq,
      renameCurrentSeq: this.agentRenameSeq,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      navigationWidthVp: this.agentNavigationWidth(),
      splitDragging: this.splitDragging,
      refreshSeq: this.treeSeq,
      onTitleChanged: (title: string): void => { this.agentTitle = title; },
      isUnsaved: (path: string): boolean => path === this.currentFilePath && this.editorDirty,
      onOpenNote: (path: string): void => { this.openAgentNote(path); },
      onSwitchVault: (id: string): void => { this.doSwitchVault(id); },
      onManageVaults: (): void => { void this.openVaultManager('agent'); },
      onOpenStats: (): void => {
        void this.openVaultStats('agent', 'agent-stats-streak-chip');
      },
      statsStreakDays: this.vaultStatsModel.streakDays,
      statsTotalDays: this.vaultStatsModel.totalDays,
      statsScanning: this.vaultStatsScanning || this.vaultStatsFailed,
      statsWeekFlags: this.statsWeekFlags(),
      statsTodayIndex: todayDayIndexMondayZero(),
      statsEnabled: this.statsEnabled,
      onImportVault: (): void => { void this.openImportVaultDialog('vault-switcher-trigger'); },
      onNavigationDragStart: (): void => { this.startNavigationDrag(true); },
      onNavigationDrag: (offsetX: number): void => { this.updateNavigationDrag(offsetX, true); },
      onSplitDragEnd: (): void => { this.endSplitDrag(); },
      onSplitReset: (): void => { this.resetSplitLayout(); },
      onNotesChanged: (): void => { this.refreshFileTree(); }
    })
  }

}
