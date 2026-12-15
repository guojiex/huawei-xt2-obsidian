/**
 * VaultManagerSummaries.ets —— 库管理 / 云同步页行模型的纯构建逻辑
 * （Index.ets 服务编排层抽取，重构分析 6.5 延伸）。
 *
 * 两个行模型的接口原寄生在 UI 组件文件，按「数据形态放 model/」约定在本文件
 * 给出权威定义，组件侧 re-export 保持既有 import 路径可用。构建函数零 this、
 * registry 注入，失败计数按既有口径收敛（分享计数 -1、云行篇数 0）。
 */
import { VaultEntry } from './Vault';
import { VaultRegistry } from './VaultRegistry';
import { ShareArchiveService } from './ShareArchiveService';
import { CLOUD_ROOT_KIND } from './CloudFeature';

/** 库管理卡的分享摘要：库 id + 可分享笔记篇数（取不到为 -1）。 */
export interface VaultManagerShareSummary {
  vaultId: string;
  noteCount: number;
}

/** 云空间库列表行（装配层从注册表筛选 rootKind='cloud' 后映射，组件不直接读注册表）。 */
export interface CloudVaultRow {
  id: string;
  /** 笔记篇数（本地快照计数；取不到时装配层给 0，不显示加载骨架）。 */
  noteCount: number;
}

/** 遍历全部注册表条目构建分享摘要；单库计数失败给 -1，不中断整批。 */
export function buildVaultManagerShareSummaries(registry: VaultRegistry): VaultManagerShareSummary[] {
  const entries: VaultEntry[] = registry.list();
  const summaries: VaultManagerShareSummary[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    let noteCount: number = -1;
    try {
      noteCount = ShareArchiveService.countScope(registry, entries[i].id, '').noteCount;
    } catch (_error) {
      noteCount = -1;
    }
    summaries.push({ vaultId: entries[i].id, noteCount: noteCount });
  }
  return summaries;
}

/** 从注册表筛云库并映射为云同步页行模型，篇数取自分享摘要快照（缺省 0）。 */
export function buildCloudVaultRows(registry: VaultRegistry,
  summaries: VaultManagerShareSummary[]): CloudVaultRow[] {
  const rows: CloudVaultRow[] = [];
  for (const entry of registry.list()) {
    if (entry.rootKind !== CLOUD_ROOT_KIND) {
      continue;
    }
    let noteCount: number = 0;
    const summary: VaultManagerShareSummary | undefined = summaries
      .find((s: VaultManagerShareSummary): boolean => s.vaultId === entry.id);
    if (summary !== undefined) {
      noteCount = summary.noteCount;
    }
    rows.push({ id: entry.id, noteCount });
  }
  return rows;
}
