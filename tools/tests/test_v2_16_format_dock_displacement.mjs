import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

/**
 * v2.16 格式栏大位移下顶出可视区（AF-01）—— 16.2/16.3 锁定测试。
 *
 * 16.1 真机结论（api_notes AL2，2026-12-02）：OFFSET_WITH_CARET 位移 = 露出光标所需量，
 * 光标已在键盘上缘以上则为 0 → 候选 B 成立：落点把光标滚进可视区上部（45% 触发 /
 * 25% 落位），系统位移归零，46.10 停靠内容区顶部的格式栏与路径行保持可见。
 * 聚焦态（键盘弹起）底部留白 70vh，文档末行也能滚进阅读区；失焦即撤，
 * 阅读 / 分享态布局零影响。
 *
 * 覆盖：mdpreview（简单模式 contenteditable）与 mdeditor（专业模式 CodeMirror 6）
 * 两条聚焦链路的滚动消化逻辑、聚焦态留白、rawfile 产物重打包、16.1 结论可指回。
 * 停靠位状态机（46.10）本版不动，由既有编辑器回归兜底（全量套件基线比对）。
 */

const mdpreviewSrc = readFileSync(
  new URL('../../web/mdpreview/src/index.ts', import.meta.url), 'utf8');
const mdpreviewBuild = readFileSync(
  new URL('../../web/mdpreview/build.mjs', import.meta.url), 'utf8');
const mdpreviewBundle = readFileSync(
  new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url), 'utf8');
const mdeditorSrc = readFileSync(
  new URL('../../web/mdeditor/src/index.ts', import.meta.url), 'utf8');
const mdeditorBundle = readFileSync(
  new URL('../../entry/src/main/resources/rawfile/mdeditor/index.html', import.meta.url), 'utf8');
const apiNotes = readFileSync(
  new URL('../../docs/harmonyos/api_notes.md', import.meta.url), 'utf8');
const prototypeHtml = readFileSync(
  new URL('../../docs/prototype/v2/index.html', import.meta.url), 'utf8');

test('16.2 mdpreview：光标低于 45% 触发、滚到 25% 落位，仅聚焦态（caret-reading-zone 在挂）生效', () => {
  assert.match(mdpreviewSrc, /const CARET_ZONE_TRIGGER = 0\.45/,
    '触发阈值 45% 缺失');
  assert.match(mdpreviewSrc, /const CARET_ZONE_TARGET = 0\.25/,
    '落位线 25% 缺失');
  assert.match(mdpreviewSrc, /function scheduleCaretReadingZoneScroll\(\): void \{/,
    '滚动消化调度函数缺失');
  assert.match(mdpreviewSrc,
    /if \(!editable \|\| !contentElement\.classList\.contains\('caret-reading-zone'\)\) \{/,
    '必须门控在可编辑块聚焦（键盘弹起）时才滚，纯阅读零影响');
  assert.match(mdpreviewSrc,
    /contentElement\.scrollTop \+= \(top - height \* CARET_ZONE_TARGET\) \/ scale/,
    '滚动增量 = 触发点到落位线的距离，须除以 preview-scale 缩放系数');
});

test('16.2 mdpreview：selectionchange 挂点、聚焦态类开合（refreshSimpleTextFocus / setEditable）', () => {
  assert.match(mdpreviewSrc,
    /publishLockedBlockAnchor\(toolbarBlockForSelection\(sourceBlocks, selection, sourceBlockForNode\)\)\s*\n\s*scheduleCaretReadingZoneScroll\(\)/,
    'selectionchange 监听器（可编辑分支）末尾必须调度滚动消化');
  assert.match(mdpreviewSrc,
    /contentElement\.classList\.toggle\('caret-reading-zone', focused\)/,
    'refreshSimpleTextFocus 必须按可编辑块聚焦态开合 caret-reading-zone');
  assert.match(mdpreviewSrc,
    /contentElement\.classList\.remove\('caret-reading-zone'\)/,
    'setEditable(false) 必须摘除 caret-reading-zone（编辑态退出兜底）');
});

test('16.2 mdpreview：聚焦态底部留白 70vh（模板 CSS），文档末行也能滚进阅读区', () => {
  assert.match(mdpreviewBuild,
    /#content\.caret-reading-zone \{ padding-bottom: calc\(var\(--s16\) \+ 70vh\); \}/,
    'build.mjs 模板缺 caret-reading-zone 底部留白规则');
});

test('16.2 mdeditor（CodeMirror 6）：hasFocus / isEditable 双门控 + coordsAtPos 取光标 + 滚动容器按 workspaceScroll 判定', () => {
  assert.match(mdeditorSrc, /const CARET_ZONE_TRIGGER = 0\.45/);
  assert.match(mdeditorSrc, /const CARET_ZONE_TARGET = 0\.25/);
  assert.match(mdeditorSrc,
    /if \(!editor \|\| !isEditable \|\| !editor\.hasFocus\(\)\) \{/,
    '未聚焦（键盘未弹）/ 只读态不得滚动');
  assert.match(mdeditorSrc,
    /editor\.coordsAtPos\(editor\.state\.selection\.main\.head\)/,
    '光标位置须取 CM6 selection head 的 coordsAtPos');
  assert.match(mdeditorSrc,
    /editor\.scrollDOM\.scrollHeight > editor\.scrollDOM\.clientHeight\s*\n\s*\? editor\.scrollDOM : documentScroller/,
    '滚动容器判定须与 workspaceScroll 同款：CM 溢出滚 scrollDOM，否则滚文档');
  assert.match(mdeditorSrc,
    /clampWorkspaceScrollTop\(container,\s*\n\s*container\.scrollTop \+ top - height \* CARET_ZONE_TARGET\)/,
    '滚动目标须过 clampWorkspaceScrollTop 夹取');
});

test('16.2 mdeditor：updateListener 调度挂点 + 两主题聚焦态 .cm-content 底部留白 70vh', () => {
  assert.match(mdeditorSrc,
    /reportCodeBlockSelection\(update\.state\)[\s\S]{0,200}?scheduleCaretReadingZoneScroll\(\)/,
    'updateListener 的 selectionSet / docChanged 分支必须调度滚动消化');
  const themePadding =
    /'&\.cm-focused \.cm-content': \{\s*\n\s*paddingBottom: 'calc\(var\(--touch\) \+ var\(--s8\) \+ var\(--s5\) \+ 70vh\)'\s*\n\s*\}/g;
  assert.equal((mdeditorSrc.match(themePadding) ?? []).length, 2,
    'LIGHT_THEME 与 DARK_THEME 都要有 cm-focused 聚焦态留白（深浅主题各一条）');
});

test('16.2 产物重打包：rawfile bundle 含滚动消化标记（改完 web 源码必须重打包并提交）', () => {
  assert.ok((mdpreviewBundle.match(/caret-reading-zone/g) ?? []).length >= 4,
    'mdpreview 产物缺 caret-reading-zone（CSS + JS 引用至少 4 处），疑似未重打包');
  assert.ok(mdpreviewBundle.includes('70vh'),
    'mdpreview 产物缺聚焦态留白 70vh');
  assert.ok(mdeditorBundle.includes('.45') && mdeditorBundle.includes('.25'),
    'mdeditor 产物缺 45%/25% 阈值常量（minified 为 .45/.25），疑似未重打包');
  assert.ok((mdeditorBundle.match(/70vh/g) ?? []).length >= 2,
    'mdeditor 产物两主题聚焦态留白 70vh 不足 2 处');
});

test('16.1 结论可指回：api_notes AL2 载有真机实测判据（位移 = 露出光标所需量，靠上聚焦位移 0）', () => {
  assert.match(apiNotes, /真机实测（2026-12-02，XT2 LAP-AL10 \/ API 26，v2\.16 16\.1 spike/,
    'AL2 缺 16.1 真机实测存档条目');
  assert.match(apiNotes, /光标块靠上聚焦 → 整页完全不动/,
    'AL2 缺「光标靠上位移 0」分叉判据');
  assert.match(apiNotes, /`?OFFSET_WITH_CARET`? 位移 = 露出光标所需量/,
    'AL2 缺候选 B 成立前提（位移 = 露出光标所需量）');
});

test('16.2 红线：原型零改动（浏览器无系统键盘避让），不停靠位自绘逻辑', () => {
  assert.ok(!prototypeHtml.includes('caret-reading-zone'),
    '需求文档 §4 明确原型零改动，不得把滚动消化搬进原型');
});
