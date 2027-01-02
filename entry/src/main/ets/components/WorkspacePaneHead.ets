/**
 * 栏头模式切换行（v2.119 从 Index 的 PaneHead / PaneModeButton @Builder 下沉）。
 * 当前栏、编辑 / 预览状态与切换后的同步业务仍由 Index 持有；本组件只收 @Prop 并上抛模式选择。
 */
import { FontSize, Radius, Size, Space, Weight } from '../common/Tokens';

@Component
export struct WorkspacePaneHead {
  @Prop pane: string = '';
  @Prop activePane: string = '';
  @Prop editing: boolean = false;
  @Prop gutter: number = 0;
  onSelectMode: (editing: boolean) => void = (_editing: boolean): void => {};

  private isModeSelected(label: string): boolean {
    return label === '编辑' ? this.editing : !this.editing;
  }

  @Builder
  PaneModeButton(label: string) {
    Row() {
      Text(label)
        .fontSize(FontSize.body2)
        .fontWeight(this.isModeSelected(label) ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.isModeSelected(label)
          ? $r('app.color.brand') : $r('app.color.text_secondary'))
    }
    .height(Space.s8)
    .padding({ left: Space.s3, right: Space.s3 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .backgroundColor(this.isModeSelected(label)
      ? $r('app.color.brand_bg') : Color.Transparent)
    .border({
      width: 1,
      color: this.isModeSelected(label) ? $r('app.color.brand') : Color.Transparent
    })
    .focusable(true)
    .onClick((): void => {
      this.onSelectMode(label === '编辑');
    })
  }

  build() {
    Row({ space: Space.s1 }) {
      Row({ space: Space.s1 }) {
        this.PaneModeButton('编辑')
        this.PaneModeButton('预览')
      }
      .padding(Space.s1)
      .borderRadius(Radius.full)
      .backgroundColor($r('app.color.bg_card'))
      .border({ width: 1, color: $r('app.color.line') })
    }
    .width('100%')
    .height(Size.touch)
    // v2.44：左内距 Space.s3（12vp）+ 胶囊自身 Space.s1（4vp）= 胶囊边框左缘 16vp = K；
    // 右侧保留断点 gutter。PaneTitle 路径文字恒 Space.s4=16vp，三条可见内容落同一关键线。
    .padding({ left: Space.s3, right: this.gutter })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 2 }, color: this.activePane === this.pane
      ? $r('app.color.brand') : $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }
}
