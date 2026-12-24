/**
 * 链接属性面板视图。
 * 状态真源、写回与校验在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { FontSize, Radius, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelLinkPanel {
  @Prop actionLabel: string = '';
  @Prop ready: boolean = false;
  @Prop hasParts: boolean = false;
  @Prop linkLabel: string = '';
  @Prop linkDestination: string = '';
  @Prop destinationPreview: string = '';
  @Prop message: string = '';
  onDraftChange: (field: string, value: string) => void =
    (field: string, value: string) => {};
  onCommitField: (field: string) => void = (field: string) => {};
  onAction: () => void = () => {};
  onUnlink: () => void = () => {};

  @Builder
  LinkField(label: string, field: string, value: string, placeholder: string) {
    Column({ space: Space.s1 }) {
      Text(label)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: Space.s1 }) {
        TextInput({ text: value, placeholder: placeholder })
          .height(Size.buttonH)
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s2, right: Space.s2 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .layoutWeight(1)
          .onChange((nextValue: string): void => {
            this.onDraftChange(field, nextValue);
          })
        Button('保存')
          .onClick((): void => { this.onCommitField(field); })
      }
      .width('100%')
      if (field === 'destination') {
        Text('不自动补全协议')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
  }

  build() {
    Column() {
      Row() {
        Column({ space: Space.s1 }) {
          Text(this.actionLabel)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          if (this.hasParts) {
            Text(this.destinationPreview)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
      .constraintSize({ minHeight: Size.touch })
      .focusable(true)
      .accessibilityText(this.actionLabel)
      .onClick((): void => { this.onAction(); })
      if (this.ready && this.hasParts) {
        this.LinkField('显示文字', 'label', this.linkLabel, '链接上显示的文字')
        this.LinkField('地址', 'destination', this.linkDestination, '链接地址')
        Row() {
          Text('取消链接')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .focusable(true)
        .accessibilityText('取消链接，保留显示文字')
        .onClick((): void => { this.onUnlink(); })
      } else {
        Text(this.message)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
      }
    }
    .width('100%')
  }
}
