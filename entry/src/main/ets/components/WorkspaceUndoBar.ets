/**
 * 工作区撤销条（v2.97 从 Index 的 UndoBar @Builder 下沉）。
 * 是否出现、撤销快照与写回链仍由 Index 持有；本组件只收 @Prop 并上抛按钮意图。
 */
import { FontSize, Radius, Space } from '../common/Tokens';

@Component
export struct WorkspaceUndoBar {
  @Prop message: string = '';
  @Prop tableUndoAvailable: boolean = false;
  @Prop trashUndoAvailable: boolean = false;
  onUndoTableEdit: () => void = (): void => {};
  onUndoTrashRestore: () => void = (): void => {};

  build() {
    Row({ space: Space.s4 }) {
      Text(this.message)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.snack_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.tableUndoAvailable) {
        Text('撤销')
          .fontSize(FontSize.body2)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.snack_action'))
          .onClick((): void => {
            this.onUndoTableEdit();
          })
      } else if (this.trashUndoAvailable) {
        Text('撤销')
          .fontSize(FontSize.body2)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.snack_action'))
          .onClick((): void => {
            this.onUndoTrashRestore();
          })
      }
    }
    .constraintSize({ maxWidth: '86%' })
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .borderRadius(Radius.snack)
    .backgroundColor($r('app.color.snack_bg'))
    // 原型 --elev-3 的单层近似（与 VaultMenu 同款）
    .shadow({ radius: 30, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 10 })
    .margin({ bottom: Space.s6 })
  }
}
