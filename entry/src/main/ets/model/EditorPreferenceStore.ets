import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

/** App-wide editor display preferences shared by every vault and pane. */
export class EditorPreferenceStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'editor_preferences';
  private static readonly SHOW_LINE_NUMBERS_KEY: string = 'show_line_numbers';
  private static readonly FOLLOW_PREVIEW_KEY: string = 'follow_preview';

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
}
