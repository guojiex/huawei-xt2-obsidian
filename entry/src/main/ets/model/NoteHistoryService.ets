/**
 * NoteHistoryService.ets —— 版本历史与恢复的存储层（v2.17 · 17.1）
 *
 * 快照只进 App 私有目录 filesDir/note-history/<vaultKey>/<relPath>.h/（同 trash /
 * drafts 先例，硬约束 14 延伸）：不进库目录，不污染 Git 同步、分享 / 导出 ZIP、
 * 外部目录授权；外部目录库同样只写 App 私有目录。备份链路（v1.66 / v2.10）不含
 * 本根，零改动。
 *
 * 留档口径（v2.2 §2.2.4，本版实现）：
 *  - 三类来源：auto（自动保存成功后留档，同笔记最小间隔 10 分钟，常量写死）、
 *    manual（「保存当前版本」，不节流）、pre_restore（恢复前留档，不节流）；
 *  - 每篇上限 20 份，超出按最旧淘汰，三类一视同仁（不做手动豁免）；
 *  - 元数据（来源 / 时间戳 / 字数）存 index.json，正文本体存快照文件。
 *
 * 相邻去重（v2.63）：节流判定通过后，若新快照正文与最新一条快照（entries[0]，
 * index 按时间倒序）严格相同，则不新增条目、不写新快照文件，只把该条 timestamp
 * 推进到本次留档时刻（id / source / wordCount 不变），返回 'deduped'；只比最新
 * 一条，不做全量历史扫描。最新快照文件缺失时回落正常新增，不抛错。
 *
 * 删除联动：回收站移动 / 恢复不动历史（路径未变）；永久删除 → 历史一并清除；
 * 改名 / 移动 → 历史跟随（同 v1.54 收藏 retarget 先例）。
 *
 * 写入走 atomicWriteText（硬约束 15：更新已有文件失败必须保留旧内容）；
 * 与 NoteDraftService 同套路：静态类 + 串行 writeChain，读（list / readSnapshot）
 * 同步短读不排队。
 */
import fileIo from '@ohos.file.fs';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { atomicWriteText } from '../common/AtomicWrite';
import { VaultRegistry } from './VaultRegistry';
import { countNonWhitespace } from './VaultStatsService';

/** 快照来源。 */
export type NoteHistorySource = 'auto' | 'manual' | 'pre_restore';

/**
 * saveSnapshot 结果（v2.63 三态化，替代原 boolean）：
 *  - added：新增一条快照（含原 true 的全部路径）；
 *  - deduped：新正文与最新快照严格相同，未新增条目，只推进了该条 timestamp；
 *  - throttled：auto 节流未过，未做任何写入（原 false 路径）。
 */
export type NoteHistorySaveResult = 'added' | 'deduped' | 'throttled';

/** 单条历史版本元数据（index.json entries 项）。 */
export interface NoteHistoryEntry {
  id: string;
  source: NoteHistorySource;
  /** 留档时刻（ms，Date.now()）。 */
  timestamp: number;
  /** 快照正文去掉空白字符后的字符数（countNonWhitespace 口径）。 */
  wordCount: number;
}

interface NoteHistoryIndex {
  version: number;
  entries: NoteHistoryEntry[];
}

/** JSON.parse 的原始形状（字段全部可选，读取后逐项校验再进严格模型）。 */
interface NoteHistoryIndexRaw {
  version?: number;
  entries?: NoteHistoryEntryRaw[];
}

interface NoteHistoryEntryRaw {
  id?: string;
  source?: string;
  timestamp?: number;
  wordCount?: number;
}

/** 每篇笔记保留上限（v2.2 口径，版本内常量，不做设置项）。 */
export const NOTE_HISTORY_MAX_SNAPSHOTS: number = 20;

/** 同一笔记两次 auto 留档的最小间隔（10 分钟，v2.2 口径，版本内常量）。 */
export const NOTE_HISTORY_AUTO_INTERVAL_MS: number = 10 * 60 * 1000;

const INDEX_FILE: string = 'index.json';

export class NoteHistoryService {
  private static writeChain: Promise<void> = Promise.resolve();
  private static readonly DOMAIN: number = 0x0000;
  private static readonly TAG: string = 'NoteHistoryService';

  /**
   * 留档一份快照。auto 来源受 NOTE_HISTORY_AUTO_INTERVAL_MS 节流（依据已持久化的
   * index，重启后同样生效）；manual / pre_restore 不节流。超上限按最旧淘汰
   * （三类一视同仁，淘汰即删快照文件）。
   *
   * v2.63 相邻去重：节流通过后，若最新一条快照（entries[0]）正文与 content 严格
   * 相同，只推进该条 timestamp、不新增条目 / 快照文件，返回 'deduped'；最新快照
   * 文件缺失（index 残留）时不判同，回落正常新增。返回值三态见
   * NoteHistorySaveResult。
   */
  static saveSnapshot(registry: VaultRegistry, vaultId: string, relPath: string,
    content: string, source: NoteHistorySource): Promise<NoteHistorySaveResult> {
    return NoteHistoryService.enqueue<NoteHistorySaveResult>(
      async (): Promise<NoteHistorySaveResult> => {
        const index: NoteHistoryIndex = NoteHistoryService.readIndexAt(
          registry.resolveHistorySnapshotIn(vaultId, relPath, INDEX_FILE));
        const now: number = Date.now();
        if (source === 'auto' && !NoteHistoryService.autoIntervalElapsed(index.entries, now)) {
          return 'throttled';
        }
        if (NoteHistoryService.isDuplicateOfLatest(registry, vaultId, relPath,
          index.entries, content)) {
          const next: NoteHistoryEntry[] = index.entries.slice();
          next[0] = {
            id: next[0].id,
            source: next[0].source,
            timestamp: now,
            wordCount: next[0].wordCount
          };
          await NoteHistoryService.writeIndex(registry, vaultId, relPath, next);
          hilog.info(NoteHistoryService.DOMAIN, NoteHistoryService.TAG,
            '历史快照与最新版本内容一致，仅更新保存时间 source=%{public}s', source);
          return 'deduped';
        }
        NoteHistoryService.ensureNoteDir(registry, vaultId, relPath);
        const id: string = NoteHistoryService.uniqueSnapshotId(registry, vaultId, relPath, now);
        const snapshotPath: string = registry.resolveHistorySnapshotIn(vaultId, relPath, id + '.md');
        await atomicWriteText(snapshotPath, content, { timeoutMessage: '历史快照写入回调超时' });
        const entry: NoteHistoryEntry = {
          id: id,
          source: source,
          timestamp: now,
          wordCount: countNonWhitespace(content)
        };
        const nextEntries: NoteHistoryEntry[] = index.entries.concat([entry]);
        NoteHistoryService.evictOverLimit(registry, vaultId, relPath, nextEntries);
        await NoteHistoryService.writeIndex(registry, vaultId, relPath, nextEntries);
        hilog.info(NoteHistoryService.DOMAIN, NoteHistoryService.TAG,
          '历史快照写入完成 source=%{public}s', source);
        return 'added';
      });
  }

  /**
   * 相邻去重判定（v2.63）：存在最新条目、其快照文件可读且正文与 content 严格相同
   * 才判同。必须比对正文而非 wordCount（不同内容可能同字数）；快照文件缺失属
   * index 残留，返回 false 让调用方回落正常新增，不抛错阻断留档链。
   */
  private static isDuplicateOfLatest(registry: VaultRegistry, vaultId: string, relPath: string,
    entries: NoteHistoryEntry[], content: string): boolean {
    if (entries.length === 0) {
      return false;
    }
    const latestPath: string = registry.resolveHistorySnapshotIn(
      vaultId, relPath, entries[0].id + '.md');
    if (!NoteHistoryService.pathExists(latestPath)) {
      return false;
    }
    try {
      return fileIo.readTextSync(latestPath) === content;
    } catch (error) {
      hilog.warn(NoteHistoryService.DOMAIN, NoteHistoryService.TAG,
        '最新历史快照读取失败，按非重复处理');
      return false;
    }
  }

  /** 某笔记全部历史，按时间倒序（最新在前）。无历史或 index 损坏返回空。 */
  static list(registry: VaultRegistry, vaultId: string, relPath: string): NoteHistoryEntry[] {
    return NoteHistoryService.readIndexAt(
      registry.resolveHistorySnapshotIn(vaultId, relPath, INDEX_FILE)).entries;
  }

  /** 读某条快照正文。不存在时抛错（调用方提示）。 */
  static readSnapshot(registry: VaultRegistry, vaultId: string, relPath: string,
    entryId: string): string {
    const snapshotPath: string = registry.resolveHistorySnapshotIn(vaultId, relPath, entryId + '.md');
    if (!NoteHistoryService.pathExists(snapshotPath)) {
      throw new Error('历史版本不存在或已被删除');
    }
    return fileIo.readTextSync(snapshotPath);
  }

  /** 删除单条版本（版本不是笔记，调用方不做二次确认）。不存在返回 false。 */
  static deleteSnapshot(registry: VaultRegistry, vaultId: string, relPath: string,
    entryId: string): Promise<boolean> {
    return NoteHistoryService.enqueue<boolean>(async (): Promise<boolean> => {
      const index: NoteHistoryIndex = NoteHistoryService.readIndexAt(
        registry.resolveHistorySnapshotIn(vaultId, relPath, INDEX_FILE));
      const next: NoteHistoryEntry[] = [];
      let found: boolean = false;
      for (let i: number = 0; i < index.entries.length; i++) {
        if (index.entries[i].id === entryId) {
          found = true;
          NoteHistoryService.removeFileQuietly(
            registry.resolveHistorySnapshotIn(vaultId, relPath, entryId + '.md'));
        } else {
          next.push(index.entries[i]);
        }
      }
      if (!found) {
        return false;
      }
      await NoteHistoryService.writeIndex(registry, vaultId, relPath, next);
      return true;
    });
  }

  /**
   * 永久删除联动：历史一并清除。isDir 为 true 时清整棵目录子树的历史
   * （目录删除不进回收站，1.6 语义）；为 false 时只清单篇笔记。
   */
  static discardPath(registry: VaultRegistry, vaultId: string, relPath: string,
    isDir: boolean): Promise<void> {
    return NoteHistoryService.enqueue<void>(async (): Promise<void> => {
      const target: string = isDir
        ? registry.historySubtreeDirOf(vaultId, relPath)
        : registry.historyNoteDirOf(vaultId, relPath);
      NoteHistoryService.removeTreeQuietly(target);
    });
  }

  /**
   * 改名 / 移动联动：历史跟随新路径（同 v1.54 收藏 retarget 口径）。
   * 目标位置已有历史（同路径旧笔记的历史仍在）时合并两份 index，仍按上限淘汰。
   */
  static retarget(registry: VaultRegistry, vaultId: string, oldRelPath: string,
    newRelPath: string, isDir: boolean): Promise<void> {
    return NoteHistoryService.enqueue<void>(async (): Promise<void> => {
      if (oldRelPath === newRelPath || oldRelPath.length === 0 || newRelPath.length === 0) {
        return;
      }
      const from: string = isDir
        ? registry.historySubtreeDirOf(vaultId, oldRelPath)
        : registry.historyNoteDirOf(vaultId, oldRelPath);
      if (!NoteHistoryService.pathExists(from)) {
        return;
      }
      const to: string = isDir
        ? registry.historySubtreeDirOf(vaultId, newRelPath)
        : registry.historyNoteDirOf(vaultId, newRelPath);
      if (!NoteHistoryService.pathExists(to)) {
        NoteHistoryService.ensureParentChain(to);
        fileIo.renameSync(from, to);
        return;
      }
      await NoteHistoryService.mergeHistoryDirs(from, to);
    });
  }

  /* ---- 内部：串行队列与读写 ---- */

  private static enqueue<T>(action: () => Promise<T>): Promise<T> {
    const job: Promise<T> = NoteHistoryService.writeChain.then(action);
    NoteHistoryService.writeChain = job.then((): void => {
    }, (): void => {
    });
    return job;
  }

  /** auto 节流：最近一条 auto 留档距今不足间隔则跳过（依据持久化 index，跨重启有效）。 */
  private static autoIntervalElapsed(entries: NoteHistoryEntry[], now: number): boolean {
    for (let i: number = 0; i < entries.length; i++) {
      if (entries[i].source === 'auto') {
        return now - entries[i].timestamp >= NOTE_HISTORY_AUTO_INTERVAL_MS;
      }
    }
    return true;
  }

  /** 按绝对路径读 index（retarget 合并用，路径已由 registry 转发给出）。 */
  private static readIndexAt(indexPath: string): NoteHistoryIndex {
    if (!NoteHistoryService.pathExists(indexPath)) {
      return { version: 1, entries: [] };
    }
    try {
      const raw: NoteHistoryIndexRaw = JSON.parse(fileIo.readTextSync(indexPath)) as NoteHistoryIndexRaw;
      const entries: NoteHistoryEntry[] = [];
      if (raw.version === 1 && raw.entries !== undefined && raw.entries !== null &&
        Array.isArray(raw.entries)) {
        for (let i: number = 0; i < raw.entries.length; i++) {
          const item: NoteHistoryEntryRaw = raw.entries[i];
          if (item === undefined || item === null) {
            continue;
          }
          if (typeof item.id !== 'string' || !NoteHistoryService.isSafeSnapshotId(item.id) ||
            typeof item.source !== 'string' || item.source.length === 0 ||
            typeof item.timestamp !== 'number' || typeof item.wordCount !== 'number') {
            continue;
          }
          entries.push({
            id: item.id,
            source: NoteHistoryService.normalizeSource(item.source),
            timestamp: item.timestamp,
            wordCount: item.wordCount
          });
        }
      }
      entries.sort((a: NoteHistoryEntry, b: NoteHistoryEntry): number => b.timestamp - a.timestamp);
      return { version: 1, entries: entries };
    } catch (error) {
      // index 损坏：按无历史处理（快照文件残留由后续覆盖淘汰 / 删除联动清理），不阻断留档。
      hilog.warn(NoteHistoryService.DOMAIN, NoteHistoryService.TAG, '历史 index 解析失败，按无历史处理');
      return { version: 1, entries: [] };
    }
  }

  /** 快照 id 会成为文件名：拒绝含分隔符 / 以点开头的值（index 被篡改时兜底）。 */
  private static isSafeSnapshotId(id: string): boolean {
    if (id.length === 0 || id.startsWith('.')) {
      return false;
    }
    return id.indexOf('/') < 0 && id.indexOf('\\') < 0;
  }

  private static normalizeSource(source: string): NoteHistorySource {
    if (source === 'manual' || source === 'pre_restore') {
      return source;
    }
    return 'auto';
  }

  private static async writeIndex(registry: VaultRegistry, vaultId: string, relPath: string,
    entries: NoteHistoryEntry[]): Promise<void> {
    const indexPath: string = registry.resolveHistorySnapshotIn(vaultId, relPath, INDEX_FILE);
    const document: NoteHistoryIndex = { version: 1, entries: entries };
    await atomicWriteText(indexPath, JSON.stringify(document), { timeoutMessage: '历史 index 写入回调超时' });
  }

  /** 超上限按最旧淘汰：原地截断 entries 并删除被淘汰的快照文件。 */
  private static evictOverLimit(registry: VaultRegistry, vaultId: string, relPath: string,
    entries: NoteHistoryEntry[]): void {
    entries.sort((a: NoteHistoryEntry, b: NoteHistoryEntry): number => b.timestamp - a.timestamp);
    while (entries.length > NOTE_HISTORY_MAX_SNAPSHOTS) {
      const oldest: NoteHistoryEntry = entries.pop() as NoteHistoryEntry;
      NoteHistoryService.removeFileQuietly(
        registry.resolveHistorySnapshotIn(vaultId, relPath, oldest.id + '.md'));
    }
  }

  /** 同毫秒多笔留档用序号避开碰撞：id 形如 1733300000000-0。 */
  private static uniqueSnapshotId(registry: VaultRegistry, vaultId: string, relPath: string,
    now: number): string {
    let n: number = 0;
    while (NoteHistoryService.pathExists(
      registry.resolveHistorySnapshotIn(vaultId, relPath, now + '-' + n + '.md'))) {
      n++;
    }
    return now + '-' + n;
  }

  /** 建到「单篇笔记历史目录」为止的完整父链（历史根 → 库段 → relPath 镜像段 → .h）。 */
  private static ensureNoteDir(registry: VaultRegistry, vaultId: string, relPath: string): void {
    const noteDir: string = registry.historyNoteDirOf(vaultId, relPath);
    const vaultDir: string = registry.historyVaultDirOf(vaultId);
    if (!NoteHistoryService.pathExists(vaultDir)) {
      // 递归建：note-history 根此前从未被创建，mkdirSync 非递归在父目录缺失时抛
      // ENOENT，首次留档即静默失败（2026-12-15 真机「还没有历史版本」根因）。
      fileIo.mkdirSync(vaultDir, true);
    }
    const segments: string[] = relPath.split('/');
    let current: string = vaultDir;
    for (let i: number = 0; i < segments.length; i++) {
      current = current + '/' + segments[i];
      if (!NoteHistoryService.pathExists(current)) {
        fileIo.mkdirSync(current);
      }
    }
    if (!NoteHistoryService.pathExists(noteDir)) {
      fileIo.mkdirSync(noteDir);
    }
  }

  /** rename 目标缺父目录时逐段补齐（to 的最后一段是目录本体，不建）。 */
  private static ensureParentChain(to: string): void {
    const segments: string[] = to.split('/');
    let current: string = segments[0];
    for (let i: number = 1; i < segments.length - 1; i++) {
      current = current + '/' + segments[i];
      if (!NoteHistoryService.pathExists(current)) {
        fileIo.mkdirSync(current);
      }
    }
  }

  /** 目标已有历史时合并：源目录条目逐条搬入目标（id 冲突则换新），再按上限淘汰。 */
  private static async mergeHistoryDirs(from: string, to: string): Promise<void> {
    try {
      const fromEntries: NoteHistoryEntry[] =
        NoteHistoryService.readIndexAt(from + '/' + INDEX_FILE).entries;
      let toEntries: NoteHistoryEntry[] =
        NoteHistoryService.readIndexAt(to + '/' + INDEX_FILE).entries;
      for (let i: number = 0; i < fromEntries.length; i++) {
        const entry: NoteHistoryEntry = fromEntries[i];
        const fromFile: string = from + '/' + entry.id + '.md';
        if (!NoteHistoryService.pathExists(fromFile)) {
          continue;
        }
        let id: string = entry.id;
        while (NoteHistoryService.pathExists(to + '/' + id + '.md')) {
          id = id + 'x';
        }
        fileIo.renameSync(fromFile, to + '/' + id + '.md');
        toEntries.push({
          id: id,
          source: entry.source,
          timestamp: entry.timestamp,
          wordCount: entry.wordCount
        });
      }
      toEntries.sort((a: NoteHistoryEntry, b: NoteHistoryEntry): number => b.timestamp - a.timestamp);
      const kept: NoteHistoryEntry[] = toEntries.slice(0, NOTE_HISTORY_MAX_SNAPSHOTS);
      for (let i: number = NOTE_HISTORY_MAX_SNAPSHOTS; i < toEntries.length; i++) {
        NoteHistoryService.removeFileQuietly(to + '/' + toEntries[i].id + '.md');
      }
      const document: NoteHistoryIndex = { version: 1, entries: kept };
      await atomicWriteText(to + '/' + INDEX_FILE, JSON.stringify(document),
        { timeoutMessage: '历史 index 写入回调超时' });
      NoteHistoryService.removeTreeQuietly(from);
    } catch (error) {
      hilog.warn(NoteHistoryService.DOMAIN, NoteHistoryService.TAG, '历史目录合并失败，源历史保留');
    }
  }

  private static pathExists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (error) {
      return false;
    }
  }

  private static removeFileQuietly(path: string): void {
    try {
      if (NoteHistoryService.pathExists(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (error) {
      // 清理失败不阻断主流程；残留由后续淘汰 / 删除联动收口。
    }
  }

  private static removeTreeQuietly(root: string): void {
    try {
      if (!NoteHistoryService.pathExists(root)) {
        return;
      }
      const names: string[] = fileIo.listFileSync(root);
      for (let i: number = 0; i < names.length; i++) {
        const child: string = root + '/' + names[i];
        if (NoteHistoryService.pathExists(child) &&
          fileIo.statSync(child).isDirectory()) {
          NoteHistoryService.removeTreeQuietly(child);
        } else {
          NoteHistoryService.removeFileQuietly(child);
        }
      }
      fileIo.rmdirSync(root);
    } catch (error) {
      hilog.warn(NoteHistoryService.DOMAIN, NoteHistoryService.TAG, '历史目录清理失败');
    }
  }
}
