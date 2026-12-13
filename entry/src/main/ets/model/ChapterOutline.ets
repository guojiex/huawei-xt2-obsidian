/**
 * ChapterOutline.ets —— 笔记章节目录的纯解析（Index.ets 服务编排层抽取，重构分析 1.4 第一步）。
 *
 * 从 pages/Index.ets 原样迁出 parseChapterEntries：不依赖任何组件状态，
 * 只吃笔记全文、按 Markdown 规则产出带源码偏移量的章节目录。
 * - 跳过 BOM / CRLF 兼容的 YAML frontmatter，正文偏移量从 frontmatter 之后起算；
 * - 围栏代码块（``` 或 ~~~）内的 # 不算标题，开关围栏成对跟踪；
 * - ATX（# 至 ######）与 setext（=== / --- 下划线）两种标题都收录；
 * - offset 是标题在原始全文中的字符下标，供编辑器 scrollToOffset 定位。
 * 选择 / 滚动 / 选中态等 UI 编排仍留在 Index，本模块只提供纯数据。
 */

/** 章节目录条目：index 为目录序号、level 为标题层级、offset 为全文源码偏移。 */
export interface ChapterEntry {
  index: number;
  level: number;
  title: string;
  offset: number;
}

/**
 * 解析笔记全文的章节目录。
 * @param text 笔记完整 Markdown 原文（可能带 BOM 与 frontmatter）
 * @returns 按出现顺序排列的标题条目，index 从 0 连续编号
 */
export function parseChapterEntries(text: string): ChapterEntry[] {
  const entries: ChapterEntry[] = [];
  const frontmatter = text.match(/^\uFEFF?---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/);
  const contentOffset: number = frontmatter !== null ? frontmatter[0].length : 0;
  const lines: string[] = text.substring(contentOffset).split('\n');
  let offset: number = contentOffset;
  let fenceChar: string = '';
  for (let i: number = 0; i < lines.length; i++) {
    const line: string = lines[i];
    const fence = line.match(/^ {0,3}(`{3,}|~{3,})/);
    if (fence) {
      const marker: string = fence[1].substring(0, 1);
      fenceChar = fenceChar.length === 0 ? marker : (fenceChar === marker ? '' : fenceChar);
      offset += line.length + 1;
      continue;
    }
    if (fenceChar.length === 0) {
      const heading = line.match(/^ {0,3}(#{1,6})[ \t]+(.+?)\s*#*\s*$/);
      const setext = i + 1 < lines.length ? lines[i + 1].match(/^ {0,3}(=+|-+)\s*$/) : null;
      if (heading) {
        const title: string = heading[2].replace(/\s+#+\s*$/, '').trim();
        if (title.length > 0) {
          entries.push({
            index: entries.length,
            level: heading[1].length,
            title: title,
            offset: offset
          });
        }
      } else if (setext && line.trim().length > 0) {
        entries.push({
          index: entries.length,
          level: setext[1].startsWith('=') ? 1 : 2,
          title: line.trim(),
          offset: offset
        });
      }
    }
    offset += line.length + 1;
  }
  return entries;
}
