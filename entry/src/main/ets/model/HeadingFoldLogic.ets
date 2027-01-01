/**
 * v2.113 标题折叠纯逻辑（115? no: 113.1 / 113.2）：
 * 只计算标题控制范围与会话内存折叠状态，零 @kit / 零 UI / 零 this，
 * 供 PreviewBridge 与 Node 测试共用。不改文件、不写 frontmatter。
 */

interface RawHeading {
  level: number;
  startLine: number;
}

export interface HeadingFoldRange {
  /** 0 起标题序号，与渲染器的 data-chapter-index 对齐。 */
  index: number;
  /** 1–6 级。 */
  level: number;
  /** 1 起起始行（标题所在行）。 */
  startLine: number;
  /** 1 起结束行（到下一个同级或更高级标题之前一行，含）。 */
  endLine: number;
}

const ATX_HEADING: RegExp = /^ {0,3}(#{1,6})[ \t]+/;
const FENCE_LINE: RegExp = /^ {0,3}(`{3,}|~{3,})/;
const SETEXT_UNDERLINE: RegExp = /^ {0,3}(=+|-+)[ \t]*$/;
const LIST_ITEM_PREFIX: RegExp = /^ {0,3}([-*+]|\d+[.)])[ \t]+/;

/**
 * 解析 Markdown 中的标题及其折叠范围。
 * - 跳过 ``` / ~~~ 围栏代码块内的 `#`，不误判标题；
 * - 支持 ATX（# ...）与 Setext（=== / --- 下划线）标题；
 * - 范围止于下一个同级或更高级标题之前，重复标题按出现顺序独立编号；
 * - 首行非标题、空节、文末无换行均正常处理。
 */
export function parseHeadingFoldRanges(markdown: string): HeadingFoldRange[] {
  const lines: string[] = markdown.replace(/\r\n/g, '\n').split('\n');
  const rawHeadings: RawHeading[] = [];
  let fenceChar: string = '';
  let fenceLen: number = 0;
  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i];
    const fence: RegExpExecArray | null = FENCE_LINE.exec(line);
    if (fence !== null) {
      const marker: string = fence[1];
      if (fenceChar.length === 0) {
        fenceChar = marker.charAt(0);
        fenceLen = marker.length;
        continue;
      }
      const tail: string = line.slice(fence.index + marker.length);
      if (marker.charAt(0) === fenceChar && marker.length >= fenceLen && /^[ \t]*$/.test(tail)) {
        fenceChar = '';
        fenceLen = 0;
      }
      continue;
    }
    if (fenceChar.length > 0) {
      continue;
    }
    const atx: RegExpExecArray | null = ATX_HEADING.exec(line);
    if (atx !== null) {
      const atxHeading: RawHeading = { level: atx[1].length, startLine: i + 1 };
      rawHeadings.push(atxHeading);
      continue;
    }
    if (i + 1 < lines.length && line.trim().length > 0 && LIST_ITEM_PREFIX.exec(line) === null) {
      const underline: RegExpExecArray | null = SETEXT_UNDERLINE.exec(lines[i + 1]);
      if (underline !== null) {
        const setextHeading: RawHeading = {
          level: underline[1].charAt(0) === '=' ? 1 : 2,
          startLine: i + 1
        };
        rawHeadings.push(setextHeading);
        i++;
      }
    }
  }
  const ranges: HeadingFoldRange[] = [];
  for (let i = 0; i < rawHeadings.length; i++) {
    const heading: RawHeading = rawHeadings[i];
    let endLine: number = lines.length;
    for (let j = i + 1; j < rawHeadings.length; j++) {
      if (rawHeadings[j].level <= heading.level) {
        endLine = rawHeadings[j].startLine - 1;
        break;
      }
    }
    ranges.push({
      index: i,
      level: heading.level,
      startLine: heading.startLine,
      endLine: Math.max(heading.startLine, endLine)
    });
  }
  return ranges;
}

/** 会话内存折叠态键：库 + 栏 + 笔记，切笔记 / 切库自动隔离。 */
export function headingFoldKey(vaultId: string, pane: string, notePath: string): string {
  if (vaultId.length === 0 || pane.length === 0 || notePath.length === 0) {
    return '';
  }
  return vaultId + '|' + pane + '|' + notePath;
}

/** 切换单个标题的折叠态，返回升序去重的索引数组（不改入参）。 */
export function toggleHeadingFoldIndex(folded: number[], index: number): number[] {
  if (!Number.isInteger(index) || index < 0) {
    return folded.slice();
  }
  const next: number[] = folded.filter((value: number): boolean => value !== index);
  if (next.length === folded.length) {
    next.push(index);
  }
  return next.sort((a: number, b: number): number => a - b);
}

/** 目标行所在（含嵌套父节）的标题索引：跳转命中折叠段时据此自动展开。 */
export function headingIndicesCoveringLine(ranges: HeadingFoldRange[], line: number): number[] {
  if (!Number.isInteger(line) || line < 1) {
    return [];
  }
  const result: number[] = [];
  for (const range of ranges) {
    if (range.startLine <= line && line <= range.endLine) {
      result.push(range.index);
    }
  }
  return result;
}
