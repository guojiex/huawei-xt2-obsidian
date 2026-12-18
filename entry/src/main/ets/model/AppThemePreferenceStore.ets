/**
 * AppThemePreferenceStore.ets —— 外观主题三态的应用级偏好（v2.67 67.1）。
 *
 * 只存用户选择 system / light / dark；缺失、非法值与读写失败回退 system（跟随系统）。
 * 不存笔记内容，不按库隔离。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import { AppThemeMode, normalizeAppThemeMode } from '../common/AppTheme';

export class AppThemePreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'appearance_preferences';
  private static readonly MODE_KEY: string = 'theme_mode';

  constructor(context: common.UIAbilityContext) {
    super(context, AppThemePreferenceStore.PREF_NAME);
  }

  /** 读取用户选择的外观模式；缺失 / 非法 / 读取异常一律回退 system。 */
  load(): AppThemeMode {
    const raw: string = this.getString(AppThemePreferenceStore.MODE_KEY, 'system');
    return normalizeAppThemeMode(raw);
  }

  /** 仅接受合法三态并立即落盘；未写入或异常返回 false。 */
  save(mode: AppThemeMode): boolean {
    if (normalizeAppThemeMode(mode) !== mode) {
      return false;
    }
    return this.putString(AppThemePreferenceStore.MODE_KEY, mode);
  }
}
