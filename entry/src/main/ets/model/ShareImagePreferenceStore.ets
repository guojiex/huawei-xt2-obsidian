import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

export class ShareImagePreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'share_image_preferences';
  private static readonly THEME_KEY: string = 'theme';
  private static readonly WIDTH_KEY: string = 'width';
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
}
