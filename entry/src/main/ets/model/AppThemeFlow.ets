import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  APP_SYSTEM_THEME_STORAGE_KEY,
  AppTheme,
  AppThemeMode,
  colorModeForAppThemeMode,
  readSystemAppTheme
} from '../common/AppTheme';
import { VaultRegistry } from './VaultRegistry';

const DOMAIN: number = 0x0000;
const TAG: string = 'AppThemeFlow';

/** 读取系统真实明暗（api_notes BA1）；外观服务异常时用最近一次已记录值兜底。 */
export function currentSystemTheme(): AppTheme {
  const tracked: AppTheme | undefined = AppStorage.get<AppTheme>(APP_SYSTEM_THEME_STORAGE_KEY);
  if (tracked === 'light' || tracked === 'dark') {
    return readSystemAppTheme(tracked);
  }
  return readSystemAppTheme('light');
}

/** 把三态偏好应用到应用级颜色模式；失败返回 false，由调用方给出可恢复提示。 */
export function applyAppThemeColorMode(mode: AppThemeMode): boolean {
  try {
    VaultRegistry.get().abilityContext().getApplicationContext().setColorMode(colorModeForAppThemeMode(mode));
    return true;
  } catch (error) {
    const err = error as BusinessError;
    hilog.error(DOMAIN, TAG, '应用显示主题失败 code=%{public}d', err.code);
    return false;
  }
}
