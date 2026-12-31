import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

test('验收清单：?review=<id> 在地址栏被改写前读取，七个场景各有直达链接与深色链接', () => {
  assert.match(html, /reviewParam=params\.get\('review'\)\|\|'';/);
  for (const id of ['pin', 'pinned', 'switch', 'pick', 'search', 'ask', 'askdialog']) assert.match(html, new RegExp("\\{id:'" + id + "',ver:'v2\\.1"));
  assert.match(html, /const link=\(item,theme\)=>'\?ui=2&vault=reading&review='\+item\.id\+\(theme\?'&theme='\+theme:''\);/);
  assert.match(html, /<section aria-labelledby="reviewTitle" class="review-panel" id="reviewPanel">/);
  assert.match(html, /el\.classList\.add\('review-mark'\)/);
});

test('待办页的布局变量挂在页面节点上，三屏下概览与清单才是左右两栏', () => {
  assert.match(html, /#todoPage\{--todo-rail:calc\(var\(--stats-content-width\) \* \.25\);/);
  assert.doesNotMatch(html, /#todoDesignStyle\{--todo-rail/);
  assert.match(html, /<div class="todo-kind"><div aria-label="范围" class="todo-sort" role="group">/);
});
