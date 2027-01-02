/**
 * ContinueWorkspaceService.ets —— v2.76 继续写工作台数据读取编排（76.2 / 76.3）。
 *
 * 只读当前库在线 Markdown（VaultAccess.allNotes / stat / snapshotReport）：
 * - 最近编辑以真实文件 mtime 由新到旧（不读 / 不写 RecentOpenStore，不改 mtime）；
 * - 收藏只读投影 FavoriteStore 既有顺序；稍后再看读 ContinueLaterStore，并在可靠快照下清理脏项；
 * - 回看候选池与随机抽取在纯逻辑 ContinueWorkspaceLogic；
 * - 分块让出事件循环，不阻塞 UI；整体失败收敛为 failed，不抛出、不伪装成空库；
 * - 不读笔记正文、不写文件、不写日志 / 埋点 / 网络。
 */
import { VaultAccess, VaultFileStat, VaultSnapshotReport } from './VaultAccess';
import { VaultRegistry } from './VaultRegistry';
import { FavoriteStore } from './FileTreeStores';
import { ContinueLaterStore } from './ContinueLaterStore';
import {
  ContinueNoteRow,
  ContinueSelection,
  ContinueWorkspaceLogic
} from './ContinueWorkspaceLogic';

export interface ContinueWorkspaceData {
  vaultId: string;
  failed: boolean;
  totalNotes: number;
  recent: ContinueNoteRow[];
  favorites: ContinueNoteRow[];
  later: ContinueNoteRow[];
  candidates: string[];
}

const CONTINUE_STAT_CHUNK: number = 20;

function emptyContinueData(vaultId: string, failed: boolean): ContinueWorkspaceData {
  const data: ContinueWorkspaceData = {
    vaultId: vaultId,
    failed: failed,
    totalNotes: 0,
    recent: [],
    favorites: [],
    later: [],
    candidates: []
  };
  return data;
}

export class ContinueWorkspaceService {
  static async loadFor(registry: VaultRegistry, vaultId: string,
    favoriteStore: FavoriteStore, laterStore: ContinueLaterStore): Promise<ContinueWorkspaceData> {
    if (vaultId.length === 0) {
      return emptyContinueData(vaultId, false);
    }
    try {
      const access: VaultAccess = registry.accessFor(vaultId);
      const report: VaultSnapshotReport = access.snapshotReport();
      if (report.failed) {
        return emptyContinueData(vaultId, true);
      }
      const allNotes: string[] = access.allNotes();
      if (!Array.isArray(allNotes)) {
        return emptyContinueData(vaultId, true);
      }
      const mtimes: Map<string, number> = new Map<string, number>();
      const validPaths: string[] = [];
      for (let i = 0; i < allNotes.length; i++) {
        const path: string = allNotes[i];
        if (typeof path === 'string' && ContinueWorkspaceLogic.isOnlineMarkdownPath(path) &&
          !mtimes.has(path)) {
          try {
            const meta: VaultFileStat | null = access.stat(path);
            if (meta !== null && meta !== undefined && !meta.isDir &&
              typeof meta.mtimeSec === 'number' && Number.isFinite(meta.mtimeSec)) {
              mtimes.set(path, meta.mtimeSec);
              validPaths.push(path);
            }
          } catch (statError) {
            // 单篇 stat 失败视为不可访问，不冒死行也不拖垮整页。
          }
        }
        if ((i + 1) % CONTINUE_STAT_CHUNK === 0) {
          await new Promise<void>((resolve: () => void): void => {
            setTimeout(resolve, 0);
          });
        }
      }
      let laterStored: string[] = laterStore.load(vaultId);
      if (!report.truncated) {
        // 可靠快照下清理已删除 / 移动留下的脏项，防止新同名文件出现时错误复活。
        laterStored = laterStore.prune(vaultId, validPaths);
      }
      const favoritesStored: string[] = favoriteStore.load(vaultId);
      const selection: ContinueSelection = ContinueWorkspaceLogic.select(validPaths,
        (path: string): number => mtimes.get(path) ?? 0, favoritesStored, laterStored, !report.truncated);
      if (!report.truncated && ContinueWorkspaceService.differs(selection.cleanedLater, laterStored)) {
        laterStore.save(vaultId, selection.cleanedLater);
      }
      const nowMs: number = Date.now();
      const recent: ContinueNoteRow[] = [];
      for (let i = 0; i < selection.recent.length; i++) {
        const path: string = selection.recent[i];
        recent.push(ContinueWorkspaceLogic.rowOf(path, mtimes.get(path) ?? 0, nowMs));
      }
      const favorites: ContinueNoteRow[] = [];
      for (let i = 0; i < selection.favorites.length; i++) {
        favorites.push(ContinueWorkspaceLogic.rowOf(selection.favorites[i], 0, nowMs));
      }
      const later: ContinueNoteRow[] = [];
      for (let i = 0; i < selection.later.length; i++) {
        later.push(ContinueWorkspaceLogic.rowOf(selection.later[i], 0, nowMs));
      }
      const data: ContinueWorkspaceData = {
        vaultId: vaultId,
        failed: false,
        totalNotes: validPaths.length,
        recent: recent,
        favorites: favorites,
        later: later,
        candidates: selection.candidates.slice()
      };
      return data;
    } catch (error) {
      return emptyContinueData(vaultId, true);
    }
  }

  private static differs(a: string[], b: string[]): boolean {
    if (a.length !== b.length) {
      return true;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) {
        return true;
      }
    }
    return false;
  }
}
