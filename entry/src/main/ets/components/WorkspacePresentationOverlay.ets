/**
 * 演示浮层（v2.116 从 Index 的 PresentationOverlay @Builder 下沉）。
 * 演示状态、退出确认、翻页与缩放 / 主题业务仍由 Index 与 PresentationLogic 持有；
 * 本组件只收 @Prop 并上抛意图。
 */
import { FontSize, ImmersiveReading, Motion, Radius, Shadow, Space, Weight } from '../common/Tokens';
import { PresentationLogic } from '../model/PresentationLogic';

@Component
export struct WorkspacePresentationOverlay {
  @Prop chromeVisible: boolean = false;
  @Prop pageIndex: number = 0;
  @Prop pageCount: number = 1;
  @Prop effectiveTheme: string = 'light';
  @Prop boundaryPulse: string = '';
  @Prop hintVisible: boolean = false;
  @Prop statusBarClearance: number = 0;
  onRequestExit: () => void = (): void => {};
  onZoomOut: () => void = (): void => {};
  onZoomIn: () => void = (): void => {};
  onToggleTheme: () => void = (): void => {};

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.chromeVisible) {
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
            .onClick((): void => { this.onRequestExit(); })
            .accessibilityText('结束演示')
          Text(PresentationLogic.pageLabel(this.pageIndex, this.pageCount))
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.snack_text'))
            .padding({ left: Space.s2, right: Space.s2 })
            .accessibilityText('第 ' + PresentationLogic.pageLabel(this.pageIndex, this.pageCount))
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
            .onClick((): void => { this.onZoomOut(); })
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
            .onClick((): void => { this.onZoomIn(); })
            .accessibilityText('放大演示字号')
          Text(this.effectiveTheme === 'dark' ? '深色' : '浅色')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .focusable(true)
            .id('presentation-theme-button')
            .onClick((): void => { this.onToggleTheme(); })
            .accessibilityText('切换演示浅色或深色')
        }
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 0 })
        .margin({ top: this.statusBarClearance + Space.s2, right: Space.s4 })
      }

      Column() {
        Text(PresentationLogic.pageLabel(this.pageIndex, this.pageCount))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .translate({
            x: this.boundaryPulse === 'next' ? -Space.s1
              : (this.boundaryPulse === 'prev' ? Space.s1 : 0)
          })
          .animation({ duration: Motion.durFast, curve: Motion.navCurve })
          .id('presentation-page-indicator')
          .accessibilityText('第 ' + PresentationLogic.pageLabel(this.pageIndex,
            this.pageCount))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(HorizontalAlign.End)
      .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
      .hitTestBehavior(HitTestMode.None)

      if (this.hintVisible) {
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
}
