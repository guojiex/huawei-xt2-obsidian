/**
 * v2.65 Markdown 格式检查（lint，按需；纯逻辑，node 可测）。
 *
 * 只做只读扫描，不接触文件系统：存在判定由调用方以 exists 回调注入。
 * 首版三条规则：
 *   1. 未闭合代码围栏（``` / ~~~，同字符、闭合长度不小于开围栏、后仅空白）；
 *   2. ATX 标题层级跳跃（首标题不判，level > 上一级 + 1 才报）；
 *   3. 本地 Markdown 图片引用指向的库内文件不存在（外链 / data / 协议相对跳过）。
 * 围栏内、YAML front matter 内与同行内联代码内的内容不做标题 / 图片检查。
 * 图片语法与路径归一复用 ImageReferenceScan（decodeURIComponent + '.'/'..' 归一）。
 */

import { ImageRefScanHit, ImageReferenceScan } from './ImageReferenceScan';

export interface NoteLintIssue {
  /** 稳定英文类别：fence / heading / image。 */
  kind: string;
  /** 中文类别标签。 */
  label: string;
  /** 1-based 行号。 */
  line: number;
  /** 面向用户的说明。 */
  message: string;
  /** 该行原文摘要（单行、去首尾空白、超长截断）。 */
  excerpt: string;
}

export interface NoteLintReport {
  issues: NoteLintIssue[];
  lineCount: number;
}

export const NOTE_LINT_KIND_FENCE: string = 'fence';
export const NOTE_LINT_KIND_HEADING: string = 'heading';
export const NOTE_LINT_KIND_IMAGE: string = 'image';
export const NOTE_LINT_LABEL_FENCE: string = '代码块未闭合';
export const NOTE_LINT_LABEL_HEADING: string = '标题层级跳跃';
export const NOTE_LINT_LABEL_IMAGE: string = '图片不存在';
export const NOTE_LINT_EXCERPT_MAX: number = 120;

interface LintFenceState {
  char: string;
  length: number;
  line: number;
}

function splitLintLines(content: string): string[] {
  if (content.length === 0) {
    return [];
  }
  // CRLF / 行尾 '\r' 统一剥掉，避免摘录里留 '\r' 或闭合判定误判。
  const normalized: string = content.split('\r').join('');
  return normalized.split('\n');
}

function excerptOf(line: string): string {
  const normalized: string = line.replace(/\s+/g, ' ').trim();
  if (normalized.length <= NOTE_LINT_EXCERPT_MAX) {
    return normalized;
  }
  return normalized.substring(0, NOTE_LINT_EXCERPT_MAX) + '…';
}

function parseFenceOpen(line: string): LintFenceState | null {
  let i: number = 0;
  while (i < line.length && i < 3 && line.charAt(i) === ' ') {
    i++;
  }
  if (i >= line.length) {
    return null;
  }
  const ch: string = line.charAt(i);
  if (ch !== '`' && ch !== '~') {
    return null;
  }
  let j: number = i;
  while (j < line.length && line.charAt(j) === ch) {
    j++;
  }
  if (j - i < 3) {
    return null;
  }
  const info: string = line.substring(j);
  if (ch === '`' && info.indexOf('`') >= 0) {
    // CommonMark：反引号围栏的 info 串里不能再出现反引号。
    return null;
  }
  const state: LintFenceState = { char: ch, length: j - i, line: 0 };
  return state;
}

function isFenceClose(line: string, fence: LintFenceState): boolean {
  let i: number = 0;
  while (i < line.length && i < 3 && line.charAt(i) === ' ') {
    i++;
  }
  let j: number = i;
  while (j < line.length && line.charAt(j) === fence.char) {
    j++;
  }
  if (j - i < fence.length) {
    return false;
  }
  return line.substring(j).trim().length === 0;
}

function parseHeadingLevel(line: string): number {
  let i: number = 0;
  while (i < line.length && i < 3 && line.charAt(i) === ' ') {
    i++;
  }
  let j: number = i;
  while (j < line.length && line.charAt(j) === '#') {
    j++;
  }
  const level: number = j - i;
  if (level < 1 || level > 6) {
    return 0;
  }
  if (j < line.length && line.charAt(j) !== ' ' && line.charAt(j) !== '\t') {
    return 0;
  }
  return level;
}

/** 同行成对等长反引号跨度（行内代码）抹成空格，长度不变，避免示例语法误报。 */
function maskInlineCode(line: string): string {
  if (line.indexOf('`') < 0) {
    return line;
  }
  const chars: string[] = line.split('');
  let i: number = 0;
  while (i < line.length) {
    if (line.charAt(i) !== '`') {
      i++;
      continue;
    }
    let runEnd: number = i;
    while (runEnd < line.length && line.charAt(runEnd) === '`') {
      runEnd++;
    }
    const runLength: number = runEnd - i;
    let k: number = runEnd;
    let closeStart: number = -1;
    while (k < line.length) {
      if (line.charAt(k) !== '`') {
        k++;
        continue;
      }
      let e: number = k;
      while (e < line.length && line.charAt(e) === '`') {
        e++;
      }
      if (e - k === runLength) {
        closeStart = k;
        break;
      }
      k = e;
    }
    if (closeStart < 0) {
      i = runEnd;
      continue;
    }
    for (let m: number = i; m < closeStart + runLength; m++) {
      chars[m] = ' ';
    }
    i = closeStart + runLength;
  }
  return chars.join('');
}

/** ImageReferenceScan 自己也会按「trim 后 startsWith ``` / ~~~」识别围栏；非本规则围栏的行清空，避免它误进入围栏态。 */
function isScannerFenceLike(line: string): boolean {
  const trimmed: string = line.replace(/^[ \t]{0,3}/, '');
  return trimmed.startsWith('```') || trimmed.startsWith('~~~');
}

function isRemoteDestination(destination: string): boolean {
  if (destination.startsWith('//')) {
    return true;
  }
  // scheme：字母开头的 scheme 前缀（http: / https: / data: / file: 等）；Windows 盘符同样按远程跳过。
  return /^[a-zA-Z][a-zA-Z0-9+.\-]*:/.test(destination);
}

function lineNumberOfOffset(content: string, offset: number): number {
  let line: number = 1;
  let limit: number = offset < content.length ? offset : content.length;
  for (let i = 0; i < limit; i++) {
    if (content.charAt(i) === '\n') {
      line++;
    }
  }
  return line;
}

function kindRank(kind: string): number {
  if (kind === NOTE_LINT_KIND_FENCE) {
    return 0;
  }
  if (kind === NOTE_LINT_KIND_HEADING) {
    return 1;
  }
  return 2;
}

export class NoteLint {
  /** 结果归属键：库 + 笔记相对路径；库或路径变化即视为旧结果，不参与展示。 */
  static keyOf(vaultId: string, relPath: string): string {
    return vaultId + '\n' + relPath;
  }

  /**
   * 只读扫描一篇笔记的 Markdown 内容。
   * @param content 笔记全文（可含未保存修改）
   * @param noteRelPath 笔记在库内的相对路径（用于解析图片相对路径的所在目录）
   * @param exists 库内相对路径是否存在
   */
  static scan(content: string, noteRelPath: string, exists: (vaultPath: string) => boolean): NoteLintReport {
    const lines: string[] = splitLintLines(content);
    const issues: NoteLintIssue[] = [];
    // 围栏 / front matter 行也按原长度填空格：保持字符偏移与行号不变（图片行号靠偏移换算）。
    const maskedLines: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      maskedLines.push(' '.repeat(lines[i].length));
    }
    // YAML front matter：首行 --- 且有后续单独一行 --- 收尾 → 该段全部跳过。
    let bodyStart: number = 0;
    if (lines.length > 0 && lines[0].trim() === '---') {
      for (let i = 1; i < lines.length; i++) {
        if (lines[i].trim() === '---') {
          bodyStart = i + 1;
          break;
        }
      }
    }
    let noteDir: string = '';
    const slash: number = noteRelPath.lastIndexOf('/');
    if (slash >= 0) {
      noteDir = noteRelPath.substring(0, slash);
    }

    let fence: LintFenceState | null = null;
    let lastHeading: number = 0;
    for (let i = bodyStart; i < lines.length; i++) {
      const line: string = lines[i];
      const lineNo: number = i + 1;
      if (fence !== null) {
        if (isFenceClose(line, fence)) {
          fence = null;
        }
        continue;
      }
      const opened: LintFenceState | null = parseFenceOpen(line);
      if (opened !== null) {
        opened.line = lineNo;
        fence = opened;
        continue;
      }
      const level: number = parseHeadingLevel(line);
      if (level > 0) {
        if (lastHeading > 0 && level > lastHeading + 1) {
          issues.push({
            kind: NOTE_LINT_KIND_HEADING,
            label: NOTE_LINT_LABEL_HEADING,
            line: lineNo,
            message: `上一级标题为 H${lastHeading}，此处直接用了 H${level}`,
            excerpt: excerptOf(line)
          });
        }
        lastHeading = level;
      }
      const masked: string = maskInlineCode(line);
      maskedLines[i] = isScannerFenceLike(masked) ? ' '.repeat(masked.length) : masked;
    }
    if (fence !== null) {
      const marker: string = fence.char === '`' ? '```' : '~~~';
      issues.push({
        kind: NOTE_LINT_KIND_FENCE,
        label: NOTE_LINT_LABEL_FENCE,
        line: fence.line,
        message: `第 ${fence.line} 行开始的 ${marker} 代码围栏到文末仍未闭合`,
        excerpt: excerptOf(lines[fence.line - 1])
      });
    }

    const maskedContent: string = maskedLines.join('\n');
    if (maskedContent.trim().length > 0) {
      const hits: ImageRefScanHit[] = ImageReferenceScan.scan(maskedContent, noteDir);
      for (let h = 0; h < hits.length; h++) {
        const hit: ImageRefScanHit = hits[h];
        let dest: string = maskedContent.substring(hit.destinationStart, hit.destinationEnd);
        if (hit.angle && dest.length >= 2 && dest.charAt(0) === '<' && dest.charAt(dest.length - 1) === '>') {
          dest = dest.substring(1, dest.length - 1);
        }
        dest = dest.trim();
        if (dest.length === 0 || dest.charAt(0) === '#') {
          continue;
        }
        if (isRemoteDestination(dest)) {
          continue;
        }
        if (hit.vaultPath.length === 0 || exists(hit.vaultPath)) {
          continue;
        }
        const lineNo: number = lineNumberOfOffset(maskedContent, hit.destinationStart);
        const original: string = lineNo >= 1 && lineNo <= lines.length ? lines[lineNo - 1] : '';
        issues.push({
          kind: NOTE_LINT_KIND_IMAGE,
          label: NOTE_LINT_LABEL_IMAGE,
          line: lineNo,
          message: `未找到图片：${hit.vaultPath}`,
          excerpt: excerptOf(original)
        });
      }
    }

    issues.sort((a: NoteLintIssue, b: NoteLintIssue): number => {
      if (a.line !== b.line) {
        return a.line - b.line;
      }
      const ra: number = kindRank(a.kind);
      const rb: number = kindRank(b.kind);
      return ra - rb;
    });
    const report: NoteLintReport = { issues: issues, lineCount: lines.length };
    return report;
  }
}
