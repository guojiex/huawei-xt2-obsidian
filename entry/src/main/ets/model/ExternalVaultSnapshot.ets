/**
 * ExternalVaultSnapshot.ets —— 外部库前台轮询的快照比对纯函数
 * （Index.ets 服务编排层抽取，重构分析 1.4 延伸）。
 *
 * 轮询本身（定时器 / VaultAccess.snapshot(true) 强刷 / 打开笔记内容核对）留在 Index，
 * 这里只承载零 this 的快照指纹与成员判定：
 * - snapshotFingerprint：把目录条目压成稳定字符串，供前后两次轮询比对变化；
 * - snapshotHasFile：判定快照内是否仍含指定文件（非目录）。
 * NUL（\u0000）做条目分隔符，与 WikiLinkService 图快照去重键同口径，条目中不可能出现。
 */
import { VaultDirChild } from './VaultAccess';

/** 目录快照 → 稳定指纹；目录前缀 d:、文件前缀 f:，NUL 分隔。 */
export function snapshotFingerprint(entries: VaultDirChild[]): string {
  const parts: string[] = [];
  for (let i = 0; i < entries.length; i++) {
    parts.push((entries[i].isDir ? 'd:' : 'f:') + entries[i].name);
  }
  return parts.join('\u0000');
}

/** 快照中是否存在同名文件（目录条目不参与）。 */
export function snapshotHasFile(entries: VaultDirChild[], path: string): boolean {
  for (let i = 0; i < entries.length; i++) {
    if (!entries[i].isDir && entries[i].name === path) {
      return true;
    }
  }
  return false;
}
