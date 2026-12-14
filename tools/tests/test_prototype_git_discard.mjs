/*
 * Git 同步「丢弃本地改动，对齐远端」设计稿契约测试（v2.47 失败卡片入口 / v2.54 操作优先重构）。
 *
 * v2.54 起同步页 user story 是「先选操作，再展示该操作详情」，本文件锁五件事：
 * 1. 操作选择器 —— 「选择操作」卡内三个操作行（推送 / 拉取 / 丢弃对齐），各带上下文摘要；
 *    丢弃行仅有可丢弃内容（未提交更改或未推送提交）时出现，选中后无内容可丢弃自动回落推送；
 * 2. 详情与页脚跟随 —— 选中操作只渲染该操作的详情卡，页脚主按钮文案、危险色与点击路由跟随操作；
 * 3. 两步确认 —— 确认弹窗存在，正文逐条列「N 处未提交更改 / M 个未推送提交不可找回 / K 个未跟踪文件保留」；
 * 4. 演示执行 —— runGitDiscard 走 running→done，成功卡「已对齐远端」且演示置 clean、操作回落推送；
 * 5. 旧入口退役 —— 正文拉取链接与 v2.52 就绪态直接入口被操作行取代；v2.47 失败卡片入口改为切到丢弃操作。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

function pullResultRow(kind) {
  const m = html.match(new RegExp(kind + ":\\['(?:error|ok)'[^\\n]*$", 'm'));
  assert.ok(m, `prototype must render pull outcome row for ${kind}`);
  return m[0];
}

test('v2.54 op-first selector lists push/pull/discard rows with per-op summaries', () => {
  // 操作选择器卡：先选操作，下方展示该操作详情。
  assert.match(html, /<section class="sync-block" aria-label="选择操作"><div class="sync-block-head"><h3>选择操作<\/h3>/);
  assert.match(html, /<span>先选操作，下方展示详情<\/span>/);
  // 三个操作行；丢弃行仅有可丢弃内容（未提交更改或未推送提交）时出现。
  assert.match(html, /const discardable=!!\(changes\.length\|\|ahead\);/);
  assert.match(html, /\['push','推送改动',/);
  assert.match(html, /\['pull','拉取远端更新',/);
  assert.match(html, /if\(discardable\)ops\.push\(\['discard','丢弃本地改动，对齐远端',/);
  // 操作行是按钮 + aria-pressed 选中态 + 危险行 danger 类；running 态禁点。
  assert.match(html, /class="sync-op-row'\+\(o\[4\]\?' danger':''\)\+'"/);
  assert.match(html, /data-sync-op="'\+o\[0\]\+'" aria-pressed="'\+\(s\.op===o\[0\]\)\+'"/);
  assert.match(html, /\(s\.stage==='running'\?' disabled':''\)/);
  // 状态新增选中操作字段，进页默认推送。
  assert.match(html, /mode:'push',op:'push',pullOutcome:'auto'/);
  // 旧正文拉取链接与 v2.52 就绪态直接入口退役。
  assert.ok(!html.includes('id="gitSyncPull"'), 'legacy pull link must be gone');
  assert.ok(!html.includes('id="gitSyncDiscard"'), 'legacy ready-state discard entry must be gone');
});

test('v2.54 selected op renders only its own detail block', () => {
  // 拉取详情：跟踪分支 + v2.57 快进或无冲突自动合并语义。
  assert.match(html, /if\(s\.op==='pull'\)html\+='<section class="sync-block" aria-label="拉取详情">/);
  assert.match(html, /与推送分支 '\+esc\(s\.branch\)\+' 无关；快进或无冲突自动合并/);
  assert.match(html, /仍要求工作区干净；不做变基、冲突编辑器与后台自动拉取/);
  // 丢弃详情：清单与确认弹窗同口径 + 不可撤销警示。
  assert.match(html, /else if\(s\.op==='discard'\)\{const untracked=s\.clean\?0:1;html\+='<section class="sync-block" aria-label="丢弃对齐详情">/);
  assert.match(html, /<li>将丢弃 '\+changes\.length\+' 处未提交更改<\/li>/);
  assert.match(html, /<li>'\+untracked\+' 个未跟踪文件会原样保留<\/li>/);
  assert.match(html, /此操作不可撤销：执行前会再次确认，执行后本地与远端 '\+gitSyncTrack\(\)\+' 完全一致。/);
  // 推送详情沿用既有本地改动卡（含提交者字段）。
  assert.match(html, /else if\(changes\.length\)\{html\+='<section class="sync-block" aria-label="本地改动">/);
  assert.match(html, /提交者名称 <em>必填<\/em>/);
});

test('v2.54 footer primary button follows the selected op (label, danger style, routing)', () => {
  // 就绪态文案按操作分流。
  assert.match(html, /else pushLabel=s\.op==='pull'\?'拉取':s\.op==='discard'\?'丢弃并对齐':\(changes\.length\?'提交并推送':'推送'\);/);
  // 丢弃操作时页脚主按钮转危险色；danger 按钮色只引 token。
  assert.match(html, /push\.classList\.toggle\('danger-button',s\.stage==='ready'&&s\.op==='discard'\);/);
  assert.match(html, /\.sync-page-foot \.utility-actions \.danger-button\{background:var\(--danger\);border-color:var\(--danger\);color:var\(--paper\)\}/);
  // 主按钮就绪态按操作路由：拉取直接拉、丢弃先两步确认、其余走推送。
  assert.match(html, /if\(s\.stage==='ready'&&s\.op==='pull'\)\{runGitPull\(\);return;\}if\(s\.stage==='ready'&&s\.op==='discard'\)\{openGitSyncDiscardConfirm\(\);return;\}runGitSync\(\);/);
  // 操作行切换接线：切操作、复位令牌编辑与拉取结果、从结果态切回就绪、焦点回操作行。
  assert.match(html, /body\.querySelectorAll\('\[data-sync-op\]'\)\.forEach\(b=>b\.onclick=\(\)=>\{if\(s\.stage==='running'\)return;s\.op=b\.dataset\.syncOp;s\.tokenEditing=false;s\.pullOutcome='auto';if\(s\.stage==='done'\)s\.stage='ready';renderGitSync\(\);/);
  // 选中丢弃但已无内容可丢弃时自动回落推送。
  assert.match(html, /const discardable=!!\(changes\.length\|\|ahead\);\s*if\(s\.op==='discard'&&!discardable\)s\.op='push';/);
});

test('v2.47/v2.57 pull failure cards (local/conflict) carry the discard entry as card action', () => {
  // v2.57：旧 stale（分叉拒绝合并）退役，分叉改为 conflict（冲突中止）结果态，丢弃入口随它保留。
  for (const kind of ['local', 'conflict']) {
    const row = pullResultRow(kind);
    assert.match(row, /<button class="sync-pull-link danger" type="button" data-sync-act="discard">丢弃本地改动，对齐远端<\/button>/);
  }
  // merged 是成功态，不带丢弃入口。
  const mergedRow = pullResultRow('merged');
  assert.ok(!mergedRow.includes('data-sync-act="discard"'), 'merged 成功态不应带丢弃入口');
  // v2.54：卡片入口不再直接弹确认，改为切到丢弃操作先看详情，再由页脚主按钮进两步确认。
  assert.match(html, /else if\(b\.dataset\.syncAct==='discard'\)\{[^\n]*s\.op='discard';s\.stage='ready';s\.pullOutcome='auto';s\.tokenEditing=false;renderGitSync\(\);/);
});

test('discard confirm dialog lists irreversible consequences and keeps untracked files', () => {
  assert.match(html, /<dialog aria-labelledby="gitSyncDiscardTitle" class="utility-dialog file-action-form"\s+id="gitSyncDiscardDialog">/);
  assert.match(html, /<h2 id="gitSyncDiscardTitle">丢弃本地改动，对齐远端？<\/h2>/);
  assert.match(html, /<p>此操作不可撤销，本地将与远端 <strong id="gitSyncDiscardBranch"><\/strong> 完全一致：<\/p>/);
  // 三条清单逐条拼进确认正文，分支名取跟踪分支。
  const confirmFn = html.match(/^function openGitSyncDiscardConfirm\(\)\{[^\n]*$/m);
  assert.ok(confirmFn, 'prototype must define openGitSyncDiscardConfirm');
  assert.match(confirmFn[0], /'· 将丢弃 '\+changes\.length\+' 处未提交更改'/);
  assert.match(confirmFn[0], /'· '\+ahead\+' 个未推送提交将被放弃，且无法找回'/);
  assert.match(confirmFn[0], /'· '\+untracked\+' 个未跟踪文件会原样保留'/);
  assert.match(confirmFn[0], /\$\('gitSyncDiscardBranch'\)\.textContent=gitSyncTrack\(\)/);
  assert.match(confirmFn[0], /showModal\(\)/);
  // 取消零动作；确认才执行。
  assert.match(html, /\$\('cancelGitSyncDiscard'\)\.onclick=\(\)=>\$\('gitSyncDiscardDialog'\)\.close\(\);/);
  assert.match(html, /\$\('confirmGitSyncDiscard'\)\.onclick=\(\)=>\{\$\('gitSyncDiscardDialog'\)\.close\(\);runGitDiscard\(\);\};/);
  assert.match(html, /<button\s+class="danger-text" id="confirmGitSyncDiscard" type="button">丢弃并对齐<\/button>/);
});

test('runGitDiscard demos alignment: running message, success card, clean worktree, op fallback', () => {
  const runFn = html.match(/^function runGitDiscard\(\)\{[^\n]*$/m);
  assert.ok(runFn, 'prototype must define runGitDiscard');
  assert.match(runFn[0], /s\.mode='discard';s\.op='discard';s\.stage='running';/);
  assert.match(runFn[0], /s\.stage='done';s\.clean=true;s\.behind=0;/);
  // 对齐完成后选中操作回落推送：干净工作区不再提供丢弃操作。
  assert.match(runFn[0], /s\.outcome='ok';s\.op='push';renderGitSync\(\);/);
  // running 态显示「正在对齐远端…」，与拉取的「正在拉取…」分开。
  assert.match(html, /else if\(s\.stage==='running'&&s\.mode==='discard'\)html\+='<p class="sync-status-msg" role="status" aria-live="polite">正在对齐远端…<\/p>';/);
  // done 态成功卡复刻原生文案：已对齐远端 + 未跟踪文件保留。
  assert.match(html, /if\(s\.mode==='discard'\)r=\['ok','<path d="M5 12\.5 10 17l9-10"\/>','已对齐远端','本地未提交更改与未推送提交已丢弃，当前内容与远端 '\+gitSyncTrack\(\)\+' 完全一致；未跟踪文件已保留。',''\];/);
  // running 态沿用就绪渲染分支（含 discard 模式），不再落进推送步骤列表。
  assert.match(html, /if\(s\.stage==='ready'\|\|\(s\.stage==='running'&&\(s\.mode==='pull'\|\|s\.mode==='discard'\)\)\)/);
});

test('done discard state resets to ready on push click instead of starting a push', () => {
  assert.match(html, /if\(s\.mode==='discard'\)\{s\.mode='push';s\.stage='ready';renderGitSync\(\);return;\}/);
  // 打开同步页复位 mode 与选中操作。
  assert.match(html, /s\.clean=false;s\.mode='push';s\.op='push';s\.pullOutcome='auto';s\.behind=0;/);
});

test('v2.54 op selector and op facts styles reference tokens only', () => {
  const start = html.indexOf('.sync-op-list{');
  const end = html.indexOf('.vault-manager-actions{');
  assert.ok(start > 0 && end > start, 'op selector CSS block must exist');
  const seg = html.slice(start, end);
  // 选中态：品牌色左边轨 + 浅底，语言与文件行选中一致；危险行选中用 danger + diff-del-bg。
  assert.match(seg, /\.sync-op-row\[aria-pressed=true\]\{border-color:var\(--blue\);border-left:calc\(var\(--s1\)\*2\) solid var\(--blue\);background:var\(--blue-soft\)\}/);
  assert.match(seg, /\.sync-op-row\.danger\[aria-pressed=true\]\{border-color:var\(--danger\);border-left-color:var\(--danger\);background:var\(--diff-del-bg\)\}/);
  assert.match(seg, /\.sync-op-note\.danger\{color:var\(--danger\)\}/);
  assert.ok(!/#[0-9a-fA-F]{3,8}/.test(seg), 'no hardcoded hex colors in op selector CSS');
});

test('pullDemo URL deep link lands on the failed card with discard entry (shareable)', () => {
  // 捕获区在 syncUrl 重写/丢弃未知参数之前，白名单外的值直接丢弃，不进 URL 状态机。
  assert.match(html, /\['ok','uptodate','merged','conflict','local','auth','network'\]\.indexOf\(q\.get\('pullDemo'\)\|\|''\)>=0\)window\.__initialPullDemo=q\.get\('pullDemo'\)/);
  // view=sync 打开同步页后自动点对应拉取演示按钮；local/conflict 落在带丢弃对齐入口的失败卡片。
  assert.match(html, /if\(window\.__initialViewSync&&window\.__initialPullDemo\)\{const pdButton=document\.querySelector\('\[data-pull-demo="'\+window\.__initialPullDemo\+'"\]'\);if\(pdButton\)pdButton\.click\(\);\}/);
  // 深链是一次性的：pullDemo 不进 urlChoices，不随 restoreUrl 回放。
  assert.ok(!/pullDemo/.test(html.match(/view:\[[^\n]*\]/)[0]), 'pullDemo must not join the URL state machine');
});
