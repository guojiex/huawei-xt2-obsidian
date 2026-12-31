/**
 * v2.82 一键新建：命名 / 位置 / 清理判定的纯逻辑。
 *
 * 零 @kit、零 UI、零 this —— 只做可从 Node 单测直接验算的判定，不碰文件、注册表或
 * 编辑器状态。需求文档 82.1；时间命名与 v2.79 随手记共用本模块（格式保持一致）。
 */

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 设备本地时间 → `YYYY-MM-DD HH.mm`；补零，交给 normalizeRelPath 补 `.md`。 */
export function quickNoteName(now: Date): string {
  return now.getFullYear().toString() + '-' + pad2(now.getMonth() + 1) + '-' +
    pad2(now.getDate()) + ' ' + pad2(now.getHours()) + '.' + pad2(now.getMinutes());
}

/**
 * 当前文件夹 = 活动栏当前打开笔记的父目录；没有打开笔记、落在根目录、
 * 父目录已不存在或不是目录时回落到库根（空串）。dirExists 由调用方经
 * `VaultRegistry.accessFor(vaultId)` 提供，不在这里分叉 rootKind（硬约束 14）。
 */
export function quickNoteDir(activeNotePath: string, dirExists: (dir: string) => boolean): string {
  const slash: number = activeNotePath.lastIndexOf('/');
  if (slash <= 0) {
    return '';
  }
  const dir: string = activeNotePath.substring(0, slash);
  return dirExists(dir) ? dir : '';
}

/**
 * 空内容判定与编辑器同口径：去掉 Unicode 空白（含全角空格、BOM）后为空。
 * 用 `trim()` 而非正则白名单，与 TodoTasks.isWhitespaceChar / 编辑器 `trim().length === 0`
 * 一致；写入过任何非空白字符即不为空。
 */
export function isQuickNoteBlank(content: string): boolean {
  return content.trim().length === 0;
}

/** 82.3 清理判定的四个输入，语义见需求文档 D4。 */
export interface QuickNoteDiscardInput {
  /** 是否本会话经顶栏一键新建登记的路径。 */
  createdByQuickNote: boolean;
  /** 当前路径是否仍等于创建时的路径（改名 / 移动后为 false）。 */
  pathUnchanged: boolean;
  /** 该栏是否存在未保存修改。 */
  hasUnsavedChanges: boolean;
  /** 磁盘上读到的原内容；读不到为 null（不删）。 */
  diskContent: string | null;
}

/**
 * 是否静默删除空笔记。任何一个条件不满足就保留文件；删除动作本身由
 * `NoteService.deleteNoteIfUnchanged` 在保存队列里复核内容仍等于预期。
 */
export function shouldDiscardQuickNote(input: QuickNoteDiscardInput): boolean {
  if (!input.createdByQuickNote || !input.pathUnchanged || input.hasUnsavedChanges) {
    return false;
  }
  return input.diskContent !== null && isQuickNoteBlank(input.diskContent);
}
