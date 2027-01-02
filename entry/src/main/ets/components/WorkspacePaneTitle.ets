/**
 * 栏路径行（v2.119 从 Index 的 PaneTitle / PaneLocationHint @Builder 下沉）。
 * 当前笔记路径、简单模式、位置气泡展开态、关闭悬停与关闭请求仍由 Index 持有；
 * 本组件只收 @Prop 并上抛长按气泡 / 悬停 / 关闭意图；栏「⋯」菜单经 @BuilderParam 复用。
 */
import { ColorMetrics, LengthMetrics } from '@kit.ArkUI';
import { Icon } from '../common/Icons';
import { noteDisplayNameOfPath } from '../common/NoteDisplayName';
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { paneLocationText, paneTitleAccessibility } from '../model/PaneTitleText';

@Component
export struct WorkspacePaneTitle {
  @Prop pane: string = '';
  @Prop filePath: string = '';
  @Prop simpleMode: boolean = false;
  @Prop locationPopupOpen: boolean = false;
  @Prop singleScreen: boolean = false;
  @Prop closeHovered: boolean = false;
  @Prop closeEnabled: boolean = true;
  onLocationPopupOpen: () => void = (): void => {};
  onLocationPopupDismiss: () => void = (): void => {};
  onHoverClose: (hovered: boolean) => void = (_hovered: boolean): void => {};
  onClose: () => void = (): void => {};
  @BuilderParam paneMore: () => void = this.EmptyPaneMore;

  @Builder
  private EmptyPaneMore() {}

  /** v2.81 81.2（D2）：简单模式栏头长按弹出的只读位置气泡，无操作按钮。 */
  @Builder
  private PaneLocationHint() {
    Text(paneLocationText(this.filePath))
      .fontSize(FontSize.caption)
      .fontColor($r('app.color.text_primary'))
      .padding(Space.s2)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(Radius.control)
      .border({ width: 1, color: $r('app.color.line') })
  }

  build() {
    if (this.filePath.length > 0) {
      Row() {
        Text(this.simpleMode ? noteDisplayNameOfPath(this.filePath) : this.filePath)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .accessibilityText(this.simpleMode
            ? paneTitleAccessibility(noteDisplayNameOfPath(this.filePath), this.filePath) : '')
          .gesture(LongPressGesture().onAction((): void => {
            if (this.simpleMode) {
              this.onLocationPopupOpen();
            }
          }))
          .bindPopup(this.locationPopupOpen && this.simpleMode, {
            builder: this.PaneLocationHint(),
            placement: Placement.Bottom,
            enableArrow: false,
            mask: false,
            autoCancel: true,
            popupColor: Color.Transparent,
            onWillDismiss: (action: DismissPopupAction): void => {
              action.dismiss();
              this.onLocationPopupDismiss();
            }
          })
        Row() {
          // v2.34 34.2：栏「⋯」菜单（双栏时对该栏生效，含沉浸阅读等栏级动作）。
          // 单屏无栏级语义，对齐原型 .window.phone #leftMore/#rightMore{display:none}，
          // 只保留顶栏 workspace-more-button 一个入口，避免右上角出现两个「⋯」。
          if (!this.singleScreen) {
            this.paneMore()
          }
          Row() {
            Icon('close', Space.s5, $r('app.color.text_secondary'))
          }
          .width(Size.paneClose)
          .height(Size.paneClose)
          .justifyContent(FlexAlign.Center)
          .borderRadius(Radius.full)
          .backgroundColor(this.closeHovered
            ? (this.pane === 'right' ? $r('app.color.bg_tertiary') : $r('app.color.bg_secondary'))
            : Color.Transparent)
          .focusable(true)
          .enabled(this.closeEnabled)
          .id('pane-close-' + this.pane)
          .onHover((isHover: boolean): void => {
            this.onHoverClose(isHover);
          })
          .onClick((): void => { this.onClose(); })
          .accessibilityText('关闭笔记：' + noteDisplayNameOfPath(this.filePath))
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
      .id('pane-title-' + this.pane)
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
    }
  }
}
