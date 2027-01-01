/**
 * v2.115 复制为新笔记：副本命名 / 同名序号 / 路径与名称校验的纯逻辑。
 *
 * 零 @kit、零 UI、零 this —— 只做可从 Node 单测直接验算的判定，不碰文件、注册表或
 * 编辑器状态。需求文档 115.1：同目录「篇名 副本」、同名依次「篇名 副本 2」…；
 * 保留 `.md` / `.markdown` 原扩展名；超长篇名截短主体以容纳固定后缀。
 */

/** 源文件名 UTF-8 字节上限（与文件系统单段名称上限一致，超出的源不视为可复制）。 */
export const COPY_SOURCE_NAME_MAX_BYTES: number = 255;

/** 副本名 UTF-8 字节上限：比 255 留出余量（序号增长时仍有空间，超出时截短原篇名主体）。 */
export const COPY_NAME_MAX_BYTES: number = 240;

/** 同名序号上限：1 = 「篇名 副本」，2 = 「篇名 副本 2」… */
export const COPY_INDEX_MAX: number = 999;

const COPY_SUFFIX: string = ' 副本';
const ILLEGAL_NAME_CHARS: string = '/\\:*?"<>|';

function isIllegalNameChar(ch: string): boolean {
  const code: number = ch.charCodeAt(0);
  if (code < 0x20) {
    return true;
  }
  return ILLEGAL_NAME_CHARS.indexOf(ch) >= 0;
}

/** 按 UTF-8 编码计算字符串字节数（代理对按 4 字节，不拆半对）。 */
function utf8ByteLength(text: string): number {
  let bytes: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 0x80) {
      bytes += 1;
    } else if (code < 0x800) {
      bytes += 2;
    } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length &&
      text.charCodeAt(i + 1) >= 0xDC00 && text.charCodeAt(i + 1) <= 0xDFFF) {
      bytes += 4;
      i++;
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

/** 取文本开头能放进 budget 字节的最长前缀；不拆代理对。 */
function clipToByteBudget(text: string, budget: number): string {
  if (budget <= 0) {
    return '';
  }
  let bytes: number = 0;
  let end: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    let width: number = 3;
    let step: number = 0;
    if (code < 0x80) {
      width = 1;
    } else if (code < 0x800) {
      width = 2;
    } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length &&
      text.charCodeAt(i + 1) >= 0xDC00 && text.charCodeAt(i + 1) <= 0xDFFF) {
      width = 4;
      step = 1;
    }
    if (bytes + width > budget) {
      break;
    }
    bytes += width;
    i += step;
    end = i + 1;
  }
  return text.substring(0, end);
}

function lastSegmentOf(relPath: string): string {
  const slash: number = relPath.lastIndexOf('/');
  return slash >= 0 ? relPath.substring(slash + 1) : relPath;
}

function parentOf(relPath: string): string {
  const slash: number = relPath.lastIndexOf('/');
  return slash >= 0 ? relPath.substring(0, slash) : '';
}

/**
 * 是否是可复制的在线 Markdown 笔记路径：非空、不以 / 开头或结尾、无空段 / `.` / `..` 段、
 * 末段非隐藏文件、扩展名为 `.md` 或 `.markdown`（不区分大小写）、主体非空、名称不含
 * 非法字符且不超过单文件名字节上限。附件图片 / 目录路径 / 非法路径一律 false。
 */
export function isCopyableNotePath(relPath: string): boolean {
  if (relPath.length === 0 || relPath.startsWith('/') || relPath.endsWith('/')) {
    return false;
  }
  const segments: string[] = relPath.split('/');
  for (let i = 0; i < segments.length; i++) {
    const seg: string = segments[i];
    if (seg.length === 0 || seg === '.' || seg === '..') {
      return false;
    }
  }
  const name: string = segments[segments.length - 1];
  if (name.startsWith('.')) {
    return false;
  }
  for (let i = 0; i < name.length; i++) {
    if (isIllegalNameChar(name.charAt(i))) {
      return false;
    }
  }
  if (utf8ByteLength(name) > COPY_SOURCE_NAME_MAX_BYTES) {
    return false;
  }
  const dot: number = name.lastIndexOf('.');
  if (dot <= 0) {
    return false;
  }
  const extLower: string = name.substring(dot).toLowerCase();
  if (extLower !== '.md' && extLower !== '.markdown') {
    return false;
  }
  return name.substring(0, dot).trim().length > 0;
}

/**
 * 副本文件名（不含目录）：`index = 1` → 「篇名 副本.ext」，`index >= 2` → 「篇名 副本 N.ext」。
 * 保留原扩展名原样大小写；篇名主体超长时按 UTF-8 字节截短（不拆字符）以容纳后缀与扩展名；
 * 源路径不可复制、序号越界或截短后主体为空时返回空串。
 */
export function copyNoteFileName(sourcePath: string, index: number): string {
  if (!isCopyableNotePath(sourcePath)) {
    return '';
  }
  if (!Number.isInteger(index) || index < 1 || index > COPY_INDEX_MAX) {
    return '';
  }
  const name: string = lastSegmentOf(sourcePath);
  const dot: number = name.lastIndexOf('.');
  const stem: string = name.substring(0, dot);
  const ext: string = name.substring(dot);
  const suffix: string = index === 1 ? COPY_SUFFIX : COPY_SUFFIX + ' ' + index.toString();
  const budget: number = COPY_NAME_MAX_BYTES - utf8ByteLength(suffix) - utf8ByteLength(ext);
  if (budget <= 0) {
    return '';
  }
  const clipped: string = clipToByteBudget(stem, budget).trim();
  if (clipped.length === 0) {
    return '';
  }
  return clipped + suffix + ext;
}

/** 副本相对路径：与原笔记同目录；源路径不可复制时返回空串。 */
export function copyNotePath(sourcePath: string, index: number): string {
  const fileName: string = copyNoteFileName(sourcePath, index);
  if (fileName.length === 0) {
    return '';
  }
  const parent: string = parentOf(sourcePath);
  return parent.length > 0 ? parent + '/' + fileName : fileName;
}

/**
 * 第一个未被占用的副本相对路径：从「篇名 副本」开始依次试序号，跳过 exists 判定为已占用的
 * 候选；源不可复制、序号耗尽或名称预算不足时返回空串。exists 由调用方提供（生产走
 * `NoteService.exists`，单测传伪造集合），不在纯模块里接触注册表。
 */
export function uniqueCopyNotePath(sourcePath: string,
  exists: (relPath: string) => boolean): string {
  if (!isCopyableNotePath(sourcePath)) {
    return '';
  }
  for (let index = 1; index <= COPY_INDEX_MAX; index++) {
    const candidate: string = copyNotePath(sourcePath, index);
    if (candidate.length === 0) {
      return '';
    }
    if (!exists(candidate)) {
      return candidate;
    }
  }
  return '';
}
