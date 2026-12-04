/**
 * BasePreferenceStore.ets —— 偏好存储公共基类（代码重构分析 2.2）。
 * 统一 getPreferencesSync 初始化、store 为 null 时的静默兜底、flushSync 落盘
 * 与 hilog 错误日志；子类只声明 PREF_NAME 与业务键，不再手写 try/catch 样板。
 * hilog tag 取店名（PREF_NAME），便于按 Store 过滤日志。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const PREF_LOG_DOMAIN: number = 0x0000;

export abstract class BasePreferenceStore {
  protected store: preferences.Preferences | null = null;
  private readonly storeName: string;

  protected constructor(context: common.UIAbilityContext, prefName: string) {
    this.storeName = prefName;
    try {
      this.store = preferences.getPreferencesSync(context, { name: prefName });
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '偏好存储初始化失败 code=%{public}d', err.code);
    }
  }

  protected getString(key: string, fallback: string): string {
    if (this.store === null) {
      return fallback;
    }
    try {
      return this.store.getSync(key, fallback) as string;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '读取偏好失败 key=%{public}s code=%{public}d', key, err.code);
      return fallback;
    }
  }

  protected putString(key: string, value: string): boolean {
    if (this.store === null) {
      return false;
    }
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '写入偏好失败 key=%{public}s code=%{public}d', key, err.code);
      return false;
    }
  }

  protected getBoolean(key: string, fallback: boolean): boolean {
    if (this.store === null) {
      return fallback;
    }
    try {
      const value: boolean = this.store.getSync(key, fallback) as boolean;
      return value === true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '读取偏好失败 key=%{public}s code=%{public}d', key, err.code);
      return fallback;
    }
  }

  protected putBoolean(key: string, value: boolean): boolean {
    if (this.store === null) {
      return false;
    }
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '写入偏好失败 key=%{public}s code=%{public}d', key, err.code);
      return false;
    }
  }

  protected deleteKey(key: string): boolean {
    if (this.store === null) {
      return false;
    }
    try {
      this.store.deleteSync(key);
      this.store.flushSync();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(PREF_LOG_DOMAIN, this.storeName, '删除偏好失败 key=%{public}s code=%{public}d', key, err.code);
      return false;
    }
  }
}
