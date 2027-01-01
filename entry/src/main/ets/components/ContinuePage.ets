/**
 * ContinuePage.ets —— v2.76「继续写」轻量工作台全屏页（76.1–76.5）。
 *
 * 口径真源：docs/releases/v2.76/需求文档.md D1–D6；原型 ?ui=2&vault=reading&review=continue。
 * - 自绘页头（返回 / 库名 / 标题 / 刷新），绕过 Appbar；根容器扩展安全区并为状态栏 / 手势条避让；
 * - 纯渲染：数据、扫描、打开、移除、随机抽取与待办摘要都在 Index / Service；本文件不读文件、不写偏好；
 * - 最近编辑 / 收藏 / 稍后再看 / 回看旧笔记 / 待办摘要分区块呈现；失败区块显示错误与重试，不伪装成空态；
 * - 颜色 / 圆角 / 间距 / 字号只引用 token；无日志、无埋点、无笔记内容输出。
 */
import { ContinueNoteRow } from '../model/ContinueWorkspaceLogic';
import { Icon } from '../common/Icons';
import {
  FontSize,
  Interaction,
  Radius,
  Shadow,
  Size,
  Space,
  Weight
} from '../common/Tokens';
import { Breakpoint } from '../model/Breakpoint';

@Component
export struct ContinuePage {
  @Prop vaultName: string = '';
  @Prop recentRows: ContinueNoteRow[] = [];
  @Prop favoriteRows: ContinueNoteRow[] = [];
  @Prop laterRows: ContinueNoteRow[] = [];
  @Prop candidatesCount: number = 0;
  @Prop totalNotes: number = 0;
  @Prop loading: boolean = false;
  @Prop refreshing: boolean = false;
  @Prop failed: boolean = false;
  @Prop updatedLabel: string = '';
  @Prop todoAvailable: boolean = true;
  @Prop todoLoading: boolean = false;
  @Prop todoFailed: boolean = false;
  @Prop todoCount: number = -1;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;

  onBack: () => void = () => {};
  onRefresh: () => void = () => {};
  onOpenNote: (path: string) => void = (_path: string): void => {};
  onRemoveLater: (path: string) => void = (_path: string): void => {};
  onPickOlder: () => void = () => {};
  onRetryTodo: () => void = () => {};
  onOpenTodo: () => void = () => {};

  @StorageProp('statusBarHeightPx') statusBarHeightPx: number = 0;
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;
  private scroller: Scroller = new Scroller();

  private statusBarClearanceVp(): number {
    return px2vp(Math.max(0, this.statusBarHeightPx));
  }

  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  private isWide(): boolean {
    return !this.singleScreen && this.windowWidthVp >= Breakpoint.LG_THRESHOLD_VP;
  }

  private isPhone(): boolean {
    return this.singleScreen || this.windowWidthVp < Breakpoint.MD_THRESHOLD_VP;
  }

  private sidePadding(): number {
    if (this.isPhone()) {
      return Space.s4;
    }
    if (this.isWide()) {
      return Space.s10;
    }
    return Space.s6;
  }

  private headerTopPadding(): number {
    return this.statusBarClearanceVp() + Space.s3;
  }

  private recentEmptyText(): string {
    return this.totalNotes === 0 ? '当前库还没有笔记，可在文件树里新建第一篇。' : '当前库还没有最近编辑的笔记。';
  }

  private olderHintText(): string {
    if (this.failed) {
      return '读取失败，请先重试。';
    }
    if (this.candidatesCount > 0) {
      return '从不在以上三处的 ' + this.candidatesCount.toString() + ' 篇里随机挑一篇。';
    }
    return '其余笔记都在上面三处，暂无可回看的旧笔记。';
  }

  private olderDisabled(): boolean {
    return this.candidatesCount === 0 || this.loading || this.failed;
  }

  private todoSummaryText(): string {
    if (this.todoLoading) {
      return '正在读取待办摘要…';
    }
    if (this.todoFailed) {
      return '待办摘要读取失败';
    }
    if (this.todoCount >= 0) {
      return '未完成 ' + this.todoCount.toString() + ' 项';
    }
    return '当前库 · 查看全部待办';
  }

  private initialOf(row: ContinueNoteRow): string {
    const trimmed: string = row.title.trim();
    return trimmed.length > 0 ? trimmed.substring(0, 1).toUpperCase() : '·';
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
      .id('continue-back')
      .onClick((): void => { this.onBack(); })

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
            Text('当前库')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('继续写')
          .fontSize(FontSize.s3)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)

        if (!this.isPhone()) {
          Text('从最近编辑、收藏和稍后再看回到要写的笔记。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.isPhone() && this.updatedLabel.length > 0) {
        Text(this.updatedLabel)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }

      Stack() {
        Icon('sync', Space.s5, $r('app.color.text_primary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .alignContent(Alignment.Center)
      .borderRadius(Radius.full)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .opacity(this.loading || this.refreshing ? Interaction.disabledOpacity : 1)
      .enabled(!this.loading && !this.refreshing)
      .focusable(true)
      .accessibilityText('刷新继续写')
      .id('continue-refresh')
      .onClick((): void => { this.onRefresh(); })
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

  @Builder
  NoteRow(row: ContinueNoteRow, removable: boolean) {
    Row() {
      Row({ space: Space.s3 }) {
        Text(this.initialOf(row))
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.brand'))
          .textAlign(TextAlign.Center)
          .width(Space.s6)
          .height(Space.s6)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.brand_bg'))
        Column({ space: Space.s1 }) {
          Text(row.title)
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(row.folder)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        if (row.timeLabel.length > 0) {
          Text(row.timeLabel)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
        }
      }
      .layoutWeight(1)
      .height(Size.touch)
      .padding({ left: Space.s2, right: Space.s2 })
      .borderRadius(Radius.control)
      .alignItems(VerticalAlign.Center)
      .focusable(true)
      .id('continue-open-' + row.path)
      .accessibilityText('打开笔记：' + row.title + '，位于 ' + row.folder)
      .onClick((): void => { this.onOpenNote(row.path); })

      if (removable) {
        Row() {
          Text('移出')
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.text_secondary'))
        }
        .constraintSize({ minWidth: Size.touch, minHeight: Size.touch })
        .justifyContent(FlexAlign.Center)
        .padding({ left: Space.s3, right: Space.s3 })
        .borderRadius(Radius.full)
        .border({ width: 1, color: $r('app.color.line') })
        .backgroundColor($r('app.color.bg_card'))
        .focusable(true)
        .id('continue-remove-' + row.path)
        .accessibilityText('移出稍后再看：' + row.title)
        .onClick((): void => { this.onRemoveLater(row.path); })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ErrorLine(what: string) {
    Row({ space: Space.s2 }) {
      Text(what + '读取失败，请重试。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.danger'))
        .layoutWeight(1)
      Text('重试')
        .fontSize(FontSize.caption)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.brand'))
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.brand_bg'))
        .focusable(true)
        .accessibilityText('重试读取' + what)
        .onClick((): void => { this.onRefresh(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SectionHead(title: string, hint: string) {
    Row({ space: Space.s2 }) {
      Text(title)
        .fontSize(FontSize.body2)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_primary'))
      Text(hint)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ bottom: Space.s2 })
  }

  @Builder
  RecentCard() {
    Column() {
      this.SectionHead('最近编辑', '按文件修改时间，最多 5 篇')
      if (this.failed) {
        this.ErrorLine('最近编辑')
      }
      if (this.loading && this.recentRows.length === 0) {
        Text('正在读取当前库笔记…')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s3, bottom: Space.s3 })
      } else if (this.recentRows.length === 0 && !this.failed) {
        Text(this.recentEmptyText())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s2, bottom: Space.s2 })
      } else {
        Column({ space: Space.s1 }) {
          ForEach(this.recentRows, (row: ContinueNoteRow) => {
            this.NoteRow(row, false)
          }, (row: ContinueNoteRow): string => 'recent-' + row.path + '|' + row.timeLabel)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(Space.s4)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 4 })
    .id('continue-recent')
  }

  @Builder
  FavoriteCard() {
    Column() {
      this.SectionHead('收藏', '与侧栏收藏一致，只读')
      if (this.failed) {
        this.ErrorLine('收藏')
      }
      if (this.loading && this.favoriteRows.length === 0) {
        Text('正在读取当前库笔记…')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s3, bottom: Space.s3 })
      } else if (this.favoriteRows.length === 0 && !this.failed) {
        Text('还没有收藏的笔记，可在文件树里收藏。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s2, bottom: Space.s2 })
      } else {
        Column({ space: Space.s1 }) {
          ForEach(this.favoriteRows, (row: ContinueNoteRow) => {
            this.NoteRow(row, false)
          }, (row: ContinueNoteRow): string => 'fav-' + row.path)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(Space.s4)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 4 })
    .id('continue-favorites')
  }

  @Builder
  LaterCard() {
    Column() {
      this.SectionHead('稍后再看', '手动加入，最近在前')
      if (this.failed) {
        this.ErrorLine('稍后再看')
      }
      if (this.loading && this.laterRows.length === 0) {
        Text('正在读取当前库笔记…')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s3, bottom: Space.s3 })
      } else if (this.laterRows.length === 0 && !this.failed) {
        Text('还没有稍后再看的笔记。在笔记「更多」菜单里选「稍后再看」。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s2, bottom: Space.s2 })
      } else {
        Column({ space: Space.s1 }) {
          ForEach(this.laterRows, (row: ContinueNoteRow) => {
            this.NoteRow(row, true)
          }, (row: ContinueNoteRow): string => 'later-' + row.path)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(Space.s4)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 4 })
    .id('continue-later')
  }

  @Builder
  OlderCard() {
    Row({ space: Space.s4 }) {
      Column({ space: Space.s1 }) {
        Text('回看一篇旧笔记')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Text(this.olderHintText())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.isPhone()) {
        Row() {
          Text('回看旧笔记')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.semibold)
            .fontColor(this.olderDisabled() ? $r('app.color.text_secondary') : $r('app.color.on_brand'))
        }
        .width('100%')
        .height(Size.touch)
        .justifyContent(FlexAlign.Center)
        .borderRadius(Radius.full)
        .backgroundColor(this.olderDisabled() ? $r('app.color.bg_secondary') : $r('app.color.brand'))
        .focusable(true)
        .enabled(!this.olderDisabled())
        .accessibilityText('回看旧笔记')
        .id('continue-older-button-phone')
        .onClick((): void => { this.onPickOlder(); })
      } else {
        Row() {
          Text('回看旧笔记')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.semibold)
            .fontColor(this.olderDisabled() ? $r('app.color.text_secondary') : $r('app.color.on_brand'))
        }
        .height(Size.touch)
        .padding({ left: Space.s4, right: Space.s4 })
        .justifyContent(FlexAlign.Center)
        .borderRadius(Radius.full)
        .backgroundColor(this.olderDisabled() ? $r('app.color.bg_secondary') : $r('app.color.brand'))
        .focusable(true)
        .enabled(!this.olderDisabled())
        .accessibilityText('回看旧笔记')
        .id('continue-older-button')
        .onClick((): void => { this.onPickOlder(); })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(Space.s4)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 4 })
    .id('continue-older')
  }

  @Builder
  TodoCard() {
    Column() {
      this.SectionHead('待办', '只读摘要')
      if (this.todoFailed) {
        Row({ space: Space.s2 }) {
          Text('待办摘要读取失败')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.danger'))
            .layoutWeight(1)
          Text('重试')
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.brand'))
            .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
            .borderRadius(Radius.full)
            .backgroundColor($r('app.color.brand_bg'))
            .focusable(true)
            .accessibilityText('重试读取待办摘要')
            .id('continue-todo-retry')
            .onClick((): void => { this.onRetryTodo(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: Space.s3 }) {
          Stack() {
            Icon('task', Space.s5, $r('app.color.brand'))
          }
          .width(Space.s8)
          .height(Space.s8)
          .alignContent(Alignment.Center)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.brand_bg'))
          Column({ space: Space.s1 }) {
            Text(this.todoSummaryText())
              .fontSize(FontSize.body2)
              .fontWeight(Weight.semibold)
              .fontColor($r('app.color.text_primary'))
            Text('当前库 · 查看全部待办')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Icon('chevronRight', Space.s4, $r('app.color.brand'))
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s2, right: Space.s2 })
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.control)
        .focusable(true)
        .enabled(!this.todoLoading)
        .accessibilityText('待办' + (this.todoCount >= 0 ? '，' + this.todoCount.toString() + ' 项未完成' : ''))
        .id('continue-todo-link')
        .onClick((): void => { this.onOpenTodo(); })
      }
    }
    .width('100%')
    .padding(Space.s4)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(Radius.menu)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 4 })
    .id('continue-todo')
  }

  @Builder
  WideBody() {
    Row({ space: Space.s5 }) {
      Column({ space: Space.s5 }) {
        this.RecentCard()
        this.FavoriteCard()
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: Space.s5 }) {
        this.LaterCard()
        this.OlderCard()
        if (this.todoAvailable) {
          this.TodoCard()
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  StackBody() {
    Column({ space: Space.s4 }) {
      this.RecentCard()
      this.FavoriteCard()
      this.LaterCard()
      this.OlderCard()
      if (this.todoAvailable) {
        this.TodoCard()
      }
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
            } else {
              this.StackBody()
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
    .id('continue-page')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
