import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const vaultSidebar = fs.readFileSync(
  new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url), 'utf8');
const fileTree = fs.readFileSync(
  new URL('../../entry/src/main/ets/components/FileTreeView.ets', import.meta.url), 'utf8');
const prototype = fs.readFileSync(
  new URL('../../docs/prototype/v2/index.html', import.meta.url), 'utf8');

test('file tab count shows only the compact note count; vault switcher reads it aloud', () => {
  // v1.67 精简信息层级：数量只在当前库标题下出现一次，悬停弹层（NoteCountHint）已随
  // 「文件目录 · N 篇笔记」提示一并移除；读屏完整文案落在库切换触发器上。
  assert.match(vaultSidebar, /Text\(this\.noteCount\.toString\(\) \+ ' 篇笔记'\)/);
  assert.match(vaultSidebar, /Text\(this\.noteCount\.toString\(\) \+ ' 篇笔记'\)[\s\S]*?\.maxLines\(1\)/);
  assert.doesNotMatch(vaultSidebar, /noteCountHintOpen|NoteCountHint/);
  assert.match(vaultSidebar,
    /\.accessibilityText\('切换知识库，当前 ' \+[\s\S]*?'，' \+ this\.noteCount\.toString\(\) \+ ' 篇笔记'\)/);
});

test('tree help shows one compact line with the complete hover and screen-reader hint', () => {
  assert.match(fileTree, /Text\('左滑操作 · 拖动移动或打开'\)/);
  assert.match(fileTree, /Text\('左滑操作 · 拖动移动或打开'\)[\s\S]*?\.maxLines\(1\)[\s\S]*?\.textOverflow\(\{ overflow: TextOverflow\.Ellipsis \}\)/);
  assert.match(fileTree, /\.onHover\(\(isHover: boolean\): void => \{\s*this\.helpHintOpen = isHover;/);
  assert.match(fileTree, /\.accessibilityText\('左滑文件可操作；长按拖动笔记或文件夹移动，拖笔记到任一栏打开'\)/);
  assert.match(fileTree, /\.bindPopup\(this\.helpHintOpen,[\s\S]*?builder: this\.HelpHint\(\)/);
  assert.match(fileTree, /HelpHint\(\) \{[\s\S]*Text\('左滑文件可操作；长按拖动笔记或文件夹移动，拖笔记到任一栏打开'\)/);
  assert.match(prototype, /<div class="tree-help" id="treeHelp" title="左滑文件可操作；长按拖动笔记或文件夹移动，拖笔记到任一栏打开">左滑操作 · 拖动移动或打开<\/div>/);
});

test('sidebar toolbar centers tab labels and sizes nav icons per the v2 prototype', () => {
  // 文件 / 章节 tab：标签在 48vp（--touch）行内垂直居中，20x2 指示条钉在行底（v2 .sidebar-tabs button + ::after）。
  for (const label of ['文件', '章节']) {
    assert.match(vaultSidebar, new RegExp(
      `Text\\('${label}'\\)[\\s\\S]*?\\.maxLines\\(1\\)\\s*\\}\\s*\\.layoutWeight\\(1\\)\\s*\\.justifyContent\\(FlexAlign\\.Center\\)`));
  }
  assert.doesNotMatch(vaultSidebar, /justifyContent\(FlexAlign\.End\)/);
  assert.match(vaultSidebar, /\.width\(Space\.s5\)\s*\.height\(Space\.s1 \/ 2\)\s*\.borderRadius\(Radius\.full\)/);
  // 排序 / 新建按钮：与 .nav-icon svg 的 --tree-icon(18) 同档同色（--muted → text_secondary），不再一个 16 一个 18。
  assert.match(vaultSidebar, /Icon\('sort', Size\.treeIcon, \$r\('app\.color\.text_secondary'\)\)/);
  assert.match(vaultSidebar, /Icon\('plus', Size\.treeIcon, \$r\('app\.color\.text_secondary'\)\)/);
  assert.doesNotMatch(vaultSidebar, /Icon\('plus', 16,/);
  // 设计真源：.nav-icon svg 尺寸取 --tree-icon；tab 指示条 20x2 钉底居中。
  assert.match(prototype, /\.nav-icon svg\{width:var\(--tree-icon\);height:var\(--tree-icon\)/);
  assert.match(prototype, /\.sidebar-tabs button::after\{[^}]*bottom:calc\(-1 \* var\(--stroke\)\);left:50%;width:var\(--s5\);height:var\(--focus\)/);
});

test('v1.67 67.4: 文件/章节页签操作行——排序、今日笔记、新建只在文件页签内，章节视图全隐藏', () => {
  // 三个文件操作必须落在同一个 `if (this.sidebarTab === 'files')` 门控块内。
  const gateStart = vaultSidebar.indexOf("if (this.sidebarTab === 'files') {");
  assert.ok(gateStart >= 0, 'VaultSidebar 缺文件页签操作行门控 if (sidebarTab === files)');
  // 门控块到所属容器结束（取「+」按钮之后第一个连续结构边界：用下一个页签块无关锚点兜底，
  // 这里直接校验三个 id 都出现在门控起点之后且共享同一 files 块——通过逐一相对位置断言）。
  const sortPos = vaultSidebar.indexOf("id('vault-sidebar-sort')", gateStart);
  const dailyPos = vaultSidebar.indexOf("id('vault-sidebar-daily-note')", gateStart);
  const plusPos = vaultSidebar.indexOf("id('vault-sidebar-new-note')", gateStart);
  assert.ok(sortPos > gateStart, '排序按钮在文件页签门控块内');
  assert.ok(dailyPos > sortPos, 'v1.59 今日笔记按钮排在排序之后');
  assert.ok(plusPos > dailyPos, '今日笔记按钮在「+」左边（67.4 合并行顺序：排序 → 今日笔记 → 新建）');
  // 章节页签（chapters）分支不得出现任何文件操作 id：files 门控是这些 id 的唯一出现位置。
  for (const id of ['vault-sidebar-sort', 'vault-sidebar-daily-note', 'vault-sidebar-new-note']) {
    const first = vaultSidebar.indexOf(`id('${id}')`);
    const second = vaultSidebar.indexOf(`id('${id}')`, first + 1);
    assert.equal(second, -1, `${id} 只允许出现一次（文件页签门控内），章节视图不得渲染`);
  }
  // 触控热区不缩水：三个操作都保持 Size.touch 见方热区（67.4 验收点）。
  const actionBlock = vaultSidebar.slice(gateStart, plusPos + 200);
  const touchHeights = actionBlock.match(/\.height\(Size\.touch\)/g) ?? [];
  assert.ok(touchHeights.length >= 3, `文件操作行至少 3 个 Size.touch 热区，实际 ${touchHeights.length}`);
});
