/**
 * v2.74 全库待办 · 任务解析与最小写回（纯逻辑：零系统 Kit 依赖 / 零 UI / 零日志 / 零第三方依赖）。
 *
 * 口径见 docs/releases/v2.74/需求文档.md D1 / D2 / D6 / 74.1 / 74.6：
 *   - 只认 Markdown 任务列表项里的未完成 `[ ]`；`[x]` / `[X]` 不返回；
 *   - 排除 YAML frontmatter、围栏代码、HTML 注释、行内代码、链接目的地、`[[...]]` 里的 @；
 *   - 截止日期只认 `📅`(U+1F4C5) + 可选的 1 个 U+FE0F + 至少一个空格/tab + 合法 YYYY-MM-DD；
 *   - 负责人只认位于任务文字开头 / 空白之后的 `@`，名字 1–32 个字符；
 *   - 最小写回只把 `[ ]` 的空格换成 `x`。
 *
 * 解释性决定（需求未逐字写死处）：
 *   1. 行内代码按单行配对：任务文字本身就是单行范围；未闭合的反引号按普通文本处理，
 *      它后面的 `<!--` 仍照常当作 HTML 注释开头（字面口径）。
 *   2. 围栏与 HTML 注释在同一遍状态机里互斥：围栏内不认注释开头、注释内不认围栏；
 *      这样代码块里的 `<!--` 不会吞掉后续正文，注释里的 ``` / ~~~ 也不会打开围栏。
 *      围栏前导空格按“每一层块引用之后最多 3 个空格”判定，闭合围栏允许同样的块引用前缀。
 *   3. 可见文本掩码保持 UTF-16 下标与字符串长度不变：注释、行内代码、链接目的地、autolink
 *      的字符替换为空格；`[[...]]` 只在“负责人掩码”里抹掉，📅 仍按可见文本解析
 *      （D6 原文只点名 `@` 在双链文字里不解析）。双链同样按单行配对；未闭合的 `[[`
 *      按普通文本处理，与未闭合反引号的字面口径一致。
 *   4. 日期回读用 setUTCFullYear 而不是裸 Date.UTC：Date.UTC(0..99, ...) 会被当成 19xx，
 *      年份 0000–0099 的 4 位日期会误判；语义仍是 UTC 公历回读。
 *   5. 排序 / 分组 / 筛选都返回新数组、新对象；任务项按引用复用，不修改入参。
 *   6. 列表前缀与任务文字去空白只认空格与 tab（按 D1 / D6 逐字）；日期之后的“空白”
 *      放宽到任意 Unicode 空白（含全角空格），与“空白或行尾”的自然读法一致。
 *   7. 仅对 frontmatter 首行做 UTF-8 BOM 剥离（需求只在这里点名 BOM）；BOM 之后的
 *      普通任务行不额外剥离 BOM，按“行首是空格/tab 缩进或块引用”的字面口径。
 *   8. 负责人名字按字面区分，大小写 / 全角半角不归一；`all` / `none` 是筛选项保留值，
 *      若笔记里真写了 `@all` / `@none`，会与保留筛选项重名，这是需求语法的已知字面限制。
 */

export interface TodoTask {
  /** path + '::' + line（line 为 1-based 原始行号）。 */
  id: string;
  /** 库内相对路径。 */
  path: string;
  /** 去掉目录与 .md / .markdown 后缀的笔记名。 */
  title: string;
  /** 1-based 原始行号。 */
  line: number;
  /** 复选框之后的任务文字（去首尾空格/tab；保留内部一切原文），可为空串。 */
  text: string;
  /** '' 或合法的 YYYY-MM-DD。 */
  dueDate: string;
  /** 去重后的负责人名，保留首次出现顺序。 */
  assignees: string[];
  /** 原始 content 中 '[' 的 UTF-16 下标（即 '[ ]' 三个字符的起点）。 */
  markerOffset: number;
}

export interface TodoGroup {
  path: string;
  title: string;
  tasks: TodoTask[];
}

export interface TodoToggleResult {
  applied: boolean;
  text: string;
  /** 'ok' | 'stale'。 */
  reason: string;
}

export interface TodoAssigneeOption {
  value: string;
  label: string;
  count: number;
}

export const TODO_FILTER_ALL: string = 'all';
export const TODO_FILTER_NONE: string = 'none';

const TODO_DUE_MARKER: string = '📅';
const TODO_TASK_LINE_RE: RegExp = /^([ \t]*(?:>[ \t]*)*(?:[-*+][ \t]+|[0-9]+[.)][ \t]+))\[([ xX])\](?:[ \t]|$)/;
const TODO_DATE_RE: RegExp = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const TODO_AUTOLINK_SCHEME_RE: RegExp = /^[A-Za-z][A-Za-z0-9+.\-]*:/;
const TODO_AUTOLINK_EMAIL_RE: RegExp = /^[^@\s<>]+@[^@\s<>]+$/;
const TODO_ASSIGNEE_TERMINATORS: string = '@#[](),，、;；';

interface TodoFenceLine {
  matched: boolean;
  char: string;
  length: number;
  rest: string;
}

interface TodoMaskResult {
  mask: string;
  endInComment: boolean;
}

// ---------------------------------------------------------------------------
// 基础字符串工具
// ---------------------------------------------------------------------------

function compareTodoCodeUnits(a: string, b: string): number {
  if (a < b) {
    return -1;
  }
  if (a > b) {
    return 1;
  }
  return 0;
}

function isSpaceOrTab(ch: string): boolean {
  return ch === ' ' || ch === '\t';
}

/** 任意 Unicode 空白（含全角空格）；空串不算。 */
function isTodoWhitespaceChar(ch: string): boolean {
  return ch.length > 0 && ch.trim().length === 0;
}

function containsTodoString(list: string[], target: string): boolean {
  for (let i = 0; i < list.length; i++) {
    if (list[i] === target) {
      return true;
    }
  }
  return false;
}

/** 按码点计数（代理对算 1 个字符）。 */
function countTodoChars(value: string): number {
  let count: number = 0;
  let i: number = 0;
  while (i < value.length) {
    const code: number = value.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < value.length) {
      const next: number = value.charCodeAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        i += 2;
        count++;
        continue;
      }
    }
    i++;
    count++;
  }
  return count;
}

function padTodoNumber(value: number, width: number): string {
  let text: string = String(Math.abs(value));
  while (text.length < width) {
    text = '0' + text;
  }
  return value < 0 ? '-' + text : text;
}

// ---------------------------------------------------------------------------
// 行切分（保留原始下标；兼容 CRLF 与末尾无换行）
// ---------------------------------------------------------------------------

function todoLineStarts(content: string): number[] {
  const starts: number[] = [0];
  for (let i = 0; i < content.length; i++) {
    if (content.charCodeAt(i) === 10) {
      starts.push(i + 1);
    }
  }
  return starts;
}

/** 每行去掉行尾 CR（若有），行内其余字符原样保留。 */
function todoLineTexts(content: string, starts: number[]): string[] {
  const lines: string[] = [];
  for (let index = 0; index < starts.length; index++) {
    const start: number = starts[index];
    const end: number = index + 1 < starts.length ? starts[index + 1] - 1 : content.length;
    let line: string = content.substring(start, end);
    if (line.length > 0 && line.charCodeAt(line.length - 1) === 13) {
      line = line.substring(0, line.length - 1);
    }
    lines.push(line);
  }
  return lines;
}

/** 返回 frontmatter 闭合行的 0-based 下标；不存在 / 未闭合返回 -1（按普通 Markdown 处理）。 */
function todoFrontmatterEndLine(lines: string[]): number {
  if (lines.length === 0) {
    return -1;
  }
  let first: string = lines[0];
  if (first.length > 0 && first.charCodeAt(0) === 0xFEFF) {
    first = first.substring(1);
  }
  if (first.trim() !== '---') {
    return -1;
  }
  for (let i = 1; i < lines.length; i++) {
    const trimmed: string = lines[i].trim();
    if (trimmed === '---' || trimmed === '...') {
      return i;
    }
  }
  return -1;
}

// ---------------------------------------------------------------------------
// 围栏代码
// ---------------------------------------------------------------------------

function todoFenceNoMatch(): TodoFenceLine {
  const none: TodoFenceLine = { matched: false, char: '', length: 0, rest: '' };
  return none;
}

/**
 * 解析“围栏候选行”：任意层块引用前缀（`>` 前后允许空格/tab，每层块引用前最多 3 个空格；
 * 无块引用时行首最多 3 个空格）后的 3 个及以上同字符反引号/波浪线。
 * 返回 rest 以便调用方区分开栏（info 串任意）与闭栏（rest 仅空白）。
 */
function readTodoFenceLine(line: string): TodoFenceLine {
  const n: number = line.length;
  let i: number = 0;
  while (true) {
    let j: number = i;
    let spaces: number = 0;
    let hasTab: boolean = false;
    while (j < n && (line.charAt(j) === ' ' || line.charAt(j) === '\t')) {
      if (line.charAt(j) === ' ') {
        spaces++;
      } else {
        hasTab = true;
      }
      j++;
    }
    if (j < n && line.charAt(j) === '>') {
      i = j + 1;
      continue;
    }
    if (spaces > 3 || hasTab) {
      return todoFenceNoMatch();
    }
    i = j;
    break;
  }
  if (i >= n) {
    return todoFenceNoMatch();
  }
  const ch: string = line.charAt(i);
  if (ch !== '`' && ch !== '~') {
    return todoFenceNoMatch();
  }
  let runEnd: number = i;
  while (runEnd < n && line.charAt(runEnd) === ch) {
    runEnd++;
  }
  if (runEnd - i < 3) {
    return todoFenceNoMatch();
  }
  const fence: TodoFenceLine = {
    matched: true,
    char: ch,
    length: runEnd - i,
    rest: line.substring(runEnd)
  };
  return fence;
}

// ---------------------------------------------------------------------------
// 可见文本掩码（注释 / 行内代码 / 链接目的地 / autolink）
// ---------------------------------------------------------------------------

/** 同行等长反引号串配对；返回闭合串起点，找不到返回 -1。 */
function findTodoBacktickClose(line: string, from: number, runLength: number): number {
  let k: number = from;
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
      return k;
    }
    k = e;
  }
  return -1;
}

/** 从 '(' 出发找配对的 ')'（允许嵌套）；不要求深度上限，返回 ')' 下标或 -1。 */
function findTodoLinkDestinationEnd(line: string, openIndex: number): number {
  let depth: number = 0;
  for (let k = openIndex; k < line.length; k++) {
    const c: string = line.charAt(k);
    if (c === '(') {
      depth++;
    } else if (c === ')') {
      depth--;
      if (depth === 0) {
        return k;
      }
      if (depth < 0) {
        return -1;
      }
    }
  }
  return -1;
}

/** `<https://...>`、`<mailto:...>`、`<a@b.com>` 等 autolink：返回 '>' 下标或 -1。 */
function findTodoAutolinkEnd(line: string, openIndex: number): number {
  const n: number = line.length;
  let close: number = -1;
  for (let k = openIndex + 1; k < n; k++) {
    const c: string = line.charAt(k);
    if (c === '>') {
      close = k;
      break;
    }
    if (c === '<' || isTodoWhitespaceChar(c)) {
      return -1;
    }
  }
  if (close < 0) {
    return -1;
  }
  const inner: string = line.substring(openIndex + 1, close);
  if (inner.length === 0) {
    return -1;
  }
  if (TODO_AUTOLINK_SCHEME_RE.test(inner) || TODO_AUTOLINK_EMAIL_RE.test(inner)) {
    return close;
  }
  return -1;
}

/**
 * 生成一行“可见文本掩码”：长度与 UTF-16 下标不变，被排除的字符替换为空格。
 * 排除：HTML 注释（可跨行，由 inComment 传入/传出）、行内代码、链接目的地、
 * autolink 目的地。`<!--` 在行内代码里不打开注释；未闭合反引号按普通文本。
 */
function buildTodoLineMask(line: string, startInComment: boolean): TodoMaskResult {
  const n: number = line.length;
  const chars: string[] = line.split('');
  let i: number = 0;
  let inComment: boolean = startInComment;
  while (i < n) {
    if (inComment) {
      const end: number = line.indexOf('-->', i);
      if (end < 0) {
        for (let m = i; m < n; m++) {
          chars[m] = ' ';
        }
        i = n;
        break;
      }
      for (let m = i; m < end + 3 && m < n; m++) {
        chars[m] = ' ';
      }
      i = end + 3;
      inComment = false;
      continue;
    }
    const ch: string = line.charAt(i);
    if (ch === '`') {
      let runEnd: number = i;
      while (runEnd < n && line.charAt(runEnd) === '`') {
        runEnd++;
      }
      const runLength: number = runEnd - i;
      const closeStart: number = findTodoBacktickClose(line, runEnd, runLength);
      if (closeStart >= 0) {
        for (let m = i; m < closeStart + runLength; m++) {
          chars[m] = ' ';
        }
        i = closeStart + runLength;
      } else {
        // 未闭合的反引号按普通文本：不抹掉，继续向后扫描。
        i = runEnd;
      }
      continue;
    }
    if (ch === '<' && line.startsWith('<!--', i)) {
      const end: number = line.indexOf('-->', i + 4);
      if (end < 0) {
        for (let m = i; m < n; m++) {
          chars[m] = ' ';
        }
        i = n;
        inComment = true;
        break;
      }
      for (let m = i; m < end + 3 && m < n; m++) {
        chars[m] = ' ';
      }
      i = end + 3;
      continue;
    }
    if (ch === '<') {
      const autoEnd: number = findTodoAutolinkEnd(line, i);
      if (autoEnd >= 0) {
        for (let m = i; m <= autoEnd; m++) {
          chars[m] = ' ';
        }
        i = autoEnd + 1;
        continue;
      }
      i++;
      continue;
    }
    if (ch === '(' && i > 0 && line.charAt(i - 1) === ']') {
      const close: number = findTodoLinkDestinationEnd(line, i);
      if (close >= 0) {
        for (let m = i; m <= close; m++) {
          chars[m] = ' ';
        }
        i = close + 1;
        continue;
      }
      i++;
      continue;
    }
    i++;
  }
  const result: TodoMaskResult = { mask: chars.join(''), endInComment: inComment };
  return result;
}

/**
 * 负责人掩码：在可见文本掩码的基础上，只把 `[[...]]` 双链文字抹成空格。
 * D6 只点名双链里的 `@` 不解析；📅 仍用可见文本掩码解析（不抹双链）。
 * 未闭合的 `[[` 按普通文本处理。
 */
function buildTodoAssigneeMask(visibleMask: string): string {
  const chars: string[] = visibleMask.split('');
  const n: number = visibleMask.length;
  let i: number = 0;
  while (i + 1 < n) {
    if (visibleMask.charAt(i) === '[' && visibleMask.charAt(i + 1) === '[') {
      let close: number = -1;
      for (let k = i + 2; k + 1 < n; k++) {
        if (visibleMask.charAt(k) === ']' && visibleMask.charAt(k + 1) === ']') {
          close = k;
          break;
        }
      }
      if (close < 0) {
        break;
      }
      for (let m = i; m < close + 2; m++) {
        chars[m] = ' ';
      }
      i = close + 2;
      continue;
    }
    i++;
  }
  return chars.join('');
}

// ---------------------------------------------------------------------------
// 截止日期与负责人
// ---------------------------------------------------------------------------

/** 严格 YYYY-MM-DD + UTC 公历回读（用 setUTCFullYear 避开 Date.UTC 的 0–99 年映射）。 */
function isValidTodoDate(value: string): boolean {
  if (value.length !== 10) {
    return false;
  }
  if (!TODO_DATE_RE.test(value)) {
    return false;
  }
  const year: number = parseInt(value.substring(0, 4), 10);
  const month: number = parseInt(value.substring(5, 7), 10);
  const day: number = parseInt(value.substring(8, 10), 10);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return false;
  }
  const probe: Date = new Date(0);
  probe.setUTCHours(0, 0, 0, 0);
  probe.setUTCFullYear(year, month - 1, day);
  return probe.getUTCFullYear() === year && probe.getUTCMonth() === month - 1 && probe.getUTCDate() === day;
}

/**
 * 在可见文本掩码的 [start, end) 内找第一个合法截止日期。
 * 语法：📅 + 0/1 个 U+FE0F + 至少一个空格/tab + YYYY-MM-DD，日期后为空白或行尾。
 */
function findTodoDueDate(mask: string, start: number, end: number): string {
  let p: number = mask.indexOf(TODO_DUE_MARKER, start);
  while (p >= 0 && p < end) {
    let i: number = p + TODO_DUE_MARKER.length;
    if (i < end && mask.charCodeAt(i) === 0xFE0F) {
      i++;
    }
    let spaces: number = 0;
    while (i < end && isSpaceOrTab(mask.charAt(i))) {
      i++;
      spaces++;
    }
    if (spaces >= 1 && i + 10 <= end) {
      const candidate: string = mask.substring(i, i + 10);
      if (isValidTodoDate(candidate)) {
        const after: number = i + 10;
        if (after === end || isTodoWhitespaceChar(mask.charAt(after))) {
          return candidate;
        }
      }
    }
    p = mask.indexOf(TODO_DUE_MARKER, p + TODO_DUE_MARKER.length);
  }
  return '';
}

function isTodoAssigneeTerminator(ch: string): boolean {
  return TODO_ASSIGNEE_TERMINATORS.indexOf(ch) >= 0;
}

/**
 * 在负责人掩码的 [start, end) 内解析 `@名字`：
 * `@` 必须在任务文字开头或紧跟空白；名字到空白 / 终止符结束，按码点计 1–32 个字符；
 * 去重并保留首次出现顺序；按字面比较。
 */
function findTodoAssignees(assigneeMask: string, start: number, end: number): string[] {
  const names: string[] = [];
  let i: number = start;
  while (i < end) {
    if (assigneeMask.charAt(i) !== '@') {
      i++;
      continue;
    }
    const eligible: boolean = i === start || isTodoWhitespaceChar(assigneeMask.charAt(i - 1));
    if (!eligible) {
      i++;
      continue;
    }
    let j: number = i + 1;
    while (j < end) {
      const c: string = assigneeMask.charAt(j);
      if (isTodoWhitespaceChar(c) || isTodoAssigneeTerminator(c)) {
        break;
      }
      j++;
    }
    const name: string = assigneeMask.substring(i + 1, j);
    const count: number = countTodoChars(name);
    if (count >= 1 && count <= 32) {
      if (!containsTodoString(names, name)) {
        names.push(name);
      }
    }
    if (j === i + 1) {
      // 空名字：只跳过这个 '@'，让后面的 `@` 仍有机会成为标记。
      i = i + 1;
    } else {
      i = j;
    }
  }
  return names;
}

// ---------------------------------------------------------------------------
// 单行任务解析
// ---------------------------------------------------------------------------

function parseTodoTaskLine(
  line: string,
  lineStart: number,
  lineNumber: number,
  path: string,
  title: string,
  visibleMask: string
): TodoTask | null {
  const match: RegExpExecArray | null = TODO_TASK_LINE_RE.exec(line);
  if (match === null) {
    return null;
  }
  // 只返回未完成 `[ ]`；`[x]` / `[X]` 留在原文，不列出。
  if (match[2] !== ' ') {
    return null;
  }
  const markerInLine: number = match[1].length;
  const afterMarker: number = markerInLine + 3;
  const rawAfter: string = line.substring(afterMarker);
  let lead: number = 0;
  while (lead < rawAfter.length && isSpaceOrTab(rawAfter.charAt(lead))) {
    lead++;
  }
  let trail: number = rawAfter.length;
  while (trail > lead && isSpaceOrTab(rawAfter.charAt(trail - 1))) {
    trail--;
  }
  const text: string = rawAfter.substring(lead, trail);
  const textStart: number = afterMarker + lead;
  const textEnd: number = afterMarker + trail;

  const dueDate: string = findTodoDueDate(visibleMask, textStart, textEnd);
  const assigneeMask: string = buildTodoAssigneeMask(visibleMask);
  const assignees: string[] = findTodoAssignees(assigneeMask, textStart, textEnd);

  const task: TodoTask = {
    id: path + '::' + String(lineNumber),
    path: path,
    title: title,
    line: lineNumber,
    text: text,
    dueDate: dueDate,
    assignees: assignees,
    markerOffset: lineStart + markerInLine
  };
  return task;
}

// ---------------------------------------------------------------------------
// 导出：解析
// ---------------------------------------------------------------------------

/** 取最后 `/` 之后，去掉结尾 `.md` / `.markdown`（大小写不敏感）。 */
export function todoNoteTitle(path: string): string {
  const slash: number = path.lastIndexOf('/');
  let base: string = slash >= 0 ? path.substring(slash + 1) : path;
  const lower: string = base.toLowerCase();
  if (lower.endsWith('.markdown')) {
    base = base.substring(0, base.length - 9);
  } else if (lower.endsWith('.md')) {
    base = base.substring(0, base.length - 3);
  }
  return base;
}

/** 解析一篇笔记正文里的未完成任务（按原始行号升序）。 */
export function parseTodoTasksForPath(content: string, path: string): TodoTask[] {
  const tasks: TodoTask[] = [];
  const title: string = todoNoteTitle(path);
  const starts: number[] = todoLineStarts(content);
  const lines: string[] = todoLineTexts(content, starts);
  const frontmatterEnd: number = todoFrontmatterEndLine(lines);
  let inFence: boolean = false;
  let fenceChar: string = '';
  let fenceLength: number = 0;
  let inComment: boolean = false;

  for (let index = 0; index < lines.length; index++) {
    if (index <= frontmatterEnd) {
      continue;
    }
    const line: string = lines[index];
    if (inFence) {
      const closing: TodoFenceLine = readTodoFenceLine(line);
      if (
        closing.matched &&
        closing.char === fenceChar &&
        closing.length >= fenceLength &&
        closing.rest.trim().length === 0
      ) {
        inFence = false;
      }
      continue;
    }
    if (!inComment) {
      const opening: TodoFenceLine = readTodoFenceLine(line);
      if (opening.matched) {
        inFence = true;
        fenceChar = opening.char;
        fenceLength = opening.length;
        continue;
      }
    }
    const startedInComment: boolean = inComment;
    const maskResult: TodoMaskResult = buildTodoLineMask(line, inComment);
    inComment = maskResult.endInComment;
    // 行首已在注释里：整行不能是任务（行首 `- [ ]` 必然被注释吞掉）。
    if (startedInComment) {
      continue;
    }
    const task: TodoTask | null = parseTodoTaskLine(
      line,
      starts[index],
      index + 1,
      path,
      title,
      maskResult.mask
    );
    if (task !== null) {
      tasks.push(task);
    }
  }
  return tasks;
}

// ---------------------------------------------------------------------------
// 导出：最小写回与定位
// ---------------------------------------------------------------------------

/**
 * 用最新正文重新定位旧任务：候选 = 未完成任务里 text 完全相同的。
 * 0 个 → -1；1 个 → 它的 markerOffset；多个 → 先找 markerOffset 与 line 都相同的，
 * 再找同 line 的唯一候选，否则 -1（不乱跳）。
 */
export function locateTodoTaskOffset(content: string, task: TodoTask): number {
  const tasks: TodoTask[] = parseTodoTasksForPath(content, task.path);
  const matches: TodoTask[] = [];
  for (let i = 0; i < tasks.length; i++) {
    if (tasks[i].text === task.text) {
      matches.push(tasks[i]);
    }
  }
  if (matches.length === 0) {
    return -1;
  }
  if (matches.length === 1) {
    return matches[0].markerOffset;
  }
  for (let i = 0; i < matches.length; i++) {
    if (matches[i].markerOffset === task.markerOffset && matches[i].line === task.line) {
      return matches[i].markerOffset;
    }
  }
  const sameLine: TodoTask[] = [];
  for (let i = 0; i < matches.length; i++) {
    if (matches[i].line === task.line) {
      sameLine.push(matches[i]);
    }
  }
  if (sameLine.length === 1) {
    return sameLine[0].markerOffset;
  }
  return -1;
}

/**
 * 最小写回：严格校验 `[ ]` 与重新解析结果（markerOffset / line / text 全同）后，
 * 只把 markerOffset+1 的空格换成 `x`；其余字符逐字不变。不修改入参。
 */
export function toggleTodoTaskInText(content: string, task: TodoTask): TodoToggleResult {
  const offset: number = task.markerOffset;
  if (offset < 0 || offset + 3 > content.length) {
    const outOfRange: TodoToggleResult = { applied: false, text: content, reason: 'stale' };
    return outOfRange;
  }
  if (content.substring(offset, offset + 3) !== '[ ]') {
    const notOpen: TodoToggleResult = { applied: false, text: content, reason: 'stale' };
    return notOpen;
  }
  const parsed: TodoTask[] = parseTodoTasksForPath(content, task.path);
  let found: boolean = false;
  for (let i = 0; i < parsed.length; i++) {
    const candidate: TodoTask = parsed[i];
    if (
      candidate.markerOffset === offset &&
      candidate.line === task.line &&
      candidate.text === task.text
    ) {
      found = true;
      break;
    }
  }
  if (!found) {
    const drifted: TodoToggleResult = { applied: false, text: content, reason: 'stale' };
    return drifted;
  }
  const updated: string = content.substring(0, offset + 1) + 'x' + content.substring(offset + 2);
  const ok: TodoToggleResult = { applied: true, text: updated, reason: 'ok' };
  return ok;
}

/** markerOffset 所在行的行首下标（最后一个 `\n` 之后）；越界安全夹紧。 */
export function todoLineStartOffset(content: string, markerOffset: number): number {
  let offset: number = markerOffset;
  if (offset < 0) {
    offset = 0;
  }
  if (offset > content.length) {
    offset = content.length;
  }
  if (offset === 0) {
    return 0;
  }
  const newline: number = content.lastIndexOf('\n', offset - 1);
  return newline + 1;
}

// ---------------------------------------------------------------------------
// 导出：日期状态 / 标签 / 本地日期
// ---------------------------------------------------------------------------

/** 'overdue' | 'today' | 'future' | 'none'；dueDate 非合法 YYYY-MM-DD 时为 'none'。 */
export function todoDueState(dueDate: string, today: string): string {
  if (!isValidTodoDate(dueDate)) {
    return 'none';
  }
  if (dueDate < today) {
    return 'overdue';
  }
  if (dueDate === today) {
    return 'today';
  }
  return 'future';
}

export function todoDueLabel(dueDate: string, today: string): string {
  const state: string = todoDueState(dueDate, today);
  if (state === 'overdue') {
    return '已过期 · ' + dueDate;
  }
  if (state === 'today') {
    return '今天 · ' + dueDate;
  }
  if (state === 'future') {
    return '截止 · ' + dueDate;
  }
  return '';
}

/** 设备本地时区 YYYY-MM-DD。 */
export function todoLocalDate(nowMs: number): string {
  const date: Date = new Date(nowMs);
  const year: number = date.getFullYear();
  const month: number = date.getMonth() + 1;
  const day: number = date.getDate();
  return padTodoNumber(year, 4) + '-' + padTodoNumber(month, 2) + '-' + padTodoNumber(day, 2);
}

// ---------------------------------------------------------------------------
// 导出：排序 / 分组 / 负责人筛选
// ---------------------------------------------------------------------------

/**
 * 按截止日期排序（新数组，不改入参）：
 * 合法日期在前按 dueDate 升序 → path 码元升序 → line 升序 → id 码元升序；
 * 无日期（空串或非法日期，D6 口径“视为没有截止日期”）排最后，同样按 path / line / id。
 */
export function todoSortByDue(tasks: TodoTask[]): TodoTask[] {
  const sorted: TodoTask[] = tasks.slice();
  sorted.sort((a: TodoTask, b: TodoTask): number => {
    const aDated: boolean = isValidTodoDate(a.dueDate);
    const bDated: boolean = isValidTodoDate(b.dueDate);
    if (aDated !== bDated) {
      return aDated ? -1 : 1;
    }
    if (aDated && bDated) {
      const byDue: number = compareTodoCodeUnits(a.dueDate, b.dueDate);
      if (byDue !== 0) {
        return byDue;
      }
    }
    const byPath: number = compareTodoCodeUnits(a.path, b.path);
    if (byPath !== 0) {
      return byPath;
    }
    if (a.line !== b.line) {
      return a.line - b.line;
    }
    return compareTodoCodeUnits(a.id, b.id);
  });
  return sorted;
}

/** 按来源 path 分组：组按 path 码元升序，组内按 line 升序；返回新数组 / 新对象。 */
export function todoGroupByNote(tasks: TodoTask[]): TodoGroup[] {
  const paths: string[] = [];
  const buckets: Map<string, TodoTask[]> = new Map<string, TodoTask[]>();
  for (let i = 0; i < tasks.length; i++) {
    const task: TodoTask = tasks[i];
    if (!buckets.has(task.path)) {
      buckets.set(task.path, []);
      paths.push(task.path);
    }
    const bucket: TodoTask[] = buckets.get(task.path) ?? [];
    bucket.push(task);
  }
  paths.sort((a: string, b: string): number => compareTodoCodeUnits(a, b));
  const groups: TodoGroup[] = [];
  for (let i = 0; i < paths.length; i++) {
    const path: string = paths[i];
    const members: TodoTask[] = (buckets.get(path) ?? []).slice();
    // 组内按原始行号升序；同线（正常解析不会出现）保持入参相对顺序（V8 稳定排序）。
    members.sort((a: TodoTask, b: TodoTask): number => a.line - b.line);
    const group: TodoGroup = { path: path, title: todoNoteTitle(path), tasks: members };
    groups.push(group);
  }
  return groups;
}

/**
 * 负责人筛选项：始终以「全部」开头、「未标负责人」结尾（即使为 0）；
 * 中间每个出现过的负责人按出现在多少条任务里降序，相同按字面码元升序；
 * label：负责人显示 '@' + 名字，value 为裸名字。
 */
export function todoAssigneeOptions(tasks: TodoTask[]): TodoAssigneeOption[] {
  const counts: Map<string, number> = new Map<string, number>();
  let noAssignee: number = 0;
  for (let i = 0; i < tasks.length; i++) {
    const task: TodoTask = tasks[i];
    if (task.assignees.length === 0) {
      noAssignee++;
      continue;
    }
    const seen: Set<string> = new Set<string>();
    for (let j = 0; j < task.assignees.length; j++) {
      const name: string = task.assignees[j];
      if (seen.has(name)) {
        continue;
      }
      seen.add(name);
      const previous: number = counts.has(name) ? (counts.get(name) as number) : 0;
      counts.set(name, previous + 1);
    }
  }
  const names: string[] = [];
  counts.forEach((value: number, key: string): void => {
    names.push(key);
  });
  names.sort((a: string, b: string): number => {
    const countA: number = counts.has(a) ? (counts.get(a) as number) : 0;
    const countB: number = counts.has(b) ? (counts.get(b) as number) : 0;
    if (countA !== countB) {
      return countB - countA;
    }
    return compareTodoCodeUnits(a, b);
  });
  const options: TodoAssigneeOption[] = [];
  const allOption: TodoAssigneeOption = { value: TODO_FILTER_ALL, label: '全部', count: tasks.length };
  options.push(allOption);
  for (let i = 0; i < names.length; i++) {
    const name: string = names[i];
    const count: number = counts.has(name) ? (counts.get(name) as number) : 0;
    const option: TodoAssigneeOption = { value: name, label: '@' + name, count: count };
    options.push(option);
  }
  const noneOption: TodoAssigneeOption = { value: TODO_FILTER_NONE, label: '未标负责人', count: noAssignee };
  options.push(noneOption);
  return options;
}

/** 负责人筛选：'all' 全部新数组；'none' 无负责人；其他按 assignees 包含；保持入参顺序。 */
export function todoFilterTasks(tasks: TodoTask[], assignee: string): TodoTask[] {
  const filtered: TodoTask[] = [];
  for (let i = 0; i < tasks.length; i++) {
    const task: TodoTask = tasks[i];
    let keep: boolean = false;
    if (assignee === TODO_FILTER_ALL) {
      keep = true;
    } else if (assignee === TODO_FILTER_NONE) {
      keep = task.assignees.length === 0;
    } else {
      keep = containsTodoString(task.assignees, assignee);
    }
    if (keep) {
      filtered.push(task);
    }
  }
  return filtered;
}

/** 筛选值归一：'all' / 'none' 或存在于当前负责人名字中 → 原样；否则回落 'all'。 */
export function todoNormalizeAssignee(tasks: TodoTask[], assignee: string): string {
  if (assignee === TODO_FILTER_ALL || assignee === TODO_FILTER_NONE) {
    return assignee;
  }
  for (let i = 0; i < tasks.length; i++) {
    const names: string[] = tasks[i].assignees;
    for (let j = 0; j < names.length; j++) {
      if (names[j] === assignee) {
        return assignee;
      }
    }
  }
  return TODO_FILTER_ALL;
}

/** 待办提示用的短文本：超长截断并加省略号。 */
export function todoShortText(text: string): string {
  const limit: number = 24;
  return text.length > limit ? text.substring(0, limit) + '…' : text;
}

/** 本地时钟 HH:mm 文案。 */
export function todoClockLabel(nowMs: number): string {
  const date: Date = new Date(nowMs);
  return date.getHours().toString().padStart(2, '0') + ':' +
    date.getMinutes().toString().padStart(2, '0');
}

/** 最新正文 → 1-based 行号（仅用于预览滚动定位）。 */
export function todoLineAtOffset(content: string, offset: number): number {
  let line: number = 1;
  const limit: number = Math.max(0, Math.min(offset, content.length));
  for (let i: number = 0; i < limit; i++) {
    if (content.charAt(i) === '\n') {
      line++;
    }
  }
  return line;
}
