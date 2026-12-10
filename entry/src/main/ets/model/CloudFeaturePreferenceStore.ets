import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

/**
 * CloudFeaturePreferenceStore.ets —— 华为云空间同步特性开关的持久化（v2.38，需求 38.1 修订）。
 *
 * 交付策略修订（2026-12-10 用户拍板）：开关由「编译期常量」改为「设置菜单里的运行时配置」，
 * 用户在 设置 → 通用 → 华为云空间同步 自行翻转，偏好落 preferences 跨启动保留。
 *
 * - 默认关闭：新用户 / 未设置 / 读取失败一律回退 false，能力对用户完全隐身
 *   （库管理无入口卡、新建库无存储位置段选、accessFor 不实例化 CloudVaultAccess、
 *   CloudSyncService 不被 new）。
 * - 只存一个布尔键，不含任何笔记内容 / 文件名 / 路径（硬约束 16 隐私红线）。
 * - 纯设备层：CloudFeature.ets 仍保持零 @kit import 的纯逻辑可测模块，
 *   由装配层（Index）冷启动读偏好后调 setCloudSyncFeatureEnabled 注入运行态。
 */
export class CloudFeaturePreferenceStore extends BasePreferenceStore {
  /** 默认关闭：未通过 38.6 真机探针前，开箱即隐身，需用户手动在设置中开启。 */
  private static readonly DEFAULT_CLOUD_SYNC_ENABLED: boolean = false;
  static readonly PREF_NAME: string = 'cloud_feature_preferences';
  private static readonly CLOUD_SYNC_ENABLED_KEY: string = 'cloud_sync_enabled';

  constructor(context: common.UIAbilityContext) {
    super(context, CloudFeaturePreferenceStore.PREF_NAME);
  }

  /** 未设置 / 读取失败均回退为关，避免偷偷回退成开。 */
  cloudSyncEnabled(): boolean {
    return this.getBoolean(CloudFeaturePreferenceStore.CLOUD_SYNC_ENABLED_KEY,
      CloudFeaturePreferenceStore.DEFAULT_CLOUD_SYNC_ENABLED);
  }

  saveCloudSyncEnabled(enabled: boolean): void {
    this.putBoolean(CloudFeaturePreferenceStore.CLOUD_SYNC_ENABLED_KEY, enabled);
  }
}
