import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { NAV_DOCK_PULL_VP } from '../model/PaneLayout';
import { KeyCode } from '@ohos.multimodalInput.keyCode';

/**
 * v2.20 左缘停靠把手（规格：docs/prototype/v2/目录栏单手收起设计.md §2.2）。
 * 目录收起后目录 | 正文调节条以「停靠态」出现在窗口左缘中部：贴边半胶囊 +「›」。
 * 点按 / Enter / 空格 / → / End 展开到收起前宽度；向右拖出超 8vp 由 Index
 * 拉出目录并跟手加宽（navPulling 管线），松手保存或收回。
 */
@Component
export struct NavDockHandle {
  expandRequested: () => void = () => {};
  pullStarted: () => void = () => {};
  pullUpdated: (offsetX: number) => void = (offsetX: number) => {};
  pullEnded: () => void = () => {};
  pullCancelled: () => void = () => {};
  @State hovered: boolean = false;
  @State pulling: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Text('›')
        .fontSize(FontSize.caption)
        .fontColor(this.hovered || this.pulling
          ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
        .accessibilityLevel('no')
    }
    .width(Space.s4)
    .height(Size.navDockH)
    .backgroundColor(this.hovered || this.pulling
      ? $r('app.color.brand') : $r('app.color.bg_card'))
    .border({
      width: { right: 1 },
      color: this.hovered || this.pulling
        ? $r('app.color.brand') : $r('app.color.line_strong')
    })
    .borderRadius({ topRight: Radius.full, bottomRight: Radius.full })
    .focusable(true)
    .tabStop(true)
    .responseRegion({
      x: 0,
      y: -Space.s4,
      width: Size.splitTouchHitW,
      height: Size.navDockH + Space.s4 * 2
    })
    .onHover((isHover: boolean): void => {
      this.hovered = isHover;
    })
    .accessibilityText('展开目录栏，目录已收起，按 Enter 或右方向键展开')
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Right, distance: NAV_DOCK_PULL_VP })
        .onActionStart((): void => {
          this.pulling = true;
          this.pullStarted();
        })
        .onActionUpdate((event: GestureEvent): void => {
          this.pullUpdated(event.offsetX);
        })
        .onActionEnd((): void => {
          this.pulling = false;
          this.pullEnded();
        })
        .onActionCancel((): void => {
          this.pulling = false;
          this.pullCancelled();
        })
    )
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type !== KeyType.Down) {
        return false;
      }
      if (event.keyCode === KeyCode.KEYCODE_ENTER ||
        event.keyCode === KeyCode.KEYCODE_SPACE ||
        event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT ||
        event.keyCode === KeyCode.KEYCODE_MOVE_END) {
        this.expandRequested();
        return true;
      }
      return false;
    })
    .onClick((): void => {
      this.expandRequested();
    })
  }
}
