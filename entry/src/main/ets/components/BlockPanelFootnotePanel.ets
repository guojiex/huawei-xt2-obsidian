/**
 * 脚注属性面板视图。
 * 状态真源、解析、写回与跳转在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { FontSize, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelFootnotePanel {
  @Prop ready: boolean = false;
  @Prop editable: boolean = false;
  @Prop body: string = '';
  @Prop message: string = '';
  @Prop saving: boolean = false;
  @Prop jumpFrom: number = -1;
  @Prop isFootnoteRef: boolean = false;
  onBodyDraftChange: (value: string) => void = (value: string) => {};
  onApply: () => void = () => {};
  onJump: () => void = () => {};

  build() {
    Column() {
      if (!this.ready) {
        Text(this.message)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
      } else {
        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        }
        if (this.editable) {
          Text('脚注正文')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, top: Space.s2 })
          TextArea({ text: this.body })
            .height(Size.touch * 4)
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_primary'))
            .fontFamily('monospace')
            .backgroundColor($r('app.color.bg_secondary'))
            .onChange((value: string): void => {
              if (!this.saving) {
                this.onBodyDraftChange(value);
              }
            })
            .accessibilityText('脚注正文')
          Button('应用')
            .enabled(!this.saving)
            .onClick((): void => { this.onApply(); })
        }
        if (this.jumpFrom >= 0) {
          Button(this.isFootnoteRef ? '跳到定义处' : '跳回引用处')
            .onClick((): void => { this.onJump(); })
        }
      }
    }
    .width('100%')
  }
}
