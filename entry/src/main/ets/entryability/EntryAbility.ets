import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { breakpointFromWidthVp } from '../model/Breakpoint';
import {
  APP_SYSTEM_THEME_STORAGE_KEY,
  APP_THEME_MODE_STORAGE_KEY,
  AppTheme,
  AppThemeMode,
  appThemeForColorMode,
  colorModeForAppThemeMode,
  normalizeAppThemeMode,
  readSystemAppTheme,
  resolveAppThemeForMode
} from '../common/AppTheme';
import { AppThemePreferenceStore } from '../model/AppThemePreferenceStore';
import { VaultRegistry } from '../model/VaultRegistry';
import { AgentMemoryStore } from '../model/AgentMemoryStore';
import { AgentConfigStore } from '../model/AgentConfigStore';
import { AgentRuntime } from '../model/AgentRuntime';
import { NoteDraftService } from '../model/NoteDraftService';
import {
  ExternalVaultAuthorizationService, ExternalPermissionStatus
} from '../model/ExternalVaultAuthorization';
import { createExternalVaultAuthorization } from '../model/ExternalVaultAuthorizationDevice';
import { CrashGuard } from '../common/CrashGuard';
import { FullTextSearchService } from '../model/FullTextSearchService';
import { createSearchStore } from '../model/SearchStoreDevice';
import { ShareIngestPayload, ShareIngestService } from '../model/ShareIngestService';
import { LaunchShortcutPayload, LaunchShortcutService } from '../model/LaunchShortcutService';
import { ApplicationBackupService } from '../model/ApplicationBackupService';
import { SystemBarController } from '../model/SystemBarController';
import { DeviceSystemBarPort } from '../model/SystemBarDevice';
import { initializeRemoteConfigSdk } from '../model/RemoteConfigSdk';

const DOMAIN = 0x0000;
const TAG = 'EntryAbility';
/**
 * 折痕/FoldStatus 校准日志 tag。
 * 三折叠三屏态的 getFoldStatus 返回值官方未记载（api_notes.md A1 ❓），
 * 这些日志只用于真机采集数据点（TODO(真机校准)），不做任何形态映射、不参与布局计算。
 */
const FOLD_TAG = 'FoldCalibration';

interface ColorModeObserver {
  onColorModeUpdated: (colorMode: ConfigurationConstant.ColorMode) => void;
  /**
   * systemConfiguration.UpdatedCallback 的字号成员（API 24，api_notes.md AA2）。
   * v1.10 系统字号：fp 字号由系统按 followSystem 自动缩放（AA1），这里只打校准日志。
   */
  onFontSizeScaleUpdated?: (fontSizeScale: number) => void;
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private vaultRegistry: VaultRegistry | null = null;
  private externalVaultAuthorization: ExternalVaultAuthorizationService | null = null;
  private restoringExternalPermissions: boolean = false;
  /**
   * ArkWeb 内核预热一次性守卫（应用进程生命周期内只预热一次）。
   * 详见 preheatWebEngine() 与冷启动性能优化文档 §8。
   */
  private webEnginePreheatStarted: boolean = false;
  /** onCreate 保留启动 Want —— 调试直达参数在这里面（见 resolveInitialPage）。 */
  private debugLaunchWant: Want | null = null;
  private colorModeObserverRegistered: boolean = false;
  private readonly keyboardAvoidAreaListener = (options: window.AvoidAreaOptions): void => {
    if (options.type === window.AvoidAreaType.TYPE_KEYBOARD) {
      this.publishKeyboardInset(options.area);
      return;
    }
    // v1.57 57.2：导航条避让高度同源发布（qa/2026-11-13 手势条问答；
    // 三折叠各形态高度未记载，禁止硬编码，页面侧 px2vp 消费）
    if (options.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.publishNavIndicatorInset(options.area);
      return;
    }
    // v2.34 34.1：状态栏避让高度（TYPE_SYSTEM 的 topRect，含状态栏；api_notes AV3）。
    // 三折叠三形态高度未记载，一律动态值，禁止硬编码原型 28px。
    if (options.type === window.AvoidAreaType.TYPE_SYSTEM) {
      this.publishStatusBarInset(options.area);
    }
  };
  private readonly colorModeObserver: ColorModeObserver = {
    onColorModeUpdated: (colorMode: ConfigurationConstant.ColorMode): void => {
      this.publishAppTheme(colorMode);
    },
    onFontSizeScaleUpdated: (fontSizeScale: number): void => {
      // v1.10 校准日志（AA2）+ v1.39 39.2/39.7：发布到 AppStorage，
      // Index 的分栏下限按 k=clamp(值,1,1.45) 实时重算，只钳制布局不改写保存比例（39.3）。
      AppStorage.setOrCreate('fontSizeScale', fontSizeScale);
      hilog.info(DOMAIN, TAG, '系统字号缩放变化 fontSizeScale=%{public}s', fontSizeScale.toString());
    }
  };
  /** 上一次断点档位，用于判断档位切换才打校准日志（避免同档位重复刷屏）。 */
  private lastBreakpoint: string = '';

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
    // v1.46：全局 JS_CRASH 兜底（api_notes L-20；setDefaultErrorHandler 仅主线程，
    // onCreate 即主线程）。调用侧 try-catch（FocusRequest.safely 等）仍是第一防线。
    CrashGuard.install();
    // v2.69：只初始化 AGC 远程配置 SDK；本版不拉取、不读取、不应用配置，不影响任何业务行为。
    initializeRemoteConfigSdk(this.context);
    this.debugLaunchWant = want;
    // v1.56 56.2：分享拉起的冷启动路径。getSharedData 必须在 onCreate / onNewWant
    // 里调（官方 FAQ：不能在 onForeground 取数）；解析是异步 IPC，载荷就绪后才写
    // AppStorage —— Index 的 @Watch 兜晚到、aboutToAppear 兜早到，两头都覆盖。
    this.handleSharedWant(want);
    // v2.0 2.0.2：应用图标静态快捷方式拉起的冷启动路径（api_notes AO1）。
    this.handleShortcutWant(want);
  }

  /**
   * v1.56 56.2：分享拉起的热启动路径（App 已在运行）。与 onCreate 同一入口，
   * 转发机制同一条（AppStorage + 时间戳 nonce），Index 不区分冷热来源。
   */
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onNewWant');
    this.handleSharedWant(want);
    // v2.0 2.0.2：静态快捷方式的热启动路径（App 已在后台）。
    this.handleShortcutWant(want);
  }

  /**
   * v2.0 2.0.2：应用图标静态快捷方式（冷 / 热同入口）。shortcuts_config.json 的
   * wants[].parameters 动作值经 AppStorage['launchShortcut'] 转发，Index
   * `@StorageProp + @Watch` 消费；普通启动（无参数 / 未知动作）零行为变化。
   * 依据 api_notes AO1；转发范式同 v1.56 incomingShare。
   */
  private handleShortcutWant(want: Want): void {
    const action: string = LaunchShortcutService.actionFromParameters(want.parameters);
    if (action.length === 0) {
      return;
    }
    const payload: LaunchShortcutPayload = LaunchShortcutService.buildPayload(action, Date.now());
    AppStorage.setOrCreate(LaunchShortcutService.STORAGE_KEY, JSON.stringify(payload));
    hilog.info(DOMAIN, TAG, '静态快捷方式拉起 action=%{public}s', action);
  }

  /** 只处理 sendData want；正常桌面启动等零行为变化（v1.56 需求文档 56.2）。 */
  private handleSharedWant(want: Want): void {
    if (want.action !== ShareIngestService.ACTION_SEND_DATA) {
      return;
    }
    void this.resolveSharedWant(want);
  }

  /**
   * 解析分享 want → 载荷 → AppStorage['incomingShare']。
   * 2026-11-15 冷启动优化（XT2 trace）：systemShare（@kit.ShareKit）拆到设备层
   * ShareIngestDevice 动态 import —— 分享拉起才加载。getSharedData 仍须在
   * onCreate / onNewWant 路径发起（官方 FAQ：不能在 onForeground 取数），
   * 解析异步 IPC 完成后才写 AppStorage；Index 的 @Watch 兜晚到、aboutToAppear 兜早到。
   */
  private async resolveSharedWant(want: Want): Promise<void> {
    try {
      const deviceModule: ESObject = await import('../model/ShareIngestDevice');
      const resolvePayload: (want: Want) => Promise<ShareIngestPayload> =
        deviceModule.resolveSharedWantPayload;
      const payload: ShareIngestPayload = await resolvePayload(want);
      this.publishIncomingShare(payload);
    } catch (_error) {
      // 设备层内部已全捕获；动态 import 失败等兜底也发错误载荷，Index 侧提示「无法读取分享内容」。
      this.publishIncomingShare(ShareIngestService.errorPayload('无法读取分享内容', Date.now()));
    }
  }

  private publishIncomingShare(payload: ShareIngestPayload): void {
    AppStorage.setOrCreate(ShareIngestService.STORAGE_KEY, JSON.stringify(payload));
  }

  /**
   * v1.5 临时核实直达（2026-10-31，与 ExternalDirProbePage 同生共死，正式实现落地后删除）：
   * `aa start -a EntryAbility -b com.jxg.huaweiobsidian --ps yaoshi_debug_page pages/ExternalDirProbePage`
   * 可以不经 Index 直接落到核实页 —— 设备上只有样例库（非 Git 库）时，
   * SyncPage 的入口根本不出现，人工走不到核实页。白名单只收当前唯一核实页，
   * 其他值一律回落 Index，不构成通用路由能力。
   */
  private resolveInitialPage(): string {
    const parameters = this.debugLaunchWant?.parameters;
    if (parameters !== undefined && parameters !== null) {
      const requested = parameters['yaoshi_debug_page'];
      if (typeof requested === 'string' && requested === 'pages/ExternalDirProbePage') {
        hilog.info(DOMAIN, TAG, '%{public}s', '调试直达 pages/ExternalDirProbePage');
        return requested;
      }
    }
    return 'pages/Index';
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    // v2.67：在首帧 / 备份恢复页加载前发布持久化主题，避免先按系统主题渲染再跳变。
    this.prepareAppTheme();

    // Interrupted whole-app restore must be rolled back before registry initialization can inspect or repair roots.
    try {
      ApplicationBackupService.recoverInterrupted(this.context);
    } catch (error) {
      const detail: string = error instanceof Error ? error.message : '应用备份恢复状态尚未确认。';
      AppStorage.setOrCreate('applicationBackupRecoveryError', detail);
      hilog.error(DOMAIN, TAG, '应用备份恢复检查失败，阻止打开数据：%{public}s', detail);
      windowStage.loadContent('pages/ApplicationBackupRecoveryPage', (loadError) => {
        if (loadError.code) {
          hilog.error(DOMAIN, TAG, '恢复说明页面加载失败 code=%{public}d', loadError.code);
          return;
        }
        this.applyPersistedAppThemeMode();
      });
      return;
    }

    // 库注册表单例初始化：必须先于 loadContent，页面侧才能直接 VaultRegistry.get()
    const registry: VaultRegistry = VaultRegistry.initialize(this.context);
    this.vaultRegistry = registry;
    this.externalVaultAuthorization = createExternalVaultAuthorization(this.context);
    AgentConfigStore.initialize(this.context);
    AgentMemoryStore.initialize(registry);
    AgentRuntime.initialize(registry);
    NoteDraftService.cleanupOrphans(registry);
    // v1.40：注入持久搜索索引的设备侧存储与注册表（40.1），并清理已删库的孤儿索引（40.9）。
    FullTextSearchService.configure(createSearchStore(this.context), registry);
    void FullTextSearchService.cleanupOrphans();

    // ===== 断点系统（T007）=====
    // 断点只由窗口宽度（vp）计算：window.on('windowSizeChange') + px2vp() 是官方推荐的
    // 统一断点机制（api_notes.md A3 ✅）。
    // 不用 getFoldDisplayMode() 做形态分支：该接口不返回全部形态值（api_notes.md A3）。
    const appContext = this.context.getApplicationContext();
    try {
      appContext.onSystemConfigurationUpdated(this.colorModeObserver);
      this.colorModeObserverRegistered = true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '系统主题监听注册失败 code=%{public}d', err.code);
    }
    // v1.10 系统字号：启动时打一次当前缩放系数，供模拟器/真机核对 followSystem 生效（AA1/AA2）。
    const startFontSizeScale: number = this.context.config?.fontSizeScale ?? 1;
    hilog.info(DOMAIN, TAG, '启动系统字号缩放 fontSizeScale=%{public}s', startFontSizeScale.toString());
    // v1.39 39.7：loadContent 前发布初始字号，页面首帧就能拿到正确下限（AA2）。
    AppStorage.setOrCreate('fontSizeScale', startFontSizeScale);

    try {
      this.mainWindow = windowStage.getMainWindowSync();
      // loadContent 前补算初始断点：windowSizeChange 只在尺寸变化时触发，
      // 首帧等不到事件，不补算会出现「初始 sm、展开后才正确」的一帧错档。
      const props: window.WindowProperties = this.mainWindow.getWindowProperties();
      this.applyWindowSize(props.windowRect.width, props.windowRect.height);
      this.mainWindow.on('windowSizeChange', (size: window.Size) => {
        this.applyWindowSize(size.width, size.height);
      });
      this.mainWindow.on('avoidAreaChange', this.keyboardAvoidAreaListener);
      this.publishKeyboardInset(this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD));
      this.publishNavIndicatorInset(this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR));
      // v2.34 34.1：loadContent 前补发初始状态栏高度，页面首帧即可正确避让。
      this.publishStatusBarInset(this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM));
      // v2.34：系统栏显隐 / 内容色唯一收口，注入主窗口端口（全应用共用此句柄，不新建窗口服务）。
      // v2.42：先发布初始沉浸态 false（应用启动默认全显），再注入端口回调；
      // 控制器后续在档位变化时经 onImmersiveChange 同步该键，页面据此门控手动 clearance。
      AppStorage.setOrCreate('systemBarsImmersive', false);
      SystemBarController.get().initialize(new DeviceSystemBarPort(this.mainWindow, (immersive: boolean): void => {
        AppStorage.setOrCreate('systemBarsImmersive', immersive);
      }));
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '断点监听注册失败 code=%{public}d', err.code);
    }

    // ===== 折痕 / FoldStatus 数据采集日志点（T014，TODO(真机校准)）=====
    this.registerFoldCalibrationLogging();

    // v1.82 审核整改：不再预置首装样例库（1.9.0 提审因审核指南 3.4 被拒）；
    // 全新安装仅由注册表创建空白「我的笔记」，既有安装的教程库不迁移、不删除。
    //
    // 冷启动优化 P4（2026-12-09，XT2 insight profile）：外部库持久授权恢复是逐库
    // 异步 IPC（checkPersistentPermission + activatePermission），原实现把 loadContent
    // 挂在它的 .then 上——无外部库时也被迫等一个微任务往返，有外部库时按库数线性
    // 阻塞首帧。授权恢复只是「激活已持久化的权限」，不是页面首帧的前置：Index 首帧
    // 只读注册表元数据，外部库真正读写由 VaultAccess 独立校验、失败有 UI 提示；
    // 其写出的 externalVaultAuthorizationStatuses 当前无 ArkUI 消费方。故两者解耦，
    // loadContent 立即执行，授权恢复在后台并行（onForeground 仍会再次兜底恢复）。
    void this.restoreExternalVaultPermissions();
    windowStage.loadContent(this.resolveInitialPage(), (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. code=%{public}d', err.code);
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
      // v2.67：SDK 要求 window 创建且页面加载完成后才能调用 setColorMode（api_notes AZ1）。
      this.applyPersistedAppThemeMode();
    });

    // 冷启动优化 §8：首帧路径已交出去，把 ArkWeb 内核 DLL 预加载安排到下一个主线程任务，
    // 与启动遮罩展示并行。跳过启动页 / 1500ms 延迟挂载真正创建工作区 NWeb 时，内核已就绪，
    // 省掉挂载后那段内核初始化的同步成本。setTimeout 回调仍在主线程，满足
    // initializeWebEngine「禁止在异步线程调用」的约束（详见 preheatWebEngine）。
    setTimeout((): void => {
      this.preheatWebEngine();
    }, 0);

  }

  /**
   * 冷启动预热 ArkWeb 内核（2026-12-11，纯代码修复豁免，见冷启动性能优化文档 §8）。
   *
   * 背景：工作区 4 个 EditorWebView / PreviewWebView 在用户跳过启动页或 1500ms 延迟
   * 到期时才真正创建 NWeb；而 ArkWeb 内核 DLL 加载 + 全局初始化是其后一段不可忽略的
   * 同步成本（冷启动文档 §1 实测内核初始化 + 渲染进程 fork 合计约 1.5s）。
   * `WebviewController.initializeWebEngine()`（SDK @ohos.web.webview.d.ts，@since 9，
   * API 26 可用）在任何 Web 组件创建前预加载内核，把这部分成本从「点击/挂载之后」
   * 挪到启动遮罩展示期间并行消化。
   *
   * 约束（SDK JSDoc 原文要求）：
   * - 全局生效，一个应用生命周期只需调一次 —— 用 webEnginePreheatStarted 幂等；
   * - 禁止在异步线程调用，否则系统崩溃 —— 本方法只经主线程 setTimeout 回调进入，
   *   不进任何并发任务池，也不交给后台线程；
   * - 预热失败不阻断启动：后续创建 Web 组件时内核仍会自行初始化，仅退回旧体感，
   *   故整体 try-catch 兜底并记日志。
   */
  private preheatWebEngine(): void {
    if (this.webEnginePreheatStarted) {
      return;
    }
    this.webEnginePreheatStarted = true;
    try {
      webview.WebviewController.initializeWebEngine();
      hilog.info(DOMAIN, TAG, '%{public}s', 'ArkWeb 内核预热完成');
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'ArkWeb 内核预热失败 code=%{public}d，退回 Web 组件创建时自行初始化',
        err.code);
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
    try {
      if (this.mainWindow !== null) {
        // v2.34 34.6：窗口销毁前兜底恢复全显，防异常路径把系统栏遗留为隐藏。
        SystemBarController.get().restoreAll();
        this.mainWindow.off('windowSizeChange');
        this.mainWindow.off('avoidAreaChange', this.keyboardAvoidAreaListener);
        this.mainWindow = null;
      }
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'windowSizeChange 注销失败 code=%{public}d', err.code);
    }
    try {
      // off 不传 callback = 注销本事件全部订阅（本类只订阅一处，安全）
      display.off('foldStatusChange');
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'foldStatusChange 注销失败 code=%{public}d', err.code);
    }
    if (this.colorModeObserverRegistered) {
      try {
        this.context.getApplicationContext().offSystemConfigurationUpdated(this.colorModeObserver);
        this.colorModeObserverRegistered = false;
      } catch (error) {
        const err = error as BusinessError;
        hilog.error(DOMAIN, TAG, '系统主题监听注销失败 code=%{public}d', err.code);
      }
    }
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    // AppFreeze 缓解（2026-11-28，纯代码修复豁免）：后台时常驻 Web 调 onInactive()
    // 退出激活态、回前台 onActive()，降低 ArkWeb 主线程动态帧率决策的暴露面。
    // 详见 docs/harmonyos/api_notes.md（AppFreeze：ArkWeb 输入时间查询阻塞）。
    AppStorage.setOrCreate('appInForeground', true);
    // v2.34 34.6：回前台后系统栏可能被系统重置，按控制器账本重新断言当前沉浸诉求。
    SystemBarController.get().reassert();
    // v2.67：后台期间系统明暗可能已变化；回前台按真实系统明暗重算，固定模式仍保持不变。
    this.refreshAppThemeFromSystem();
    void this.restoreExternalVaultPermissions();
  }

  /** 文件授权跨应用 / 设备重启后需显式激活；失败只发布状态，不影响应用启动或删除注册记录。 */
  private async restoreExternalVaultPermissions(): Promise<void> {
    const registry: VaultRegistry | null = this.vaultRegistry;
    const authorization: ExternalVaultAuthorizationService | null = this.externalVaultAuthorization;
    if (registry === null || authorization === null || this.restoringExternalPermissions) {
      return;
    }
    this.restoringExternalPermissions = true;
    try {
      const statuses: ExternalPermissionStatus[] = await authorization.restoreRegistered(registry.list());
      AppStorage.setOrCreate('externalVaultAuthorizationStatuses', JSON.stringify(statuses));
    } catch (error) {
      // restoreRegistered 已逐库捕获系统错误；此兜底确保授权异常不会阻断正常库启动。
      AppStorage.setOrCreate('externalVaultAuthorizationStatuses', '[]');
    } finally {
      this.restoringExternalPermissions = false;
    }
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    void AgentMemoryStore.flushPending().catch((): void => {
      hilog.error(DOMAIN, TAG, 'Agent 草稿后台保存失败；保留原会话文件');
    });
    AppStorage.setOrCreate('appInForeground', false);
  }

  /**
   * 断点计算与写入：宽度 vp → 半开区间判档 → AppStorage（key：breakpoint / windowWidthVp）。
   * UI 层用 @StorageProp('breakpoint') / @StorageProp('windowWidthVp') 消费。
   */
  private applyBreakpoint(widthVp: number): void {
    AppStorage.setOrCreate('windowWidthVp', widthVp);
    const bp: string = breakpointFromWidthVp(widthVp);
    if (bp !== this.lastBreakpoint) {
      this.lastBreakpoint = bp;
      this.logFoldCalibration(widthVp, bp);
    }
    AppStorage.setOrCreate('breakpoint', bp);
    // 每次尺寸变化都刷新 foldStatus（不受档位是否变化影响），供状态栏调试读数
    AppStorage.setOrCreate('foldStatus', this.collectFoldStatus());
    // 折痕只落 px，换算放到页面侧（UI 上下文）——官方提醒 px2vp 依赖窗口像素密度，
    // 在 UIAbility 早期生命周期换算可能异常
    AppStorage.setOrCreate('creasePx', this.collectCreasePx());
  }

  private publishKeyboardInset(area: window.AvoidArea): void {
    const keyboardHeightPx: number = area.visible ? area.bottomRect.height : 0;
    AppStorage.setOrCreate('keyboardInsetPx', Math.max(0, keyboardHeightPx));
  }

  /** v1.57 57.2：底部导航条避让高度（px），存 px 页面侧换算（同 keyboardInsetPx / creasePx 口径）。 */
  private publishNavIndicatorInset(area: window.AvoidArea): void {
    AppStorage.setOrCreate('navIndicatorHeightPx', Math.max(0, area.bottomRect.height));
  }

  /** v2.34 34.1：顶部状态栏避让高度（px），存 px 页面侧 px2vp 换算（api_notes AV3，禁止硬编码）。 */
  private publishStatusBarInset(area: window.AvoidArea): void {
    AppStorage.setOrCreate('statusBarHeightPx', Math.max(0, area.topRect.height));
  }

  private publishAppTheme(colorMode: ConfigurationConstant.ColorMode | undefined): void {
    // 观察者给的是系统明暗；再读独立外观服务交叉确认，用户固定模式时不改写已保存的模式选择。
    const mode: AppThemeMode = normalizeAppThemeMode(AppStorage.get<string>(APP_THEME_MODE_STORAGE_KEY));
    this.publishAppThemeState(mode, readSystemAppTheme(appThemeForColorMode(colorMode)));
  }

  /** 回前台补算：外观服务优先；不可用时沿用已知系统明暗，再退回应用配置。 */
  private refreshAppThemeFromSystem(): void {
    const mode: AppThemeMode = normalizeAppThemeMode(AppStorage.get<string>(APP_THEME_MODE_STORAGE_KEY));
    const trackedSystemTheme: string | undefined = AppStorage.get<string>(APP_SYSTEM_THEME_STORAGE_KEY);
    let fallback: AppTheme = appThemeForColorMode(this.context.config?.colorMode);
    if (trackedSystemTheme === 'light' || trackedSystemTheme === 'dark') {
      fallback = trackedSystemTheme;
    }
    this.publishAppThemeState(mode, readSystemAppTheme(fallback));
  }

  /** 首帧前读取外观偏好并发布主题三键（模式 / 上次系统明暗 / 有效明暗）。 */
  private prepareAppTheme(): void {
    let fallback: AppTheme = appThemeForColorMode(this.context.config?.colorMode);
    const trackedSystemTheme: string | undefined = AppStorage.get<string>(APP_SYSTEM_THEME_STORAGE_KEY);
    if (trackedSystemTheme === 'light' || trackedSystemTheme === 'dark') {
      // 同进程重建 Ability 时 config 可能带应用级覆盖，以对外观服务的失败兜底为准。
      fallback = trackedSystemTheme;
    }
    const systemTheme: AppTheme = readSystemAppTheme(fallback);
    let mode: AppThemeMode = 'system';
    try {
      mode = new AppThemePreferenceStore(this.context).load();
      this.publishAppThemeState(mode, systemTheme);
    } catch (error) {
      // 偏好不可用时不能阻断启动，回退默认跟随系统。
      this.publishAppThemeState('system', systemTheme);
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '读取外观主题偏好失败，回退跟随系统 code=%{public}d', err.code);
    }
  }

  private publishAppThemeState(mode: AppThemeMode, systemTheme: AppTheme): void {
    const normalizedMode: AppThemeMode = normalizeAppThemeMode(mode);
    AppStorage.setOrCreate(APP_THEME_MODE_STORAGE_KEY, normalizedMode);
    AppStorage.setOrCreate(APP_SYSTEM_THEME_STORAGE_KEY, systemTheme);
    AppStorage.setOrCreate('appTheme', resolveAppThemeForMode(normalizedMode, systemTheme));
  }

  /** 页面加载完成后把当前用户模式应用到系统颜色模式（system → NOT_SET）。 */
  private applyPersistedAppThemeMode(): void {
    const mode: AppThemeMode = normalizeAppThemeMode(AppStorage.get<string>(APP_THEME_MODE_STORAGE_KEY));
    try {
      this.context.getApplicationContext().setColorMode(colorModeForAppThemeMode(mode));
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, '应用外观主题失败 code=%{public}d', err.code);
    }
  }

  /** 同一窗口尺寸事件同时更新宽高，布局依据当前窗口，不假设设备折痕坐标。 */
  private applyWindowSize(widthPx: number, heightPx: number): void {
    this.applyBreakpoint(px2vp(widthPx));
    AppStorage.setOrCreate('windowHeightVp', px2vp(heightPx));
  }

  /**
   * 采集折痕中心 x（**px**，多条逗号分隔），优先实时接口、失败回退旧接口。
   *
   * 两个接口都试一遍是为了横向对比：
   * - `display.getLiveCreaseRegion()`   —— @since 20，官方答复推荐（SDK 实证：同步返回 FoldCreaseRegion）
   * - `display.getCurrentFoldCreaseRegion()` —— 旧接口，实测五种形态恒为 372,372（api_notes A2）
   *
   * ⚠️ 只读数与日志，绝不进布局算式（A3 / A6：栏宽只由窗口宽决定）。取不到返回 '-'，不抛出。
   */
  private collectCreasePx(): string {
    const current: string = this.readCreasePx(false);
    const live: string = this.readCreasePx(true);
    hilog.info(DOMAIN, FOLD_TAG, 'TODO(真机校准) crease current=%{public}s live=%{public}s', current, live);
    return (live !== '-') ? live : current;
  }

  /** 读一个折痕接口，返回各 rect 中心 x（px）逗号串；顺带把 left/宽/高打进日志（判折痕方向要用） */
  private readCreasePx(useLive: boolean): string {
    try {
      // ⚠️ 官方示例代码写的 display.getLiveCreaseRegion() 编译不过 —— SDK 实测它是
      // interface Display 的**实例方法**（@ohos.display.d.ts:1432，@since 20），
      // 而 getCurrentFoldCreaseRegion() 才是模块函数（同文件 425 行）。必须走实例。
      const region: display.FoldCreaseRegion =
        useLive ? display.getDefaultDisplaySync().getLiveCreaseRegion()
          : display.getCurrentFoldCreaseRegion();
      const rects: Array<display.Rect> = region.creaseRects;
      if (rects.length === 0) {
        return '-';
      }
      let out: string = '';
      for (let i = 0; i < rects.length; i++) {
        const center: number = rects[i].left + rects[i].width / 2;
        out += (i === 0 ? '' : ',') + Math.round(center).toString();
        hilog.info(DOMAIN, FOLD_TAG, 'crease %{public}s [%{public}d] left=%{public}d w=%{public}d h=%{public}d',
          useLive ? 'LIVE' : 'CURRENT', i, rects[i].left, rects[i].width, rects[i].height);
      }
      return out;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, FOLD_TAG, '折痕采集失败 %{public}s code=%{public}d',
        useLive ? 'LIVE' : 'CURRENT', err.code);
      return '-';
    }
  }

  /**
   * 采集 display.getFoldStatus() 供 UI 调试显示（状态栏右下角 FS: 值）。
   * 三折叠三屏态返回值官方未记载（api_notes A1），这里是唯一的第一手读数通道。
   * 失败返回 -1，不抛出，避免影响启动。
   */
  private collectFoldStatus(): number {
    try {
      const status: display.FoldStatus = display.getFoldStatus();
      return status as number;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, FOLD_TAG, 'foldStatus 采集失败 code=%{public}d', err.code);
      return -1;
    }
  }

  /**
   * 折痕/FoldStatus 校准日志（T014）。
   * 只打印数据点：getFoldStatus 返回值（含三屏态，官方未记载 api_notes A1 ❓）、
   * getCurrentFoldCreaseRegion 折痕 Rect、窗口 vp 宽。
   * TODO(真机校准)：真机采集后回填 docs/harmonyos/，本版本不做任何形态映射。
   */
  private logFoldCalibration(widthVp: number, bp: string): void {
    try {
      const foldable: boolean = display.isFoldable();
      const status: display.FoldStatus = display.getFoldStatus();
      const crease: display.FoldCreaseRegion = display.getCurrentFoldCreaseRegion();
      hilog.info(DOMAIN, FOLD_TAG,
        'TODO(真机校准) 断点=%{public}s 窗口宽=%{public}dvp 可折叠=%{public}s foldStatus=%{public}s 折痕区域=%{public}s',
        bp, Math.round(widthVp), foldable ? '是' : '否',
        JSON.stringify(status), JSON.stringify(crease));
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, FOLD_TAG, '折痕/FoldStatus 采集失败 code=%{public}d', err.code);
    }
  }

  /**
   * 订阅物理折叠状态变化（T014）：仅打印数据点。
   * 注意：display.on/off('foldStatusChange') 是 display 命名空间的模块级函数
   * （SDK @ohos.display.d.ts line246），不是 Display 实例方法，直接命名空间调用。
   * 三折叠三屏态返回值官方未记载（api_notes A1 ❓）——不硬编码映射，留 TODO(真机校准)。
   */
  private registerFoldCalibrationLogging(): void {
    try {
      display.on('foldStatusChange', (foldStatus: display.FoldStatus) => {
        const widthVp: number = AppStorage.get<number>('windowWidthVp') ?? -1;
        // 物理折叠变化时同步刷新状态栏读数
        AppStorage.setOrCreate('foldStatus', foldStatus as number);
        AppStorage.setOrCreate('creasePx', this.collectCreasePx());
        hilog.info(DOMAIN, FOLD_TAG,
          'TODO(真机校准) foldStatusChange → foldStatus=%{public}s 窗口宽=%{public}dvp',
          JSON.stringify(foldStatus), Math.round(widthVp));
      });
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, FOLD_TAG, 'foldStatusChange 订阅失败 code=%{public}d', err.code);
    }
  }
}
