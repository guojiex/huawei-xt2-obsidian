/**
 * WorkspaceKeys.ets —— 工作区跨方法传递的稳定字符串键（纯函数、零状态）。
 *
 * 统一 NUL（\u0000）复合键口径：与 WikiLinkService 图快照去重键、
 * ExternalVaultSnapshot 指纹同约定，键段是库 id / 路径 / 栏位，不可能含 NUL。
 */

/** 保存过期提示的去重键：库 + 笔记路径。 */
export function staleSaveNoticeKey(vaultId: string, path: string): string {
  return vaultId + '\u0000' + path;
}

/** 表格网格单元格焦点 id：栏位 + 行列数，保证同形表格焦点稳定。 */
export function tableGridCellFocusId(pane: string, rows: number, columns: number): string {
  return `table-grid-${pane}-${rows}-${columns}`;
}
