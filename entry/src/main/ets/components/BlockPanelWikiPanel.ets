/**
 * 双链属性面板视图。
 * 状态真源、写回与解析在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { BlockPanelText } from '../model/BlockPanelText';
import { FontSize, Radius, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelWikiPanel {
  @Prop actionLabel: string = '';
  @Prop ready: boolean = false;
  @Prop message: string = '';
  @Prop files: string[] = [];
  @Prop resolutionStatus: string = '';
  @Prop resolutionPath: string = '';
  @Prop target: string = '';
  @Prop alias: string = '';
  onTargetSelect: (value: string) => void = (value: string) => {};
  onAliasDraftChange: (value: string) => void = (value: string) => {};
  onAliasCommit: () => void = () => {};
  onAction: () => void = () => {};
  onUnlink: () => void = () => {};

  @Builder
  AliasField() {
    Column({ space: Space.s1 }) {
      Text('显示文字')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: Space.s1 }) {
        TextInput({ text: this.alias, placeholder: '留空则显示笔记名' })
          .height(Size.buttonH)
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s2, right: Space.s2 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .layoutWeight(1)
          .onChange((nextValue: string): void => {
            this.onAliasDraftChange(nextValue);
          })
        Button('保存')
          .onClick((): void => { this.onAliasCommit(); })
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
        .accessibilityText(this.actionLabel)
        .onClick((): void => { this.onAction(); })
      }
      if (this.ready) {
        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        }
        Column({ space: Space.s1 }) {
          Text('重新选择目标')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          if (this.files.length > 0) {
            Select(BlockPanelText.wikiSelectOptions(this.files))
              .selected(BlockPanelText.wikiSelectedIndex(this.resolutionStatus,
                this.resolutionPath, this.files))
              .value(BlockPanelText.wikiSelectValue(this.ready, this.resolutionStatus,
                this.resolutionPath, this.target))
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .onSelect((index: number, value: string): void => {
                this.onTargetSelect(value);
              })
          } else {
            Text(BlockPanelText.wikiSelectValue(this.ready, this.resolutionStatus,
              this.resolutionPath, this.target))
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
          }
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        this.AliasField()
        Row() {
          Text('移除双链')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .focusable(true)
        .accessibilityText('移除双链，保留显示文字')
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
