/**
 * VaultStatsFlow.ets —— 库统计扫描的流程编排（Index.ets 服务编排层抽取，重构分析 1.4 统计扫描域）。
 *
 * 复核结论（重构分析 5.3 / 5.5）：统计域的重活早已在 VaultStatsService.scanAccess
 * （分块让出事件循环、内部不抛出）；Index 侧可外移的只有这一段
 * 「注册表取 VaultAccess → 委托扫描 → 异常收敛 failed outcome」纯流程，抽为单一函数。
 * @State 回填（vaultStatsModel / vaultStatsScanning / vaultStatsFailed）与
 * 过期结果丢弃（currentVaultId 校验）属页面状态编排，留在 struct。
 */
import { VaultRegistry } from './VaultRegistry';
import { VaultStatsScanOutcome, VaultStatsService } from './VaultStatsService';

/**
 * 扫描指定库并返回 outcome；任何异常（含 accessFor 失败）都收敛为 failed outcome，绝不抛出。
 * 过期结果按 vaultId 丢弃的职责在调用方（页面持有 currentVaultId）。
 */
export async function scanVaultStatsFor(registry: VaultRegistry, vaultId: string): Promise<VaultStatsScanOutcome> {
  try {
    const access = registry.accessFor(vaultId);
    return await VaultStatsService.scanAccess(access, Date.now());
  } catch (_error) {
    const failed: VaultStatsScanOutcome = { model: null, failed: true };
    return failed;
  }
}
