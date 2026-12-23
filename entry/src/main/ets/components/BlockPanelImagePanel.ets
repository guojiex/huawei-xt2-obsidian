/**
 * 图片属性面板视图。
 * 状态真源、写回与校验在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { BlockPanelText } from '../model/BlockPanelText';
import { FontSize, Radius, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelImagePanel {
  @Prop actionLabel: string = '';
  @Prop ready: boolean = false;
  @Prop alt: string = '';
  @Prop destination: string = '';
  @Prop imageWidth: string = '';
  @Prop message: string = '';
  @Prop remote: boolean = false;
  @Prop pickerBusy: boolean = false;
  onDraftChange: (field: string, value: string) => void =
    (field: string, value: string) => {};
  onCommitField: (field: string) => void = (field: string) => {};
  onSelectWidth: (width: string) => void = (width: string) => {};
  onView: () => void = () => {};
  onReplace: () => void = () => {};
  onDelete: () => void = () => {};

  @Builder
  ImageField(field: string, label: string, value: string, placeholder: string) {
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
    }
    .width('100%')
    .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
  }

  build() {
    Column() {
      if (this.actionLabel.length > 0) {
        Row() {
          Text(this.actionLabel)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .focusable(true)
        .accessibilityText('查看大图')
        .onClick((): void => { this.onView(); })
      }
      if (this.ready) {
        this.ImageField('alt', '替代文字', this.alt, '描述图片内容')
        if (this.remote) {
          this.ImageField('destination', '图片地址', this.destination, 'https://…')
          Text('外链图片只修改地址，不下载或转为本地附件')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, bottom: Space.s2 })
        }
        Column({ space: Space.s1 }) {
          Text('显示宽度')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          Select(BlockPanelText.imageWidthOptions())
            .selected(BlockPanelText.imageWidthIndex(this.imageWidth))
            .value(BlockPanelText.imageWidthValue(this.imageWidth))
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .onSelect((index: number, _value: string): void => {
              this.onSelectWidth(BlockPanelText.imageWidthForIndex(index));
            })
          Text(BlockPanelText.imageWidthIndex(this.imageWidth) < 0
            ? '当前宽度 ' + this.imageWidth + ' px'
            : '按 Markdown 写作 ![替代文字|宽度](路径)')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        if (!this.remote) {
          Row() {
            Text('替换图片')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
            Text('从图库选择')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .height(Size.touch)
          .padding({ left: Space.s3, right: Space.s3 })
          .focusable(true)
          .enabled(!this.pickerBusy)
          .accessibilityText('替换图片，从图库选择')
          .onClick((): void => { this.onReplace(); })
        }
        Row() {
          Text('删除图片')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.danger'))
            .layoutWeight(1)
          Text('仅移除引用')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .focusable(true)
        .accessibilityText('删除图片引用，保留附件文件')
        .onClick((): void => { this.onDelete(); })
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
