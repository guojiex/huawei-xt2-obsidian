import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import { ShareWatermarkLogic } from './ShareWatermarkLogic';

export class ShareImagePreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'share_image_preferences';
  private static readonly THEME_KEY: string = 'theme';
  private static readonly WIDTH_KEY: string = 'width';
  private static readonly WATERMARK_ENABLED_KEY: string = 'watermark_enabled';
  private static readonly WATERMARK_SIGNATURE_KEY: string = 'watermark_signature';
  private static readonly VALID_WIDTHS: string[] = ['phone', 'wide', 'pane'];

  constructor(context: common.UIAbilityContext) {
    super(context, ShareImagePreferenceStore.PREF_NAME);
  }

  loadTheme(): string {
    return this.getString(ShareImagePreferenceStore.THEME_KEY, 'light') === 'dark' ? 'dark' : 'light';
  }

  saveTheme(theme: string): boolean {
    if (theme !== 'light' && theme !== 'dark') {
      return false;
    }
    return this.putString(ShareImagePreferenceStore.THEME_KEY, theme);
  }

  loadWidth(): string {
    const raw: string = this.getString(ShareImagePreferenceStore.WIDTH_KEY, 'phone');
    for (const valid of ShareImagePreferenceStore.VALID_WIDTHS) {
      if (raw === valid) {
        return raw;
      }
    }
    return 'phone';
  }

  saveWidth(widthId: string): boolean {
    for (const valid of ShareImagePreferenceStore.VALID_WIDTHS) {
      if (widthId === valid) {
        return this.putString(ShareImagePreferenceStore.WIDTH_KEY, widthId);
      }
    }
    return false;
  }

  /** v2.84：水印开关默认开启；非法存储值回默认。 */
  loadWatermarkEnabled(): boolean {
    const raw: string = this.getString(ShareImagePreferenceStore.WATERMARK_ENABLED_KEY, 'true');
    return ShareWatermarkLogic.parseWatermarkEnabled(raw);
  }

  saveWatermarkEnabled(enabled: boolean): boolean {
    return this.putString(ShareImagePreferenceStore.WATERMARK_ENABLED_KEY, enabled ? 'true' : 'false');
  }

  /** v2.84：水印署名默认空；非法存储值回默认空。 */
  loadWatermarkSignature(): string {
    const raw: string = this.getString(ShareImagePreferenceStore.WATERMARK_SIGNATURE_KEY, '');
    return ShareWatermarkLogic.isStoredSignatureValid(raw) ? raw : '';
  }

  saveWatermarkSignature(signature: string): boolean {
    return this.putString(ShareImagePreferenceStore.WATERMARK_SIGNATURE_KEY,
      ShareWatermarkLogic.normalizeSignature(signature));
  }
}
