/**
 * TagsPanelView.ets —— 侧栏「标签」页签面板（v2.11 211.3 的独立组件版）。
 *
 * 性能修复（冷启动 profile 2026-12-09，冷启动优化 P1）：原实现是 VaultSidebar
 * 内的 @Builder，标签聚合异步回填会让整个 VaultSidebar（约 25 个 @Prop、含
 * FileTreeView）ExecuteRerender 一次（实测单帧 48.8ms 掉帧，侧栏整树 38.6ms）。
 * 抽成独立 @Component 后建立重渲染边界：tagRows / tagFilter 变化只重渲染本
 * 组件，父侧栏及其文件树子树不再被牵连。
 *
 * 行为与原 @Builder 完全一致：面板标题「标签 · N 个」+ 整栏滚动列表；空态
 * 「还没有带标签的笔记」；点按置过滤并自动切回文件页签，再点同一行取消。
 * 视觉全部走 token（硬约束 17），标签值不进日志 / 埋点（硬约束 16）。
 */
import { TagCountRow } from '../model/SearchStore';
import { Space, Radius, FontSize, Size, Weight } from '../common/Tokens';

@Component
export struct TagsPanelView {
  /** tagCounts 聚合行（noteCount 降序 + tag zh 升序），由 Index 单一真源传入。 */
  @Prop tagRows: TagCountRow[] = [];
  /** 当前筛选标签（空串 = 未过滤），父级单一真源。 */
  @Prop tagFilter: string = '';
  /** Agent 引用栏复用侧栏：不显示标签面板（visibility 由父级同样守卫）。 */
  @Prop referenceOnly: boolean = false;
  /** 当前是否停在标签页签，决定面板可见性。 */
  @Prop sidebarTab: string = 'files';
  /** 标签过滤切换回调，透传 Index 的 setTagFilter。 */
  onTagFilterChange: (tag: string, fromTagsPanel: boolean) => void =
    (tag: string, fromTagsPanel: boolean) => {};
  /** 选中标签后切回文件页签的回调。 */
  onSidebarTabChange: (tab: string) => void = (tab: string) => {};

  build() {
    Column() {
      Text(this.tagRows.length > 0
        ? '标签 · ' + this.tagRows.length.toString() + ' 个' : '标签')
        .fontSize(FontSize.caption)
        .fontWeight(FontWeight.Medium)
        .letterSpacing(Size.pinLabelTracking)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s3, bottom: Space.s1 })

      if (this.tagRows.length > 0) {
        List() {
          ForEach(this.tagRows, (row: TagCountRow) => {
            ListItem() {
              this.TagRow(row)
            }
            .width('100%')
          }, (row: TagCountRow): string => {
            // 选中态进键：行选中样式靠键值刷新（与原 Builder 键规则保持一致）。
            return 'tagrow-' + row.tagKey + (row.tag === this.tagFilter ? '|on' : '|u');
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: Space.s1, bottom: Space.s2 })
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      } else {
        Column() {
          Text('还没有带标签的笔记')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .padding(Space.s3)
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    // 原型侧栏容器自带 16px gutter；App 侧栏无全局 gutter，此处补齐水平 s4，
    // 与设计稿 16+8=24 对齐（v2.11 验收修正，2026-11-28）。
    .padding({ left: Space.s4, right: Space.s4 })
    .visibility(!this.referenceOnly && this.sidebarTab === 'tags' ? Visibility.Visible : Visibility.Hidden)
  }

  /**
   * 标签行：`#` 引导符 + 标签名（超长省略）+ 行尾笔记数；触达 48vp，
   * 当前过滤项整行高亮。点按置过滤并切回文件页签；再点同一行取消过滤、
   * 留在标签页签。
   */
  @Builder
  TagRow(row: TagCountRow) {
    Row({ space: Space.s2 }) {
      Text('#')
        .fontSize(FontSize.body2)
        .fontWeight(Weight.semibold)
        .fontColor(row.tag === this.tagFilter
          ? $r('app.color.brand') : $r('app.color.text_tertiary'))
      Text(row.tag)
        .fontSize(FontSize.body2)
        .fontWeight(row.tag === this.tagFilter ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(row.tag === this.tagFilter
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(row.noteCount.toString())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .constraintSize({ minHeight: Size.touch })
    .padding({ left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.control)
    .backgroundColor(row.tag === this.tagFilter
      ? $r('app.color.brand_bg') : Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      const next: string = row.tag === this.tagFilter ? '' : row.tag;
      this.onTagFilterChange(next, next.length > 0);
      if (next.length > 0 && this.sidebarTab !== 'files') {
        this.onSidebarTabChange('files');
      }
    })
    .focusable(true)
    .accessibilityText('按标签筛选：#' + row.tag + '，' + row.noteCount.toString() + ' 篇笔记' +
      (row.tag === this.tagFilter ? '，当前筛选中' : ''))
  }
}
