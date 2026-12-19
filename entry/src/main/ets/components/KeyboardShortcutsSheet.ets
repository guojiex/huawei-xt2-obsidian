import { LengthMetrics } from '@kit.ArkUI';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import {
  FontSize,
  KeyboardShortcutTokens,
  Radius,
  Shadow,
  Space,
  Weight
} from '../common/Tokens';
import {
  KEYBOARD_SHORTCUT_GROUPS,
  KeyboardShortcutEntry,
  KeyboardShortcutGroup,
  keyboardShortcutTryLabel,
  parseKeyboardShortcutCombo
} from '../model/KeyboardShortcuts';

/**
 * v2.68 BB-02：外接键盘快捷键速查。
 * 宽屏居中双列；单屏贴底半模态。面板是会话内覆盖层，不持久化任何状态。
 */
@Component
export struct KeyboardShortcutsSheet {
  @Prop singleScreenLayout: boolean = false;
  @StorageProp('windowWidthVp') windowWidthVp: number = 0;
  @StorageProp('windowHeightVp') windowHeightVp: number = 0;
  onClose: () => void = () => {};

  private panelWidth(): number {
    const windowWidth: number = Math.max(0, this.windowWidthVp);
    if (this.singleScreenLayout) {
      return windowWidth;
    }
    return Math.min(Math.max(0, windowWidth - Space.s6 * 2), KeyboardShortcutTokens.width);
  }

  private contentWidth(): number {
    return Math.max(0, this.panelWidth() - Space.s5 * 2);
  }

  private useTwoColumns(): boolean {
    return !this.singleScreenLayout &&
      this.contentWidth() >= KeyboardShortcutTokens.column * 2 + Space.s4;
  }

  private groupWidth(): number {
    const width: number = this.contentWidth();
    return this.useTwoColumns() ? (width - Space.s4) / 2 : width;
  }

  private panelMaxHeight(): number {
    if (this.singleScreenLayout) {
      return this.windowHeightVp * KeyboardShortcutTokens.singleMaxHeightRatio;
    }
    return this.windowHeightVp;
  }

  @Builder
  private shortcutCaps(combo: string) {
    Row({ space: Space.s1 }) {
      ForEach(parseKeyboardShortcutCombo(combo), (keys: string[], comboIndex: number) => {
        Row({ space: Space.s1 }) {
          ForEach(keys, (label: string, keyIndex: number) => {
            if (keyIndex > 0) {
              Text('+')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_secondary'))
            }
            Text(label)
              .height(KeyboardShortcutTokens.cap)
              .constraintSize({ minWidth: KeyboardShortcutTokens.cap })
              .padding({ left: Space.s2, right: Space.s2 })
              .fontSize(FontSize.caption)
              .fontWeight(Weight.semibold)
              .fontColor($r('app.color.text_primary'))
              .textAlign(TextAlign.Center)
              .backgroundColor($r('app.color.bg_card'))
              .borderRadius(Radius.chip)
              .border({
                width: { bottom: KeyboardShortcutTokens.capBorderBottom },
                color: $r('app.color.line')
              })
          }, (label: string, keyIndex: number): string => `${comboIndex}-${keyIndex}-${label}`)
        }
        if (comboIndex > 0) {
          Text('/')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
      }, (keys: string[], comboIndex: number): string => `${comboIndex}-${keys.join('-')}`)
    }
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.End)
    .flexShrink(0)
  }

  @Builder
  private shortcutRow(entry: KeyboardShortcutEntry, isLast: boolean) {
    Row({ space: Space.s3 }) {
      Column({ space: Space.s1 }) {
        Text(entry.action)
          .fontSize(FontSize.body2)
          .fontColor(entry.available ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (entry.available) {
          Text(keyboardShortcutTryLabel(entry))
            .fontSize(FontSize.caption)
            .fontWeight(Weight.medium)
            .fontColor($r('app.color.brand'))
            .backgroundColor($r('app.color.brand_bg'))
            .borderRadius(Radius.full)
            .padding({ left: Space.s2, right: Space.s2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      this.shortcutCaps(entry.combo)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ top: Space.s3, bottom: Space.s3 })
    .border({
      width: isLast ? { bottom: 0 } : { bottom: KeyboardShortcutTokens.capBorderBottom },
      color: $r('app.color.line')
    })
    .accessibilityGroup(true)
    .accessibilityText(`${entry.action}，${entry.combo}${entry.available ? '，可试' : '，本版暂不可用'}`)
  }

  @Builder
  private shortcutGroup(group: KeyboardShortcutGroup) {
    Column({ space: Space.s2 }) {
      Text(group.title)
        .fontSize(FontSize.caption)
        .fontWeight(Weight.semibold)
        .fontColor($r('app.color.text_secondary'))
        .letterSpacing(Space.s1)
      Column() {
        ForEach(group.entries, (entry: KeyboardShortcutEntry, index: number) => {
          this.shortcutRow(entry, index === group.entries.length - 1)
        }, (entry: KeyboardShortcutEntry, index: number): string => `${group.title}-${index}-${entry.combo}`)
      }
      .width('100%')
    }
    .width(this.groupWidth())
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s4)
    .backgroundColor($r('app.color.bg_secondary'))
    .borderRadius(Radius.card)
  }

  build() {
    Stack({ alignContent: this.singleScreenLayout ? Alignment.Bottom : Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.mask'))
        .onClick(() => {
          this.onClose();
        })
        .accessibilityText('关闭快捷键面板遮罩')

      Column() {
        Row({ space: Space.s3 }) {
          Column({ space: Space.s1 }) {
            Text('键盘快捷键')
              .fontSize(FontSize.s3)
              .fontWeight(Weight.semibold)
              .fontColor($r('app.color.text_primary'))
            Text('连接外接键盘时可用 · 标「可试」的可在本机直接按')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('×')
            .width(Space.s10)
            .height(Space.s10)
            .fontSize(FontSize.s1)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
            .backgroundColor($r('app.color.bg_secondary'))
            .borderRadius(Radius.full)
            .focusable(true)
            .defaultFocus(true)
            .accessibilityText('关闭快捷键面板')
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({
          left: Space.s5,
          right: Space.s5,
          top: Space.s5,
          bottom: Space.s3
        })

        Scroll() {
          Flex({
            direction: FlexDirection.Row,
            wrap: FlexWrap.Wrap,
            alignItems: ItemAlign.Start,
            space: { main: LengthMetrics.vp(Space.s4), cross: LengthMetrics.vp(Space.s4) }
          }) {
            ForEach(KEYBOARD_SHORTCUT_GROUPS, (group: KeyboardShortcutGroup) => {
              this.shortcutGroup(group)
            }, (group: KeyboardShortcutGroup): string => group.title)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .padding({
          left: Space.s5,
          right: Space.s5,
          top: Space.s2,
          bottom: Space.s5
        })
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .constraintSize({
        maxWidth: KeyboardShortcutTokens.width,
        maxHeight: this.panelMaxHeight()
      })
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius({
        topLeft: this.singleScreenLayout ? KeyboardShortcutTokens.singleRadius : Radius.dialog,
        topRight: this.singleScreenLayout ? KeyboardShortcutTokens.singleRadius : Radius.dialog,
        bottomLeft: this.singleScreenLayout ? 0 : Radius.dialog,
        bottomRight: this.singleScreenLayout ? 0 : Radius.dialog
      })
      .clip(true)
      .shadow({
        radius: Shadow.floatBlur,
        color: $r('app.color.float_shadow'),
        offsetX: 0,
        offsetY: Space.s2
      })
    }
    .width('100%')
    .height('100%')
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.onClose();
        return true;
      }
      return false;
    })
  }
}
