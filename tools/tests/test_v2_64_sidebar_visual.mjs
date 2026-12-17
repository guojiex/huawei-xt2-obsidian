// v2.64：侧栏章节面板视觉重排（笔记名 + 计数胶囊 / 层级列表 / 居中空态）——源码与设计真源同步。
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const vaultSidebar = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/VaultSidebar.ets'), 'utf8');
const prototype = fs.readFileSync(path.join(root, 'docs/prototype/v2/index.html'), 'utf8');

const chapterStart = vaultSidebar.indexOf('// v2.64：章节面板重排');
const chapterEnd = vaultSidebar.indexOf("this.sidebarTab === 'chapters' ? Visibility.Visible : Visibility.Hidden", chapterStart);
const chapterBlock = chapterStart >= 0 && chapterEnd > chapterStart ? vaultSidebar.slice(chapterStart, chapterEnd) : '';
const listStart = chapterBlock.indexOf('List() {');
const listEnd = chapterBlock.indexOf('}, (chapter: ChapterEntry): string => {', listStart);
const listBlock = listStart >= 0 && listEnd > listStart ? chapterBlock.slice(listStart, listEnd) : '';
const emptyStart = chapterBlock.indexOf('Column({ space: Space.s3 })');
const emptyBlock = emptyStart >= 0 ? chapterBlock.slice(emptyStart) : '';

test('v2.64 页签轨道高 56vp：四处 s1 内距 + 48vp 热区，与原型 .seg 同高', () => {
  const tabsStart = vaultSidebar.indexOf('// v2.64：三页签改为');
  const tabsBlock = tabsStart >= 0 && chapterStart > tabsStart ? vaultSidebar.slice(tabsStart, chapterStart) : '';
  assert.ok(tabsBlock.length > 1000, '找不到 v2.64 页签轨道块');
  // 外层轨道不再写死 48（那会把 48 热区挤进 32 内容高），改为 auto = 4 + 48 + 4 = 56。
  assert.doesNotMatch(tabsBlock, /\.width\('100%'\)\s*\.height\(Size\.touch\)\s*\.padding/);
  assert.match(tabsBlock, /\.width\('100%'\)\s*\.padding\(Space\.s1\)\s*\.borderRadius\(Radius\.full\)\s*\.backgroundColor\(\$r\('app\.color\.bg_page'\)\)/);
  assert.match(tabsBlock, /\.layoutWeight\(1\)\s*\.height\(Size\.touch\)\s*\.justifyContent\(FlexAlign\.Center\)/);
  assert.match(tabsBlock, /\.height\(Space\.s10\)\s*\.justifyContent\(FlexAlign\.Center\)/);
  // 原型 .sidebar-tabs padding:s1 + button min-height:touch（全局 border-box，content 48）同样得出 56。
  assert.match(prototype, /\.sidebar-tabs\{display:flex;align-items:stretch;gap:var\(--s1\);flex:none;padding:var\(--s1\);border-radius:var\(--pill\);background:var\(--outer\)\}/);
  assert.match(prototype, /\.sidebar-tabs button\{[^}]*min-height:var\(--touch\)/);
});

test('v2.64 章节头：笔记名单行省略 + 品牌计数胶囊，无章节时退为中性色', () => {
  assert.ok(chapterStart >= 0 && chapterBlock.length > 1000, '找不到 v2.64 章节面板块');
  assert.doesNotMatch(vaultSidebar, /private chapterTitleText\(/, '旧「标题 · N 个章节」拼接 helper 应删除');
  assert.match(chapterBlock, /noteDisplayNameOfPath\(this\.currentFilePath\)/);
  assert.match(chapterBlock, /:\s*'未选择笔记'\)/);
  assert.match(chapterBlock, /Text\(this\.chapters\.length\.toString\(\) \+ ' 个章节'\)/);
  assert.match(chapterBlock, /\.fontSize\(FontSize\.caption\)\s*\.fontWeight\(Weight\.medium\)/);
  assert.match(chapterBlock, /this\.chapters\.length > 0\s*\? \$r\('app\.color\.brand'\) : \$r\('app\.color\.text_tertiary'\)/);
  assert.match(chapterBlock, /\.height\(Space\.s5\)\s*\.padding\(\{ left: Space\.s2, right: Space\.s2 \}\)/);
  assert.match(chapterBlock, /this\.chapters\.length > 0\s*\? \$r\('app\.color\.brand_bg'\) : \$r\('app\.color\.bg_secondary'\)/);
  assert.match(chapterBlock, /\.padding\(\{ left: Space\.s2, right: Space\.s2, top: Space\.s4, bottom: Space\.s3 \}\)/);
  assert.match(chapterBlock, /\.padding\(\{ left: Space\.s4, right: Space\.s4 \}\)/, '章节面板沿用左右 s4 留白');
});

test('v2.64 章节列表：选中态、叶节点圆点、s3 级差与顶层 H1 分组间距', () => {
  assert.ok(listBlock.length > 500, '找不到章节 List 块');
  assert.match(listBlock, /\.padding\(\{ left: this\.chapterDepth\(chapter\.index\) \* Space\.s3 \}\)/);
  assert.doesNotMatch(vaultSidebar, /chapterDepth\(chapter\.index\) \* Space\.s4/, '旧 s4 级差应移除');
  assert.match(listBlock, /chapter\.index === this\.selectedChapterIndex\s*\? \$r\('app\.color\.brand_bg'\) : Color\.Transparent/);
  assert.match(listBlock, /chapter\.index === this\.selectedChapterIndex\s*\? \$r\('app\.color\.brand'\) : \$r\('app\.color\.text_primary'\)/);
  assert.match(listBlock, /\.borderRadius\(Radius\.control\)/);
  // 叶节点：不再用空白占位，改用 4vp 圆点占位，层级一眼可辨。
  assert.match(listBlock, /\.width\(Space\.s1\)\s*\.height\(Space\.s1\)\s*\.borderRadius\(Radius\.full\)\s*\.backgroundColor\(\$r\('app\.color\.line_strong'\)\)/);
  assert.match(listBlock, /\.width\(Space\.s8\)\s*\.alignSelf\(ItemAlign\.Stretch\)\s*\.justifyContent\(FlexAlign\.Center\)/);
  // 顶层 H1 之间轻分组：仅 level 1 且非首条时 top=s2；H2-H6 紧贴父级。
  assert.match(listBlock, /\.margin\(\{ top: chapter\.index > 0 && chapter\.level === 1 \? Space\.s2 : 0 \}\)/);
  // 折叠加号 / 字号字重 / 键盘与点击、键函数保持原行为（防重排时误删交互）。
  assert.match(listBlock, /this\.toggleChapter\(chapter\)/);
  assert.match(listBlock, /this\.onChapterKey\(chapter, event\)/);
  assert.match(listBlock, /this\.onSelectChapter\(chapter\.index\)/);
  assert.match(listBlock, /\.lineHeight\(this\.chapterLineHeightFp\(chapter\.level\)\)/);
});

test('v2.64 章节空态：48vp 品牌圆形图标 + 主副文案；无笔记和有笔记两种口径', () => {
  assert.ok(emptyBlock.length > 200, '找不到章节空态块');
  assert.match(emptyBlock, /Column\(\{ space: Space\.s3 \}\)/);
  assert.match(emptyBlock, /Icon\('note', Space\.s6, \$r\('app\.color\.brand'\)\)/);
  assert.match(emptyBlock, /\.width\(Space\.s12\)\s*\.height\(Space\.s12\)\s*\.justifyContent\(FlexAlign\.Center\)\s*\.alignItems\(VerticalAlign\.Center\)\s*\.borderRadius\(Radius\.full\)\s*\.backgroundColor\(\$r\('app\.color\.brand_bg'\)\)/);
  assert.match(emptyBlock, /this\.currentFilePath\.length > 0 \? '还没有章节' : '先打开一篇笔记'/);
  assert.match(emptyBlock, /'在正文中添加标题，就能在这里快速跳转。'/);
  assert.match(emptyBlock, /'打开后，这里会列出笔记的章节目录。'/);
  assert.match(emptyBlock, /\.lineHeight\(FontSize\.body2 \* 1\.6\)/);
  assert.match(emptyBlock, /\.padding\(\{ bottom: Space\.s16 \}\)/);
  assert.match(emptyBlock, /\.justifyContent\(FlexAlign\.Center\)\s*\.alignItems\(HorizontalAlign\.Center\)/);
  // 新增视觉全部走 token，不散写字号。
  assert.doesNotMatch(chapterBlock, /\.fontSize\(\s*\d/);
  assert.doesNotMatch(emptyBlock, /\.backgroundColor\(\s*['"#]/);
});

test('v2.64 原型设计真源与原生实现同构：章节头/列表/空态', () => {
  assert.match(prototype, /<div class="chapter-heading"><strong class="chapter-title" id="chapterTitleName"><\/strong><span class="chapter-count" id="chapterCount"><\/span><\/div>/);
  assert.doesNotMatch(prototype, /class="nav-label chapter-title" id="chapterTitle"/, '旧 nav-label 标题行应已被新章节头取代');
  assert.doesNotMatch(prototype, /['"]chapterTitle['"]\)/, '旧 chapterTitle id 的引用应清理');
  assert.match(prototype, /\.chapter-heading\{display:flex;align-items:center;gap:var\(--s2\);padding:var\(--s4\) var\(--s2\) var\(--s3\)\}/);
  assert.match(prototype, /\.chapter-count\{[^}]*height:var\(--s5\);padding:0 var\(--s2\);border-radius:var\(--pill\);background:var\(--blue-soft\);color:var\(--blue\);font-size:var\(--caption\);font-weight:500/);
  assert.match(prototype, /\.chapter-count\.is-empty\{background:var\(--nav\);color:var\(--muted\)\}/);
  assert.match(prototype, /\.chapter-list>\.tree-group\{flex:none\}\.chapter-list>\.tree-group>li\+li\{margin-top:var\(--s2\)\}/);
  assert.match(prototype, /\.chapter-row\{[^}]*padding-left:calc\(var\(--depth\) \* var\(--s3\)\)/);
  assert.match(prototype, /\.chapter-spacer\{display:flex;align-items:center;justify-content:center;align-self:stretch;width:var\(--s8\);flex:none\}/);
  assert.match(prototype, /\.chapter-spacer::before\{content:"";width:var\(--s1\);height:var\(--s1\);border-radius:var\(--pill\);background:var\(--muted\);opacity:\.55\}/);
  assert.match(prototype, /\.chapter-empty\{display:flex;flex-direction:column;align-items:center;justify-content:center;flex:1;min-height:0;gap:var\(--s3\);padding:0 var\(--s3\) var\(--s16\);text-align:center;color:var\(--muted\);font-size:var\(--small\)\}/);
  assert.match(prototype, /\.chapter-empty-icon\{display:grid;place-items:center;width:var\(--s12\);height:var\(--s12\);border-radius:var\(--pill\);background:var\(--blue-soft\);color:var\(--blue\)\}/);
  assert.match(prototype, /\.chapter-empty-title\{font-size:var\(--small\);font-weight:600;color:var\(--ink\)\}/);
  assert.match(prototype, /\.chapter-empty-text\{margin:0;font-size:var\(--small\);line-height:1\.6;color:var\(--muted\)\}/);
  // 渲染：笔记名 / 计数 / 空态分支 / 空态文案 / 原数据-chapter事件重绑保持。
  assert.match(prototype, /\$\('chapterTitleName'\)\.textContent=current\.title;count\.textContent=headings\.length\+' 个章节';count\.classList\.toggle\('is-empty',!headings\.length\)/);
  assert.match(prototype, /'<div class="chapter-empty"><span class="chapter-empty-icon">'\+svg\('note'\)\+'<\/span><strong class="chapter-empty-title">还没有章节<\/strong><p class="chapter-empty-text">在正文中添加标题，就能在这里快速跳转。<\/p><\/div>'/);
  assert.match(prototype, /\$\('chapters'\)\.querySelectorAll\('\[data-chapter\]'\)/);
  assert.match(prototype, /\$\('chapters'\)\.querySelectorAll\('\[data-chapter-fold\]'\)/);
});
