/**
 * PresentationExitDialog.ets —— v2.86 结束演示确认弹窗。
 *
 * 口径：v2.86 D1 / 86.3：系统返回 / Esc / 浮动工具「结束演示」都先确认；
 * 主按钮「结束演示」，次按钮「继续演示」，默认焦点在「继续演示」。
 */
import { FontSize, Radius, Size, Space, Weight } from '../common/Tokens';
import { FocusRequest } from '../common/FocusRequest';

@CustomDialog
export struct PresentationExitDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  onEnd: () => void = () => {};
  onContinue: () => void = () => {};

  aboutToAppear(): void {
    setTimeout((): void => {
      FocusRequest.safely(this.getUIContext(), 'presentation-continue');
    }, 0);
  }

  private continuePresentation(): void {
    this.controller?.close();
    this.onContinue();
  }

  private endPresentation(): void {
    this.controller?.close();
    this.onEnd();
  }

  build() {
    Column({ space: Space.s4 }) {
      Text('结束演示？')
        .fontSize(FontSize.s3)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('结束演示后回到原来的阅读状态；笔记内容不会被修改。')
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: Space.s3 }) {
        Text('继续演示')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.text_primary'))
          .height(Size.buttonH)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.bg_secondary'))
          .focusable(true)
          .defaultFocus(true)
          .id('presentation-continue')
          .onClick((): void => { this.continuePresentation(); })
          .accessibilityText('继续演示')
        Text('结束演示')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.on_brand'))
          .height(Size.buttonH)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.brand'))
          .focusable(true)
          .id('presentation-end')
          .onClick((): void => { this.endPresentation(); })
          .accessibilityText('结束演示')
      }
      .width('100%')
    }
    .width(this.singleScreen ? '100%' : Size.shareW)
    .padding(Space.s5)
    .alignItems(HorizontalAlign.Start)
    .borderRadius(Radius.dialog)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
  }
}
