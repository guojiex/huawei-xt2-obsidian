/**
 * FileTreeStores.ets —— 文件树 4 家偏好 Store（v1.3 / v1.49 / v1.50 / v1.97）。
 *
 * 代码重构分析 2.2 收口：原先内嵌在 FileTree.ets 文件尾、各自手写 preferences
 * 样板；现统一 extends BasePreferenceStore（getString/putString/getBoolean 自带
 * flushSync 与错误日志），FileTree.ets 回归纯逻辑、不再依赖任何 @kit。
 *
 * 四家共用同一个 preferences 文件 `file_tree_state`（按库键区分）：
 *  - ExpandStore：`expand_<vaultId>`，展开目录路径数组；
 *  - FileListSortStore：`sort_mode`，App 级排序偏好（默认 name，坏值回退 name）；
 *  - PinStore：`pinned_<vaultId>` + `pinSectionOpen_<vaultId>`（折叠默认展开）；
 *  - FavoriteStore：`favorites_<vaultId>` + `favSectionOpen_<vaultId>`（默认展开），
 *    永久删除走 removePaths，改名 / 移动走 retarget。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';
import { FileListSortMode } from './FileTree';

/**
 * ExpandStore —— 展开状态持久化（需求 1.3：按库分别记忆）
 */
export class ExpandStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'file_tree_state';

  constructor(context: common.UIAbilityContext) {
    super(context, ExpandStore.PREF_NAME);
  }

  load(vaultId: string): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    const raw: string = this.getString('expand_' + vaultId, '[]');
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (error) {
      return [];
    }
  }

  save(vaultId: string, expanded: string[]): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putString('expand_' + vaultId, JSON.stringify(expanded));
  }
}

/**
 * FileListSortStore —— 文件树排序偏好持久化（v1.49 · 49.3）。
 *
 * 与 ExpandStore 不同：排序是 App 级单一偏好（不分库），存同一个
 * preferences 文件的 `sort_mode` 键；默认 name，坏值回退 name。
 */
export class FileListSortStore extends BasePreferenceStore {
  private static readonly PREF_NAME: string = 'file_tree_state';
  private static readonly KEY: string = 'sort_mode';

  constructor(context: common.UIAbilityContext) {
    super(context, FileListSortStore.PREF_NAME);
  }

  load(): FileListSortMode {
    const raw: string = this.getString(FileListSortStore.KEY, 'name');
    return raw === 'mtime' ? 'mtime' : 'name';
  }

  save(mode: FileListSortMode): void {
    this.putString(FileListSortStore.KEY, mode);
  }
}

/**
 * PinStore —— 置顶状态持久化（v1.50 · 50.3）。
 *
 * 与 ExpandStore 同库不同键：置顶是库内容组织，按库分别记忆，
 * 存 `pinned_<vaultId>`（JSON 字符串数组）；坏值回退空数组。改名 / 移动后
 * 旧路径留存为陈旧条目，不再匹配任何行、无副作用（50.4：不做自动清理）。
 */
export class PinStore extends BasePreferenceStore {
  private static readonly PREF_NAME: string = 'file_tree_state';

  constructor(context: common.UIAbilityContext) {
    super(context, PinStore.PREF_NAME);
  }

  load(vaultId: string): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    const raw: string = this.getString('pinned_' + vaultId, '[]');
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (error) {
      return [];
    }
  }

  save(vaultId: string, pinned: string[]): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putString('pinned_' + vaultId, JSON.stringify(pinned));
  }

  /**
   * 置顶区展开 / 收起（v1.62 · 62.4）：`pinSectionOpen_<vaultId>`，按库记忆，
   * 默认展开——置顶是主动行为，有置顶就该看到。坏值 / 读失败回退展开。
   */
  loadSectionOpen(vaultId: string): boolean {
    if (vaultId.length === 0) {
      return true;
    }
    return this.getBoolean('pinSectionOpen_' + vaultId, true);
  }

  saveSectionOpen(vaultId: string, open: boolean): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putBoolean('pinSectionOpen_' + vaultId, open);
  }
}

/**
 * FavoriteStore —— 收藏状态持久化（v1.97 · 97.3）。
 *
 * 与 PinStore 同库同款：按库分别记忆，存 `favorites_<vaultId>`（JSON 字符串
 * 数组；数组顺序即收藏先后，渲染层逆序 = 最新在前，与置顶同构）。删除进
 * 回收站关系保留（快照交集自然隐藏），恢复自动回显；永久删除由调用方
 * `removePaths` 清理，改名 / 移动走 `retarget`（54.3：收藏关系不丢，与置顶
 * 的陈旧条目口径 50.4 有意不同）。
 */
export class FavoriteStore extends BasePreferenceStore {
  private static readonly PREF_NAME: string = 'file_tree_state';

  constructor(context: common.UIAbilityContext) {
    super(context, FavoriteStore.PREF_NAME);
  }

  load(vaultId: string): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    const raw: string = this.getString('favorites_' + vaultId, '[]');
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (error) {
      return [];
    }
  }

  save(vaultId: string, favorites: string[]): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putString('favorites_' + vaultId, JSON.stringify(favorites));
  }

  /**
   * 永久删除后清理收藏关系（97.3）：`paths` 为原库相对路径（回收站
   * relPath 与原库同镜像，可直接匹配）。只删列出的条目，其余原样保留；
   * 没命中任何条目则不写盘。清空回收站传 `outcome.succeeded` 批量走这里。
   */
  removePaths(vaultId: string, paths: string[]): void {
    if (vaultId.length === 0 || paths.length === 0) {
      return;
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    for (let i = 0; i < current.length; i++) {
      if (paths.indexOf(current[i]) < 0) {
        next.push(current[i]);
      }
    }
    if (next.length === current.length) {
      return;
    }
    this.save(vaultId, next);
  }

  /**
   * 改名 / 移动后收藏关系跟随新路径（54.3「收藏关系不丢」）：文件条目
   * 整条替换；目录移动时前缀下的所有收藏条目一并改写。保序。
   */
  retarget(vaultId: string, oldPath: string, newPath: string, isDir: boolean): void {
    if (vaultId.length === 0 || oldPath === newPath) {
      return;
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    let changed: boolean = false;
    for (let i = 0; i < current.length; i++) {
      const path: string = current[i];
      if (path === oldPath || (isDir && path.startsWith(oldPath + '/'))) {
        next.push(newPath + path.substring(oldPath.length));
        changed = true;
      } else {
        next.push(path);
      }
    }
    if (changed) {
      this.save(vaultId, next);
    }
  }

  /**
   * 收藏区展开 / 收起（97.1）：`favSectionOpen_<vaultId>`，按库记忆，默认
   * 展开——收藏是主动行为，与置顶区同款回退策略。
   */
  loadSectionOpen(vaultId: string): boolean {
    if (vaultId.length === 0) {
      return true;
    }
    return this.getBoolean('favSectionOpen_' + vaultId, true);
  }

  saveSectionOpen(vaultId: string, open: boolean): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putBoolean('favSectionOpen_' + vaultId, open);
  }
}
