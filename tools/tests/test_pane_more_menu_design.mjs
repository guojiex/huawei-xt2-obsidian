import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const workspace = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const prototype = readSourceFile(
  new URL('../../docs/prototype/v2/index.html', import.meta.url));

const paneHeadStart = index.indexOf('  PaneHead($$: PaneHeadParam) {');
const paneHeadEnd = index.indexOf('\n  @Builder\n  PaneTitle(', paneHeadStart);
const paneHead = index.slice(paneHeadStart, paneHeadEnd);
const noteGroupStart = workspace.indexOf('  MobileMoreMenuNoteGroup() {');
const noteGroupEnd = workspace.indexOf('\n  @Builder\n  MobileMoreMenuExperienceGroup(', noteGroupStart);
const noteGroup = workspace.slice(noteGroupStart, noteGroupEnd);
const wiringStart = index.indexOf('  MoreMenuButton() {');
const wiringEnd = index.indexOf('\n  @Builder\n  NoteNavigation(', wiringStart);
const wiring = index.slice(wiringStart, wiringEnd);

test('pane headers have no more button; active note scope appears in the top menu', () => {
  assert.ok(paneHeadStart >= 0 && paneHeadEnd > paneHeadStart);
  assert.doesNotMatch(paneHead, /PaneMoreButton/);
  assert.match(index, /private activeNoteMenuScopeLabel\(\)/);
  assert.match(noteGroup, /Text\(this\.scopeLabel\)/);
  assert.match(index, /当前笔记 · '\s*\+ \(this\.activeNotePane\(\) === 'right' \? '右栏' : '左栏'\)/);
  assert.match(workspace, /workspace-more-button/);
});

test('the shared top menu keeps actions scoped to the active pane', () => {
  // 分享域已拆至 ShareFlowPanel，菜单动作经 shareFlowApi 转发
  assert.match(noteGroup, /this\.onShareNote\(\)/);
  assert.match(noteGroup, /this\.onToggleBacklinks\(\)/);
  assert.match(noteGroup, /this\.onPreviewInOtherPane\(\)/);
  assert.match(noteGroup, /this\.onSetPreviewFollow\(!this\.followPreviewEnabled\)/);
  assert.match(noteGroup, /this\.onSwitchActivePane\(\)/);
  // Index 把回调接回原来的 active-pane 动作
  assert.match(wiring, /this\.shareFlowApi\?\.openShareNoteDialog\(\)/);
  assert.match(wiring, /this\.toggleBacklinks\(this\.activeNotePane\(\)\)/);
  assert.match(wiring, /this\.previewActiveNoteInOtherPane\(this\.activeNotePane\(\)\)/);
  assert.match(wiring, /onSetPreviewFollow: \(enabled: boolean\): void => \{ this\.setPreviewFollowEnabled\(enabled\); \}/);
  assert.match(wiring, /this\.toggleActivePane\(\)/);
  // 2026-11-13 用户拍板：设计稿菜单没有「块操作」项，顶栏菜单入口已移除
  //（见 docs/releases/历史版本归档.md#v118-需求文档 验收记录）；面板仍可经复杂块点按 / 浮条「更多」打开。
  assert.doesNotMatch(noteGroup, /openBlockPropertyPanel/);
});

test('the prototype also exposes one top-level menu entry', () => {
  assert.match(prototype, /\.pane-title-row \.pane-more\{display:none\}/);
  assert.match(prototype, /\.topbar>\.mobile-top-more\{display:block\}/);
});

test('pane title more button is hidden in single-screen layout', () => {
  // 对齐原型 .window.phone #leftMore/#rightMore{display:none}：
  // 单屏只保留顶栏 workspace-more-button，栏级「⋯」不得渲染，否则右上角出现两个三点按钮。
  const paneTitleStart = index.indexOf('  PaneTitle($$: PaneHeadParam) {');
  const paneTitleEnd = index.indexOf('  PaneMoreButton(pane: string) {', paneTitleStart);
  assert.ok(paneTitleStart >= 0 && paneTitleEnd > paneTitleStart);
  const paneTitle = index.slice(paneTitleStart, paneTitleEnd);
  assert.match(paneTitle, /if \(!this\.isSingleScreenLayout\(\)\) \{\s*this\.PaneMoreButton\(\$\$\.pane\)\s*\}/);
});
