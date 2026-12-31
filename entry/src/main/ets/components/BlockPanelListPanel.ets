/**
 * 列表块结构化编辑面板视图。
 * 列表状态簇、模型 / 快照 / 区间 / 代次、解析与写回在 BlockPropertyPanel；
 * 本组件只收 @Prop、上抛回调，内联项标签用 BlockPanelText 既有零状态逻辑。
 */
import { ListItemSourceModel } from '../model/MarkdownComplexBlockEdit';
import { BlockPanelText, ListKindOption } from '../model/BlockPanelText';
import { PreviewBlockInlineItem } from './PreviewWebView';
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { Icon } from '../common/Icons';

@Component
export struct BlockPanelListPanel {
  @Prop items: ListItemSourceModel[] = [];
  @Prop kind: string = 'list';
  @Prop kindOptions: ListKindOption[] = [];
  @Prop dirty: boolean = false;
  @Prop saving: boolean = false;
  @Prop inlineStale: boolean = false;
  @Prop inlineItems: PreviewBlockInlineItem[] = [];
  @Prop inlineRows: PreviewBlockInlineItem[][] = [];
  onKindChange: (kind: string) => void = (kind: string) => {};
  onItemBodyChange: (index: number, body: string) => void = (index: number, body: string) => {};
  onToggleTask: (index: number) => void = (index: number) => {};
  onRemoveItem: (index: number) => void = (index: number) => {};
  onAddItem: (index: number) => void = (index: number) => {};
  onApply: () => void = () => {};
  onOpenInlineItem: (item: PreviewBlockInlineItem) => void = (item: PreviewBlockInlineItem) => {};

  @Builder
  ListInlineChips(itemIndex: number) {
    if (!this.inlineStale && this.inlineItems.length > 0) {
      Row({ space: Space.s2 }) {
        ForEach(this.inlineRows[itemIndex], (inlineItem: PreviewBlockInlineItem): void => {
          Button({ type: ButtonType.Capsule }) {
            Text(BlockPanelText.inlineItemLabel(this.inlineItems, inlineItem))
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.brand'))
          }
          .height(Size.buttonH)
          .padding({ left: Space.s3, right: Space.s3 })
          .backgroundColor($r('app.color.brand_bg'))
          .accessibilityText(`编辑${BlockPanelText.inlineItemLabel(this.inlineItems, inlineItem)}`)
          .onClick((): void => { this.onOpenInlineItem(inlineItem); })
        }, (inlineItem: PreviewBlockInlineItem): string =>
          `${inlineItem.index}:${inlineItem.type}:${inlineItem.from}:${inlineItem.to}`)
      }
      .width('100%')
      .padding({ left: Size.buttonH })
    } else if (this.inlineStale && this.inlineItems.length > 0) {
      Text('正文已修改，内联项请用源码编辑或保存后重新打开')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Size.buttonH })
    }
  }

  build() {
    Column({ space: Space.s3 }) {
      // 分段：无序 / 有序 / 任务（需求 29.4-3，全块统一切换，混排时预选主导类型）
      Row({ space: Space.s2 }) {
        ForEach(this.kindOptions, (option: ListKindOption): void => {
          Button(option.label, { type: ButtonType.Capsule })
            .height(Size.buttonH)
            .layoutWeight(1)
            .fontSize(FontSize.body2)
            .fontColor(option.kind === this.kind
              ? $r('app.color.on_brand') : $r('app.color.text_primary'))
            .backgroundColor(option.kind === this.kind
              ? $r('app.color.brand') : $r('app.color.bg_secondary'))
            .accessibilityText(`列表类型：${option.label}`)
            .onClick((): void => { this.onKindChange(option.kind); })
        }, (option: ListKindOption): string => option.kind)
      }
      .width('100%')

      // 逐项正文（需求 29.4-1，受控纯文本，行内标记原文可直接编辑）
      ForEach(this.items, (item: ListItemSourceModel, index: number): void => {
        Column({ space: Space.s1 }) {
          Row({ space: Space.s2 }) {
            if (item.kind === 'task') {
              Button({ type: ButtonType.Circle }) {
                Icon('check', Space.s4, item.taskChecked
                  ? $r('app.color.on_brand') : $r('app.color.text_tertiary'))
              }
              .width(Size.buttonH)
              .height(Size.buttonH)
              .padding(0)
              .backgroundColor(item.taskChecked
                ? $r('app.color.brand') : $r('app.color.bg_secondary'))
              .borderRadius(Radius.full)
              .accessibilityText(item.taskChecked ? `取消勾选第 ${index + 1} 项` : `勾选第 ${index + 1} 项`)
              .onClick((): void => { this.onToggleTask(index); })
            }
            TextInput({ text: item.body, placeholder: '输入这一项的内容' })
              .height(Size.buttonH)
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .padding({ left: Space.s2, right: Space.s2 })
              .backgroundColor($r('app.color.bg_secondary'))
              .borderRadius(Radius.control)
              .layoutWeight(1)
              .onChange((value: string): void => { this.onItemBodyChange(index, value); })
              .accessibilityText(`第 ${index + 1} 项正文`)
            Button({ type: ButtonType.Normal }) {
              Icon('trash', Space.s4, $r('app.color.text_tertiary'))
            }
            .width(Size.buttonH)
            .height(Size.buttonH)
            .padding(0)
            .backgroundColor($r('app.color.bg_card_transparent'))
            .borderRadius(Radius.full)
            .enabled(this.items.length > 1)
            .opacity(this.items.length > 1 ? 1 : 0.4)
            .accessibilityText(`删除第 ${index + 1} 项`)
            .onClick((): void => { this.onRemoveItem(index); })
          }
          .width('100%')

          // 内联项芯片（需求 29.4-2）：仅未改动正文时可点，改动后旧绝对偏移失效
          this.ListInlineChips(index)
        }
        .width('100%')
      }, (item: ListItemSourceModel): string =>
        // v2.29（AO）：key 只用稳定身份 rowId，不能用 index 或 body——删除中间项后 index 整体
        // 前移、打字时 body 每键变化，都会让 ForEach 复用错位/重建 TextInput 丢焦点。
        // 重新打开面板时 parseList 会分配全新 rowId，组件整体重建，TextInput 初始文本正确绑定。
        `list-row-${item.rowId}`)

      Row({ space: Space.s2 }) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: Space.s1 }) {
            Icon('plus', Space.s4, $r('app.color.brand'))
            Text('添加一项')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.brand'))
          }
        }
        .height(Size.buttonH)
        .padding({ left: Space.s4, right: Space.s4 })
        .backgroundColor($r('app.color.brand_bg'))
        .accessibilityText('添加一项')
        .onClick((): void => { this.onAddItem(this.items.length - 1); })
        Button('应用', { type: ButtonType.Capsule })
          .height(Size.buttonH)
          .padding({ left: Space.s4, right: Space.s4 })
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.on_brand'))
          .backgroundColor($r('app.color.brand'))
          .enabled(this.dirty && !this.saving)
          .opacity(this.dirty && !this.saving ? 1 : 0.4)
          .accessibilityText('应用列表修改')
          .onClick((): void => { this.onApply(); })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
  }
}
