import { LengthMetrics, UIUtils } from '@kit.ArkUI';
import { FontSize, Interaction, Radius, Size, Space, Weight } from '../common/Tokens';
import { ShareActionGuard } from '../model/ShareActionGuard';
import { shareFailureMessage } from '../model/UserErrorMessages';
import { ShareWatermarkLogic } from '../model/ShareWatermarkLogic';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';

/** v2.84：PDF 按新的水印设置重新生成后的结果。 */
export interface SharePdfPreviewResult {
  pageUris: string[];
  watermarkEnabled: boolean;
  watermarkSignature: string;
}

/**
 * PDF 分页预览弹窗（v1.53 53.7，对齐 v2 原型 previewPdfShare）：
 * 点击分享面板「PDF 文档」后先按 ArkWeb 官方引擎（`createPdf`）生成矢量 PDF，
 * 再把真实 PDF 的各页渲染成缩略图在本弹窗内展示——**预览即产物**。
 * 规格胶囊（A4 竖版 / 浅色纸面 / 印刷级分页 / 末页水印）、逐页缩略图（第 N 页 / 共 M 页）
 * 与「分享 PDF」主按钮；确认后直接把已生成的 PDF 送进文件预览（无需再合成）。
 */
@CustomDialog
export struct SharePdfPreviewDialog {
  controller?: CustomDialogController;
  itemName: string = '';
  fileName: string = '';
  @Prop pageUris: string[] = [];
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @Prop singleScreen: boolean = false;
  @Prop initialWatermarkEnabled: boolean = true;
  @Prop initialWatermarkSignature: string = '';
  onConfirm: () => Promise<void> = async (): Promise<void> => {};
  /** v2.84：水印设置变化后按新状态重新生成 PDF 预览。 */
  onGenerate: (enabled: boolean, signature: string) => Promise<SharePdfPreviewResult> =
    async (_enabled: boolean, _signature: string): Promise<SharePdfPreviewResult> => {
      throw new Error('PDF 预览生成未连接');
    };
  onCancel: () => void = () => {};
  @State sharing: boolean = false;
  @State preparing: boolean = false;
  @State selectedWatermarkEnabled: boolean = true;
  @State selectedWatermarkSignature: string = '';
  @State appliedWatermarkEnabled: boolean = true;
  @State appliedWatermarkSignature: string = '';
  @State watermarkLimitHit: boolean = false;
  @State errorMessage: string = '';
  private regeneratePending: boolean = false;
  private signatureTimer: number = -1;
  private signatureController: TextInputController = new TextInputController();

  aboutToAppear(): void {
    this.selectedWatermarkEnabled = this.initialWatermarkEnabled;
    this.selectedWatermarkSignature = this.initialWatermarkSignature;
    this.appliedWatermarkEnabled = this.initialWatermarkEnabled;
    this.appliedWatermarkSignature = this.initialWatermarkSignature;
  }

  aboutToDisappear(): void {
    if (this.signatureTimer >= 0) {
      clearTimeout(this.signatureTimer);
      this.signatureTimer = -1;
    }
  }

  private selectWatermarkEnabled(enabled: boolean): void {
    if (this.selectedWatermarkEnabled === enabled) {
      return;
    }
    this.selectedWatermarkEnabled = enabled;
    this.scheduleWatermarkRegenerate();
  }

  private onSignatureInput(value: string): void {
    this.watermarkLimitHit = ShareWatermarkLogic.isSignatureInputLimited(value);
    const clamped: string = ShareWatermarkLogic.clampSignatureInput(value);
    if (clamped !== value) {
      const range: TextRange = { start: 0, end: value.length };
      this.signatureController.deleteText(range);
      if (clamped.length > 0) {
        this.signatureController.addText(clamped);
      }
    }
    if (clamped !== this.selectedWatermarkSignature) {
      this.selectedWatermarkSignature = clamped;
    }
    if (this.signatureTimer >= 0) {
      clearTimeout(this.signatureTimer);
    }
    this.signatureTimer = setTimeout((): void => {
      this.signatureTimer = -1;
      this.scheduleWatermarkRegenerate();
    }, 350);
  }

  private scheduleWatermarkRegenerate(): void {
    if (this.sharing) {
      return;
    }
    if (this.preparing) {
      this.regeneratePending = true;
      return;
    }
    void this.generatePreview();
  }

  private watermarkNoteText(): string {
    return this.watermarkLimitHit ? '最多 20 个字 · 长图与 PDF 共用' : '长图与 PDF 共用';
  }

  private watermarkSpecLabel(): string {
    if (!this.appliedWatermarkEnabled) {
      return '无水印';
    }
    return '末页水印：' + ShareWatermarkLogic.footerText(true, this.appliedWatermarkSignature);
  }

  private async generatePreview(): Promise<void> {
    if (this.sharing) {
      return;
    }
    if (this.preparing) {
      this.regeneratePending = true;
      return;
    }
    this.preparing = true;
    this.errorMessage = '';
    const enabled: boolean = this.selectedWatermarkEnabled;
    const signature: string = this.selectedWatermarkSignature;
    try {
      const result: SharePdfPreviewResult = await this.onGenerate(enabled, signature);
      this.pageUris = result.pageUris;
      this.appliedWatermarkEnabled = result.watermarkEnabled;
      this.appliedWatermarkSignature = result.watermarkSignature;
    } catch (error) {
      this.errorMessage = shareFailureMessage(error, 'file_prepare');
    } finally {
      this.preparing = false;
      if (this.regeneratePending && !this.sharing) {
        this.regeneratePending = false;
        void this.generatePreview();
      }
    }
  }

  private back(): void {
    this.controller?.close();
    this.onCancel();
  }

  private async share(): Promise<void> {
    await ShareActionGuard.run(this.sharing,
      (busy: boolean): void => { this.sharing = busy; },
      (): void => { this.errorMessage = ''; },
      (message: string): void => { this.errorMessage = message; },
      'file_prepare', (): Promise<void> => this.onConfirm());
  }

  @Builder
  SpecChip(label: string) {
    Text(label)
      .fontSize(FontSize.caption)
      .fontColor($r('app.color.text_secondary'))
      .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
      .borderRadius(Radius.full)
      .backgroundColor($r('app.color.bg_secondary'))
  }

  @Builder
  PageThumb(uri: string, index: number) {
    Column({ space: Space.s1 }) {
      // 2026-11-18：缩略图为 A4 白纸信箱式衬底。v1.94 起缩略图由 PDF Kit 从真实
      // PDF 页渲染（恒 A4 比例），纸面恒白（PDF 模式强制 light），深色主题不变。
      Stack({ alignContent: Alignment.TopStart }) {
        Image(uri)
          .width('100%')
          .aspectRatio(595 / 842)
          .objectFit(ImageFit.Contain)
      }
      .width(Size.pdfThumbW)
      .aspectRatio(595 / 842)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_paper'))
      .clip(true)
      Text((index + 1).toString() + ' / ' + this.pageUris.length.toString())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .accessibilityText('第 ' + (index + 1).toString() + ' 页，共 ' + this.pageUris.length.toString() + ' 页')
    }
  }

  @Builder
  WatermarkGroup() {
    Column({ space: Space.s1 }) {
      Row({ space: Space.s2 }) {
        Text('水印')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width(Space.s10)
        Row({ space: Space.s2 }) {
          Toggle({ type: ToggleType.Switch, isOn: this.selectedWatermarkEnabled })
            .accessibilityText('显示水印')
            .onChange((isOn: boolean): void => {
              this.selectWatermarkEnabled(isOn);
            })
          TextInput({ text: this.selectedWatermarkSignature, controller: this.signatureController,
            placeholder: '署名（可选）' })
            .layoutWeight(1)
            .height(Space.s10)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_tertiary'))
            .backgroundColor($r('app.color.bg_secondary'))
            .borderRadius(Radius.control)
            .padding({ left: Space.s3, right: Space.s3 })
            .enabled(this.selectedWatermarkEnabled)
            .opacity(this.selectedWatermarkEnabled ? 1 : Interaction.disabledOpacity)
            .accessibilityText('水印署名（可选）')
            .onChange((value: string): void => {
              this.onSignatureInput(value);
            })
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.watermarkNoteText())
        .fontSize(FontSize.caption)
        .fontColor(this.watermarkLimitHit ? $r('app.color.danger') : $r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s10 + Space.s2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogContent() {
    Column({ space: Space.s2 }) {
      this.WatermarkGroup()

      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(Space.s1), cross: LengthMetrics.vp(Space.s1) } }) {
        this.SpecChip('A4 竖版')
        this.SpecChip('浅色纸面')
        // v1.94：官方引擎（ArkWeb createPdf）下分页由 Chromium print 管线按
        // CSS Fragmentation 规则实现（行级断页 / orphans / widows / break-inside），
        // 不再是旧的自研「按段落分页」。
        this.SpecChip('印刷级分页')
        this.SpecChip(this.watermarkSpecLabel())
      }
      .width('100%')

      Row({ space: Space.s3 }) {
        Text('1 个 PDF')
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Text(this.fileName)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.pageUris.length.toString() + ' 页')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(Space.s3), cross: LengthMetrics.vp(Space.s3) } }) {
          ForEach(this.pageUris, (uri: string, index: number) => {
            this.PageThumb(uri, index)
          }, (uri: string, index: number) => uri + '#' + index.toString())
        }
        .width('100%')
      }
      .width('100%')
      .padding(Space.s3)
      .borderRadius(Radius.menu)
      .backgroundColor($r('app.color.bg_secondary'))
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .constraintSize({ minHeight: 0 })

      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.danger'))
          .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s3 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '返回'), 'secondary', this.singleScreen,
        UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.back();
        }, true)
      UtilityDialogAction(
        UIUtils.makeBinding<string>(() =>
          this.sharing || this.preparing ? '正在生成…' : '分享 PDF'),
        'primary', this.singleScreen,
        UIUtils.makeBinding<boolean>(() => !this.sharing && !this.preparing),
        (): void => {
          void this.share();
        }, true)
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: 'PDF 分享',
      subtitle: this.itemName,
      headerIcon: 'doc',
      closeLabel: '关闭 PDF 预览',
      singleScreen: this.singleScreen,
      scrollContent: false,
      fillContentHeight: true,
      preferredWidthVp: Size.shareW,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => {
        this.back();
      },
      content: (): void => {
        this.DialogContent();
      },
      footer: (): void => {
        this.DialogFooter();
      }
    })
  }
}
