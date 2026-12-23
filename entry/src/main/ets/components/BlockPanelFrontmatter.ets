/**
 * 文档属性（frontmatter）面板视图。
 * 状态真源、写回与校验在 BlockPropertyPanel；本组件只收 @Prop、上抛回调，
 * 仅添加表单的临时草稿归本组件所有。
 */
import { FrontmatterPropertyModel } from '../model/MarkdownComplexBlockEdit';
import { BlockPanelText } from '../model/BlockPanelText';
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { Icon } from '../common/Icons';

@Component
export struct BlockPanelFrontmatter {
  @Prop entries: FrontmatterPropertyModel[] = [];
  @Prop message: string = '';
  @Prop @Watch('onResetTokenChange') resetToken: number = 0;
  onDraftChange: (key: string, value: string) => void = (key: string, value: string) => {};
  onCommitText: (key: string) => void = (key: string) => {};
  onSaveProperty: (action: string, key: string, value: string) => void =
    (action: string, key: string, value: string) => {};
  onOpenDate: (key: string, value: string) => void = (key: string, value: string) => {};
  onOpenSource: () => void = () => {};
  @State private adding: boolean = false;
  @State private newKey: string = '';
  @State private newValue: string = '';

  private onResetTokenChange(): void {
    this.clearDraft();
  }

  private clearDraft(): void {
    this.adding = false;
    this.newKey = '';
    this.newValue = '';
  }

  @Builder
  SourceRow() {
    Row({ space: Space.s3 }) {
      Icon('professionalMode', Space.s5, $r('app.color.brand'))
      Column({ space: Space.s1 }) {
        Text('以源码编辑此块')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.brand'))
        Text('只显示这一块的 Markdown，保存后只替换这一块')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .lineHeight(FontSize.caption * 1.6)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .backgroundColor($r('app.color.bg_paper'))
    .borderRadius(Radius.menu)
    .margin({ left: Space.s4, right: Space.s4, top: Space.s4 })
    .focusable(true)
    .accessibilityText('以源码编辑此块')
    .onClick((): void => { this.onOpenSource(); })
  }

  @Builder
  RowView(entry: FrontmatterPropertyModel) {
    Row({ space: Space.s2 }) {
      Column({ space: Space.s1 }) {
        Text(entry.key)
          .fontSize(FontSize.body1)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(BlockPanelText.frontmatterKindLabel(entry))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(2)
      .alignItems(HorizontalAlign.Start)

      if (entry.kind === 'bool') {
        Row() {
          Toggle({ type: ToggleType.Switch, isOn: entry.text === 'true' })
            .onChange((checked: boolean): void => {
              this.onSaveProperty('set', entry.key, checked ? 'true' : 'false');
            })
            .accessibilityText(`${entry.key} ${entry.text === 'true' ? '开启' : '关闭'}`)
        }
        .layoutWeight(3)
        .justifyContent(FlexAlign.End)
      } else if (entry.kind === 'complex') {
        Text('保留原值')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .layoutWeight(3)
          .textAlign(TextAlign.End)
      } else if (entry.kind === 'date') {
        Row({ space: Space.s1 }) {
          Text(entry.text.length > 0 ? entry.text : '选择日期')
            .fontSize(FontSize.body1)
            .fontColor(entry.text.length > 0
              ? $r('app.color.text_primary') : $r('app.color.text_tertiary'))
            .maxLines(1)
            .layoutWeight(1)
            .textAlign(TextAlign.End)
          Icon('chevronRight', Space.s4, $r('app.color.text_tertiary'))
        }
        .layoutWeight(3)
        .height(Size.touch)
        .focusable(true)
        .accessibilityText(`日期 ${entry.text}，点按选择`)
        .onClick((): void => { this.onOpenDate(entry.key, entry.text); })
      } else {
        TextInput({
          text: entry.text,
          placeholder: entry.kind === 'list' ? '用顿号或逗号分隔' : '属性值'
        })
          .layoutWeight(3)
          .height(Size.touch)
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .textAlign(TextAlign.End)
          .padding({ left: Space.s2, right: 0 })
          .backgroundColor($r('app.color.bg_card_transparent'))
          .onChange((value: string): void => {
            this.onDraftChange(entry.key, value);
          })
          .onSubmit((): void => {
            this.onCommitText(entry.key);
          })
          .onBlur((): void => {
            this.onCommitText(entry.key);
          })
          .accessibilityText(`${entry.key} ${entry.kind === 'list' ? '列表' : '文本'}`)
      }

      if (entry.kind !== 'complex') {
        this.RemoveButton(entry)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: Size.hsRowMinH + Space.s2 })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
  }

  @Builder
  AddForm() {
    Column({ space: Space.s2 }) {
      Column({ space: Space.s1 }) {
        Text('名称')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        TextInput({ text: this.newKey, placeholder: '例如 tags' })
          .height(Space.s10)
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s3, right: Space.s3 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .width('100%')
          .onChange((value: string): void => { this.newKey = value; })
          .accessibilityText('新属性名称')
      }
      .width('100%')
      Column({ space: Space.s1 }) {
        Text('值')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        TextInput({ text: this.newValue, placeholder: '写作、语法' })
          .height(Space.s10)
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s3, right: Space.s3 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .width('100%')
          .onChange((value: string): void => { this.newValue = value; })
          .accessibilityText('新属性值')
      }
      .width('100%')
      Row({ space: Space.s2 }) {
        Button('取消', { type: ButtonType.Capsule })
          .height(Space.s10)
          .padding({ left: Space.s4, right: Space.s4 })
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.bg_secondary'))
          .onClick((): void => { this.clearDraft(); })
        Button('添加', { type: ButtonType.Capsule })
          .height(Space.s10)
          .padding({ left: Space.s4, right: Space.s4 })
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.on_brand'))
          .backgroundColor($r('app.color.brand'))
          .onClick((): void => {
            this.onSaveProperty('add', this.newKey, this.newValue);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      Text('值写成「a、b」会保存为列表')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
  }

  @Builder
  RemoveButton(entry: FrontmatterPropertyModel) {
    Button({ type: ButtonType.Normal }) {
      Icon('trash', Space.s4, $r('app.color.text_tertiary'))
    }
    .width(Space.s10)
    .height(Size.touch)
    .padding(0)
    .backgroundColor($r('app.color.bg_card_transparent'))
    .borderRadius(Radius.full)
    .accessibilityText(`移除属性 ${entry.key}`)
    .onClick((): void => {
      this.onSaveProperty('remove', entry.key, '');
    })
  }

  build() {
    Column() {
      Column() {
        if (this.entries.length === 0) {
          Column({ space: Space.s1 }) {
            Text('还没有属性')
              .fontSize(FontSize.body1)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('从下面添加第一个属性')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
          }
          .width('100%')
          .padding({ left: Space.s5, right: Space.s5, top: Space.s6, bottom: Space.s6 })
          .alignItems(HorizontalAlign.Center)
        } else {
          ForEach(this.entries,
            (entry: FrontmatterPropertyModel, index: number): void => {
              this.RowView(entry)
              if (index < this.entries.length - 1) {
                Divider().color($r('app.color.line'))
              }
            }, (entry: FrontmatterPropertyModel): string => entry.key)
        }
        Divider().color($r('app.color.line'))
        if (this.adding) {
          this.AddForm()
        } else {
          Row({ space: Space.s2 }) {
            Stack() {
              Text('＋')
                .fontSize(FontSize.body1)
                .fontColor($r('app.color.brand'))
            }
            .width(Space.s6)
            .height(Space.s6)
            .backgroundColor($r('app.color.brand_bg'))
            .borderRadius(Radius.full)
            Text('添加属性')
              .fontSize(FontSize.body1)
              .fontColor($r('app.color.brand'))
          }
          .width('100%')
          .height(Size.touch)
          .padding({ left: Space.s4, right: Space.s4 })
          .focusable(true)
          .accessibilityText('添加属性')
          .onClick((): void => { this.adding = true; })
        }
      }
      .width('100%')
      .backgroundColor($r('app.color.bg_paper'))
      .borderRadius(Radius.menu)
      .clip(true)
      .margin({ left: Space.s4, right: Space.s4 })

      Text('只重写你改动过的属性；其他行（含嵌套结构和注释）逐字保留。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .lineHeight(FontSize.caption * 1.6)
        .width('100%')
        .padding({ left: Space.s5, right: Space.s5, top: Space.s3 })
      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      }
      this.SourceRow()
    }
    .width('100%')
  }
}
