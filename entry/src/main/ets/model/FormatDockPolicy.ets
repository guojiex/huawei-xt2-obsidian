/**
 * FormatDockPolicy.ets —— 格式栏按钮自定义纯逻辑（v2.36）。
 *
 * 可自定义范围：Aa 菜单触发器之外的七颗动作按钮（与 FormatDockPanel 的 kind 字符串同源）。
 * 偏好只存「可见且有序」的 id 数组：被隐藏的 id 不进数组，空数组是合法的「全隐藏」态
 * （格式栏只剩固定的 Aa），不能回落默认。损坏 / 缺键 / 未知 id / 重复 id 在此统一规整。
 *
 * 本文件不 import 任何鸿蒙 kit，纯函数 + 常量，Node vm 测试可直接执行
 * （范式同 EditorExperiencePolicy 的注入式 read/write）。
 */

/** 七颗可自定义动作的 id，即 applyEditorFormat 的 kind 字符串。 */
export type FormatDockActionId = 'bold' | 'italic' | 'list' | 'task' | 'table' | 'image' | 'camera';

/** 出厂序列：与 v2.35 现网格式栏逐位一致（Aa 固定首位不进本数组）。 */
export const DEFAULT_FORMAT_DOCK_ACTIONS: FormatDockActionId[] =
  ['bold', 'italic', 'list', 'task', 'table', 'image', 'camera'];

/** 设置页完整七行的展示顺序（未自定义时与默认序列一致）。 */
export const ALL_FORMAT_DOCK_ACTIONS: FormatDockActionId[] =
  ['bold', 'italic', 'list', 'task', 'table', 'image', 'camera'];

/** 动作 id → 中文名（设置页行标题与读屏文案共用，不散写在组件里）。 */
export function formatDockActionLabel(id: string): string {
  switch (id) {
    case 'bold':
      return '粗体';
    case 'italic':
      return '斜体';
    case 'list':
      return '无序列表';
    case 'task':
      return '待办';
    case 'table':
      return '表格';
    case 'image':
      return '插入图片';
    case 'camera':
      return '拍照';
    default:
      return '';
  }
}

/** id 是否属于七颗可自定义动作（ArkTS arkts-no-is：不用类型谓词，调用处自行 as 收窄）。 */
export function isFormatDockActionId(id: string): boolean {
  return ALL_FORMAT_DOCK_ACTIONS.indexOf(id as FormatDockActionId) >= 0;
}

/**
 * 规整候选序列：剔除未知 id、按首次出现去重并保序。
 * 空数组原样返回——「七颗全隐藏」是合法用户态，由调用方持久化与渲染，不回落默认。
 */
export function normalizeFormatDockActions(input: string[]): FormatDockActionId[] {
  const result: FormatDockActionId[] = [];
  for (let i = 0; i < input.length; i++) {
    const candidate: string = input[i];
    if (isFormatDockActionId(candidate)) {
      const action: FormatDockActionId = candidate as FormatDockActionId;
      if (result.indexOf(action) < 0) {
        result.push(action);
      }
    }
  }
  return result;
}

/**
 * 解析持久化字符串（JSON 数组）。
 * - 键缺失 / 空串 / JSON 损坏 / 非数组 → 回落默认序列；
 * - 合法数组（含空数组）→ 经 normalize 规整后返回。
 * read 注入式：由 Store 提供原始字符串读取，Policy 不依赖 preferences API。
 */
export function readFormatDockActions(read: () => string): FormatDockActionId[] {
  let raw: string = '';
  try {
    raw = read();
  } catch (error) {
    return DEFAULT_FORMAT_DOCK_ACTIONS.slice();
  }
  if (raw.length === 0) {
    return DEFAULT_FORMAT_DOCK_ACTIONS.slice();
  }
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return DEFAULT_FORMAT_DOCK_ACTIONS.slice();
    }
    const candidates: string[] = [];
    for (let i = 0; i < parsed.length; i++) {
      candidates.push(String(parsed[i]));
    }
    return normalizeFormatDockActions(candidates);
  } catch (error) {
    return DEFAULT_FORMAT_DOCK_ACTIONS.slice();
  }
}

/** 序列化写入：先规整再 JSON.stringify；write 抛错时返回 false（范式同 writeEditorExperience）。 */
export function writeFormatDockActions(actions: string[], write: (value: string) => void): boolean {
  try {
    write(JSON.stringify(normalizeFormatDockActions(actions)));
    return true;
  } catch (error) {
    return false;
  }
}

/** 完整七行（设置页用）在某动作上移 / 下移后的新序列；越界返回原数组拷贝。 */
export function moveFormatDockAction(orderedIds: string[], id: string, direction: string): string[] {
  const index: number = orderedIds.indexOf(id);
  const target: number = direction === 'up' ? index - 1 : index + 1;
  if (index < 0 || target < 0 || target >= orderedIds.length) {
    return orderedIds.slice();
  }
  const next: string[] = orderedIds.slice();
  const moved: string = next.splice(index, 1)[0];
  next.splice(target, 0, moved);
  return next;
}
