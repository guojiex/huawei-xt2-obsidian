import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import {
  FormatDockActionId,
  readFormatDockActions,
  writeFormatDockActions
} from './FormatDockPolicy';

/** App-wide editor display preferences shared by every vault and pane. */
export class EditorPreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'editor_preferences';
  private static readonly SHOW_LINE_NUMBERS_KEY: string = 'show_line_numbers';
  private static readonly FOLLOW_PREVIEW_KEY: string = 'follow_preview';
  /** v2.36：格式栏可见且有序的动作 id（JSON 数组字符串），空数组 = 七颗全隐藏。 */
  private static readonly FORMAT_DOCK_ACTIONS_KEY: string = 'format_dock_actions';

  constructor(context: common.UIAbilityContext) {
    super(context, EditorPreferenceStore.PREF_NAME);
  }

  showLineNumbers(): boolean {
    return this.getString(EditorPreferenceStore.SHOW_LINE_NUMBERS_KEY, 'false') === 'true';
  }

  saveShowLineNumbers(show: boolean): void {
    this.putString(EditorPreferenceStore.SHOW_LINE_NUMBERS_KEY, show ? 'true' : 'false');
  }

  followPreview(): boolean {
    return this.getString(EditorPreferenceStore.FOLLOW_PREVIEW_KEY, 'true') === 'true';
  }

  saveFollowPreview(enabled: boolean): void {
    this.putString(EditorPreferenceStore.FOLLOW_PREVIEW_KEY, enabled ? 'true' : 'false');
  }

  /** v2.36：格式栏可见且有序的动作 id；缺键 / 损坏回落默认序列，空数组为合法全隐藏态。 */
  formatDockActions(): FormatDockActionId[] {
    return readFormatDockActions((): string =>
      this.getString(EditorPreferenceStore.FORMAT_DOCK_ACTIONS_KEY, ''));
  }

  saveFormatDockActions(actions: string[]): boolean {
    return writeFormatDockActions(actions, (value: string): void => {
      this.putString(EditorPreferenceStore.FORMAT_DOCK_ACTIONS_KEY, value);
    });
  }
}
