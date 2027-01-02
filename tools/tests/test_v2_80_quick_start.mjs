import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { readSourceFile } from './lib/source.mjs';

const notesRoot = new URL('../../sample_vault/notes/', import.meta.url);
const quickStart = readSourceFile(
  new URL('../../sample_vault/notes/00_开始/快速上手.md', import.meta.url));
const taskList = readSourceFile(
  new URL('../../sample_vault/notes/10_写作/任务清单.md', import.meta.url));
const styleList = readSourceFile(
  new URL('../../sample_vault/notes/20_样式/样式支持清单.md', import.meta.url));
const practice = readSourceFile(
  new URL('../../sample_vault/notes/30_小艺/可编辑练习.md', import.meta.url));
const callout = readSourceFile(
  new URL('../../sample_vault/notes/20_样式/属性与提示块.md', import.meta.url));
const prototype = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const emptyPane = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceEmptyPane.ets', import.meta.url));
const fileTree = readSourceFile(
  new URL('../../entry/src/main/ets/components/FileTreeView.ets', import.meta.url));
const sidebar = readSourceFile(
  new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const topbar = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceTopBarButtons.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

function allMarkdownFiles(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = new URL(entry.name + (entry.isDirectory() ? '/' : ''), dir);
    if (entry.isDirectory()) {
      out.push(...allMarkdownFiles(full));
    } else if (entry.name.endsWith('.md')) {
      out.push(full);
    }
  }
  return out;
}

test('80.1 快速上手首屏：一句话 + 记下第一条 / 带进已有笔记 / 展开看看，入口名与语音说明齐全', () => {
  assert.match(quickStart, /^---\n[\s\S]*?\n---\n\n# 快速上手\n\n三步之内，记下你的第一条笔记。/);
  const first = quickStart.indexOf('## 记下第一条');
  const second = quickStart.indexOf('## 带进已有笔记');
  const third = quickStart.indexOf('## 展开看看');
  const later = quickStart.indexOf('## 继续了解');
  assert.ok(first > 0 && second > first && third > second && later > third,
    '首屏三节顺序：记下第一条 → 带进已有笔记 → 展开看看 → 继续了解');
  assert.match(quickStart, /新建笔记/);
  assert.match(quickStart, /不想打字？点输入法键盘上的麦克风，用说的/);
  assert.doesNotMatch(quickStart, /录音|转写/);
  assert.match(quickStart, /管理库…/);
  assert.match(quickStart, /导入库/);
  assert.match(quickStart, /手机里已有的 Markdown 文件夹（关联原目录、直接读写、不复制）/);
  assert.match(quickStart, /ZIP 备份/);
  assert.match(quickStart, /Git 仓库（GitHub、Gitee）/);
  assert.match(quickStart, /折起来时单屏写，展开一折左右对照，全展开三栏边写边看/);
  assert.match(quickStart, /\[基础排版\]\(\.\.\/10_写作\/基础排版\.md\)/);
  assert.doesNotMatch(quickStart, /三种形态/);
  // 继续了解保留双链与样式链接，点击仍走库内相对链接 / [[ ]]。
  assert.match(quickStart, /\[基础排版\]\(\.\.\/10_写作\/基础排版\.md\)[\s\S]*\[样式支持清单\]/);
  assert.match(quickStart, /\[\[10_写作\/基础排版\|基础排版\]\]/);
  assert.match(quickStart, /在设置里打开小艺入口后，可以让小艺帮你找笔记。/);
  assert.match(quickStart, /没有配置 Git 也能正常记笔记/);
});

test('80.3 整个样例库全文无内部 / 开发用语，笔记文件集合不变', () => {
  const forbidden = /验收|素材|接入后|待验|原型|设计稿|样例库|v0\.\d|§|\bAPI\b|\bAgent\b|\bM[0-5]\b|vaults\//i;
  const files = allMarkdownFiles(notesRoot);
  assert.ok(files.length >= 12);
  for (const file of files) {
    const text = fs.readFileSync(file, 'utf8');
    assert.doesNotMatch(text, forbidden, `样例笔记仍含内部用语：${file.pathname}`);
  }
  assert.match(taskList, /- \[x\] 打开笔记库/);
  assert.doesNotMatch(styleList, /样式目标|验收记录/);
  assert.match(styleList, /预览里看到的就是最终阅读效果/);
  assert.doesNotMatch(practice, /接入后|平台已接通|锚点|首期/);
  assert.doesNotMatch(callout, /目标样本|目标是不在阅读视图/);
});

test('80.2/80.4 原型与生成数据同步：任务文案进入原型空态与样例数据', () => {
  assert.match(prototype, /EMPTY_VAULT_TASKS/);
  assert.match(prototype, /paneEmptyTasksHtml\(\)/);
  assert.match(prototype, /treeEmptyTasksHtml\(\)/);
  assert.match(prototype, /\.pane-empty-tasks,/);
  assert.match(prototype, /\.tree-empty-tasks\{/);
  const begin = prototype.indexOf('SAMPLE_VAULT_V2_BEGIN');
  const end = prototype.indexOf('SAMPLE_VAULT_V2_END');
  assert.ok(begin > 0 && end > begin);
  const block = prototype.slice(begin, end);
  assert.ok(block.includes('打开笔记库'));
  assert.ok(block.includes('三步之内，记下你的第一条笔记。'));
  assert.ok(block.includes('不想打字？点输入法键盘上的麦克风，用说的。'));
});

test('80.4 原生空库空态：编辑区与目录栏均显示三条任务并保留新建按钮，token-only / 可滚动', () => {
  for (const source of [emptyPane, fileTree]) {
    assert.match(source, /记下第一条/);
    assert.match(source, /带进已有笔记/);
    assert.match(source, /展开看看/);
    assert.match(source, /输入法键盘上的麦克风/);
    assert.match(source, /管理库…/);
    assert.match(source, /导入库…/);
    assert.match(source, /手机文件夹 \/ ZIP \/ Git 仓库/);
  }
  assert.match(emptyPane, /this\.EmptyPaneTasks\(\)/);
  assert.match(emptyPane, /EmptyPaneAction\('pane-empty-new-' \+ this\.pane\)/);
  assert.match(emptyPane, /Scroll\(\) \{/);
  // v2.99 约定不被破坏：仍为 9 props / 4 callbacks / 无 @State。
  const props = [...emptyPane.matchAll(/^\s*@Prop\s+(\w+)\s*:/gm)].map((m) => m[1]);
  assert.equal(props.length, 9);
  assert.ok(!/@State\b/.test(emptyPane));
  // 目录栏空态：任务 + 新建按钮 + onCreateNote 回调；referenceOnly 不提供新建入口。
  assert.match(fileTree, /this\.EmptyHintTasks\(\)/);
  assert.match(fileTree, /\.id\('tree-empty-create'\)/);
  assert.match(fileTree, /\.onClick\(\(\): void => \{ this\.onCreateNote\(\); \}\)/);
  assert.match(fileTree, /onCreateNote: \(\) => void = \(\) => \{\};/);
  assert.match(fileTree, /Scroll\(\) \{/);
  assert.match(sidebar, /onCreateNote: \(\): void => \{ this\.onCreateNote\(\); \},/);
  // 空态文案中的入口名与真实界面一致。
  assert.match(emptyPane, /Text\('新建笔记'\)/);
  assert.match(topbar, /\.accessibilityText\('新建笔记'\)/);
  assert.match(sidebar, /Text\('管理库…'\)/);
  assert.match(sidebar, /Text\('＋ 导入库…'\)/);
  // 颜色 / 字号 / 间距只用 token。
  for (const source of [emptyPane, fileTree]) {
    const added = source.slice(source.indexOf('EmptyTaskRow'), source.indexOf('build() {'));
    assert.equal(/#[0-9a-fA-F]{3,8}/.test(added), false, '空态任务不得散写十六进制颜色');
    assert.equal(/Color\.(?!Transparent)[A-Z]/.test(added), false, '空态任务不得散写 Color 枚举');
  }
});

test('80 边界：不改首装流程、不新增权限 / 预置内容 / 打开指南入口', () => {
  const permissions = [...moduleJson.matchAll(/"name":\s*"(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(permissions.sort(), ['ohos.permission.FILE_ACCESS_PERSIST', 'ohos.permission.INTERNET']);
  assert.doesNotMatch(emptyPane + fileTree, /writeFile|createNote|saveNote|preferences|openInbox|快速上手/);
  assert.doesNotMatch(emptyPane, /打开使用指南|生成指南/);
});
