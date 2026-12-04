import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import { DEFAULT_CONTENT_RATIO } from './PaneLayout';

export interface SplitLayoutState {
  navigationRatio: number;
  contentRatio: number;
}

export class SplitLayoutStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'pane_layout';
  private static readonly PREF_KEY: string = 'shared_split';

  constructor(context: common.UIAbilityContext) {
    super(context, SplitLayoutStore.PREF_NAME);
  }

  load(): SplitLayoutState {
    const raw: string = this.getString(SplitLayoutStore.PREF_KEY, '');
    if (raw.length === 0) {
      return { navigationRatio: -1, contentRatio: DEFAULT_CONTENT_RATIO };
    }
    try {
      const value: Record<string, number> = JSON.parse(raw) as Record<string, number>;
      const nav: number = value['navigationRatio'];
      const content: number = value['contentRatio'];
      return {
        navigationRatio: typeof nav === 'number' && nav >= 0.22 && nav <= 0.46 ? nav : -1,
        contentRatio: typeof content === 'number' && content > 0 && content < 1
          ? content : DEFAULT_CONTENT_RATIO
      };
    } catch (error) {
      return { navigationRatio: -1, contentRatio: DEFAULT_CONTENT_RATIO };
    }
  }

  save(state: SplitLayoutState): void {
    this.putString(SplitLayoutStore.PREF_KEY, JSON.stringify(state));
  }

  reset(): void {
    this.deleteKey(SplitLayoutStore.PREF_KEY);
  }
}
