/**
 * TodoPage.ets —— 全库待办独立页面（v2.74 · 74.4 页面与可访问性 / 74.6 日期与负责人展示）
 *
 * 口径真源：docs/releases/v2.74/需求文档.md（D2 / D5 / D6 / 74.4 / 74.6）
 * 视觉参考：docs/prototype/v2/全库待办视图设计.md §1–§5 与 docs/prototype/v2/index.html todo 段。
 *
 * 边界：
 * - 页面只消费上层传入的 TodoTask 与回调：不扫描文件、不发起 IO、不写回、不导航；
 *   解析 / 分组 / 排序 / 筛选 / 日期标签全部来自 model/TodoTasks 纯函数，本文件不抄原型正则、不自己 sort。
 * - 排列（sortMode）与负责人（assignee）只是本页 @State：离开页面即销毁重置，不写任何偏好存储，
 *   不写入笔记，也不跨页共享。
 * - 错误 / 成功横幅原样展示上层拼好的 errorMessage / noticeMessage（上层 errorMessage 已含
 *   「这一条没有改成已完成：…」完整句子，noticeMessage 已含「…只改了这一行…」），这里不再拼前缀，避免重复。
 * - 任务文字是笔记内容：本文件不写运行日志 / 埋点 / 网络，也不把 task.text 交给任何日志接口。
 * - 全屏自绘页（不叠加 Appbar）：自避状态栏与手势条，根容器扩展安全区，见 statusBarClearanceVp / navClearanceVp。
 */
import {
  TodoTask,
  TodoGroup,
  TodoAssigneeOption,
  TODO_FILTER_ALL,
  TODO_FILTER_NONE,
  todoDueState,
  todoDueLabel,
  todoSortByDue,
  todoGroupByNote,
  todoAssigneeOptions,
  todoFilterTasks,
  todoNormalizeAssignee
} from '../model/TodoTasks';
import { Icon } from '../common/Icons';
import {
  FontSize,
  Interaction,
  LINE_HEIGHT_BODY,
  Radius,
  Shadow,
  Size,
  Space,
  Weight
} from '../common/Tokens';
import { Breakpoint } from '../model/Breakpoint';

/** 排列方式取值（仅本页 @State，不持久化）。 */
const TODO_SORT_NOTE: string = 'note';
const TODO_SORT_DUE: string = 'due';

/**
 * 概览大数字字号：原型 .todo-total-number = --stats-number × .78（76 × .78 ≈ 59.28）。
 * 复用统计页大数字 token 计算，不新造字号档。
 */
const TODO_TOTAL_FONT: number = Size.statsNumber * 0.78;

/**
 * 轻薄提示条（刷新 / 部分失败 / 错误 / 成功）：清单上方横幅。
 * 颜色全部走既有 app.color.* token；错误与成功文案由上层给全文，本组件原样展示。
 */
@Component
struct TodoBanner {
  /** 'info' | 'warning' | 'error' | 'success' */
  @Prop kind: string = 'info';
  @Prop title: string = '';
  @Prop message: string = '';
  @Prop actionLabel: string = '';
  @Prop actionId: string = '';
  @Prop bannerId: string = '';
  onAction: () => void = () => {};

  private bannerFg(): Resource {
    if (this.kind === 'warning') {
      return $r('app.color.cb_warn');
    }
    if (this.kind === 'error') {
      return $r('app.color.danger');
    }
    if (this.kind === 'success') {
      return $r('app.color.success');
    }
    return $r('app.color.brand');
  }

  private bannerBg(): Resource {
    if (this.kind === 'warning') {
      return $r('app.color.cb_warn_bg');
    }
    if (this.kind === 'error') {
      return $r('app.color.danger_bg');
    }
    if (this.kind === 'success') {
      return $r('app.color.success_bg');
    }
    return $r('app.color.brand_bg');
  }

  private bannerSpeech(): string {
    if (this.title.length > 0) {
      return this.title + '。' + this.message;
    }
    return this.message;
  }

  build() {
    Row({ space: Space.s3 }) {
      Column() {
        // Icon 是全局 @Builder（按值实参首帧固化）：图标名 / 颜色随 kind 切换必须走 if/else 分支，
        // 不能传 this.bannerIcon() / this.bannerFg()（test_icon_builder_args 防线）。
        if (this.kind === 'warning') {
          Icon('task', Space.s5, $r('app.color.cb_warn'))
        } else if (this.kind === 'error') {
          Icon('close', Space.s5, $r('app.color.danger'))
        } else if (this.kind === 'success') {
          Icon('check', Space.s5, $r('app.color.success'))
        } else {
          Icon('sync', Space.s5, $r('app.color.brand'))
        }
      }
      .accessibilityLevel('no')

      Column({ space: Space.s1 }) {
        if (this.title.length > 0) {
          Text(this.title)
            .fontSize(FontSize.body2)
            .fontWeight(Weight.semibold)
            .fontColor(this.bannerFg())
            .width('100%')
            .lineHeight(FontSize.body2 * 1.5)
        }
        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(this.title.length > 0 ? FontSize.caption : FontSize.body2)
            .fontColor(this.title.length > 0
              ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
            .width('100%')
            .lineHeight((this.title.length > 0 ? FontSize.caption : FontSize.body2) * 1.65)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.actionLabel.length > 0) {
        Row() {
          Text(this.actionLabel)
            .fontSize(FontSize.caption)
            .fontWeight(Weight.semibold)
            .fontColor(this.bannerFg())
            .maxLines(1)
        }
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .borderRadius(Radius.full)
        .border({ width: 1, color: this.bannerFg() })
        .backgroundColor($r('app.color.bg_card'))
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .focusable(true)
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.actionLabel)
        .id(this.actionId)
        .onClick((): void => { this.onAction(); })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .borderRadius(Radius.control)
    .border({ width: 1, color: this.bannerFg() })
    .backgroundColor(this.bannerBg())
    .accessibilityText(this.bannerSpeech())
    .id(this.bannerId)
  }
}

/**
 * 单条任务行：左侧独立复选框（完成）、右侧任务原文按钮（看原文）。
 * 两个命中区是 Row 的两个独立子节点，互不重叠；文字保留原文、可换行、不 maxLines / 不省略。
 * 读屏：复选框与文字按钮的 accessibilityText 都含任务原文、完成态、截止日期与负责人。
 */
@Component
struct TodoTaskRow {
  @Prop task: TodoTask = {
    id: '', path: '', title: '', line: 0, text: '', dueDate: '', assignees: [], markerOffset: 0
  };
  @Prop today: string = '';
  /** 本行正在写回（显示写入中，禁用重复点击）。 */
  @Prop busy: boolean = false;
  /** 整页禁止勾选：busyTaskId 非空 / 首次读取 / 刷新中 / 整体失败。 */
  @Prop locked: boolean = false;
  /** 是否组内第一行（第一行紧贴组头，不再画顶部分隔线）。 */
  @Prop first: boolean = false;
  /** 手机：收紧卡片内边距，但复选框 48vp 热区不变。 */
  @Prop compact: boolean = false;
  /** 按截止日期排列时显示来源笔记名与路径。 */
  @Prop showOrigin: boolean = false;
  onToggle: (task: TodoTask) => void = (_task: TodoTask): void => {};
  onOpenTask: (task: TodoTask) => void = (_task: TodoTask): void => {};

  private dueFg(): Resource {
    const state: string = todoDueState(this.task.dueDate, this.today);
    if (state === 'overdue') {
      return $r('app.color.danger');
    }
    if (state === 'today') {
      return $r('app.color.brand');
    }
    return $r('app.color.text_secondary');
  }

  private dueBg(): Resource {
    const state: string = todoDueState(this.task.dueDate, this.today);
    if (state === 'overdue') {
      return $r('app.color.danger_bg');
    }
    if (state === 'today') {
      return $r('app.color.brand_bg');
    }
    return $r('app.color.bg_secondary');
  }

  /** 读屏用的日期补语：仅在有合法截止日期（label 非空）时出现。 */
  private dueSpeech(): string {
    const label: string = todoDueLabel(this.task.dueDate, this.today);
    return label.length > 0 ? '，截止 ' + label : '';
  }

  private assigneeSpeech(): string {
    let speech: string = '';
    for (let i: number = 0; i < this.task.assignees.length; i++) {
      speech += '，负责人 @' + this.task.assignees[i];
    }
    return speech;
  }

  private checkLabel(): string {
    return '完成待办：' + this.task.text + '，未完成'
      + (this.busy ? '，正在写入' : '') + this.dueSpeech() + this.assigneeSpeech();
  }

  private openLabel(): string {
    return '查看原文：' + this.task.title + '，第 ' + this.task.line.toString() + ' 行：'
      + this.task.text + this.dueSpeech() + this.assigneeSpeech();
  }

  private checkDisabled(): boolean {
    return this.locked || this.busy;
  }

  private handleCheck(): void {
    if (this.checkDisabled()) {
      return;
    }
    this.onToggle(this.task);
  }

  private handleOpen(): void {
    this.onOpenTask(this.task);
  }

  @Builder
  CheckButton() {
    Stack() {
      Column()
        .width(Space.s6)
        .height(Space.s6)
        .borderRadius(Radius.control)
        .border({
          width: Size.statsHeatOutline,
          color: this.busy ? $r('app.color.brand') : $r('app.color.line_strong')
        })
        .backgroundColor(this.busy ? $r('app.color.brand_bg') : $r('app.color.bg_card'))
      if (this.busy) {
        LoadingProgress()
          .width(Space.s5)
          .height(Space.s5)
          .color($r('app.color.brand'))
      } else {
        Column() {
          Icon('check', Space.s4, $r('app.color.brand'))
        }
        .opacity(0.32)
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .alignContent(Alignment.Center)
    .borderRadius(Radius.full)
    .focusable(true)
    .enabled(!this.checkDisabled())
    .opacity(this.checkDisabled() ? Interaction.disabledOpacity : 1)
    .accessibilityRole(AccessibilityRoleType.CHECKBOX)
    .accessibilityText(this.checkLabel())
    .id('todo-check-' + this.task.id)
    .onClick((): void => { this.handleCheck(); })
  }

  @Builder
  OpenButton() {
    Column({ space: Space.s2 }) {
      // 任务文字保留原文：不 maxLines(1)、不 Ellipsis，允许换行。
      Text(this.task.text)
        .fontSize(FontSize.body1)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .lineHeight(FontSize.body1 * LINE_HEIGHT_BODY)
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        Text('第 ' + this.task.line.toString() + ' 行')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })

        if (this.task.dueDate.length > 0) {
          Text(todoDueLabel(this.task.dueDate, this.today))
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor(this.dueFg())
            .backgroundColor(this.dueBg())
            .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
            .borderRadius(Radius.full)
            .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })
        }

        ForEach(this.task.assignees, (name: string) => {
          Text('@' + name)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.bg_secondary'))
            .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
            .borderRadius(Radius.full)
            .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })
        }, (name: string, index: number): string => 'todo-assignee-' + index.toString() + '-' + name)

        if (this.busy) {
          Text('写入中…')
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.brand'))
            .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })
        }

        if (this.showOrigin) {
          Text('来自 ' + this.task.title)
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.text_secondary'))
            .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })
          Text(this.task.path)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .margin({ right: Space.s2, top: Space.s1, bottom: Space.s1 })
        }
      }
      .width('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding({
      left: Space.s1,
      right: this.compact ? Space.s1 : Space.s3,
      top: Space.s2,
      bottom: Space.s2
    })
    .borderRadius(Radius.control)
    .focusable(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.openLabel())
    .id('todo-open-' + this.task.id)
    .onClick((): void => { this.handleOpen(); })
  }

  build() {
    Row({ space: Space.s1 }) {
      this.CheckButton()
      this.OpenButton()
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({
      left: this.compact ? Space.s1 : Space.s2,
      right: this.compact ? Space.s2 : Space.s4,
      top: this.compact ? Space.s1 : Space.s2,
      bottom: this.compact ? Space.s1 : Space.s2
    })
    .backgroundColor(this.busy ? $r('app.color.brand_bg') : Color.Transparent)
    .border({ width: { top: this.first ? 0 : 1 }, color: $r('app.color.line') })
    .id('todo-row-' + this.task.id)
  }
}

@Component
export struct TodoPage {
  @Prop vaultName: string = '';
  @Prop tasks: TodoTask[] = [];
  /** 扫描到库里是否有笔记：区分空库与有笔记但无任务。 */
  @Prop hasNotes: boolean = false;
  /** 首次读取 / 扫描中（无旧列表时骨架占位，不显示假 0）。 */
  @Prop loading: boolean = false;
  /** 有旧列表时的刷新中：保留旧清单可读 + 顶部提示。 */
  @Prop refreshing: boolean = false;
  /** 读取失败的笔记篇数（部分失败）。 */
  @Prop failedCount: number = 0;
  /** 整体读取失败（不显示假清单）。 */
  @Prop scanFailed: boolean = false;
  /** 正在写回的任务 id：整页禁用勾选，该行显示写入中。 */
  @Prop busyTaskId: string = '';
  /** 写回失败 / 冲突提示（上层拼好的完整句子，页面原样展示，含「这一条没有改成已完成」）。 */
  @Prop errorMessage: string = '';
  /** 成功提示（上层拼好的完整句子，含「只改了这一行」）。 */
  @Prop noticeMessage: string = '';
  /** 如「更新于 16:05」；空串不显示。 */
  @Prop updatedLabel: string = '';
  /** 上层注入的本地 YYYY-MM-DD（便于测试 / 跨日）。 */
  @Prop today: string = '';
  /** 单屏形态。 */
  @Prop singleScreen: boolean = false;
  /** 窗口宽（vp）：>=840 宽屏两栏；600–840 单列；<600 手机。 */
  @Prop windowWidthVp: number = 0;

  onBack: () => void = () => {};
  onRefresh: () => void = () => {};
  onRetryFailed: () => void = () => {};
  onToggle: (task: TodoTask) => void = (_task: TodoTask): void => {};
  onOpenTask: (task: TodoTask) => void = (_task: TodoTask): void => {};

  /** 顶部状态栏避让高度（px，EntryAbility 动态发布；三形态高度不硬编码）。 */
  @StorageProp('statusBarHeightPx') statusBarHeightPx: number = 0;
  /** 底部手势条避让高度（px）。 */
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;

  /** 排列 / 筛选只在本次打开页面生命周期内保留：不持久化，离开页面即重置。 */
  @State private sortMode: string = 'note';
  @State private assignee: string = 'all';
  private scroller: Scroller = new Scroller();

  /* ---- 安全区与断点 ---- */

  private statusBarClearanceVp(): number {
    return px2vp(Math.max(0, this.statusBarHeightPx));
  }

  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  /** 宽屏 / 三栏：>= 840vp 且非单屏；左概览栏 + 右清单两栏。 */
  private isWide(): boolean {
    return !this.singleScreen && this.windowWidthVp >= Breakpoint.LG_THRESHOLD_VP;
  }

  /** 手机：显式单屏，或窗口 < 600vp。 */
  private isPhone(): boolean {
    return this.singleScreen || this.windowWidthVp < Breakpoint.MD_THRESHOLD_VP;
  }

  /** 双栏：600–840vp 且非单屏、非宽屏；单列，概览收成横向摘要卡。 */
  private isMedium(): boolean {
    return !this.isWide() && !this.isPhone();
  }

  private sidePadding(): number {
    if (this.isPhone()) {
      return Space.s4;
    }
    if (this.isMedium()) {
      return Space.s6;
    }
    return Space.s10;
  }

  private headerTopPadding(): number {
    return this.statusBarClearanceVp() + Space.s3;
  }

  /* ---- 数据：全部走 TodoTasks 纯函数；筛选值每次渲染经 normalize 回落「全部」 ---- */

  private effectiveAssignee(): string {
    return todoNormalizeAssignee(this.tasks, this.assignee);
  }

  private filteredTasks(): TodoTask[] {
    return todoFilterTasks(this.tasks, this.effectiveAssignee());
  }

  private dueTasks(): TodoTask[] {
    return todoSortByDue(this.filteredTasks());
  }

  private noteGroups(): TodoGroup[] {
    return todoGroupByNote(this.filteredTasks());
  }

  private allGroups(): TodoGroup[] {
    return todoGroupByNote(this.tasks);
  }

  private allTaskCount(): number {
    return this.tasks.length;
  }

  private allNoteCount(): number {
    return this.allGroups().length;
  }

  private options(): TodoAssigneeOption[] {
    return todoAssigneeOptions(this.tasks);
  }

  /* ---- 页面状态判定 ---- */

  private firstLoading(): boolean {
    return this.loading && this.tasks.length === 0;
  }

  private scanError(): boolean {
    return this.scanFailed && !this.loading;
  }

  /** 有旧清单可读的刷新态：refreshing，或 loading 同时带着旧列表。 */
  private refreshingView(): boolean {
    return this.refreshing || (this.loading && this.tasks.length > 0);
  }

  private refreshBusy(): boolean {
    return this.loading || this.refreshing;
  }

  /** 部分失败提示：非整体失败、非首次空载时才展示。 */
  private partialFailure(): boolean {
    return this.failedCount > 0 && !this.scanError() && !this.firstLoading();
  }

  /** 勾选是否整页禁用：写回中（防并发）、首次读取 / 刷新中 / 整体失败。 */
  private rowLocked(): boolean {
    return this.busyTaskId.length > 0 || this.loading || this.refreshing || this.scanFailed;
  }

  private totalText(): string {
    if (this.firstLoading()) {
      return '…';
    }
    if (this.scanError()) {
      return '—';
    }
    return this.allTaskCount().toString();
  }

  private totalSpeech(): string {
    if (this.firstLoading()) {
      return '正在读取未完成数量';
    }
    if (this.scanError()) {
      return '暂时无法读取未完成数量';
    }
    return this.allTaskCount().toString() + ' 项未完成';
  }

  private overviewNote(): string {
    if (this.firstLoading()) {
      return '正在读取这个知识库…';
    }
    if (this.scanError()) {
      return '清单暂时不可用';
    }
    if (this.allTaskCount() === 0) {
      return this.hasNotes ? '目前没有未完成事项' : '这个库还没有笔记';
    }
    return '分布在 ' + this.allNoteCount().toString() + ' 篇笔记里';
  }

  private readingState(): string {
    if (this.firstLoading()) {
      return '读取中';
    }
    if (this.scanError()) {
      return '不可用';
    }
    if (this.refreshingView()) {
      return '刷新中';
    }
    return '当前库';
  }

  private updatedText(): string {
    if (this.firstLoading()) {
      return '正在读取…';
    }
    if (this.scanError()) {
      return '读取失败';
    }
    if (this.refreshingView()) {
      return '正在刷新…';
    }
    return this.updatedLabel;
  }

  private refreshLabel(): string {
    return this.refreshBusy() ? '刷新中…' : '刷新';
  }

  private refreshA11y(): string {
    return this.refreshBusy() ? '正在刷新待办，刷新中…' : '刷新待办';
  }

  private modeLabel(): string {
    return this.sortMode === TODO_SORT_DUE ? '按截止日期浏览' : '按笔记浏览';
  }

  private listMeta(): string {
    if (this.firstLoading()) {
      return '正在读取…';
    }
    if (this.scanError()) {
      return '读取失败';
    }
    if (this.allTaskCount() === 0) {
      return '0 项';
    }
    const filteredCount: number = this.filteredTasks().length;
    if (filteredCount === 0) {
      return '当前筛选 0 项';
    }
    if (this.sortMode === TODO_SORT_DUE) {
      return filteredCount.toString() + ' 项 · 最近的在前';
    }
    return filteredCount.toString() + ' 项 · ' + this.noteGroups().length.toString() + ' 篇笔记';
  }

  /** 筛选后空态的标题：未标负责人 / 没有 @某人 的待办（与「库里没有待办」区分）。 */
  private emptyFilterTitle(): string {
    if (this.effectiveAssignee() === TODO_FILTER_NONE) {
      return '没有未标负责人的待办';
    }
    return '没有 @' + this.effectiveAssignee() + ' 的待办';
  }

  /** 概览日期：把注入的 YYYY-MM-DD 显示成「12月22日 · 周二」；非法则原样显示。 */
  private todayText(): string {
    if (this.today.length !== 10) {
      return this.today;
    }
    const year: number = Number(this.today.substring(0, 4));
    const month: number = Number(this.today.substring(5, 7));
    const day: number = Number(this.today.substring(8, 10));
    if (year > 0 && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      const weekNames: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
      const date: Date = new Date(year, month - 1, day);
      return month.toString() + '月' + day.toString() + '日 · ' + weekNames[date.getDay()];
    }
    return this.today;
  }

  /* ---- 交互（只改本页状态或上抛回调；不写文件、不持久化） ---- */

  private handleBack(): void {
    this.onBack();
  }

  private handleRefresh(): void {
    if (this.refreshBusy()) {
      return;
    }
    this.onRefresh();
  }

  private handleRetryFailed(): void {
    this.onRetryFailed();
  }

  private handleSort(mode: string): void {
    if (this.sortMode === mode) {
      return;
    }
    this.sortMode = mode;
  }

  private handleFilter(value: string): void {
    if (this.assignee === value) {
      return;
    }
    this.assignee = value;
  }

  private handleShowAll(): void {
    this.assignee = TODO_FILTER_ALL;
  }

  /* ---- 空态 / 错误态数据（kind: 'error' | 'partial' | 'empty' | 'done' | 'filter'） ---- */

  private stateTitle(kind: string): string {
    if (kind === 'error') {
      return '待办暂时没有读出来';
    }
    if (kind === 'partial') {
      return '已读的笔记里没有未完成事项';
    }
    if (kind === 'empty') {
      return '这个库还没有笔记';
    }
    if (kind === 'done') {
      return '暂时没有未完成的事';
    }
    return this.emptyFilterTitle();
  }

  private stateDesc(kind: string): string {
    if (kind === 'error') {
      return '当前库暂时无法读取，原笔记没有被改动。稍后可以重新读取。';
    }
    if (kind === 'partial') {
      return '还有 ' + this.failedCount.toString() + ' 篇笔记没有读到。重新读取后再看完整清单。';
    }
    if (kind === 'empty') {
      return '写下第一篇笔记后，散落其中的待办会出现在这里。';
    }
    if (kind === 'done') {
      return '笔记里的待办都完成了，或者还没有写下新的任务。新的待办写下后，会出现在这里。';
    }
    return '换一位负责人看看，或查看全部未完成事项。';
  }

  private stateIcon(kind: string): string {
    if (kind === 'error') {
      return 'close';
    }
    if (kind === 'partial') {
      return 'task';
    }
    if (kind === 'empty') {
      return 'note';
    }
    if (kind === 'done') {
      return 'check';
    }
    return 'search';
  }

  private stateIconFg(kind: string): Resource {
    if (kind === 'error') {
      return $r('app.color.danger');
    }
    if (kind === 'partial') {
      return $r('app.color.cb_warn');
    }
    if (kind === 'done') {
      return $r('app.color.success');
    }
    return $r('app.color.brand');
  }

  private stateIconBg(kind: string): Resource {
    if (kind === 'error') {
      return $r('app.color.danger_bg');
    }
    if (kind === 'partial') {
      return $r('app.color.cb_warn_bg');
    }
    if (kind === 'done') {
      return $r('app.color.success_bg');
    }
    return $r('app.color.brand_bg');
  }

  private stateActionLabel(kind: string): string {
    if (kind === 'error') {
      return '重新读取';
    }
    if (kind === 'partial') {
      return '重试读取';
    }
    if (kind === 'filter') {
      return '查看全部';
    }
    return '返回笔记';
  }

  private stateActionId(kind: string): string {
    if (kind === 'error') {
      return 'todo-retry-scan';
    }
    if (kind === 'partial') {
      return 'todo-retry-failed';
    }
    if (kind === 'filter') {
      return 'todo-show-all';
    }
    return 'todo-empty-back';
  }

  private stateActionPrimary(kind: string): boolean {
    return kind === 'error' || kind === 'partial' || kind === 'filter';
  }

  private handleStateAction(kind: string): void {
    if (kind === 'error') {
      this.handleRefresh();
      return;
    }
    if (kind === 'partial') {
      this.handleRetryFailed();
      return;
    }
    if (kind === 'filter') {
      this.handleShowAll();
      return;
    }
    this.handleBack();
  }

  /* ---- 页头 ---- */

  @Builder
  RefreshButton() {
    Row({ space: Space.s1 }) {
      if (this.refreshBusy()) {
        Icon('sync', Space.s4, $r('app.color.text_tertiary'))
      } else {
        Icon('sync', Space.s4, $r('app.color.text_primary'))
      }
      if (!this.isPhone() || this.refreshBusy()) {
        Text(this.refreshLabel())
          .fontSize(FontSize.body2)
          .fontWeight(Weight.medium)
          .fontColor(this.refreshBusy()
            ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
          .maxLines(1)
      }
    }
    .height(Size.touch)
    .constraintSize({ minWidth: Size.touch })
    .padding({
      left: this.isPhone() && !this.refreshBusy() ? 0 : Space.s4,
      right: this.isPhone() && !this.refreshBusy() ? 0 : Space.s4
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(Radius.full)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .opacity(this.refreshBusy() ? Interaction.disabledOpacity : 1)
    .enabled(!this.refreshBusy())
    .focusable(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.refreshA11y())
    .id('todo-refresh')
    .onClick((): void => { this.handleRefresh(); })
  }

  @Builder
  Header() {
    Row({ space: Space.s2 }) {
      Stack() {
        Icon('back', Space.s5, $r('app.color.text_primary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .alignContent(Alignment.Center)
      .borderRadius(Radius.full)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .focusable(true)
      .accessibilityRole(AccessibilityRoleType.BACK_BUTTON)
      .accessibilityText('返回笔记')
      .id('todo-back')
      .onClick((): void => { this.handleBack(); })

      Column({ space: Space.s1 }) {
        Row({ space: Space.s2 }) {
          Text(this.vaultName.length > 0 ? this.vaultName : '当前库')
            .fontSize(FontSize.caption)
            .fontWeight(Weight.semibold)
            .fontColor($r('app.color.brand'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '60%' })
          if (!this.isPhone()) {
            Column()
              .width(Space.s1)
              .height(Space.s1)
              .borderRadius(Radius.full)
              .backgroundColor($r('app.color.text_tertiary'))
            Text('知识库待办')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('全库待办')
          .fontSize(FontSize.s3)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)

        if (!this.isPhone()) {
          Text('当前库里散落在笔记中的未完成事项')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.isPhone() && this.updatedText().length > 0) {
        Text(this.updatedText())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }

      this.RefreshButton()
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: this.sidePadding(),
      right: this.sidePadding(),
      top: this.headerTopPadding(),
      bottom: Space.s3
    })
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }

  /* ---- 概览 ---- */

  @Builder
  OverviewEyebrow() {
    Row({ space: Space.s2 }) {
      Stack() {
        Icon('task', Space.s4, $r('app.color.brand'))
      }
      .width(Space.s6)
      .height(Space.s6)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.brand_bg'))
      .alignContent(Alignment.Center)
      .accessibilityLevel('no')

      Text('未完成')
        .fontSize(FontSize.caption)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_secondary'))
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  TotalRow() {
    Row({ space: Space.s2 }) {
      Text(this.totalText())
        .fontSize(TODO_TOTAL_FONT)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_primary'))
        .lineHeight(TODO_TOTAL_FONT * 1.05)
        .maxLines(1)
        .accessibilityText(this.totalSpeech())
      Text('项')
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_secondary'))
        .accessibilityLevel('no')
    }
    .alignItems(VerticalAlign.Bottom)
  }

  @Builder
  TodayRow() {
    Row({ space: Space.s2 }) {
      Text(this.todayText())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
      Text(this.readingState())
        .fontSize(FontSize.caption)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_secondary'))
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_navigation'))
    }
    .alignItems(VerticalAlign.Center)
  }

  /** 概览内容（不含外卡片）：总数 + 分布 / 日期 / 库状态。 */
  @Builder
  OverviewContent() {
    Column({ space: Space.s2 }) {
      this.OverviewEyebrow()
      this.TotalRow()
      Text(this.overviewNote())
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .lineHeight(FontSize.body2 * 1.5)
        .width('100%')
      Row() {
        this.TodayRow()
      }
      .width('100%')
      .padding({ top: Space.s3 })
      .margin({ top: Space.s2 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 宽屏左概览栏：概览 + 排列 / 负责人 + 写回边界说明，一张卡。 */
  @Builder
  RailCard() {
    Column({ space: Space.s5 }) {
      this.OverviewContent()
      if (!this.scanError()) {
        this.ControlsWide()
      }
      this.FootNote()
    }
    .width(Size.sidebarW)
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s5)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({
      radius: Shadow.floatBlur,
      color: $r('app.color.float_shadow'),
      offsetX: 0,
      offsetY: Space.s2
    })
  }

  /** 双栏摘要卡：总数在左、日期在右。 */
  @Builder
  SummaryCard() {
    Row({ space: Space.s4 }) {
      Column({ space: Space.s2 }) {
        this.OverviewEyebrow()
        this.TotalRow()
        Text(this.overviewNote())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .lineHeight(FontSize.caption * 1.5)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: Space.s2 }) {
        Text(this.todayText())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
        Text(this.readingState())
          .fontSize(FontSize.caption)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.bg_navigation'))
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(Space.s5)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /* ---- 排列与负责人 ---- */

  @Builder
  SortButton(mode: string, label: string) {
    Text(label)
      .fontSize(FontSize.body2)
      .fontWeight(this.sortMode === mode ? Weight.semibold : FontWeight.Normal)
      .fontColor(this.sortMode === mode
        ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .textAlign(TextAlign.Center)
      .height(Size.touch)
      .layoutWeight(1)
      .borderRadius(Radius.chip)
      .backgroundColor(this.sortMode === mode ? $r('app.color.bg_card') : Color.Transparent)
      .focusable(true)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .id(mode === TODO_SORT_DUE ? 'todo-sort-due' : 'todo-sort-note')
      .accessibilityText(label + '排列' + (this.sortMode === mode ? '，已选中' : ''))
      .onClick((): void => { this.handleSort(mode); })
  }

  @Builder
  SortControl() {
    Column({ space: Space.s2 }) {
      Text('排列')
        .fontSize(FontSize.caption)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_secondary'))
      Row({ space: Space.s1 }) {
        this.SortButton(TODO_SORT_NOTE, '按笔记')
        this.SortButton(TODO_SORT_DUE, '按截止日期')
      }
      .width('100%')
      .padding(Space.s1)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_navigation'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FilterChip(option: TodoAssigneeOption) {
    Row({ space: Space.s1 }) {
      Text(option.label)
        .fontSize(FontSize.caption)
        .fontWeight(option.value === this.effectiveAssignee()
          ? Weight.semibold : FontWeight.Normal)
        .fontColor(option.value === this.effectiveAssignee()
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .maxLines(1)
      Text(option.count.toString())
        .fontSize(FontSize.caption)
        .fontColor(option.value === this.effectiveAssignee()
          ? $r('app.color.brand') : $r('app.color.text_secondary'))
        .maxLines(1)
    }
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.full)
    .border({
      width: 1,
      color: option.value === this.effectiveAssignee()
        ? $r('app.color.brand') : $r('app.color.line')
    })
    .backgroundColor(option.value === this.effectiveAssignee()
      ? $r('app.color.brand_bg') : $r('app.color.bg_card'))
    .alignItems(VerticalAlign.Center)
    .focusable(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .id('todo-filter-' + option.value)
    .accessibilityText(option.label + '，' + option.count.toString() + ' 项'
      + (option.value === this.effectiveAssignee() ? '，已选中' : ''))
    .onClick((): void => { this.handleFilter(option.value); })
  }

  /** 宽屏左栏：负责人芯片自动换行（栏宽有限）。 */
  @Builder
  FilterWrap() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      ForEach(this.options(), (option: TodoAssigneeOption) => {
        Column() {
          this.FilterChip(option)
        }
        .margin({ right: Space.s2, bottom: Space.s2 })
      }, (option: TodoAssigneeOption): string => 'todo-option-' + option.value)
    }
    .width('100%')
  }

  @Builder
  ControlsWide() {
    Column({ space: Space.s4 }) {
      this.SortControl()
      Column({ space: Space.s2 }) {
        Text('负责人')
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_secondary'))
        this.FilterWrap()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: Space.s3 })
    .border({ width: { top: 1 }, color: $r('app.color.line') })
  }

  /** 双栏：排列与负责人横排；负责人芯片可换行。 */
  @Builder
  ControlsMedium() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Start }) {
      Column() {
        this.SortControl()
      }
      .width(Size.sidebarW + Space.s2)
      .margin({ right: Space.s4, bottom: Space.s3 })

      Column({ space: Space.s2 }) {
        Text('负责人')
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_secondary'))
        this.FilterWrap()
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: Size.sidebarW })
      .alignItems(HorizontalAlign.Start)
      .margin({ bottom: Space.s3 })
    }
    .width('100%')
  }

  /** 手机：负责人芯片横向滚动。 */
  @Builder
  ControlsPhone() {
    Column({ space: Space.s3 }) {
      this.SortControl()
      Column({ space: Space.s2 }) {
        Text('负责人')
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_secondary'))
        Scroll() {
          Row({ space: Space.s2 }) {
            ForEach(this.options(), (option: TodoAssigneeOption) => {
              this.FilterChip(option)
            }, (option: TodoAssigneeOption): string => 'todo-option-' + option.value)
          }
          .padding({ right: Space.s4 })
        }
        .width('100%')
        .height(Size.touch)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FootNote() {
    Row({ space: Space.s2 }) {
      Column() {
        Icon('check', Space.s4, $r('app.color.success'))
      }
      .margin({ top: Space.s1 })
      .accessibilityLevel('no')
      Text('只改勾选的那一行，其余原文不动。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .lineHeight(FontSize.caption * 1.6)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: Space.s3 })
    .border({ width: { top: 1 }, color: $r('app.color.line') })
  }

  @Builder
  PhoneControlsCard() {
    Column() {
      this.ControlsPhone()
      this.FootNote()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  MediumControlsCard() {
    Column() {
      this.ControlsMedium()
      this.FootNote()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: Space.s5, right: Space.s5, top: Space.s4, bottom: Space.s3 })
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /* ---- 清单头与横幅 ---- */

  @Builder
  ListHead() {
    Row({ space: Space.s3 }) {
      Column({ space: Space.s1 }) {
        Text(this.modeLabel())
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.brand'))
        Text('未完成事项')
          .fontSize(FontSize.s3)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.listMeta())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }

  @Builder
  Banners() {
    if (this.refreshingView() || this.partialFailure()
      || this.errorMessage.length > 0 || this.noticeMessage.length > 0) {
      Column({ space: Space.s3 }) {
        if (this.refreshingView()) {
          TodoBanner({
            kind: 'info',
            title: '正在刷新，先为你保留刚才的清单',
            message: '已显示的内容仍可查看，完成后会在这里告诉你结果。',
            bannerId: 'todo-banner-refresh'
          })
        }
        if (this.partialFailure()) {
          TodoBanner({
            kind: 'warning',
            title: '还有 ' + this.failedCount.toString() + ' 篇笔记没有读到',
            message: '已先列出其余笔记里的 ' + this.allTaskCount().toString()
              + ' 项待办；这不代表全部。',
            actionLabel: '重试读取',
            actionId: 'todo-banner-retry',
            bannerId: 'todo-banner-partial',
            onAction: (): void => { this.handleRetryFailed(); }
          })
        }
        if (this.errorMessage.length > 0) {
          // 上层拼好的完整句子，原样展示（含「这一条没有改成已完成：…」），这里不再拼前缀。
          TodoBanner({
            kind: 'error',
            message: this.errorMessage,
            bannerId: 'todo-banner-error'
          })
        }
        if (this.noticeMessage.length > 0) {
          TodoBanner({
            kind: 'success',
            message: this.noticeMessage,
            bannerId: 'todo-banner-notice'
          })
        }
      }
      .width('100%')
      .id('todo-banners')
    }
  }

  /* ---- 加载骨架 ---- */

  @Builder
  SkeletonCard() {
    Column({ space: Space.s3 }) {
      Row({ space: Space.s3 }) {
        Column()
          .width(Space.s8)
          .height(Space.s8)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.bg_navigation'))
        Column({ space: Space.s2 }) {
          Column()
            .width('46%')
            .height(Space.s4)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
          Column()
            .width('70%')
            .height(Space.s3)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.s3 }) {
        Column()
          .width(Space.s6)
          .height(Space.s6)
          .borderRadius(Radius.chip)
          .backgroundColor($r('app.color.bg_navigation'))
        Column({ space: Space.s2 }) {
          Column()
            .width('92%')
            .height(Space.s4)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
          Column()
            .width('58%')
            .height(Space.s3)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row({ space: Space.s3 }) {
        Column()
          .width(Space.s6)
          .height(Space.s6)
          .borderRadius(Radius.chip)
          .backgroundColor($r('app.color.bg_navigation'))
        Column({ space: Space.s2 }) {
          Column()
            .width('76%')
            .height(Space.s4)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
          Column()
            .width('40%')
            .height(Space.s3)
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.bg_navigation'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding(Space.s5)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .accessibilityLevel('no')
  }

  @Builder
  LoadingState() {
    Column({ space: Space.s3 }) {
      Row({ space: Space.s2 }) {
        LoadingProgress()
          .width(Space.s5)
          .height(Space.s5)
          .color($r('app.color.brand'))
        Text('正在读取当前库的笔记…')
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      this.SkeletonCard()
      this.SkeletonCard()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /* ---- 空态 / 错误 / 筛选为空 ---- */

  @Builder
  ActionButton(kind: string) {
    Row() {
      Text(this.stateActionLabel(kind))
        .fontSize(FontSize.body2)
        .fontWeight(Weight.semibold)
        .fontColor(this.stateActionPrimary(kind)
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .maxLines(1)
    }
    .height(Size.touch)
    .padding({ left: Space.s5, right: Space.s5 })
    .borderRadius(Radius.full)
    .border({
      width: 1,
      color: this.stateActionPrimary(kind) ? $r('app.color.brand') : $r('app.color.line')
    })
    .backgroundColor(this.stateActionPrimary(kind)
      ? $r('app.color.brand_bg') : $r('app.color.bg_card'))
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .focusable(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.stateActionLabel(kind))
    .id(this.stateActionId(kind))
    .onClick((): void => { this.handleStateAction(kind); })
  }

  @Builder
  StateCard(kind: string) {
    Column({ space: Space.s2 }) {
      Stack() {
        // kind 由上层分支传入但也可能在同节点复用：Icon 实参禁止 this.（全局 @Builder 按值固化）。
        if (kind === 'error') {
          Icon('close', Space.s8, $r('app.color.danger'))
        } else if (kind === 'partial') {
          Icon('task', Space.s8, $r('app.color.cb_warn'))
        } else if (kind === 'done') {
          Icon('check', Space.s8, $r('app.color.success'))
        } else if (kind === 'empty') {
          Icon('note', Space.s8, $r('app.color.brand'))
        } else {
          Icon('search', Space.s8, $r('app.color.brand'))
        }
      }
      .width(Space.s16)
      .height(Space.s16)
      .borderRadius(Radius.full)
      .backgroundColor(this.stateIconBg(kind))
      .alignContent(Alignment.Center)
      .margin({ bottom: Space.s3 })
      .accessibilityLevel('no')

      Text(this.stateTitle(kind))
        .fontSize(FontSize.s3)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)
        .width('100%')

      Text(this.stateDesc(kind))
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
        .lineHeight(FontSize.body2 * 1.7)
        .width('100%')
        .constraintSize({ maxWidth: Space.s16 * 6.5 })

      Column() {
        this.ActionButton(kind)
      }
      .margin({ top: Space.s3 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: Space.s6, right: Space.s6, top: Space.s12, bottom: Space.s12 })
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /* ---- 清单主体 ---- */

  @Builder
  ListArea() {
    if (this.firstLoading()) {
      this.LoadingState()
    } else if (this.scanError()) {
      this.StateCard('error')
    } else if (this.allTaskCount() === 0) {
      if (this.failedCount > 0) {
        // 部分失败且已读笔记里没有任务：仍保留部分失败口径，不误报成「库里没有待办」。
        this.StateCard('partial')
      } else if (!this.hasNotes) {
        this.StateCard('empty')
      } else {
        this.StateCard('done')
      }
    } else if (this.filteredTasks().length === 0) {
      this.StateCard('filter')
    } else if (this.sortMode === TODO_SORT_DUE) {
      this.DueList()
    } else {
      this.GroupList()
    }
  }

  @Builder
  DueList() {
    Column() {
      ForEach(this.dueTasks(), (task: TodoTask, index: number) => {
        TodoTaskRow({
          task: task,
          today: this.today,
          busy: this.busyTaskId === task.id,
          locked: this.rowLocked(),
          first: index === 0,
          compact: this.isPhone(),
          showOrigin: true,
          onToggle: (t: TodoTask): void => { this.onToggle(t); },
          onOpenTask: (t: TodoTask): void => { this.onOpenTask(t); }
        })
      }, (task: TodoTask): string => 'todo-due-' + task.id + '|' + task.text)
    }
    .width('100%')
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .clip(true)
    .id('todo-due-list')
  }

  @Builder
  GroupCard(group: TodoGroup) {
    Column() {
      Row({ space: Space.s3 }) {
        Stack() {
          Icon('note', Space.s4, $r('app.color.brand'))
        }
        .width(Space.s8)
        .height(Space.s8)
        .borderRadius(Radius.control)
        .backgroundColor($r('app.color.brand_bg'))
        .alignContent(Alignment.Center)
        .accessibilityLevel('no')

        Column({ space: Space.s1 }) {
          Text(group.title)
            .fontSize(FontSize.body1)
            .fontWeight(Weight.semibold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text(group.path)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(group.tasks.length.toString() + ' 项')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
          .borderRadius(Radius.full)
          .border({ width: 1, color: $r('app.color.line') })
          .backgroundColor($r('app.color.bg_card'))
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({
        left: this.isPhone() ? Space.s3 : Space.s4,
        right: this.isPhone() ? Space.s3 : Space.s4,
        top: Space.s3,
        bottom: Space.s3
      })
      .backgroundColor($r('app.color.bg_secondary'))
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      .accessibilityText(group.title + '，' + group.path + '，'
        + group.tasks.length.toString() + ' 项')

      ForEach(group.tasks, (task: TodoTask, index: number) => {
        TodoTaskRow({
          task: task,
          today: this.today,
          busy: this.busyTaskId === task.id,
          locked: this.rowLocked(),
          first: index === 0,
          compact: this.isPhone(),
          showOrigin: false,
          onToggle: (t: TodoTask): void => { this.onToggle(t); },
          onOpenTask: (t: TodoTask): void => { this.onOpenTask(t); }
        })
      }, (task: TodoTask): string => 'todo-note-' + task.id + '|' + task.text)
    }
    .width('100%')
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .clip(true)
    .id('todo-group-' + group.path)
  }

  @Builder
  GroupList() {
    Column({ space: Space.s4 }) {
      ForEach(this.noteGroups(), (group: TodoGroup) => {
        this.GroupCard(group)
      }, (group: TodoGroup): string => 'todo-group-'
        + group.path + '|' + group.title + '|' + group.tasks.length.toString())
    }
    .width('100%')
    .id('todo-note-list')
  }

  /* ---- 三种宽度 ---- */

  @Builder
  WideBody() {
    Row({ space: Space.s6 }) {
      this.RailCard()
      Column({ space: Space.s4 }) {
        this.ListHead()
        this.Banners()
        this.ListArea()
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  MediumBody() {
    Column({ space: Space.s4 }) {
      this.SummaryCard()
      if (!this.scanError()) {
        this.MediumControlsCard()
      }
      this.ListHead()
      this.Banners()
      this.ListArea()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  PhoneBody() {
    Column({ space: Space.s4 }) {
      Column() {
        this.OverviewContent()
      }
      .width('100%')
      .padding(Space.s4)
      .borderRadius(Radius.menu)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))

      if (!this.scanError()) {
        this.PhoneControlsCard()
      }
      this.ListHead()
      this.Banners()
      this.ListArea()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      this.Header()
      Scroll(this.scroller) {
        Column() {
          Column() {
            if (this.isWide()) {
              this.WideBody()
            } else if (this.isPhone()) {
              this.PhoneBody()
            } else {
              this.MediumBody()
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: Size.statsPageMaxW })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({
          left: this.sidePadding(),
          right: this.sidePadding(),
          top: this.isPhone() ? Space.s4 : Space.s6,
          bottom: Space.s8 + this.navClearanceVp()
        })
        .linearGradient({
          angle: 135,
          colors: [[$r('app.color.brand_bg'), 0], [$r('app.color.bg_page'), 0.46]]
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
      .backgroundColor($r('app.color.bg_page'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_page'))
    .id('todo-page')
    // 页面绕过 Appbar：底色铺进状态栏 / 手势条，顶部由 Header padding 避让、底部由内容 padding 避让。
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
