/**
 * PreviewImageToolbarAnchor —— v2.49 49.2 笔记内图片上下文跟手浮条。
 * 与 PreviewBlockToolbarAnchor 同构：Blank 锚位 + bindPopup（键盘避让 / 上下翻转 /
 * 越界夹取的几何布局仍由 Index 的 calculateAnchoredPopupLayout 算好后经 @Prop 下发）。
 * 独立状态通道（imageToolbarOpen/Pane），与块 / 表格浮条互斥由 Index 门控。
 * 视觉对齐原型唯一设计真源 `.block-bar button`（docs/prototype/v2/index.html:653-660）：
 * 纯文字胶囊（Radius.full、FontSize.caption），删除 danger 色、更多 brand 色；
 * 零新 token、零新图标资源（硬约束 17/18）。
 */
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { FontSize, Radius, Size, Space } from '../common/Tokens';

export interface ImageToolbarAction {
  id: string;
  /** 按钮文字（原型：查看大图 / 替换图片 / 删除） */
  label: string;
  /** 危险动作（删除）走 app.color.danger，其余 app.color.text_primary */
  danger: boolean;
  accessibilityText: string;
  onActivate: () => void;
}

@Component
export struct PreviewImageToolbarAnchor {
  /** 本实例挂在哪一侧（left/right） */
  pane: string = 'left';
  /** 注册的图片动作（查看 / 替换 / 删除；外链图无替换，由 Index 裁剪） */
  imageToolbarActions: ImageToolbarAction[] = [];
  // ---- 父组件下行（Index 持有真源） ----
  @Prop imageToolbarOpen: boolean = false;
  @Prop imageToolbarPane: string = 'left';
  @Prop imageToolbarPlacement: Placement = Placement.BottomLeft;
  @Prop imageToolbarOffsetX: number = 0;
  @Prop imageToolbarOffsetY: number = Space.s2;
  @Prop imageToolbarWidth: number = 0;
  @Prop imageToolbarMaxHeight: number = 0;
  // ---- 父组件上行回调 ----
  imageToolbarAnchorGeometry: (pane: string) => number[] = (pane: string): number[] => [0, 0, 0, 0];
  closeImageToolbar: (restoreFocus: boolean) => void = (restoreFocus: boolean): void => {};
  /** 「更多」：由 Index 从当前图片锚点解析出块锚点后打开既有块属性面板图片段 */
  openImageBlockPanel: (pane: string) => void = (pane: string): void => {};

  @Builder
  ImageToolbarContent() {
    Row({ space: Space.s1 }) {
      ForEach(this.imageToolbarActions, (action: ImageToolbarAction) => {
        Text(action.label)
          .fontSize(FontSize.caption)
          .fontColor(action.danger ? $r('app.color.danger') : $r('app.color.text_primary'))
          .constraintSize({ minWidth: Size.touch })
          .height(Size.touch)
          .padding({ left: Space.s2, right: Space.s2 })
          .textAlign(TextAlign.Center)
          .borderRadius(Radius.full)
          .onClick((): void => {
            // 先动作后收口：查看大图走 Web 侧 openSelectedImageViewer，依赖 selectedImage
            // 仍在；若先 closeImageToolbar 会先入队 clearImageSelection 清空选中态，
            // 查看器静默失败（真机反馈「查看大图点击没反应」根因，2026-12-12）。
            action.onActivate();
            this.closeImageToolbar(false);
          })
          .accessibilityText(action.accessibilityText)
      }, (action: ImageToolbarAction) => action.id)
      Text('更多')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.brand'))
        .constraintSize({ minWidth: Size.touch })
        .height(Size.touch)
        .padding({ left: Space.s2, right: Space.s2 })
        .textAlign(TextAlign.Center)
        .borderRadius(Radius.full)
        .onClick((): void => {
          this.closeImageToolbar(false);
          this.openImageBlockPanel(this.imageToolbarPane);
        })
        .accessibilityText('更多')
    }
    .width(this.imageToolbarWidth)
    .constraintSize({ maxHeight: this.imageToolbarMaxHeight })
    .padding({ left: Space.s2, right: Space.s2, top: Space.s2, bottom: Space.s2 })
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
    .shadow({ radius: 80, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 24 })
    .onKeyEvent((event: KeyEvent): void => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.closeImageToolbar(true);
      }
    })
  }

  build() {
    Blank()
      .width(this.imageToolbarAnchorGeometry(this.pane)[2])
      .height(this.imageToolbarAnchorGeometry(this.pane)[3])
      .position({
        x: this.imageToolbarAnchorGeometry(this.pane)[0],
        y: this.imageToolbarAnchorGeometry(this.pane)[1]
      })
      .hitTestBehavior(HitTestMode.None)
      .bindPopup(this.imageToolbarOpen && this.imageToolbarPane === this.pane, {
        builder: this.ImageToolbarContent(),
        placement: this.imageToolbarPlacement,
        enableArrow: false,
        offset: { x: this.imageToolbarOffsetX, y: this.imageToolbarOffsetY },
        mask: false,
        autoCancel: true,
        popupColor: Color.Transparent,
        onWillDismiss: (action: DismissPopupAction): void => {
          action.dismiss();
          this.closeImageToolbar(false);
        }
      })
  }
}
