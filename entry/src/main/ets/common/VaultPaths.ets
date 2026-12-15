/**
 * VaultPaths.ets —— 库内相对路径到沙箱绝对路径的安全解析（纯转发 + 异常收敛）。
 *
 * Core Vision Kit 只吃沙箱绝对路径（AQ1/AQ3）；外部授权库没有绝对路径，
 * accessFor / absolutePathFor 失败时统一返回 null —— 整条图片工具链隐式仅
 * 沙箱库，上层不按 vault kind 分叉（硬约束 14）。绝不向上抛出。
 */
import { VaultRegistry } from '../model/VaultRegistry';

/** 库内相对路径 → 沙箱绝对路径；空入参或解析失败返回 null。 */
export function vaultAbsolutePathFor(registry: VaultRegistry,
  vaultId: string, relPath: string): string | null {
  if (vaultId.length === 0 || relPath.length === 0) {
    return null;
  }
  try {
    return registry.accessFor(vaultId).absolutePathFor(relPath);
  } catch (_error) {
    return null;
  }
}
