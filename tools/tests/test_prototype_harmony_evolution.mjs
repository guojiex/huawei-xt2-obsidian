/*
 * v2.66 鸿蒙原生能力进化（设计稿）契约测试。
 *
 * 逻辑封装在原型末尾的 IIFE 内、依赖真实 DOM，沿用原型测试的源级守卫风格：
 * 锁定 v2.66 需求文档 66.1–66.6 的关键结构与接线，防止设计稿回退。
 * 行为层（无头 Chrome 走查：快捷键、选区菜单、摘录、朗读、卡片、单屏）记录在需求文档 §6。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const block = html.slice(html.indexOf('/* v2.66 鸿蒙原生能力进化（设计稿）：66.1'));
const css = html.match(/<style id="harmonyEvolutionStyle">([\s\S]*?)<\/style>/)[1];

test('66.1 appearance offers follow-system / light / dark and follows the OS while choice is system', () => {
  assert.match(html, /<select id="appearance" class="hs-select"><option value="system">跟随系统<\/option><option value="light">浅色<\/option><option value="dark">深色<\/option><\/select>/);
  assert.match(html, /id="appearanceHint"/);
  assert.match(block, /matchMedia\('\(prefers-color-scheme: dark\)'\)/);
  assert.match(block, /window\.appearanceChoice=themeParam==='light'\|\|themeParam==='dark'\?themeParam:'system'/);
  assert.match(block, /if\(window\.appearanceChoice==='system'\)applyAppearance\(\)/);
  // 设置页打开时回显用户选择，而不是只回显当前生效的深浅色。
  assert.match(html, /\$\('appearance'\)\.value=window\.appearanceChoice\|\|document\.body\.dataset\.theme\|\|'light';/);
});

test('66.2 keyboard sheet opens with Ctrl+/ and from settings, grouped rows with keycaps', () => {
  assert.match(html, /<input id="kbdDemo" type="checkbox" role="switch" aria-controls="kbdSheet">快捷键面板/);
  assert.match(html, /id="openKbdSheet"[\s\S]*?键盘快捷键/);
  for (const group of ['文件与导航', '编辑', '阅读与朗读', '通用']) assert.ok(block.includes(`['${group}',[`), group);
  assert.match(block, /if\(k==='\/'\|\|e\.code==='Slash'\)\{e\.preventDefault\(\);setKbdSheet\(sheet\.classList\.contains\('hidden'\)\)/);
  assert.match(block, /sheet\.setAttribute\('aria-modal','true'\)/);
  assert.match(block, /<span class="kbd-try">可试<\/span>/);
  assert.match(css, /\.window\.phone \.kbd-panel\{[^}]*border-radius:var\(--r\) var\(--r\) 0 0/);
});

test('66.3 selection menu: system items first, app items after a separator; excerpt reuses existing flow', () => {
  assert.match(block, /items=\[\['copy','复制'\],\['selectAll','全选'\]\]/);
  assert.match(block, /if\(ctx\.pane==='right'&&current&&reference&&current!==reference\)items\.push\(\['excerpt','摘到《'\+shortTargetName\(paneTargetName\(current,reference\)\)\+'》',1\]\)/);
  assert.match(block, /\['bold','加粗',1\],\['italic','斜体',1\],\['link','链接',1\],\['wiki','双链',1\]/);
  assert.match(block, /'<i class="sep" aria-hidden="true"><\/i>'/);
  assert.match(block, /if\(act==='excerpt'\)\{selection=ctx\.text;hideSel\(\);getSelection\(\)\.removeAllRanges\(\);excerpt\(\);return;\}/);
  // 简单模式可编辑正文归块浮条 / Aa 面板，不出选区菜单（互斥）。
  assert.match(block, /host\.closest\('\[contenteditable="true"\]'\)\)return null/);
  assert.match(css, /#excerptFoot\{display:none!important\}/);
  assert.match(block, /selMenu\.addEventListener\('mousedown',e=>e\.preventDefault\(\)\)/);
});

test('66.4 pinned reference is read-only and redirects opens to the left pane', () => {
  assert.match(html, /<button id="rightPin" aria-pressed="false">固定为参考栏<\/button>/);
  assert.match(block, /rightTitleRow\.insertBefore\(chip,rightTitleRow\.firstChild\)/);
  assert.match(block, /chip\.setAttribute\('aria-label','参考栏，只读。点按取消固定'\);chip\.innerHTML=PIN_SVG;/);
  assert.match(css, /\.window\.ref-pinned #referencePane \.edit-switch\{display:none\}/);
  assert.match(block, /const redirectToLeft=\(\)=>\{if\(refPinned&&activePane==='right'\)activatePane\('left'\);\}/);
  assert.match(block, /\$\('notes'\)\.addEventListener\('click',redirectToLeft,true\)/);
  assert.match(block, /if\(refPinned&&rightEditing\)\$\('rightPreviewTab'\)\.click\(\)/);
});

test('66.5 read-aloud bar: entries, paragraph highlight, controls, stop on edit / note switch', () => {
  assert.match(html, /<button id="leftRead">朗读<\/button>/);
  assert.match(html, /<button id="rightRead">朗读<\/button>/);
  assert.match(html, /id="mobileRead"[\s\S]*?<span class="menu-label">朗读<\/span>/);
  for (const act of ['toggle', 'prev', 'next', 'rate', 'stop']) assert.ok(block.includes(`data-tts="${act}"`), act);
  assert.match(block, /const RATES=\[1,1\.25,1\.5,\.75\]/);
  assert.match(block, /item\.el\.classList\.add\('tts-current'\)/);
  assert.match(block, /stopReading\(false,'笔记已编辑，朗读已停止'\)/);
  assert.match(block, /stopReading\(false,'已切换笔记，朗读已停止'\)/);
  // 让出 v1.12 正文缩放控件。
  assert.match(block, /bottom=Math\.min\(bottom,zr\.top-gap\/2\)/);
  assert.match(css, /\.tts-bar\.compact \[data-tts="prev"\]\{display:none\}/);
});

test('66.6 desktop widgets: three sizes, locked vault hides titles, rows open notes', () => {
  assert.match(html, /<input id="widgetDemo" type="checkbox" role="switch" aria-controls="widgetStage">桌面卡片/);
  for (const size of ['w-2x2', 'w-2x4', 'w-4x4']) assert.ok(block.includes(`class="widget ${size}"`), size);
  assert.match(block, /\(widgetLocked\?widgetLock:widgetList\(3\)\)/);
  assert.match(block, /知识库已加锁<br>解锁后显示/);
  assert.match(block, /activatePane\('left'\);openInPane\(id,'left'\)/);
  assert.match(css, /\.w-2x2\{grid-column:span 2;grid-row:span 2\}\.w-2x4\{grid-column:span 4;grid-row:span 2\}\.w-4x4\{grid-column:span 4;grid-row:span 4\}/);
});

test('v2.66 styles use tokens only (no raw hex colors) and screenshot params read the original navigation URL', () => {
  assert.doesNotMatch(css, /#[0-9a-fA-F]{3,8}\b(?![\w-]*\{)/);
  assert.match(css, /:root\{--sel-h:var\(--s10\);[^}]*--widget-cell:72px;/);
  assert.match(block, /performance\.getEntriesByType\('navigation'\)\[0\]/);
  assert.match(block, /if\(params\.get\('kbd'\)==='1'\)setKbdSheet\(true\)/);
  assert.match(block, /if\(params\.get\('widgets'\)==='1'\)setWidgetStage\(true\)/);
});
