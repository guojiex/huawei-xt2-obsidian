/**
 * VaultManagerText.ets —— 库管理卡片的路径 / 类型 / 篇数说明（v2.92 92.2）。
 *
 * 对齐原型 renderVaultManager 的 `.vault-card-meta`：路径 · 类型 · 篇数。
 * 外部目录没有绝对路径（rootUri 不能当路径拼接），只展示真实的授权语义；
 * 篇数摘要取不到（-1）时不冒充 0 篇。
 */
import { VaultEntry } from './Vault';

export function vaultManagerMeta(entry: VaultEntry, noteCount: number): string {
  let location: string = 'vaults/' + entry.id;
  let kind: string = '本地';
  if (entry.rootKind === 'external') {
    location = '已关联原目录';
    kind = '本地目录';
  } else if (entry.rootKind === 'cloud') {
    location = 'cloud/' + entry.id;
    kind = '华为云空间';
  } else if (entry.type === 'git') {
    kind = 'Git 仓库';
  }
  let meta: string = location + ' · ' + kind;
  if (noteCount >= 0) {
    meta += ' · ' + noteCount + ' 篇笔记';
  }
  return meta;
}
