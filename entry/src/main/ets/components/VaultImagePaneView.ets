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
 * - v2.23 图片工具箱（2026-12-05 重设计；2026-12-06 验收反馈轮工具行对齐格式工具栏）：
 *   图片区上方工具行 = 格式栏停靠条同款（通栏 + 底部细线 + bg_card 底 +
 *   Size.touch 图标位按钮，图标 character_viewfinder / wand_and_stars）；
 *   结果按原型 .image-tool-panel 卡片语言（bg_secondary 盒 + line 描边 + Radius.control）
 *   呈现在视图底部；主操作 brand/on_brand 胶囊按钮（.utility-actions/.primary 映射）。
 *   - 提取文字（23.1-23.3）：readBytes → recognizeImageTextFromBytes → 卡片展示 + 复制。
 *   - 增强清晰度（23.4）：readBytes → enhanceImageFromBytes → 预览（data URI）→
 *     确认另存原图同目录（saveEnhancedImageNextToOriginal，原名_增强 唯一命名），
 *     原文件不动、不更新引用（无笔记上下文）；取消 / 关闭即释放增强 PixelMap。
 *   - 无笔记上下文，「插入笔记」等笔记耦合动作不进本视图（需求 §4）。
 * - 隐私红线：文件名 / 路径 / 识别文本 / 增强结果不进日志（硬约束 16），失败只记阶段。
 */
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { VaultRegistry } from '../model/VaultRegistry';
import { CoreVisionService, SuperResPreview } from '../model/CoreVisionService';
import { CoreVisionLogic, VisionInputError } from '../model/CoreVisionLogic';
import { NoteImageService } from '../model/NoteImageService';
import { VisionIndexSync } from '../model/VisionIndexSync';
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
  /** v2.23 23.2：OCR 识别中（工具按钮加载态 + 防重入守卫）。 */
  @State private ocrRunning: boolean = false;
  /** v2.23 23.2：识别结果（空串 + 面板开 = 「未识别到文字」占位）。 */
  @State private ocrText: string = '';
  /** v2.23 23.2：结果面板开合（换图 / 重试即关）。 */
  @State private ocrPanelOpen: boolean = false;
  /** v2.43 43.4：当前图是否满足超分门槛（16px < 宽/高 < 2048px）；不满足则隐藏增强入口。换图 / 重试随 decodeImage 重置。 */
  @State private superResAvailable: boolean = false;
  /** v2.23 23.4：超分增强中（工具按钮加载态 + 防重入守卫）。 */
  @State private srRunning: boolean = false;
  /** v2.23 23.4：增强结果预览（data URI + 内存句柄）；换图 / 取消 / 保存即清。 */
  @State private srPreview: SuperResPreview | null = null;
  /** v2.23 23.4：增强预览面板开合。 */
  @State private srPanelOpen: boolean = false;
  /** v2.23 23.4：增强图落库中（保存按钮防重入 + 文案切换）。 */
  @State private srSaving: boolean = false;
  /** 视图已卸载：异步续体据此丢弃结果（防换图 / 卸载后污染状态、泄漏句柄）。 */
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.decodeImage();
  }

  /** @Watch 回调：relPath 变化（换图）即整程重解码并清工具结果。 */
  onRelPathChange(): void {
    this.decodeImage();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    // 增强结果句柄先归还（防泄漏），再释放解码 PixelMap（native 资源，Image 已随组件树销毁）。
    this.cancelSuperRes();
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

  /** 当前图片扩展名（小写、不含点；无扩展名返回空串）→ 超分保存格式选择。 */
  private currentExtension(): string {
    const name: string = this.fileName();
    const dot: number = name.lastIndexOf('.');
    return dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  /** 读字节 → 解码 PixelMap。读文件抛异常（缺文件 / 授权失效）与解码失败同走失败态。 */
  private decodeImage(): void {
    this.pixelMap = null;
    this.failed = false;
    this.zoom = 1;
    // v2.43 43.4：尺寸资格随解码重算，先隐藏增强入口直到新 PixelMap 元数据确认可用。
    this.superResAvailable = false;
    // v2.23：换图 / 重试即清工具结果（结果只属于当前这张图；增强句柄同步归还）。
    this.ocrRunning = false;
    this.ocrText = '';
    this.ocrPanelOpen = false;
    this.cancelSuperRes();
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
        .then((pm: image.PixelMap): Promise<void> => {
          this.pixelMap = pm;
          // v2.43 43.4：解码成功后按真实像素尺寸算超分资格（只用内存元数据，不重新读文件）。
          const requestRelPath: string = this.relPath;
          return pm.getImageInfo().then((info: image.ImageInfo): void => {
            if (this.disposed || this.relPath !== requestRelPath) {
              return;
            }
            this.superResAvailable =
              CoreVisionLogic.isSuperResEligible(info.size.width, info.size.height);
          });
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
   * v2.23 23.1/23.2：工具行「提取文字」—— readBytes 字节 → 字节入口 OCR → 结果卡片。
   * 换图 / 卸载后续体丢弃结果（requestRelPath 守卫）；失败 toast 通用文案
   * （细节不跨隐私红线，硬约束 16），原图零变化。
   */
  private async runOcr(): Promise<void> {
    if (this.ocrRunning || this.pixelMap === null) {
      return;
    }
    const requestRelPath: string = this.relPath;
    this.ocrRunning = true;
    // 工具面板互斥：打开 OCR 即收起增强面板（增强预览保留在内存，可随时重开）。
    this.srPanelOpen = false;
    try {
      const access = VaultRegistry.get().accessFor(this.vaultId);
      const bytes: Uint8Array = access.readBytes(this.relPath);
      const buffer: ArrayBuffer =
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const text: string = await CoreVisionService.recognizeImageTextFromBytes(buffer);
      if (this.disposed || this.relPath !== requestRelPath) {
        return;
      }
      this.ocrText = text;
      this.ocrPanelOpen = true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(VIEW_DOMAIN, VIEW_TAG, '图片文字识别失败：%{public}d', err.code);
      if (!this.disposed && this.relPath === requestRelPath) {
        promptAction.showToast({ message: '识别失败，请重试' });
      }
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

  /**
   * v2.23 23.4：工具行「增强清晰度」—— readBytes 字节 → 字节入口超分 → 预览卡片。
   * 已有增强结果时只重开面板（不重算）；换图 / 卸载后续体归还句柄防泄漏。
   */
  private async runSuperRes(): Promise<void> {
    if (this.srRunning || this.srSaving || this.pixelMap === null) {
      return;
    }
    if (this.srPreview !== null) {
      this.ocrPanelOpen = false;
      this.srPanelOpen = true;
      return;
    }
    const requestRelPath: string = this.relPath;
    this.srRunning = true;
    // 工具面板互斥：增强期间收起 OCR 面板。
    this.ocrPanelOpen = false;
    try {
      const access = VaultRegistry.get().accessFor(this.vaultId);
      const bytes: Uint8Array = access.readBytes(this.relPath);
      const buffer: ArrayBuffer =
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      const preferPng: boolean = this.currentExtension() === 'png';
      const preview: SuperResPreview =
        await CoreVisionService.enhanceImageFromBytes(buffer, preferPng);
      if (this.disposed || this.relPath !== requestRelPath) {
        void CoreVisionService.discardEnhancedPixelMap(preview.pixelMapId);
        return;
      }
      this.srPreview = preview;
      this.srPanelOpen = true;
    } catch (error) {
      // 本地门槛拒绝（如边长 ≥ 2048px）是确定性失败，错误码为空——按 kind 记阶段并给明确文案；
      // 系统 Kit 失败仍带数字错误码，保留可重试提示。隐私红线：不记文件名 / 路径（硬约束 16）。
      const err = error as BusinessError;
      const kind: string = error instanceof VisionInputError ? error.kind : '';
      hilog.error(VIEW_DOMAIN, VIEW_TAG, '图片增强失败：%{public}d %{public}s', err.code, kind);
      if (!this.disposed && this.relPath === requestRelPath) {
        promptAction.showToast({ message: CoreVisionLogic.superResFailureMessage(error as Object) });
      }
    } finally {
      this.srRunning = false;
    }
  }

  /** v2.23 23.4：取消增强（面板关闭 / 换图 / 卸载共用）—— 归还并释放增强句柄。 */
  private cancelSuperRes(): void {
    const preview: SuperResPreview | null = this.srPreview;
    this.srPreview = null;
    this.srPanelOpen = false;
    if (preview !== null) {
      void CoreVisionService.discardEnhancedPixelMap(preview.pixelMapId);
    }
  }

  /**
   * v2.23 23.4：确认保存 —— takeEnhancedBytes（句柄即取即释放）→ 原图同目录
   * 原名_增强 唯一命名另存 → 文搜图索引 → toast。原文件不动、不更新引用（无笔记上下文）。
   * 保存失败时句柄已消耗，面板关闭让用户重新增强（原图始终零变化）。
   */
  private async confirmSuperRes(): Promise<void> {
    const preview: SuperResPreview | null = this.srPreview;
    if (preview === null || this.srSaving) {
      return;
    }
    const requestRelPath: string = this.relPath;
    this.srSaving = true;
    try {
      const preferPng: boolean = this.currentExtension() === 'png';
      const extension: string = preferPng ? 'png' : 'jpg';
      const bytes: Uint8Array =
        await CoreVisionService.takeEnhancedBytes(preview.pixelMapId, preferPng);
      if (bytes.length === 0) {
        this.srPreview = null;
        this.srPanelOpen = false;
        if (!this.disposed) {
          promptAction.showToast({ message: '增强结果已失效，请重新增强' });
        }
        return;
      }
      const registry: VaultRegistry = VaultRegistry.get();
      const assetPath: string = await NoteImageService.saveEnhancedImageNextToOriginal(
        registry, this.vaultId, requestRelPath, bytes, extension);
      this.srPreview = null;
      this.srPanelOpen = false;
      VisionIndexSync.indexImageSilently(registry, this.vaultId, assetPath);
      if (!this.disposed) {
        promptAction.showToast({ message: '已保存增强图' });
      }
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(VIEW_DOMAIN, VIEW_TAG, '增强图保存失败：%{public}d', err.code);
      this.srPreview = null;
      this.srPanelOpen = false;
      if (!this.disposed) {
        promptAction.showToast({ message: '保存增强图失败，请重新增强后再试' });
      }
    } finally {
      this.srSaving = false;
    }
  }

  build() {
    Column() {
      // 顶部信息栏：文件名 + 关闭（21.2：读屏可用——纯图标按钮自带名称）。
      Row({ space: Space.s2 }) {
        Icon('image', Space.s5, $r('app.color.text_secondary'))
        Text(this.fileName())
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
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

      // v2.23 工具行（原型 .pane-image-tools；2026-12-06 验收反馈轮对齐格式工具栏）：
      // 停靠条同款——通栏 + 底部细线 + bg_card 底；两枚 Size.touch 图标位按钮，
      // 运行态 LoadingProgress、面板开时图标品牌色（L-7/Z2：字面量色走 if 分支）。
      if (this.pixelMap !== null) {
        Row({ space: Space.s1 }) {
          Row() {
            if (this.ocrRunning) {
              LoadingProgress()
                .width(Space.s4)
                .height(Space.s4)
                .color($r('app.color.brand'))
            } else if (this.ocrPanelOpen) {
              Icon('ocr', Space.s5, $r('app.color.brand'))
            } else {
              Icon('ocr', Space.s5, $r('app.color.text_primary'))
            }
          }
          .width(Size.touch)
          .height(Size.touch)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(Radius.icon)
          .enabled(!this.ocrRunning)
          .onClick((): void => { void this.runOcr(); })
          .accessibilityText(this.ocrRunning ? '正在识别文字' : '提取文字')

          // v2.43 43.4：不满足超分门槛（任一边长 ≥2048px 或 ≤16px）时整个按钮不渲染，
          // 不做置灰——不可用能力不给可点入口，与 Web 查看器 hidden 口径一致。
          if (this.superResAvailable) {
            Row() {
              if (this.srRunning) {
                LoadingProgress()
                  .width(Space.s4)
                  .height(Space.s4)
                  .color($r('app.color.brand'))
              } else if (this.srPanelOpen) {
                Icon('enhance', Space.s5, $r('app.color.brand'))
              } else {
                Icon('enhance', Space.s5, $r('app.color.text_primary'))
              }
            }
            .width(Size.touch)
            .height(Size.touch)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .borderRadius(Radius.icon)
            .enabled(!this.srRunning && !this.srSaving)
            .onClick((): void => { void this.runSuperRes(); })
            .accessibilityText(this.srRunning ? '正在增强图片' : '增强清晰度')
          }
        }
        .width('100%')
        .height(Size.touch + Space.s1 * 2)
        .alignItems(VerticalAlign.Center)
        .padding({ left: Space.s5, right: Space.s3 })
        .border({ width: { bottom: 1 }, color: $r('app.color.line') })
        .backgroundColor($r('app.color.bg_card'))
      }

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

      // v2.23 23.2：识别结果卡片（原型 .image-tool-panel：bg_secondary 盒 + line 描边
      // + Radius.control；主操作 brand/on_brand 胶囊）。换图 / 重试即关。
      if (this.ocrPanelOpen) {
        Column() {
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
            Button('复制文字')
              .width('100%')
              .height(Size.touch)
              .fontSize(FontSize.body2)
              .backgroundColor($r('app.color.brand'))
              .fontColor($r('app.color.on_brand'))
              .borderRadius(Radius.full)
              .enabled(this.ocrText.length > 0)
              .onClick((): void => { void this.copyOcrText(); })
          }
          .width('100%')
          .padding(Space.s3)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.bg_secondary'))
          .border({ width: 1, color: $r('app.color.line') })
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, bottom: Space.s3 })
      }

      // v2.23 23.4：增强预览卡片（同一 .image-tool-panel 设计语言）。
      if (this.srPanelOpen) {
        Column() {
          Column({ space: Space.s3 }) {
            Row({ space: Space.s2 }) {
              Text('增强预览')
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
              .onClick((): void => { this.cancelSuperRes(); })
              .accessibilityText('取消增强')
            }
            .width('100%')
            if (this.srPreview !== null) {
              Image(this.srPreview.dataUri)
                .width('100%')
                .objectFit(ImageFit.Contain)
                .constraintSize({ maxHeight: '32%' })
                .borderRadius(Radius.control)
                .clip(true)
                .draggable(false)
            }
            Text('保存后在原图同目录生成新图片，原图保留不变。')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
            Row({ space: Space.s2 }) {
              Button('取消')
                .layoutWeight(1)
                .height(Size.touch)
                .fontSize(FontSize.body2)
                .backgroundColor($r('app.color.bg_card'))
                .fontColor($r('app.color.text_primary'))
                .borderRadius(Radius.full)
                .enabled(!this.srSaving)
                .onClick((): void => { this.cancelSuperRes(); })
              Button(this.srSaving ? '保存中…' : '保存增强版')
                .layoutWeight(1)
                .height(Size.touch)
                .fontSize(FontSize.body2)
                .backgroundColor($r('app.color.brand'))
                .fontColor($r('app.color.on_brand'))
                .borderRadius(Radius.full)
                .enabled(!this.srSaving)
                .onClick((): void => { void this.confirmSuperRes(); })
            }
            .width('100%')
          }
          .width('100%')
          .padding(Space.s3)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.bg_secondary'))
          .border({ width: 1, color: $r('app.color.line') })
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, bottom: Space.s3 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_card'))
  }
}
