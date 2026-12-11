/**
 * SystemBarController.ets —— 系统栏（状态栏 / 导航条）显隐与内容色的**唯一收口**
 *
 * v2.34「场景级沉浸」（需求 34.1 / 34.4 / 34.6）。设计原则：
 * - 全应用共用同一个主窗口句柄（EntryAbility onWindowStageCreate 取得的 mainWindow），
 *   不新建窗口、不重复造窗口管理服务；设备侧只经 SystemBarPort 适配 window.Window。
 * - 本文件是**纯状态机**：不 import @kit.ArkUI，可进 node vm 单测（同 LaunchShortcutService 惯例）。
 *   真机 window 调用全部在 DeviceSystemBarPort（SystemBarDevice.ets）。
 * - 显隐状态 App 自维护：HarmonyOS 无 on('systemBar…') 事件，系统侧手势临时唤出只能靠
 *   avoidAreaChange 间接感知（api_notes.md AV4），这里只保证 App 发起的成对调用不失衡。
 *
 * 依据（全部 ≤ API 26，SDK 26.0.0.105 声明核对，api_notes.md AV1/AV2）：
 * - window.Window.setWindowSystemBarEnable(names: Array<'status'|'navigation'>): Promise<void>
 *   names = 要**保留**的栏：['status','navigation'] 全显、['status'] 只状态栏、[] 全隐。
 * - window.Window.setWindowSystemBarProperties(props: SystemBarProperties): Promise<void>
 *   statusBarContentColor（hex，设置后 isStatusBarLightIcon 失效）；仅全屏主窗口生效，
 *   分屏 / 悬浮窗 / 自由多窗不立即生效 —— 失败按降级处理，不阻断业务（AV2）。
 * - 禁用 setImmersiveModeEnabledState（@since12，语义粗，需求明确不做）。
 *
 * 场景级沉浸的「成对调用」护栏（34.6）：enter/exit 引用计数。多个场景（图谱、图片查看器、
 * 沉浸阅读浮动工具自动隐藏）可能嵌套或交错，每个 enter 必须对应一个 exit；计数归 0 才真正
 * 恢复全显。异常路径（组件 aboutToDisappear）无条件 exit 自己的票，保证不把系统栏永久藏掉。
 */

/** 系统栏内容色风格：默认表面用墨色图标；星图 / 深色沉浸表面用浅色图标。 */
export type SystemBarContentStyle = 'default' | 'light';

/** 一次系统栏外观诉求（内容色风格 + 背景色；背景色仅在栏可见时有意义）。 */
export interface SystemBarAppearance {
  contentStyle: SystemBarContentStyle;
  /** 状态栏背景 hex（含透明度），空串表示不显式设置背景（透明 / 沿用窗口底色）。 */
  statusBarColor: string;
}

/**
 * 设备侧端口：由 SystemBarDevice.ets 用真实 window.Window 实现。
 * 方法都允许 reject，控制器统一吞掉并降级（多窗 / 非全屏窗口不生效是已知行为，AV2）。
 */
export interface SystemBarPort {
  /** 设置保留的系统栏；空数组 = 全隐。 */
  setBarEnable(names: Array<'status' | 'navigation'>): Promise<void>;
  /** 设置状态栏外观（内容色 / 背景）。 */
  setBarProperties(appearance: SystemBarAppearance): Promise<void>;
  /**
   * v2.42：沉浸态变化外发。immersive=true 仅当生效档位为 hidden（状态栏也被隐藏），
   * full / statusOnly 均为 false（状态栏仍在，ArkUI 默认安全区避让仍生效）。
   * 控制器在 applyCurrent 内同步回调、同值去重；可选，测试 fake 可不实现。
   * 设备侧（SystemBarDevice.ets）把它桥接到 AppStorage('systemBarsImmersive')，
   * 本控制器仍保持零 @kit import。
   */
  onImmersiveChange?(immersive: boolean): void;
}

/** 显隐档位 —— 按「保留哪些栏」建模，直接映射 setWindowSystemBarEnable 入参。 */
export type SystemBarVisibility = 'full' | 'statusOnly' | 'hidden';

/** 一张沉浸票：enter 返回，exit 原样交回；用 id 防重复 exit / 串票。 */
export interface ImmersiveTicket {
  readonly id: number;
  readonly visibility: SystemBarVisibility;
  readonly appearance: SystemBarAppearance;
}

const DEFAULT_APPEARANCE: SystemBarAppearance = {
  contentStyle: 'default',
  statusBarColor: '#00000000'
};

/**
 * 纯逻辑控制器。单例由 EntryAbility 注入 port 后 initialize；页面侧只读状态 / 发诉求。
 * 不持任何 UI 上下文，ArkTS 结构化类型限制下 port 走显式接口（AGENTS.md 已知坑 6）。
 */
export class SystemBarController {
  private static instance: SystemBarController | null = null;
  private port: SystemBarPort | null = null;
  /** 已发放且未回收的票，按发放顺序堆叠；栈顶 = 当前生效诉求。 */
  private activeTickets: ImmersiveTicket[] = [];
  private nextTicketId: number = 1;
  /**
   * 最近一次已派发的显隐档，避免重复 IPC；null = 尚未下发过（应用启动默认全显）。
   * 派发时**同步**记账（不能放 .then：连续同步 enter 会在首笔落账前重复派发），
   * reject 时回滚为 null，下一次 applyCurrent 自然重试（多窗回全屏后自愈）。
   */
  private appliedVisibility: SystemBarVisibility | null = null;
  /** 最近一次已派发的外观签名，同上同步记账 + 失败回滚。 */
  private appliedAppearanceKey: string = '';
  /**
   * v2.42：最近一次经端口外发的沉浸态；null = 尚未外发过（initialize 后的首笔必发）。
   * 与 appliedVisibility 分开记账：显隐 IPC 去重只看档位，沉浸态外发只看本字段，
   * reject 回滚 appliedVisibility 时同步回发旧态，保证端口侧 UI 账本不脱节。
   */
  private publishedImmersive: boolean | null = null;
  /** 设备调用失败只记一次降级标记，不抛给页面（多窗场景属预期降级）。 */
  private degraded: boolean = false;

  static get(): SystemBarController {
    if (SystemBarController.instance === null) {
      SystemBarController.instance = new SystemBarController();
    }
    return SystemBarController.instance;
  }

  /** EntryAbility 注入设备端口；测试可注入 fake port。重复注入只换 port 不清状态。 */
  initialize(port: SystemBarPort): void {
    this.port = port;
  }

  /** 测试 / 销毁用：清空单例（生产路径不调）。 */
  static resetForTest(): void {
    SystemBarController.instance = null;
  }

  isDegraded(): boolean {
    return this.degraded;
  }

  /** 当前是否有任意未回收的沉浸票。 */
  isImmersive(): boolean {
    return this.activeTickets.length > 0;
  }

  /** 当前生效显隐档；无票时应用默认全显。 */
  currentVisibility(): SystemBarVisibility {
    if (this.activeTickets.length === 0) {
      return 'full';
    }
    return this.activeTickets[this.activeTickets.length - 1].visibility;
  }

  /** 当前生效外观；无票时用默认外观。 */
  currentAppearance(): SystemBarAppearance {
    if (this.activeTickets.length === 0) {
      return DEFAULT_APPEARANCE;
    }
    return this.activeTickets[this.activeTickets.length - 1].appearance;
  }

  /**
   * 进入沉浸：压入一张票并立即把系统栏调整到该票诉求。
   * @param visibility 该场景要保留的栏（沉浸阅读工具隐藏 / 图片查看器 / 图谱 → hidden）
   * @param appearance 该场景表面的状态栏外观（星图 → light）
   */
  enter(visibility: SystemBarVisibility, appearance: SystemBarAppearance): ImmersiveTicket {
    const ticket: ImmersiveTicket = {
      id: this.nextTicketId,
      visibility,
      appearance
    };
    this.nextTicketId += 1;
    this.activeTickets.push(ticket);
    this.applyCurrent();
    return ticket;
  }

  /**
   * 退出沉浸：按票 id 精确回收（不是简单 pop，防嵌套场景退出顺序错乱）。
   * 回收后把系统栏调整到新栈顶诉求；栈空则恢复全显 + 默认外观。
   * 重复回收同一张票是 no-op（异常清理路径可能多调一次）。
   */
  exit(ticket: ImmersiveTicket): void {
    const index: number = this.findTicketIndex(ticket.id);
    if (index < 0) {
      return;
    }
    this.activeTickets.splice(index, 1);
    this.applyCurrent();
  }

  /**
   * 强制恢复全显并清空所有票（窗口 stage 销毁等兜底）。
   * 页面正常进出必须用 enter/exit；本方法只给生命周期兜底，避免系统栏被遗留隐藏。
   */
  restoreAll(): void {
    this.activeTickets = [];
    this.applyCurrent();
  }

  /**
   * 重发当前栈顶诉求（Ability 回前台时用）：应用在后台期间系统栏可能被系统或其他
   * 应用重置，回到前台后按本地账本再断言一次。清掉派发去重标记强制重发，账本不动。
   */
  reassert(): void {
    this.appliedVisibility = null;
    this.appliedAppearanceKey = '';
    this.applyCurrent();
  }

  private findTicketIndex(id: number): number {
    for (let i = 0; i < this.activeTickets.length; i++) {
      if (this.activeTickets[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  /** 把栈顶（或默认）诉求折算成 setWindowSystemBarEnable 的 names 入参。 */
  static visibilityToNames(visibility: SystemBarVisibility): Array<'status' | 'navigation'> {
    if (visibility === 'full') {
      return ['status', 'navigation'];
    }
    if (visibility === 'statusOnly') {
      return ['status'];
    }
    return [];
  }

  /** 外观去重键：内容色 + 背景色完全一致就不重复下发。 */
  private static appearanceKey(appearance: SystemBarAppearance): string {
    return appearance.contentStyle + '|' + appearance.statusBarColor;
  }

  /**
   * 按当前栈顶（或默认）同步设备侧。两次 IPC 各自 catch：
   * 显隐失败与属性失败互不连坐；任何失败置 degraded 但不抛、不改本地账本，
   * 下一次 enter/exit 仍会重试（多窗拖回全屏后可自愈）。
   */
  private applyCurrent(): void {
    if (this.port === null) {
      return;
    }
    const visibility: SystemBarVisibility = this.currentVisibility();
    const appearance: SystemBarAppearance = this.currentAppearance();
    const port: SystemBarPort = this.port;

    if (this.appliedVisibility !== visibility) {
      const names: Array<'status' | 'navigation'> = SystemBarController.visibilityToNames(visibility);
      const previousApplied: SystemBarVisibility | null = this.appliedVisibility;
      this.appliedVisibility = visibility;
      // v2.42：先按「意图生效」外发沉浸态（与 appliedVisibility 同步记账同口径），
      // 页面据此门控手动 clearance；IPC reject 时在 catch 里回滚并回发「设备实际仍停留」的旧态。
      this.publishImmersive(visibility === 'hidden', port);
      port.setBarEnable(names).catch((): void => {
        this.degraded = true;
        // 回滚派发标记：失败后下一次诉求会重试同一档位。
        this.appliedVisibility = null;
        // 回滚沉浸态外发：IPC 失败意味着设备侧系统栏仍是 previousApplied 旧档，
        // 清本字段后按旧档重发（null 视为全显 false），UI 门控与设备实际保持一致。
        this.publishedImmersive = null;
        this.publishImmersive(previousApplied === 'hidden', port);
      });
    }
    const key: string = SystemBarController.appearanceKey(appearance);
    if (this.appliedAppearanceKey !== key) {
      this.appliedAppearanceKey = key;
      port.setBarProperties(appearance).catch((): void => {
        this.degraded = true;
        this.appliedAppearanceKey = '';
      });
    }
  }

  /**
   * v2.42：沉浸态外发（同值去重）。端口未提供回调时只记账不调用；
   * publishedImmersive 为 null（首笔 / reject 回滚后）时无论何值都发一次。
   */
  private publishImmersive(immersive: boolean, port: SystemBarPort): void {
    if (this.publishedImmersive !== null && this.publishedImmersive === immersive) {
      return;
    }
    this.publishedImmersive = immersive;
    if (port.onImmersiveChange !== undefined) {
      port.onImmersiveChange(immersive);
    }
  }
}

/** 状态栏内容色 hex（SystemBarProperties.statusBarContentColor 需要 hex 字符串，AV2）。 */
export class SystemBarColors {
  /** 默认表面（浅色 / 深色纸面）墨色图标文字。 */
  static readonly contentDefault: string = '#FF202530';
  /** 星图深空 / 深色沉浸表面的浅色图标文字（对齐 Graph.labelInk）。 */
  static readonly contentLight: string = '#FFEEF3FF';
  /** 透明背景：表面底色由 expandSafeArea 延伸的页面自身提供，系统栏不另铺底。 */
  static readonly transparent: string = '#00000000';

  /** 按风格取内容色 hex。 */
  static contentHex(style: SystemBarContentStyle): string {
    return style === 'light' ? SystemBarColors.contentLight : SystemBarColors.contentDefault;
  }
}
