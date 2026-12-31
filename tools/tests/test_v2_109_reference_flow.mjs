import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

function todoApi() {
  const match = html.match(/\/\* TODO_PURE_BEGIN \*\/([\s\S]*?)\/\* TODO_PURE_END \*\//);
  assert.ok(match, '原型必须保留全库待办纯逻辑段');
  return new Function(match[1] + '\nreturn {todoReadMarkers};')();
}

test('109.1 右栏激活时顶栏「更多」可固定 / 取消固定参考栏，与栏内入口同一状态', () => {
  assert.match(html, /<button aria-pressed="false" class="hidden" id="mobilePin" type="button">/);
  assert.match(html, /\$\('mobilePin'\)\.classList\.toggle\('hidden',phone\|\|activePane!=='right'\|\|!reference\)/);
  assert.match(html, /textContent=pinOn\?'取消固定参考栏':'固定为参考栏'/);
  assert.match(html, /\$\('mobilePin'\)\.onclick=\(\)=>\$\('rightPin'\)\.onclick\(\)/);
});

test('109.2 固定参考在简单模式下正文、表格、任务框与块入口都不可写', () => {
  assert.match(html, /const pinnedRef=pane==='right'&&!!\(window\.refPinned&&window\.refPinned\(\)\)/);
  assert.match(html, /const allowed=id\.length>0&&activePane===pane&&!protectedBlock&&!pinnedRef/);
  assert.match(html, /const taskEnabled=experience==='simple'&&!!id&&!pinnedRef/);
  assert.match(html, /pinnedRef\?'参考栏只读表格':allowed\?/);
  assert.match(html, /function openBlockUi\(block,cell\)\{\n if\(experience!=='simple'\|\|pinnedRefHas\(block\)\)return;/);
  assert.match(html, /if\(pinnedRefHas\(el\)\)\{toast\('参考栏只读，取消固定后可编辑',false\);return;\}/);
  assert.match(html, /\$\('reference'\)\.addEventListener\('beforeinput',e=>\{if\(refPinned\)e\.preventDefault\(\);\},true\)/);
  // 固定 / 取消固定后立即重算右栏可写性，不等下一次渲染。
  assert.match(html, /if\(experience==='simple'\)\{closeBlockUi\(\);prepareSimpleBlocks\('right'\);\}updatePaneChrome\(\);/);
});

test('109.3 摘录写明写入哪一篇与位置，同名笔记用目录区分', () => {
  assert.match(html, /function paneTargetName\(id,otherId\)\{[^}]*o\.title===n\.title\?\(n\.folder\|\|'库根目录'\)\+'\/'\+n\.title:n\.title;\}/);
  assert.match(html, /'已摘到《'\+shortTargetName\(paneTargetName\(current,reference\)\)\+'》'\+\(position\?'光标处':'文末'\)/);
  assert.doesNotMatch(html, /摘录到左栏',1/);
});

test('109.4 单屏简单模式不再隐藏「切换到笔记」，目标同名时补目录', () => {
  assert.doesNotMatch(html, /\.window\.simple-mode #switchPane/);
  assert.match(html, /\$\('switchPane'\)\.title='切换到笔记：'\+paneTargetName\(otherNote,activeNoteId\(\)\)/);
});

test('109.5 待办标记解析对齐 v2.74 D6：邮箱不算负责人，取第一个合法日期', () => {
  const { todoReadMarkers } = todoApi();
  assert.deepEqual(
    todoReadMarkers('抄送 a@b.com @李经理 📅 2026-02-30 📅 2026-05-19'),
    { due: '2026-05-19', assignees: ['李经理'] }
  );
  assert.deepEqual(todoReadMarkers('@我 整理照片 📅 2026-12-28'), { due: '2026-12-28', assignees: ['我'] });
  assert.deepEqual(todoReadMarkers('没有标记 📅2026-12-28'), { due: '', assignees: [] });
});
