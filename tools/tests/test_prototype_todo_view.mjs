import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const scriptStart = html.indexOf('/* v2.74 全库待办设计稿：原型只读样例');
const scriptEnd = html.indexOf('</script>', scriptStart);
assert.ok(scriptStart > 0 && scriptEnd > scriptStart, '原型必须包含 v2.74 全库待办脚本');
const todoScript = html.slice(scriptStart, scriptEnd);

function pureApi() {
  const match = todoScript.match(/\/\* TODO_PURE_BEGIN \*\/([\s\S]*?)\/\* TODO_PURE_END \*\//);
  assert.ok(match, '全库待办脚本必须保留可单独验证的纯逻辑段');
  const names = [
    'TODO_TODAY', 'TODO_SCENARIOS', 'TODO_DATA',
    'todoValidDate', 'todoReadMarkers', 'todoCollectTasks', 'todoDueState', 'todoDueLabel',
    'todoSortByDue', 'todoGroupByNote', 'todoFilterOptions', 'todoFilterTasks',
    'todoTodayLabel', 'todoScenarioNotes', 'todoBuildView'
  ];
  return new Function(match[1] + '\nreturn {' + names.join(',') + '};')();
}

test('入口在侧栏，待办是独立的当前库页面而不是替换笔记标签', () => {
  assert.match(html, /<button[^>]*aria-controls="todoPage"[^>]*class="sidebar-todo-entry" id="todoEntry"/);
  assert.match(html, /id="todoEntryCount">…<\/span>/);
  assert.match(html, /<section aria-labelledby="todoTitle" class="todo-page hidden" id="todoPage">/);
  assert.match(html, /<h2 id="todoTitle">待办<\/h2>/);
  assert.match(html, /aria-label="返回笔记"[^>]*id="todoBack"/);
  assert.match(html, /\.window\.todo-open>\.sidebar,\.window\.todo-open>\.workspace/);
  assert.match(todoScript, /if\(entry\)entry\.setAttribute\('aria-expanded',todoOpen\?'true':'false'\)/);
});

test('当前库按原笔记分组，未完成任务保留 Markdown 原文中的日期和负责人标记', () => {
  const api = pureApi();
  const view = api.todoBuildView('reading', 'normal', new Set(), 'note', 'all');
  assert.equal(view.allTasks.length, 7);
  assert.equal(view.noteCount, 2);
  assert.deepEqual(view.groups.map((group) => [group.title, group.path, group.tasks.length]), [
    ['读书会', '40_阅读/读书会.md', 3],
    ['在读清单', '40_阅读/在读清单.md', 4]
  ]);
  const first = view.allTasks[0];
  assert.equal(first.id, 'reading-club::6');
  assert.equal(first.text, '整理《雪国》的三处意象笔记 📅 2026-12-20 @林夏');
  assert.equal(first.due, '2026-12-20');
  assert.deepEqual(first.assignees, ['林夏']);
  assert.equal(view.allTasks[3].text, '把《献给阿尔吉侬的花束》读到一半 📅 2026-12-22 @林夏');
  assert.equal(view.groups[0].tasks[2].id, 'reading-club::9');
  assert.equal(view.groups[1].tasks[2].id, 'reading-list::8');

  const done = api.todoBuildView('reading', 'normal', new Set(['reading-club::6']), 'note', 'all');
  assert.equal(done.allTasks.length, 6);
  assert.equal(done.allTasks.some((task) => task.id === 'reading-club::6'), false);
  assert.equal(done.groups[0].tasks[0].id, 'reading-club::7');
});

test('同名笔记不合并，ID 含路径对应笔记和原始行号', () => {
  const api = pureApi();
  const local = api.todoBuildView('local', 'normal', [], 'note', 'all');
  assert.equal(local.allTasks.length, 10);
  assert.equal(local.noteCount, 3);
  assert.equal(local.groups.length, 3);
  assert.deepEqual(local.groups.map((group) => group.title), ['周计划', '周计划', '买菜清单']);
  assert.notEqual(local.groups[0].path, local.groups[1].path);
  assert.equal(new Set(local.allTasks.map((task) => task.id)).size, local.allTasks.length);
  assert.match(local.groups[1].tasks[0].text, /给明年的自己写一封信/);
});

test('解析只认未完成任务；无日期和非法日期不会变成逾期', () => {
  const api = pureApi();
  const notes = [{
    id: 'fixture', title: '夹具', path: '夹具.md',
    lines: [
      '- [x] 已完成', '- [X] 大写也已完成', '- [ ] 普通任务',
      '  1. [ ] 有序任务 📅 2026-12-23 @林夏 @周亦 @林夏',
      '- [] 没有空格的括号不算', '- [ ]', '- [ ] 非法日期 📅 2026-02-30',
      '* [ ] 已过期待办 📅 2026-12-21'
    ]
  }];
  const tasks = api.todoCollectTasks(notes, new Set());
  assert.deepEqual(tasks.map((task) => [task.id, task.due, task.assignees]), [
    ['fixture::3', '', []],
    ['fixture::4', '2026-12-23', ['林夏', '周亦']],
    ['fixture::7', '', []],
    ['fixture::8', '2026-12-21', []]
  ]);
  assert.equal(api.todoValidDate('2026-12-22'), true);
  assert.equal(api.todoValidDate('2026-02-30'), false);
  assert.equal(api.todoValidDate('2026-2-1'), false);
  assert.equal(api.todoDueState('2026-12-21', api.TODO_TODAY), 'overdue');
  assert.equal(api.todoDueState('2026-12-22', api.TODO_TODAY), 'today');
  assert.equal(api.todoDueState('2026-12-23', api.TODO_TODAY), 'future');
  assert.equal(api.todoDueState('', api.TODO_TODAY), 'none');
  assert.equal(api.todoDueLabel('2026-12-21', api.TODO_TODAY), '已过期 · 2026-12-21');
  assert.equal(api.todoDueLabel('2026-12-22', api.TODO_TODAY), '今天 · 2026-12-22');
  assert.equal(api.todoDueLabel('2026-12-23', api.TODO_TODAY), '截止 · 2026-12-23');
  assert.equal(api.todoReadMarkers('任务 📅 2026-12-23 @林夏 @周亦 @林夏').assignees.length, 2);
});

test('截止日期排序：有日期在前，同日期按笔记路径和行号，无日期最后', () => {
  const api = pureApi();
  const due = api.todoBuildView('reading', 'normal', [], 'due', 'all');
  assert.deepEqual(due.dueTasks.map((task) => task.id), [
    'reading-list::8', 'reading-club::6', 'reading-list::6', 'reading-list::7',
    'reading-club::7', 'reading-list::9', 'reading-club::9'
  ]);
  assert.deepEqual(due.dueTasks.map((task) => task.due), [
    '2026-12-19', '2026-12-20', '2026-12-22', '2026-12-22', '2026-12-23', '', ''
  ]);
  assert.equal(due.groups.length, 0);
  assert.equal(due.dueTasks.every((task) => task.title && task.path && task.line > 0), true);
});

test('负责人筛选项含全部与未标负责人，筛选不改变总未完成数', () => {
  const api = pureApi();
  const view = api.todoBuildView('reading', 'normal', [], 'note', 'all');
  assert.deepEqual(view.options, [
    { value: 'all', label: '全部', count: 7 },
    { value: '周亦', label: '@周亦', count: 3 },
    { value: '林夏', label: '@林夏', count: 2 },
    { value: '我', label: '@我', count: 1 },
    { value: 'none', label: '未标负责人', count: 1 }
  ]);
  const linxia = api.todoBuildView('reading', 'normal', [], 'note', '林夏');
  assert.equal(linxia.allTasks.length, 7);
  assert.equal(linxia.filtered.length, 2);
  assert.equal(linxia.filtered.every((task) => task.assignees.includes('林夏')), true);
  const none = api.todoBuildView('reading', 'normal', [], 'note', 'none');
  assert.deepEqual(none.filtered.map((task) => task.id), ['reading-list::9']);
  const missing = api.todoBuildView('reading', 'normal', [], 'note', '不存在的人');
  assert.equal(missing.assignee, 'all');
  assert.equal(missing.filtered.length, 7);
});

test('空库、没有待办、部分读取、冲突与刷新中保留旧列表各有独立演示状态', () => {
  const api = pureApi();
  assert.deepEqual(api.TODO_SCENARIOS, [
    'normal', 'loading', 'refresh', 'partial', 'error', 'empty', 'noTasks', 'conflict'
  ]);
  for (const value of api.TODO_SCENARIOS) {
    assert.match(html, new RegExp('<option value="' + value + '">'));
  }
  const partial = api.todoBuildView('reading', 'partial', [], 'note', 'all');
  assert.equal(partial.hasNotes, true);
  assert.equal(partial.hiddenCount, 1);
  assert.equal(partial.notes.length, 1);
  assert.equal(partial.allTasks.length, 3);
  const empty = api.todoBuildView('reading', 'empty', [], 'note', 'all');
  assert.equal(empty.hasNotes, false);
  assert.equal(empty.allTasks.length, 0);
  const noTasks = api.todoBuildView('reading', 'noTasks', [], 'note', 'all');
  assert.equal(noTasks.hasNotes, true);
  assert.equal(noTasks.allTasks.length, 0);

  assert.match(todoScript, /还有 '\+view\.hiddenCount\+' 篇笔记没有读到/);
  assert.match(todoScript, /已先列出其余笔记里的 '\+view\.allTasks\.length\+' 项待办；这不代表全部/);
  assert.match(todoScript, /这一条没有改成已完成/);
  assert.match(todoScript, /保存时发现原笔记刚刚有了新改动。为避免覆盖，你的勾选没有写入。/);
  assert.match(todoScript, /正在刷新，先为你保留刚才的清单/);
  assert.match(todoScript, /这个库还没有笔记/);
  assert.match(todoScript, /暂时没有未完成的事/);
  assert.match(todoScript, /待办暂时没有读出来/);
  assert.match(todoScript, /todoSkeletonHtml\(\)/);
  assert.match(todoScript, /host\.setAttribute\('aria-busy',loading\?'true':'false'\)/);
});

test('原型只改内存演示态，不写笔记或浏览器存储，也不新增原生权限', () => {
  assert.match(html, /样例数据 · 不写入任何笔记/);
  const code = todoScript.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  assert.doesNotMatch(code, /\blocalStorage\b|\bsessionStorage\b|\bfetch\s*\(|\bXMLHttpRequest\b/);
  assert.doesNotMatch(code, /\bwriteFile\b|\.writeText\b|AtomicFile|fileIo\./);
  assert.match(code, /todoCompleted\.add\(id\)/);
  assert.match(code, /只改了这一行/);
});

test('写回态、筛选与刷新都保留键盘焦点；刷新期间拦截重复触发而非吞焦点', () => {
  assert.match(todoScript, /function todoFocusTaskAt\(index\)/);
  assert.match(todoScript, /function todoFocusFilter\(value\)/);
  assert.match(todoScript, /if\(focusIndex>=0\)todoFocusTaskAt\(focusIndex\)/);
  assert.match(todoScript, /const stillOnTask=activeNow&&activeNow\.getAttribute&&activeNow\.getAttribute\('data-todo-check'\)===id/);
  assert.match(todoScript, /if\(stillOnTask\)todoFocusTaskAt\(focusIndex>=0\?focusIndex:0\)/);
  assert.match(todoScript, /if\(keepFocus\)todoFocusFilter\(value\)/);
  assert.match(todoScript, /refresh\.disabled=loading/);
  assert.match(todoScript, /refresh\.setAttribute\('aria-disabled',loading\|\|todoRefreshing\?'true':'false'\)/);
  assert.match(todoScript, /function todoStartRefresh\(\)\{\s*if\(todoRefreshing\|\|todoScenario==='loading'\)return;/);
  assert.match(todoScript, /if\(todoRefreshing\)return;\s*todoRefreshing=true;/);
});

test('任务、排序、筛选与来源弹层具备可操作的无障碍语义', () => {
  assert.match(todoScript, /role="checkbox" aria-checked="false" aria-label="完成待办：/);
  assert.match(todoScript, /aria-disabled="'\+\(writing\?'true':'false'\)\+'"/);
  assert.match(todoScript, /aria-label="查看原文：'\+esc\(task\.title\)\+'，第 '\+task\.line\+' 行"/);
  assert.match(todoScript, /data-todo-filter="'\+esc\(option\.value\)\+'" aria-pressed="'\+\(option\.value===active\?'true':'false'\)\+'"/);
  assert.match(html, /aria-pressed="true"[^>]*id="todoSortNote"/);
  assert.match(html, /aria-pressed="false"[^>]*id="todoSortDue"/);
  assert.match(html, /<dialog aria-labelledby="todoSourceTitle"/);
  assert.match(todoScript, /aria-current="true"/);
  assert.match(todoScript, /todoSourceReturnFocus=document\.activeElement/);
  assert.match(todoScript, /todoCloseSource\(true\)/);
  assert.match(todoScript, /todoDialog\.addEventListener\('cancel'/);
  assert.match(todoScript, /if\(!todoOpen\|\|event\.key!=='Escape'\)return/);
  assert.match(todoScript, /todoReturnFocus=document\.activeElement/);
  assert.match(todoScript, /closeTodo\(true,true\)/);
  assert.match(html, /aria-live="polite" class="todo-banners"/);
  assert.match(html, /aria-live="polite" class="todo-notice hidden"/);
});

test('待办样式只用设计 token，并为双栏、手机与减少动态效果提供断点', () => {
  const match = html.match(/<style id="todoDesignStyle">([\s\S]*?)<\/style>/);
  assert.ok(match, '原型必须包含 v2.74 待办样式段');
  const css = match[1];
  assert.ok(css.length > 10000);
  assert.doesNotMatch(css, /#[0-9a-f]{3,8}\b/i, '待办样式不能散写十六进制颜色');
  assert.doesNotMatch(css, /\b(?:rgba?|hsla?)\(/i, '待办样式不能散写 rgb/hsl 颜色');
  assert.doesNotMatch(
    css,
    /(?:font-size|border-radius|(?:margin|padding|gap)(?:-[a-z]+)?)\s*:[^;{}]*\b\d+(?:\.\d+)?(?:px|rem|em|vh|vw)\b/,
    '字号、圆角、间距不能散写数值'
  );
  assert.match(css, /\.window\.double \.todo-shell\{grid-template-columns:minmax\(0,1fr\)/);
  assert.match(css, /\.window\.phone \.todo-shell\{/);
  assert.match(css, /@media \(prefers-reduced-motion:reduce\)\{/);
});
