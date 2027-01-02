/**
 * 反链面板（v2.117 从 Index 的 BacklinkPanel @Builder 下沉）。
 * 反链数据、展开 / 加载 / 失败状态与打开笔记业务仍由 Index 持有；本组件只收 @Prop 并上抛意图。
 */
import { FontSize, Size, Space } from '../common/Tokens';

@Component
export struct WorkspaceBacklinkPanel {
  @Prop backlinkPaths: string[] = [];
  @Prop expanded: boolean = false;
  @Prop loading: boolean = false;
  @Prop failed: boolean = false;
  @Prop activeNotePath: string = '';
  onCollapse: () => void = (): void => {};
  onSelectPath: (path: string) => void = (path: string): void => {};

  build() {
    Column() {
      Row({ space: Space.s2 }) {
        Text('反链')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)
        Text(this.backlinkPaths.length.toString())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
        Blank()
        Text(this.expanded ? '收起' : '展开')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.brand'))
      }
      .width('100%')
      .height(Size.buttonH)
      .padding({ left: Space.s4, right: Space.s4 })
      .onClick((): void => { this.onCollapse(); })

      if (this.expanded) {
        if (this.loading) {
          Text('正在读取反链…')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else if (this.failed) {
          Text('反链读取失败')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else if (this.backlinkPaths.length === 0) {
          Text(this.activeNotePath.length === 0 ? '选择笔记后可查看反链' : '暂无来源笔记')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .padding({ left: Space.s4, right: Space.s4, bottom: Space.s3 })
        } else {
          Scroll() {
            Column() {
              ForEach(this.backlinkPaths, (path: string): void => {
                Row() {
                  Text(path)
                    .fontSize(FontSize.caption)
                    .fontColor($r('app.color.text_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .height(Space.s8)
                .padding({ left: Space.s4, right: Space.s4 })
                .onClick((): void => {
                  this.onSelectPath(path);
                })
              }, (path: string): string => path)
            }
            .width('100%')
          }
          .height(Size.itemH * 2)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
  }
}
