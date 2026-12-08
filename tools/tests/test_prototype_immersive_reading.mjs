/*
 * v2.33 沉浸阅读 + 场景级沉浸（设计稿）契约测试。
 *
 * 沉浸逻辑封装在原型末尾的 IIFE 内、依赖大量 DOM 宿主，沿用本仓库原型测试的
 * 源级守卫风格：锁定 v2.33 需求文档 33.1–33.8 的关键结构与接线，防止设计稿回退。
 * 行为层（进入 / 退出 / 进度 / 缩放）已由无头 Chrome 走查记录在需求文档 §6。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

// 33.3 三个入口：顶栏 / 左栏 / 右栏「⋯」各一个，单屏更多菜单一个，均接到 enterImmersive。
test('immersive reading exposes left, right and single-screen entries wired to enterImmersive', () => {
  assert.match(html, /id="leftImmersive"/);
  assert.match(html, /id="rightImmersive"/);
  assert.match(html, /id="mobileImmersive"[^>]*>[\s\S]*?沉浸阅读/);
  assert.match(html, /for\(const \[id,pane\] of \[\['leftImmersive','left'\],\['rightImmersive','right'\]\]\)\$\(id\)\.onclick=\(\)=>enterImmersive\(pane\)/);
  assert.match(html, /\$\('mobileImmersive'\)\.onclick=\(\)=>\{\$\('mobileMore'\)\.open=false;enterImmersive\(activePane\);\}/);
});

// 33.3 退出：浮动工具退出钮与 Esc，退出恢复布局并把焦点还给栏标题（非编辑分支）。
test('immersive exit restores the layout and returns focus to the pane title', () => {
  assert.match(html, /\$\('icExit'\)\.onclick=\(\)=>exitImmersive\(false\)/);
  assert.match(html, /if\(e\.key==='Escape'\)\{[\s\S]*?exitImmersive\(false\)/);
  assert.match(html, /window\.exitImmersive=function\(edit\)\{[\s\S]*?applySplits\(\);syncUrl\('replace'\)/);
  assert.match(html, /const t=\$\(pane==='right'\?'referenceTitle':'leftTitle'\);if\(t\)t\.focus\(\{preventScroll:true\}\)/);
});

// 33.4 沉浸态隐藏应用顶栏 / 侧栏 / 另一栏 / 调节条 / 栏头 / 格式栏 / 缩放 / 反链等，只留正文。
test('immersive CSS hides app chrome and keeps only the focused pane body', () => {
  assert.match(html, /\.window\.immersive>\.sidebar,[\s\S]*?\.backlinks-panel[\s\S]*?\{[^}]*display:none/);
  assert.match(html, /\.window\.immersive\[data-immersive=left\] \.reference\{/);
  assert.match(html, /\.window\.immersive\[data-immersive=right\] #leftPane\{/);
});

// 33.5 浮动工具：轻点切换、3.5 秒自动隐藏；顶部退出 / 标题 / 编辑，底部 A± / 进度 / 深浅色。
test('floating tools auto-hide after 3.5s and expose exit, meta, edit, zoom, progress and theme', () => {
  for (const id of ['immersiveChrome', 'icExit', 'icEdit', 'icTitle', 'icMeta', 'icSmaller', 'icLarger', 'icProgress', 'icBar', 'icPct', 'icTheme']) {
    assert.match(html, new RegExp(`id="${id}"`), `floating tool ${id} exists`);
  }
  assert.match(html, /showChrome\(false\);\},3500\)/, 'chrome auto-hides after 3500ms');
  assert.match(html, /\$\('icEdit'\)\.onclick=\(\)=>exitImmersive\(true\)/, 'edit exits into editing');
  assert.match(html, /\$\('icSmaller'\)\.onclick=\(\)=>zoomStep\(-1\);\$\('icLarger'\)\.onclick=\(\)=>zoomStep\(1\)/);
  assert.match(html, /\$\('icTheme'\)\.onclick=\(\)=>\{\$\('theme'\)\.click\(\);showChrome\(true\);\}/);
  assert.match(html, /\$\('icPct'\)\.textContent=pct\+'%'/, 'progress label reflects scroll percentage');
});

// 33.6 只读与链接：捕获阶段拦截正文按下，交互元素白名单放行，双链本栏内跳转不退出沉浸。
test('immersive pane is read-only except for links/images/controls, and wiki links jump in-pane', () => {
  assert.match(html, /for\(const type of \['pointerdown','mousedown'\]\)document\.addEventListener\(type,e=>\{[\s\S]*?e\.preventDefault\(\);e\.stopPropagation\(\);\},true\)/);
  assert.match(html, /const interactive='a\[href\],\.wiki-link,\[data-preview-image\],input,summary,\.note-tag,\.md-math-inline,\.md-callout-head,\.md-props-entry'/);
  assert.match(html, /const wiki=e\.target\.closest\('\.wiki-link\[data-source\]'\);[\s\S]*?selectNote\(wiki\.dataset\.source\);[\s\S]*?updateImmersiveMeta\(\);return/);
});

// 33.3 / 33.6 专业模式源码编辑进入沉浸前先切到预览。
test('entering immersive from a professional source editor switches that pane to preview first', () => {
  assert.match(html, /if\(pane==='left'&&editing&&\$\('previewTab'\)\)\$\('previewTab'\)\.click\(\);if\(pane==='right'&&rightEditing&&\$\('rightPreviewTab'\)\)\$\('rightPreviewTab'\)\.click\(\)/);
});

// 33.3 URL 复现：stateUrl 写入 immersive=left|right，启动时按参数进入，退出时清除。
test('immersive state is reproducible through the immersive URL parameter', () => {
  assert.match(html, /if\(immersivePane\)url\.searchParams\.set\('immersive',immersivePane\);else url\.searchParams\.delete\('immersive'\)/);
  assert.match(html, /const want=params\.get\('immersive'\);if\(want==='left'\|\|want==='right'\)setTimeout\(\(\)=>enterImmersive\(want\),0\)/);
});

// 33.7 场景级沉浸：知识图谱与图片查看器打开时，系统栏示意层隐藏。
test('graph and image viewer openings drive the scene-level system-bar immersion', () => {
  assert.match(html, /\.window\.show-sysbar\.graph-open>\.sysbar\{/);
  assert.match(html, /\.window\.show-sysbar\.viewer-open>\.sysbar,/);
  assert.match(html, /new MutationObserver\(\(\)=>win\.classList\.toggle\('viewer-open',viewer\.open\)\)\.observe\(viewer,\{attributes:true,attributeFilter:\['open'\]\}\)/);
});

// 33.1 系统栏示意是原型演示层，?sysbar=1 截图复现，不进状态复现链接。
test('system-bar demo toggle is driven only by the sysbar parameter and never written to stateUrl', () => {
  assert.match(html, /id="sysbarDemo"/);
  assert.match(html, /setSb\(params\.get\('sysbar'\)==='1'\)/);
  const stateBlock = html.slice(html.indexOf('const baseState=stateUrl;'), html.indexOf('const want=params.get'));
  assert.doesNotMatch(stateBlock, /sysbar/, 'sysbar is excluded from the reproducible state URL');
});
