import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { KeyCode } from '@ohos.multimodalInput.keyCode';

const SPLIT_KEY_STEP: number = 16;
const SPLIT_KEY_SHIFT_STEP: number = 64;

@Component
export struct SplitHandle {
  @Prop enhanced: boolean = false;
  dragStarted: () => void = () => {};
  dragUpdated: (offsetX: number, altPressed: boolean) => void =
    (offsetX: number, altPressed: boolean) => {};
  dragEnded: () => void = () => {};
  dragCancelled: () => void = () => {};
  keyboardAdjusted: (deltaVp: number) => void = (deltaVp: number) => {};
  keyboardToLimit: (maximum: boolean) => void = (maximum: boolean) => {};
  resetRequested: () => void = () => {};
  @Prop readoutPrimary: string = '';
  @Prop readoutWidths: string = '';
  @Prop readoutStatus: string = '';
  /** 胶囊相对容器垂直中心的偏移（vp）：导航把手容器含 Appbar，传 appbarH/2 下移到正文区中心，与容器即正文区的正文把手对齐 */
  @Prop gripCenterOffsetY: number = 0;
  /** v1.38 38.3 单拖门控：返回 false 时本次手势不进入拖动（另一条分隔条拖动中）。 */
  dragAllowed: () => boolean = () => true;
  /** v1.38 38.3 轨线弱化：另一条分隔条拖动中时，本条静止轨线降到 0.15 透明度。 */
  @Prop railDimmed: boolean = false;
  /** v2.20 拖到底收起：待收起态——胶囊品牌蓝、三点换「‹」、读屏「松手收起目录」。 */
  @Prop collapseArmed: boolean = false;

  @State lastTapAt: number = -1;
  @State dragging: boolean = false;
  @State hovered: boolean = false;
  @State focused: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row()
        .width(this.enhanced ? Size.splitRailW : 1)
        .height('100%')
        .backgroundColor($r('app.color.line'))
        .opacity(this.railDimmed && !this.dragging ? 0.15 : 1)
      if (this.enhanced && (this.hovered || this.focused || this.dragging)) {
        Row()
          .width(Size.splitRailW)
          .height('100%')
          .backgroundColor($r('app.color.brand'))
          .opacity(this.dragging || this.focused ? 1 : 0.35)
      }
      Row()
        .width(this.enhanced ? Size.splitGripW : Space.s1)
        .height(this.enhanced ? Size.splitGripH : Size.splitHandleH)
        .borderRadius(Radius.full)
        .border({ width: 1, color: this.dragging || this.collapseArmed || this.hovered || this.focused
          ? $r('app.color.brand') : $r('app.color.line_strong') })
        .backgroundColor(this.dragging || this.collapseArmed
          ? $r('app.color.brand') : $r('app.color.bg_card'))
        .offset({ y: this.gripCenterOffsetY })
      if (this.enhanced && this.collapseArmed) {
        Text('‹')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.on_brand'))
          .offset({ y: this.gripCenterOffsetY })
      }
      if (this.enhanced && !this.collapseArmed) {
        Column({ space: Space.s1 }) {
          Row()
            .width(Size.splitGripDot)
            .height(Size.splitGripDot)
            .borderRadius(Radius.full)
            .backgroundColor(this.dragging ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
          Row()
            .width(Size.splitGripDot)
            .height(Size.splitGripDot)
            .borderRadius(Radius.full)
            .backgroundColor(this.dragging ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
          Row()
            .width(Size.splitGripDot)
            .height(Size.splitGripDot)
            .borderRadius(Radius.full)
            .backgroundColor(this.dragging ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Center)
        .offset({ y: this.gripCenterOffsetY })
      }
    }
    .width(Space.s4)
    .height('100%')
    .clip(true)
    .zIndex(this.enhanced ? 4 : 0)
    .responseRegion(this.enhanced
      ? { x: -(Size.splitTouchHitW - Space.s4) / 2, y: 0, width: Size.splitTouchHitW, height: '100%' }
      : { x: 0, y: 0, width: '100%', height: '100%' })
    .mouseResponseRegion(this.enhanced
      ? { x: -(Size.splitMouseHitW - Space.s4) / 2, y: 0, width: Size.splitMouseHitW, height: '100%' }
      : { x: 0, y: 0, width: '100%', height: '100%' })
    .focusable(this.enhanced)
    .tabStop(this.enhanced)
    .onHover((isHover: boolean): void => {
      if (this.enhanced) this.hovered = isHover;
    })
    .onFocus((): void => {
      if (this.enhanced) this.focused = true;
    })
    .onBlur((): void => {
      if (this.enhanced) this.focused = false;
    })
    .accessibilityText(this.collapseArmed
      ? '松手收起目录'
      : '分隔条，当前比例：' + this.readoutPrimary + '，栏宽：' + this.readoutWidths +
      (this.readoutStatus.length > 0 ? '，状态：' + this.readoutStatus : '') +
      '。左右方向键按 16vp 调整，Shift 加方向键按 64vp 调整，Home 到最小宽度，' +
      'End 到最大宽度，Enter 恢复默认，Esc 取消拖动'
    )
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
        .onActionStart((): void => {
          if (!this.dragAllowed()) {
            return;
          }
          this.dragging = true;
          this.lastTapAt = -1;
          this.dragStarted();
        })
        .onActionUpdate((event: GestureEvent): void => {
          if (!this.dragging) {
            return;
          }
          let altPressed: boolean = false;
          if (event.getModifierKeyState !== undefined) {
            altPressed = event.getModifierKeyState(['Alt']);
          }
          this.dragUpdated(event.offsetX, altPressed);
        })
        .onActionEnd((): void => {
          if (!this.dragging) {
            return;
          }
          this.dragging = false;
          this.dragEnded();
        })
        .onActionCancel((): void => {
          if (!this.dragging) {
            return;
          }
          this.dragging = false;
          if (this.enhanced) {
            this.dragCancelled();
          } else {
            this.dragEnded();
          }
        })
    )
    .onKeyEvent((event: KeyEvent): boolean => {
      if (!this.enhanced || event.type !== KeyType.Down) {
        return false;
      }
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.dragging) {
        this.dragging = false;
        this.dragCancelled();
        return true;
      }
      if (event.keyCode === KeyCode.KEYCODE_DPAD_LEFT ||
        event.keyCode === KeyCode.KEYCODE_DPAD_RIGHT) {
        let shiftPressed: boolean = false;
        if (event.getModifierKeyState !== undefined) {
          shiftPressed = event.getModifierKeyState(['Shift']);
        }
        const step: number = shiftPressed ? SPLIT_KEY_SHIFT_STEP : SPLIT_KEY_STEP;
        this.keyboardAdjusted(event.keyCode === KeyCode.KEYCODE_DPAD_LEFT ? -step : step);
        return true;
      }
      if (event.keyCode === KeyCode.KEYCODE_MOVE_HOME) {
        this.keyboardToLimit(false);
        return true;
      }
      if (event.keyCode === KeyCode.KEYCODE_MOVE_END) {
        this.keyboardToLimit(true);
        return true;
      }
      if (event.keyCode === KeyCode.KEYCODE_ENTER) {
        this.resetRequested();
        return true;
      }
      return false;
    })
    .onClick(() => {
      const now: number = Date.now();
      if (this.lastTapAt >= 0 && now - this.lastTapAt <= 320) {
        this.lastTapAt = -1;
        this.resetRequested();
      } else {
        this.lastTapAt = now;
      }
    })
  }
}
