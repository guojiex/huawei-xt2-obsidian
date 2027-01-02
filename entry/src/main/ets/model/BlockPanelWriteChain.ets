/**
 * BlockPanelWriteChain.ets —— 块属性面板写回链纯逻辑（重构分析 §9.2 阶段三第一步）。
 *
 * 面板的异步写回编排（守卫 → 冲刷简单模式预览 → 读取源码 → 事务写回 → 保存调度）
 * 仍留在 BlockPropertyPanel；本模块只收敛其中零状态、可独立验证的几何与校验：
 * - 锚点是否具备行内 / 受支持块级写回目标；
 * - 写回区间解析与源码快照校验；
 * - 行内替换成功后的内联项区间与锚点重算。
 */
import { PreviewBlockAnchor, PreviewBlockInlineItem } from '../components/PreviewWebView';

/** 行内 / 块级写回目标区间（源码 UTF-16 偏移）。 */
export interface BlockInlineWriteRange {
  from: number;
  to: number;
}

/** 行内写回后的内联项与锚点重算结果。 */
export interface InlineAnchorShift {
  items: PreviewBlockInlineItem[];
  anchor: PreviewBlockAnchor;
}

/** 锚点是否可作为行内或受支持块级写回目标（null 由调用方先行拦截）。 */
export function isInlineBlockAnchorTarget(anchor: PreviewBlockAnchor): boolean {
  return anchor.inlineIndex >= 0 || anchor.tapType === 'image' || anchor.type === 'formula' ||
    anchor.type === 'callout' || anchor.type === 'frontmatter';
}

/** 行内项优先取 itemFrom/itemTo；整块 / 受支持块级回退 from/to。 */
export function inlineWriteRange(anchor: PreviewBlockAnchor): BlockInlineWriteRange {
  if (anchor.inlineIndex >= 0) {
    return { from: anchor.itemFrom, to: anchor.itemTo };
  }
  return { from: anchor.from, to: anchor.to };
}

/** 写回前校验：区间落在块内、未越界、非空，且源码切片与打开时快照一致。 */
export function inlineWriteSourceMatches(range: BlockInlineWriteRange, blockFrom: number,
  blockTo: number, sourceLength: number, expectedSource: string, source: string): boolean {
  return range.from >= blockFrom && range.to <= blockTo && range.to <= sourceLength &&
    range.to > range.from && source.slice(range.from, range.to) === expectedSource;
}

/** 行内替换成功后重算内联项区间与锚点（其余字段保持不变）。 */
export function shiftInlineAnchor(anchor: PreviewBlockAnchor, from: number, to: number,
  replacementLength: number): InlineAnchorShift {
  const delta: number = replacementLength - (to - from);
  const items: PreviewBlockInlineItem[] = [];
  for (const item of anchor.inlineItems) {
    if ((anchor.inlineIndex >= 0 && item.index === anchor.inlineIndex) ||
      (anchor.inlineIndex < 0 && item.from === from && item.to === to)) {
      items.push({ index: item.index, type: item.type, from: item.from, to: item.to + delta });
    } else if (item.from >= to) {
      items.push({ index: item.index, type: item.type, from: item.from + delta, to: item.to + delta });
    } else {
      items.push({ index: item.index, type: item.type, from: item.from, to: item.to });
    }
  }
  const next: PreviewBlockAnchor = {
    type: anchor.type,
    tapType: anchor.tapType,
    from: anchor.from,
    to: anchor.to + delta,
    inlineItems: items,
    inlineSafe: anchor.inlineSafe,
    inlineIndex: anchor.inlineIndex,
    itemFrom: anchor.inlineIndex >= 0 ? anchor.itemFrom : -1,
    itemTo: anchor.inlineIndex >= 0 ? anchor.itemTo + delta : -1,
    codeLanguage: anchor.codeLanguage,
    codeLanguageFrom: anchor.codeLanguageFrom,
    codeLanguageTo: anchor.codeLanguageTo,
    codeLanguageSelectable: anchor.codeLanguageSelectable,
    codeLanguages: anchor.codeLanguages,
    codeEditable: anchor.codeEditable,
    tableRow: anchor.tableRow,
    tableColumn: anchor.tableColumn,
    tableRows: anchor.tableRows,
    tableColumns: anchor.tableColumns,
    tableStructureEditable: anchor.tableStructureEditable,
    x: anchor.x,
    y: anchor.y,
    width: anchor.width,
    height: anchor.height
  };
  return { items: items, anchor: next };
}
