/**
 * 表格结构面板视图。
 * 方向状态、表格坐标、结构操作与校验在 BlockPropertyPanel；本组件只收 @Prop、上抛回调。
 */
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { Icon } from '../common/Icons';

@Component
export struct BlockPanelTablePanel {
  @Prop editable: boolean = false;
  @Prop tableRow: number = 0;
  @Prop tableColumns: number = 0;
  @Prop rowSide: string = 'down';
  @Prop columnSide: string = 'right';
  onRowSideChange: (side: string) => void = (side: string) => {};
  onColumnSideChange: (side: string) => void = (side: string) => {};
  onApply: (type: string, side: string) => void = (type: string, side: string) => {};

  @Builder
  DirectionOption(axis: string, side: string, label: string, selected: boolean) {
    Text(label)
      .fontSize(FontSize.body2)
      .fontColor(selected ? $r('app.color.brand') : $r('app.color.text_primary'))
      .width(Size.touch * 1.5)
      .height(Size.touch)
      .textAlign(TextAlign.Center)
      .backgroundColor(selected ? $r('app.color.brand_bg') : $r('app.color.bg_secondary'))
      .borderRadius(Radius.control)
      .focusable(true)
      .onClick((): void => {
        if (axis === 'row') {
          this.onRowSideChange(side);
        } else {
          this.onColumnSideChange(side);
        }
      })
      .accessibilityText(`${axis === 'row' ? '行' : '列'}插入方向：${label}`)
  }

  @Builder
  StructurePanelAction(label: string, icon: string, type: string, side: string, enabled: boolean) {
    Row({ space: Space.s2 }) {
      Icon(icon, Space.s5, $r('app.color.text_primary'))
      Text(label)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .backgroundColor($r('app.color.bg_secondary'))
    .borderRadius(Radius.control)
    .enabled(enabled)
    .focusable(true)
    .onClick((): void => {
      this.onApply(type, side);
    })
    .accessibilityText(label)
  }

  build() {
    if (this.editable) {
      Column({ space: Space.s2 }) {
        Text('插入行')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        Row({ space: Space.s2 }) {
          this.DirectionOption('row', 'up', '上方', this.rowSide === 'up')
          this.DirectionOption('row', 'down', '下方', this.rowSide === 'down')
        }
        .width('100%')
        this.StructurePanelAction('插入行', 'plus', 'insertRow', this.rowSide,
          this.tableRow > 0 || this.rowSide === 'down')
        if (this.tableRow === 0 && this.rowSide === 'up') {
          Text('表头上方不能插入行')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
        }

        Text('插入列')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s2 })
        Row({ space: Space.s2 }) {
          this.DirectionOption('column', 'left', '左侧', this.columnSide === 'left')
          this.DirectionOption('column', 'right', '右侧', this.columnSide === 'right')
        }
        .width('100%')
        this.StructurePanelAction('插入列', 'plus', 'insertColumn', this.columnSide, true)

        Text('删除')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ top: Space.s2 })
        this.StructurePanelAction('删除当前行', 'trash', 'deleteRow', 'down',
          this.tableRow > 0)
        if (this.tableRow === 0) {
          Text('表头行不能删除')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
        }
        this.StructurePanelAction('删除当前列', 'trash', 'deleteColumn', 'left',
          this.tableColumns > 1)
        if (this.tableColumns <= 1) {
          Text('至少保留一列')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
    }
  }
}
