/**
 * ScreenSaverPreferenceStore.ets —— 屏保 / 台历的应用级偏好（v1.65 65.5）。
 *
 * 只存「名言轮换间隔」一个值，全局生效、不按库隔离；档位与默认值真源在 Tokens.ScreenSaver。
 * 读写失败都由 BasePreferenceStore 回退默认档，不因偏好异常阻断进入屏保。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import { ScreenSaver } from '../common/Tokens';

export class ScreenSaverPreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'screensaver_preferences';
  private static readonly INTERVAL_KEY: string = 'quote_interval_ms';

  constructor(context: common.UIAbilityContext) {
    super(context, ScreenSaverPreferenceStore.PREF_NAME);
  }

  /** 读取轮换间隔；缺失 / 解析失败 / 非合法档位一律回退默认 1 分钟。 */
  intervalMs(): number {
    const raw: string = this.getString(ScreenSaverPreferenceStore.INTERVAL_KEY,
      String(ScreenSaver.defaultIntervalMs));
    const value: number = Number(raw);
    return ScreenSaver.isValidInterval(value) ? value : ScreenSaver.defaultIntervalMs;
  }

  saveIntervalMs(ms: number): void {
    if (ScreenSaver.isValidInterval(ms)) {
      this.putString(ScreenSaverPreferenceStore.INTERVAL_KEY, String(ms));
    }
  }
}
