/**
 * 沉浸阅读浮层（v2.116 从 Index 的 ImmersiveReadingOverlay @Builder 下沉）。
 * 沉浸会话、计时器、进度与退出 / 缩放 / 主题业务仍由 Index 持有；本组件只收 @Prop 并上抛意图。
 */
import { Icon } from '../common/Icons';
import { FontSize, ImmersiveReading, Motion, Radius, Shadow, Space, Weight } from '../common/Tokens';

@Component
export struct WorkspaceImmersiveOverlay {
  @Prop title: string = '';
  @Prop wordCount: number = 0;
  @Prop readingMinutes: number = 0;
  @Prop chromeVisible: boolean = false;
  @Prop hintVisible: boolean = false;
  @Prop progressPercent: number = 0;
  @Prop statusBarClearance: number = 0;
  @Prop navClearance: number = 0;
  onExit: () => void = (): void => {};
  onEdit: () => void = (): void => {};
  onEnterPresentation: () => void = (): void => {};
  onZoomOut: () => void = (): void => {};
  onZoomIn: () => void = (): void => {};
  onToggleTheme: () => void = (): void => {};
  onKeepChrome: () => void = (): void => {};
  onResumeChromeTimer: () => void = (): void => {};
  onArmChromeTimer: () => void = (): void => {};

  /** 34.4 浮层图标按钮：深底胶囊内的 40vp 圆形点击区。 */
  @Builder
  ImmersiveIconButton(icon: string, label: string, onTap: () => void) {
    Column() {
      Icon(icon, ImmersiveReading.chromeIcon, $r('app.color.snack_text'))
    }
    .width(ImmersiveReading.chromeButton)
    .height(ImmersiveReading.chromeButton)
    .borderRadius(Radius.full)
    .justifyContent(FlexAlign.Center)
    .onClick((): void => {
      onTap();
      this.onArmChromeTimer();
    })
    .accessibilityText(label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  /** 34.4 浮层字号按钮：A−/A+ 文案按钮。 */
  @Builder
  ImmersiveZoomButton(label: string, tip: string, onTap: () => void) {
    Text(label)
      .fontSize(FontSize.body1)
      .fontWeight(Weight.medium)
      .fontColor($r('app.color.snack_text'))
      .width(ImmersiveReading.chromeButton)
      .height(ImmersiveReading.chromeButton)
      .borderRadius(Radius.full)
      .textAlign(TextAlign.Center)
      .onClick((): void => {
        onTap();
        this.onArmChromeTimer();
      })
      .accessibilityText(tip)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 34.5：正文轻点（非交互位）由 ArkWeb 内捕获 click → onImmersiveChromeToggle 上抛，
      // 本浮层根节点 HitTestMode.Transparent 不截获触摸，只承载上下胶囊，避免与 Web 双触发切换。
      // 顶部浮动胶囊：退出 · 标题/字数/分钟 · 编辑；随 chrome 显隐。
      Column() {
        Row({ space: Space.s2 }) {
          this.ImmersiveIconButton('back', '退出沉浸阅读', (): void => {
            this.onExit();
          })
          Column() {
            Text(this.title)
              .fontSize(FontSize.body2)
              .fontWeight(Weight.medium)
              .fontColor($r('app.color.snack_text'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(`${this.wordCount} 字 · 约 ${this.readingMinutes} 分钟`)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.snack_text'))
              .opacity(0.72)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .margin({ left: Space.s2, right: Space.s2 })
          Text('演示')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .id('immersive-presentation-button')
            .onClick((): void => {
              this.onEnterPresentation();
            })
            .accessibilityText('进入演示')
          Text('编辑')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.snack_text'))
            .height(ImmersiveReading.chromeButton)
            .padding({ left: Space.s3, right: Space.s3 })
            .borderRadius(Radius.control)
            .textAlign(TextAlign.Center)
            .onClick((): void => {
              this.onEdit();
            })
            .accessibilityText('退出沉浸并进入编辑')
        }
        .padding({ left: Space.s2, right: Space.s3, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .margin({ top: this.statusBarClearance + Space.s2 })
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
          offsetX: 0, offsetY: 0 })
        .onTouch((event: TouchEvent): void => {
          // 手指落在工具内期间暂停自动隐藏，抬起后重新计时（设计 §3.3）。
          if (event.type === TouchType.Down) {
            this.onKeepChrome();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.onResumeChromeTimer();
          }
        })
      }
      .width('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .opacity(this.chromeVisible ? 1 : 0)
      .hitTestBehavior(this.chromeVisible ? HitTestMode.Default : HitTestMode.None)
      .animation({ duration: Motion.durBase, curve: Motion.navCurve })

      // 底部：进入提示胶囊（2.4s）与浮动工具胶囊（A−/进度/A+/主题），互不同时争抢注意。
      Column() {
        if (this.hintVisible) {
          Text('轻点屏幕显示工具 · Esc 退出')
            .fontSize(FontSize.body2)
            .fontColor($r('app.color.snack_text'))
            .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
            .borderRadius(Radius.full)
            .backgroundColor($r('app.color.snack_bg'))
            .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
              offsetX: 0, offsetY: 0 })
        }
        Row({ space: Space.s3 }) {
          this.ImmersiveZoomButton('A−', '缩小字号', (): void => {
            this.onZoomOut();
          })
          Row({ space: Space.s2 }) {
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width(ImmersiveReading.progressTrack)
                .height(Space.s1)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.snack_text'))
                .opacity(0.28)
              Column()
                .width(ImmersiveReading.progressTrack * this.progressPercent / 100)
                .height(Space.s1)
                .borderRadius(Radius.full)
                .backgroundColor($r('app.color.snack_text'))
            }
            Text(`${this.progressPercent}%`)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.snack_text'))
              .width(Space.s10)
              .textAlign(TextAlign.Center)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          this.ImmersiveZoomButton('A+', '放大字号', (): void => {
            this.onZoomIn();
          })
          this.ImmersiveIconButton('theme', '切换浅色或深色', (): void => {
            this.onToggleTheme();
          })
        }
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.snack_bg'))
        .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'),
          offsetX: 0, offsetY: 0 })
        .margin({ bottom: this.navClearance + Space.s4 })
        .opacity(this.chromeVisible ? 1 : 0)
        .hitTestBehavior(this.chromeVisible ? HitTestMode.Default : HitTestMode.None)
        .animation({ duration: Motion.durBase, curve: Motion.navCurve })
        .onTouch((event: TouchEvent): void => {
          // 手指落在工具内期间暂停自动隐藏，抬起后重新计时（设计 §3.3）。
          if (event.type === TouchType.Down) {
            this.onKeepChrome();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.onResumeChromeTimer();
          }
        })
      }
      .width('100%')
      .height('100%')
      .padding({ left: Space.s4, right: Space.s4 })
      .justifyContent(FlexAlign.End)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    // 浮层只在沉浸期挂载；透明层不拦截长按选字（ArkWeb 自身手势优先级，34.5 复核）。
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
