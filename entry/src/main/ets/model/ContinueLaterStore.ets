/**
 * ContinueLaterStore.ets —— v2.76「稍后再看」按库清单（唯一新增持久状态，76.3）。
 *
 * 沿用既有 file_tree_state 偏好店（与收藏 / 置顶同店），每库一个键 `later_<vaultId>`，
 * 只存相对路径数组（最近加入在前），不存正文 / 标题，不新增权限、数据库或网络。
 * 只写本库键，不触碰同店其他偏好；格式损坏 / 空 / 重复路径读取时兜底。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

export class ContinueLaterStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'file_tree_state';

  constructor(context: common.UIAbilityContext) {
    super(context, ContinueLaterStore.PREF_NAME);
  }

  /** 读取本库清单（最近加入在前）；非法 JSON / 非数组按空清单兜底，去重保序。 */
  load(vaultId: string): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    const raw: string = this.getString(this.keyOf(vaultId), '[]');
    try {
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const values: Object[] = parsed as Object[];
      const paths: string[] = [];
      for (let i = 0; i < values.length; i++) {
        if (typeof values[i] === 'string') {
          const path: string = values[i] as string;
          if (path.length > 0 && paths.indexOf(path) < 0) {
            paths.push(path);
          }
        }
      }
      return paths;
    } catch (error) {
      return [];
    }
  }

  save(vaultId: string, paths: string[]): boolean {
    if (vaultId.length === 0) {
      return false;
    }
    return this.putString(this.keyOf(vaultId), JSON.stringify(paths));
  }

  isLater(vaultId: string, relPath: string): boolean {
    return vaultId.length > 0 && relPath.length > 0 && this.load(vaultId).indexOf(relPath) >= 0;
  }

  /** 加入 / 移出；返回 true = 新加入，false = 已移出（幂等，重复加入 / 移除不重复写）。 */
  toggle(vaultId: string, relPath: string): boolean {
    if (vaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    const current: string[] = this.load(vaultId);
    const index: number = current.indexOf(relPath);
    if (index >= 0) {
      const next: string[] = [];
      for (let i = 0; i < current.length; i++) {
        if (current[i] !== relPath) {
          next.push(current[i]);
        }
      }
      this.save(vaultId, next);
      return false;
    }
    const next: string[] = [relPath];
    for (let i = 0; i < current.length; i++) {
      if (current[i] !== relPath) {
        next.push(current[i]);
      }
    }
    this.save(vaultId, next);
    return true;
  }

  remove(vaultId: string, relPath: string): boolean {
    if (vaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    const current: string[] = this.load(vaultId);
    if (current.indexOf(relPath) < 0) {
      return false;
    }
    const next: string[] = [];
    for (let i = 0; i < current.length; i++) {
      if (current[i] !== relPath) {
        next.push(current[i]);
      }
    }
    this.save(vaultId, next);
    return true;
  }

  /** 只保留仍在线存在的路径并去重；有脏项才回写本库键，不碰其他偏好。 */
  prune(vaultId: string, validPaths: string[]): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    for (let i = 0; i < current.length; i++) {
      const path: string = current[i];
      if (validPaths.indexOf(path) >= 0 && next.indexOf(path) < 0) {
        next.push(path);
      }
    }
    if (next.length !== current.length) {
      this.save(vaultId, next);
      return next;
    }
    for (let i = 0; i < current.length; i++) {
      if (next[i] !== current[i]) {
        this.save(vaultId, next);
        break;
      }
    }
    return next;
  }

  /** 删除 / 回收 / 永久删除后清理：文件精确匹配，目录连同前缀条目一并移除。 */
  removeForPath(vaultId: string, relPath: string, isDir: boolean): boolean {
    if (vaultId.length === 0 || relPath.length === 0) {
      return false;
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    let changed: boolean = false;
    for (let i = 0; i < current.length; i++) {
      const path: string = current[i];
      if (path === relPath || (isDir && path.startsWith(relPath + '/'))) {
        changed = true;
      } else {
        next.push(path);
      }
    }
    if (changed) {
      this.save(vaultId, next);
    }
    return changed;
  }

  removePaths(vaultId: string, paths: string[]): boolean {
    if (vaultId.length === 0 || paths.length === 0) {
      return false;
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    let changed: boolean = false;
    for (let i = 0; i < current.length; i++) {
      if (paths.indexOf(current[i]) >= 0) {
        changed = true;
      } else {
        next.push(current[i]);
      }
    }
    if (changed) {
      this.save(vaultId, next);
    }
    return changed;
  }

  /** 改名 / 移动跟随新路径（同收藏 retarget 口径），顺带去重保序。 */
  retarget(vaultId: string, oldPath: string, newPath: string, isDir: boolean): boolean {
    if (vaultId.length === 0 || oldPath === newPath || newPath.length === 0) {
      return false;
    }
    const current: string[] = this.load(vaultId);
    const next: string[] = [];
    let changed: boolean = false;
    for (let i = 0; i < current.length; i++) {
      const path: string = current[i];
      let updated: string = path;
      if (path === oldPath || (isDir && path.startsWith(oldPath + '/'))) {
        updated = newPath + path.substring(oldPath.length);
        changed = true;
      }
      if (next.indexOf(updated) < 0) {
        next.push(updated);
      } else {
        changed = true;
      }
    }
    if (changed) {
      this.save(vaultId, next);
    }
    return changed;
  }

  private keyOf(vaultId: string): string {
    return 'later_' + vaultId;
  }
}
