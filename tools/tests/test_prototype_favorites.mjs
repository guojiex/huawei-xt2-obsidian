/*
 * v1.54 收藏列表（设计稿）契约测试。
 *
 * 锁三件事：
 * 1. 原型结构 —— 收藏折叠区存在、文件行行尾星标入口存在、render() 全链路刷新收藏区；
 * 2. 纯逻辑 —— 按库隔离、排除已删除、收藏时间倒序（最新在前）、切换幂等；
 * 3. 红线 —— 永久删除清理收藏关系；favOpen 是唯一携带收藏状态的 URL 键。
 *
 * vm realm 出来的数组与主 realm 不同源，deepEqual 前先 JSON roundtrip
 * （做法同 test_file_tree_snapshot.mjs）。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'fs';
import vm from 'vm';

const html = fs.readFileSync(new URL('../../docs/prototype/v2/index.html', import.meta.url), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));

test('v2 files panel omits the duplicated favorites section (sidebar slimming)', () => {
  // 侧栏精简（2027-01-02）：收藏不再作为文件树上方独立分区，状态只在树行尾 12px star 标记；
  // 切换入口保留在笔记级 ⋯ 菜单。文件页签顺序：过滤条 → 全部笔记 → 目录树。
  assert.ok(!html.includes('id="favoritesFolder"'));
  assert.ok(!html.includes('id="openFavorites"'));
  assert.ok(!html.includes('id="favList"'));
  assert.ok(!html.includes('id="pinFolder"'));
  assert.ok(html.includes('<div class="tree-section-label"><span>全部笔记</span><button type="button" class="pt-root-entry" id="rootTableEntry" aria-label="以表格查看整个库" title="以表格查看">'));
  const filesPanel = html.match(/<section class="sidebar-panel" id="filesPanel">[\s\S]*?<\/section>/)[0];
  assert.ok(filesPanel.indexOf('id="tagFilterBar"') < filesPanel.indexOf('全部笔记'));
  assert.ok(filesPanel.indexOf('全部笔记') < filesPanel.indexOf('id="notes"'));
});

test('v2 file rows mark favorites inline (12px tree-fav) instead of an end-of-row star button', () => {
  // v2.5 闭环方案 A（2026-11-23）：行尾 48px 星标按钮与跨栏按钮在窄侧栏（XT2 三栏
  // 200-248px）合计 ~96px，深层笔记名宽归零。收藏降为名字尾 12px 状态标记（同
  // tree-pin 口径：已收藏才渲染、不可点），切换走笔记级 ⋯ 菜单（mobileFavorite /
  // leftFavorite / rightFavorite）与收藏区行。
  assert.match(html, /const pinned=isPinned\(n\.id\),fav=isFavorite\(n\.id\);/);
  assert.match(html, /\(fav\?'<span class="tree-fav" aria-hidden="true">'\+svg\('star'\)\+'<\/span>':''\)/);
  assert.match(html, /\.tree-fav\{flex:none;display:grid;place-items:center;width:var\(--s3\);height:var\(--s3\);color:var\(--muted\)\}/);
  assert.match(html, /\.tree-fav svg\{width:var\(--s3\);height:var\(--s3\);fill:currentColor\}/);
  assert.doesNotMatch(html, /class="file-star"/);
  assert.doesNotMatch(html, /data-favorite/);
});

test('favorites state shows only as the inline tree marker; fav-* row styles remain for tag filter results', () => {
  // 侧栏精简：收藏区行不再渲染，但标签过滤结果仍复用 fav-row 单行形态（首字色块 + 标题 + 文件夹名）。
  assert.match(html, /\.fav-row\{display:flex;align-items:center;min-height:var\(--s10\);padding:0 var\(--s1\) 0 var\(--s2\);border-radius:var\(--small-r\)\}/);
  assert.match(html, /\.fav-mono\{display:grid;place-items:center;flex:none;width:var\(--s6\);height:var\(--s6\)/);
  assert.match(html, /\.fav-name\{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis/);
  assert.match(html, /\.fav-folder\{flex:none;max-width:40%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis/);
  assert.doesNotMatch(html, /fav-origin|fav-copy/);
  assert.match(html, /\.tree-fav\{flex:none;display:grid;place-items:center;/);
  assert.match(html, /\.file-reference\{display:grid;place-items:center;/);
  assert.ok(html.includes('class="fav-mono" style="--tone:\'+favTone(n.folder)+\'" aria-hidden="true">\'+esc(mono)+\'</span>'));
  assert.ok(html.includes('<span class="fav-name">\'+esc(n.title)+\'</span><span class="fav-folder" aria-hidden="true">\'+esc(folder)+\'</span>'));
  assert.ok(!html.includes('data-fav-open'), '收藏区行已移除');
  assert.ok(!html.includes('data-fav-remove'), '收藏区移出按钮已移除');
  assert.ok(html.includes('favTone(n.folder)'));
});

test('favorites stay per-vault isolated and refresh through renderTree without a dedicated section', () => {
  assert.match(html, /renderVaultPicker\(\);renderTree\(\);renderTrash\(\);renderTags\(\);renderStatsMenu\(\);renderReference\(\);/);
  assert.match(html, /function visibleFavorites\(\)\{return favoriteIds\(\)\.map\(id=>notes\.find\(n=>n\.id===id&&n\.vault===activeVault&&!n\.deleted\)\)\.filter\(Boolean\);\}/);
  assert.match(html, /const favoritesByVault=\{local:\['tob','stream','reading_journal','idea','inbox'\],reading:\['reading_stream','reading_reading_journal'\]\};/);
  assert.ok(!html.includes('renderFavorites()'), '不再有收藏区刷新');
  assert.ok(!html.includes('favoritesFolderState'), '收藏区折叠态随分区移除');
  assert.ok(html.includes('renderTree();updatePaneChrome();toast('), '收藏切换后刷新树行标记与菜单状态');
});

test('purging a note drops it from favorites; no favorites URL keys remain', () => {
  assert.match(html, /const vault=notes\[index\]\.vault,favorites=favoritesByVault\[vault\];if\(favorites\)\{const favoriteIndex=favorites\.indexOf\(id\);if\(favoriteIndex>=0\)favorites\.splice\(favoriteIndex,1\);\}/);
  const urlPuts = html.match(/put\('fav[^']*'/g) || [];
  assert.deepEqual(urlPuts, []);
});

test('favorites logic: per-vault isolation, deleted hidden, newest first, toggle idempotent', () => {
  const start = html.indexOf('function favoriteIds()');
  const end = html.indexOf('// v1.50 50.1/50.2');
  assert.ok(start >= 0 && end > start, 'could not find favorites logic slice');
  const context = vm.createContext({
    notes: [
      { id: 'a', vault: 'v1', deleted: false, title: 'A' },
      { id: 'b', vault: 'v1', deleted: false, title: 'B' },
      { id: 'c', vault: 'v1', deleted: true, title: 'C' },
      { id: 'd', vault: 'v2', deleted: false, title: 'D' }
    ],
    activeVault: 'v1',
    favoritesByVault: { v1: ['b', 'a'] },
    paneChromeCount: 0,
    toasts: []
  });
  context.renderTree = () => {};
  context.updatePaneChrome = () => { context.paneChromeCount += 1; };
  context.toast = (message) => { context.toasts.push(message); };
  vm.runInContext(html.slice(start, end), context);
  const run = (expr) => plain(vm.runInContext(expr, context));

  // 按库隔离 + 排除已删除 + 收藏时间倒序（b 最新收藏在前）
  assert.deepEqual(run('visibleFavorites().map(n=>n.id)'), ['b', 'a']);
  assert.deepEqual(run('favoriteIds()'), ['b', 'a']);
  assert.equal(run('isFavorite("b")'), true);
  assert.equal(run('isFavorite("c")'), false);
  assert.equal(run('isFavorite("d")'), false);

  // 切库隔离：v2 无收藏
  vm.runInContext('activeVault = "v2"', context);
  assert.deepEqual(run('visibleFavorites()'), []);
  assert.equal(run('isFavorite("a")'), false);

  // 切回 v1：取消收藏立即移除并提示；重新收藏插到最前（最新在前）
  vm.runInContext('activeVault = "v1"', context);
  const before = context.paneChromeCount;
  vm.runInContext('toggleFavorite("a")', context);
  assert.deepEqual(run('favoriteIds()'), ['b']);
  assert.equal(context.toasts.at(-1), '已取消收藏：A');
  assert.equal(context.paneChromeCount, before + 1);
  vm.runInContext('toggleFavorite("a")', context);
  assert.deepEqual(run('favoriteIds()'), ['a', 'b']);
  assert.equal(context.toasts.at(-1), '已收藏：A');

  // 已删除笔记与他库笔记不可收藏，无副作用
  vm.runInContext('toggleFavorite("c")', context);
  vm.runInContext('toggleFavorite("d")', context);
  assert.deepEqual(run('favoriteIds()'), ['a', 'b']);
});

test('note-level more menus expose a favorite toggle for the pane note', () => {
  // 三个笔记级 ⋯ 菜单（移动端顶栏「当前笔记」组 / 桌面左栏 / 桌面右栏）各提供收藏切换；
  // 桌面左右栏跟随各自栏内笔记，移动端跟随激活栏笔记；无笔记时禁用。
  assert.ok(html.includes('id="mobileFavorite"'));
  assert.ok(html.includes('id="leftFavorite"'));
  assert.ok(html.includes('id="rightFavorite"'));
  assert.ok(html.includes("<span class=\"menu-label\">收藏此笔记</span>"));
  assert.ok(html.includes("$('mobileFavorite').onclick=()=>{$('mobileMore').open=false;if(activeNoteId())toggleFavorite(activeNoteId());};"));
  assert.ok(html.includes("$('leftFavorite').onclick=()=>{$('leftMore').open=false;if(current)toggleFavorite(current);};"));
  assert.ok(html.includes("$('rightFavorite').onclick=()=>{$('rightMore').open=false;if(reference)toggleFavorite(reference);};"));
  // 状态随 updatePaneChrome 刷新：aria-pressed + 标签（收藏此笔记 / 取消收藏此笔记），无笔记禁用
  assert.ok(html.includes("['mobileFavorite',activeNoteId()],['leftFavorite',current],['rightFavorite',reference]"));
  assert.ok(html.includes("favOn?'取消收藏此笔记':'收藏此笔记'"));
  // toggleFavorite 末尾补一次 updatePaneChrome，树星标点击后菜单标签不滞留旧态
  assert.ok(html.includes('renderTree();updatePaneChrome();toast('));
});

test('favorite rows no longer render, so their swipe bindings are gone with the section', () => {
  // 侧栏精简：收藏区行整体移除，不再有绑定到 favList 的改名 / 移出 / 打开逻辑；
  // 树行左滑仍保留置顶与文件操作入口。
  assert.ok(!html.includes("$('favList')"));
  assert.ok(!html.includes('fav-remove" data-fav-remove'));
  assert.ok(html.includes("$('notes').querySelectorAll('[data-pin-note]').forEach(b=>b.onclick=e=>{e.stopPropagation();togglePin(b.dataset.pinNote);});"));
  // 滑动互斥与 Esc 收起跨容器生效，触屏横向手势交给 JS、纵向手势留给列表滚动。
  assert.ok(html.includes('document.querySelectorAll(\'[data-file-wrap],[data-folder-wrap]\')'));
  assert.match(html, /\.fav-open\{[^}]*touch-action:pan-y;user-select:none\}/);
});
