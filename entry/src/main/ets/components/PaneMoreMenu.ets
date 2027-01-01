/**
 * PaneMoreMenu.ets —— 双栏栏标题「更多」菜单（v2.73 从 Index @Builder 下沉）。
 *
 * 2026-12-20 重构分析 6.8 第二步：原 Index 的 PaneMoreButton + PaneMoreMenu +
 * PaneMoreMenuItem 共 3 个 @Builder 收到本组件，Index 只保留 PaneMoreButton(pane)
 * 薄接线（传 @Prop 与回调闭包）。菜单项、顺序、门控、a11y、id 与 272vp 定宽不变。
 * hover 态随菜单搬入本组件 @State；paneMoreMenuPane 仍由 Index 持有，本组件通过
 * menuOpen @Prop + onMenuOpenChange 回调读写。
 */
import { FocusRequest } from '../common/FocusRequest';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { Icon } from '../common/Icons';
import { FontSize, Radius, Shadow, Size, Space } from '../common/Tokens';

@Component
export struct PaneMoreMenuButton {
  @Prop pane: string = 'left';
  @Prop menuOpen: boolean = false;
  @Prop followToggleShown: boolean = false;
  @Prop followPreviewEnabled: boolean = false;
  @Prop previewInOtherShown: boolean = false;
  @Prop paneFavorite: boolean = false;
  /** v2.76：当前栏笔记是否已在「稍后再看」；不可用（非在线 Markdown）时菜单项禁用。 */
  @Prop paneLater: boolean = false;
  @Prop laterEnabled: boolean = false;
  @Prop backlinksShown: boolean = false;
  @Prop hasWikiLinks: boolean = false;
  /** v2.115：当前栏笔记可复制（在线 Markdown 笔记且库可用）；不可用时菜单项禁用。 */
  @Prop copyNoteEnabled: boolean = false;
  /** v2.114：当前栏阅读态可开启遮挡（非编辑态）；开关状态由 Index 的 PreviewBridge 持有。 */
  @Prop readingCoverAvailable: boolean = false;
  @Prop readingCoverOn: boolean = false;
  onMenuOpenChange: (open: boolean) => void = (open: boolean): void => {};
  onToggleFavorite: () => void = (): void => {};
  /** v2.76：切换当前栏笔记的「稍后再看」（执行在 Index）。 */
  onToggleLater: () => void = (): void => {};
  /** v2.115：复制当前栏笔记为新笔记（执行在 Index）。 */
  onCopyNote: () => void = (): void => {};
  /** v2.114：切换当前栏阅读遮挡（执行在 Index）。 */
  onToggleReadingCover: () => void = (): void => {};
  onToggleBacklinks: () => void = (): void => {};
  onOpenGraph: () => void = (): void => {};
  onEnterImmersive: () => void = (): void => {};
  /** v2.86：进入演示状态（按二级标题分页的只读全屏演示）。 */
  onEnterPresentation: () => void = (): void => {};
  onOpenNoteHistory: () => void = (): void => {};
  onPreviewInOtherPane: () => void = (): void => {};
  onSetPreviewFollow: (enabled: boolean) => void = (enabled: boolean): void => {};
  @State paneMoreHoveredAction: string = '';

  build() {
    this.PaneMoreButton()
  }

  /**
   * v2.34 34.2：栏标题行「⋯」按钮（双栏时对指定栏生效）。原型 #rightMore：
   * docs/prototype/v2/index.html 1305 行 details.pane-more；单屏入口仍走顶栏 MoreMenu。
   */
  @Builder
  PaneMoreButton() {
    Row() {
      Icon('more', Space.s5, $r('app.color.text_secondary'))
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .focusable(true)
    .id('pane-more-' + this.pane)
    .onClick((): void => {
      this.onMenuOpenChange(!this.menuOpen);
    })
    .accessibilityText((this.pane === 'right' ? '右栏' : '左栏') + '更多菜单')
    .accessibilityTextHint(this.menuOpen ? '收起菜单' : '展开菜单')
    .bindPopup(this.menuOpen, {
      builder: this.PaneMoreMenu(),
      placement: Placement.BottomRight,
      enableArrow: false,
      offset: { x: 0, y: Space.s1 },
      mask: false,
      autoCancel: true,
      popupColor: Color.Transparent,
      onWillDismiss: (action: DismissPopupAction): void => {
        action.dismiss();
        this.onMenuOpenChange(false);
        FocusRequest.safely(this.getUIContext(), 'pane-more-' + this.pane);
      }
    })
  }

  /** 34.2：栏「⋯」菜单内容——顺序对齐原型 pane-more-menu（沉浸阅读在「在图谱中查看」之后）。 */
  @Builder
  PaneMoreMenu() {
    Column() {
      if (this.followToggleShown) {
        this.PaneMoreMenuItem('follow', 'follow',
          '跟随编辑：' + (this.followPreviewEnabled ? '开' : '关'), true, (): void => {
            this.onSetPreviewFollow(!this.followPreviewEnabled);
          })
      }
      if (this.previewInOtherShown) {
        this.PaneMoreMenuItem('preview', 'fileReference', '在另一栏预览', true, (): void => {
          this.onPreviewInOtherPane();
        })
      }
      this.PaneMoreMenuItem('favorite', 'star',
        this.paneFavorite ? '取消收藏此笔记' : '收藏此笔记', true, (): void => {
          this.onToggleFavorite();
        })
      // v2.76：稍后再看（收藏之后、复制之前；只对在线 Markdown 笔记可用，动态反映状态）。
      this.PaneMoreMenuItem('later', 'later',
        this.paneLater ? '移出稍后再看' : '稍后再看', this.laterEnabled, (): void => {
          this.onToggleLater();
        })
      // v2.115：复制为新笔记（单屏 / 左右栏菜单均在收藏之后；只对在线 Markdown 笔记可用）。
      this.PaneMoreMenuItem('copyNote', 'copyNote', '复制为新笔记', this.copyNoteEnabled, (): void => {
        this.onCopyNote();
      })
      // v2.114：遮住加粗与高亮（阅读辅助开关，仅预览 / 简单模式非编辑阅读可用）。
      this.PaneMoreMenuItem('readingCover', 'readingCover',
        this.readingCoverOn ? '显示全部（取消遮挡）' : '遮住加粗与高亮',
        this.readingCoverAvailable, (): void => {
          this.onToggleReadingCover();
        })
      this.PaneMoreMenuItem('backlinks', 'link',
        this.backlinksShown ? '隐藏反链' : '查看反链', true, (): void => {
          this.onToggleBacklinks();
        })
      if (this.hasWikiLinks) {
        this.PaneMoreMenuItem('graphFromNote', 'link', '在图谱中查看', true, (): void => {
          this.onOpenGraph();
        })
      }
      // v2.34 34.2：沉浸阅读对该栏生效（需求：位于「在图谱中查看」之后）。
      this.PaneMoreMenuItem('immersive', 'focus', '沉浸阅读', true, (): void => {
        this.onEnterImmersive();
      })
      // v2.86：演示（沉浸阅读之后；按 H2 分页只读全屏）。
      this.PaneMoreMenuItem('presentation', 'presentation', '演示', true, (): void => {
        this.onEnterPresentation();
      })
      this.PaneMoreMenuItem('noteHistory', 'archive', '版本历史', true, (): void => {
        this.onOpenNoteHistory();
      })
    }
    .width(Space.s16 * 4.25)
    .padding({ top: Space.s1, bottom: Space.s1, left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.menu)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 8 })
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.onMenuOpenChange(false);
        FocusRequest.safely(this.getUIContext(), 'pane-more-' + this.pane);
        return true;
      }
      return false;
    })
  }

  /** 34.2：栏菜单项——视觉与 MobileMoreMenuItem 同源（48 行高、hover 底色、禁用 40% 沿用 token）。 */
  @Builder
  PaneMoreMenuItem(action: string, icon: string, label: string, isEnabled: boolean, onTap: () => void) {
    Row({ space: Space.s3 }) {
      Icon(icon, Space.s5, $r('app.color.text_secondary'))
      Text(label)
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .backgroundColor(this.paneMoreHoveredAction === this.pane + '|' + action
      ? $r('app.color.bg_secondary') : Color.Transparent)
    .opacity(isEnabled ? 1 : 0.4)
    .enabled(isEnabled)
    .focusable(true)
    .onHover((isHover: boolean): void => {
      this.paneMoreHoveredAction = isHover && isEnabled ? this.pane + '|' + action : '';
    })
    .onClick((): void => {
      this.onMenuOpenChange(false);
      onTap();
    })
    .accessibilityText(label)
  }
}
