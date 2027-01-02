/*
 * v1.62 置顶（设计稿）契约测试 —— 树外独立置顶区语义（2026-11-13 与原生对齐）。
 *
 * 锁五件事：
 * 1. 原型结构 —— 置顶区在收藏区上方（置顶 → 收藏 → 全部笔记）、per-vault 折叠态、
 *    种子与收藏重叠演示同框；置顶行复用 fav-* 行样式 + 行尾取消置顶按钮；
 * 2. 树内纯排序 —— 目录序不再因置顶重排（62.2）；树行保留左滑「置顶」入口与
 *    行尾 12px pin 标记（入口仍在树上，状态体现在置顶区）；
 * 3. 纯逻辑 —— 按库隔离、最新置顶在前、切换幂等、URL 只序列化活动库（pinned）+ 折叠态（pinOpen）；
 * 4. 红线 —— 删除 / 永久删除 / 清空回收站 / 改名 / 移动不自动清理置顶条目（50.4 陈旧条目留存）；
 * 5. 入口边界 —— 收藏行与回收站行无置顶入口；置顶区行用 data-pin-remove / data-swipe-commit="unpin"，
 *    不走树行的 data-pin-note 与 data-file-action 通用绑定。
 *
 * vm realm 出来的数组与主 realm 不同源，deepEqual 前先 JSON roundtrip
 * （做法同 test_prototype_favorites.mjs）。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'fs';
import vm from 'vm';

const html = fs.readFileSync(new URL('../../docs/prototype/v2/index.html', import.meta.url), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));

const pinSlice = () => html.slice(html.indexOf('function pinnedIds()'), html.indexOf('const FAV_TONES'));
const treeSlice = () => html.slice(html.indexOf('function fileRowHtml(n,depth){'), html.indexOf('function toggleFolder(key,open)'));

test('pin state lives only in tree markers; no separate pin section is rendered', () => {
  // 侧栏精简（2027-01-02）：置顶不再作为文件树上方独立分区，状态只在树行尾 12px pin 标记。
  assert.ok(!html.includes('id="pinFolder"'));
  assert.ok(!html.includes('id="openPins"'));
  assert.ok(!html.includes('id="pinList"'));
  assert.ok(html.includes("const pinnedByVault={local:['tob','idea'],reading:['reading_stream']};"));
  assert.ok(!html.includes('pinFolderState'));
  assert.ok(!html.includes('renderPins()'));
  // render() 全链路刷新走 renderTree()。
  assert.match(html, /renderVaultPicker\(\);renderTree\(\);renderTrash\(\);renderTags\(\);renderStatsMenu\(\);renderReference\(\);/);
});

test('pin section rows and their collapse/url bindings are gone; tree swipe still toggles pin', () => {
  assert.ok(!html.includes('data-pin-remove'));
  assert.ok(!html.includes("put('pinOpen'"));
  assert.ok(!html.includes('pinOpen'));
  // 树行左滑仍保留置顶入口与独立绑定。
  assert.ok(html.includes("$('notes').querySelectorAll('[data-pin-note]').forEach(b=>b.onclick=e=>{e.stopPropagation();togglePin(b.dataset.pinNote);});"));
  // 切换只重绘树并同步 URL，不再刷新独立分区。
  assert.ok(html.includes("renderTree();scheduleUrl('push');toast((removing?'已取消置顶：':'已置顶：')+n.title,false);"));
});

test('file rows expose the pin toggle as the frontmost swipe action without data-file-action', () => {
  // v2.3：置顶切换图标化——未置顶 pin / 已置顶 pinOff（lucide pin-off），无文字；
  // 语义进 aria-label / title（点击动作 = 置顶 / 取消置顶）。
  const bar = '<div class="file-actions" inert><button data-pin-note="\'+n.id+\'" aria-pressed="\'+pinned+\'" aria-label="\'+(pinned?\'取消置顶 \':\'置顶 \')+esc(n.title)+\'" title="\'+(pinned?\'取消置顶\':\'置顶\')+\'">\'+svg(pinned?\'pinOff\':\'pin\')+\'</button><button data-file-action="rename" data-action-note="\'+n.id+\'">改名</button><button data-file-action="copy" data-action-note="\'+n.id+\'">复制</button><button data-file-action="move" data-action-note="\'+n.id+\'">移动</button><button class="delete-file" data-file-action="delete" data-action-note="\'+n.id+\'">删除</button></div>';
  assert.ok(html.includes(bar), 'swipe bar must lead with the icon pin toggle');
  const pinButton = bar.slice(bar.indexOf('<button data-pin-note'), bar.indexOf('<button data-file-action'));
  assert.ok(!pinButton.includes('data-file-action'), 'pin button must not ride the generic file-action binding');
  // 事件绑定独立于 data-file-action。
  assert.ok(html.includes("$('notes').querySelectorAll('[data-pin-note]').forEach(b=>b.onclick=e=>{e.stopPropagation();togglePin(b.dataset.pinNote);});"));
  // delete-ready 态非删除按钮（含置顶）全部隐藏，复用现有规则。
  assert.ok(html.includes('.file-entry.delete-ready .file-actions button:not(.delete-file){visibility:hidden}'));
  // 图标居中：file-actions 内 svg 块级水平居中（全局 svg 规则给尺寸 / 描边 / currentColor）。
  assert.ok(html.includes('.file-actions button svg{display:block;margin:auto}'));
});

test('tree keeps pure folder-first order regardless of pin status (62.2)', () => {
  // 树内不再因置顶重排：v1.50 的 pinned-first / rest 双循环必须消失。
  assert.ok(!html.includes('for(const n of branch.files.filter(item=>isPinned(item.id)))'));
  assert.ok(!html.includes('for(const n of branch.files.filter(item=>!isPinned(item.id)))'));
  // 目录行在前、文件行在后（v1.49 纯排序回归）。
  const folderLoop = html.indexOf('for(const [name,child] of branch.folders){');
  const fileLoop = html.indexOf('for(const n of branch.files) html+=fileRowHtml(n,depth);');
  assert.ok(folderLoop >= 0 && fileLoop > folderLoop, 'treeHtml order must be folders → files');
  // 置顶行名字尾部 12px pin 标记；未置顶行保持原名。
  // v2.5 闭环方案 A（2026-11-23）：name-wrap 条件扩为 pinned||fav（收藏加名字尾
  // .tree-fav 标记，星标按钮移除），pin 标记本身仍是 12px、已置顶才渲染。
  assert.ok(html.includes("((pinned||fav)?'<span class=\"tree-name-wrap\"><span class=\"tree-name\">'+esc(n.title)+'</span>'+(pinned?'<span class=\"tree-pin\" aria-hidden=\"true\">'+svg('pin')+'</span>':'')+(fav?'<span class=\"tree-fav\" aria-hidden=\"true\">'+svg('star')+'</span>':'')+'</span>':'<span class=\"tree-name\">'+esc(n.title)+'</span>')"));
  assert.ok(html.includes("pin:'<path d=\"M12 17v5\"/>"), 'icon registry must ship a pin icon');
  assert.ok(html.includes("pinOff:'<path d=\"M12 17v5\"/>"), 'icon registry must ship a pinOff icon (lucide pin-off)');
  // 视觉 token：12px（--s3）、muted（tertiary）、名字尾部跟随收缩。
  assert.ok(html.includes('#notes .file-entry{--swipe-width:192px}'));
  assert.ok(html.includes('.tree-name-wrap{flex:1;min-width:0;display:flex;align-items:center;gap:var(--s1)}'));
  assert.ok(html.includes('.tree-name-wrap .tree-name{flex:0 1 auto}'));
  assert.ok(html.includes('.tree-pin{flex:none;display:grid;place-items:center;width:var(--s3);height:var(--s3);color:var(--muted)}'));
  assert.ok(html.includes('.tree-pin svg{width:var(--s3);height:var(--s3)}'));
});

test('pin state persists through the URL for the active vault only (pinned)', () => {
  assert.ok(html.includes("const pinnedNow=pinnedByVault[activeVault];if(pinnedNow&&pinnedNow.length)put('pinned',JSON.stringify(pinnedNow));"));
  const pinnedPuts = html.match(/put\('pinned'/g) || [];
  assert.deepEqual(pinnedPuts, ["put('pinned'"]);
  // 恢复侧：坏值静默回退，未知 id 过滤掉（URL 里只剩活动库的合法条目）。
  assert.ok(html.includes("try{if(params.has('pinned')){const pins=JSON.parse(params.get('pinned'));const validIds=new Set(ids);if(Array.isArray(pins))pinnedByVault[activeVault]=pins.filter(id=>validIds.has(id));}}catch(_){}"));
  // 折叠态键随分区移除。
  assert.ok(!html.includes("put('pinOpen'"));
  assert.ok(!html.includes('pinFolderState'));
});

test('keyboard reveal focuses the swipe bar head so the pin toggle is reachable', () => {
  const focuses = html.match(/querySelector\('\.file-actions button'\)\.focus\(\)/g) || [];
  assert.equal(focuses.length, 1, 'only the tree binding retargets focus to the swipe bar head');
  assert.ok(html.includes("b.closest('[data-file-wrap]').querySelector('.file-actions button').focus();"));
});

test('delete, purge, rename and move flows never auto-clean pin entries (50.4)', () => {
  const bodies = [
    html.match(/function deleteFile\(id\)\{[^\n]*/)[0],
    html.match(/function purgeOne\(id\)\{[^\n]*/)[0],
    html.match(/function confirmPurgeTrash\(\)\{[^\n]*/)[0],
    html.slice(html.indexOf('function confirmFileAction(){'), html.indexOf('function openFolderShare(path)'))
  ];
  for (const body of bodies) assert.ok(body.length > 0 && !body.includes('pinnedByVault'), 'flow must not touch pin state');
  // 回收站行没有置顶入口。
  assert.ok(!html.match(/function renderTrash\(\)\{[^\n]*/)[0].includes('data-pin-note'));
});

test('togglePin logic: per-vault isolation, newest first, idempotent, no-ops for deleted or foreign notes', () => {
  const context = vm.createContext({
    notes: [
      { id: 'a', vault: 'v1', deleted: false, title: 'A' },
      { id: 'b', vault: 'v1', deleted: false, title: 'B' },
      { id: 'c', vault: 'v1', deleted: true, title: 'C' },
      { id: 'd', vault: 'v2', deleted: false, title: 'D' }
    ],
    activeVault: 'v1',
    pinnedByVault: {},
    renderTreeCount: 0,
    toasts: [],
    urls: []
  });
  context.renderTree = () => { context.renderTreeCount += 1; };
  context.scheduleUrl = (method) => { context.urls.push(method); };
  context.toast = (message) => { context.toasts.push(message); };
  vm.runInContext(pinSlice(), context);
  vm.runInContext(html.slice(html.indexOf('function visiblePins()'), html.indexOf('function parentFolderPath(path)')), context);
  const run = (expr) => plain(vm.runInContext(expr, context));

  assert.deepEqual(run('pinnedIds()'), []);
  assert.equal(run('isPinned("a")'), false);

  // 置顶：unshift 到最前 + toast + 置顶区刷新 + 重排 + URL push
  const before = context.renderTreeCount;
  vm.runInContext('togglePin("a")', context);
  assert.deepEqual(run('pinnedIds()'), ['a']);
  assert.deepEqual(run('visiblePins().map(n=>n.id)'), ['a']);
  assert.equal(context.toasts.at(-1), '已置顶：A');
  assert.equal(context.renderTreeCount, before + 1);
  assert.equal(context.urls.at(-1), 'push');

  vm.runInContext('togglePin("b")', context);
  assert.deepEqual(run('pinnedIds()'), ['b', 'a']);

  // 取消置顶：立即移除并提示；重复置顶回到最前
  vm.runInContext('togglePin("a")', context);
  assert.deepEqual(run('pinnedIds()'), ['b']);
  assert.equal(context.toasts.at(-1), '已取消置顶：A');
  vm.runInContext('togglePin("a")', context);
  assert.deepEqual(run('pinnedIds()'), ['a', 'b']);
  assert.equal(context.toasts.at(-1), '已置顶：A');

  // 已删除 / 他库笔记不可置顶，无副作用
  const toastCount = context.toasts.length;
  vm.runInContext('togglePin("c")', context);
  vm.runInContext('togglePin("d")', context);
  assert.deepEqual(run('pinnedIds()'), ['a', 'b']);
  assert.equal(context.toasts.length, toastCount);

  // 切库隔离：v2 独立状态，切回 v1 保持
  vm.runInContext('activeVault = "v2"', context);
  assert.deepEqual(run('pinnedIds()'), []);
  vm.runInContext('togglePin("d")', context);
  assert.deepEqual(run('pinnedIds()'), ['d']);
  vm.runInContext('activeVault = "v1"', context);
  assert.deepEqual(run('pinnedIds()'), ['a', 'b']);

  // 陈旧条目（已删除笔记的置顶）留存不清理（50.4），查询无副作用
  vm.runInContext('pinnedByVault.v1 = ["ghost", "b"]', context);
  assert.deepEqual(run('pinnedIds()'), ['ghost', 'b']);
  assert.equal(run('isPinned("ghost")'), true);
  // 可见集合过滤已删除条目，但状态本身不清。
  vm.runInContext('pinnedByVault.v1 = ["c", "b"]', context);
  assert.deepEqual(run('visiblePins().map(n=>n.id)'), ['b']);
});

test('treeHtml rendering: folders lead, pin status never reorders, marker stays on the pinned row', () => {
  const context = vm.createContext({
    activeVault: 'v1',
    pinnedByVault: { v1: ['p1'] },
    current: '',
    reference: '',
    folderState: {},
    esc: (value) => String(value),
    svg: (name) => '<svg data-icon="' + name + '"></svg>',
    activeNoteId: () => '',
    isFavorite: () => false,
    // v2.21 21.1：treeHtml 在 files 循环后追加图片行（imageRowsFor/imageRowHtml）；
    // 本用例聚焦置顶语义，注入空实现即可。
    imageRowsFor: () => [],
    imageRowHtml: (img, depth) => ''
  });
  context.renderTree = () => {};
  context.scheduleUrl = () => {};
  context.toast = () => {};
  vm.runInContext(pinSlice(), context);
  vm.runInContext(treeSlice(), context);
  const p1 = { id: 'p1', vault: 'v1', folder: '', title: 'Pinned', deleted: false };
  const f1 = { id: 'f1', vault: 'v1', folder: '', title: 'File1', deleted: false };
  const f2 = { id: 'f2', vault: 'v1', folder: 'docs', title: 'File2', deleted: false };
  context.branch = {
    folders: new Map([['docs', { folders: new Map(), files: [f2] }]]),
    files: [f1, p1]
  };
  const out = vm.runInContext('treeHtml(branch)', context);

  // 纯排序：目录行（含子层 f2）在前，文件行按原数组顺序 —— 置顶不改变 f1 → p1 顺序。
  const folderAt = out.indexOf('data-folder="v1/docs"');
  const nestedAt = out.indexOf('data-note="f2"');
  const restAt = out.indexOf('data-note="f1"');
  const pinnedAt = out.indexOf('data-note="p1"');
  assert.ok(folderAt >= 0 && nestedAt > folderAt && restAt > nestedAt && pinnedAt > restAt, `unexpected order: ${folderAt}/${nestedAt}/${restAt}/${pinnedAt}`);

  // 置顶行：名字尾部 pin 标记 + 已置顶图标按钮态（pinOff = 取消置顶动作）；
  // 未置顶行：无标记 + pin 图标按钮态（置顶动作）
  const pinnedRow = out.slice(out.indexOf('data-file-wrap="p1"'));
  assert.ok(pinnedRow.includes('data-pin-note="p1" aria-pressed="true" aria-label="取消置顶 Pinned" title="取消置顶"><svg data-icon="pinOff"></svg></button>'));
  assert.ok(pinnedRow.includes('<span class="tree-pin" aria-hidden="true"><svg data-icon="pin"></svg></span>'));
  const restRow = out.slice(out.indexOf('data-file-wrap="f1"'), out.indexOf('data-file-wrap="p1"'));
  assert.ok(restRow.includes('data-pin-note="f1" aria-pressed="false" aria-label="置顶 File1" title="置顶"><svg data-icon="pin"></svg></button>'));
  assert.ok(!restRow.includes('tree-pin'));
  assert.equal(out.split('tree-pin" aria-hidden').length - 1, 1, 'exactly one pin marker in this branch');
});
