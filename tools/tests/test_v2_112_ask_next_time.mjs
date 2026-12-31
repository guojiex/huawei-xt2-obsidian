import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const todoPure = html.match(/\/\* TODO_PURE_BEGIN \*\/([\s\S]*?)\/\* TODO_PURE_END \*\//);
const askPure = html.match(/\/\* ASK_PURE_BEGIN \*\/([\s\S]*?)\/\* ASK_PURE_END \*\//);
assert.ok(todoPure && askPure, '原型必须保留待办与下次问的纯逻辑段');
const todo = new Function(todoPure[1] + '\nreturn {todoBuildView,todoAskView,todoHasTag,todoPlainAsk,todoMustIds,todoCollectTasks};')();
const ask = new Function(askPure[1] + '\nreturn {askMarkdown,askInsert};')();

test('112.1 问题是一行带 #待问 的普通任务，原话逐行缩进引用', () => {
  assert.equal(ask.askMarkdown('  最迟哪天\n必须到场？ ', '展柜 6 月 28 日到货\n北区运费另计'), '- [ ] 最迟哪天 必须到场？ #待问\n  > 展柜 6 月 28 日到货\n  > 北区运费另计');
  assert.equal(ask.askMarkdown('只有问题', ''), '- [ ] 只有问题 #待问');
  assert.equal(ask.askMarkdown('   ', '原话'), '');
});

test('112.1 只在所选段落之后插入，前后留空行，其余原文不动；位置无效时追加到文末', () => {
  const src = '第一段。\n\n第二段。\n';
  const md = '- [ ] 问 #待问';
  assert.equal(ask.askInsert(src, 4, md).text, '第一段。\n\n- [ ] 问 #待问\n\n第二段。\n');
  assert.equal(ask.askInsert(src, -1, md).text, '第一段。\n\n第二段。\n\n- [ ] 问 #待问\n');
  assert.equal(ask.askInsert('', -1, md).text, '- [ ] 问 #待问\n');
  assert.equal(ask.askInsert(src, 4, '').text, src);
});

test('112.1 选区菜单有「下次问」；固定参考栏时写到左栏文末并带来源，不改参考原文', () => {
  assert.match(html, /items\.push\(\['ask','下次问',1\],\['read','朗读',1\],\['search','全库搜索',1\]\)/);
  assert.match(html, /const readonly=pane==='right'&&refPinned&&current&&current!==reference,targetId=readonly\?current:sourceId;/);
  assert.match(html, /if\(c\.readonly\)md\+='\\n  来源：\[\['/);
  assert.match(html, /参考栏只读，写到《/);
  assert.match(html, /<button class="primary" id="askSave" type="button" disabled>记下<\/button>/);
});

test('112.2 标签识别要求 # 前是行首或空白、后是空白或行尾', () => {
  assert.equal(todo.todoHasTag('选哪本？ #待问', '待问'), true);
  assert.equal(todo.todoHasTag('#待问 选哪本？', '待问'), true);
  assert.equal(todo.todoHasTag('选哪本？#待问', '待问'), false);
  assert.equal(todo.todoHasTag('选哪本？ #待问题', '待问'), false);
  assert.equal(todo.todoPlainAsk('选哪本？ @周亦 #待问 #必问'), '选哪本？ @周亦');
});

test('112.2 「下次要问」只列 #待问 的未完成任务并带原话；全部待办数量不变', () => {
  const base = todo.todoBuildView('reading', 'normal', new Set(), 'note', 'all');
  assert.equal(base.allTasks.length, 7);
  const view = todo.todoAskView(base, 'note', new Set(), false);
  assert.deepEqual(view.filtered.map((t) => [todo.todoPlainAsk(t.text), t.quote, t.must]), [
    ['下一次共读选哪本短篇集？ @周亦', '上次说想读短一点的，最好一晚上能读完', true],
    ['明年的新书放哪一层？', '', false]
  ]);
  assert.equal(view.askTotal, 2);
  assert.equal(view.groups.length, 2);
  // 按人筛选沿用既有控件
  const zhou = todo.todoAskView(todo.todoBuildView('reading', 'normal', new Set(), 'note', '周亦'), 'note', new Set(), false);
  assert.equal(zhou.filtered.length, 1);
});

test('112.3 必问开关不改任务状态；只看必问隐藏的问题仍算未答', () => {
  const base = todo.todoBuildView('reading', 'normal', new Set(), 'note', 'all');
  const mustOnly = todo.todoAskView(base, 'note', new Set(), true);
  assert.equal(mustOnly.filtered.length, 1);
  assert.equal(mustOnly.askTotal, 2);
  assert.equal(mustOnly.allTasks.length, 7);
  const second = base.allTasks.find((t) => t.ask && !t.must).id;
  const toggled = todo.todoAskView(base, 'note', new Set([second]), true);
  assert.equal(toggled.filtered.length, 2);
  const first = base.allTasks.find((t) => t.must).id;
  assert.equal(todo.todoAskView(base, 'note', new Set([first]), true).filtered.length, 0);
  assert.match(html, /' · 其余 '\+\(view\.askTotal-view\.mustTotal\)\+' 问仍未答'/);
});

test('112.2 待办页提供范围切换，空态说明怎么留问题', () => {
  assert.match(html, /<button aria-pressed="true" id="todoKindAll" type="button">全部待办<\/button>/);
  assert.match(html, /<button aria-pressed="false" id="todoKindAsk" type="button">下次要问<\/button>/);
  assert.match(html, /<div class="todo-sort hidden" id="todoMustWrap"><button aria-pressed="false" id="todoMustOnly" type="button">只看必问<\/button><\/div>/);
  assert.match(html, /\$\('todoTitle'\)\.textContent=asking\?'下次要问':'待办'/);
  assert.match(html, /在任务行末尾写上 #待问，或在笔记里选中一句话点「下次问」/);
  assert.match(html, /if\(params\.get\('todoKind'\)==='ask'\)todoKind='ask';/);
});
