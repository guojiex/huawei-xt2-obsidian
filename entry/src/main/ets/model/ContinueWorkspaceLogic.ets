/**
 * ContinueWorkspaceLogic.ets —— v2.76 继续写工作台纯逻辑（零 @kit / UI / this）。
 *
 * 口径真源：docs/releases/v2.76/需求文档.md D2–D5、76.2–76.4。
 * 只做路径选择 / 投影 / 排序 / 候选池与随机抽取；文件读取与偏好写在 Service / Store。
 */

export interface ContinueNoteRow {
  path: string;
  title: string;
  folder: string;
  mtimeSec: number;
  timeLabel: string;
}

export interface ContinueSelection {
  recent: string[];
  favorites: string[];
  later: string[];
  cleanedLater: string[];
  candidates: string[];
}

export class ContinueWorkspaceLogic {
  static readonly RECENT_LIMIT: number = 5;

  static isOnlineMarkdownPath(relPath: string): boolean {
    if (relPath.length === 0 || relPath.charAt(0) === '.' || relPath.indexOf('/.') >= 0) {
      return false;
    }
    const lower: string = relPath.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  /** 从 allNotes 与注入的 mtime 口径选出最近编辑 / 收藏投影 / 稍后再看 / 回看候选池。 */
  static select(allNotes: string[], mtimeOf: (path: string) => number,
    favoritePaths: string[], laterPaths: string[], allowLaterCleanup: boolean): ContinueSelection {
    const valid: string[] = [];
    const seen: Map<string, boolean> = new Map<string, boolean>();
    for (let i = 0; i < allNotes.length; i++) {
      const path: string = allNotes[i];
      if (typeof path !== 'string' || path.length === 0 || !ContinueWorkspaceLogic.isOnlineMarkdownPath(path) ||
        seen.has(path)) {
        continue;
      }
      seen.set(path, true);
      valid.push(path);
    }

    // 最近编辑：mtime 降序，同时间按相对路径升序稳定。
    const recentCandidates: string[] = [];
    for (let i = 0; i < valid.length; i++) {
      const path: string = valid[i];
      const mtime: number = mtimeOf(path);
      if (typeof mtime === 'number' && Number.isFinite(mtime)) {
        recentCandidates.push(path);
      }
    }
    recentCandidates.sort((a: string, b: string): number => {
      const diff: number = mtimeOf(b) - mtimeOf(a);
      if (diff !== 0) {
        return diff > 0 ? 1 : -1;
      }
      if (a === b) {
        return 0;
      }
      return a < b ? -1 : 1;
    });
    const recent: string[] = recentCandidates.slice(0, ContinueWorkspaceLogic.RECENT_LIMIT);

    // 收藏：读取既有顺序（存储为收藏先后，界面逆序 = 最新收藏在前），只读投影。
    const favorites: string[] = [];
    const favSeen: Map<string, boolean> = new Map<string, boolean>();
    for (let i = favoritePaths.length - 1; i >= 0; i--) {
      const path: string = favoritePaths[i];
      if (typeof path !== 'string' || path.length === 0 || favSeen.has(path) || !seen.has(path)) {
        continue;
      }
      favSeen.set(path, true);
      favorites.push(path);
    }

    // 稍后再看：存储即最近加入在前，过滤现存且去重；cleanedLater 为应回写的干净列表。
    const later: string[] = [];
    const laterSeen: Map<string, boolean> = new Map<string, boolean>();
    for (let i = 0; i < laterPaths.length; i++) {
      const path: string = laterPaths[i];
      if (typeof path !== 'string' || path.length === 0 || laterSeen.has(path) || !seen.has(path)) {
        continue;
      }
      laterSeen.set(path, true);
      later.push(path);
    }
    const cleanedLater: string[] = allowLaterCleanup ? later.slice() : laterPaths.slice();

    // 回看候选池：不在最近编辑前 5、收藏、稍后再看里的现存在线 Markdown。
    const taken: Map<string, boolean> = new Map<string, boolean>();
    for (let i = 0; i < recent.length; i++) {
      taken.set(recent[i], true);
    }
    for (let i = 0; i < favorites.length; i++) {
      taken.set(favorites[i], true);
    }
    for (let i = 0; i < later.length; i++) {
      taken.set(later[i], true);
    }
    const candidates: string[] = [];
    for (let i = 0; i < valid.length; i++) {
      if (!taken.has(valid[i])) {
        candidates.push(valid[i]);
      }
    }
    const selection: ContinueSelection = {
      recent: recent,
      favorites: favorites,
      later: later,
      cleanedLater: cleanedLater,
      candidates: candidates
    };
    return selection;
  }

  /** 从候选池按可注入随机值取一篇；空池或非法随机值返回空串。 */
  static pickOld(candidates: string[], randomValue: number): string {
    if (candidates.length === 0) {
      return '';
    }
    let roll: number = typeof randomValue === 'number' && Number.isFinite(randomValue) ? randomValue : 0;
    if (roll < 0) {
      roll = 0;
    }
    if (roll >= 1) {
      roll = 0.999999999;
    }
    const index: number = Math.floor(roll * candidates.length);
    return candidates[Math.min(candidates.length - 1, Math.max(0, index))];
  }

  static rowOf(path: string, mtimeSec: number, nowMs: number): ContinueNoteRow {
    const slash: number = path.lastIndexOf('/');
    const name: string = slash >= 0 ? path.substring(slash + 1) : path;
    let title: string = name;
    const lower: string = name.toLowerCase();
    if (lower.endsWith('.markdown')) {
      title = name.substring(0, name.length - '.markdown'.length);
    } else if (lower.endsWith('.md')) {
      title = name.substring(0, name.length - '.md'.length);
    }
    const folder: string = slash > 0 ? path.substring(0, slash) : '根目录';
    const row: ContinueNoteRow = {
      path: path,
      title: title.length > 0 ? title : name,
      folder: folder,
      mtimeSec: mtimeSec,
      timeLabel: ContinueWorkspaceLogic.timeLabel(mtimeSec, nowMs)
    };
    return row;
  }

  static timeLabel(mtimeSec: number, nowMs: number): string {
    if (typeof mtimeSec !== 'number' || !Number.isFinite(mtimeSec) || mtimeSec <= 0) {
      return '';
    }
    const date: Date = new Date(mtimeSec * 1000);
    const now: Date = new Date(nowMs);
    const month: string = (date.getMonth() + 1).toString().padStart(2, '0');
    const day: string = date.getDate().toString().padStart(2, '0');
    if (date.getFullYear() === now.getFullYear()) {
      const hour: string = date.getHours().toString().padStart(2, '0');
      const minute: string = date.getMinutes().toString().padStart(2, '0');
      return month + '-' + day + ' ' + hour + ':' + minute;
    }
    return date.getFullYear().toString() + '-' + month + '-' + day;
  }
}
