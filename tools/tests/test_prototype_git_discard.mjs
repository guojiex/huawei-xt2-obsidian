/*
 * Git 同步「丢弃本地改动，对齐远端」设计稿契约测试（v2.47 失败卡片入口 / v2.52 就绪态常显入口）。
 *
 * 锁四件事：
 * 1. 入口结构 —— 就绪态常显入口（有可丢弃内容才出现）与拉取失败 local/stale 卡片入口并存，同文案同危险色；
 * 2. 两步确认 —— 确认弹窗存在，正文逐条列「N 处未提交更改 / M 个未推送提交不可找回 / K 个未跟踪文件保留」；
 * 3. 演示执行 —— runGitDiscard 走 running→done，成功卡「已对齐远端」且演示置 clean（工作区清空），推送键在 done 态复位而非误起推送；
 * 4. 视觉边界 —— 危险色只引用 --danger token，不散写色值。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

function pullResultRow(kind) {
  const m = html.match(new RegExp(kind + ":\\['error'[^\\n]*$", 'm'));
  assert.ok(m, `prototype must render pull outcome row for ${kind}`);
  return m[0];
}

test('v2.52 ready state exposes a persistent danger discard entry only when discardable', () => {
  // 就绪态直接入口：拉取链接之后、有可丢弃内容（未提交更改或未推送提交）才显示。
  const pullLine = html.match(/^ if\(!changes\.length&&s\.stage==='ready'\)[^\n]*$/m);
  assert.ok(pullLine, 'pull link still rendered from ready state');
  assert.match(html, /if\(s\.stage==='ready'&&\(changes\.length\|\|ahead\)\)html\+='<button id="gitSyncDiscard" class="sync-pull-link danger" type="button">丢弃本地改动，对齐远端<\/button>';/);
  // 与失败卡片入口同文案、同 danger 链接规格。
  assert.match(html, /\.sync-pull-link\.danger\{color:var\(--danger\)\}/);
  assert.ok(!/sync-pull-link\.danger\{[^}]*#[0-9a-fA-F]{3,8}/.test(html), 'danger link color must come from --danger token');
  // 点击进两步确认，不直接执行。
  assert.match(html, /const discardEntry=\$\('gitSyncDiscard'\);if\(discardEntry\)discardEntry\.onclick=openGitSyncDiscardConfirm;/);
});

test('v2.47 pull failure cards (local/stale) carry the discard entry as card action', () => {
  for (const kind of ['local', 'stale']) {
    const row = pullResultRow(kind);
    assert.match(row, /<button class="sync-pull-link danger" type="button" data-sync-act="discard">丢弃本地改动，对齐远端<\/button>/);
  }
  // 卡片入口与直接入口共用 data-sync-act 分派 → 两步确认。
  assert.match(html, /else if\(b\.dataset\.syncAct==='discard'\)\{openGitSyncDiscardConfirm\(\);\}/);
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

test('runGitDiscard demos alignment: running message, success card, clean worktree', () => {
  const runFn = html.match(/^function runGitDiscard\(\)\{[^\n]*$/m);
  assert.ok(runFn, 'prototype must define runGitDiscard');
  assert.match(runFn[0], /s\.mode='discard';s\.stage='running';/);
  assert.match(runFn[0], /s\.stage='done';s\.clean=true;s\.behind=0;/);
  // running 态显示「正在对齐远端…」，与拉取的「正在拉取…」分开。
  assert.match(html, /else if\(s\.stage==='running'&&s\.mode==='discard'\)html\+='<p class="sync-status-msg" role="status" aria-live="polite">正在对齐远端…<\/p>';/);
  // done 态成功卡复刻原生文案：已对齐远端 + 未跟踪文件保留。
  assert.match(html, /if\(s\.mode==='discard'\)r=\['ok','<path d="M5 12\.5 10 17l9-10"\/>','已对齐远端','本地未提交更改与未推送提交已丢弃，当前内容与远端 '\+gitSyncTrack\(\)\+' 完全一致；未跟踪文件已保留。',''\];/);
  // running 态沿用就绪渲染分支（含 discard 模式），不再落进推送步骤列表。
  assert.match(html, /if\(s\.stage==='ready'\|\|\(s\.stage==='running'&&\(s\.mode==='pull'\|\|s\.mode==='discard'\)\)\)/);
});

test('done discard state resets to ready on push click instead of starting a push', () => {
  assert.match(html, /if\(s\.mode==='discard'\)\{s\.mode='push';s\.stage='ready';renderGitSync\(\);return;\}/);
  // 打开同步页复位 mode，直接入口按 clean 状态重新门控。
  assert.match(html, /function openGitSync\(\)\{const s=gitSyncState;s\.editing=false;s\.tokenEditing=false;s\.tokenDraft='';s\.tokenVisible=false;s\.stage='ready';s\.outcome='ok';s\.clean=false;s\.mode='push';/);
});

test('pullDemo URL deep link lands on the failed card with discard entry (shareable)', () => {
  // 捕获区在 syncUrl 重写/丢弃未知参数之前，白名单外的值直接丢弃，不进 URL 状态机。
  assert.match(html, /\['ok','uptodate','local','stale','auth','network'\]\.indexOf\(q\.get\('pullDemo'\)\|\|''\)>=0\)window\.__initialPullDemo=q\.get\('pullDemo'\)/);
  // view=sync 打开同步页后自动点对应拉取演示按钮；local/stale 落在带丢弃对齐入口的失败卡片。
  assert.match(html, /if\(window\.__initialViewSync&&window\.__initialPullDemo\)\{const pdButton=document\.querySelector\('\[data-pull-demo="'\+window\.__initialPullDemo\+'"\]'\);if\(pdButton\)pdButton\.click\(\);\}/);
  // 深链是一次性的：pullDemo 不进 urlChoices，不随 restoreUrl 回放。
  assert.ok(!/pullDemo/.test(html.match(/view:\[[^\n]*\]/)[0]), 'pullDemo must not join the URL state machine');
});
