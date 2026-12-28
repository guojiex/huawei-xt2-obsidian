/**
 * 公式属性面板视图。
 * 状态真源、解析与写回在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { FontSize, Size, Space } from '../common/Tokens';
import { FormulaPreviewWeb } from './PreviewWebView';

@Component
export struct BlockPanelFormulaPanel {
  @Prop formulaValue: string = '';
  @Prop formulaMessage: string = '';
  @Prop inlineFormula: boolean = false;
  onDraftChange: (value: string) => void = (value: string) => {};
  onApply: () => void = () => {};
  onPreviewError: () => void = () => {};

  build() {
    Column() {
      Text('LaTeX')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2 })
      TextArea({ text: this.formulaValue })
        .height(Size.touch * 2)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .fontFamily('monospace')
        .backgroundColor($r('app.color.bg_secondary'))
        .onChange((value: string): void => { this.onDraftChange(value); })
        .accessibilityText('LaTeX 公式')
      FormulaPreviewWeb({
        expression: this.formulaValue,
        displayMode: !this.inlineFormula,
        onError: (): void => { this.onPreviewError(); }
      })
        .width('100%')
        .height(Size.touch * 3)
        .accessibilityText('公式实时预览')
      if (this.formulaMessage.length > 0) {
        Text(this.formulaMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3 })
      }
      Button('应用')
        .onClick((): void => { this.onApply(); })
    }
    .width('100%')
  }
}
