/**
 * PaneTitleText.ets —— v2.81 81.2 简单模式栏头的位置文案（纯逻辑，零 UI / 零 @kit）。
 *
 * 简单模式栏头只显示笔记名（common/NoteDisplayName.noteDisplayNameOfPath），
 * 库内相对路径退到长按气泡；专业模式栏头仍显示完整库内相对路径，不走这里。
 */
/**
 * 库内相对路径 → 位置气泡文案：有目录时「位于 目录 /」，根目录「位于 库根目录」。
 * 只取路径做字符串处理，不碰文件系统、不依赖注册表。
 */
export function paneLocationText(path: string): string {
  const slash: number = path.lastIndexOf('/');
  return slash > 0 ? '位于 ' + path.substring(0, slash) + ' /' : '位于 库根目录';
}

/** 简单模式栏头读屏文本：标题，位于 …（D2）。 */
export function paneTitleAccessibility(displayName: string, path: string): string {
  return displayName + '，' + paneLocationText(path);
}
