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
  // 原型侧栏精简（2027-01-02）：独立提示行已删除，提示文案并入文件列表容器的无障碍标签 / 悬停 title。
  assert.ok(!prototype.includes('id="treeHelp"'));
  assert.match(prototype, /<nav aria-label="文件夹与笔记列表；左滑文件可操作，长按拖动笔记或文件夹移动，拖笔记到任一栏打开" class="note-list" id="notes"><\/nav>/);
});

test('sidebar tabs use the v2.64 full-width capsule segmented control; file actions own a second row', () => {
  // v2.64：三段都是「外层 48vp 热区 + 内层 40vp 视觉胶囊」，文字态由 semibold/medium 与 brand/text_secondary 区分。
  for (const label of ['文件', '标签', '章节']) {
    assert.match(vaultSidebar, new RegExp(
      `Text\\('${label}'\\)[\\s\\S]*?Weight\\.semibold[\\s\\S]*?Weight\\.medium[\\s\\S]*?app\\.color\\.text_secondary[\\s\\S]*?textAlign\\(TextAlign\\.Center\\)`));
  }
  for (const token of ['bg_card', 'float_shadow', 'bg_page', 'text_secondary', 'Radius.full', 'Shadow.floatBlur', 'Space.s10']) {
    assert.ok(vaultSidebar.includes(token), `v2.64 页签缺 ${token}`);
  }
  assert.doesNotMatch(vaultSidebar, /\.width\(Space\.s5\)\s*\.height\(Space\.s1 \/ 2\)/, '旧 20x2 下划线指示条必须移除');
  assert.match(vaultSidebar, /\.padding\(Space\.s1\)\s*\.borderRadius\(Radius\.full\)\s*\.backgroundColor\(\$r\('app\.color\.bg_page'\)\)/);
  // 排序 / 新建按钮：与 .nav-icon svg 的 --tree-icon(18) 同档同色（--muted → text_secondary），移到页签下方独立操作行。
  assert.match(vaultSidebar, /Icon\('sort', Size\.treeIcon, \$r\('app\.color\.text_secondary'\)\)/);
  assert.match(vaultSidebar, /Icon\('plus', Size\.treeIcon, \$r\('app\.color\.text_secondary'\)\)/);
  assert.doesNotMatch(vaultSidebar, /Icon\('plus', 16,/);
  assert.match(vaultSidebar, /\.justifyContent\(FlexAlign\.End\)\s*\.alignItems\(VerticalAlign\.Center\)\s*\.padding\(\{ right: Space\.s1 \}\)/);
  // 原型同步：整宽轨道 + ::before 内胶囊取代旧 ::after 下划线，文件操作行在轨道下靠右。
  assert.match(prototype, /\.sidebar-tabs\{display:flex;align-items:stretch;gap:var\(--s1\);flex:none;padding:var\(--s1\);border-radius:var\(--pill\);background:var\(--outer\)\}/);
  assert.doesNotMatch(prototype, /\.sidebar-tabs button::after\{/);
  assert.match(prototype, /\.sidebar-tabs button::before\{[^}]*height:var\(--s10\)[^}]*background:var\(--paper\);box-shadow:var\(--float-shadow\)/);
  assert.match(prototype, /\.sidebar-tabs button\[aria-pressed=true\]::before\{opacity:1\}/);
  assert.match(prototype, /\.sidebar-toolbar\{display:flex;flex-direction:column;align-items:stretch;flex:none;padding-bottom:var\(--s2\);border-bottom:var\(--stroke\) solid var\(--line\);margin-bottom:var\(--s2\)\}/);
  assert.match(prototype, /\.sidebar-file-actions\{display:flex;align-items:center;justify-content:flex-end;gap:var\(--s1\);flex:none;min-height:var\(--touch\);padding-right:var\(--s1\)\}/);
  // 设计真源：.nav-icon svg 尺寸取 --tree-icon。
  assert.match(prototype, /\.nav-icon svg\{width:var\(--tree-icon\);height:var\(--tree-icon\)/);
});

test('v1.67 67.4（v2.27 撤销模板/今日笔记后）：文件/章节页签操作行——排序、新建只在文件页签内，章节视图全隐藏', () => {
  // 两个文件操作必须落在同一个 `if (this.sidebarTab === 'files')` 门控块内。
  const gateStart = vaultSidebar.indexOf("if (this.sidebarTab === 'files') {");
  assert.ok(gateStart >= 0, 'VaultSidebar 缺文件页签操作行门控 if (sidebarTab === files)');
  // v2.27：v1.59 今日笔记日历按钮已随功能整体撤销，操作行恢复为「排序 → 新建」两个操作。
  assert.equal(vaultSidebar.indexOf('vault-sidebar-daily-note'), -1,
    'v2.27 撤销后不得再出现今日笔记按钮 id');
  assert.doesNotMatch(vaultSidebar, /onOpenDailyNote|NoteTemplateService|calendar/);
  const sortPos = vaultSidebar.indexOf("id('vault-sidebar-sort')", gateStart);
  const plusPos = vaultSidebar.indexOf("id('vault-sidebar-new-note')", gateStart);
  assert.ok(sortPos > gateStart, '排序按钮在文件页签门控块内');
  assert.ok(plusPos > sortPos, '「+」新建按钮排在排序之后（顺序：排序 → 新建）');
  // 章节页签（chapters）分支不得出现任何文件操作 id：files 门控是这些 id 的唯一出现位置。
  for (const id of ['vault-sidebar-sort', 'vault-sidebar-new-note']) {
    const first = vaultSidebar.indexOf(`id('${id}')`);
    const second = vaultSidebar.indexOf(`id('${id}')`, first + 1);
    assert.equal(second, -1, `${id} 只允许出现一次（文件页签门控内），章节视图不得渲染`);
  }
  // 触控热区不缩水：两个操作都保持 Size.touch 见方热区（67.4 验收点）。
  const actionBlock = vaultSidebar.slice(gateStart, plusPos + 600);
  const touchHeights = actionBlock.match(/\.height\(Size\.touch\)/g) ?? [];
  assert.ok(touchHeights.length >= 2, `文件操作行至少 2 个 Size.touch 热区，实际 ${touchHeights.length}`);
  assert.ok(actionBlock.includes('justifyContent(FlexAlign.End)'), '文件操作行在页签下方独立成行并靠右');
});
