import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

/** 应用级小艺对话入口显隐偏好；新安装与读失败均默认关闭。 */
export class XiaoyiEntryPreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'xiaoyi_entry_preferences';
  private static readonly SHOW_ENTRY_KEY: string = 'show_dialog_entry';

  constructor(context: common.UIAbilityContext) {
    super(context, XiaoyiEntryPreferenceStore.PREF_NAME);
  }

  load(): boolean {
    return this.getBoolean(XiaoyiEntryPreferenceStore.SHOW_ENTRY_KEY, false);
  }

  save(show: boolean): boolean {
    return this.putBoolean(XiaoyiEntryPreferenceStore.SHOW_ENTRY_KEY, show);
  }
}
