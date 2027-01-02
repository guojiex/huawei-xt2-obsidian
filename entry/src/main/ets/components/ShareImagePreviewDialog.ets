import { UIUtils } from '@kit.ArkUI';
import { FontSize, Interaction, Radius, Size, Space, Weight } from '../common/Tokens';
import { ShareActionGuard } from '../model/ShareActionGuard';
import { shareFailureMessage } from '../model/UserErrorMessages';
import { ShareWatermarkLogic } from '../model/ShareWatermarkLogic';
import { ShareImageWidthOption, ShareImageWidthPresets } from './ShareImageSettingsDialog';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';

export interface ShareImagePreviewImage {
  uri: string;
  aspectRatio: number;
  width: number;
  height: number;
  theme: string;
  scaled: boolean;
  widthId: string;
}

@CustomDialog
export struct ShareImagePreviewDialog {
  controller?: CustomDialogController;
  itemName: string = '';
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @Prop singleScreen: boolean = false;
  @Prop widthVp: number = 0;
  @Prop paneWidthVp: number = 0;
  @Prop initialWidthId: string = 'phone';
  @Prop initialTheme: string = 'light';
  @Prop initialWatermarkEnabled: boolean = true;
  @Prop initialWatermarkSignature: string = '';
  @Prop initialError: string = '';
  @Prop image: ShareImagePreviewImage = { uri: '', aspectRatio: 1, width: 0, height: 0, theme: 'light', scaled: false, widthId: 'phone' };
  onConfirm: () => Promise<void> = async (): Promise<void> => {};
  onGenerate: (widthId: string, theme: string) => Promise<ShareImagePreviewImage> =
    async (_widthId: string, _theme: string): Promise<ShareImagePreviewImage> => {
      throw new Error('长图预览生成未连接');
    };
  /** v2.84：水印设置变更后同步给父组件（在重新生成前调用，父组件按最新状态生成并落盘偏好）。 */
  onWatermarkChange: (enabled: boolean, signature: string) => void =
    (_enabled: boolean, _signature: string): void => {};
  onCancel: () => void = () => {};
  @State sharing: boolean = false;
  @State preparing: boolean = false;
  @State previewImage: ShareImagePreviewImage = {
    uri: '', aspectRatio: 1, width: 0, height: 0, theme: 'light', scaled: false, widthId: 'phone'
  };
  @State selectedWidthId: string = 'phone';
  @State selectedTheme: string = 'light';
  @State selectedWatermarkEnabled: boolean = true;
  @State selectedWatermarkSignature: string = '';
  @State appliedWatermarkEnabled: boolean = true;
  @State appliedWatermarkSignature: string = '';
  @State watermarkLimitHit: boolean = false;
  @State settingsChanged: boolean = false;
  @State errorMessage: string = '';
  private regeneratePending: boolean = false;
  private signatureTimer: number = -1;
  private signatureController: TextInputController = new TextInputController();

  aboutToAppear(): void {
    this.previewImage = this.image;
    this.errorMessage = this.initialError;
    this.selectedWidthId = this.initialWidthId;
    this.selectedTheme = this.initialTheme === 'dark' ? 'dark' : 'light';
    this.selectedWatermarkEnabled = this.initialWatermarkEnabled;
    this.selectedWatermarkSignature = this.initialWatermarkSignature;
    this.appliedWatermarkEnabled = this.initialWatermarkEnabled;
    this.appliedWatermarkSignature = this.initialWatermarkSignature;
    this.settingsChanged = this.previewImage.uri.length === 0 ||
      this.selectedWidthId !== this.previewImage.widthId || this.selectedTheme !== this.previewImage.theme ||
      this.selectedWatermarkEnabled !== this.appliedWatermarkEnabled ||
      this.selectedWatermarkSignature !== this.appliedWatermarkSignature;
    if (this.previewImage.uri.length === 0 && this.errorMessage.length === 0) {
      void this.generatePreview();
    }
  }

  aboutToDisappear(): void {
    if (this.signatureTimer >= 0) {
      clearTimeout(this.signatureTimer);
      this.signatureTimer = -1;
    }
  }

  private back(): void {
    this.controller?.close();
    this.onCancel();
  }

  private selectWidth(id: string): void {
    if (this.preparing || this.selectedWidthId === id) {
      return;
    }
    this.selectedWidthId = id;
    this.refreshSettingsChanged();
    this.regenerateAfterSettingChange();
  }

  private selectTheme(theme: string): void {
    if (!this.preparing && (theme === 'light' || theme === 'dark') && this.selectedTheme !== theme) {
      this.selectedTheme = theme;
      this.refreshSettingsChanged();
      this.regenerateAfterSettingChange();
    }
  }

  private selectWatermarkEnabled(enabled: boolean): void {
    if (this.selectedWatermarkEnabled === enabled) {
      return;
    }
    this.selectedWatermarkEnabled = enabled;
    this.refreshSettingsChanged();
    this.regenerateAfterSettingChange();
  }

  private onSignatureInput(value: string): void {
    const limited: boolean = ShareWatermarkLogic.isSignatureInputLimited(value);
    this.watermarkLimitHit = limited;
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
    this.refreshSettingsChanged();
    if (this.signatureTimer >= 0) {
      clearTimeout(this.signatureTimer);
    }
    this.signatureTimer = setTimeout((): void => {
      this.signatureTimer = -1;
      this.regenerateAfterSettingChange();
    }, 350);
  }

  private watermarkNoteText(): string {
    return this.watermarkLimitHit ? '最多 20 个字 · 长图与 PDF 共用' : '长图与 PDF 共用';
  }

  private refreshSettingsChanged(): void {
    this.settingsChanged = this.previewImage.uri.length === 0 ||
      this.selectedWidthId !== this.previewImage.widthId || this.selectedTheme !== this.previewImage.theme ||
      this.selectedWatermarkEnabled !== this.appliedWatermarkEnabled ||
      this.selectedWatermarkSignature !== this.appliedWatermarkSignature;
  }

  private regenerateAfterSettingChange(): void {
    if (this.sharing) {
      return;
    }
    if (this.preparing) {
      this.regeneratePending = true;
      return;
    }
    void this.generatePreview();
  }

  private widthSummary(): string {
    const option: ShareImageWidthOption = ShareImageWidthPresets.findById(this.selectedWidthId);
    const widthVp: number = option.layoutVp > 0 ? option.layoutVp :
      (this.paneWidthVp > 0 ? this.paneWidthVp : this.widthVp);
    return option.label + (widthVp > 0 ? ' · ' + Math.round(widthVp).toString() + ' vp' : '');
  }

  private canSharePreview(): boolean {
    return this.previewImage.uri.length > 0 && !this.settingsChanged && !this.preparing;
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
    const widthId: string = this.selectedWidthId;
    const theme: string = this.selectedTheme;
    const watermarkEnabled: boolean = this.selectedWatermarkEnabled;
    const watermarkSignature: string = this.selectedWatermarkSignature;
    this.previewImage = {
      uri: '', aspectRatio: 1, width: 0, height: 0, theme: theme, scaled: false, widthId: widthId
    };
    this.settingsChanged = true;
    try {
      if (typeof this.onWatermarkChange === 'function') {
        this.onWatermarkChange(watermarkEnabled, watermarkSignature);
      }
      this.previewImage = await this.onGenerate(widthId, theme);
      this.appliedWatermarkEnabled = watermarkEnabled;
      this.appliedWatermarkSignature = watermarkSignature;
      this.settingsChanged = this.selectedWidthId !== this.previewImage.widthId ||
        this.selectedTheme !== this.previewImage.theme ||
        this.selectedWatermarkEnabled !== this.appliedWatermarkEnabled ||
        this.selectedWatermarkSignature !== this.appliedWatermarkSignature;
    } catch (error) {
      const err = error as Error;
      if (err.message !== '分享图片生成已取消') {
        this.errorMessage = shareFailureMessage(error, 'image_prepare');
      }
    } finally {
      this.preparing = false;
      if (this.regeneratePending && !this.sharing) {
        this.regeneratePending = false;
        void this.generatePreview();
      }
    }
  }

  private async share(): Promise<void> {
    await ShareActionGuard.run(this.sharing,
      (busy: boolean): void => { this.sharing = busy; },
      (): void => { this.errorMessage = ''; },
      (message: string): void => { this.errorMessage = message; },
      'handoff', (): Promise<void> => this.onConfirm());
  }

  @Builder
  WidthOption(opt: ShareImageWidthOption) {
    Text(opt.label)
      .fontSize(FontSize.caption)
      .fontColor(this.selectedWidthId === opt.id ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .height(Space.s8)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .accessibilityText(opt.label + (this.selectedWidthId === opt.id ? '，已选中' : ''))
      .accessibilityTextHint(this.preparing ? '正在生成预览' : '切换后自动重新生成预览')
      .enabled(!this.preparing)
      .opacity(this.preparing ? 0.45 : 1)
      .onClick(() => { this.selectWidth(opt.id); })
      .borderRadius(Radius.full)
      .backgroundColor(this.selectedWidthId === opt.id ? $r('app.color.bg_card') : Color.Transparent)
  }

  @Builder
  ThemeOption(theme: string, label: string) {
    Text(label)
      .fontSize(FontSize.caption)
      .fontColor(this.selectedTheme === theme ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .height(Space.s8)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .accessibilityText(label + (this.selectedTheme === theme ? '，已选中' : ''))
      .accessibilityTextHint(this.preparing ? '正在生成预览' : '切换后自动重新生成预览')
      .enabled(!this.preparing)
      .opacity(this.preparing ? 0.45 : 1)
      .onClick(() => { this.selectTheme(theme); })
      .borderRadius(Radius.full)
      .backgroundColor(this.selectedTheme === theme ? $r('app.color.bg_card') : Color.Transparent)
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
      Row({ space: Space.s2 }) {
        Text('宽度')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width(Space.s10)
        Row({ space: Space.s1 }) {
          this.WidthOption(ShareImageWidthPresets.PHONE)
          this.WidthOption(ShareImageWidthPresets.WIDE)
          this.WidthOption(ShareImageWidthPresets.PANE)
        }
        .layoutWeight(1)
        .padding(Space.s1)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_secondary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Space.s2 }) {
        Text('外观')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width(Space.s10)
        Row({ space: Space.s1 }) {
          this.ThemeOption('light', '浅色')
          this.ThemeOption('dark', '深色')
        }
        .layoutWeight(1)
        .padding(Space.s1)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_secondary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      this.WatermarkGroup()

      if (this.previewImage.uri.length > 0) {
        Column({ space: Space.s1 }) {
          Row({ space: Space.s3 }) {
            Text('1 张长图')
              .fontSize(FontSize.caption)
              .fontWeight(Weight.semibold)
              .fontColor($r('app.color.text_primary'))
            Text(this.previewImage.width.toString() + ' × ' + this.previewImage.height.toString() + ' px')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
            Text(this.previewImage.theme === 'dark' ? '深色' : '浅色')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
          }

          if (this.previewImage.scaled) {
            Text('为满足图片预算，长图已整体缩小至 ' + this.previewImage.width.toString() + ' px 宽')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
          }
        }
        .width('100%')
      }

      Scroll() {
        if (this.preparing) {
          Text('正在生成长图预览…')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: Space.s6, bottom: Space.s6 })
        } else if (this.previewImage.uri.length > 0) {
          Image(this.previewImage.uri)
            .width('100%')
            .aspectRatio(this.previewImage.aspectRatio)
            .objectFit(ImageFit.Contain)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_card'))
        } else {
          Text(this.errorMessage.length > 0 ? '预览生成失败，请重试。' : '正在准备长图预览…')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: Space.s6, bottom: Space.s6 })
        }
      }
      .width('100%')
      .padding(Space.s3)
      .borderRadius(Radius.menu)
      .backgroundColor($r('app.color.bg_secondary'))
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Center)
      .layoutWeight(1)
      .constraintSize({ minHeight: 0 })

      if (this.preparing) {
        Text('正在按所选宽度和外观排版')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      } else if (this.settingsChanged && this.previewImage.uri.length > 0) {
        Text('正在准备更新后的长图预览')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }

      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.danger'))
          .width('100%')
        Button('改用 Markdown / ZIP')
          .height(Size.buttonH)
          .fontSize(FontSize.body2)
          .onClick(() => { this.back(); })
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
          this.canSharePreview() ? (this.sharing ? '正在打开…' : '分享图片') :
            (this.preparing ? '正在排版…' : this.errorMessage.length > 0 ? '重试生成' : '生成预览')),
        'primary', this.singleScreen,
        UIUtils.makeBinding<boolean>(() => !this.sharing && !this.preparing),
        (): void => {
          if (this.canSharePreview()) {
            void this.share();
          } else {
            void this.generatePreview();
          }
        }, true)
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '长图分享',
      subtitle: this.itemName,
      headerIcon: 'image',
      closeLabel: '关闭长图预览',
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

  private dialogMaxHeight(): number {
    if (this.windowHeightVp <= 0) {
      return Size.menuMaxH;
    }
    if (this.singleScreen) {
      return this.windowHeightVp * 0.86;
    }
    return Math.max(0, this.windowHeightVp - Space.s8 * 2);
  }

}
