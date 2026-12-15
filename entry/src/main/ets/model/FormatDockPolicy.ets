/**
 * FormatDockPolicy.ets —— 格式栏按钮自定义纯逻辑（v2.36；v2.39 排序改拖拽）。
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
 * v2.46：动作在格式栏里的视觉形态分类。
 * 'glyph' = 文字字形（Text：B/I/≡）；'icon' = 自绘图标（Icons.ets pathOf 路径名）。
 * 设置页排序行与 FormatDockPanel 共用此分类，避免两处各写一份 id 分支。
 */
export function formatDockActionVisualKind(id: FormatDockActionId): string {
  if (id === 'bold' || id === 'italic' || id === 'list') {
    return 'glyph';
  }
  return 'icon';
}

/**
 * v2.46：文字字形动作的字面量，与 FormatDockPanel.FormatAction 的 Text 入参逐字一致
 * （bold='B'、italic='I'、list='≡'）。仅对 visualKind === 'glyph' 的 id 有意义。
 */
export function formatDockActionGlyph(id: FormatDockActionId): string {
  if (id === 'bold') {
    return 'B';
  }
  if (id === 'italic') {
    return 'I';
  }
  return '≡';
}

/**
 * v2.46：图标动作在 Icons.ets pathOf 中的路径名，与 FormatDockPanel 现有 Icon 实参逐字一致。
 * table 刻意复用 'plus'（格式栏表格按钮现状就是 plus 图标，不引入新语义 / 新资源）。
 * 仅对 visualKind === 'icon' 的 id 有意义。
 */
export function formatDockActionIconName(id: FormatDockActionId): string {
  if (id === 'task') {
    return 'task';
  }
  if (id === 'table') {
    return 'plus';
  }
  if (id === 'image') {
    return 'image';
  }
  return 'camera';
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

/**
 * v2.39：拖拽重排（对齐 ArkUI ForEach.onMove 的索引语义——离手后回调原始 / 目标索引）。
 * 先删 from 再插到 to；from===to、索引越界或空数组时返回输入拷贝且不改输入。
 */
export function reorderFormatDockActions(orderedIds: string[], from: number, to: number): string[] {
  const next: string[] = orderedIds.slice();
  if (from === to || from < 0 || to < 0 || from >= next.length || to >= next.length) {
    return next;
  }
  const moved: string = next.splice(from, 1)[0];
  next.splice(to, 0, moved);
  return next;
}

/**
 * v2.36 显隐切换的纯序列计算（从 Index.setFormatDockActionVisible 外移）：
 * - 显示：已在序列中 → 返回 null 表示「无变化、不保存」；否则按 ALL_FORMAT_DOCK_ACTIONS
 *   的相对位置插回，未知 id 兜底追加到末尾；
 * - 隐藏：过滤掉该 id（不存在时返回等价拷贝，由调用方 normalize 兜底）。
 */
export function toggleFormatDockActionVisibility(current: FormatDockActionId[],
  id: FormatDockActionId, visible: boolean): FormatDockActionId[] | null {
  if (visible) {
    if (current.indexOf(id) >= 0) {
      return null;
    }
    const next: FormatDockActionId[] = [];
    let inserted: boolean = false;
    for (let i = 0; i < ALL_FORMAT_DOCK_ACTIONS.length; i++) {
      const candidate: FormatDockActionId = ALL_FORMAT_DOCK_ACTIONS[i];
      if (candidate === id) {
        next.push(id);
        inserted = true;
      } else if (current.indexOf(candidate) >= 0) {
        next.push(candidate);
      }
    }
    if (!inserted) {
      const fallback: FormatDockActionId[] = current.slice();
      fallback.push(id);
      return fallback;
    }
    return next;
  }
  return current.filter((candidate: FormatDockActionId): boolean => candidate !== id);
}

/** 设置页一行：动作 id + 当前是否可见（可见行在前可拖拽，隐藏行沉底不可拖，v2.39）。 */
export interface FormatDockSettingRow {
  id: FormatDockActionId;
  visible: boolean;
}

/**
 * v2.39：推导设置页「格式栏」分组的完整行序。
 * 可见项严格按偏好序列 visibleOrderedIds 排在前面（即格式栏真实顺序），
 * 隐藏项按出厂 ALL_FORMAT_DOCK_ACTIONS 顺序沉底；未知 id 不入结果。
 */
export function formatDockSettingRows(visibleOrderedIds: string[]): FormatDockSettingRow[] {
  const rows: FormatDockSettingRow[] = [];
  const visible: FormatDockActionId[] = normalizeFormatDockActions(visibleOrderedIds);
  for (let i = 0; i < visible.length; i++) {
    rows.push({ id: visible[i], visible: true });
  }
  for (let i = 0; i < ALL_FORMAT_DOCK_ACTIONS.length; i++) {
    const id: FormatDockActionId = ALL_FORMAT_DOCK_ACTIONS[i];
    if (visible.indexOf(id) < 0) {
      rows.push({ id, visible: false });
    }
  }
  return rows;
}
