/**
 * VaultManagerText.ets —— 库管理卡片的说明 / 篇数摘要（v2.92 92.2）。
 *
 * 对齐原型 renderVaultManager 的 `.vault-card-meta`：状态说明 · 篇数。
 * v2.81 去技术词后不再展示 `vaults/<id>` / `cloud/<id>` 等库目录路径；
 * 外部目录没有绝对路径（rootUri 不能当路径拼接），只展示真实的授权语义；
 * 篇数摘要取不到（-1）时不冒充 0 篇。
 */
import { VaultEntry } from './Vault';

export function vaultManagerMeta(entry: VaultEntry, noteCount: number): string {
  let meta: string = '';
  if (entry.rootKind === 'external') {
    meta = '已关联原目录 · 直接读写，不复制文件';
  } else if (entry.rootKind === 'cloud') {
    meta = '华为云空间 · 已同步';
  } else if (entry.type === 'git') {
    meta = '通过 Git 同步';
  } else {
    meta = '仅存在本机';
  }
  if (noteCount >= 0) {
    meta += ' · ' + noteCount + ' 篇笔记';
  }
  return meta;
}
