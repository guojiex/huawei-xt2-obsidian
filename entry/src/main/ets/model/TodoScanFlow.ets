/**
 * TodoScanFlow.ets —— 全库待办扫描的流程编排（v2.74 · 74.2）。
 *
 * 与 VaultStatsFlow 同套路：这里只负责「注册表取 VaultAccess → 委托扫描 →
 * 异常收敛 failed outcome」这段纯流程；页面状态回填、过期回包丢弃（按 vaultId /
 * 代次校验）、刷新时机都属于页面状态编排，留在调用方，本文件不持有任何状态。
 */
import { VaultRegistry } from './VaultRegistry';
import { TodoScanOutcome, TodoScanService } from './TodoScanService';

/**
 * 扫描指定库并返回 outcome；accessFor 或扫描的任何异常都收敛为 failed outcome，绝不抛出。
 */
export async function scanTodoFor(registry: VaultRegistry, vaultId: string): Promise<TodoScanOutcome> {
  try {
    const access = registry.accessFor(vaultId);
    return await TodoScanService.scanAccess(access, vaultId);
  } catch (_error) {
    const failed: TodoScanOutcome = {
      vaultId: vaultId,
      tasks: [],
      totalNotes: 0,
      readNotes: 0,
      failedCount: 0,
      failed: true
    };
    return failed;
  }
}
