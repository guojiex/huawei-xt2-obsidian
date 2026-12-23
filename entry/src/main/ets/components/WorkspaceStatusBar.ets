/**
 * 工作区底部状态栏（v2.96 从 Index @Builder 下沉）。
 * 状态、格式检查结果与导航条避让量仍由 Index 持有；本组件只收 @Prop、上抛回调。
 */
import { FontSize, Motion, Radius, Size, Space } from '../common/Tokens';

@Component
export struct WorkspaceStatusBar {
  @Prop saveFeedbackMounted: boolean = false;
  @Prop saveFeedbackOpacity: number = 0;
  @Prop lintCount: number = -1;
  @Prop lintLabel: string = '';
  @Prop lintA11y: string = '';
  @Prop charCountText: string = '0 字';
  @Prop offsetY: number = 0;
  onOpenLint: () => void = (): void => {};

  /**
   * v2.65 实时格式检查：状态栏轻量提示。
   * 无结果不显示；干净时低对比「格式正常」；有问题时 warning 色「N 处格式问题」，点击看明细。
   */
  @Builder
  NoteLintStatus() {
    if (this.lintCount >= 0) {
      Row() {
        Text(this.lintLabel)
          .fontSize(FontSize.caption)
          .fontColor(this.lintCount === 0 ? $r('app.color.text_tertiary') : $r('app.color.warning'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .height(Size.statusbarH)
      .padding({ left: Space.s2, right: Space.s2 })
      .alignItems(VerticalAlign.Center)
      .margin({ right: Space.s2 })
      .accessibilityGroup(true)
      .accessibilityText(this.lintA11y)
      .onClick((): void => {
        if (this.lintCount > 0) {
          this.onOpenLint();
        }
      })
    }
  }

  @Builder
  SaveFeedback() {
    if (this.saveFeedbackMounted) {
      Row({ space: Space.s2 }) {
        Row()
          .width(Space.s2)
          .height(Space.s2)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.success'))
        Text('更改已保存在本地')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
      }
      .opacity(this.saveFeedbackOpacity)
      // v2.26 AL-07：纯 opacity 反馈条，曲线换弹簧（忽略 duration）。
      .animation({ curve: Motion.springStandard })
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Row() {
      this.SaveFeedback()
      Blank()
      this.NoteLintStatus()
      Text(this.charCountText)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(0)
    }
    .width('100%')
    .height(Size.statusbarH)
    .padding({ left: Space.s3, right: Space.s3 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { top: 1 }, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    // 57.7：整条 offset 压进底部手势条条带——边界线到 2152、条底贴物理下沿（2232）。
    // 键盘弹出时导航条避让高度动态归零（EntryAbility avoidAreaChange），offset 同步收回。
    .offset({ y: this.offsetY })
  }
}
