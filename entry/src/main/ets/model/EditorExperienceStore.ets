import { common } from '@kit.AbilityKit';
import { EditorExperienceMode, readEditorExperience, writeEditorExperience } from './EditorExperiencePolicy';
import { BasePreferenceStore } from './BasePreferenceStore';

/** App-wide simple / professional mode preference, shared across every vault. */
export class EditorExperienceStore extends BasePreferenceStore {
  private static readonly PREF_NAME: string = 'editor_preferences';
  private static readonly EXPERIENCE_KEY: string = 'experience_mode';

  constructor(context: common.UIAbilityContext) {
    super(context, EditorExperienceStore.PREF_NAME);
  }

  load(): EditorExperienceMode {
    return readEditorExperience((): string => {
      return this.getString(EditorExperienceStore.EXPERIENCE_KEY, 'simple');
    });
  }

  save(mode: EditorExperienceMode): boolean {
    let persisted: boolean = false;
    const accepted: boolean = writeEditorExperience(mode, (value: string): void => {
      persisted = this.putString(EditorExperienceStore.EXPERIENCE_KEY, value);
    });
    return accepted && persisted;
  }
}
