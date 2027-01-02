/**
 * CaptureNoteLogic.ets —— v2.79 随手记纯逻辑。
 *
 * 对齐设计稿 `docs/prototype/v2/index.html` 的 CAPTURE_PURE 段与 v2.79 需求 §1.1 / §2：
 * - 标题只用于给文件起名，不写进正文；清理路径分隔符 / 控制字 / 文件系统不允许字符，
 *   留空或清理后为空时用保存时间生成可读默认名；
 * - 正文是唯一必需内容：空白（含 Unicode 空白）不能保存；写入前只统一换行并补末尾一个换行，
 *   不改文字、空格、空行或 Markdown 标记；
 * - 冲突名在同一文件夹加 -2 / -3…，不覆盖，与 NoteService.uniqueRelPath 同策略。
 *
 * 本模块不触碰文件、不记录日志、不接收笔记内容做上报，可在 Node 直接单测。
 */

export const CAPTURE_FOLDER: string = '随手记';
export const CAPTURE_NOTE_RETRY_LIMIT: number = 8;
export const CAPTURE_TITLE_MAX: number = 60;

/** 面板未提交稿（真源由页面按目标库持有在内存，不持久化）。 */
export interface CaptureDraft {
  title: string;
  body: string;
}

/** 纯规划结果：relPath 为空表示不可保存，reason 为可展示的说明（绝不含正文）。 */
export interface CapturePlan {
  ok: boolean;
  relPath: string;
  content: string;
  reason: string;
}

const CAPTURE_ILLEGAL_CHARS: RegExp = /[\u0000-\u001f\\/:*?"<>|#^\[\]]/g;
const CAPTURE_WHITESPACE_RUN: RegExp = /\s+/g;
const CAPTURE_EDGE_DOTS: RegExp = /^[.\s]+|[.\s]+$/g;
const CAPTURE_LINE_ENDINGS: RegExp = /\r\n?/g;

function twoDigits(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

/** 可选标题 → 安全可读的文件基名（不含 .md）；空标题用保存时间。 */
export function captureFileTitle(title: string, now: Date): string {
  const cleaned: string = title
    .replace(CAPTURE_ILLEGAL_CHARS, ' ')
    .replace(CAPTURE_WHITESPACE_RUN, ' ')
    .replace(CAPTURE_EDGE_DOTS, '')
    .substring(0, CAPTURE_TITLE_MAX)
    .trim();
  if (cleaned.length > 0) {
    return cleaned;
  }
  return now.getFullYear().toString() + '-' + twoDigits(now.getMonth() + 1) + '-' +
    twoDigits(now.getDate()) + ' ' + twoDigits(now.getHours()) +
    twoDigits(now.getMinutes()) + twoDigits(now.getSeconds());
}

/** 正文含任意非空白字符才可保存（trim 覆盖空格 / Tab / 换行 / 全角空格等 Unicode 空白）。 */
export function captureCanSave(body: string): boolean {
  return body.trim().length > 0;
}

/** 正文保真：只统一 CRLF / CR 为 LF，并确保恰好末尾补一个换行。 */
export function captureBody(body: string): string {
  const text: string = body.replace(CAPTURE_LINE_ENDINGS, '\n');
  return text.endsWith('\n') ? text : text + '\n';
}

/** 是否有未提交输入（含可选标题里的字）。 */
export function captureIsDirty(draft: CaptureDraft): boolean {
  return draft.title.trim().length > 0 || draft.body.trim().length > 0;
}

/** 同目录唯一基名：已占用就依次 -2 / -3…，与 NoteService.uniqueRelPath 同策略。 */
export function captureUniqueFileName(base: string, existsName: (name: string) => boolean): string {
  if (!existsName(base + '.md')) {
    return base;
  }
  let index: number = 2;
  while (existsName(base + '-' + index.toString() + '.md')) {
    index++;
  }
  return base + '-' + index.toString();
}

/** 目标「随手记」项已被非目录占用时，给出明确冲突说明，不覆盖也不另择隐藏目录。 */
export function captureFolderBlockedReason(exists: boolean, isDir: boolean): string {
  if (exists && !isDir) {
    return '「随手记」已是一篇笔记，无法建立同名文件夹';
  }
  return '';
}

/** 可读错误仅限操作 / 类别，不复制正文、标题或底层绝对路径。 */
export function captureErrorMessage(error: Object): string {
  const message: string = (error as Error).message ?? '';
  if (message.indexOf('随手记') >= 0 && message.indexOf('文件夹') >= 0) {
    return '「随手记」名称已被占用，无法保存';
  }
  if (message.indexOf('CREATE_CONFLICT') >= 0) {
    return '保存冲突，请重试';
  }
  return '保存失败，请检查知识库是否可写后重试';
}

/**
 * 保存前的纯规划（不含 IO）：校验正文、生成基础名、按当前占用情况求唯一相对路径与保真正文。
 * 真实写入仍由 NoteService.captureNote 在保存队列内复核冲突，不依赖此处的一次性查询。
 */
export function capturePlan(title: string, body: string, now: Date,
  exists: (relPath: string) => boolean): CapturePlan {
  if (!captureCanSave(body)) {
    return { ok: false, relPath: '', content: '', reason: '请先输入正文' };
  }
  const base: string = captureFileTitle(title, now);
  const name: string = captureUniqueFileName(base, (candidate: string): boolean => {
    return exists(CAPTURE_FOLDER + '/' + candidate);
  });
  return {
    ok: true,
    relPath: CAPTURE_FOLDER + '/' + name + '.md',
    content: captureBody(body),
    reason: ''
  };
}
