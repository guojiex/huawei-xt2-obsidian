/**
 * VaultManagerView.ets —— 库管理视图（原型 vaultsView 结构，v0.2 §3.5 token 化）
 *
 * 以内容区整体替换形态挂载在 Index 内容区（T013 接线）。
 * 返回走 Index 顶栏返回箭头（2.7 硬要求，2.7c 起本组件不再自带返回入口）。
 * 卡片列表：当前库高亮；每卡「设为当前 / 改名 / 删除或解除关联」。
 * v1.5：本地目录库与沙箱库并列显示；「导入库」入口由 Index 拉起统一来源对话框。
 *
 * 视觉：v2.92 92.1–92.4 对齐原型 vault manager：内容区限宽 660vp、s6 留白；
 * 卡片路径/类型/篇数说明、状态纯文字、操作按钮换行、云入口图标与单行摘要。
 */
import { LengthMetrics } from '@kit.ArkUI';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { VaultEntry } from '../model/Vault';
import { Space, Radius, Shadow, FontSize, Size, Weight, Interaction } from '../common/Tokens';
import { CloudPillTone } from '../model/CloudUiText';
import { Icon } from '../common/Icons';
import { FocusRequest } from '../common/FocusRequest';
import { vaultManagerMeta } from '../model/VaultManagerText';
import { VaultManagerActions, VaultMenuAction } from '../model/VaultManagerActions';
import {
  MIGRATION_TO_CLOUD,
  migrationEntryAvailability
} from '../model/VaultMigration';

// 数据形态权威定义在 model 层（AGENTS.md 代码风格第 2 条）；ArkTS 的
// export-from 不会把名字引入本地作用域，故 import 与 re-export 各写一条，
// re-export 保持既有组件 import 路径可用。
import { VaultManagerShareSummary } from '../model/VaultManagerSummaries';
export { VaultManagerShareSummary };

/** 库卡片操作按钮：继承 body 14px，48vp 触控高度、10vp 圆角、--nav 底（原型 button 规则）。 */
@Extend(Text)
function actionBtn(tone: ResourceColor) {
  .fontSize(FontSize.body2)
  .fontColor(tone)
  .height(Size.buttonH)
  .padding({ left: Space.s4, right: Space.s4 })
  .textAlign(TextAlign.Center)
  .borderRadius(Radius.control)
  .backgroundColor($r('app.color.bg_navigation'))
}

/** 云空间入口卡 pill 的 token 配色（设计 §6：灰 / 蓝 / 红，与 CloudSyncPage 同源语义）。 */
function cloudEntryPillBg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand_bg_solid');
  }
  if (tone === 'danger') {
    return $r('app.color.danger_bg');
  }
  return $r('app.color.bg_navigation');
}

function cloudEntryPillFg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand');
  }
  if (tone === 'danger') {
    return $r('app.color.danger');
  }
  return $r('app.color.text_tertiary');
}

@Component
export struct VaultManagerView {
  /** 库列表（与 Index @State 双向绑定，CRUD 后由 Index 刷新） */
  @Link vaults: VaultEntry[];
  /** 当前库 id（高亮用） */
  @Prop currentVaultId: string = '';
  @Prop shareSummaries: VaultManagerShareSummary[] = [];
  // v1.57 57.2：导航条避让高度 px（EntryAbility avoidAreaChange 发布，页面侧换算）
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;
  onSetCurrent: (id: string) => void = (id: string) => {};
  onShare: (id: string, focusId: string) => void = (id: string, focusId: string) => {};
  onRename: (id: string) => void = (id: string) => {};
  onDelete: (id: string) => void = (id: string) => {};
  onDowngrade: (id: string) => void = (id: string) => {};
  onUpgrade: (id: string) => void = (id: string) => {};
  onCreate: () => void = () => {};
  onImportVault: () => void = () => {};

  // v2.38 38.4：华为云空间入口卡（仅特性开关打开时 Index 传 visible=true 才渲染，关闭态零入口）。
  @Prop cloudEntryVisible: boolean = false;
  @Prop cloudPillText: string = '';
  @Prop cloudPillTone: CloudPillTone = 'neutral';
  @Prop cloudEntrySummary: string = '';
  onOpenCloudSync: () => void = () => {};
  // v2.93：迁移入口只在云空间特性开启且云状态就绪时出现；Git 库须先转本地库。
  @Prop cloudFeatureEnabled: boolean = false;
  @Prop cloudStateReady: boolean = false;
  @Prop migrationPendingIds: string[] = [];
  @Prop migrationPendingDirections: string[] = [];
  onMigrate: (id: string) => void = (id: string) => {};
  /** v2.83：当前打开「更多」菜单的库 id（同一时刻只开一张卡片）。 */
  @State openMenuVaultId: string = '';
  @State menuHoveredAction: string = '';

  private migrationDirection(v: VaultEntry): string {
    const rootKind: string = v.rootKind !== undefined ? v.rootKind : 'sandbox';
    return migrationEntryAvailability(rootKind, v.type, this.cloudFeatureEnabled, this.cloudStateReady).direction;
  }

  private pendingMigrationDirection(v: VaultEntry): string {
    for (let i: number = 0; i < this.migrationPendingIds.length; i++) {
      if (this.migrationPendingIds[i] === v.id) {
        return i < this.migrationPendingDirections.length ? this.migrationPendingDirections[i] : '';
      }
    }
    return '';
  }

  private migrationLabel(v: VaultEntry): string {
    if (this.pendingMigrationDirection(v).length > 0) {
      return '继续迁移';
    }
    return this.migrationDirection(v) === MIGRATION_TO_CLOUD ? '迁到云空间' : '迁回本机';
  }

  private canMigrate(v: VaultEntry): boolean {
    if (!this.cloudFeatureEnabled || !this.cloudStateReady) {
      return false;
    }
    return this.pendingMigrationDirection(v).length > 0 || this.migrationDirection(v) !== 'none';
  }

  private vaultHasNoNotes(vaultId: string): boolean {
    for (let i: number = 0; i < this.shareSummaries.length; i++) {
      if (this.shareSummaries[i].vaultId === vaultId) {
        return this.shareSummaries[i].noteCount === 0;
      }
    }
    return false;
  }

  private vaultNoteCount(vaultId: string): number {
    for (let i: number = 0; i < this.shareSummaries.length; i++) {
      if (this.shareSummaries[i].vaultId === vaultId) {
        return this.shareSummaries[i].noteCount;
      }
    }
    return -1;
  }

  /** v1.57 57.2：导航条避让高度 vp（页面侧 px2vp，禁止硬编码，qa/2026-11-13 手势条问答）。 */
  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  /** v2.83：卡片「更多」菜单项（门控 / 顺序 / 色调由纯函数给出）。 */
  private menuActions(v: VaultEntry): VaultMenuAction[] {
    return VaultManagerActions.menuActions(v, this.canMigrate(v), this.migrationLabel(v));
  }

  private menuTextColor(tone: string): ResourceColor {
    if (tone === 'danger') {
      return $r('app.color.danger');
    }
    if (tone === 'brand') {
      return $r('app.color.brand');
    }
    return $r('app.color.text_primary');
  }

  private dismissMoreMenu(): void {
    this.openMenuVaultId = '';
    this.menuHoveredAction = '';
  }

  private closeMoreMenu(focusVaultId: string = ''): void {
    const previous: string = this.openMenuVaultId;
    this.openMenuVaultId = '';
    this.menuHoveredAction = '';
    const focusId: string = focusVaultId.length > 0 ? focusVaultId : previous;
    if (focusId.length > 0) {
      FocusRequest.safely(this.getUIContext(), 'vault-manager-more-' + focusId);
    }
  }

  /** 菜单项选择：先关菜单并准备焦点回「更多」，再调用既有回调（确认框与结果不变）。 */
  private runMenuAction(v: VaultEntry, action: VaultMenuAction): void {
    this.openMenuVaultId = '';
    this.menuHoveredAction = '';
    FocusRequest.safely(this.getUIContext(), 'vault-manager-more-' + v.id);
    if (action.kind === 'migrate') {
      this.onMigrate(v.id);
    } else if (action.kind === 'downgrade') {
      this.onDowngrade(v.id);
    } else if (action.kind === 'upgrade') {
      this.onUpgrade(v.id);
    } else if (action.kind === 'delete') {
      this.onDelete(v.id);
    }
  }

  /**
   * v2.38 38.4：库管理页顶部「华为云空间」入口卡（设计 §2，在新建操作区之前）。
   * 与 CloudSyncPage 共享 Index 装配的同一份快照，四态摘要永远同源；关闭态不渲染整块。
   */
  @Builder
  CloudEntryCard() {
    Row({ space: Space.s3 }) {
      Stack() {
        Icon('cloud', Space.s5, $r('app.color.text_tertiary'), 1.7)
      }
      .width(Space.s10)
      .height(Space.s10)
      .borderRadius(Radius.full)
      .backgroundColor($r('app.color.bg_navigation'))
      Column() {
        Text('华为云空间')
          .fontSize(FontSize.body1)
          .fontWeight(Weight.bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text(this.cloudEntrySummary)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: Space.s1 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.cloudPillText)
        .fontSize(FontSize.caption)
        .fontColor(cloudEntryPillFg(this.cloudPillTone))
        .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor(cloudEntryPillBg(this.cloudPillTone))
      Icon('chevronRight', Space.s5, $r('app.color.text_tertiary'), 1.7)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .margin({ top: Space.s4 })
    .id('vault-manager-cloud-entry')
    .onClick(() => {
      this.onOpenCloudSync();
    })
  }

  /**
   * v2.83：库卡片「更多」弹出菜单（沿用 PaneMoreMenu / VaultSidebar 的 bindPopup 写法：
   * 272vp 定宽、悬停态、可聚焦项、Esc 关闭并归还焦点；不新增菜单组件或状态机制）。
   */
  @Builder
  VaultMoreMenu(v: VaultEntry) {
    Column() {
      ForEach(this.menuActions(v), (item: VaultMenuAction) => {
        if (item.kind === 'separator') {
          Column()
            .width('100%')
            .height(1)
            .backgroundColor($r('app.color.line'))
            .margin({ top: Space.s1, bottom: Space.s1 })
        } else {
          Row({ space: Space.s3 }) {
            Text(item.label)
              .fontSize(FontSize.body1)
              .fontColor(this.menuTextColor(item.tone))
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .height(Size.touch)
          .padding({ left: Space.s3, right: Space.s3 })
          .borderRadius(Radius.control)
          .backgroundColor(this.menuHoveredAction === v.id + '|' + item.kind
            ? $r('app.color.bg_secondary') : Color.Transparent)
          .focusable(true)
          .id(item.id)
          .accessibilityText(item.label)
          .onHover((isHover: boolean): void => {
            this.menuHoveredAction = isHover ? v.id + '|' + item.kind : '';
          })
          .onClick((): void => {
            this.runMenuAction(v, item);
          })
          .onKeyEvent((event: KeyEvent): boolean => {
            if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ENTER) {
              this.runMenuAction(v, item);
              return true;
            }
            return false;
          })
        }
      }, (item: VaultMenuAction): string => v.id + '|' + item.kind + '|' + item.label)
    }
    .width(Space.s16 * 4.25)
    .padding({ top: Space.s1, bottom: Space.s1, left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.menu)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 8 })
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.closeMoreMenu(v.id);
        return true;
      }
      return false;
    })
  }

  build() {
    Scroll() {
      Column() {
        // 返回入口已删（2.7c）；标题「笔记库」只保留在顶栏（2.7b）。
        Column() {
          Text('新建空白笔记库，或关联已有本地目录；各库独立管理。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')

          // v2.38 38.4：云空间入口卡放在库卡列表与新建操作区之前（设计 §2）；关闭态整块不渲染。
          if (this.cloudEntryVisible) {
            this.CloudEntryCard()
          }

          // 库卡片列表（当前库高亮，照原型 vcard）
          Column({ space: Space.s3 }) {
            if (this.vaults.length === 0) {
              Text('暂无知识库。创建一个本地笔记库后即可开始记录。')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_tertiary'))
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding(Space.s4)
                .borderRadius(Radius.control)
                .border({ width: 1, color: $r('app.color.line'), style: BorderStyle.Dashed })
            }
            ForEach(this.vaults, (v: VaultEntry) => {
              Column() {
                Row({ space: Space.s3 }) {
                  Column() {
                    Text(v.id)
                      .fontSize(FontSize.body2)
                      .fontWeight(Weight.semibold)
                      .fontColor($r('app.color.text_primary'))
                      .width('100%')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(vaultManagerMeta(v, this.vaultNoteCount(v.id)))
                      .fontSize(FontSize.caption)
                      .fontColor($r('app.color.text_tertiary'))
                      .width('100%')
                      .margin({ top: Space.s1 })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  if (v.id === this.currentVaultId) {
                    Text('当前')
                      .fontSize(FontSize.caption)
                      .fontColor($r('app.color.brand'))
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)

                // v2.83 操作行：常用三项（设为当前 / 分享 / 改名）+「更多」；
                // 停止同步 / 恢复同步 / 迁移 / 删除（解除关联）收进更多菜单。
                Flex({
                  wrap: FlexWrap.Wrap,
                  space: { main: LengthMetrics.vp(Space.s2), cross: LengthMetrics.vp(Space.s2) }
                }) {
                  if (VaultManagerActions.showsSetCurrent(v.id === this.currentVaultId)) {
                    Text('设为当前')
                      .actionBtn($r('app.color.text_primary'))
                      .onClick(() => {
                        this.dismissMoreMenu();
                        this.onSetCurrent(v.id);
                      })
                  }
                  Text('分享')
                    .actionBtn($r('app.color.text_primary'))
                    .enabled(!this.vaultHasNoNotes(v.id))
                    .focusable(!this.vaultHasNoNotes(v.id))
                    .opacity(this.vaultHasNoNotes(v.id) ? Interaction.disabledOpacity : 1)
                    .id('vault-manager-share-' + v.id)
                    .accessibilityText(this.vaultHasNoNotes(v.id)
                      ? '分享知识库，已禁用，这个库还没有笔记' : '分享知识库')
                    .onClick(() => {
                      this.dismissMoreMenu();
                      this.onShare(v.id, 'vault-manager-share-' + v.id);
                    })
                  Text('改名')
                    .actionBtn($r('app.color.text_primary'))
                    .onClick(() => {
                      this.dismissMoreMenu();
                      this.onRename(v.id);
                    })
                  if (this.menuActions(v).length > 0) {
                    Text('更多')
                      .actionBtn($r('app.color.text_primary'))
                      .focusable(true)
                      .id('vault-manager-more-' + v.id)
                      .accessibilityText('更多操作：' + v.id)
                      .accessibilityTextHint(this.openMenuVaultId === v.id ? '收起操作菜单' : '展开操作菜单')
                      .bindPopup(this.openMenuVaultId === v.id, {
                        builder: this.VaultMoreMenu(v),
                        placement: Placement.BottomRight,
                        enableArrow: false,
                        offset: { x: 0, y: Space.s1 },
                        mask: false,
                        autoCancel: true,
                        popupColor: Color.Transparent,
                        onStateChange: (event: PopupStateChangeParam): void => {
                          if (event.isVisible !== (this.openMenuVaultId === v.id)) {
                            this.openMenuVaultId = event.isVisible ? v.id : '';
                            if (!event.isVisible) {
                              this.menuHoveredAction = '';
                            }
                          }
                        },
                        onWillDismiss: (action: DismissPopupAction): void => {
                          action.dismiss();
                          this.dismissMoreMenu();
                          FocusRequest.safely(this.getUIContext(), 'vault-manager-more-' + v.id);
                        }
                      })
                      .onClick(() => {
                        this.openMenuVaultId = this.openMenuVaultId === v.id ? '' : v.id;
                        this.menuHoveredAction = '';
                      })
                  }
                }
                .width('100%')
                .margin({ top: Space.s3 })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(Space.s4)
              .borderRadius(Radius.card)
              .border({
                width: 1,
                color: v.id === this.currentVaultId
                  ? $r('app.color.brand') : $r('app.color.line')
              })
              .backgroundColor(v.id === this.currentVaultId
                ? $r('app.color.brand_bg_solid') : $r('app.color.bg_card'))
            }, (v: VaultEntry) => v.id)
          }
          .width('100%')
          .margin({ top: Space.s4, bottom: Space.s4 })

          // 本地库新建与两种来源统一导入入口
          // v1.32 32.10：底部两键等宽并排——「＋ 新建笔记库」主按钮（brand 底 / on_brand 字）、
          // 「＋ 导入库」次按钮（--nav 底 / --ink 字），pill 圆角、weight 500（原型 .vault-manager-actions）
          Row({ space: Space.s3 }) {
            Text('＋ 新建笔记库')
              .fontSize(FontSize.body1)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_brand'))
              .layoutWeight(1)
              .height(Size.itemH)
              .textAlign(TextAlign.Center)
              .borderRadius(Radius.full)
              .backgroundColor($r('app.color.brand'))
              .focusable(true)
              .onClick(() => {
                this.onCreate();
              })
            Text('＋ 导入库')
              .fontSize(FontSize.body1)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
              .height(Size.itemH)
              .textAlign(TextAlign.Center)
              .borderRadius(Radius.full)
              .backgroundColor($r('app.color.bg_navigation'))
              .focusable(true)
              .id('vault-manager-import-button')
              .onClick(() => { this.onImportVault(); })
          }
          .width('100%')
        }
        // v2.92 92.1：库管理内容区对齐原型 --reading-width 660vp，居中。
        .width('100%')
        .constraintSize({ maxWidth: Size.vaultManagerContentW })
      }
      .width('100%')
      .padding({
        left: Space.s6, right: Space.s6,
        top: Space.s6, bottom: Space.s6 + this.navClearanceVp()
      })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor($r('app.color.bg_page'))
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
