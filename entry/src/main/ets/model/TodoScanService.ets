/**
 * TodoScanService.ets —— 全库待办扫描（v2.74 · 74.2）
 *
 * 口径真源：docs/releases/v2.74/需求文档.md D2 / D3 / 74.2：
 *  - 只扫描当前库的在线笔记：路径来自既有 VaultAccess.allNotes()，
 *    隐藏项、回收站、版本历史、草稿都不在枚举结果内，本层不再自行拼路径或另列目录；
 *  - 逐篇读取并交给纯逻辑模块 TodoTasks.parseTodoTasksForPath 解析，未完成任务按
 *    allNotes 枚举顺序原样聚合（不排序 / 不分组 / 不筛选，由纯函数与页面负责）；
 *  - 单篇读取失败或返回非字符串只计入 failedCount，其余笔记继续，不伪装成空库；
 *  - 整体失败（无法枚举 / 快照 failed / 访问对象不可用）收敛为 failed outcome；
 *  - 分块让出事件循环（每 TODO_SCAN_CHUNK 篇一次宏任务），避免大库阻塞首屏；
 *  - 不写文件、不建索引、不引日志 / 埋点 / 权限，笔记内容不离开本机内存。
 *
 * 本层只读 VaultAccess 的 allNotes / readText / snapshotReport 三个方法。
 */
import { VaultAccess, VaultSnapshotReport } from './VaultAccess';
import { TodoTask, parseTodoTasksForPath } from './TodoTasks';

/** 一次全库待办扫描的结果（任务未排序、未分组；计数与失败篇数如实回报给页面）。 */
export interface TodoScanOutcome {
  /** 本次扫描针对的库 id，页面用它丢弃过期回包。 */
  vaultId: string;
  /** 全部未完成任务（保留 allNotes 枚举顺序与各笔记内的原文顺序）。 */
  tasks: TodoTask[];
  /** 枚举到的笔记总数 = readNotes + failedCount。 */
  totalNotes: number;
  /** 成功读取并解析的笔记数。 */
  readNotes: number;
  /** 读取 / 解析失败的笔记数。 */
  failedCount: number;
  /** 整体失败：无法枚举或访问根失败。 */
  failed: boolean;
}

/** 每批让出事件循环前最多处理的笔记数。 */
const TODO_SCAN_CHUNK: number = 20;

/** 运行期容错：访问对象可能为空（mock / 上游异常调用），统一按整体失败处理。 */
function isMissingAccess(access: VaultAccess | undefined | null): boolean {
  return access === undefined || access === null;
}

/** 整体失败的统一 outcome：空任务、计数归零、failed=true。 */
function failedTodoScanOutcome(vaultId: string): TodoScanOutcome {
  const outcome: TodoScanOutcome = {
    vaultId: vaultId,
    tasks: [],
    totalNotes: 0,
    readNotes: 0,
    failedCount: 0,
    failed: true
  };
  return outcome;
}

export class TodoScanService {
  /**
   * 扫描指定库的全部在线笔记并返回 outcome；任何异常都收敛为 outcome，绝不抛出。
   * 过期回包按 vaultId / 代次丢弃的职责在页面层，本方法只如实返回本次扫描的库 id。
   */
  static async scanAccess(access: VaultAccess, vaultId: string): Promise<TodoScanOutcome> {
    if (isMissingAccess(access)) {
      return failedTodoScanOutcome(vaultId);
    }
    try {
      // 先取快照报告：快照失败（授权失效 / 根不可访问）一律整体失败，
      // 即使 allNotes 会返回空数组也不能当作空库。
      const report: VaultSnapshotReport = access.snapshotReport();
      if (report.failed) {
        return failedTodoScanOutcome(vaultId);
      }
      const notePaths: string[] = access.allNotes();
      if (!Array.isArray(notePaths)) {
        return failedTodoScanOutcome(vaultId);
      }
      const tasks: TodoTask[] = [];
      let failedCount: number = 0;
      for (let i: number = 0; i < notePaths.length; i++) {
        const relPath: string = notePaths[i];
        try {
          const text: string = access.readText(relPath);
          if (typeof text !== 'string') {
            // 运行期容错：mock / 异常实现可能返回非字符串，按单篇失败计数并继续。
            failedCount++;
          } else {
            const parsed: TodoTask[] = parseTodoTasksForPath(text, relPath);
            if (Array.isArray(parsed)) {
              for (let j: number = 0; j < parsed.length; j++) {
                tasks.push(parsed[j]);
              }
            } else {
              failedCount++;
            }
          }
        } catch (_error) {
          // 单篇读取或解析失败不拖垮整次扫描：只计数，继续后面的笔记。
          failedCount++;
        }
        if ((i + 1) % TODO_SCAN_CHUNK === 0) {
          // 每处理 TODO_SCAN_CHUNK 篇让出一次事件循环，避免大库连续读取阻塞首屏。
          await new Promise<void>((resolve: () => void) => {
            setTimeout(resolve, 0);
          });
        }
      }
      const totalNotes: number = notePaths.length;
      const outcome: TodoScanOutcome = {
        vaultId: vaultId,
        tasks: tasks,
        totalNotes: totalNotes,
        readNotes: totalNotes - failedCount,
        failedCount: failedCount,
        failed: false
      };
      return outcome;
    } catch (_error) {
      return failedTodoScanOutcome(vaultId);
    }
  }
}
