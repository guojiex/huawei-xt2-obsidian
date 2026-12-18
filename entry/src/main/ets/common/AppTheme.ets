import { ConfigurationConstant } from '@kit.AbilityKit';
import { uiAppearance } from '@kit.ArkUI';

export type AppTheme = 'light' | 'dark';
export type AppThemeMode = 'system' | 'light' | 'dark';

/** AppStorage key：用户的持久化外观模式（system / light / dark）。 */
export const APP_THEME_MODE_STORAGE_KEY: string = 'appThemeMode';
/** AppStorage key：最近一次观测到的系统明暗（不含应用级覆盖）。 */
export const APP_SYSTEM_THEME_STORAGE_KEY: string = 'systemAppTheme';

export function appThemeForColorMode(colorMode: ConfigurationConstant.ColorMode | undefined): AppTheme {
  return colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ? 'dark' : 'light';
}

/**
 * 读取系统真实明暗，不受应用级 setColorMode 覆盖影响（api_notes BA1）。
 * 外观服务异常时返回调用方给出的已知值，保证主题读取不阻断启动。
 */
export function readSystemAppTheme(fallback: AppTheme): AppTheme {
  try {
    return uiAppearance.getDarkMode() === uiAppearance.DarkMode.ALWAYS_DARK ? 'dark' : 'light';
  } catch (_error) {
    return fallback;
  }
}

/** 缺失或非法值一律回退跟随系统（默认口径）。 */
export function normalizeAppThemeMode(value: string | undefined): AppThemeMode {
  if (value === 'light' || value === 'dark') {
    return value;
  }
  return 'system';
}

/** 用户模式 + 系统明暗 → 界面实际生效的明暗；固定模式不随系统变化。 */
export function resolveAppThemeForMode(mode: AppThemeMode, systemTheme: AppTheme): AppTheme {
  if (mode === 'light') {
    return 'light';
  }
  if (mode === 'dark') {
    return 'dark';
  }
  return systemTheme === 'dark' ? 'dark' : 'light';
}

/** 用户模式 → 传给 ApplicationContext.setColorMode 的系统枚举。 */
export function colorModeForAppThemeMode(mode: AppThemeMode): ConfigurationConstant.ColorMode {
  if (mode === 'light') {
    return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
  }
  if (mode === 'dark') {
    return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }
  return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
}
