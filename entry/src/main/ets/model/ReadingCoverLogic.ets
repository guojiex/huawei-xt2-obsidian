/**
 * v2.114 遮住再加纯逻辑（114.1 / 114.2）：
 * 只处理加粗 / 高亮元素的识别、逐处揭开状态、复制 / 朗读过滤，
 * 零 @kit / 零 UI / 零 this，不改 Markdown 文件。
 */

export interface CoveredTextSegment {
  text: string;
  /** true = 未揭开的遮挡内容，复制 / 朗读静默跳过。 */
  hidden: boolean;
}

const COVERABLE_TAGS: string[] = ['STRONG', 'B', 'MARK'];

/** 只遮加粗与高亮；代码 / 链接文本等标签不在内。 */
export function isCoverableElementTag(tag: string): boolean {
  return COVERABLE_TAGS.indexOf(tag.toUpperCase()) >= 0;
}

/** 公开状态与逐处揭开状态按「库 + 栏 + 笔记」隔离；空参数返回空串。 */
export function readingCoverKey(vaultId: string, pane: string, notePath: string): string {
  if (vaultId.length === 0 || pane.length === 0 || notePath.length === 0) {
    return '';
  }
  return vaultId + '|' + pane + '|' + notePath;
}

/** 单处揭开 / 重新遮住，返回升序去重数组，不改入参。 */
export function toggleReadingCoverRevealed(revealed: number[], index: number): number[] {
  if (!Number.isInteger(index) || index < 0) {
    return revealed.slice();
  }
  const next: number[] = revealed.filter((value: number): boolean => value !== index);
  if (next.length === revealed.length) {
    next.push(index);
  }
  return next.sort((a: number, b: number): number => a - b);
}

/** 复制 / 朗读过滤：未揭开的遮挡内容静默跳过（不读出原文）。 */
export function filterCoveredSegments(segments: CoveredTextSegment[]): string {
  let result: string = '';
  for (const segment of segments) {
    if (!segment.hidden) {
      result += segment.text;
    }
  }
  return result;
}

/** 读屏名称：被遮元素报「已遮住，点按显示」，不朗读原文。 */
export function readingCoverAria(hidden: boolean): string {
  return hidden ? '已遮住，点按显示' : '已显示，点按遮住';
}
