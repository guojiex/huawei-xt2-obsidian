/**
 * VaultImagePaneView.ets —— v2.21 21.2 正文栏原生图片视图
 *
 * 定位：文件树点按图片行后，盖在当前活动栏顶层的只读图片视图。
 * - 不动两栏笔记打开状态（currentFilePath / rightFilePath、编辑器 Web、草稿、
 *   关闭请求全部由 Index 持有，本组件只读一张图）。
 * - 生命周期跟随 Index 的栏图片态（leftImageRelPath / rightImageRelPath）：
 *   打开笔记 / 切库 / 关栏即被上层清空，本组件随之卸载；不持久化。
 * - 解码统一走 VaultAccess.readBytes（沙箱 / 外部同路，硬约束 14）→
 *   image.createImageSource(ArrayBuffer)（SDK 重载已核实）→ createPixelMap；
 *   失败给可重试提示，不留半开视图。
 * - 手势：双指捏合缩放（1x–5x）+ 双击 1x / 2.5x 切换（api_notes W 组结论沿用）。
 * - v2.23「提取文字」：顶栏 OCR 入口 → CoreVisionService.recognizeImageTextFromBytes
 *   （readBytes 字节，外部库无绝对路径同路）→ 底部结果面板就地展示 + 复制；
 *   无笔记上下文，「插入笔记 / 增强清晰度」等笔记耦合动作不进本视图（需求 §4）。
 * - 隐私红线：文件名 / 路径 / 识别文本不进日志（硬约束 16），失败只记阶段。
 */
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { VaultRegistry } from '../model/VaultRegistry';
import { CoreVisionService } from '../model/CoreVisionService';
import { Icon } from '../common/Icons';
import { Space, Radius, FontSize, Size } from '../common/Tokens';

const VIEW_DOMAIN: number = 0x0002;
const VIEW_TAG: string = 'VaultImagePaneView';
/** 双击放大档位（21.2：双击在 1x / 2.5x 间切换）。 */
const DOUBLE_TAP_SCALE: number = 2.5;
/** 捏合缩放下限 = 原始等比；上限 5x。 */
const MAX_SCALE: number = 5;

@Component
export struct VaultImagePaneView {
  @Prop vaultId: string = '';
  /** 库内相对路径（含扩展名）；空串时不渲染本组件（调用方保证）。@Watch：图片视图开着时点另一张图片行即换图重解码（v2.23 修复 v2.21 换图不重载）。 */
  @Prop @Watch('onRelPathChange') relPath: string = '';
  /** 关闭回调：上层清对应栏的图片态即卸载本视图。 */
  onClose: () => void = () => {};

  @State private pixelMap: image.PixelMap | null = null;
  @State private failed: boolean = false;
  // 成员不能叫 scale（与基类 scale() 属性方法同名，ArkTS 编译报不兼容）。
  @State private zoom: number = 1;
  /** 捏合会话起点缩放（onActionStart 记录，onActionUpdate 相对它乘 event.scale）。 */
  @State private zoomBase: number = 1;
  /** v2.23 23.2：OCR 识别中（顶栏加载态 + 防重入守卫）。 */
  @State private ocrRunning: boolean = false;
  /** v2.23 23.2：识别结果（空串 + 面板开 = 「未识别到文字」占位）。 */
  @State private ocrText: string = '';
  /** v2.23 23.2：结果面板开合（换图 / 重试即关）。 */
  @State private ocrPanelOpen: boolean = false;

  aboutToAppear(): void {
    this.decodeImage();
  }

  /** @Watch 回调：relPath 变化（换图）即整程重解码并清识别结果。 */
  onRelPathChange(): void {
    this.decodeImage();
  }

  aboutToDisappear(): void {
    // PixelMap 是 native 资源，视图卸载即释放（Image 已随组件树销毁，无引用）。
    if (this.pixelMap !== null) {
      const pm: image.PixelMap = this.pixelMap;
      this.pixelMap = null;
      void pm.release();
    }
  }

  /** 相对路径 → 文件名（含扩展名，21.1 要求显示名保留扩展名）。 */
  private fileName(): string {
    const idx: number = this.relPath.lastIndexOf('/');
    return idx >= 0 ? this.relPath.substring(idx + 1) : this.relPath;
  }

  /** 读字节 → 解码 PixelMap。读文件抛异常（缺文件 / 授权失效）与解码失败同走失败态。 */
  private decodeImage(): void {
    this.pixelMap = null;
    this.failed = false;
    this.zoom = 1;
    // v2.23：换图 / 重试即清识别结果（结果只属于当前这张图）。
    this.ocrRunning = false;
    this.ocrText = '';
    this.ocrPanelOpen = false;
    if (this.vaultId.length === 0 || this.relPath.length === 0) {
      this.failed = true;
      return;
    }
    try {
      const access = VaultRegistry.get().accessFor(this.vaultId);
      const bytes: Uint8Array = access.readBytes(this.relPath);
      // Uint8Array → 独立 ArrayBuffer 拷贝（buffer 可能带 byteOffset / 超长视图）。
      const buffer: ArrayBuffer =
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const source: image.ImageSource = image.createImageSource(buffer);
      source.createPixelMap()
        .then((pm: image.PixelMap): void => {
          this.pixelMap = pm;
        })
        .catch((error: BusinessError): void => {
          hilog.error(VIEW_DOMAIN, VIEW_TAG, '图片解码失败：%{public}d', error.code);
          this.failed = true;
        });
    } catch (error) {
      // readBytes 对不存在 / 读失败的路径直接抛异常（沙箱与外部实现同口径）。
      const err = error as BusinessError;
      hilog.error(VIEW_DOMAIN, VIEW_TAG, '图片读取失败：%{public}d', err.code);
      this.failed = true;
    }
  }

  /**
   * v2.23 23.1/23.2：顶栏「提取文字」—— readBytes 字节 → 字节入口 OCR → 结果面板。
   * 失败 toast 通用文案（细节不跨隐私红线，硬约束 16），原图零变化。
   */
  private async runOcr(): Promise<void> {
    if (this.ocrRunning || this.pixelMap === null) {
      return;
    }
    this.ocrRunning = true;
    try {
      const access = VaultRegistry.get().accessFor(this.vaultId);
      const bytes: Uint8Array = access.readBytes(this.relPath);
      const buffer: ArrayBuffer =
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const text: string = await CoreVisionService.recognizeImageTextFromBytes(buffer);
      this.ocrText = text;
      this.ocrPanelOpen = true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(VIEW_DOMAIN, VIEW_TAG, '图片文字识别失败：%{public}d', err.code);
      promptAction.showToast({ message: '识别失败，请重试' });
    } finally {
      this.ocrRunning = false;
    }
  }

  /** v2.23 23.3：识别结果复制进系统剪贴板。 */
  private async copyOcrText(): Promise<void> {
    if (this.ocrText.length === 0) {
      return;
    }
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      await board.setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.ocrText));
      promptAction.showToast({ message: '已复制识别文字' });
    } catch {
      promptAction.showToast({ message: '复制识别文字失败，请重试' });
    }
  }

  build() {
    Column() {
      // 顶部信息栏：文件名 + 提取文字 + 关闭（21.2：读屏可用——纯图标按钮自带名称）。
      Row({ space: Space.s2 }) {
        Icon('image', Space.s5, $r('app.color.text_secondary'))
        Text(this.fileName())
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // v2.23 23.2：提取文字入口（识别中加载态 + 防重入）。
        Row() {
          if (this.ocrRunning) {
            LoadingProgress()
              .width(Space.s4)
              .height(Space.s4)
              .color($r('app.color.brand'))
          } else {
            Text('提取文字')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.brand'))
          }
        }
        .height(Size.touch)
        .padding({ left: Space.s3, right: Space.s3 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.control)
        .enabled(this.pixelMap !== null && !this.ocrRunning)
        .onClick((): void => { void this.runOcr(); })
        .accessibilityText(this.ocrRunning ? '正在识别文字' : '提取文字')
        Row() {
          Icon('close', Space.s5, $r('app.color.text_secondary'))
        }
        .width(Size.touch)
        .height(Size.touch)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.icon)
        .onClick((): void => { this.onClose(); })
        .accessibilityText('关闭图片')
      }
      .width('100%')
      .padding({ left: Space.s3, right: Space.s2, top: Space.s2, bottom: Space.s2 })

      // clip：scale 是绘制变换不参与布局，放大后的 Image 会越出本栏边界
      // 盖到同层左栏文件列表上（W 组缩放结论 + 根 Stack 兄弟绘制顺序），必须裁剪。
      Stack() {
        if (this.pixelMap !== null) {
          Image(this.pixelMap)
            .objectFit(ImageFit.Contain)
            .width('100%')
            .height('100%')
            .scale({ x: this.zoom, y: this.zoom })
            .draggable(false)
            .gesture(
              GestureGroup(GestureMode.Parallel,
                PinchGesture({ fingers: 2 })
                  .onActionStart((event: GestureEvent): void => {
                    this.zoomBase = this.zoom;
                  })
                  .onActionUpdate((event: GestureEvent): void => {
                    const next: number = this.zoomBase * event.scale;
                    this.zoom = Math.min(MAX_SCALE, Math.max(1, next));
                  }),
                TapGesture({ count: 2 })
                  .onAction((event: GestureEvent): void => {
                    this.zoom = this.zoom > 1 ? 1 : DOUBLE_TAP_SCALE;
                  })
              )
            )
        } else if (this.failed) {
          Column({ space: Space.s3 }) {
            Text('图片打开失败')
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_secondary'))
            Text('重试')
              .fontSize(FontSize.body2)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.brand'))
              .padding({
                left: Space.s4, right: Space.s4,
                top: Space.s2, bottom: Space.s2
              })
              .borderRadius(Radius.control)
              .onClick((): void => { this.decodeImage(); })
          }
          .justifyContent(FlexAlign.Center)
        } else {
          LoadingProgress()
            .width(Space.s10)
            .height(Space.s10)
            .color($r('app.color.text_tertiary'))
        }
      }
      .layoutWeight(1)
      .width('100%')
      .clip(true)

      // v2.23 23.2：识别结果面板（视图底部，不遮顶栏；换图 / 重试即关）。
      if (this.ocrPanelOpen) {
        Column({ space: Space.s3 }) {
          Row({ space: Space.s2 }) {
            Text('识别结果')
              .fontSize(FontSize.body2)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
            Row() {
              Icon('close', Space.s5, $r('app.color.text_secondary'))
            }
            .width(Size.touch)
            .height(Size.touch)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(Radius.icon)
            .onClick((): void => { this.ocrPanelOpen = false; })
            .accessibilityText('关闭识别结果')
          }
          .width('100%')
          Scroll() {
            Column() {
              if (this.ocrText.length > 0) {
                Text(this.ocrText)
                  .fontSize(FontSize.body2)
                  .fontColor($r('app.color.text_primary'))
              } else {
                Text('未识别到文字')
                  .fontSize(FontSize.body2)
                  .fontColor($r('app.color.text_tertiary'))
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .constraintSize({ maxHeight: '30%' })
          .edgeEffect(EdgeEffect.Spring)
          .scrollBar(BarState.Auto)
          Button('复制')
            .width('100%')
            .height(Size.touch)
            .fontSize(FontSize.body2)
            .enabled(this.ocrText.length > 0)
            .onClick((): void => { void this.copyOcrText(); })
        }
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: { top: 0.5 }, color: $r('app.color.line') })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
  }
}
