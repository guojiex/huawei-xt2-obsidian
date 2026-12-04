/**
 * RecentOpenStore.ets —— 按库保存最近成功打开的笔记路径（v0.4）。
 * 只存库内相对路径，不存正文；读取时用当前库的有效 Markdown 候选清理失效项。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

export class RecentOpenStore extends BasePreferenceStore {
  static readonly LIMIT: number = 10;
  static readonly PREF_NAME: string = 'recent_open_state';

  constructor(context: common.UIAbilityContext) {
    super(context, RecentOpenStore.PREF_NAME);
  }

  /** 过滤已删除或移动的路径；存储 key 按 vaultId 隔离。 */
  load(vaultId: string, validPaths: string[]): string[] {
    const stored: string[] = this.read(vaultId);
    const valid: string[] = [];
    for (let i = 0; i < stored.length; i++) {
      if (validPaths.indexOf(stored[i]) >= 0 && valid.indexOf(stored[i]) < 0) {
        valid.push(stored[i]);
      }
    }
    if (!this.samePaths(stored, valid)) {
      this.write(vaultId, valid);
    }
    return valid;
  }

  /** 仅在文件成功读取并载入编辑器后调用。 */
  record(vaultId: string, relPath: string): void {
    if (vaultId.length === 0 || relPath.length === 0) {
      return;
    }
    const next: string[] = [relPath];
    const stored: string[] = this.read(vaultId);
    for (let i = 0; i < stored.length && next.length < RecentOpenStore.LIMIT; i++) {
      if (stored[i] !== relPath && next.indexOf(stored[i]) < 0) {
        next.push(stored[i]);
      }
    }
    this.write(vaultId, next);
  }

  /** 每库、每栏只保留最近一次关闭的路径。 */
  recordClosed(vaultId: string, pane: string, relPath: string): void {
    if (vaultId.length === 0 || relPath.length === 0 || !this.isPane(pane)) {
      return;
    }
    this.writeClosed(vaultId, pane, relPath);
  }

  /** 已删除或移动的关闭目标不再提供重新打开入口。 */
  loadClosed(vaultId: string, pane: string, validPaths: string[]): string {
    if (vaultId.length === 0 || !this.isPane(pane)) {
      return '';
    }
    const path: string = this.getString(this.closedKey(vaultId, pane), '');
    if (path.length === 0) {
      return '';
    }
    if (validPaths.indexOf(path) >= 0) {
      return path;
    }
    this.writeClosed(vaultId, pane, '');
    return '';
  }

  clearClosed(vaultId: string, pane: string): void {
    if (vaultId.length > 0 && this.isPane(pane)) {
      this.writeClosed(vaultId, pane, '');
    }
  }

  /** 改名或移动成功后同步更新对应历史路径，避免留下旧入口。 */
  retarget(vaultId: string, oldPath: string, newPath: string, isDir: boolean): void {
    if (vaultId.length === 0 || oldPath === newPath) {
      return;
    }
    const stored: string[] = this.read(vaultId);
    const next: string[] = [];
    for (let i = 0; i < stored.length; i++) {
      const path: string = stored[i];
      let updated: string = path;
      if (path === oldPath || (isDir && path.startsWith(oldPath + '/'))) {
        updated = newPath + path.substring(oldPath.length);
      }
      if (next.indexOf(updated) < 0 && next.length < RecentOpenStore.LIMIT) {
        next.push(updated);
      }
    }
    this.write(vaultId, next);
    for (const pane of ['left', 'right']) {
      const closed: string = this.getString(this.closedKey(vaultId, pane), '');
      if (closed === oldPath || (isDir && closed.startsWith(oldPath + '/'))) {
        this.writeClosed(vaultId, pane, newPath + closed.substring(oldPath.length));
      }
    }
  }

  private read(vaultId: string): string[] {
    if (vaultId.length === 0) {
      return [];
    }
    try {
      const raw: string = this.getString('recent_' + vaultId, '[]');
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const values: Object[] = parsed as Object[];
      const paths: string[] = [];
      for (let i = 0; i < values.length && paths.length < RecentOpenStore.LIMIT; i++) {
        if (typeof values[i] === 'string' && paths.indexOf(values[i] as string) < 0) {
          paths.push(values[i] as string);
        }
      }
      return paths;
    } catch (error) {
      return [];
    }
  }

  private write(vaultId: string, paths: string[]): void {
    if (vaultId.length === 0) {
      return;
    }
    this.putString('recent_' + vaultId, JSON.stringify(paths));
  }

  private isPane(pane: string): boolean {
    return pane === 'left' || pane === 'right';
  }

  private closedKey(vaultId: string, pane: string): string {
    return 'recent_closed_' + vaultId + '_' + pane;
  }

  private writeClosed(vaultId: string, pane: string, path: string): void {
    if (vaultId.length === 0 || !this.isPane(pane)) {
      return;
    }
    this.putString(this.closedKey(vaultId, pane), path);
  }

  private samePaths(left: string[], right: string[]): boolean {
    if (left.length !== right.length) {
      return false;
    }
    for (let i = 0; i < left.length; i++) {
      if (left[i] !== right[i]) {
        return false;
      }
    }
    return true;
  }
}
