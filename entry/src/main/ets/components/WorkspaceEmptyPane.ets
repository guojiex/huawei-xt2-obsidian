/**
 * 工作区未打开笔记空栏（v2.99 从 Index 的三段 EmptyPane @Builder 下沉）。
 * 数量、路径、标题尺寸与焦点仍由 Index 持有；本组件只收 @Prop 并上抛意图。
 */
import { FontSize, Radius, Size, Space, Weight } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { noteDisplayNameOfPath } from '../common/NoteDisplayName';
import { noteFolderForPath } from '../common/NotePath';
import { paneEmptyPunctHang } from '../common/WorkspaceUi';

@Component
export struct WorkspaceEmptyPane {
  @Prop pane: string = 'left';
  @Prop noteCount: number = 0;
  @Prop singleScreen: boolean = false;
  @Prop titleSize: number = 0;
  @Prop topInset: number = 0;
  @Prop active: boolean = false;
  @Prop lastClosedPath: string = '';
  @Prop recentPaths: string[] = [];
  @Prop otherPanePath: string = '';
  onActivate: () => void = (): void => {};
  onNewNote: () => void = (): void => {};
  onOpenPath: (path: string) => void = (path: string): void => {};
  onFocusRequest: (focusId: string) => void = (focusId: string): void => {};

  @Builder
  EmptyPaneAction(focusId: string) {
    Row({ space: Space.s2 }) {
      Icon('plus', Space.s4, $r('app.color.on_brand'))
      Text('新建笔记')
        .fontSize(FontSize.body2)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.on_brand'))
    }
    .height(Size.touch)
    .padding({ left: Space.s6, right: Space.s6 })
    .borderRadius(Radius.full)
    .backgroundColor($r('app.color.brand'))
    .focusable(true)
    .id(focusId)
    .onAppear((): void => {
      if (focusId.length > 0) {
        this.onFocusRequest(focusId);
      }
    })
    .onClick((): void => {
      this.onNewNote();
    })
    .accessibilityText('新建笔记')
  }

  /** v2.80 80.4：空库空态的三条上手任务（纯文字说明，不创建笔记，不触发首装预置内容）。 */
  @Builder
  EmptyTaskRow(title: string, detail: string) {
    Column({ space: Space.s1 }) {
      Text(title)
        .fontSize(FontSize.body2)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(detail)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
    .width('100%')
    .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
    .borderRadius(Radius.control)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_navigation'))
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  EmptyPaneTasks() {
    Column({ space: Space.s2 }) {
      this.EmptyTaskRow('记下第一条',
        '点「新建笔记」开始写；不想打字，点输入法键盘上的麦克风用说的。')
      this.EmptyTaskRow('带进已有笔记',
        '库名下拉 →「管理库…」→「＋ 导入库…」：手机文件夹 / ZIP / Git 仓库。')
      this.EmptyTaskRow('展开看看', '展开后左右两栏对照两篇笔记。')
    }
    .width('100%')
    .padding({ top: Space.s2 })
    .accessibilityGroup(true)
    .accessibilityText('三步上手：记下第一条，带进已有笔记，展开看看')
  }

  @Builder
  EmptyPaneRecentNote(path: string) {
    Row({ space: Space.s3 }) {
      Icon('note', Space.s5, $r('app.color.text_tertiary'))
      Column({ space: Space.s1 }) {
        Text(noteDisplayNameOfPath(path))
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(noteFolderForPath(path) +
          (path === this.otherPanePath ? ' · 另一栏已打开' : ''))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(Size.paneEmptyRecentRowH)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .focusable(true)
    .onClick((): void => { this.onOpenPath(path); })
    .accessibilityText(noteDisplayNameOfPath(path) + '，' + noteFolderForPath(path) +
      (path === this.otherPanePath ? '，另一栏已打开' : ''))
  }

  build() {
    Scroll() {
      Column() {
        Column({ space: Space.s3 }) {
          Text('曜石笔记')
            .fontSize(FontSize.caption)
            .letterSpacing(Size.paneEmptyBrandTracking)
            .offset({ x: Size.paneEmptyBrandTracking / 2 })
            .fontColor($r('app.color.text_tertiary'))
          Text() {
            Span(this.noteCount === 0 ? '空白，是最好的开始' : '把空间，留给思考')
            Span('。').letterSpacing(paneEmptyPunctHang(this.titleSize))
          }
            .fontSize(this.titleSize)
            .fontWeight(Size.paneEmptyTitleWeight)
            .fontColor($r('app.color.text_primary'))
            .textAlign(TextAlign.Center)
            .width('100%')
          if (this.noteCount === 0) {
            Text() {
              Span('这个库还没有笔记。新建第一篇，开始写作')
              Span('。').letterSpacing(paneEmptyPunctHang(FontSize.body2))
            }
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center)
            this.EmptyPaneTasks()
          } else {
            Text() {
              Span(this.singleScreen
                ? '从文件列表选一篇笔记，或新建一篇' : '从文件列表选一篇，或拖到这一栏打开')
              Span('。').letterSpacing(paneEmptyPunctHang(FontSize.body2))
            }
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center)
          }
          if (this.noteCount === 0) {
            this.EmptyPaneAction('pane-empty-new-' + this.pane)
          } else {
            this.EmptyPaneAction('pane-empty-new-' + this.pane)
            if (this.lastClosedPath.length > 0) {
              Row({ space: Space.s2 }) {
                Icon('restore', Space.s4, $r('app.color.text_tertiary'))
                Text('重新打开「' + noteDisplayNameOfPath(this.lastClosedPath) + '」')
                  .fontSize(FontSize.body2)
                  .fontColor($r('app.color.text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .height(Size.touch)
              .padding({ left: Space.s4, right: Space.s4 })
              .focusable(true)
              .id('pane-empty-reopen-' + this.pane)
              .onAppear((): void => {
                this.onFocusRequest('pane-empty-reopen-' + this.pane);
              })
              .onClick((): void => { this.onOpenPath(this.lastClosedPath); })
              .accessibilityText('重新打开「' + noteDisplayNameOfPath(this.lastClosedPath) + '」')
            }
          }
          if (this.noteCount > 0 && this.recentPaths.length > 0) {
            Column({ space: Space.s1 }) {
              Text('最近打开')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
                .padding({ left: Space.s3, bottom: Space.s1 })
              ForEach(this.recentPaths, (path: string): void => {
                this.EmptyPaneRecentNote(path)
              }, (path: string): string => path)
            }
            .width('100%')
            .margin({ top: Space.s3 })
            .accessibilityGroup(true)
            .accessibilityText('最近打开')
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: Size.paneEmptyMaxW })
        .alignItems(HorizontalAlign.Center)
        .accessibilityGroup(true)
        .accessibilityText((this.pane === 'right' ? '右栏' : '左栏') +
          (this.active ? '已选择' : '未选择') + '，未打开笔记')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: Space.s4,
        right: Space.s4,
        top: this.topInset,
        bottom: Space.s8
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .backgroundColor($r('app.color.bg_card'))
    .onClick((): void => { this.onActivate(); })
  }
}
