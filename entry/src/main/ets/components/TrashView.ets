/**
 * TrashView.ets —— 文件侧栏底部的可展开回收站目录（v0.2 需求 1.8）。
 * 数据继续由 TrashService 按库读取；恢复由父级执行并刷新文件树。
 */
import { TrashItem, TrashService } from '../model/TrashService';
import { VaultRegistry } from '../model/VaultRegistry';
import { Space, FontSize, Size, Radius, Weight } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { noteDisplayName } from '../common/NoteDisplayName';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { KeyCode } from '@ohos.multimodalInput.keyCode';

const TRASH_VIEW_DOMAIN: number = 0x0000;
const TRASH_VIEW_TAG: string = 'TrashView';

/**
 * 回收站行的 LazyForEach 数据源（v1.0 需求 2「大目录懒加载」收口）。
 * 与 FileTreeView.TreeRowDataSource 同口径：回收站每次变化都是整表重读
 * （TrashService.list 返回全新数组），只走 onDataReloaded 整体通知，
 * 不做按索引增量维护，避开 LazyForEach 增删不同步的经典 bug（faqs-arkui-1355）。
 * dataSource 实例只创建一次，禁止重新赋值，只能通过 reload() 通知更新。
 */
class TrashRowDataSource implements IDataSource {
  private rows: TrashItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): TrashItem {
    return this.rows[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  reload(rows: TrashItem[]): void {
    this.rows = rows;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}

@Component
export struct TrashView {
  /** 当前库 id（回收站按库隔离） */
  @Prop @Watch('onVaultChanged') vaultId: string = '';
  /** 删除 / 恢复 / 撤销后由父级递增，触发重新读取 */
  @Prop @Watch('onRefresh') refreshSeq: number = 0;
  /** 「恢复」回调（父级执行 TrashService.restore 并刷新树） */
  onRestore: (relPath: string) => void = (relPath: string) => {};
  /** 「永久删除」回调（父级拉确认弹窗；确认后 TrashService.purge，不进撤销） */
  onPurge: (relPath: string) => void = (relPath: string) => {};
  /** 「预览」回调（74.3：点行主体弹只读预览；父级读取内容并打开 TrashPreviewDialog） */
  onPreview: (relPath: string) => void = (relPath: string) => {};
  /** 「清空回收站」回调（55.1：父级拉清空确认弹窗；确认后 TrashService.purgeAll，不进撤销） */
  onPurgeAll: () => void = () => {};

  @State items: TrashItem[] = [];
  @State expandedVaultIds: string[] = [];
  @State loadFailed: boolean = false;
  @State legacyMigrationFailed: boolean = false;
  /** 清空按钮悬停态（55.1：悬停 10% 危险色底，无悬停透明） */
  @State emptyHover: boolean = false;
  private reloadGeneration: number = 0;
  /** LazyForEach 数据源：实例只建一次，与 @State items 同批更新（空库/成功/失败三处都要同步）。 */
  private rowSource: TrashRowDataSource = new TrashRowDataSource();

  aboutToAppear(): void {
    void this.reload();
  }

  private onVaultChanged(): void {
    void this.reload();
  }

  private onRefresh(): void {
    void this.reload();
  }

  private async reload(): Promise<void> {
    const generation: number = ++this.reloadGeneration;
    const requestedVaultId: string = this.vaultId;
    this.loadFailed = false;
    this.legacyMigrationFailed = false;
    if (requestedVaultId.length === 0) {
      this.items = [];
      this.rowSource.reload(this.items);
      return;
    }
    const registry: VaultRegistry = VaultRegistry.get();
    let migrationFailed: boolean = false;
    try {
      await TrashService.migrateLegacyTrash(registry, requestedVaultId);
    } catch (error) {
      hilog.warn(TRASH_VIEW_DOMAIN, TRASH_VIEW_TAG, '旧回收站复制未完成，原目录保留');
      migrationFailed = true;
    }
    if (generation !== this.reloadGeneration || requestedVaultId !== this.vaultId) {
      return;
    }
    this.legacyMigrationFailed = migrationFailed;
    try {
      this.items = TrashService.list(registry, requestedVaultId);
      this.rowSource.reload(this.items);
      if (this.items.length === 0) {
        this.expandedVaultIds = this.expandedVaultIds.filter((id: string) => id !== requestedVaultId);
      }
    } catch (error) {
      hilog.warn(TRASH_VIEW_DOMAIN, TRASH_VIEW_TAG, '列回收站失败');
      this.items = [];
      this.rowSource.reload(this.items);
      this.loadFailed = true;
    }
  }

  private isExpanded(): boolean {
    return this.expandedVaultIds.indexOf(this.vaultId) >= 0;
  }

  private toggleExpanded(): void {
    const next: string[] = this.expandedVaultIds.filter((id: string) => id !== this.vaultId);
    if (!this.isExpanded()) {
      next.push(this.vaultId);
    }
    this.expandedVaultIds = next;
  }

  private onHeaderKey(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT && !this.isExpanded()) {
      this.toggleExpanded();
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT && this.isExpanded()) {
      this.toggleExpanded();
    }
  }

  private displayName(item: TrashItem): string {
    return noteDisplayName(item.name);
  }

  private originFolder(item: TrashItem): string {
    const slash: number = item.relPath.lastIndexOf('/');
    return slash >= 0 ? item.relPath.substring(0, slash) : '根目录';
  }

  private originLabel(item: TrashItem): string {
    return '原位置：' + this.vaultId + ' / ' + this.originFolder(item);
  }

  @Builder
  ItemRow(item: TrashItem) {
    Row({ space: Space.s2 }) {
      Icon('doc', 18, $r('app.color.text_tertiary'))
      Column({ space: Space.s1 }) {
        Text(this.displayName(item))
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.originLabel(item))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText(this.originLabel(item))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .focusable(true)
      .accessibilityText('预览 ' + this.displayName(item))
      .onClick((): void => { this.onPreview(item.relPath); })
      Row() {
        Icon('restore', 20, $r('app.color.brand'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .focusable(true)
      .id('trash-restore-button')
      .accessibilityText('恢复 ' + this.displayName(item) + ' 到 ' +
        this.vaultId + ' / ' + this.originFolder(item))
      .onClick((): void => { this.onRestore(item.relPath); })
      Row() {
        Icon('trash', 20, $r('app.color.danger'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .focusable(true)
      .id('trash-purge-button')
      .accessibilityText('永久删除 ' + this.displayName(item) + '，无法恢复')
      .onClick((): void => { this.onPurge(item.relPath); })
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s2, right: Space.s2 })
    .id('trash-row-' + this.vaultId + ':' + item.relPath)
  }

  build() {
    Column() {
      if (this.items.length > 0 || this.loadFailed || this.legacyMigrationFailed) {
        Row({ space: Space.s2 }) {
          // L-7/Z2：全局 @Builder 按值实参不随状态刷新，图标名必须走 if 分支，不能写成三元实参
          if (this.isExpanded()) {
            Icon('chevronDown', 14, $r('app.color.text_tertiary'))
          } else {
            Icon('chevronRight', 14, $r('app.color.text_tertiary'))
          }
          Icon('trash', 18, $r('app.color.text_tertiary'))
          Text('回收站')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
          if (this.items.length > 0) {
            Text(this.items.length.toString())
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
          }
        }
        .width('100%')
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .focusable(true)
        .id('trash-section-header')
        .onKeyEvent((event: KeyEvent): void => { this.onHeaderKey(event); })
        .onClick((): void => { this.toggleExpanded(); })

        if (this.isExpanded()) {
          if (this.loadFailed) {
            Text('回收站读取失败；内容未从回收站移除。重新打开本页后重试。')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .padding({ left: Space.s8, right: Space.s2, top: Space.s2, bottom: Space.s2 })
          } else {
            if (this.legacyMigrationFailed) {
              Text('旧回收站迁移未完成；原目录已保留。重新打开本页后可重试。')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
                .padding({ left: Space.s8, right: Space.s2, top: Space.s2, bottom: Space.s2 })
            }
            // 大目录懒加载（需求 2 收口）：回收站条目可能很多，ForEach 会一次性建完全部行；
            // 改 LazyForEach 后只构建可视窗口内的行，与文件树 / 收藏区同一套 IDataSource 口径。
            List() {
              LazyForEach(this.rowSource, (item: TrashItem) => {
                ListItem() {
                  this.ItemRow(item)
                }
              }, (item: TrashItem) => item.relPath)
            }
            .width('100%')
            .padding({ left: Space.s4 })
            .height(Math.min(this.items.length, 3) * Size.touch)
            .constraintSize({ maxHeight: Size.touch * 3 })
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
            // 回收站嵌在侧栏滚动容器里：自身先消费滚动，到边界再让父级接力，避免手势被吞。
            .nestedScroll({
              scrollForward: NestedScrollMode.SELF_FIRST,
              scrollBackward: NestedScrollMode.SELF_FIRST
            })

            // 55.1 清空入口：只在展开且有内容时出现；与列表之间一条细线，右侧恒有说明。
            if (this.items.length > 0) {
              Divider()
                .color($r('app.color.line'))
                .margin({ top: Space.s1 })
              Row({ space: Space.s2 }) {
                Text('清空回收站（' + this.items.length + '）')
                  .fontSize(FontSize.body2)
                  .fontWeight(Weight.medium)
                  .fontColor($r('app.color.danger'))
                  .height(Size.touch)
                  .padding({ left: Space.s3, right: Space.s3 })
                  .textAlign(TextAlign.Center)
                  .borderRadius(Radius.full)
                  .backgroundColor(this.emptyHover ? $r('app.color.danger_bg') : Color.Transparent)
                  .focusable(true)
                  .id('trash-empty-button')
                  .accessibilityText('清空回收站，永久删除 ' + this.items.length + ' 篇笔记')
                  .onClick((): void => { this.onPurgeAll(); })
                  .onHover((isHover: boolean): void => { this.emptyHover = isHover; })
                Text('永久删除，无法恢复')
                  .fontSize(FontSize.caption)
                  .fontColor($r('app.color.text_tertiary'))
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
        }
      }
    }
    .width('100%')
  }
}
