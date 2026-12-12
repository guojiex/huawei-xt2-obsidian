/** Tracks unsaved editor buffers by pane, vault and note path for background note tools. */
export class WorkspaceEditGuard {
  private static readonly unsaved: Set<string> = new Set<string>();

  static mark(pane: string, vaultId: string, path: string): void {
    if (vaultId.length === 0 || path.length === 0) {
      return;
    }
    WorkspaceEditGuard.unsaved.add(WorkspaceEditGuard.key(pane, vaultId, path));
  }

  static clear(pane: string, vaultId: string, path: string): void {
    if (vaultId.length === 0 || path.length === 0) {
      return;
    }
    WorkspaceEditGuard.unsaved.delete(WorkspaceEditGuard.key(pane, vaultId, path));
  }

  static isUnsaved(vaultId: string, path: string): boolean {
    return WorkspaceEditGuard.unsaved.has(WorkspaceEditGuard.key('left', vaultId, path)) ||
      WorkspaceEditGuard.unsaved.has(WorkspaceEditGuard.key('right', vaultId, path));
  }

  /**
   * v2.47：清除指定库的全部未保存守卫（左右两栏）。仅用于用户已显式二次确认的
   * 「丢弃本地改动并对齐远端」——此时本地未提交内容按用户意图作废，外部变更重读链路
   * 不得再因守卫而跳过打开栏的强制重读。
   */
  static clearVault(vaultId: string): void {
    if (vaultId.length === 0) {
      return;
    }
    // key 形如 ["left","<vaultId>","<path>"]，对库段做前缀匹配，左右两栏一并清除。
    const leftPrefix: string = '["left","' + vaultId + '"';
    const rightPrefix: string = '["right","' + vaultId + '"';
    WorkspaceEditGuard.unsaved.forEach((key: string): void => {
      if (key.startsWith(leftPrefix) || key.startsWith(rightPrefix)) {
        WorkspaceEditGuard.unsaved.delete(key);
      }
    });
  }

  private static key(pane: string, vaultId: string, path: string): string {
    return JSON.stringify([pane, vaultId, path]);
  }
}
