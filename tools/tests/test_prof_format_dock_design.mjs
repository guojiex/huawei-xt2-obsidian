import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v1.32 32.2：专业模式格式栏停靠 —— 与 v1.30 简单模式一致；仅编辑状态显示，预览隐藏。
// v1.46 46.9：停靠位从栏底移到栏顶 —— OFFSET_WITH_CARET 只保证光标可见，
// 栏底停靠被软键盘盖住（XT2 真机实测）；分隔线随之从栏顶改到栏底。
const index = readSourceFile(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
// v1.30/v1.32/v1.46 停靠格式栏视图已从 Index 拆到 FormatDockPanel（Phase 3 重构），
// 停靠栏本体与表格网格弹层的断言改读子组件；挂载点与门控仍在 Index。
const dockSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/FormatDockPanel.ets', import.meta.url));
const editorPaneSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceEditorPane.ets', import.meta.url));
const previewPaneSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePreviewPane.ets', import.meta.url));
const prototype = readSourceFile(
  new URL('../../docs/prototype/v2/index.html', import.meta.url));

const dockStart = dockSource.indexOf('  ProfFormatDock(pane: string) {');
const dockEnd = dockSource.indexOf('\n  @Builder\n', dockStart + 1);
assert.ok(dockStart >= 0 && dockEnd > dockStart, 'could not find FormatDockPanel.ProfFormatDock');
const dock = dockSource.slice(dockStart, dockEnd);

test('professional format bar docks as a full row like v1.30 simple mode', () => {
  // 整行停靠：通栏宽 + 底部细线（栏顶停靠后分隔线在栏底）+ bg_card 底；无阴影、无圆角
  assert.match(dock, /\.width\('100%'\)/);
  assert.match(dock, /\.border\(\{ width: \{ bottom: 1 \}, color: \$r\('app\.color\.line'\) \}\)/);
  assert.match(dock, /\.backgroundColor\(\$r\('app\.color\.bg_card'\)\)/);
  assert.doesNotMatch(dock, /\.shadow\(/);
  assert.doesNotMatch(dock, /\.borderRadius\(/);
  // 高度 = touch + 上下 s1；v1.46 46.6/46.8：dock 不再叠 keyboardInsetVp margin——
  // 键盘避让收敛到 UIContext 级 OFFSET_WITH_CARET，dock 保留 margin 会双重上抬（XT2 真机实测）
  assert.match(dock, /\.height\(Size\.touch \+ Space\.s1 \* 2\)/);
  assert.doesNotMatch(dock, /keyboardInsetVp/);
  // 按钮集合与简单模式共用（Aa 面板 / 插入图片照常可用）
  assert.match(dock, /this\.FormatActionsRow\(pane, Space\.s1\)/);
  // 无「完成编辑」按钮 —— 专业模式走 PaneHead 编辑 / 预览切换
  assert.doesNotMatch(dock, /SimpleDoneAction/);
});

test('wide screen aligns left, single screen centers (prototype edit-tools rule)', () => {
  assert.match(dock,
    /\.justifyContent\(this\.isSingleScreenLayout\(\) \? FlexAlign\.Center : FlexAlign\.Start\)/);
  assert.match(dock,
    /left: this\.isSingleScreenLayout\(\) \? Space\.s3 : Space\.s5,/);
  // 原型 .window:not(.simple-mode) 停靠规则：宽屏 flex-start + 左内边距 s5；phone 居中 + s3
  assert.match(prototype,
    /window:not\(\.simple-mode\)[^{]*>\.edit-tools:not\(\.hidden\)\{[^}]*justify-content:flex-start/);
  assert.match(prototype,
    /window\.phone:not\(\.simple-mode\)[^{]*>\.edit-tools:not\(\.hidden\)\{[^}]*justify-content:center;padding-left:var\(--s3\)/);
  // v1.46 46.9：栏顶停靠 = position:static（正常流、内容上方）+ 底部细线 + 无阴影 + paper 底
  assert.match(prototype,
    /window:not\(\.simple-mode\)[^{]*>\.edit-tools:not\(\.hidden\)\{[^}]*position:static[^}]*border-width:0 0 var\(--stroke\)[^}]*box-shadow:none[^}]*background:var\(--paper\)/);
  // 简单模式停靠同样上移：static + 底部细线
  assert.match(prototype,
    /window\.simple-mode :is\(\.writing,\.reference\)\.text-focus>\.edit-tools\{[^}]*position:static[^}]*border-width:0 0 var\(--stroke\)/);
  // 栏底留白补偿规则一并移除（栏顶停靠不再遮内容）
  assert.doesNotMatch(prototype, /text-focus \.scroll\{padding-bottom/);
  assert.doesNotMatch(prototype, /:has\(\>\.edit-tools:not\(\.hidden\)\) \.source-editor\{padding-bottom/);
  assert.doesNotMatch(prototype, /\.source-editor\{padding-bottom:calc\(var\(--touch\) \+ var\(--s8\)/);
});

test('dock only shows while source editing; floating toolbar is gone', () => {
  // 右栏：仅专业模式 + 源码编辑（rightEditing）+ 有笔记；预览时隐藏
  const rightPaneStart = index.indexOf('  RightWorkspacePane() {');
  const rightPaneEnd = index.indexOf('\n  @Builder\n', rightPaneStart + 1);
  const rightPane = index.slice(rightPaneStart, rightPaneEnd);
  // v2.34 34.3：沉浸阅读该栏时隐藏专业停靠栏（条件尾部追加 immersivePane !== 'right'）。
  assert.match(rightPane,
    /if \(this\.experienceMode === 'professional' && this\.rightEditing &&[\s\S]*?this\.rightFilePath\.length > 0 && this\.immersivePane !== 'right'\) \{\s*\n\s*this\.ProfFormatDock\('right'\)/);
  // 左栏：仅专业模式 + smMode 'edit' + 有笔记（视图已下沉 WorkspaceEditorPane）
  const editorPane = editorPaneSource;
  assert.match(editorPane,
    /if \(this\.experienceMode === 'professional' && this\.smMode === 'edit' &&[\s\S]*?this\.currentFilePath\.length > 0 && this\.immersivePane !== 'left'\) \{\s*\n\s*this\.profFormatDock\(\)/);
  // v1.46 46.9：停靠栏在内容 Stack（layoutWeight 收缩）之前 —— 栏顶停靠，源码首行不被遮挡
  assert.match(editorPane,
    /this\.profFormatDock\(\)[\s\S]*?\.layoutWeight\(1\)/);
  assert.match(rightPane,
    /this\.ProfFormatDock\('right'\)[\s\S]*?\.layoutWeight\(1\)/);
  // v1.7 浮动格式条已删除（无引用、无 Blank 胶囊浮层）
  assert.doesNotMatch(index, /FormatToolbar/);
  assert.match(rightPane, /this\.SimpleFormatDock\('right'\)/);
  // Index 适配层仍传状态并复用原 ProfFormatDock 适配。
  assert.match(index, /profFormatDock: \(\): void => \{ this\.ProfFormatDock\('left'\); \},/);
  assert.match(index, /smMode: this\.smMode,\s*currentFilePath: this\.currentFilePath,\s*immersivePane: this\.immersivePane,/);
});

test('simple-mode quick dock includes the ≡ list action before ☑ task (prototype #simpleTools)', () => {
  // 原型 #simpleTools：B / I / ≡正文列表 / ☑正文待办 —— 停靠栏曾漏掉 ≡ 快捷按钮（用户实测复报）
  const rowStart = dockSource.indexOf('  FormatActionsRow(pane: string, gap: number) {');
  const rowEnd = dockSource.indexOf('\n  @Builder\n', rowStart + 1);
  assert.ok(rowStart >= 0 && rowEnd > rowStart, 'could not find FormatDockPanel.FormatActionsRow');
  const row = dockSource.slice(rowStart, rowEnd);
  assert.match(row, /if \(this\.experienceMode === 'simple'\) \{\s*\n\s*this\.FormatAction\('≡', 'list', pane\)\s*\n\s*\}/);
  const listIdx = row.indexOf("'list'");
  const taskIdx = row.indexOf("'task'");
  assert.ok(listIdx >= 0 && taskIdx > listIdx, 'list action must precede task action');
  // 原型锚点：简单模式工具栏确有 ≡ 正文列表按钮（在 ☑ 正文待办之前）
  assert.match(prototype,
    /data-simple-format="list"[^>]*aria-label="正文列表">≡<\/button><button data-simple-format="task"/);
  // ≡ 字形对读屏无意义，list 用语义名「无序列表」
  assert.match(dockSource, /\.accessibilityText\(kind === 'list' \? '无序列表' : label\)/);
});

test('simple-mode docks sit above the content stack too (v1.46 46.9)', () => {
  // 左栏简单模式：停靠栏在内容 Stack 之前（视图已下沉 WorkspacePreviewPane）
  const previewPane = previewPaneSource;
  assert.match(previewPane,
    /this\.simpleFormatDock\(\)[\s\S]*?\.layoutWeight\(1\)/);
  assert.match(index, /simpleFormatDock: \(\): void => \{ this\.SimpleFormatDock\('left'\); \},/);
  assert.match(index, /simpleFormatVisible: this\.simpleFormatBarVisible\('left'\),/);
  // 表格网格弹层随栏顶停靠改为向下弹（视图已拆到 FormatDockPanel）
  assert.match(dockSource,
    /builder: this\.TableGridPicker\(pane\),\s*\n\s*\/\/ v1\.46 46\.9[^\n]*\n\s*placement: Placement\.Bottom,/);
});
