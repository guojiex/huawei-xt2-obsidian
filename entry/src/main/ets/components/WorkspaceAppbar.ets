/**
 * 工作区顶栏（v2.121 从 Index 的 Appbar / IconButton @Builder 下沉）。
 * 顶栏形态、返回分发、标题、一键新建 / 布局 / 更多菜单 / 小艺槽位 / Git 同步与分享门控
 * 的业务与状态真源仍由 Index 持有；本组件只收 @Prop / @BuilderParam 与回调并上抛意图。
 */
import { Icon } from '../common/Icons';
import { FontSize, Radius, Size, Space, Weight } from '../common/Tokens';

@Component
export struct WorkspaceAppbar {
  @Prop topView: string = 'note';
  @Prop title: string = '';
  @Prop singleScreen: boolean = false;
  @Prop showAgentSlot: boolean = false;
  @Prop agentSlotWidth: number = 0;
  @Prop showGitSync: boolean = false;
  @Prop showShare: boolean = false;
  @Prop appbarHeight: number = 0;
  @Prop statusBarClearance: number = 0;
  onBack: () => void = (): void => {};
  onHamburger: () => void = (): void => {};
  onOpenNoteFromAgent: () => void = (): void => {};
  onTitleDoubleTap: () => void = (): void => {};
  onShareNote: () => void = (): void => {};
  onOpenAgentSettings: () => void = (): void => {};
  @BuilderParam noteNavigationToggle: () => void = this.EmptyBuilder;
  @BuilderParam gitSyncButton: () => void = this.EmptyBuilder;
  @BuilderParam quickNoteButton: () => void = this.EmptyBuilder;
  @BuilderParam workspaceLayoutButton: () => void = this.EmptyBuilder;
  @BuilderParam moreMenuButton: () => void = this.EmptyBuilder;
  @BuilderParam agentSlot: () => void = this.EmptyBuilder;

  @Builder
  private EmptyBuilder() {}

  /** 顶栏图标按钮：视觉 22，热区 48（4.x 修正 v0.1 的 32×32 不足）；bgColor 用于按下态底色（v2 #showRef[aria-pressed=true] 的 --blue-soft） */
  @Builder
  IconButton(name: string, color: ResourceColor, onTap: () => void, bgColor: ResourceColor = Color.Transparent) {
    Row() {
      Icon(name, Space.s5, color)
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(bgColor)
    .onClick(onTap)
  }

  build() {
    Row() {
      if (this.topView !== 'note' && this.topView !== 'agent') {
        // 次级视图顶栏返回是硬要求（api_notes I3），不依赖系统返回可否拦截
        this.IconButton('back', $r('app.color.text_primary'), (): void => {
          this.onBack();
        })
      } else {
        if (this.topView === 'note') {
          this.noteNavigationToggle()
        } else {
          this.IconButton('menu', $r('app.color.text_secondary'), (): void => {
            this.onHamburger();
          })
        }
        if (this.topView === 'agent') {
          this.IconButton('doc', $r('app.color.text_secondary'), (): void => {
            this.onOpenNoteFromAgent();
          })
        }
      }
      // v2 的顶栏只显示当前库名；目录可见时留出标题空间但不重复显示库名。
      Text(this.title)
        .fontSize(this.topView === 'note' ? FontSize.caption : FontSize.body1)
        .fontWeight(this.topView === 'note' ? FontWeight.Normal : FontWeight.Medium)
        .fontColor(this.topView === 'note' ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({
          left: this.singleScreen ? Space.s1 : Space.s2,
          right: this.singleScreen ? Space.s1 : Space.s2
        })
        .gesture(TapGesture({ count: 2 }).onAction((): void => {
          if (this.topView === 'agent') {
            this.onTitleDoubleTap();
          }
        }))
      if (this.topView === 'note') {
        if (this.showAgentSlot) {
          Row() {
            this.agentSlot()
          }
          .width(this.agentSlotWidth)
          .clip(true)
          .margin({ left: Space.s1, right: Space.s1 })
        }
        if (!this.singleScreen) {
          if (this.showGitSync) {
            this.gitSyncButton()
          }
          if (this.showShare) {
            this.IconButton('share', $r('app.color.text_secondary'), (): void => {
              this.onShareNote();
            })
          }
        }
        this.quickNoteButton()
        this.workspaceLayoutButton()
        this.moreMenuButton()
      } else if (this.topView === 'agent') {
        this.IconButton('settings', $r('app.color.text_secondary'), (): void => {
          this.onOpenAgentSettings();
        })
      }
    }
    .width('100%')
    // v2.34 34.1：顶栏表面延伸进状态栏后方（根 Stack TOP expandSafeArea 铺色），
    // 控件整体下让出状态栏几何区；视觉行高仍是 appbarHeightVp，顶部多出 statusBarClearance。
    .height(this.appbarHeight + this.statusBarClearance)
    // v2.44：水平内距恒 Space.s1（4vp），与原型 .topbar 对齐。48vp 触控容器左缘 = 4vp，
    // 内部 20vp 图标居中 → 字形左缘 = 4 + (48-20)/2 = 18vp，逼近统一关键线 K=16vp；
    // 2vp 残差是原生图标 20vp 与原型 24px 的既有视觉尺寸差，4vp 栅格内最优，禁止散写硬凑。
    .padding({
      left: Space.s1,
      right: Space.s1,
      top: this.statusBarClearance
    })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }
}
