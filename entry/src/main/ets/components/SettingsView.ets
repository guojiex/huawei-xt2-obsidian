/**
 * SettingsView.ets —— 设置与关于（原型「设置与关于」面板，v0.2 §4.x）
 *
 * 以内容区整体替换形态挂载在 Index 内容区（与 VaultManagerView 同级）。
 * 顶栏返回由 Index 统一处理；单屏分类详情由顶栏返回至分类列表。
 *
 * 内容（照 v2 原型「设置与关于」规格，2026-10-30 对齐 v2 关于卡与通用/数据/问题与建议分类）：
 *  - 关于卡：hero（72vp 图标（v2 .hs-hero calc(s16+s2)）+ 应用名 + 版本号）+ 反馈邮箱 + 开源许可小字；
 *    **包名行已删**（设计稿 2026-10-21 拍板：那是开发期对 hdc 日志/签名用的诊断值，用户不需要）；
 *    版本号**运行时从自身包信息读出，不在代码写死常量**（api_notes H-1/H-2：
 *    getBundleInfoForSelfSync 在 try/catch 内调用，失败兜底显示占位，读不到也不崩）；
 *  - 更新日志卡：数据驱动的最近记录，最新在上，内容由 changelog.json 生成；
 *  - 诊断卡：当前形态 / 断点 / 库目录（真机校准对照）；
 *  - 后续版本才有的设置项在底部灰显占位。
 * 视觉：token 化 + 内容页限宽 760vp 居中（需求 4.9）。
 */
import { bundleManager, common, Want } from '@kit.AbilityKit';
import { ColorMetrics, LengthMetrics, promptAction } from '@kit.ArkUI';
import { buildCommitCopyPayload, buildCommitLabel, isBuildCommitKnown } from '../common/BuildCommitInfo';
import { copyPlainText } from '../common/Clipboard';
import BuildProfile from 'BuildProfile';
import { PrivacyPolicyView } from './PrivacyPolicyView';
import { VaultRegistry } from '../model/VaultRegistry';
import { FontSize, Radius, ScreenSaver, Size, Space, Weight } from '../common/Tokens';
import { FocusRequest } from '../common/FocusRequest';
import { AppDataResetService } from '../model/AppDataResetService';
import { ChangelogEntry, RECENT_CHANGELOG } from '../model/ChangelogData';
import { releasedEntries } from '../model/ChangelogFilter';
import { ChangelogList } from './ChangelogList';
import { AgentConfigStore } from '../model/AgentConfigStore';
import { AgentMemoryStore } from '../model/AgentMemoryStore';
import { AgentRuntime } from '../model/AgentRuntime';
import { BUILTIN_AGENT_PROMPT } from '../model/AgentDefaults';
import { AgentSession, AgentSkillDefault } from '../model/AgentModels';
import { VaultEntry } from '../model/Vault';
import {
  filterRecentErrors,
  formatRecentError,
  formatRecentErrorsForCopy,
  RecentErrorRecord,
  RecentErrorStore
} from '../model/RecentErrorStore';
import { Icon } from '../common/Icons';
import { DeleteAgentSessionDialog } from './AgentSessionDialogs';
import { FEEDBACK_EMAIL } from '../model/AppConfig';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { EditorExperienceMode } from '../model/EditorExperiencePolicy';
import {
  ALL_FORMAT_DOCK_ACTIONS,
  DEFAULT_FORMAT_DOCK_ACTIONS,
  FormatDockActionId,
  FormatDockSettingRow,
  formatDockActionGlyph,
  formatDockActionIconName,
  formatDockActionLabel,
  formatDockActionVisualKind,
  formatDockSettingRows
} from '../model/FormatDockPolicy';
import {
  AppUpdateCheckOutcome,
  AppUpdateCheckStore,
  AppUpdateUiPhase
} from '../model/AppUpdateCheck';
import { ApplicationBackupOutcome } from '../model/ApplicationBackupService';
import { ApplicationBackupDialog } from './ApplicationBackupDialog';
import { AppThemeMode, normalizeAppThemeMode } from '../common/AppTheme';

@Component
export struct SettingsView {
  /** 当前断点（从 Index @StorageProp 透传，诊断区显示） */
  @Prop breakpoint: string = '';
  @Prop singleScreenLayout: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @Prop paneWidthSummary: string = '—';
  /** 当前库 id（诊断区显示库目录） */
  @Prop currentVaultId: string = '';
  /** 当前库笔记数（统一库访问层计数，Index 维护，不在设置页另行遍历；空库时备份行禁用，37.3） */
  @Prop currentVaultNoteCount: number = 0;
  @Prop showLineNumbers: boolean = false;
  /** v1.58 开关：写作统计总开关（默认开）。关闭时隐藏入口、连写条并跳过后台重算。 */
  @Prop statsEnabled: boolean = false;
  /**
   * v2.38 华为云空间同步特性开关（运行时配置，preferences 持久化，默认关）。
   * 关闭时库管理无云入口卡、新建库无存储位置段选、云工厂分支与服务均不装配。
   */
  @Prop cloudSyncFeatureEnabled: boolean = false;
  /** v1.65 65.5：屏保名言轮换间隔（ms），0 = 不轮换。 */
  @Prop screenSaverIntervalMs: number = ScreenSaver.defaultIntervalMs;
  /** v2.67：外观主题三态（跟随系统 / 浅色 / 深色），由 Index 持久化并下发。 */
  @Prop appThemeMode: AppThemeMode = 'system';
  @Prop experienceMode: EditorExperienceMode = 'simple';
  /**
   * v2.36：格式栏「可见且有序」的动作 id（Aa 固定首位不参与）。
   * v2.39：设置页可见行严格按本序列渲染（即格式栏真实顺序，可拖拽），隐藏行沉底不可拖。
   */
  @Prop formatDockActions: FormatDockActionId[] = DEFAULT_FORMAT_DOCK_ACTIONS.slice();
  @StorageProp('appTheme') appTheme: string = 'light';
  // v1.57 57.2：导航条避让高度 px（EntryAbility avoidAreaChange 发布，页面侧换算）
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;
  @Prop vaults: VaultEntry[] = [];
  @Prop @Watch('onSelectedCategoryChanged') selectedCategory: string = 'general';
  @Prop showXiaoyiDialogEntry: boolean = false;
  @Prop showCategoryList: boolean = false;
  @Prop showPrivacyPolicy: boolean = false;
  onSelectCategory: (category: string) => void = (category: string) => {};
  onOpenPrivacyPolicy: () => void = () => {};
  onClosePrivacyPolicy: () => void = () => {};
  onOpenHistory: () => void = () => {};
  /** v2.68 BB-02：打开与外接键盘 Ctrl + / 相同的快捷键速查覆盖层。 */
  onOpenKeyboardShortcuts: () => void = () => {};
  /** 数据页「导出当前知识库」：复用 25.18 库级分享（37.2）；focusId 为分享面板关闭后的焦点返还目标 */
  onExportCurrentVault: (focusId: string) => void = (_focusId: string) => {};
  onExportApplicationBackup: () => Promise<ApplicationBackupOutcome> = async (): Promise<ApplicationBackupOutcome> => {
    return { status: 'failed', detail: '应用备份导出暂不可用。', preview: null };
  };
  onChooseApplicationBackup: () => Promise<ApplicationBackupOutcome> = async (): Promise<ApplicationBackupOutcome> => {
    return { status: 'cancelled', detail: '', preview: null };
  };
  onPrepareApplicationRestore: () => Promise<boolean> = async (): Promise<boolean> => true;
  onRestoreApplicationBackup: () => Promise<ApplicationBackupOutcome> = async (): Promise<ApplicationBackupOutcome> => {
    return { status: 'failed', detail: '应用备份恢复暂不可用。', preview: null };
  };
  onApplicationRestoreCompleted: () => Promise<void> = async (): Promise<void> => {};
  onApplicationRestoreFailed: (status: string) => void = (_status: string) => {};
  onCancelApplicationBackup: () => void = () => {};
  onResetSplit: () => void = () => {};
  onShowLineNumbersChange: (show: boolean) => void = (_show: boolean) => {};
  onShowXiaoyiDialogEntryChange: (show: boolean) => void = (_show: boolean) => {};
  onStatsEnabledChange: (enabled: boolean) => void = (_enabled: boolean) => {};
  /** v2.38 云空间特性开关翻转（Index 负责持久化 preferences + 注入 CloudFeature 模块态）。 */
  onCloudSyncFeatureChange: (enabled: boolean) => void = (_enabled: boolean) => {};
  onScreenSaverIntervalChange: (ms: number) => void = (_ms: number) => {};
  onAppThemeModeChange: (mode: AppThemeMode) => void = (_mode: AppThemeMode) => {};
  onExperienceModeChange: (mode: EditorExperienceMode) => void = (_mode: EditorExperienceMode) => {};
  /** v2.39 格式栏自定义：显隐 / 拖拽重排（ForEach.onMove 的原始/目标索引）/ 恢复出厂。 */
  onFormatDockActionVisibleChange: (id: FormatDockActionId, visible: boolean) => void =
    (_id: FormatDockActionId, _visible: boolean) => {};
  onFormatDockActionReorder: (from: number, to: number) => void =
    (_from: number, _to: number) => {};
  onFormatDockReset: () => void = () => {};

  @State versionName: string = '—';
  @State versionCode: number = 0;
  @State resetting: boolean = false;
  @State resetError: string = '';
  @State resetConfirmOpen: boolean = false;
  @State selectedTab: string = 'general';
  @State systemPromptDraft: string = '';
  @State skillPrompts: string[] = [];
  @State toolEnabled: boolean[] = [];
  @State configRevision: number = 0;
  @State agentMessage: string = '';
  @State sessionFilter: string = 'archived';
  @State managedSessions: AgentSession[] = [];
  @State sessionMessage: string = '';
  @State feedbackError: string = '';
  @State feedbackSteps: string = '';
  @State feedbackActual: string = '';
  @State feedbackExpected: string = '';
  @State feedbackPreview: string = '';
  @State diagnosticsExpanded: boolean = false;
  @State recentErrors: RecentErrorRecord[] = [];
  @State recentErrorsAvailable: boolean = false;
  /** v1.17：关于页检查更新界面阶段（idle/checking/available/latest/network/background/privacy/limited/generic/dialog_failed） */
  @State appUpdatePhase: AppUpdateUiPhase = 'idle';
  /** v1.17：冷却 / 最近一次检查的时钟（HH:MM，D-3 跨会话持久化后的显示） */
  @State appUpdateClock: string = '';
  private deleteSessionDialog: CustomDialogController | null = null;
  private applicationBackupDialog: CustomDialogController | null = null;
  private applicationBackupFocusId: string = 'settings-app-backup-row';
  private recentErrorStore: RecentErrorStore | null = null;
  private appUpdateStore: AppUpdateCheckStore | null = null;
  /** 双包共存：PRODUCT_NAME 生成常量是字面量类型（'default'），与 'dev' 直接比较会报
   no-overlap 编译错，先赋给 string 成员放宽类型，build() 里用它判断是否开发包。 */
  private readonly productNameOfBuild: string = BuildProfile.PRODUCT_NAME;

  private normalizedCategory(category: string): string {
    return category === 'data' || category === 'feedback' || category === 'about' ? category : 'general';
  }

  private onCategoryKey(category: string, event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    const categories: string[] = ['general', 'data', 'feedback', 'about'];
    let index: number = categories.indexOf(category);
    if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      index = (index + categories.length - 1) % categories.length;
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      index = (index + 1) % categories.length;
    } else if (event.keyCode === KeyCode.KEYCODE_MOVE_HOME) {
      index = 0;
    } else if (event.keyCode === KeyCode.KEYCODE_MOVE_END) {
      index = categories.length - 1;
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER ||
      event.keyCode === KeyCode.KEYCODE_SPACE || event.keyCode === KeyCode.KEYCODE_DPAD_CENTER) {
      this.selectCategory(category);
      return true;
    } else {
      return false;
    }
    if (this.singleScreenLayout && this.showCategoryList) {
      this.focusCategoryRow(categories[index]);
    } else {
      this.selectCategory(categories[index]);
      if (!this.singleScreenLayout) {
        this.focusCategoryRow(categories[index]);
      }
    }
    return true;
  }

  private focusCategoryRow(category: string): void {
    FocusRequest.safely(this.getUIContext(), 'settings-category-' + category);
  }

  private focusCategoryHeading(category: string): void {
    if (this.singleScreenLayout && !this.showCategoryList) {
      FocusRequest.safely(this.getUIContext(), 'settings-heading-' + category);
    }
  }

  private focusExperienceMode(mode: EditorExperienceMode): void {
    FocusRequest.safely(this.getUIContext(), 'settings-editor-mode-' + mode);
  }

  private onExperienceModeKey(mode: EditorExperienceMode, event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_UP || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      this.focusExperienceMode(mode === 'simple' ? 'professional' : 'simple');
      return true;
    }
    if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_SPACE ||
      event.keyCode === KeyCode.KEYCODE_DPAD_CENTER) {
      this.onExperienceModeChange(mode);
      return true;
    }
    return false;
  }

  private onExperienceModeHeadingKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN || event.keyCode === KeyCode.KEYCODE_ENTER ||
      event.keyCode === KeyCode.KEYCODE_SPACE || event.keyCode === KeyCode.KEYCODE_DPAD_CENTER) {
      this.focusExperienceMode(this.experienceMode);
      return true;
    }
    return false;
  }

  @Builder
  ExperienceModeRow(mode: EditorExperienceMode, title: string, description: string) {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: Space.s3 }) {
        Column({ space: Space.s1 }) {
          Text(title)
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
          Text(description)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        // v2 .hs-choice：行透明底，选中只由右侧 20px 圆圈表达
        // （.hs-check：未选 2px muted 边框；:checked 蓝底 + 8px 白点），标题不随选中变色
        // L-7/Z2：全局 @Builder 按值实参不随状态刷新，选中色必须走 if 分支，不能写成三元实参
        if (this.experienceMode === mode) {
          Stack() {
            Circle().width(Space.s2).height(Space.s2).fill($r('app.color.bg_card'))
          }
          .width(Space.s5)
          .height(Space.s5)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.brand'))
          .border({ width: 2, color: $r('app.color.brand') })
        } else {
          Stack()
            .width(Space.s5)
            .height(Space.s5)
            .borderRadius(Radius.full)
            .border({ width: 2, color: $r('app.color.text_tertiary') })
        }
      }
      .width('100%')
    }
    .width('100%')
    // v2 .hs-row：min-height 56 + padding s2 s4；行透明底、随卡片圆角平铺
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
    .backgroundColor(Color.Transparent)
    .borderRadius(0)
    .tabStop(true)
    .accessibilityText(title + '。' + description + (this.experienceMode === mode ? '，已选中' : ''))
    .id('settings-editor-mode-' + mode)
    .onKeyEvent((event: KeyEvent): boolean => { return this.onExperienceModeKey(mode, event); })
    .onClick((): void => { this.onExperienceModeChange(mode); })
  }

  private composeFeedbackBody(): string {
    const parts: string[] = [];
    const steps: string = this.feedbackSteps.trim();
    const actual: string = this.feedbackActual.trim();
    const expected: string = this.feedbackExpected.trim();
    if (steps.length > 0) {
      parts.push('操作步骤：\n' + steps);
    }
    if (actual.length > 0) {
      parts.push('实际结果：\n' + actual);
    }
    if (expected.length > 0) {
      parts.push('期望结果：\n' + expected);
    }
    return parts.join('\n\n');
  }

  private async openFeedbackEmail(): Promise<void> {
    this.feedbackError = '';
    const composed: string = this.composeFeedbackBody();
    const bodyText: string = composed.length > 0
      ? composed
      : '操作步骤：\n\n实际结果：\n\n期望结果：';
    const want: Want = {
      action: 'ohos.want.action.sendToData',
      uri: 'mailto:' + FEEDBACK_EMAIL + '?subject=' + encodeURIComponent('曜石笔记 · 问题与建议')
        + '&body=' + encodeURIComponent(bodyText)
    };
    try {
      await (getContext(this) as common.UIAbilityContext).startAbility(want);
    } catch (error) {
      this.feedbackError = '未能打开邮件应用，请使用上方反馈邮箱手动发送';
    }
  }

  private previewFeedback(): void {
    const composed: string = this.composeFeedbackBody();
    this.feedbackPreview = composed.length > 0 ? composed : '请先填写反馈内容';
  }

  private onSelectedCategoryChanged(): void {
    this.selectedTab = this.normalizedCategory(this.selectedCategory);
    if (this.selectedTab === 'agent') {
      this.refreshManagedSessions();
    }
  }

  private selectCategory(category: string): void {
    this.selectedTab = category;
    this.onSelectCategory(category);
  }

  /** 危险行展开组内确认；防误触靠「点行 → 点确认」两步，与弹窗一致。 */
  private openResetConfirm(): void {
    if (this.resetting) {
      return;
    }
    this.resetConfirmOpen = true;
  }

  private openApplicationBackup(mode: string, focusId: string): void {
    this.applicationBackupFocusId = focusId;
    this.applicationBackupDialog = new CustomDialogController({
      builder: ApplicationBackupDialog({
        mode: mode,
        vaults: this.vaults,
        singleScreen: this.singleScreenLayout,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onExport: (): Promise<ApplicationBackupOutcome> => this.onExportApplicationBackup(),
        onChoose: (): Promise<ApplicationBackupOutcome> => this.onChooseApplicationBackup(),
        onPrepareRestore: (): Promise<boolean> => this.onPrepareApplicationRestore(),
        onRestore: (): Promise<ApplicationBackupOutcome> => this.onRestoreApplicationBackup(),
        onRestoreCompleted: (): Promise<void> => this.onApplicationRestoreCompleted(),
        onRestoreFailed: (status: string): void => this.onApplicationRestoreFailed(status),
        onCancel: (): void => this.onCancelApplicationBackup(),
        onDismiss: (restored: boolean): void => {
          this.applicationBackupDialog = null;
          if (!restored) {
            setTimeout((): void => {
              FocusRequest.safely(this.getUIContext(), this.applicationBackupFocusId);
            }, 0);
          }
        }
      }),
      alignment: this.singleScreenLayout ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: false,
      customStyle: true
    });
    this.applicationBackupDialog.open();
  }

  private async resetData(): Promise<void> {
    if (this.resetting) {
      return;
    }
    this.resetting = true;
    this.resetError = '';
    try {
      await AppDataResetService.reset(getContext(this) as common.UIAbilityContext);
    } catch (_error) {
      this.resetting = false;
      this.resetError = '重置未完成；部分访问令牌可能已清除，本地数据清理状态未确认。' +
        '原因未确定，请重新打开设置检查后再处理。';
    }
  }


  aboutToAppear(): void {
    this.selectedTab = this.normalizedCategory(this.selectedCategory);
    this.loadAgentSettings();
    this.refreshManagedSessions();
    this.recentErrorStore = new RecentErrorStore(getContext(this) as common.UIAbilityContext);
    this.refreshRecentErrors();
    try {
      // 读自身包信息：同步接口，flag 用 WITH_APPLICATION 即可拿到 version / name 等
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(
          bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      this.versionName = info.versionName;
      this.versionCode = info.versionCode;
    } catch (error) {
      // 读不到（权限/接口差异）不崩：留占位，诊断区照常可用
      this.versionName = '（读取失败）';
    }
  }

  private loadAgentSettings(): void {
    const snapshot = AgentConfigStore.currentSettings();
    const skills = AgentConfigStore.skillDefaults();
    const names = AgentConfigStore.toolNames();
    this.systemPromptDraft = snapshot.systemPrompt;
    const prompts: string[] = [];
    for (let i = 0; i < skills.length; i++) {
      prompts.push(snapshot.skillPrompts.get(skills[i].id) ?? skills[i].prompt);
    }
    this.skillPrompts = prompts;
    const enabled: boolean[] = [];
    for (let i = 0; i < names.length; i++) {
      enabled.push(snapshot.enabledTools.get(names[i]) === true);
    }
    this.toolEnabled = enabled;
    this.configRevision = snapshot.revision;
  }

  private saveSystemPrompt(): void {
    try {
      AgentConfigStore.saveSystemPrompt(this.systemPromptDraft);
      this.configRevision++;
      this.agentMessage = '已保存；从下一轮开始生效，运行中的轮次继续使用原快照。';
    } catch (_error) {
      this.agentMessage = '系统提示词保存失败；原设置未更改。原因未确定，请重试。';
    }
  }

  private restoreSystemPrompt(): void {
    try {
      AgentConfigStore.restoreSystemPrompt();
      this.systemPromptDraft = BUILTIN_AGENT_PROMPT;
      this.configRevision++;
      this.agentMessage = '已恢复内置系统提示词；笔记、对话和工具开关未改变。';
    } catch (_error) {
      this.agentMessage = '恢复内置系统提示词失败；原设置未更改。原因未确定，请重试。';
    }
  }

  private saveSkillPrompt(index: number): void {
    const skills = AgentConfigStore.skillDefaults();
    if (index < 0 || index >= skills.length) {
      return;
    }
    try {
      AgentConfigStore.saveSkillPrompt(skills[index].id, this.skillPrompts[index]);
      this.configRevision++;
      this.agentMessage = '已保存「' + skills[index].name + '」；从下一轮开始生效。';
    } catch (_error) {
      this.agentMessage = 'Skill 提示词保存失败；原设置未更改。原因未确定，请重试。';
    }
  }

  private restoreSkillPrompt(index: number): void {
    const skills = AgentConfigStore.skillDefaults();
    if (index < 0 || index >= skills.length) {
      return;
    }
    try {
      AgentConfigStore.restoreSkillPrompt(skills[index].id);
      const prompts: string[] = this.skillPrompts.slice();
      prompts[index] = skills[index].prompt;
      this.skillPrompts = prompts;
      this.configRevision++;
      this.agentMessage = '已恢复「' + skills[index].name + '」的内置提示词；其他设置与笔记未改变。';
    } catch (_error) {
      this.agentMessage = '恢复内置 Skill 提示词失败；原设置未更改。原因未确定，请重试。';
    }
  }

  private setToolEnabled(index: number, enabled: boolean): void {
    const names = AgentConfigStore.toolNames();
    if (index < 0 || index >= names.length) {
      return;
    }
    try {
      AgentConfigStore.setToolEnabled(names[index], enabled);
      const values: boolean[] = this.toolEnabled.slice();
      values[index] = enabled;
      this.toolEnabled = values;
      this.configRevision++;
      this.agentMessage = '工具开关已更新；只影响新一轮，Skill 权限限制仍然生效。';
    } catch (_error) {
      this.agentMessage = '工具开关保存失败；原设置未更改。原因未确定，请重试。';
    }
  }

  private refreshManagedSessions(): void {
    const visible: AgentSession[] = [];
    for (let i = 0; i < this.vaults.length; i++) {
      const sessions: AgentSession[] = AgentMemoryStore.list(this.vaults[i].id);
      for (let j = 0; j < sessions.length; j++) {
        if (this.sessionFilter === 'all' || sessions[j].archived === true) {
          visible.push(sessions[j]);
        }
      }
    }
    this.managedSessions = visible;
  }

  private setSessionFilter(filter: string): void {
    this.sessionFilter = filter;
    this.refreshManagedSessions();
  }

  private vaultName(vaultId: string): string {
    for (let i = 0; i < this.vaults.length; i++) {
      if (this.vaults[i].id === vaultId) {
        return this.vaults[i].id;
      }
    }
    return vaultId;
  }

  private openDeleteSessionDialog(session: AgentSession): void {
    this.deleteSessionDialog = new CustomDialogController({
      builder: DeleteAgentSessionDialog({
        title: session.title,
        vaultName: this.vaultName(session.vaultId),
        singleScreen: this.singleScreenLayout,
        windowWidthVp: this.windowWidthVp,
        windowHeightVp: this.windowHeightVp,
        onConfirm: (): void => { void this.deleteSession(session); }
      }),
      alignment: this.singleScreenLayout ? DialogAlignment.Bottom : DialogAlignment.Center,
      autoCancel: true,
      customStyle: true
    });
    this.deleteSessionDialog.open();
  }

  private async deleteSession(session: AgentSession): Promise<void> {
    if (AgentRuntime.isVaultBusy(session.vaultId)) {
      this.sessionMessage = '该库的 Agent 正在运行或删除；稍后再删除对话。';
      return;
    }
    try {
      if (!await AgentMemoryStore.remove(session.vaultId, session.id)) {
        this.sessionMessage = '这段对话已不存在。';
        this.refreshManagedSessions();
        return;
      }
      AgentRuntime.forgetConversation(session.vaultId, session.id);
      this.sessionMessage = '对话已删除；笔记与已完成的笔记操作未改变。';
      this.refreshManagedSessions();
    } catch (error) {
      this.sessionMessage = '对话删除失败；原记录已保留。';
    }
  }

  private async restoreSession(session: AgentSession): Promise<void> {
    try {
      if (await AgentMemoryStore.restore(session.vaultId, session.id)) {
        this.sessionMessage = '对话已恢复到“' + this.vaultName(session.vaultId) + '”。';
        this.refreshManagedSessions();
      }
    } catch (error) {
      this.sessionMessage = '对话恢复失败；原归档状态已保留。';
    }
  }

  /** hero 副行版本文案：读取失败时只显示占位，不拼出「版本 （读取失败）（0）」 */
  private versionText(): string {
    if (this.versionName === '—' || this.versionName === '（读取失败）') {
      return this.versionName;
    }
    return '版本 ' + this.versionName + '（' + this.versionCode.toString() + '）';
  }

  /** v1.32 32.9：包版本读取成功才作为过滤基准；占位值传空串 = 不过滤，保留原有更新说明展示。 */
  private changelogInstalledVersion(): string {
    if (this.versionName === '—' || this.versionName === '（读取失败）') {
      return '';
    }
    return this.versionName;
  }

  /** v1.32 32.9：更新日志只保留版本号 ≤ 已安装版本的条目（原型 releasedEntries）。 */
  private releasedRecentEntries(): ChangelogEntry[] {
    return releasedEntries(RECENT_CHANGELOG, this.changelogInstalledVersion());
  }

  /** 断点 → 形态中文标签（照原型 FORMS） */
  private formLabel(): string {
    const label: string = this.singleScreenLayout && this.breakpoint === 'md' ? '单屏横向窗口' :
      this.breakpoint === 'sm' ? '窄窗口' : this.breakpoint === 'md' ? '中宽窗口' : '宽窗口';
    return label + ' (' + Math.round(this.windowWidthVp).toString() + '×' +
      Math.round(this.windowHeightVp).toString() + 'vp)';
  }

  /** 当前库绝对目录（从注册表取真实路径，不自己拼 filesDir） */
  private vaultDir(): string {
    if (this.currentVaultId.length === 0) {
      return '（无库）';
    }
    try {
      return VaultRegistry.get().vaultDirOf(this.currentVaultId);
    } catch (error) {
      return 'vaults/' + this.currentVaultId;
    }
  }

  /**
   * 备份行是否禁用：无库或空库（37.3，照原型 syncExportBackup 的 disabled 条件）。
   */
  private exportBackupDisabled(): boolean {
    return this.currentVaultId.length === 0 || this.currentVaultNoteCount === 0;
  }

  /**
   * 备份行说明（37.1 / 37.3，照原型 syncExportBackup 三态文案）。
   * 库名即 VaultEntry.id（目录名 = 显示名，与分享面板 itemName 同源）。
   */
  private exportBackupHint(): string {
    if (this.currentVaultId.length === 0) {
      return '当前没有知识库';
    }
    if (this.currentVaultNoteCount === 0) {
      return '当前知识库没有笔记，无需导出';
    }
    return '「' + this.currentVaultId + '」· ' + this.currentVaultNoteCount.toString() +
      ' 篇笔记 · 打包为 ZIP，可保存到文件或发给自己';
  }

  /**
   * 分组标题（v1.13，照 v2 .hs-group-title）：12 号、muted、500，位于分组卡片之外。
   * 原型 `margin: --s5 --s4 --s2`，这里左右对齐交给外层容器，不重复加内缩。
   */
  @Builder
  GroupTitle(text: string) {
    Text(text)
      .fontSize(FontSize.caption)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_tertiary'))
      .width('100%')
      // v2 .hs-group-title：margin s5 s4 s2 —— 左右 16 与组卡片内容对齐
      .margin({ top: Space.s5, bottom: Space.s2, left: Space.s4, right: Space.s4 })
  }

  /**
   * v2.39：设置页完整行序——可见项按偏好序列在前（即格式栏真实顺序，可拖拽），
   * 隐藏项按出厂序沉底（不可拖）。展示规则收口到 Policy 纯函数，单一真源。
   */
  private formatDockRows(): FormatDockSettingRow[] {
    return formatDockSettingRows(this.formatDockActions);
  }

  /** v2.39：可见行（拖拽 List 的数据源，索引与 formatDockActions 同源）。 */
  private visibleFormatDockRows(): FormatDockSettingRow[] {
    const rows: FormatDockSettingRow[] = this.formatDockRows();
    const visible: FormatDockSettingRow[] = [];
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].visible) {
        visible.push(rows[i]);
      }
    }
    return visible;
  }

  /** v2.39：隐藏行（沉底静态列，出厂序）。 */
  private hiddenFormatDockRows(): FormatDockSettingRow[] {
    const rows: FormatDockSettingRow[] = this.formatDockRows();
    const hidden: FormatDockSettingRow[] = [];
    for (let i = 0; i < rows.length; i++) {
      if (!rows[i].visible) {
        hidden.push(rows[i]);
      }
    }
    return hidden;
  }

  /** v2.36：与出厂序列（全显示 + 默认序）是否一致，决定恢复按钮禁用态。 */
  private isFormatDockDefault(): boolean {
    if (this.formatDockActions.length !== DEFAULT_FORMAT_DOCK_ACTIONS.length) {
      return false;
    }
    for (let i = 0; i < DEFAULT_FORMAT_DOCK_ACTIONS.length; i++) {
      if (this.formatDockActions[i] !== DEFAULT_FORMAT_DOCK_ACTIONS[i]) {
        return false;
      }
    }
    return true;
  }

  /**
   * v2.46：排序行内的动作按钮图形，逐位复刻编辑格式栏（FormatDockPanel）长相——
   * bold/italic/list 是文字字形 B/I/≡（FontSize.s3，bold 加粗、italic 斜体），
   * task/table/image/camera 是自绘图标（Icons.ets 既有路径，Space.s5）。
   * 固定 Size.touch 宽列保证七行纵向对齐；muted=true 为隐藏沉底行置灰。
   * muted 是构建期不变的行级布尔，颜色在分支内给出，不做按值颜色实参（L-7 规避）。
   */
  @Builder
  FormatDockActionVisual(id: FormatDockActionId, muted: boolean) {
    Row() {
      if (formatDockActionVisualKind(id) === 'glyph') {
        Text(formatDockActionGlyph(id))
          .fontSize(FontSize.s3)
          .fontWeight(id === 'bold' ? FontWeight.Bold : FontWeight.Normal)
          .fontStyle(id === 'italic' ? FontStyle.Italic : FontStyle.Normal)
          .fontColor(muted ? $r('app.color.text_tertiary') : $r('app.color.text_secondary'))
      } else {
        if (muted) {
          Icon(formatDockActionIconName(id), Space.s5, $r('app.color.text_tertiary'))
        } else {
          Icon(formatDockActionIconName(id), Space.s5, $r('app.color.text_secondary'))
        }
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  /**
   * v2.39：可见动作行（ListItem 内使用）。长按整行起拖（ForEach.onMove），
   * 左侧手柄仅作视觉暗示——ArkUI 无「仅手柄起拖」公开 API，结论见 api_notes。
   * v2.46：手柄与动作名之间插入动作按钮图形（FormatDockActionVisual）。
   */
  @Builder
  FormatDockVisibleRow(row: FormatDockSettingRow) {
    Row({ space: Space.s3 }) {
      // 手柄占位与隐藏行的透明方块同宽，保证两列文字左缘对齐。
      Row() {
        Icon('dragHandle', Size.treeChevron, $r('app.color.text_secondary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .id('settings-format-dock-handle-' + row.id)
      .accessibilityText('拖动排序' + formatDockActionLabel(row.id))
      this.FormatDockActionVisual(row.id, false)
      Text(formatDockActionLabel(row.id))
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: true })
        .accessibilityText('显示' + formatDockActionLabel(row.id))
        .id('settings-format-dock-toggle-' + row.id)
        .onChange((visible: boolean): void => { this.onFormatDockActionVisibleChange(row.id, visible); })
    }
    .width('100%')
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  /** v2.39：隐藏动作行（沉底、置灰、无手柄、不参与拖拽）。v2.46：同步显示置灰动作图形。 */
  @Builder
  FormatDockHiddenRow(row: FormatDockSettingRow) {
    Row({ space: Space.s3 }) {
      // 与可见行手柄同宽的透明占位，维持文字 / 开关两列对齐。
      Row()
        .width(Size.touch)
        .height(Size.touch)
      this.FormatDockActionVisual(row.id, true)
      Text(formatDockActionLabel(row.id))
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_tertiary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: false })
        .accessibilityText('显示' + formatDockActionLabel(row.id))
        .id('settings-format-dock-toggle-' + row.id)
        .onChange((visible: boolean): void => { this.onFormatDockActionVisibleChange(row.id, visible); })
    }
    .width('100%')
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  /** v2.39：格式栏自定义分组卡片（可见区拖拽 List + 隐藏区沉底 + 恢复默认）。 */
  @Builder
  FormatDockGroup() {
    this.GroupTitle('格式栏')
    Column() {
      // 嵌套在设置页 Scroll>Column 内，List 必须给确定高度（可见行数 × 行高），
      // 否则默认高度塌陷；内容不超出自身高度，关闭内部滚动与滚动条不抢外层手势。
      List() {
        ForEach(this.visibleFormatDockRows(), (row: FormatDockSettingRow): void => {
          ListItem() {
            this.FormatDockVisibleRow(row)
          }
        }, (row: FormatDockSettingRow): string => row.id)
          .onMove((from: number, to: number): void => {
            // 索引与 formatDockActions（可见有序序列）同源；Index 侧 splice 后持久化。
            this.onFormatDockActionReorder(from, to);
          })
      }
      .width('100%')
      .height(this.formatDockActions.length * Size.hsRowMinH)
      .scrollBar(BarState.Off)
      .backgroundColor(Color.Transparent)
      // 可见项不足七颗时渲染隐藏区：按出厂序沉底，普通 Column 不可拖。
      if (this.formatDockActions.length < ALL_FORMAT_DOCK_ACTIONS.length) {
        ForEach(this.hiddenFormatDockRows(), (row: FormatDockSettingRow): void => {
          this.FormatDockHiddenRow(row)
        }, (row: FormatDockSettingRow): string => row.id)
      }
      Divider()
        .color($r('app.color.line'))
        .margin({ left: Space.s4, right: Space.s4 })
      Row() {
        Text('恢复默认')
          .fontSize(FontSize.body1)
          .fontColor(this.isFormatDockDefault()
            ? $r('app.color.text_tertiary')
            : $r('app.color.brand'))
          .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: Size.hsRowMinH })
      .padding({ left: Space.s4, right: Space.s4 })
      .enabled(!this.isFormatDockDefault())
      .opacity(this.isFormatDockDefault() ? 0.45 : 1)
      .id('settings-format-dock-reset')
      .onClick((): void => { this.onFormatDockReset(); })
    }
    .width('100%')
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .clip(true)
    Text('拖动手柄调整编辑栏按钮顺序，开关控制显示；Aa 菜单始终固定在首位。')
      .fontSize(FontSize.caption)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .margin({ top: Space.s2 })
  }

  /** 一行「标签 + 值」（v2 settings-facts / setting-row：14 号、值右对齐、可选行分隔线） */
  @Builder
  InfoRow(label: string, value: string, showDivider: boolean) {
    Row() {
      Text(label)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_tertiary'))
      Text(value)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    // v2 .hs-facts：容器 padding 0 s4 s2 + >div padding s3 0 —— 左右 16 缩进由行自带
    .padding({
      left: Space.s4, right: Space.s4,
      top: showDivider ? Space.s3 : Space.s2, bottom: showDivider ? Space.s3 : Space.s2
    })
    .border(showDivider ? { width: { bottom: 1 }, color: $r('app.color.line') } : { width: 0 })
  }

  /**
   * v2 .hs-row（值行）：56 行框 + padding 8/16，标题 body1、值 body2 右对齐。
   * 区别于 .hs-facts 的 InfoRow（12px 行距）：这是与卡片同规格的独立行。
   */
  @Builder
  SettingValueRow(label: string, value: string) {
    Row({ space: Space.s3 }) {
      Text(label)
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
      Text(value)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  /**
   * v2.67：外观主题三态。沿用屏保档位的「说明列 + 右侧下拉」行，标签与当前态同源。
   */
  @Builder
  AppearanceModeRow() {
    Row({ space: Space.s3 }) {
      Column({ space: Space.s1 }) {
        Text('显示主题')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
        Text(this.appThemeModeHint())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Select(this.appThemeModeOptions())
        .selected(this.appThemeModeIndex())
        .value(this.appThemeModeLabel())
        .fontColor($r('app.color.text_secondary'))
        .font({ size: FontSize.body2 })
        .backgroundColor(Color.Transparent)
        .accessibilityText('显示主题')
        .onSelect((index: number, _text: string): void => {
          if (index >= 0 && index < 3) {
            this.onAppThemeModeChange(this.appThemeModeAt(index));
          }
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  private appThemeModeOptions(): SelectOption[] {
    return [{ value: '跟随系统' }, { value: '浅色' }, { value: '深色' }];
  }

  private appThemeModeAt(index: number): AppThemeMode {
    if (index === 1) {
      return 'light';
    }
    if (index === 2) {
      return 'dark';
    }
    return 'system';
  }

  private appThemeModeIndex(): number {
    const mode: AppThemeMode = normalizeAppThemeMode(this.appThemeMode);
    return mode === 'light' ? 1 : mode === 'dark' ? 2 : 0;
  }

  private appThemeModeLabel(): string {
    const index: number = this.appThemeModeIndex();
    return index === 1 ? '浅色' : index === 2 ? '深色' : '跟随系统';
  }

  private appThemeModeHint(): string {
    const mode: AppThemeMode = normalizeAppThemeMode(this.appThemeMode);
    if (mode === 'light') {
      return '固定为浅色，不随系统变化';
    }
    if (mode === 'dark') {
      return '固定为深色，不随系统变化';
    }
    return this.appTheme === 'dark' ? '跟随系统：当前为深色，系统切换时自动跟随' :
      '跟随系统：当前为浅色，系统切换时自动跟随';
  }

  /**
   * v1.65 65.5（2026-12-05 重设计）：轮换档位改为「行 + 右侧下拉」，
   * 与原型 v2「显示主题」同款 .hs-select；档位与标签真源在 ScreenSaver token。
   */
  @Builder
  ScreenSaverIntervalRow() {
    Row({ space: Space.s3 }) {
      Column({ space: Space.s1 }) {
        Text('名言轮换间隔')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
        Text('从右上角「…」进入屏保 / 台历；点击页面任意处返回笔记。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Select(this.screenSaverIntervalOptions())
        .selected(this.screenSaverIntervalIndex())
        .value(this.screenSaverIntervalLabel())
        .fontColor($r('app.color.text_secondary'))
        .font({ size: FontSize.body2 })
        .backgroundColor(Color.Transparent)
        .onSelect((index: number, _text: string): void => {
          if (index >= 0 && index < ScreenSaver.intervalOptions.length) {
            this.onScreenSaverIntervalChange(ScreenSaver.intervalOptions[index]);
          }
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    // v2 .hs-row：min-height 56 + padding s2 s4，行内容距卡片缘 16
    .constraintSize({ minHeight: Size.hsRowMinH })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  /** 下拉选项 = ScreenSaver.intervalLabels（「不轮换」比旧分段按钮的「不换」语境更完整）。 */
  private screenSaverIntervalOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    for (let i = 0; i < ScreenSaver.intervalLabels.length; i++) {
      options.push({ value: ScreenSaver.intervalLabels[i] });
    }
    return options;
  }

  private screenSaverIntervalIndex(): number {
    const index = ScreenSaver.intervalOptions.indexOf(this.screenSaverIntervalMs);
    return index >= 0 ? index : 0;
  }

  private screenSaverIntervalLabel(): string {
    return ScreenSaver.intervalLabels[this.screenSaverIntervalIndex()];
  }

  build() {
    Column() {
      if (this.singleScreenLayout && this.showCategoryList) {
        Scroll() {
          // v2 phone .settings-navigation：容器 padding s4、按钮白底 radius 0、
          // min-height 56、行间 1px 分隔、首尾行 r 圆角 —— 用白卡 + clip 等效实现
          Column() {
            Column() {
              this.CategoryRow('general', '通用', true, true)
              Divider().color($r('app.color.line'))
              this.CategoryRow('data', '数据', true, true)
              Divider().color($r('app.color.line'))
              this.CategoryRow('feedback', '问题与建议', true, true)
              Divider().color($r('app.color.line'))
              this.CategoryRow('about', '关于与版本记录', true, true)
            }
            .width('100%')
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
            .clip(true)
          }
          .width('100%')
          .padding(Space.s4)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .backgroundColor($r('app.color.bg_navigation'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      } else if (this.singleScreenLayout) {
        this.CategoryContent()
      } else {
        Row() {
          Scroll() {
            Column({ space: Space.s1 }) {
              this.CategoryRow('general', '通用', true, false)
              this.CategoryRow('data', '数据', true, false)
              this.CategoryRow('feedback', '问题与建议', true, false)
              this.CategoryRow('about', '关于与版本记录', true, false)
            }
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, top: Space.s3, bottom: Space.s3 })
          }
          .width(Size.sidebarW)
          .height('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .backgroundColor($r('app.color.bg_navigation'))
          .border({ width: { right: 1 }, color: $r('app.color.line') })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])

          Column() {
            this.CategoryContent()
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
  }

  /**
   * 单屏「只显示分类列表」态：右侧没有并列详情，行本身表示「进入」，
   * 此时既不该有选中高亮（v1.13 的单屏错误选中态），箭头也属多余。
   */
  private isCategoryListOnly(): boolean {
    return this.singleScreenLayout && this.showCategoryList;
  }

  /** v1.57 57.2：导航条避让高度 vp（页面侧 px2vp，禁止硬编码，qa/2026-11-13 手势条问答）。 */
  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  private isCategoryHighlighted(category: string): boolean {
    return this.selectedTab === category && !this.isCategoryListOnly();
  }

  @Builder
  CategoryRow(category: string, label: string, showArrow: boolean, listStyle: boolean) {
    Row() {
      Text(label)
        // v2 导航按钮继承正文 16 号
        .fontSize(FontSize.body1)
        .fontColor(this.isCategoryHighlighted(category)
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .layoutWeight(1)
      if (showArrow && !this.isCategoryListOnly()) {
        Icon('chevronRight', 16, $r('app.color.text_tertiary'))
      }
    }
    .width('100%')
    // v2：宽屏导航行 --touch 48 / small-r；phone 列表行 min-height 56、radius 0（容器裁圆角）
    .height(listStyle ? Size.hsRowMinH : Size.touch)
    .padding({ left: Space.s4, right: Space.s4 })
    .borderRadius(listStyle ? 0 : Radius.control)
    .backgroundColor(this.isCategoryHighlighted(category)
      ? $r('app.color.brand_bg')
      : (listStyle ? $r('app.color.bg_card') : Color.Transparent))
    .focusable(true)
    .id('settings-category-' + category)
    .onKeyEvent((event: KeyEvent): boolean => { return this.onCategoryKey(category, event); })
    .onClick(() => { this.selectCategory(category); })
    .onAppear((): void => {
      if ((!this.singleScreenLayout || this.showCategoryList) &&
        category === this.normalizedCategory(this.selectedCategory)) {
        this.focusCategoryRow(category);
      }
    })
  }

  @Builder
  CategoryContent() {
    if (this.showPrivacyPolicy) {
      PrivacyPolicyView({ onClose: this.onClosePrivacyPolicy })
        .width('100%')
        .height('100%')
    } else {
      Scroll() {
        Column() {
          if (this.selectedTab === 'general') {
            this.GeneralTab()
          } else if (this.selectedTab === 'data') {
            this.DataTab()
          } else if (this.selectedTab === 'feedback') {
            this.FeedbackTab()
          } else {
            this.AboutTab()
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: Size.contentMaxW })
        // v2 .settings-detail：宽屏 padding s5 s6 s10（20/24/40）；
        // phone 覆写 s4 s3 s8（16/12/32）—— 单屏态沿用 phone 档，不共用 pageGutter
        .padding({
          left: this.singleScreenLayout ? Space.s3 : Space.s6,
          right: this.singleScreenLayout ? Space.s3 : Space.s6,
          top: this.singleScreenLayout ? Space.s4 : Space.s5,
          bottom: (this.singleScreenLayout ? Space.s8 : Space.s10) + this.navClearanceVp()
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor($r('app.color.bg_page'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
  }

  @Builder
  GeneralTab() {
    Column() {
      Text('通用')
        .fontSize(FontSize.s3)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        // v2 h3 margin s1 0 s4 + 首组标题 top s5：CSS 竖向 margin 折叠取 max(16,20)=20，
        // ArkUI 不折叠，这里去掉 bottom、用标题的 s5 顶距还原 20px
        .margin({ top: Space.s1 })
        .focusable(true)
        // v1.32 32.8：程序化聚焦的非交互元素仅键盘遍历时显示品牌蓝焦点环（原型 [tabindex="-1"]:focus-visible）
        .focusBox({
          strokeWidth: LengthMetrics.vp(2),
          strokeColor: ColorMetrics.resourceColor($r('app.color.brand'))
        })
        .id('settings-heading-general')
        .onAppear((): void => { this.focusCategoryHeading('general'); })
      this.GroupTitle('外观')
      Column() {
        // v2.67：外观主题三态（替代只读「跟随系统」行）。
        this.AppearanceModeRow()
      }
      .width('100%')
      // v2 .hs-group：卡片 padding 0，行内自带 padding s2 s4（行内容距卡片缘 16）
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      this.GroupTitle('键盘')
      Row({ space: Space.s3 }) {
        Column({ space: Space.s1 }) {
          Text('键盘快捷键')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
          Text('连接外接键盘时可用；任意界面按 Ctrl + / 查看')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Text('›')
          .fontSize(FontSize.s3)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .constraintSize({ minHeight: Size.hsRowMinH })
      .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .focusable(true)
      .tabStop(true)
      .accessibilityText('键盘快捷键，连接外接键盘时可用；任意界面按 Ctrl + / 查看')
      .onClick(() => {
        this.onOpenKeyboardShortcuts();
      })
      this.GroupTitle('小艺入口')
      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('显示主页面小艺入口')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
            Text('开启后在笔记页顶栏显示 Agent 对话入口；关闭后隐藏')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.showXiaoyiDialogEntry })
            .accessibilityText('显示主页面小艺入口')
            .onChange((show: boolean): void => { this.onShowXiaoyiDialogEntryChange(show); })
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      this.GroupTitle('屏保 / 台历')
      Column() {
        this.ScreenSaverIntervalRow()
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      // 编辑模式标题保留键盘焦点进入（v0.7 7.x 的焦点恢复），样式与其余分组标题一致
      Text('编辑模式')
        .fontSize(FontSize.caption)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ top: Space.s5, bottom: Space.s2, left: Space.s4, right: Space.s4 })
        .focusable(true)
        .tabStop(true)
        .onKeyEvent((event: KeyEvent): boolean => { return this.onExperienceModeHeadingKey(event); })
      Column() {
        this.ExperienceModeRow('simple', '简单模式', '在排版正文中直接输入和设置基础格式。')
        this.ExperienceModeRow('professional', '专业模式', '使用 Markdown 源码、预览和双栏布局。')
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      // v2 .hs-note：caption、卡片外 margin s2 s4 0（组内左右 16 缩进）
      Text('切换时保留当前笔记的修改，也可以从右上角「…」菜单切换。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4 })
        .margin({ top: Space.s2 })
      this.GroupTitle('编辑器')
      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('显示行号')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
            Text('编辑 Markdown 时显示，预览不显示')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.showLineNumbers })
            .accessibilityText('显示行号')
            .onChange((show: boolean): void => { this.onShowLineNumbersChange(show); })
        }
        .width('100%')
        // v2 .hs-row：min-height 56 + padding s2 s4，标题/说明行整体不矮于设计稿
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      this.FormatDockGroup()
      this.GroupTitle('华为云空间')
      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('启用华为云空间同步')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
            Text('开启后，新建时选择「华为云空间」的库，其笔记正文、图片附件与改动会同步到华为云空间，同账号设备自动一致；应用设置、令牌、本地历史与其余库不上云。关闭后入口与云库创建路径全部隐藏')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.cloudSyncFeatureEnabled })
            .accessibilityText('启用华为云空间同步')
            .id('settings-cloud-sync-toggle')
            .onChange((enabled: boolean): void => { this.onCloudSyncFeatureChange(enabled); })
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      Text('需在系统「设置 → 云空间」中允许本应用同步；关闭不影响已有的本机、外部目录与 Git 知识库。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4 })
        .margin({ top: Space.s2 })
      this.GroupTitle('写作统计')
      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('启用写作统计')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
            Text('关闭后隐藏入口与侧栏连写条，并停止后台连写数据扫描')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.statsEnabled })
            .accessibilityText('启用写作统计')
            .onChange((enabled: boolean): void => { this.onStatsEnabledChange(enabled); })
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      this.GroupTitle('阅读与编辑布局')
      Column() {
        // v2 阅读与编辑布局首行是 .hs-row（56 行框），不是 .hs-facts
        this.SettingValueRow('当前栏宽', this.paneWidthSummary)
        Text('恢复等分栏宽')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.brand'))
          .constraintSize({ minHeight: Size.hsRowMinH })
          .padding({ left: Space.s4, right: Space.s4 })
          .focusable(true)
          .id('settings-reset-pane-widths')
          .onClick(() => { this.onResetSplit(); })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      // v2 .hs-note：caption、卡片外 margin s2 s4 0
      Text('拖动导航和正文分隔条调整栏宽；编辑与预览比例会自动保存。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4 })
        .margin({ top: Space.s2 })
      this.GroupTitle('高级')
      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('诊断信息')
              .fontSize(FontSize.body1)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('用于设备验收')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text(this.diagnosticsExpanded ? '⌃' : '⌄')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        // v2 .hs-row（summary 展开行）：min-height 56 + padding s2 s4，标题/说明撑开时整行随之变高
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .focusable(true)
        .id('settings-diagnostics-row')
        .onClick((): void => { this.diagnosticsExpanded = !this.diagnosticsExpanded; })
        if (this.diagnosticsExpanded) {
          this.InfoRow('当前形态', this.formLabel(), true)
          this.InfoRow('断点', this.breakpoint, true)
          this.BuildCommitRow()
          this.RecentErrorSection()
          this.InfoRow('库目录', this.vaultDir(), true)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 「构建提交」一行（v1.15）：显示构建期注入的标识，并提供复制。
   * 复制内容只有标识本身；未知状态不伪造标识也不复制。
   */
  @Builder
  BuildCommitRow() {
    Row() {
      Text('构建提交')
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_tertiary'))
      Text(buildCommitLabel(this.buildCommitState(), this.buildCommitLabelText()))
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
      Text('复制')
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.brand'))
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s2 })
        .focusable(true)
        .accessibilityText('复制构建提交号')
        .enabled(isBuildCommitKnown(this.buildCommitState()))
        .opacity(isBuildCommitKnown(this.buildCommitState()) ? 1 : 0.4)
        .onClick((): void => { void this.copyBuildCommit(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    // v2 .hs-facts：行距卡片缘 16
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  /** BuildProfile 由 hvigor 在构建时生成；字段缺失一律按未知处理，不沿用旧值。 */
  private buildCommitState(): string {
    return typeof BuildProfile.buildCommitState === 'string' ? BuildProfile.buildCommitState : 'unknown';
  }

  private buildCommitLabelText(): string {
    return typeof BuildProfile.buildCommitLabel === 'string' ? BuildProfile.buildCommitLabel : '';
  }

  private async copyBuildCommit(): Promise<void> {
    const payload: string = buildCommitCopyPayload(this.buildCommitState(), this.buildCommitLabelText());
    if (payload.length === 0) {
      promptAction.showToast({ message: '构建提交未知，不复制' });
      return;
    }
    // 样板收口 common/Clipboard；失败埋点经 onFailure 保留
    await copyPlainText(payload, '已复制构建提交号', '复制失败，请手动记录', (): void => {
      this.recordClipboardFailure('build_commit_copy');
    });
  }

  @Builder
  RecentErrorSection() {
    Column({ space: Space.s2 }) {
      Text(`最近错误（仅显示最近 ${RecentErrorStore.VISIBLE_DAYS} 天）`)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
      if (!this.recentErrorsAvailable) {
        Text('最近错误记录暂不可用，请重启应用后重试')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      } else if (this.recentErrors.length === 0) {
        Text(`暂无最近 ${RecentErrorStore.VISIBLE_DAYS} 天内的错误记录`)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      } else {
        ForEach(this.recentErrors, (record: RecentErrorRecord) => {
          Text(formatRecentError(record))
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ top: Space.s2, bottom: Space.s2 })
            .border({ width: { bottom: 1 }, color: $r('app.color.line') })
        })
        Text('复制最近错误')
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.brand'))
          .height(Size.touch)
          .focusable(true)
          .accessibilityText('复制最近错误记录')
          .onClick((): void => { void this.copyRecentErrors(); })
      }
    }
    .width('100%')
    // v2 .hs-facts：行距卡片缘 16
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  private refreshRecentErrors(): void {
    if (this.recentErrorStore === null) {
      this.recentErrors = [];
      this.recentErrorsAvailable = false;
      return;
    }
    const records: RecentErrorRecord[] | null = this.recentErrorStore.load();
    this.recentErrorsAvailable = this.recentErrorStore.isAvailable() && records !== null;
    this.recentErrors = filterRecentErrors(records ?? [], Date.now());
  }

  private recordClipboardFailure(phase: 'build_commit_copy' | 'recent_errors_copy'): void {
    if (this.recentErrorStore !== null) {
      this.recentErrorStore.recordFailure('settings', phase, 'clipboard_failure', 'not_completed', 'retry');
    }
    this.refreshRecentErrors();
  }

  /**
   * v1.17：检查更新 —— 仅由用户主动点击触发（D-2，进入关于页不自动请求）；
   * 进行中给可见进行态并禁用重复点击（§3.1）；冷却 5 分钟跨会话持久化（D-3）。
   */
  private startAppUpdateCheck(): void {
    if (this.appUpdatePhase === 'checking') {
      return;
    }
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    if (this.appUpdateStore === null) {
      this.appUpdateStore = new AppUpdateCheckStore(context);
    }
    this.appUpdatePhase = 'checking';
    const store: AppUpdateCheckStore = this.appUpdateStore;
    void this.runAppUpdateCheckFromDevice(context, store);
  }

  /**
   * 2026-11-15 冷启动优化：updateManager（@kit.AppGalleryKit）改走设备层
   * AppUpdateCheckDevice 动态 import —— 用户点「检查更新」时才加载该 kit。
   */
  private async runAppUpdateCheckFromDevice(context: common.UIAbilityContext,
    store: AppUpdateCheckStore): Promise<void> {
    try {
      const deviceModule: ESObject = await import('../model/AppUpdateCheckDevice');
      const runCheck: (context: common.UIAbilityContext, store: AppUpdateCheckStore) =>
        Promise<AppUpdateCheckOutcome> = deviceModule.runAppUpdateCheck;
      const outcome: AppUpdateCheckOutcome = await runCheck(context, store);
      this.appUpdatePhase = outcome.phase;
      this.appUpdateClock = outcome.lastCheckClock;
    } catch (_error) {
      // 理论不可达（设备层内部已全捕获）；兜底防止界面停留在「检查中」。
      this.appUpdatePhase = 'generic';
    }
  }

  /** v1.17：检查更新的状态文案（原型 updateDemoStates 八态 + 弹框失败兜底；不显示市场版本号，V3）。 */
  private appUpdateStatusText(): string {
    switch (this.appUpdatePhase) {
      case 'checking':
        return '正在检查…';
      case 'available':
        return '发现可用更新。';
      case 'latest':
        return '当前没有可用更新。上次检查：' + this.appUpdateClock + '。';
      case 'network':
        return '网络不可用，检查失败。请检查网络后重试。';
      case 'background':
        return '应用当前不在前台，请返回后重试。';
      case 'privacy':
        return '请先在华为应用市场完成隐私协议确认，再重试。';
      case 'limited':
        return '刚刚检查过：当前没有可用更新（上次检查 ' + this.appUpdateClock + '）。5 分钟后可再次联网检查。';
      case 'dialog_failed':
        return '暂时无法打开系统更新弹框，请稍后重试，或自行打开华为应用市场完成更新。';
      case 'generic':
        return '检查失败，请稍后重试。';
      default:
        return '仅在你点按时检查；不会读取笔记内容。';
    }
  }

  private async copyRecentErrors(): Promise<void> {
    const payload: string = formatRecentErrorsForCopy(this.recentErrors);
    if (payload.length === 0) {
      promptAction.showToast({ message: '暂无可复制的错误记录' });
      return;
    }
    // 样板收口 common/Clipboard；失败埋点经 onFailure 保留
    await copyPlainText(payload, '已复制最近错误记录', '复制失败，请稍后重试', (): void => {
      this.recordClipboardFailure('recent_errors_copy');
    });
  }

  @Builder
  AgentTab() {
    Column({ space: Space.s4 }) {
      Text('Agent 配置')
        .fontSize(FontSize.body2)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('配置保存在本机；更改只影响下一轮，已经运行的轮次使用启动时快照。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Text('系统提示词')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      TextArea({ text: this.systemPromptDraft, placeholder: '编辑系统提示词' })
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .backgroundColor($r('app.color.bg_card'))
        .padding(Space.s3)
        .height(Size.promptAreaH)
        .borderRadius(Radius.control)
        .border({ width: 1, color: $r('app.color.line') })
        .onChange((value: string): void => { this.systemPromptDraft = value; })
      Row({ space: Space.s2 }) {
        Button('保存系统提示词')
          .height(Size.buttonH)
          .fontSize(FontSize.body3)
          .onClick(() => { this.saveSystemPrompt(); })
        Button('恢复内置默认')
          .height(Size.buttonH)
          .fontSize(FontSize.body3)
          .onClick(() => { this.restoreSystemPrompt(); })
      }
      .width('100%')
      Text('内置 Skills')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      ForEach(AgentConfigStore.skillDefaults(), (skill: AgentSkillDefault, index: number) => {
        Column({ space: Space.s2 }) {
          Text(skill.name + ' · 内置版本 ' + skill.revision.toString())
            .fontSize(FontSize.body3)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          TextArea({ text: this.skillPrompts[index] ?? skill.prompt, placeholder: '编辑 Skill 提示词' })
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_card'))
            .padding(Space.s3)
            .height(Size.skillPromptAreaH)
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.line') })
            .onChange((value: string): void => {
              const prompts: string[] = this.skillPrompts.slice();
              prompts[index] = value;
              this.skillPrompts = prompts;
            })
          Row({ space: Space.s2 }) {
            Button('保存 Skill')
              .height(Size.buttonH)
              .fontSize(FontSize.caption)
              .onClick(() => { this.saveSkillPrompt(index); })
            Button('恢复内置')
              .height(Size.buttonH)
              .fontSize(FontSize.caption)
              .onClick(() => { this.restoreSkillPrompt(index); })
          }
          .width('100%')
        }
        .width('100%')
        .padding(Space.s3)
        .borderRadius(Radius.card)
        .border({ width: 1, color: $r('app.color.line') })
        .backgroundColor($r('app.color.bg_card'))
      }, (skill: AgentSkillDefault) => skill.id)
      Text('本地工具')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      ForEach(AgentConfigStore.toolNames(), (name: string, index: number) => {
        Row() {
          Text(name)
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.toolEnabled[index] === true })
            .onChange((enabled: boolean): void => { this.setToolEnabled(index, enabled); })
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.bg_card'))
      }, (name: string) => name)
      this.AgentSessionManagement()
      if (this.agentMessage.length > 0) {
        Text(this.agentMessage)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
      Text('小艺平台接入、后台执行和系统通知尚未启用。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  AgentSessionManagement() {
    Column({ space: Space.s2 }) {
      Text('对话管理')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('对话、草稿、运行记录和撤销数据保存在本机。可切换查看全部对话，并按所属知识库恢复或删除已归档对话。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: Space.s2 }) {
        Text('已归档')
          .fontSize(FontSize.body3)
          .fontColor(this.sessionFilter === 'archived' ? $r('app.color.brand') : $r('app.color.text_secondary'))
          .height(Size.touch)
          .padding({ left: Space.s3, right: Space.s3 })
          .borderRadius(Radius.control)
          .backgroundColor(this.sessionFilter === 'archived' ?
            $r('app.color.brand_bg') : $r('app.color.bg_card'))
          .onClick(() => { this.setSessionFilter('archived'); })
        Text('全部对话')
          .fontSize(FontSize.body3)
          .fontColor(this.sessionFilter === 'all' ? $r('app.color.brand') : $r('app.color.text_secondary'))
          .height(Size.touch)
          .padding({ left: Space.s3, right: Space.s3 })
          .borderRadius(Radius.control)
          .backgroundColor(this.sessionFilter === 'all' ?
            $r('app.color.brand_bg') : $r('app.color.bg_card'))
          .onClick(() => { this.setSessionFilter('all'); })
      }
      .width('100%')
      if (this.managedSessions.length === 0) {
        Text(this.sessionFilter === 'archived' ? '没有已归档对话。' : '没有对话。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .padding({ top: Space.s2, bottom: Space.s2 })
      }
      ForEach(this.managedSessions, (session: AgentSession) => {
        Row({ space: Space.s2 }) {
          Icon('message', 18, $r('app.color.text_tertiary'))
          Column({ space: Space.s1 }) {
            Text(session.title)
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.vaultName(session.vaultId) + ' · ' + session.messages.length.toString() + ' 条消息')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          if (session.archived === true) {
            Text('恢复')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.brand'))
              .height(Size.touch)
              .padding({ left: Space.s2, right: Space.s2 })
              .onClick(() => { void this.restoreSession(session); })
          }
          Text('删除')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.danger'))
            .height(Size.touch)
            .padding({ left: Space.s2, right: Space.s2 })
            .onClick(() => { this.openDeleteSessionDialog(session); })
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s2, right: Space.s2 })
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.bg_card'))
      }, (session: AgentSession) => session.vaultId + '/' + session.id)
      if (this.sessionMessage.length > 0) {
        Text(this.sessionMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding(Space.s3)
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_secondary'))
  }

  @Builder
  DataTab() {
    Column() {
      Text('数据')
        .fontSize(FontSize.s3)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        // v2 h3 margin s1 0 s4 + 首组标题 top s5：CSS margin 折叠取 max(16,20)=20，ArkUI 不折叠
        .margin({ top: Space.s1 })
        .focusable(true)
        // v1.32 32.8：程序化聚焦的非交互元素仅键盘遍历时显示品牌蓝焦点环（原型 [tabindex="-1"]:focus-visible）
        .focusBox({
          strokeWidth: LengthMetrics.vp(2),
          strokeColor: ColorMetrics.resourceColor($r('app.color.brand'))
        })
        .id('settings-heading-data')
        .onAppear((): void => { this.focusCategoryHeading('data'); })
      this.GroupTitle('应用备份')
      Column() {
        Row({ space: Space.s3 }) {
          Column() {
            Text('导出应用备份')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            Text('打包全部沙箱库、回收站、草稿、Agent 记录和应用偏好')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .margin({ top: Space.s1 })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Icon('chevronRight', 16, $r('app.color.text_tertiary'))
        }
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .focusable(true)
        .id('settings-app-backup-row')
        .accessibilityText('导出应用备份，包含所有沙箱库和应用偏好')
        .onClick((): void => { this.openApplicationBackup('export', 'settings-app-backup-row'); })
        Divider().color($r('app.color.line'))
        Row({ space: Space.s3 }) {
          Column() {
            Text('从备份恢复')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            Text('选择应用备份并全量替换当前数据')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .margin({ top: Space.s1 })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Icon('chevronRight', 16, $r('app.color.text_tertiary'))
        }
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .focusable(true)
        .id('settings-app-restore-row')
        .accessibilityText('从应用备份恢复，会全量替换当前数据')
        .onClick((): void => { this.openApplicationBackup('import', 'settings-app-restore-row'); })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      Text('恢复不会合并数据；建议先保存一份当前应用备份。外部目录内容和 Git 令牌不随备份迁移。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4 })
        .margin({ top: Space.s2 })
      this.GroupTitle('单个知识库')
      Column() {
        Row({ space: Space.s3 }) {
          Column() {
            Text('导出当前知识库（ZIP）')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.brand'))
              .width('100%')
            Text(this.exportBackupHint())
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .margin({ top: Space.s1 })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Icon('chevronRight', 16, $r('app.color.text_tertiary'))
        }
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .borderRadius(Radius.control)
        .focusable(!this.exportBackupDisabled())
        .enabled(!this.exportBackupDisabled())
        .opacity(this.exportBackupDisabled() ? 0.4 : 1)
        .id('settings-export-vault-row')
        .accessibilityText(this.exportBackupDisabled()
          ? '导出当前知识库，已禁用，' + this.exportBackupHint() : '导出当前知识库')
        .onClick((): void => {
          this.onExportCurrentVault('settings-export-vault-row');
        })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      Text('不包含应用设置、草稿、回收站与访问令牌。其他知识库可在「管理库」中逐个分享。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4 })
        .margin({ top: Space.s2 })
      this.GroupTitle('本地数据')
      Column() {
        // 危险行（v2 .hs-row.hs-danger：透明底、标题用 danger 色），确认在组内展开
        Row() {
          Text(this.resetting ? '正在重置…' : '重置所有数据…')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.danger'))
            .layoutWeight(1)
            .textAlign(TextAlign.Start)
        }
        .width('100%')
        // v2 .hs-row：min-height 56（原型同款行框）+ padding s2/s4；边距在行上，卡片不加整体 padding
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .constraintSize({ minHeight: Size.hsRowMinH })
        .focusable(true)
        .enabled(!this.resetting)
        .opacity(this.resetting ? 0.4 : 1)
        .onClick((): void => { this.openResetConfirm(); })
        if (this.resetConfirmOpen) {
          // v2 .hs-group > *+*：确认区与危险行之间的 1px 分隔线
          Divider().color($r('app.color.line'))
          Column() {
            Text('确定重置所有数据？')
              .fontSize(FontSize.body1)
              .fontWeight(Weight.semibold)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            // v1.37 37.4：重置前建议先导出，行内链接复用 37.2 的分享入口；不改变重置步骤
            Text() {
              Span('建议先')
              Span('导出应用备份')
                .fontColor($r('app.color.brand'))
                .onClick((): void => {
                  this.resetConfirmOpen = false;
                  this.openApplicationBackup('export', 'settings-app-backup-row');
                })
              Span('作为备份，之后可在「设置 → 数据 → 从备份恢复」中还原。')
            }
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .margin({ top: Space.s2 })
            Text('本页编辑、插入图片、文件操作和回收站将一并清除，栏宽偏好也会清除，无法撤销。')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .margin({ top: Space.s2 })
            Row({ space: Space.s2 }) {
              Text('取消')
                .fontSize(FontSize.body2)
                .fontColor($r('app.color.text_primary'))
                .height(Space.s10)
                .padding({ left: Space.s4, right: Space.s4 })
                .textAlign(TextAlign.Center)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.bg_secondary'))
                .onClick((): void => { this.resetConfirmOpen = false; })
              Text('确认重置')
                .fontSize(FontSize.body2)
                .fontColor($r('app.color.on_brand'))
                .height(Space.s10)
                .padding({ left: Space.s4, right: Space.s4 })
                .textAlign(TextAlign.Center)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.danger'))
                .enabled(!this.resetting)
                .opacity(this.resetting ? 0.4 : 1)
                .onClick((): void => { void this.resetData(); })
            }
            .width('100%')
            .justifyContent(FlexAlign.End)
            .margin({ top: Space.s3 })
          }
          // v2 .hs-confirm：padding s4、无底色无圆角，随卡片底色平铺
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(Space.s4)
        }
        if (this.resetError.length > 0) {
          Divider().color($r('app.color.line'))
          Text(this.resetError)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.danger'))
            .width('100%')
            .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        }
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      Column() {
        Text('会清除本地笔记库、草稿、回收站、最近打开、同步配置和访问令牌，重新打开后恢复为全新空白知识库，无法撤销。远端仓库不受影响。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      .width('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .margin({ top: Space.s2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  AboutTab() {
    Column() {
      Text('关于与版本记录')
        .fontSize(FontSize.s3)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        // v2 .settings-content.hs h3：margin s1 0 s4
        .margin({ top: Space.s1, bottom: Space.s4 })
        .focusable(true)
        // v1.32 32.8：程序化聚焦的非交互元素仅键盘遍历时显示品牌蓝焦点环（原型 [tabindex="-1"]:focus-visible）
        .focusBox({
          strokeWidth: LengthMetrics.vp(2),
          strokeColor: ColorMetrics.resourceColor($r('app.color.brand'))
        })
        .id('settings-heading-about')
        .onAppear((): void => { this.focusCategoryHeading('about'); })
      // hero（v2 .hs-hero：图标 / 名称 / 版本 / 标语居中，不再与分组卡片同列左对齐）
      Column() {
        Image($r('app.media.app_icon_1024'))
          .width(Size.aboutHeroIcon)
          .height(Size.aboutHeroIcon)
          .objectFit(ImageFit.Contain)
          .borderRadius(Radius.menu)
        Text('曜石笔记')
          .fontSize(FontSize.s3)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
          .margin({ top: Space.s3 })
        Text(this.versionText())
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_tertiary'))
          .margin({ top: Space.s1 })
        Text('为 XT2 三折叠做的本地 Markdown 笔记')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .margin({ top: Space.s2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: Space.s4, bottom: Space.s6 })
      // v2 关于卡：三行结构（邮箱 / 隐私政策 / 开源许可），行内自带 16 缩进，卡片 padding 0
      Column() {
        Row({ space: Space.s3 }) {
          Text('反馈邮箱')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Text(FEEDBACK_EMAIL)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.brand'))
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        Divider().color($r('app.color.line'))
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row() {
            Text('隐私政策')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
              .textAlign(TextAlign.Start)
            Icon('chevronRight', 16, $r('app.color.text_tertiary'))
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        // v2 .hs-row（a.hs-row.hs-button）：行框 56，行内 Row 撑满整行；左右 s4 缩进由按钮行自带（不能清零，否则文字贴卡片边框）
        .height(Size.hsRowMinH)
        .padding({ left: Space.s4, right: Space.s4 })
        .backgroundColor(Color.Transparent)
        .accessibilityText('查看隐私政策')
        .onClick((): void => { this.onOpenPrivacyPolicy(); })
        Divider().color($r('app.color.line'))
        Row() {
          Column({ space: Space.s1 }) {
            Text('开源许可')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.text_primary'))
            Text('含 isomorphic-git、CodeMirror 等 MIT 组件')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text('MIT')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_tertiary'))
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .margin({ bottom: Space.s4 })

      // 双包共存（2026-11-19）：dev 包（com.jxg.huaweiobsidian.dev）不上 AGC，
      // 「检查更新」必然失败，整组隐藏；default（上架包）不受影响。
      if (this.productNameOfBuild !== 'dev') {
        // v1.17：检查更新组（原型 .update-check-group，32.11 s4 下间距规则）；
        // 仅用户主动点击触发（D-2），结果文案不显示市场版本号（V3），系统弹框接管更新引导（V4）。
        Column() {
          Row({ space: Space.s3 }) {
            Column() {
              Text('检查更新')
                .fontSize(FontSize.body1)
                .fontColor($r('app.color.text_primary'))
              Text(this.appUpdateStatusText())
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_tertiary'))
                .margin({ top: Space.s1 })
                .accessibilityText(this.appUpdateStatusText())
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Button(this.appUpdatePhase === 'checking' ? '检查中…' : '检查更新')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.brand'))
              .backgroundColor($r('app.color.bg_navigation'))
              .height(Space.s10)
              .padding({ left: Space.s4, right: Space.s4 })
              .enabled(this.appUpdatePhase !== 'checking')
              .accessibilityText(this.appUpdatePhase === 'checking' ? '正在检查更新' : '检查更新')
              .onClick((): void => { this.startAppUpdateCheck(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          // v2 .hs-row.update-check-row：min-height 56 + 上下 s2，状态说明换行时整行随之变高
          .constraintSize({ minHeight: Size.hsRowMinH })
          .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })

          if (this.appUpdatePhase === 'available') {
            Text('继续操作将由系统升级弹框接管；弹框由系统显示。')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .padding({ left: Space.s4, right: Space.s4 })
              .margin({ top: Space.s2 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .borderRadius(Radius.card)
        .border({ width: 1, color: $r('app.color.line') })
        .backgroundColor($r('app.color.bg_card'))
        .margin({ bottom: Space.s4 })
      }

      this.GroupTitle('更新日志')
      Column() {
        // v1.32 32.9：只显示版本号 ≤ 已安装版本的条目；没有符合条目时显示占位（原型 .release-empty）
        if (this.releasedRecentEntries().length === 0) {
          Text('当前版本的更新说明将在发布后显示。')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding(Space.s4)
        } else {
          Column() {
            ChangelogList({ entries: this.releasedRecentEntries() })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: Space.s4, right: Space.s4 })
        }
        Row({ space: Space.s3 }) {
          Text('查看完整版本记录')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Icon('chevronRight', 16, $r('app.color.text_tertiary'))
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .focusable(true)
        .id('settings-changelog-row')
        .onClick(() => { this.onOpenHistory(); })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FeedbackTab() {
    Column() {
      Text('问题与建议')
        .fontSize(FontSize.s3)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        // v2 .settings-content.hs h3：margin s1 0 s4
        .margin({ top: Space.s1, bottom: Space.s4 })
        .focusable(true)
        // v1.32 32.8：程序化聚焦的非交互元素仅键盘遍历时显示品牌蓝焦点环（原型 [tabindex="-1"]:focus-visible）
        .focusBox({
          strokeWidth: LengthMetrics.vp(2),
          strokeColor: ColorMetrics.resourceColor($r('app.color.brand'))
        })
        .id('settings-heading-feedback')
        .onAppear((): void => { this.focusCategoryHeading('feedback'); })
      // v2 .hs-lead：说明句在卡片外，body2 + muted
      Text('请描述操作步骤、实际结果和期望结果，帮助我们了解问题。')
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .margin({ bottom: Space.s3 })
      // v2 .hs-form：表单卡，padding 8 16 16（卡片 padding 0，行内自带缩进）
      Column() {
        Column() {
          Text('操作步骤')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ top: Space.s3, bottom: Space.s2 })
          TextArea({ text: this.feedbackSteps })
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_secondary'))
            .padding(Space.s3)
            .constraintSize({ minHeight: Space.s16 + Space.s2 })
            .borderRadius(Radius.control)
            .border({ width: 1, color: Color.Transparent })
            .onChange((value: string): void => { this.feedbackSteps = value; })
          Text('实际结果')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ top: Space.s3, bottom: Space.s2 })
          TextArea({ text: this.feedbackActual })
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_secondary'))
            .padding(Space.s3)
            .constraintSize({ minHeight: Space.s16 + Space.s2 })
            .borderRadius(Radius.control)
            .border({ width: 1, color: Color.Transparent })
            .onChange((value: string): void => { this.feedbackActual = value; })
          Text('期望结果')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ top: Space.s3, bottom: Space.s2 })
          TextArea({ text: this.feedbackExpected })
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_secondary'))
            .padding(Space.s3)
            .constraintSize({ minHeight: Space.s16 + Space.s2 })
            .borderRadius(Radius.control)
            .border({ width: 1, color: Color.Transparent })
            .onChange((value: string): void => { this.feedbackExpected = value; })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: Space.s2, left: Space.s4, right: Space.s4, bottom: Space.s4 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      // v2 预览卡：预览行 + 反馈邮箱行，卡片 padding 0，行内自带 16 缩进
      Column() {
        Row({ space: Space.s3 }) {
          Text('预览反馈内容')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Icon('chevronRight', 16, $r('app.color.text_tertiary'))
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .focusable(true)
        .id('settings-feedback-preview-row')
        .onClick((): void => { this.previewFeedback(); })
        if (this.feedbackPreview.length > 0) {
          Text(this.feedbackPreview)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: Space.s4, right: Space.s4 })
            .margin({ bottom: Space.s2 })
        }
        Divider().color($r('app.color.line'))
        Row({ space: Space.s3 }) {
          Text('反馈邮箱')
            .fontSize(FontSize.body1)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Text(FEEDBACK_EMAIL)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.brand'))
        }
        .width('100%')
        .constraintSize({ minHeight: Size.hsRowMinH })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .margin({ top: Space.s4 })
      // v2 .hs-primary：卡外主按钮，48 高 pill 蓝底白字
      Button('发送反馈邮件')
        .fontSize(FontSize.body1)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.on_brand'))
        .width('100%')
        .height(Space.s12)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.brand'))
        .accessibilityText('发送反馈邮件')
        .onClick((): void => { void this.openFeedbackEmail(); })
        .margin({ top: Space.s5 })
      Text('将在邮件应用中创建邮件，由你编辑并确认发送。若未打开，可使用上方邮箱地址手动发送。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .margin({ top: Space.s2 })
      Text('不会自动附带笔记、对话或日志；添加截图前请检查私人信息。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      if (this.feedbackError.length > 0) {
        Text(this.feedbackError)
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.danger'))
          .width('100%')
          .margin({ top: Space.s2 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

}
