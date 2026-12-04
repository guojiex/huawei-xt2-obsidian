/**
 * WorkspaceSessionStore.ets —— 保存可安全重建的笔记工作区 UI 状态（v0.9 9.12）。
 * 不保存笔记正文、临时搜索词、草稿或弹层状态。
 * v1.47 47.4：会话按库隔离（`vault_<id>` 每库键 + `latest` 冷启动键），
 * 切换知识库时各库恢复自己上次的工作区，互不覆盖。
 */
import { common } from '@kit.AbilityKit';
import { BasePreferenceStore } from './BasePreferenceStore';

export interface WorkspaceSession {
  schemaVersion: number;
  vaultId: string;
  leftPath: string;
  rightPath: string;
  leftMode: string;
  rightEditing: boolean;
  activePane: string;
  rightPaneIntentionallyEmpty: boolean;
  referenceVisible: boolean;
  sidebarCollapsed: boolean;
  drawerOpen: boolean;
  focused: boolean;
  sidebarTab: string;
  selectedChapterOffset: number;
  leftEditorScrollTop: number;
  leftPreviewScrollTop: number;
  rightEditorScrollTop: number;
  rightPreviewScrollTop: number;
}

export interface WorkspaceSessionPaths {
  leftPath: string;
  rightPath: string;
}

/** 单屏只恢复上次实际可见的栏；路径必须属于当前库的有效 Markdown 列表。 */
export function workspaceSessionPaths(session: WorkspaceSession, singleScreen: boolean,
  validPaths: string[]): WorkspaceSessionPaths {
  const leftPath: string = singleScreen && session.activePane === 'right' ? '' : session.leftPath;
  const rightPath: string = singleScreen && session.activePane === 'left' ? '' : session.rightPath;
  return {
    leftPath: validPaths.indexOf(leftPath) >= 0 ? leftPath : '',
    rightPath: validPaths.indexOf(rightPath) >= 0 ? rightPath : ''
  };
}

/** Each pane recovers independently; an unreadable note must not clear its sibling pane. */
export async function restoreWorkspacePane(path: string, open: (path: string) => Promise<boolean>,
  clear: () => Promise<void>): Promise<boolean> {
  if (path.length > 0) {
    try {
      if (await open(path)) {
        return true;
      }
    } catch (error) {
      // Keep failures local to the pane being restored.
    }
  }
  try {
    await clear();
  } catch (error) {
    // A failed empty-state bridge update must not prevent restoring the sibling pane.
  }
  return false;
}

/** Preferences 中的 JSON 先完整校验，再进入 ArkTS 严格模型。 */
export function parseWorkspaceSession(raw: string): WorkspaceSession | null {
  try {
    const value: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    if (value['schemaVersion'] !== 1 || typeof value['vaultId'] !== 'string' ||
      (value['vaultId'] as string).length === 0 || typeof value['leftPath'] !== 'string' ||
      typeof value['rightPath'] !== 'string' || typeof value['leftMode'] !== 'string' ||
      (value['leftMode'] !== 'edit' && value['leftMode'] !== 'preview') ||
      typeof value['rightEditing'] !== 'boolean' || typeof value['activePane'] !== 'string' ||
      (value['activePane'] !== 'left' && value['activePane'] !== 'right') ||
      (typeof value['rightPaneIntentionallyEmpty'] !== 'undefined' &&
        typeof value['rightPaneIntentionallyEmpty'] !== 'boolean') ||
      typeof value['referenceVisible'] !== 'boolean' || typeof value['sidebarCollapsed'] !== 'boolean' ||
      typeof value['drawerOpen'] !== 'boolean' || typeof value['focused'] !== 'boolean' ||
      typeof value['sidebarTab'] !== 'string' ||
      (value['sidebarTab'] !== 'files' && value['sidebarTab'] !== 'chapters') ||
      typeof value['selectedChapterOffset'] !== 'number' ||
      !Number.isInteger(value['selectedChapterOffset'] as number) ||
      (value['selectedChapterOffset'] as number) < -1) {
      return null;
    }
    const scrollKeys: string[] = ['leftEditorScrollTop', 'leftPreviewScrollTop',
      'rightEditorScrollTop', 'rightPreviewScrollTop'];
    for (let i: number = 0; i < scrollKeys.length; i++) {
      const top: Object = value[scrollKeys[i]];
      if (typeof top !== 'number' || !Number.isFinite(top as number) || (top as number) < 0) {
        return null;
      }
    }
    return {
      schemaVersion: 1,
      vaultId: value['vaultId'] as string,
      leftPath: value['leftPath'] as string,
      rightPath: value['rightPath'] as string,
      leftMode: value['leftMode'] as string,
      rightEditing: value['rightEditing'] as boolean,
      activePane: value['activePane'] as string,
      rightPaneIntentionallyEmpty: typeof value['rightPaneIntentionallyEmpty'] === 'boolean'
        ? value['rightPaneIntentionallyEmpty'] as boolean : false,
      referenceVisible: value['referenceVisible'] as boolean,
      sidebarCollapsed: value['sidebarCollapsed'] as boolean,
      drawerOpen: value['drawerOpen'] as boolean,
      focused: value['focused'] as boolean,
      sidebarTab: value['sidebarTab'] as string,
      selectedChapterOffset: value['selectedChapterOffset'] as number,
      leftEditorScrollTop: value['leftEditorScrollTop'] as number,
      leftPreviewScrollTop: value['leftPreviewScrollTop'] as number,
      rightEditorScrollTop: value['rightEditorScrollTop'] as number,
      rightPreviewScrollTop: value['rightPreviewScrollTop'] as number
    };
  } catch (error) {
    return null;
  }
}

export class WorkspaceSessionStore extends BasePreferenceStore {
  static readonly PREF_NAME: string = 'workspace_session';
  private static readonly PREF_KEY: string = 'latest';

  /** v1.47 47.4：每库会话键 —— 切库时各库独立恢复上次工作区。 */
  private static vaultKey(vaultId: string): string {
    return 'vault_' + vaultId;
  }

  constructor(context: common.UIAbilityContext) {
    super(context, WorkspaceSessionStore.PREF_NAME);
  }

  load(): WorkspaceSession | null {
    const session: WorkspaceSession | null =
      parseWorkspaceSession(this.getString(WorkspaceSessionStore.PREF_KEY, ''));
    if (session !== null) {
      // 老版本升级迁移：latest 里的会话补写到每库键，避免首次切库即被覆盖丢失。
      const key: string = WorkspaceSessionStore.vaultKey(session.vaultId);
      if (this.getString(key, '').length === 0) {
        this.putString(key, JSON.stringify(session));
      }
    }
    return session;
  }

  /** 目标库的会话：优先每库键；升级前只存过 latest 时按 vaultId 匹配回退。 */
  loadFor(vaultId: string): WorkspaceSession | null {
    if (vaultId.length === 0) {
      return null;
    }
    const perVault: WorkspaceSession | null =
      parseWorkspaceSession(this.getString(WorkspaceSessionStore.vaultKey(vaultId), ''));
    if (perVault !== null) {
      return perVault;
    }
    const latest: WorkspaceSession | null =
      parseWorkspaceSession(this.getString(WorkspaceSessionStore.PREF_KEY, ''));
    return latest !== null && latest.vaultId === vaultId ? latest : null;
  }

  save(session: WorkspaceSession): boolean {
    const raw: string = JSON.stringify(session);
    const latestSaved: boolean = this.putString(WorkspaceSessionStore.PREF_KEY, raw);
    const vaultSaved: boolean = this.putString(WorkspaceSessionStore.vaultKey(session.vaultId), raw);
    return latestSaved && vaultSaved;
  }

  /** 库改名（id 变化）后迁移每库会话；latest 仍指向旧 id 时一并改写，防冷启动误判库不存在。 */
  retargetVault(oldId: string, newId: string): void {
    if (oldId.length === 0 || newId.length === 0 || oldId === newId) {
      return;
    }
    const session: WorkspaceSession | null =
      parseWorkspaceSession(this.getString(WorkspaceSessionStore.vaultKey(oldId), ''));
    if (session !== null) {
      session.vaultId = newId;
      // 新键写入成功才删旧键，避免迁移中途失败丢会话。
      if (this.putString(WorkspaceSessionStore.vaultKey(newId), JSON.stringify(session))) {
        this.deleteKey(WorkspaceSessionStore.vaultKey(oldId));
      }
    }
    const latest: WorkspaceSession | null =
      parseWorkspaceSession(this.getString(WorkspaceSessionStore.PREF_KEY, ''));
    if (latest !== null && latest.vaultId === oldId) {
      latest.vaultId = newId;
      this.putString(WorkspaceSessionStore.PREF_KEY, JSON.stringify(latest));
    }
  }

  /** 删库时清理其每库会话，避免 Preferences 键泄漏。 */
  removeFor(vaultId: string): void {
    if (vaultId.length === 0) {
      return;
    }
    this.deleteKey(WorkspaceSessionStore.vaultKey(vaultId));
  }
}
