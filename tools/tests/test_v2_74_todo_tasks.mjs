import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { resolveSourcePath, readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { buildSync } = require('esbuild');
const bundle = buildSync({
  entryPoints: [resolveSourcePath(new URL('../../entry/src/main/ets/model/TodoTasks.ets', import.meta.url))],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  write: false,
  resolveExtensions: ['.ets', '.ts', '.js'],
  loader: { '.ets': 'ts' }
}).outputFiles[0].text;
const todoModule = { exports: {} };
new Function('module', 'exports', 'require', bundle)(todoModule, todoModule.exports, () => {
  throw new Error('unexpected runtime require');
});
const {
  TODO_FILTER_ALL,
  TODO_FILTER_NONE,
  todoNoteTitle,
  parseTodoTasksForPath,
  toggleTodoTaskInText,
  locateTodoTaskOffset,
  todoClockLabel,
  todoLineAtOffset,
  todoLineStartOffset,
  todoShortText,
  todoDueState,
  todoDueLabel,
  todoSortByDue,
  todoGroupByNote,
  todoAssigneeOptions,
  todoFilterTasks,
  todoNormalizeAssignee,
  todoLocalDate
} = todoModule.exports;

// 手工构造 TodoTask（排序 / 分组 / 筛选用），字段与解析结果同形。
function task(path, line, text, dueDate = '', assignees = []) {
  return {
    id: `${path}::${line}`,
    path,
    title: path.substring(path.lastIndexOf('/') + 1),
    line,
    text,
    dueDate,
    assignees,
    markerOffset: 0
  };
}

function changedIndexes(a, b) {
  assert.equal(a.length, b.length, 'length must be unchanged');
  const changed = [];
  for (let i = 0; i < a.length; i++) {
    if (a.charAt(i) !== b.charAt(i)) {
      changed.push(i);
    }
  }
  return changed;
}

// ---------------------------------------------------------------------------
// 1. 任务识别（D1）
// ---------------------------------------------------------------------------

test('v2.74 tasks: unordered / ordered / indent / blockquote list forms are recognized', () => {
  const content = [
    '- [ ] dash',
    '  * [ ] star',
    '+ [ ] plus',
    '1. [ ] one dot',
    '2) [ ] two paren',
    '\t- [ ] tab indent',
    '    - [ ] four spaces is still a task',
    '> - [ ] quote',
    '>> 1. [ ] nested quote ordered',
    '  >  >  * [ ] spaced quotes',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'notes/a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [1, 'dash'],
      [2, 'star'],
      [3, 'plus'],
      [4, 'one dot'],
      [5, 'two paren'],
      [6, 'tab indent'],
      [7, 'four spaces is still a task'],
      [8, 'quote'],
      [9, 'nested quote ordered'],
      [10, 'spaced quotes']
    ]
  );
  // 每条的 id / title / path 同源。
  assert.equal(tasks[0].id, 'notes/a.md::1');
  assert.equal(tasks[0].path, 'notes/a.md');
  assert.equal(tasks[0].title, 'a');
});

test('v2.74 tasks: empty text is allowed, but "]" must be followed by whitespace or end of line', () => {
  const content = [
    'A',
    '- [ ]',
    '- [ ]   ',
    '- [ ]\t',
    '- [ ]\ttabbed',
    '- [ ]x',
    '- []',
    '- [ ] fine'
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [2, ''],
      [3, ''],
      [4, ''],
      [5, 'tabbed'],
      [8, 'fine']
    ]
  );
  // `- [ ]` 到行尾也是任务：第 2 行 markerOffset 指向 '['。
  assert.equal(tasks[0].markerOffset, content.indexOf('- [ ]') + 2);
  assert.equal(content.substring(tasks[0].markerOffset, tasks[0].markerOffset + 3), '[ ]');
});

test('v2.74 tasks: only open [ ] boxes are returned; [x], [X] and other brackets are skipped', () => {
  const content = [
    '- [x] done lower',
    '- [X] done upper',
    '- [!] bang',
    '- [a] alpha',
    '- [-] dash',
    '- [ ] open',
    '- [x] [ ] second box on a done line',
    '- [ ] [x] open line keeps text',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [6, 'open'],
      [8, '[x] open line keeps text']
    ]
  );
});

test('v2.74 tasks: text trims only leading/trailing spaces and tabs and keeps interior verbatim', () => {
  const content = [
    '- [ ]   keep  two  spaces\tinside   ',
    '- [ ]\t\tindent me',
    '- [ ] 前后 空格  ',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(tasks.map((t) => t.text), ['keep  two  spaces\tinside', 'indent me', '前后 空格']);
  // 内部文字原样保留，不折叠空白。
  assert.equal(tasks[0].text.length, 'keep  two  spaces\tinside'.length);
  assert.ok(tasks[0].text.includes('  two  '));
  assert.ok(tasks[0].text.includes('\t'));
});

test('v2.74 tasks: line numbers are 1-based across CRLF, lone LF and a missing trailing newline', () => {
  const content = 'intro\r\n\r\n- [ ] one\r\n  - [ ] two\r\n- [ ] last';
  const tasks = parseTodoTasksForPath(content, 'notes/a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [3, 'one'],
      [4, 'two'],
      [5, 'last']
    ]
  );
  assert.deepEqual(
    tasks.map((t) => content.substring(t.markerOffset, t.markerOffset + 3)),
    ['[ ]', '[ ]', '[ ]']
  );
  assert.equal(tasks[0].markerOffset, content.indexOf('- [ ] one') + 2);
  assert.equal(tasks[1].markerOffset, content.indexOf('  - [ ] two') + 4);
  assert.equal(tasks[2].markerOffset, content.indexOf('- [ ] last') + 2);
  assert.deepEqual(tasks.map((t) => t.id), ['notes/a.md::3', 'notes/a.md::4', 'notes/a.md::5']);
});

test('v2.74 tasks: table rows, paragraphs and malformed list prefixes are not tasks', () => {
  const content = [
    '| - [ ] x |',
    '  | - [ ] y |',
    'paragraph - [ ] z',
    'foo bar',
    '-[ ] no space after dash',
    '1.[ ] no space after dot',
    '2)[ ] no space after paren',
    '- [ ]\tvalid after tab',
    '\t1. [ ] ordered after tab'
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [8, 'valid after tab'],
      [9, 'ordered after tab']
    ]
  );
});

// ---------------------------------------------------------------------------
// 2. 排除项
// ---------------------------------------------------------------------------

test('v2.74 exclude: YAML frontmatter is skipped, including BOM; unclosed frontmatter is ordinary Markdown', () => {
  const closed = [
    '---',
    'title: - [ ] front',
    '- [ ] front task',
    '...',
    '- [ ] real'
  ].join('\n');
  assert.deepEqual(
    parseTodoTasksForPath(closed, 'a.md').map((t) => [t.line, t.text]),
    [[5, 'real']]
  );

  const withBom = '\uFEFF---\r\n- [ ] hidden\r\n---\r\n- [ ] shown\r\n';
  assert.deepEqual(
    parseTodoTasksForPath(withBom, 'a.md').map((t) => [t.line, t.text]),
    [[4, 'shown']]
  );

  // 没有闭合行：按普通 Markdown 处理，不吞正文。
  const unclosed = '---\ntitle: x\n- [ ] still a task\n';
  const tasks = parseTodoTasksForPath(unclosed, 'a.md');
  assert.deepEqual(tasks.map((t) => [t.line, t.text]), [[3, 'still a task']]);
  assert.equal(tasks[0].markerOffset, unclosed.indexOf('- [ ]') + 2);
});

test('v2.74 exclude: backtick and tilde fences hide contents; longer / spaced / quoted fences close', () => {
  const content = [
    '```',
    '- [ ] in backtick fence',
    '```',
    '~~~',
    '- [ ] in tilde fence',
    '~~~',
    '  ```js',
    '- [ ] in indented fence',
    '  ```',
    '> ```',
    '> - [ ] in quoted fence',
    '> ```',
    '````',
    '- [ ] in four fence',
    '```',
    '- [ ] still inside four fence',
    '````',
    '```',
    '- [ ] closed by a longer fence',
    '````',
    '- [ ] after fences'
  ].join('\n');
  assert.deepEqual(
    parseTodoTasksForPath(content, 'a.md').map((t) => [t.line, t.text]),
    [[21, 'after fences']]
  );
});

test('v2.74 exclude: unclosed fences hide the rest; wrong char / short close / closing info string do not close', () => {
  const unclosed = '```\n- [ ] hidden\n~~~\n- [ ] hidden too\n';
  assert.deepEqual(parseTodoTasksForPath(unclosed, 'a.md'), []);

  const shortClose = '````\n- [ ] hidden\n```\n- [ ] still hidden\n';
  assert.deepEqual(parseTodoTasksForPath(shortClose, 'a.md'), []);

  const infoOnClose = '```js\n- [ ] hidden\n``` js\n- [ ] still hidden\n';
  assert.deepEqual(parseTodoTasksForPath(infoOnClose, 'a.md'), []);

  const tildeLong = '~~~~\n- [ ] hidden\n~~~\n- [ ] still hidden\n~~~~\n- [ ] visible\n';
  assert.deepEqual(
    parseTodoTasksForPath(tildeLong, 'a.md').map((t) => [t.line, t.text]),
    [[6, 'visible']]
  );
});

test('v2.74 exclude: HTML comments (single-line, multi-line, unclosed) hide task lines', () => {
  const content = [
    '<!-- - [ ] hidden on one line -->',
    '- [ ] visible after comment',
    '<!--',
    '- [ ] hidden multi',
    '-->',
    '- [ ] visible after multi',
    '<!--',
    '- [ ] hidden unclosed',
    '- [ ] hidden until end'
  ].join('\n');
  assert.deepEqual(
    parseTodoTasksForPath(content, 'a.md').map((t) => [t.line, t.text]),
    [
      [2, 'visible after comment'],
      [6, 'visible after multi']
    ]
  );
});

test('v2.74 exclude: comment inside a task line keeps the task and its raw text, but hides its markers', () => {
  const content = [
    '- [ ] 做事 <!-- @甲 📅 2026-01-01 -->',
    '- [ ] 写周报 `<!-- @乙` @丙',
    '- [ ] 仍在正文 @丁',
    '- [ ] 收尾 <!--',
    '- [ ] 被注释吞掉 @己',
    '-->',
    '- [ ] 后面 @戊'
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [1, '做事 <!-- @甲 📅 2026-01-01 -->'],
      [2, '写周报 `<!-- @乙` @丙'],
      [3, '仍在正文 @丁'],
      [4, '收尾 <!--'],
      [7, '后面 @戊']
    ]
  );
  assert.equal(tasks[0].dueDate, '');
  assert.deepEqual(tasks[0].assignees, []);
  // 行内代码里的 `<!--` 不打开注释；代码外的 @丙 仍解析。
  assert.equal(tasks[1].dueDate, '');
  assert.deepEqual(tasks[1].assignees, ['丙']);
  assert.deepEqual(tasks[2].assignees, ['丁']);
  assert.deepEqual(tasks[3].assignees, []);
  assert.deepEqual(tasks[4].assignees, ['戊']);
});

test('v2.74 exclude: inline code hides markers; unclosed backticks are plain text', () => {
  const content = [
    '- [ ] 用 `@甲 📅 2026-01-01` 写代码',
    '- [ ] `未闭合 @乙 📅 2026-01-02',
    '- [ ] 正常 @丙 📅 2026-01-03',
    '- [ ] ``双反引号 @丁 ` @戊`` @己',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 4);
  // 行内代码里的 @ / 📅 都不解析。
  assert.equal(tasks[0].dueDate, '');
  assert.deepEqual(tasks[0].assignees, []);
  // 未闭合反引号按普通文本 → 后面的标记按可见文字解析。
  assert.equal(tasks[1].dueDate, '2026-01-02');
  assert.deepEqual(tasks[1].assignees, ['乙']);
  assert.equal(tasks[2].dueDate, '2026-01-03');
  assert.deepEqual(tasks[2].assignees, ['丙']);
  // 同长度反引号串配对：`` ... `` 包住 @丁 与单个反引号后的 @戊；代码外 @己 可见。
  assert.equal(tasks[3].dueDate, '');
  assert.deepEqual(tasks[3].assignees, ['己']);
});

test('v2.74 exclude: link destinations and autolinks are hidden; link/image labels stay visible', () => {
  const content = [
    '- [ ] 看 [文档](https://example.com/@甲/📅 2026-01-01) @乙 📅 2026-01-02',
    '- [ ] 图 ![alt @丙](img/@丁-2026-01-03.png) @戊',
    '- [ ] 嵌套 [label](a(b)@c) @丁',
    '- [ ] autolink <https://example.com/@己> @庚',
    '- [ ] 普通括号 (@辛) @壬',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 5);
  assert.deepEqual(tasks[0].assignees, ['乙']);
  assert.equal(tasks[0].dueDate, '2026-01-02');
  // 图片 alt 属于可见 label：@丙 解析；目的地里的 @丁 / 日期不解析。
  assert.deepEqual(tasks[1].assignees, ['丙', '戊']);
  assert.equal(tasks[1].dueDate, '');
  assert.deepEqual(tasks[2].assignees, ['丁']);
  assert.equal(tasks[2].dueDate, '');
  assert.deepEqual(tasks[3].assignees, ['庚']);
  // `(@辛)` 的 @ 前面是 '(' 不是空白 → 不算。
  assert.deepEqual(tasks[4].assignees, ['壬']);
});

test('v2.74 exclude: wikilink text hides @ only; 📅 inside wikilink is still visible per D6 literal wording', () => {
  const content = [
    '- [ ] 参见 [[note@甲]] 和 [[b@乙|别名@丙]] @丁 📅 2026-02-03',
    '- [ ] [[note@甲 📅 2026-02-05 ]] @丁',
    '- [ ] 未闭合 [[x @戊',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 3);
  assert.deepEqual(tasks[0].assignees, ['丁']);
  assert.equal(tasks[0].dueDate, '2026-02-03');
  // 双链里只有 @ 不解析：📅 按普通可见文本解析（D6 原文只点名 @）。
  assert.deepEqual(tasks[1].assignees, ['丁']);
  assert.equal(tasks[1].dueDate, '2026-02-05');
  // 未闭合 [[ 按普通文本；@戊 前面是空白 → 解析。
  assert.deepEqual(tasks[2].assignees, ['戊']);
  assert.equal(tasks[2].dueDate, '');
});

// ---------------------------------------------------------------------------
// 3. D6：截止日期 / 负责人
// ---------------------------------------------------------------------------

test('v2.74 due: only real Gregorian dates in strict YYYY-MM-DD form are accepted', () => {
  const content = [
    '- [ ] a 📅 2026-12-24',
    '- [ ] b 📅 2026-02-30',
    '- [ ] c 📅 2026-13-01',
    '- [ ] d 📅 2026-1-1',
    '- [ ] e 📅 2024-02-29',
    '- [ ] f 📅 2025-02-29',
    '- [ ] g 📅 2026-04-31',
    '- [ ] h 📅 2026-00-10',
    '- [ ] i 📅 2026-12-00',
    '- [ ] j 📅 2026-12-24. 后面',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => t.dueDate),
    ['2026-12-24', '', '', '', '2024-02-29', '', '', '', '', '']
  );
});

test('v2.74 due: optional U+FE0F, required space/tab, and a whitespace or line-end boundary after the date', () => {
  const content = [
    '- [ ] a 📅\uFE0F 2026-03-01',
    '- [ ] b 📅 2026-03-02',
    '- [ ] c 📅2026-03-03',
    '- [ ] d 📅  2026-03-04',
    '- [ ] e 📅\t2026-03-05',
    '- [ ] f 📅 2026-03-06.',
    '- [ ] g 📅 2026-03-07x',
    '- [ ] h 📅 2026-03-08 extra',
    '- [ ] i 📅 2026-03-09\tmore',
    '- [ ] j 📅 2026-03-10',
    '- [ ] k 📅\uFE0F\uFE0F 2026-03-11',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => [t.text.charAt(0), t.dueDate]),
    [
      ['a', '2026-03-01'],
      ['b', '2026-03-02'],
      ['c', ''],
      ['d', '2026-03-04'],
      ['e', '2026-03-05'],
      ['f', ''],
      ['g', ''],
      ['h', '2026-03-08'],
      ['i', '2026-03-09'],
      ['j', '2026-03-10'],
      ['k', '']
    ]
  );
});

test('v2.74 due: the first valid 📅 wins; markers work at start, middle and end of the text', () => {
  const content = [
    '- [ ] 📅 2026-02-30 📅 2026-02-28',
    '- [ ] 📅 2026-02-28 📅 2026-03-01',
    '- [ ] 前置 📅 2026-04-01 中间 📅 2026-05-01 后置',
    '- [ ] 📅 2026-06-01',
    '- [ ] 📅 2026-12-24 但 📅 2026-13-01',
    '- [ ] 结尾日期 📅 2026-07-01',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => t.dueDate),
    ['2026-02-28', '2026-02-28', '2026-04-01', '2026-06-01', '2026-12-24', '2026-07-01']
  );
  // 其他 Tasks 符号不解析，保留为普通文字。
  const otherSymbols = parseTodoTasksForPath('- [ ] ⏳ 2026-01-01 🛫 2026-01-02 ⏫ 高 @甲\n', 'a.md');
  assert.equal(otherSymbols[0].dueDate, '');
  assert.equal(otherSymbols[0].text, '⏳ 2026-01-01 🛫 2026-01-02 ⏫ 高 @甲');
  assert.deepEqual(otherSymbols[0].assignees, ['甲']);
});

test('v2.74 assignees: @ at text start or after whitespace only; emails and "(...)" are ignored', () => {
  const content = [
    '- [ ] @开头 做事',
    '- [ ] 做事 @空白后',
    '- [ ] 联系 a@b.com 或 @张三',
    '- [ ] (@括号内) 不算',
    '- [ ] @甲@乙 只算甲',
    '- [ ] 末尾@不是标记',
    '- [ ] 邮件<a@b.com> 收尾',
    '- [ ] 前导@不算 @合法',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => t.assignees),
    [['开头'], ['空白后'], ['张三'], [], ['甲'], [], [], ['合法']]
  );
});

test('v2.74 assignees: all terminators stop the name (half-width and full-width)', () => {
  const content = [
    '- [ ] @甲@乙 后',
    '- [ ] @丙#丁 后',
    '- [ ] @戊[己] 后',
    '- [ ] @庚(辛) 后',
    '- [ ] @壬) 后',
    '- [ ] @子] 后',
    '- [ ] @丑,寅 后',
    '- [ ] @卯，辰 后',
    '- [ ] @巳、午 后',
    '- [ ] @未;申 后',
    '- [ ] @酉；戌 后',
    '- [ ] @亥# 后',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(
    tasks.map((t) => t.assignees),
    [['甲'], ['丙'], ['戊'], ['庚'], ['壬'], ['子'], ['丑'], ['卯'], ['巳'], ['未'], ['酉'], ['亥']]
  );
});

test('v2.74 assignees: 1 and 32 code points are valid, 33 invalid; duplicates dedupe in first-seen order', () => {
  const name32 = 'a'.repeat(32);
  const name33 = 'a'.repeat(33);
  const name32Emoji = 'a'.repeat(31) + '😀';
  const name33Emoji = 'a'.repeat(32) + '😀';
  const content = [
    `- [ ] @${name32} 长名`,
    `- [ ] @${name33} 超长`,
    `- [ ] @a 单字`,
    `- [ ] @${name32Emoji} 32 码点`,
    `- [ ] @${name33Emoji} 33 码点`,
    '- [ ] @张三 @张三 @李四 @张三',
    '- [ ] @Zhang @zhang @张山 @张山',
    '- [ ] @a @A',
    '- [ ] @名字😀 emoji',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(tasks[0].assignees, [name32]);
  assert.deepEqual(tasks[1].assignees, []);
  assert.deepEqual(tasks[2].assignees, ['a']);
  // 按码点计数：31 个 a + 1 个 emoji = 32 个字符 → 有效；33 → 无效。
  assert.deepEqual(tasks[3].assignees, [name32Emoji]);
  assert.deepEqual(tasks[4].assignees, []);
  // 同一行多个负责人、去重并保留首次出现顺序。
  assert.deepEqual(tasks[5].assignees, ['张三', '李四']);
  // 按字面比较：大小写 / 全半角不归一。
  assert.deepEqual(tasks[6].assignees, ['Zhang', 'zhang', '张山']);
  assert.deepEqual(tasks[7].assignees, ['a', 'A']);
  assert.deepEqual(tasks[8].assignees, ['名字😀']);
});

test('v2.74 markers: inline code / link destination / HTML comment markers are never parsed', () => {
  const content = [
    '- [ ] `@甲 📅 2026-01-01` @乙',
    '- [ ] [看 @丙 📅 2026-01-02 交付](https://x/@丁) @戊',
    '- [ ] <!-- @己 📅 2026-01-03 --> @庚',
    '- [ ] `code` @辛 📅 2026-01-04',
    ''
  ].join('\n');
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 4);
  assert.deepEqual(tasks[0].assignees, ['乙']);
  assert.equal(tasks[0].dueDate, '');
  // label 的可见文字仍参与解析：@丙 与 label 里的 📅 解析；目的地 @丁 不解析。
  assert.deepEqual(tasks[1].assignees, ['丙', '戊']);
  assert.equal(tasks[1].dueDate, '2026-01-02');
  assert.deepEqual(tasks[2].assignees, ['庚']);
  assert.equal(tasks[2].dueDate, '');
  assert.deepEqual(tasks[3].assignees, ['辛']);
  assert.equal(tasks[3].dueDate, '2026-01-04');
});

// ---------------------------------------------------------------------------
// 4. 最小写回（74.1 / D4）
// ---------------------------------------------------------------------------

test('v2.74 toggle: only the [ ] space becomes x; CRLF, indent, text, markers and other tasks stay byte-identical', () => {
  const content = [
    '前言',
    '- [ ] 同名任务',
    '- [ ] 同名任务',
    '   - [ ] 带标记 @甲 📅 2026-12-24',
    '\t* [ ]',
    '> 1. [ ] 引用任务',
    '- [x] 已完成',
    '尾巴'
  ].join('\r\n');
  const path = 'notes/周报.md';
  const tasks = parseTodoTasksForPath(content, path);
  assert.deepEqual(
    tasks.map((t) => [t.line, t.text]),
    [
      [2, '同名任务'],
      [3, '同名任务'],
      [4, '带标记 @甲 📅 2026-12-24'],
      [5, ''],
      [6, '引用任务']
    ]
  );
  for (const target of tasks) {
    const beforeTask = JSON.stringify(target);
    const result = toggleTodoTaskInText(content, target);
    assert.equal(result.applied, true, `line ${target.line} should apply`);
    assert.equal(result.reason, 'ok');
    assert.deepEqual(changedIndexes(content, result.text), [target.markerOffset + 1]);
    assert.equal(result.text.charAt(target.markerOffset + 1), 'x');
    assert.equal(result.text.substring(target.markerOffset, target.markerOffset + 3), '[x]');
    // 前后逐字相同（CRLF 与末尾无换行都保留）。
    assert.equal(result.text.substring(0, target.markerOffset), content.substring(0, target.markerOffset));
    assert.equal(
      result.text.substring(target.markerOffset + 3),
      content.substring(target.markerOffset + 3)
    );
    // 不修改入参。
    assert.equal(content, content);
    assert.equal(JSON.stringify(target), beforeTask);
    // 写回后重新解析：该条消失，其余条目数 -1。
    const reparsed = parseTodoTasksForPath(result.text, path);
    assert.equal(reparsed.length, tasks.length - 1);
    assert.ok(!reparsed.some((t) => t.line === target.line && t.text === target.text));
  }
  // 带标记那条的原文（日期 / 负责人 / 多空格）一字未动。
  const marked = tasks[2];
  const markedResult = toggleTodoTaskInText(content, marked);
  assert.ok(markedResult.text.includes('带标记 @甲 📅 2026-12-24'));
  // 空文字任务也保持原有缩进与标记（另取这一条单独勾选它）。
  assert.ok(markedResult.text.includes('\t* [ ]\r\n'));
  const emptyTask = tasks[3];
  assert.equal(emptyTask.text, '');
  const emptyResult = toggleTodoTaskInText(content, emptyTask);
  assert.equal(emptyResult.applied, true);
  assert.ok(emptyResult.text.includes('\t* [x]\r\n'));
  assert.ok(emptyResult.text.includes('> 1. [ ] 引用任务\r\n'));
});

test('v2.74 toggle: identical-looking tasks toggle independently (only the selected one changes)', () => {
  const content = '- [ ] 同名\n- [ ] 同名\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 2);
  assert.notEqual(tasks[0].markerOffset, tasks[1].markerOffset);
  const second = toggleTodoTaskInText(content, tasks[1]);
  assert.equal(second.applied, true);
  assert.equal(second.text, '- [ ] 同名\n- [x] 同名\n');
  const first = toggleTodoTaskInText(content, tasks[0]);
  assert.equal(first.applied, true);
  assert.equal(first.text, '- [x] 同名\n- [ ] 同名\n');
  // 原始终笔未变。
  assert.equal(content, '- [ ] 同名\n- [ ] 同名\n');
});

test('v2.74 toggle: stale when marker drifted, text drifted or line mismatches; returns the input text untouched', () => {
  const content = '- [ ] same\n- [ ] same\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.equal(tasks.length, 2);

  // 旧 markerOffset 漂移后恰好仍落在另一个 "[ ]" 上：line / text 对不上 → stale。
  const shifted = '- [ ] x\n' + content;
  const drifted = toggleTodoTaskInText(shifted, tasks[0]);
  assert.deepEqual(drifted, { applied: false, text: shifted, reason: 'stale' });
  assert.equal(drifted.text, shifted);

  // 同 offset 同 line，但正文文字已变 → stale。
  const renamed = '- [ ] changed\n- [ ] same\n';
  const textDrift = toggleTodoTaskInText(renamed, tasks[0]);
  assert.deepEqual(textDrift, { applied: false, text: renamed, reason: 'stale' });

  // line 对不上（offset / text 都对得上）→ stale。
  const wrongLine = { ...tasks[0], line: 2 };
  const lineDrift = toggleTodoTaskInText(content, wrongLine);
  assert.deepEqual(lineDrift, { applied: false, text: content, reason: 'stale' });

  // text 对不上 → stale。
  const wrongText = { ...tasks[0], text: 'other' };
  const textMismatch = toggleTodoTaskInText(content, wrongText);
  assert.deepEqual(textMismatch, { applied: false, text: content, reason: 'stale' });
});

test('v2.74 toggle: stale for completed boxes, out-of-range offsets, missing tasks and repeated toggles', () => {
  const content = '- [ ] same\n- [ ] same\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');

  // 已勾选（[x]）→ stale，text 原样。
  const completed = '- [x] same\n- [ ] same\n';
  assert.deepEqual(toggleTodoTaskInText(completed, tasks[0]), {
    applied: false,
    text: completed,
    reason: 'stale'
  });

  // 越界 markerOffset → stale，不抛异常。
  assert.deepEqual(toggleTodoTaskInText(content, { ...tasks[0], markerOffset: -1 }), {
    applied: false,
    text: content,
    reason: 'stale'
  });
  assert.deepEqual(toggleTodoTaskInText(content, { ...tasks[0], markerOffset: content.length + 9 }), {
    applied: false,
    text: content,
    reason: 'stale'
  });
  assert.deepEqual(toggleTodoTaskInText(content, { ...tasks[0], markerOffset: content.length - 2 }), {
    applied: false,
    text: content,
    reason: 'stale'
  });

  // `[ ]` 在普通段落里（不是任务）→ stale。
  const paragraph = 'text [ ] here\n';
  const fakeOffset = paragraph.indexOf('[');
  assert.deepEqual(
    toggleTodoTaskInText(paragraph, { ...tasks[0], markerOffset: fakeOffset, line: 1, text: 'here' }),
    { applied: false, text: paragraph, reason: 'stale' }
  );

  // 第一次成功；再用旧 task 对写回后的正文重复调用 → stale，且不会把 [x] 改回去。
  const first = toggleTodoTaskInText(content, tasks[0]);
  assert.equal(first.reason, 'ok');
  const second = toggleTodoTaskInText(first.text, tasks[0]);
  assert.deepEqual(second, { applied: false, text: first.text, reason: 'stale' });
  assert.equal(first.text, '- [x] same\n- [ ] same\n');

  // 任务已消失 → stale。
  const gone = 'nothing here\n';
  assert.deepEqual(toggleTodoTaskInText(gone, tasks[0]), {
    applied: false,
    text: gone,
    reason: 'stale'
  });
});

test('v2.74 toggle: does not mutate the task object or its assignees array', () => {
  const content = '- [ ] 做事 @甲 @乙 📅 2026-12-24\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');
  const target = tasks[0];
  const snapshot = JSON.stringify(target);
  const assigneesRef = target.assignees;
  const result = toggleTodoTaskInText(content, target);
  assert.equal(result.applied, true);
  assert.equal(JSON.stringify(target), snapshot);
  assert.equal(target.assignees, assigneesRef);
  assert.deepEqual(target.assignees, ['甲', '乙']);
  assert.equal(target.dueDate, '2026-12-24');
  assert.equal(target.markerOffset, content.indexOf('['));
});

// ---------------------------------------------------------------------------
// 5. 定位 / 行首
// ---------------------------------------------------------------------------

test('v2.74 locate: a unique task is found again after its line number drifts', () => {
  const original = 'intro\n- [ ] 唯一任务\n';
  const task = parseTodoTasksForPath(original, 'a.md')[0];
  assert.equal(task.line, 2);
  const moved = 'new intro\nmore\n\n- [ ] 唯一任务\n';
  const offset = locateTodoTaskOffset(moved, task);
  assert.equal(offset, moved.indexOf('[ ] 唯一任务'));
  // 其他文字不同的任务不参与候选。
  const other = 'new intro\n- [ ] 别的\n- [ ] 唯一任务\n';
  assert.equal(locateTodoTaskOffset(other, task), other.indexOf('[ ] 唯一任务'));
});

test('v2.74 locate: duplicate text is disambiguated by original line; ambiguity and disappearance return -1', () => {
  const content = '- [ ] 同名\n- [ ] 同名\n- [ ] 同名\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');
  assert.deepEqual(tasks.map((t) => t.line), [1, 2, 3]);
  const original = tasks[1];
  // 原文未变：markerOffset 与 line 都相同的候选 → 取它。
  assert.equal(locateTodoTaskOffset(content, original), original.markerOffset);

  // 顶部插了一行：旧 line 仍是 2，只有一个同名候选在同 line → 取它（新 offset）。
  const inserted = '- [ ] 新来的\n' + content;
  const insertedOffset = locateTodoTaskOffset(inserted, original);
  assert.equal(insertedOffset, inserted.indexOf('[ ] 同名', inserted.indexOf('新来的') + 3));

  // 多个同名候选但旧 line 上没有候选、markerOffset 也对不上 → -1，不乱跳。
  const scrambled = 'a\nb\n\n- [ ] 同名\n\n- [ ] 同名\n';
  assert.equal(locateTodoTaskOffset(scrambled, original), -1);

  // 任务消失 / 全部同名任务都已完成（候选为 0）→ -1。
  assert.equal(locateTodoTaskOffset('没有待办\n', original), -1);
  assert.equal(locateTodoTaskOffset('- [x] 同名\n- [x] 同名\n- [x] 同名\n', original), -1);
});

test('v2.74 locate: same-line single candidate is used when markerOffset drifted but line survived', () => {
  const content = '- [ ] 同名\n- [ ] 同名\n';
  const tasks = parseTodoTasksForPath(content, 'a.md');
  const target = tasks[1];
  // 行首加空格仅使 offset 偏移，line 不变，同名候选中同 line 的只有一个。
  const shifted = '- [ ] 同名\n  - [ ] 同名\n';
  const located = locateTodoTaskOffset(shifted, target);
  assert.equal(located, shifted.indexOf('[ ] 同名', shifted.indexOf('\n') + 1));
  assert.notEqual(located, target.markerOffset);
});

test('v2.74 lineStart: returns the offset after the last newline with safe clamping', () => {
  const content = 'abc\ndef\n\nghi';
  assert.equal(todoLineStartOffset(content, 0), 0);
  assert.equal(todoLineStartOffset(content, 2), 0);
  assert.equal(todoLineStartOffset(content, 3), 0); // 落在 '\n' 上：仍是第 1 行
  assert.equal(todoLineStartOffset(content, 4), 4);
  assert.equal(todoLineStartOffset(content, 7), 4); // 第 2 行末尾的 '\n'
  assert.equal(todoLineStartOffset(content, 8), 8); // 空行
  assert.equal(todoLineStartOffset(content, 9), 9);
  assert.equal(todoLineStartOffset(content, 100), 9); // 超上界夹紧到 content.length
  assert.equal(todoLineStartOffset(content, -5), 0); // 负值夹紧到 0
  assert.equal(todoLineStartOffset('a\r\nb', 3), 3); // CRLF 行首
  assert.equal(todoLineStartOffset('', 0), 0);
});

// ---------------------------------------------------------------------------
// 6. 排序 / 分组 / 筛选项 / 日期标签 / 标题
// ---------------------------------------------------------------------------

test('v2.74 group: groups sort by path code units, tasks by line; same title at different paths never merge', () => {
  const tasks = [
    task('b/同名.md', 3, 'b3'),
    task('a/同名.md', 9, 'a9'),
    task('a/同名.md', 2, 'a2'),
    task('b/同名.md', 1, 'b1'),
    task('B/x.md', 1, 'B1')
  ];
  const before = JSON.stringify(tasks);
  const groups = todoGroupByNote(tasks);
  assert.deepEqual(
    groups.map((g) => [g.path, g.title, g.tasks.map((t) => t.line)]),
    [
      ['B/x.md', 'x', [1]],
      ['a/同名.md', '同名', [2, 9]],
      ['b/同名.md', '同名', [1, 3]]
    ]
  );
  // 返回新数组 / 新对象；不修改入参。
  assert.notEqual(groups, tasks);
  assert.notEqual(groups[0].tasks, tasks);
  assert.equal(JSON.stringify(tasks), before);
  // 组内任务引用仍是原任务（只重组、不复制字段）。
  assert.equal(groups[1].tasks[0], tasks[2]);
});

test('v2.74 sort: dated first ascending, then path, line, id; undated last; input untouched', () => {
  const tasks = [
    task('b.md', 2, 'no date'),
    task('a.md', 5, 'later', '2026-12-24'),
    task('a.md', 3, 'same day a3', '2026-12-24'),
    task('a.md', 2, 'no date a2'),
    task('b.md', 1, 'earlier', '2026-12-20'),
    task('b.md', 3, 'same day b3', '2026-12-24'),
    task('a.md', 1, 'same day a1', '2026-12-24')
  ];
  const before = JSON.stringify(tasks);
  const sorted = todoSortByDue(tasks);
  assert.deepEqual(
    sorted.map((t) => t.text),
    ['earlier', 'same day a1', 'same day a3', 'later', 'same day b3', 'no date a2', 'no date']
  );
  assert.notEqual(sorted, tasks);
  assert.equal(JSON.stringify(tasks), before);
  // 同样的排序结果不依赖入参初始顺序（对逆向输入再排一次）。
  assert.deepEqual(
    todoSortByDue(tasks.slice().reverse()).map((t) => t.text),
    sorted.map((t) => t.text)
  );
});

test('v2.74 sort: id breaks full ties; invalid dueDate is treated as no due date (D6 "视为没有截止日期")', () => {
  const tiedDated = [
    { ...task('p.md', 1, 'b'), id: 'p.md::1-b', dueDate: '2026-01-02' },
    { ...task('p.md', 1, 'a'), id: 'p.md::1-a', dueDate: '2026-01-02' }
  ];
  assert.deepEqual(
    todoSortByDue(tiedDated).map((t) => t.id),
    ['p.md::1-a', 'p.md::1-b']
  );

  const tiedUndated = [
    { ...task('p.md', 1, 'b'), id: 'p.md::1-b' },
    { ...task('p.md', 1, 'a'), id: 'p.md::1-a' }
  ];
  assert.deepEqual(
    todoSortByDue(tiedUndated).map((t) => t.id),
    ['p.md::1-a', 'p.md::1-b']
  );

  const invalid = [
    task('a.md', 1, 'bad', '2026-02-30'),
    task('a.md', 2, 'good', '2026-12-24'),
    task('a.md', 3, 'none', '')
  ];
  assert.deepEqual(
    todoSortByDue(invalid).map((t) => t.text),
    ['good', 'bad', 'none']
  );
});

test('v2.74 assigneeOptions: all first, names by count desc then code units, none last even when zero', () => {
  const tasks = [
    task('a.md', 1, 't1', '', ['甲']),
    task('a.md', 2, 't2', '', ['甲', '乙']),
    task('a.md', 3, 't3', '', ['乙']),
    task('a.md', 4, 't4', '', []),
    task('a.md', 5, 't5', '', ['丙', '甲']),
    task('a.md', 6, 't6', '', ['丁']),
    task('a.md', 7, 't7', '', []),
    task('a.md', 8, 't8', '', ['甲', '甲']),
    task('a.md', 9, 't9', '', ['b']),
    task('a.md', 10, 't10', '', ['B'])
  ];
  const options = todoAssigneeOptions(tasks);
  assert.deepEqual(options, [
    { value: 'all', label: '全部', count: 10 },
    { value: '甲', label: '@甲', count: 4 },
    { value: '乙', label: '@乙', count: 2 },
    { value: 'B', label: '@B', count: 1 },
    { value: 'b', label: '@b', count: 1 },
    { value: '丁', label: '@丁', count: 1 },
    { value: '丙', label: '@丙', count: 1 },
    { value: 'none', label: '未标负责人', count: 2 }
  ]);
  assert.equal(TODO_FILTER_ALL, 'all');
  assert.equal(TODO_FILTER_NONE, 'none');
  // 不修改入参的 assignees 数组。
  assert.deepEqual(tasks[7].assignees, ['甲', '甲']);
});

test('v2.74 assigneeOptions: empty list still has 全部 + 未标负责人; none count is 0 when every task has an assignee', () => {
  assert.deepEqual(todoAssigneeOptions([]), [
    { value: 'all', label: '全部', count: 0 },
    { value: 'none', label: '未标负责人', count: 0 }
  ]);
  const assigned = [task('a.md', 1, 't1', '', ['甲']), task('a.md', 2, 't2', '', ['乙'])];
  // 并列按字面码元升序：乙(U+4E59) < 甲(U+7532)。
  assert.deepEqual(todoAssigneeOptions(assigned), [
    { value: 'all', label: '全部', count: 2 },
    { value: '乙', label: '@乙', count: 1 },
    { value: '甲', label: '@甲', count: 1 },
    { value: 'none', label: '未标负责人', count: 0 }
  ]);
});

test('v2.74 filter: all / none / by name keep input order and return a new array', () => {
  const tasks = [
    task('a.md', 1, 't1', '', ['甲']),
    task('a.md', 2, 't2', '', ['甲', '乙']),
    task('a.md', 3, 't3', '', []),
    task('a.md', 4, 't4', '', ['丙'])
  ];
  const all = todoFilterTasks(tasks, TODO_FILTER_ALL);
  assert.deepEqual(all.map((t) => t.text), ['t1', 't2', 't3', 't4']);
  assert.notEqual(all, tasks);
  all.pop();
  assert.equal(tasks.length, 4);

  assert.deepEqual(todoFilterTasks(tasks, '甲').map((t) => t.text), ['t1', 't2']);
  assert.deepEqual(todoFilterTasks(tasks, '乙').map((t) => t.text), ['t2']);
  assert.deepEqual(todoFilterTasks(tasks, TODO_FILTER_NONE).map((t) => t.text), ['t3']);
  assert.deepEqual(todoFilterTasks(tasks, '不存在'), []);
});

test('v2.74 normalizeAssignee: keeps all/none/existing names, falls back to all otherwise', () => {
  const tasks = [
    task('a.md', 1, 't1', '', ['甲']),
    task('a.md', 2, 't2', '', ['乙', '丙'])
  ];
  assert.equal(todoNormalizeAssignee(tasks, 'all'), 'all');
  assert.equal(todoNormalizeAssignee(tasks, 'none'), 'none');
  assert.equal(todoNormalizeAssignee(tasks, '甲'), '甲');
  assert.equal(todoNormalizeAssignee(tasks, '丙'), '丙');
  assert.equal(todoNormalizeAssignee(tasks, '不存在'), 'all');
  assert.equal(todoNormalizeAssignee(tasks, ''), 'all');
  assert.equal(todoNormalizeAssignee([], 'all'), 'all');
  assert.equal(todoNormalizeAssignee([], '甲'), 'all');
});

test('v2.74 due state and label: overdue / today / future / none', () => {
  const today = '2026-12-22';
  assert.equal(todoDueState('2026-12-21', today), 'overdue');
  assert.equal(todoDueLabel('2026-12-21', today), '已过期 · 2026-12-21');
  assert.equal(todoDueState('2026-12-22', today), 'today');
  assert.equal(todoDueLabel('2026-12-22', today), '今天 · 2026-12-22');
  assert.equal(todoDueState('2026-12-23', today), 'future');
  assert.equal(todoDueLabel('2026-12-23', today), '截止 · 2026-12-23');
  assert.equal(todoDueState('', today), 'none');
  assert.equal(todoDueLabel('', today), '');
  assert.equal(todoDueState('2026-02-30', today), 'none');
  assert.equal(todoDueLabel('2026-02-30', today), '');
  assert.equal(todoDueState('2026-1-1', today), 'none');
  assert.equal(todoDueLabel('2026-1-1', today), '');
  // 跨年 / 跨月边界也能按字符串比较正确判断。
  assert.equal(todoDueState('2025-12-31', '2026-01-01'), 'overdue');
  assert.equal(todoDueState('2026-01-01', '2025-12-31'), 'future');
});

test('v2.74 localDate: uses local calendar date (constructed locally), zero-padded', () => {
  const local = new Date(2026, 11, 22, 23, 59, 0);
  assert.equal(todoLocalDate(local.getTime()), '2026-12-22');
  const january = new Date(2026, 0, 5, 0, 0, 0);
  assert.equal(todoLocalDate(january.getTime()), '2026-01-05');
  const newYear = new Date(2026, 11, 31, 23, 30, 0);
  assert.equal(todoLocalDate(newYear.getTime()), '2026-12-31');
  const first = new Date(2026, 0, 1, 0, 0, 0);
  assert.equal(todoLocalDate(first.getTime()), '2026-01-01');
});

test('v2.74 prompt helpers: short text / clock label / 1-based line at offset', () => {
  assert.equal(todoShortText('短文本'), '短文本');
  assert.equal(todoShortText('x'.repeat(24)), 'x'.repeat(24));
  assert.equal(todoShortText('x'.repeat(25)), 'x'.repeat(24) + '…');
  assert.equal(todoClockLabel(new Date(2026, 0, 2, 9, 5, 30).getTime()), '09:05');
  assert.equal(todoClockLabel(new Date(2026, 0, 2, 23, 59, 0).getTime()), '23:59');
  assert.equal(todoLineAtOffset('a\nb\nc', 0), 1);
  assert.equal(todoLineAtOffset('a\nb\nc', 1), 1);
  assert.equal(todoLineAtOffset('a\nb\nc', 2), 2);
  assert.equal(todoLineAtOffset('a\nb\nc', 4), 3);
  assert.equal(todoLineAtOffset('a\nb\nc', 99), 3);
  assert.equal(todoLineAtOffset('a\nb\nc', -1), 1);
});

test('v2.74 noteTitle: basename without .md / .markdown (case-insensitive)', () => {
  assert.equal(todoNoteTitle('notes/周报.md'), '周报');
  assert.equal(todoNoteTitle('a/b/My Note.MARKDOWN'), 'My Note');
  assert.equal(todoNoteTitle('plain.md'), 'plain');
  assert.equal(todoNoteTitle('dir/plain'), 'plain');
  assert.equal(todoNoteTitle('a.b.md'), 'a.b');
  assert.equal(todoNoteTitle('notes/README.Md'), 'README');
  assert.equal(todoNoteTitle('folder/filename.markdown'), 'filename');
  assert.equal(todoNoteTitle('x/y.md.md'), 'y.md');
  assert.equal(todoNoteTitle(''), '');
});

// ---------------------------------------------------------------------------
// 7. 契约守卫
// ---------------------------------------------------------------------------

test('v2.74 contract: required exports exist and the module is pure (no imports, no logs, no UI)', () => {
  const expected = {
    TODO_FILTER_ALL: 'string',
    TODO_FILTER_NONE: 'string',
    todoNoteTitle: 'function',
    parseTodoTasksForPath: 'function',
    toggleTodoTaskInText: 'function',
    locateTodoTaskOffset: 'function',
    todoClockLabel: 'function',
    todoLineAtOffset: 'function',
    todoLineStartOffset: 'function',
    todoShortText: 'function',
    todoDueState: 'function',
    todoDueLabel: 'function',
    todoSortByDue: 'function',
    todoGroupByNote: 'function',
    todoAssigneeOptions: 'function',
    todoFilterTasks: 'function',
    todoNormalizeAssignee: 'function',
    todoLocalDate: 'function'
  };
  for (const [name, type] of Object.entries(expected)) {
    assert.equal(typeof todoModule.exports[name], type, `export ${name}`);
  }

  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/TodoTasks.ets', import.meta.url)
  );
  assert.ok(!/^\s*import\b/m.test(source), 'no import statements at all');
  assert.ok(!/from ['"](@kit|@ohos)/.test(source), 'no @kit / @ohos imports');
  assert.ok(!/\b(hilog|console)\s*[.(]/.test(source), 'no hilog / console logging');
  assert.ok(!/@Component|@Entry|@State|@Prop\b/.test(source), 'no ArkUI decorators');
  assert.ok(!/\b(writeFileSync|readFileSync|AtomicFile|fileIo)\b/.test(source), 'no file I/O');
  // 真源守卫：该模块必须继续被需求文档提到（防止文件被误挪走后静默失效）。
  assert.ok(source.includes('parseTodoTasksForPath'));
});

test('v2.74 contract: exported interfaces keep the exact field names other modules rely on', () => {
  // 解析结果字段齐全且类型正确。
  const tasks = parseTodoTasksForPath('- [ ] 任务 @甲 📅 2026-12-24\n', 'notes/a.md');
  assert.equal(tasks.length, 1);
  const t = tasks[0];
  assert.deepEqual(Object.keys(t).sort(), [
    'assignees',
    'dueDate',
    'id',
    'line',
    'markerOffset',
    'path',
    'text',
    'title'
  ]);
  assert.equal(typeof t.id, 'string');
  assert.equal(typeof t.path, 'string');
  assert.equal(typeof t.title, 'string');
  assert.equal(typeof t.line, 'number');
  assert.equal(typeof t.text, 'string');
  assert.equal(typeof t.dueDate, 'string');
  assert.ok(Array.isArray(t.assignees));
  assert.equal(typeof t.markerOffset, 'number');
  assert.deepEqual(
    { id: t.id, path: t.path, title: t.title, line: t.line, text: t.text },
    {
      id: 'notes/a.md::1',
      path: 'notes/a.md',
      title: 'a',
      line: 1,
      text: '任务 @甲 📅 2026-12-24'
    }
  );
  assert.deepEqual(t.assignees, ['甲']);
  assert.equal(t.dueDate, '2026-12-24');

  const group = todoGroupByNote(tasks)[0];
  assert.deepEqual(Object.keys(group).sort(), ['path', 'tasks', 'title']);
  const option = todoAssigneeOptions(tasks)[0];
  assert.deepEqual(Object.keys(option).sort(), ['count', 'label', 'value']);
  const toggleResult = toggleTodoTaskInText('- [ ] 任务\n', tasks[0]);
  assert.deepEqual(Object.keys(toggleResult).sort(), ['applied', 'reason', 'text']);
});
