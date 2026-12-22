/**
 * VaultManagerView.ets —— 库管理视图（原型 vaultsView 结构，v0.2 §3.5 token 化）
 *
 * 以内容区整体替换形态挂载在 Index 内容区（T013 接线）。
 * 返回走 Index 顶栏返回箭头（2.7 硬要求，2.7c 起本组件不再自带返回入口）。
 * 卡片列表：当前库高亮；每卡「设为当前 / 改名 / 删除或解除关联」。
 * v1.5：本地目录库与沙箱库并列显示；「导入库」入口由 Index 拉起统一来源对话框。
 *
 * 视觉：token 化 + **内容页限宽 760vp 居中**（需求 4.9 —— 三屏 1061vp 下不把设置项拉成一整行）。
 */
import { VaultEntry } from '../model/Vault';
import { Space, Radius, FontSize, Size, Weight } from '../common/Tokens';
import { pageGutter } from '../model/PageGutter';
import { cloudVaultTag, cloudVaultSubtitle, CloudPillTone } from '../model/CloudUiText';
import { MIGRATION_TO_CLOUD, migrationEntryAvailability } from '../model/VaultMigration';

// 数据形态权威定义在 model 层（AGENTS.md 代码风格第 2 条）；ArkTS 的
// export-from 不会把名字引入本地作用域，故 import 与 re-export 各写一条，
// re-export 保持既有组件 import 路径可用。
import { VaultManagerShareSummary } from '../model/VaultManagerSummaries';
export { VaultManagerShareSummary };

/** 小操作按钮的统一样式参数（高度 40 = 可点但有分量，圆角 control） */
@Extend(Text)
function actionBtn(tone: ResourceColor) {
  .fontSize(FontSize.body3)
  .fontColor(tone)
  .height(Size.buttonH)
  .padding({ left: Space.s3, right: Space.s3 })
  .textAlign(TextAlign.Center)
  .borderRadius(Radius.control)
  .backgroundColor($r('app.color.bg_secondary'))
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
  // 一多缩进：断点与窗口高度由 AppStorage 提供，避免为组件再加一层窗口监听
  @StorageProp('breakpoint') breakpoint: string = 'sm';
  @StorageProp('windowHeightVp') windowHeightVp: number = 0;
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

  /** v1.57 57.2：导航条避让高度 vp（页面侧 px2vp，禁止硬编码，qa/2026-11-13 手势条问答）。 */
  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  /** 页面级左右留白随断点放大：窄屏沿用 s5，md 24vp，lg 32vp。 */
  private contentGutter(): number {
    return pageGutter(this.breakpoint, this.windowHeightVp, Space.s5);
  }

  @Builder
  Tag(text: string, active: boolean) {
    Text(text)
      .fontSize(FontSize.caption)
      .fontColor(active ? $r('app.color.brand') : $r('app.color.text_tertiary'))
      .padding({ left: Space.s2, right: Space.s2 })
      .borderRadius(Radius.chip)
      .border({ width: 1, color: active ? $r('app.color.brand') : $r('app.color.line') })
  }

  /**
   * v2.38 38.4：库管理页顶部「华为云空间」入口卡（设计 §2，在新建操作区之前）。
   * 与 CloudSyncPage 共享 Index 装配的同一份快照，四态摘要永远同源；关闭态不渲染整块。
   */
  @Builder
  CloudEntryCard() {
    Row({ space: Space.s3 }) {
      Column() {
        Text('华为云空间')
          .fontSize(FontSize.body1)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text(this.cloudEntrySummary)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .margin({ top: Space.s1 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text(this.cloudPillText)
        .fontSize(FontSize.caption)
        .fontWeight(Weight.medium)
        .fontColor(cloudEntryPillFg(this.cloudPillTone))
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor(cloudEntryPillBg(this.cloudPillTone))
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .margin({ bottom: Space.s4 })
    .id('vault-manager-cloud-entry')
    .onClick(() => {
      this.onOpenCloudSync();
    })
  }

  build() {
    Scroll() {
      Column() {
        // 返回入口已删（2.7c）；标题「笔记库」只保留在顶栏（2.7b）。
        Column() {
          Text('每个库在应用中独立管理')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .margin({ bottom: Space.s4 })

          // v2.38 38.4：云空间入口卡放在库卡列表与新建操作区之前（设计 §2）；关闭态整块不渲染。
          if (this.cloudEntryVisible) {
            this.CloudEntryCard()
          }

          // 库卡片列表（当前库高亮，照原型 vcard）
          Column({ space: Space.s3 }) {
            ForEach(this.vaults, (v: VaultEntry) => {
              Column() {
                Row({ space: Space.s2 }) {
                  Text(v.id)
                    .fontSize(FontSize.body1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  this.Tag(cloudVaultTag(v),
                    v.rootKind === 'external' || v.type !== 'git')
                  if (v.id === this.currentVaultId) {
                    this.Tag('当前', false)
                  }
                }
                .width('100%')

                Text(cloudVaultSubtitle(v))
                  .fontSize(FontSize.body3)
                  .fontColor($r('app.color.text_tertiary'))
                  .width('100%')
                  .margin({ top: Space.s1 })

                // 操作行：设为当前（非当前库才有）/ 分享 / 改名 / 删除
                Row({ space: Space.s2 }) {
                  if (v.id !== this.currentVaultId) {
                    Text('设为当前')
                      .actionBtn($r('app.color.text_primary'))
                      .onClick(() => {
                        this.onSetCurrent(v.id);
                      })
                  }
                  Text('分享')
                    .actionBtn(this.vaultHasNoNotes(v.id)
                      ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
                    .padding({ left: Space.s2, right: Space.s2 })
                    .enabled(!this.vaultHasNoNotes(v.id))
                    .focusable(!this.vaultHasNoNotes(v.id))
                    .id('vault-manager-share-' + v.id)
                    .accessibilityText(this.vaultHasNoNotes(v.id)
                      ? '分享知识库，已禁用，这个库还没有笔记' : '分享知识库')
                    .onClick(() => {
                      this.onShare(v.id, 'vault-manager-share-' + v.id);
                    })
                  Text('改名')
                    .actionBtn($r('app.color.text_primary'))
                    .onClick(() => {
                      this.onRename(v.id);
                    })
                  if (v.type === 'git' && v.rootKind !== 'external') {
                    Text('转为本地库')
                      .actionBtn($r('app.color.text_primary'))
                      .id('vault-manager-downgrade-' + v.id)
                      .onClick(() => {
                        this.onDowngrade(v.id);
                      })
                  }
                  if (v.type === 'local' && v.remote !== undefined && v.rootKind !== 'external') {
                    Text('升回 Git 库')
                      .actionBtn($r('app.color.text_primary'))
                      .id('vault-manager-upgrade-' + v.id)
                      .onClick(() => {
                        this.onUpgrade(v.id);
                      })
                  }
                  if (this.canMigrate(v)) {
                    Text(this.migrationLabel(v))
                      .actionBtn($r('app.color.brand'))
                      .id('vault-manager-migrate-' + v.id)
                      .onClick(() => {
                        this.onMigrate(v.id);
                      })
                  }
                  Text(v.rootKind === 'external' ? '解除关联' : '删除')
                    .actionBtn(v.rootKind === 'external'
                      ? $r('app.color.text_primary') : $r('app.color.danger'))
                    .backgroundColor(v.rootKind === 'external'
                      ? $r('app.color.bg_secondary') : $r('app.color.danger_bg'))
                    .id('vault-manager-delete-' + v.id)
                    .onClick(() => {
                      this.onDelete(v.id);
                    })
                }
                .width('100%')
                .margin({ top: Space.s3 })
                if (this.vaultHasNoNotes(v.id)) {
                  Text('这个库还没有笔记')
                    .fontSize(FontSize.caption)
                    .fontColor($r('app.color.text_tertiary'))
                    .width('100%')
                    .margin({ top: Space.s1 })
                }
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
          .margin({ bottom: Space.s4 })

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

          // 解除关联只移除 App 记录，外部目录和原文件保留
          Column({ space: Space.s1 }) {
            Text('本地库改名会改 vaults/ 目录名；外部库改名只改 App 内显示名称。')
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_tertiary'))
            Text('删除本地库会清除其内容；解除外部目录关联会保留原目录与文件。')
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_tertiary'))
            Text('Git 库可转为本地库；转后不再同步，也可选择同时删除本地 Git 历史。')
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_tertiary'))
            Text('降级时保留的远端配置让本地库可随时升回 Git 库，恢复同步入口与远端链接分享。')
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_tertiary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(Space.s4)
          .borderRadius(Radius.card)
          .backgroundColor($r('app.color.bg_secondary'))
          .margin({ top: Space.s4 })
        }
        // 需求 4.9：内容页限宽 760vp 居中
        .width('100%')
        .constraintSize({ maxWidth: Size.contentMaxW })
      }
      .width('100%')
      .padding({
        left: this.contentGutter(), right: this.contentGutter(),
        top: Space.s5, bottom: Space.s8 + this.navClearanceVp()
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
