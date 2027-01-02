/**
 * PreferenceStoreRegistry.ets —— 应用全部 Preferences 店名注册表（重构 2.2，2026-12-04）
 *
 * 每个店名来自对应 Store 类的 `PREF_NAME` 单一真源，应用备份
 * （ApplicationBackupService）从这里消费，消除「备份按字符串店名列表读写、
 * 与各 Store 的 PREF_NAME 常量没有编译期联系」的漂移（重构分析 2.2 附带风险）。
 *
 * 防漏登记：`tools/tests/test_preference_store_registry.mjs` 扫描全部 .ets 源里的
 * `PREF_NAME` 声明，任何一个未进本注册表的店名都会让测试变红——新增 Store 必须
 * 同时在 import 与清单里登记，否则备份会静默漏掉它。
 *
 * 共享店名说明（同店不同类，只登记一次）：
 * - `editor_preferences`：EditorPreferenceStore 与 EditorExperienceStore（同店不同键）
 * - `file_tree_state`：ExpandStore / FileListSortStore / PinStore / FavoriteStore
 *   （同店不同键）；此处以 ExpandStore 为登记代表。
 *
 * 刻意不登记：`git_sync`（SyncPage 遗留读 + 备份清理用，可能含明文令牌，
 * 绝不进备份，见 ApplicationBackupService 的 LEGACY_GIT_PREFERENCES）。
 */
import { AgentConfigStore } from './AgentConfigStore';
import { AppThemePreferenceStore } from './AppThemePreferenceStore';
import { AppUpdateCheckStore } from './AppUpdateCheck';
import { CloudFeaturePreferenceStore } from './CloudFeaturePreferenceStore';
import { EditorPreferenceStore } from './EditorPreferenceStore';
import { ExpandStore } from './FileTreeStores';
import { RecentErrorStore } from './RecentErrorStore';
import { RecentOpenStore } from './RecentOpenStore';
import { ScreenSaverPreferenceStore } from './ScreenSaverPreferenceStore';
import { ShareImagePreferenceStore } from './ShareImagePreferenceStore';
import { SplitLayoutStore } from './SplitLayoutStore';
import { VaultRegistry } from './VaultRegistry';
import { VaultStatsPreferenceStore } from './VaultStatsPreferenceStore';
import { WorkspaceSessionStore } from './WorkspaceSessionStore';
import { XiaoyiEntryPreferenceStore } from './XiaoyiEntryPreferenceStore';

/** 应用备份需要整体搬运的 Preferences 店名（顺序即备份 manifest 里的清单顺序）。 */
export const PREFERENCE_STORE_NAMES: string[] = [
  VaultRegistry.PREF_NAME,
  EditorPreferenceStore.PREF_NAME,
  SplitLayoutStore.PREF_NAME,
  ExpandStore.PREF_NAME,
  RecentOpenStore.PREF_NAME,
  WorkspaceSessionStore.PREF_NAME,
  ScreenSaverPreferenceStore.PREF_NAME,
  AppThemePreferenceStore.PREF_NAME,
  ShareImagePreferenceStore.PREF_NAME,
  VaultStatsPreferenceStore.PREF_NAME,
  CloudFeaturePreferenceStore.PREF_NAME,
  XiaoyiEntryPreferenceStore.PREF_NAME,
  AgentConfigStore.PREF_NAME,
  RecentErrorStore.PREF_NAME,
  AppUpdateCheckStore.PREF_NAME
];
