/**
 * NotePath.ets —— 库内相对路径的纯字符串工具（不碰文件系统、不依赖组件状态）。
 *
 * 收口 Index.ets / QuickSwitcher / TrashView / VaultImagePaneView 等多处逐字重复的
 * `lastIndexOf('/')` 手剥逻辑，统一「根目录」文案与扩展名口径。所有函数都是零副作用
 * 纯函数，vm 切片可直接装载测试。绝对路径解析仍只走 VaultPathResolver / VaultAccess
 * （硬约束 14），本模块不参与。
 */

/** 根目录的统一展示文案（无分隔符的路径视为位于库根）。 */
const ROOT_FOLDER_LABEL: string = '根目录';

/** 路径最后一段（含扩展名）；无分隔符时返回原路径。 */
export function noteFileName(path: string): string {
  const slash: number = path.lastIndexOf('/');
  return slash >= 0 ? path.substring(slash + 1) : path;
}

/** 父目录相对路径；无分隔符时返回空串（调用方按「库根」语义消费）。 */
export function parentDirectoryOf(path: string): string {
  const slash: number = path.lastIndexOf('/');
  return slash >= 0 ? path.substring(0, slash) : '';
}

/** 父目录展示名；无分隔符时返回「根目录」。 */
export function noteFolderForPath(path: string): string {
  const parent: string = parentDirectoryOf(path);
  return parent.length > 0 ? parent : ROOT_FOLDER_LABEL;
}

/**
 * 文件扩展名（小写、不含点）；无扩展名或扩展名出现在最后一段分隔符之前（隐藏目录等）
 * 时返回空串。
 */
export function imageFileExtension(relPath: string): string {
  const slash: number = relPath.lastIndexOf('/');
  const dot: number = relPath.lastIndexOf('.');
  if (dot <= slash) {
    return '';
  }
  return relPath.substring(dot + 1).toLowerCase();
}
