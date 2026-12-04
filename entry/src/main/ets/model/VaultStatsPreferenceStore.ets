import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

/** 写作统计（v1.58）总开关：关闭时隐藏全部入口与侧栏连写条，并跳过后台重算。 */
export class VaultStatsPreferenceStore extends BasePreferenceStore {
  /** 默认关闭：新用户开箱即隐藏写作统计，需手动在设置中开启。 */
  private static readonly DEFAULT_STATS_ENABLED: boolean = false;
  static readonly PREF_NAME: string = 'vault_stats_preferences';
  private static readonly STATS_ENABLED_KEY: string = 'stats_enabled';

  constructor(context: common.UIAbilityContext) {
    super(context, VaultStatsPreferenceStore.PREF_NAME);
  }

  /** 未设置 / 读取失败均回退为关（getString 失败返回默认值），避免偷偷回退成开。 */
  statsEnabled(): boolean {
    return this.getString(VaultStatsPreferenceStore.STATS_ENABLED_KEY,
      VaultStatsPreferenceStore.DEFAULT_STATS_ENABLED ? 'true' : 'false') === 'true';
  }

  saveStatsEnabled(enabled: boolean): void {
    this.putString(VaultStatsPreferenceStore.STATS_ENABLED_KEY, enabled ? 'true' : 'false');
  }
}
