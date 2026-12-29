/**
 * 提示块（callout）属性面板视图。
 * 状态真源、解析、保存队列与写回在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { BlockPanelText } from '../model/BlockPanelText';
import { FontSize, Radius, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelCalloutPanel {
  @Prop ready: boolean = false;
  @Prop hasModel: boolean = false;
  @Prop knownType: boolean = false;
  @Prop typeText: string = '';
  @Prop typeOptions: SelectOption[] = [];
  @Prop typeIndex: number = -1;
  @Prop typeValue: string = '';
  @Prop title: string = '';
  @Prop fold: string = '';
  @Prop message: string = '';
  onTitleDraftChange: (value: string) => void = (value: string) => {};
  onTitleCommit: () => void = () => {};
  onSelectType: (index: number) => void = (index: number) => {};
  onSelectFold: (index: number) => void = (index: number) => {};

  build() {
    Column() {
      if (this.ready && this.hasModel) {
        if (this.knownType) {
          Column({ space: Space.s1 }) {
            Text('类型')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Select(this.typeOptions)
              .selected(this.typeIndex)
              .value(this.typeValue)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .onSelect((index: number, _value: string): void => {
                this.onSelectType(index);
              })
          }
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        } else {
          Text(`类型 · 保留：${this.typeText}`)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .height(Size.touch)
            .padding({ left: Space.s3, right: Space.s3 })
        }
        Column({ space: Space.s1 }) {
          Text('标题')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          TextInput({ text: this.title, placeholder: '留空则使用默认标题' })
            .height(Size.buttonH)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_tertiary'))
            .padding({ left: Space.s2, right: Space.s2 })
            .backgroundColor($r('app.color.bg_secondary'))
            .borderRadius(Radius.control)
            .width('100%')
            .onChange((value: string): void => { this.onTitleDraftChange(value); })
            .onSubmit((): void => { this.onTitleCommit(); })
            .onBlur((): void => { this.onTitleCommit(); })
            .accessibilityText('提示块标题')
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        if (this.knownType) {
          Column({ space: Space.s1 }) {
            Text('折叠')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Select(BlockPanelText.calloutFoldOptions())
              .selected(BlockPanelText.calloutFoldIndex(this.fold))
              .value(BlockPanelText.calloutFoldValue(this.fold))
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .onSelect((index: number, _value: string): void => {
                this.onSelectFold(index);
              })
          }
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        }
      } else {
        Text(this.message)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
      }
      if (this.message.length > 0 && this.hasModel) {
        Text(this.message)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s2 })
      }
    }
    .width('100%')
  }
}
