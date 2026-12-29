/**
 * 块源码抽屉视图。
 * 源码编辑状态、快照 / 区间 / revision 守卫与写回在 BlockPropertyPanel；
 * 本组件只收 @Prop、上抛回调。
 */
import { FontSize, Size, Space } from '../common/Tokens';

@Component
export struct BlockPanelSourcePanel {
  @Prop blockType: string = '';
  @Prop description: string = '';
  @Prop draft: string = '';
  @Prop maxHeight: number = 0;
  onDraftChange: (value: string) => void = (value: string) => {};
  onEditorKey: (event: KeyEvent) => boolean = (event: KeyEvent) => false;
  onCancel: () => void = () => {};
  onSave: () => void = () => {};
  onPanelKey: (event: KeyEvent) => void = (event: KeyEvent) => {};

  build() {
    Column() {
      Text(this.blockType)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Text(this.description)
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
      TextArea({ text: this.draft })
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .fontFamily('monospace')
        .backgroundColor($r('app.color.bg_secondary'))
        .width('100%')
        .layoutWeight(1)
        .constraintSize({ minHeight: Size.touch * 4 })
        .onChange((value: string): void => { this.onDraftChange(value); })
        .onKeyEvent((event: KeyEvent): boolean => { return this.onEditorKey(event); })
        .accessibilityText('块源码')
      Row({ space: Space.s2 }) {
        Button('取消')
          .onClick((): void => { this.onCancel(); })
        Button('保存')
          .onClick((): void => { this.onSave(); })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .constraintSize({ maxHeight: this.maxHeight })
    .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
    .onKeyEvent((event: KeyEvent): void => { this.onPanelKey(event); })
  }
}
