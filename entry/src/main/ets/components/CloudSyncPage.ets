/**
 * CloudSyncPage.ets —— 华为云空间同步全屏页（v2.38 需求 38.4，对齐 v1.99 设计）
 *
 * 设计真源：docs/prototype/v2/云空间同步设计.md（单列滚动流：状态卡 / 云空间库列表卡 /
 * 使用注意卡）。本组件是**纯渲染组件**：状态快照、云库列表、回调全部由 Index 装配层
 * 经 @Prop / 函数属性注入，自身不 new CloudSyncService、不碰 @kit —— 服务装配与特性
 * 门控都收口在 Index（CloudFeature 的开关条件只允许出现在装配 / 路由 / 入口可见性）。
 *
 * 文案与视觉语义全部来自 model/CloudUiText.ets（可 node vm 单测），本组件只把
 * CloudPillTone / CloudCardIcon 映射成 token 颜色与已核实的 Symbol 图标（硬约束 17/18）。
 *
 * 隐私（硬约束 16）：只展示库级元数据（库名 / 数量 / 时间），不接触笔记正文。
 * 原型 §5 的演示脚注与状态演示按钮是原型专属，禁止移植到 App。
 */
import { CloudSyncSnapshot } from '../model/CloudSyncState';
import {
  buildCloudStateCard,
  CLOUD_GUIDE_STEPS,
  CLOUD_NOTICE_LINES,
  CLOUD_SCOPE_TITLE,
  CLOUD_SCOPE_SYNC_HEAD,
  CLOUD_SCOPE_SYNC_LINES,
  CLOUD_SCOPE_LOCAL_HEAD,
  CLOUD_SCOPE_LOCAL_LINES,
  CLOUD_SCOPE_FOOTNOTE,
  CloudPillTone,
  CloudCardIcon,
  cloudPillText,
  cloudPillTone
} from '../model/CloudUiText';
import { CLOUD_OPEN_SYSTEM_SETTINGS_LABEL } from '../model/CloudSystemSettings';
import { Space, Radius, FontSize, Size, Weight } from '../common/Tokens';
// 注：本文件只用 Icons.ets SYMBOLS 表已核实的 checkmark / arrow_2_circlepath 两个 sys.symbol
// （硬约束 18），未核实的 cloud 字形用自绘文字兜底，不凭记忆写资源 id。
import { pageGutter } from '../model/PageGutter';

// 数据形态权威定义在 model 层（AGENTS.md 代码风格第 2 条）；ArkTS 的
// export-from 不会把名字引入本地作用域，故 import 与 re-export 各写一条，
// re-export 保持既有组件 import 路径可用。
import { CloudVaultRow } from '../model/VaultManagerSummaries';
export { CloudVaultRow };

/** pill 视觉语义 → token 颜色（设计 §6：未开启灰 / 已连接·同步中蓝 / 失败红）。 */
function cloudPillBg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand_bg_solid');
  }
  if (tone === 'danger') {
    return $r('app.color.danger_bg');
  }
  return $r('app.color.bg_navigation');
}

function cloudPillFg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand');
  }
  if (tone === 'danger') {
    return $r('app.color.danger');
  }
  return $r('app.color.text_tertiary');
}

/** 状态卡左侧图标：只用已核实 Symbol（sync/check），失败与未开启用自绘圆底文字兜底。 */
@Component
struct CloudStateGlyph {
  @Prop icon: CloudCardIcon = 'idle';

  build() {
    Stack() {
      if (this.icon === 'connected') {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(FontSize.s3)
          .fontColor([$r('app.color.brand')])
      } else if (this.icon === 'syncing') {
        SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
          .fontSize(FontSize.s3)
          .fontColor([$r('app.color.brand')])
      } else if (this.icon === 'failed') {
        Text('!')
          .fontSize(FontSize.s3)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.danger'))
      } else {
        // 硬约束 18：cloud 字形未按 J-2 流程核实前不用 sys.symbol.*，用自绘圆底文字兜底。
        Text('☁')
          .fontSize(FontSize.s3)
          .fontColor($r('app.color.text_tertiary'))
      }
    }
    .width(Space.s10)
    .height(Space.s10)
    .borderRadius(Radius.full)
    .backgroundColor(this.icon === 'failed'
      ? $r('app.color.danger_bg') : $r('app.color.brand_bg_solid'))
    .alignContent(Alignment.Center)
  }
}

@Component
export struct CloudSyncPage {
  /** 服务当前四态快照（Index 持有的 @State 副本，triggerSync 后回灌刷新）。 */
  @Prop snapshot: CloudSyncSnapshot = {
    status: 'disabled', lastSuccessAt: 0, lastErrorCode: 0, successCount: 0
  };
  /** 已登记的云空间库（装配层过滤 + 计数后给）。 */
  @Prop cloudVaults: CloudVaultRow[] = [];
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @StorageProp('navIndicatorHeightPx') navIndicatorHeightPx: number = 0;
  @StorageProp('breakpoint') breakpoint: string = 'sm';
  /** 「立即同步 / 重试 / 重新检测」：服务节流封装在 Index，组件只发意图。 */
  onTriggerSync: () => void = () => {};
  /** 「新建云空间库」：关闭本页 → 库管理 → 新建对话框并预选云空间（设计 §3）。 */
  onCreateCloudVault: () => void = () => {};
  /**
   * 未开启态「去系统云空间开启」：装配层按 deeplink → 云空间 App → 系统设置降级链跳转
   * （用户 m07424：打开应用内开关后必须主动带路到系统侧开关）。
   */
  onOpenSystemCloudSettings: () => void = () => {};

  private navClearanceVp(): number {
    return px2vp(Math.max(0, this.navIndicatorHeightPx));
  }

  private contentGutter(): number {
    return pageGutter(this.breakpoint, this.windowHeightVp, Space.s5);
  }

  @Builder
  StatePill(text: string, tone: CloudPillTone) {
    Text(text)
      .fontSize(FontSize.caption)
      .fontWeight(Weight.medium)
      .fontColor(cloudPillFg(tone))
      .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
      .borderRadius(Radius.full)
      .backgroundColor(cloudPillBg(tone))
  }

  @Builder
  StateCard() {
    Column() {
      Row({ space: Space.s3 }) {
        CloudStateGlyph({ icon: buildCloudStateCard(this.snapshot, this.cloudVaults.length).icon })
        Column() {
          Text(buildCloudStateCard(this.snapshot, this.cloudVaults.length).title)
            .fontSize(FontSize.body1)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text(buildCloudStateCard(this.snapshot, this.cloudVaults.length).body)
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .margin({ top: Space.s1 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        this.StatePill(
          cloudPillText(this.snapshot.status),
          cloudPillTone(this.snapshot.status))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (buildCloudStateCard(this.snapshot, this.cloudVaults.length).showGuide) {
        Column({ space: Space.s2 }) {
          ForEach(CLOUD_GUIDE_STEPS, (step: string, index: number) => {
            Row({ space: Space.s3 }) {
              Stack() {
                Text((index + 1).toString())
                  .fontSize(FontSize.caption)
                  .fontWeight(Weight.semibold)
                  .fontColor($r('app.color.brand'))
              }
              .width(Space.s6)
              .height(Space.s6)
              .borderRadius(Radius.full)
              .backgroundColor($r('app.color.brand_bg_solid'))
              .alignContent(Alignment.Center)
              Text(step)
                .fontSize(FontSize.body3)
                .fontColor($r('app.color.text_secondary'))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (step: string) => step)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ top: Space.s4 })
      }

      Text(buildCloudStateCard(this.snapshot, this.cloudVaults.length).primaryLabel)
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor(buildCloudStateCard(this.snapshot, this.cloudVaults.length).primaryDisabled
          ? $r('app.color.text_disabled') : $r('app.color.on_brand'))
        .height(Size.buttonH)
        .width('100%')
        .textAlign(TextAlign.Center)
        .borderRadius(Radius.full)
        .backgroundColor(buildCloudStateCard(this.snapshot, this.cloudVaults.length).primaryDisabled
          ? $r('app.color.bg_navigation') : $r('app.color.brand'))
        .margin({ top: Space.s4 })
        .enabled(!buildCloudStateCard(this.snapshot, this.cloudVaults.length).primaryDisabled)
        .onClick(() => {
          this.onTriggerSync();
        })
      if (buildCloudStateCard(this.snapshot, this.cloudVaults.length).showGuide) {
        // 未开启态次按钮：直接带去系统云空间开系统侧开关（用户 m07424），与三步引导并列
        Text(CLOUD_OPEN_SYSTEM_SETTINGS_LABEL)
          .fontSize(FontSize.body2)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.brand'))
          .height(Size.buttonH)
          .width('100%')
          .textAlign(TextAlign.Center)
          .borderRadius(Radius.full)
          .border({ width: 1, color: $r('app.color.brand') })
          .backgroundColor($r('app.color.bg_card'))
          .margin({ top: Space.s3 })
          .id('cloud-open-system-settings')
          .onClick(() => {
            this.onOpenSystemCloudSettings();
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /**
   * 同步范围一组（小标题 + 条目列表）。headColor 区分「上云（品牌蓝）/ 仅本机（弱化灰）」，
   * 颜色全部走资源 token（硬约束 17），组件不散写 hex。
   */
  @Builder
  ScopeGroup(head: string, lines: string[], headColor: ResourceColor, marker: string) {
    Text(head)
      .fontSize(FontSize.body3)
      .fontWeight(Weight.medium)
      .fontColor(headColor)
      .width('100%')
      .margin({ top: Space.s2, bottom: Space.s1 })
    ForEach(lines, (line: string) => {
      Row({ space: Space.s2 }) {
        Text(marker)
          .fontSize(FontSize.body3)
          .fontColor(headColor)
        Text(line)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }, (line: string) => line)
  }

  /**
   * 同步范围卡（用户 m07708：文案必须说清到底同步什么）。恒定展示、与四态无关——
   * 未开启态也让用户在打开前就知道上云边界。条目只描述数据类别，不含笔记内容（硬约束 16）。
   */
  @Builder
  ScopeCard() {
    Column({ space: Space.s1 }) {
      Text(CLOUD_SCOPE_TITLE)
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ bottom: Space.s1 })
      this.ScopeGroup(CLOUD_SCOPE_SYNC_HEAD, CLOUD_SCOPE_SYNC_LINES,
        $r('app.color.brand'), '↑')
      this.ScopeGroup(CLOUD_SCOPE_LOCAL_HEAD, CLOUD_SCOPE_LOCAL_LINES,
        $r('app.color.text_tertiary'), '—')
      Text(CLOUD_SCOPE_FOOTNOTE)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ top: Space.s2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_secondary'))
  }

  @Builder
  VaultListCard() {
    Column() {
      Text('云空间库 · ' + this.cloudVaults.length.toString() + ' 个')
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ bottom: Space.s3 })

      if (this.cloudVaults.length === 0) {
        Text('还没有云空间库')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .margin({ bottom: Space.s3 })
      } else {
        Column({ space: Space.s3 }) {
          ForEach(this.cloudVaults, (row: CloudVaultRow) => {
            Row() {
              Text(row.id)
                .fontSize(FontSize.body2)
                .fontColor($r('app.color.text_primary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text('cloud/' + row.id + ' · ' + row.noteCount.toString() + ' 篇 · 已同步')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_tertiary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
          }, (row: CloudVaultRow) => row.id)
        }
        .width('100%')
        .margin({ bottom: Space.s3 })
      }

      Text('＋ 新建云空间库')
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.brand'))
        .height(Size.itemH)
        .width('100%')
        .textAlign(TextAlign.Center)
        .borderRadius(Radius.full)
        .border({ width: 1, color: $r('app.color.brand') })
        .backgroundColor($r('app.color.bg_card'))
        .onClick(() => {
          this.onCreateCloudVault();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  NoticeCard() {
    Column({ space: Space.s2 }) {
      Text('使用注意')
        .fontSize(FontSize.body2)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ bottom: Space.s1 })
      ForEach(CLOUD_NOTICE_LINES, (line: string) => {
        Row({ space: Space.s2 }) {
          Text('▸')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_tertiary'))
          Text(line)
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (line: string) => line)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_secondary'))
  }

  build() {
    Scroll() {
      Column({ space: Space.s4 }) {
        this.StateCard()
        this.ScopeCard()
        this.VaultListCard()
        this.NoticeCard()
      }
      .width('100%')
      .constraintSize({ maxWidth: Size.contentMaxW })
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: this.contentGutter(), right: this.contentGutter(),
        top: Space.s5, bottom: Space.s8 + this.navClearanceVp()
      })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .backgroundColor($r('app.color.bg_page'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .id('cloud-sync-page')
  }
}
