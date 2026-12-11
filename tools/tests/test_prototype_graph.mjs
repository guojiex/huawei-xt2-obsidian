/*
 * v2.4 + v2.13 知识图谱设计稿契约测试。
 *
 * v2.4 锁定：#graphPage 全屏视图、graphData 数据口径（当前库 / resolved 双链 / 去重去自环）、
 * 力导向布局与碰撞分离、graph-open 布局、URL 直达与状态持久化、CSS 只引用 token。
 * v2.13（三稿「沉浸星系」，2026-12-01）修订：
 * 1. 更名「知识图谱」+ 笔记栏「在图谱中查看」带中心打开；
 * 2. 单击选中（不离开）、双击 / 回车打开；详情卡只在选中时出现；
 * 3. 本篇视角 = BFS 深度 1/2 真裁剪并重排（不是镜头拉近）；
 * 4. 标题分级（度数前 ~35% 阈值 labelCut）、文件夹配色按序取 6 色不重复；
 * 5. 筛选（孤立笔记 / 文件夹图例）与查找（match 描边 + 回车选中第一个）；
 * 6. 面板收进「显示选项」（tools-open），缩略图单屏隐藏，镜头 1.15–1.45。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

// —— 源级结构断言 ——
test('graph page gains an immersive full-screen section with header, tabs, search and stage floats', () => {
  const section = html.match(/<section aria-labelledby="graphTitle"[^>]*>[\s\S]*?<\/section>/)[0];
  assert.match(section, /class="graph-page hidden" id="graphPage"/);
  assert.match(section, /id="closeGraph"/);
  assert.match(section, /id="graphTitle">知识图谱</);
  assert.match(section, /id="graphScope"/);
  assert.match(section, /id="graphGlobalTab"[^>]*>全库</);
  assert.match(section, /id="graphLocalTab"[^>]*>本篇</);
  assert.match(section, /id="graphSearch" type="search" placeholder="查找笔记"/);
  assert.match(section, /class="graph-canvas" id="graphCanvas"/);
  assert.match(section, /id="graphTools"[^>]*aria-controls="graphFilters graphLegend"/);
  assert.match(section, /id="graphFilters" aria-label="图谱筛选"/);
  assert.match(section, /data-graph-depth="1"/);
  assert.match(section, /data-graph-depth="2"/);
  // v2.37：三个开关由横排 chip 整改为竖排 Switch 行（对齐原生 OptionRow），input 保留原 id。
  assert.match(section, /<input type="checkbox" role="switch" id="graphOrphans" checked[^>]*>/);
  assert.match(section, /<label class="graph-option-row" for="graphOrphans"><span>孤立笔记<\/span>/);
  assert.match(section, /<input type="checkbox" role="switch" id="graphLabels"[^>]*>/);
  assert.match(section, /<label class="graph-option-row" for="graphLabels"><span>全部标题<\/span>/);
  assert.match(section, /<input type="checkbox" role="switch" id="graphCosmos" checked[^>]*>/, 'cosmos switch defaults on to match graphCosmos=true');
  assert.match(section, /<label class="graph-option-row" for="graphCosmos"[^>]*><span>星图外观<\/span>/);
  assert.doesNotMatch(section, /graph-sep/, 'v2.37 removes the vertical separator between chips');
  assert.doesNotMatch(section, /class="graph-chip/, 'v2.37 removes the horizontal chip buttons');
  assert.match(section, /class="graph-option-row graph-replay-row" id="graphReplay"/);
  assert.match(section, /id="graphLegend"[^>]*aria-label="按文件夹筛选"/);
  assert.match(section, /<p class="graph-legend-title">文件夹<\/p><div class="graph-legend-chips"><\/div>/, 'legend becomes its own card with a caption');
  assert.match(section, /id="graphMinimap"/);
  assert.match(section, /id="graphZoomIn"/);
  assert.match(section, /id="graphZoomOut"/);
  assert.match(section, /id="graphZoomLabel"/);
  assert.match(section, /id="graphFit"/);
  assert.match(section, /class="graph-inspector" id="graphInspector"[^>]*aria-live="polite"/);
});

test('mobile more menu gains a 知识图谱 entry after stats in the 应用 group', () => {
  assert.match(html, /id="mobileStatsMeta"><\/small><\/button>[\s\S]*?<button aria-controls="graphPage" id="mobileGraph" type="button">/);
  assert.match(html, /<span class="menu-label">知识图谱<\/span><\/button>/);
});

test('.window.graph-open hides sidebar/workspace like stats-open', () => {
  assert.match(html, /\.window\.graph-open>\.sidebar,\.window\.graph-open>\.workspace,\.window\.graph-open>\.split-control\{display:none!important\}/);
});

test('view=graph sets the direct-link flag and is consumed after openGraph is defined', () => {
  assert.match(html, /q\.get\('view'\)==='graph'\)window\.__initialViewGraph=true/);
  assert.match(html, /if\(window\.__initialViewGraph\)openGraph\(false\)/);
});

test('graph state is persisted and restored through the URL', () => {
  assert.match(html, /graphOpen\?'graph':settingsOpen\?'settings'/);
  assert.match(html, /if\(graphFocus==='local'\)put\('graphFocus','local'\)/);
  assert.match(html, /graphOpen=false;\$\('graphPage'\)\.classList\.add\('hidden'\);\$\('window'\)\.classList\.remove\('graph-open'\)/);
  assert.match(html, /graphFocus=params\.get\('graphFocus'\)==='local'\?'local':'global'/);
});

test('v2.4 CSS only references tokens, never scattered colors', () => {
  const start = html.indexOf('/* v2.4: relation graph */');
  assert.ok(start >= 0, 'v2.4 css block found');
  const end = html.indexOf('.stats-page{', start);
  assert.ok(end > start, 'v2.4 css block ends before stats-page');
  const css = html.slice(start, end);
  assert.ok(css.length > 200, 'v2.4 css block is substantial');
  assert.doesNotMatch(css, /#[0-9a-fA-F]{3,8}\b/, 'no raw hex colors');
  assert.doesNotMatch(css, /font-size:\s*\d+px/);
  assert.doesNotMatch(css, /:\s*(?:rgb|hsl)[a-z()0-9,\s%]/i, 'no raw color literals');
});

// —— 行为测试：最小 DOM 桩 + 真实原型代码 ——
function lineOf(prefix) {
  const at = html.indexOf(prefix);
  assert.ok(at >= 0, `prototype line found: ${prefix}`);
  const end = html.indexOf('\n', at);
  return html.slice(at, end);
}

function sliceFrom(prefix, endMarker) {
  const at = html.indexOf(prefix);
  assert.ok(at >= 0, `prototype block found: ${prefix}`);
  const end = html.indexOf(endMarker, at);
  assert.ok(end > at, `prototype block end found: ${endMarker}`);
  return html.slice(at, end);
}

function fixture(initial = {}) {
  const nodes = new Map();
  const get = (id) => {
    if (!nodes.has(id)) nodes.set(id, {
      id, innerHTML: '', textContent: '', value: '', open: false, disabled: false, dataset: {}, attrs: {}, style: {},
      classList: {
        values: new Set(),
        contains(k) { return this.values.has(k); },
        add(...ks) { ks.forEach((k) => this.values.add(k)); },
        remove(...ks) { ks.forEach((k) => this.values.delete(k)); },
        toggle(k, on) { const want = on === undefined ? !this.values.has(k) : !!on; if (want) this.values.add(k); else this.values.delete(k); return want; },
      },
      querySelectorAll() { return []; },
      // v2.37：renderGraphChrome 把文件夹按钮渲染进 .graph-legend-chips 子容器，桩返回带 innerHTML/querySelectorAll 的最小元素。
      querySelector() { return get('graphLegendChips'); },
      getAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null; },
      setAttribute(k, v) { this.attrs[k] = String(v); },
      focus() {},
      addEventListener() {},
    });
    return nodes.get(id);
  };
  const ctx = {
    $: get,
    esc: (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;'),
    notes: initial.notes ?? [
      { id: 'a', vault: 'local', folder: '', title: '笔记甲', text: '[[笔记乙]]', deleted: false },
      { id: 'b', vault: 'local', folder: '', title: '笔记乙', text: '[[笔记甲]]', deleted: false },
      { id: 'c', vault: 'local', folder: '', title: '笔记丙', text: '没有链接', deleted: false },
      { id: 'd', vault: 'other', folder: '', title: '他库笔记', text: '[[笔记甲]]', deleted: false },
    ],
    libraries: [{ id: 'local', name: '本地笔记', type: 'local', dir: 'vaults/local', files: 0 }],
    activeVault: 'local',
    current: 'a',
    graphFocus: 'global',
    syncUrl() {},
    selectNote(id) { ctx.selectedId = id; },
    closeGraph() { ctx.graphClosed = true; },
    activeNoteId() { return ctx.current; },
    // v2.13 renderGraph 链路需要的宿主桩：图例按钮枚举、飞行动画时钟与减少动态效果。
    document: { querySelectorAll: () => [], activeElement: null },
    performance: { now: () => 0 },
    matchMedia: () => ({ matches: true }),
  };
  ctx.currentNotes = () => ctx.notes.filter((n) => n.vault === ctx.activeVault && !n.deleted);
  const context = vm.createContext(ctx);
  const run = (s) => vm.runInContext(s, context);
  // 原型基础解析函数（单行 function 声明，逐行装载）。
  run(lineOf('function markdownBody('));
  run(lineOf('function markdownFence('));
  run(lineOf('function closesMarkdownFence('));
  run(lineOf('function isMarkdownEscaped('));
  run(lineOf('function wikiTargetsIn('));
  run(lineOf('function resolveWikiTarget('));
  // v2.4 + v2.13 graph 实现（graphData … wireGraphInteractions，注释块到 setGraphFocus 前）。
  run(sliceFrom('// v2.4: relation graph', '\nfunction setGraphFocus('));
  // 视角切换、带中心打开与开闭状态（openGraph 依赖 setGraphFocus 与 graphOpen 声明）。
  run(lineOf('function setGraphFocus('));
  run(lineOf('function openGraph('));
  run(lineOf('let graphOpen=false'));
  // 画布尺寸桩：布局与 fit 都按画布实际尺寸计算。
  const canvas = get('graphCanvas');
  canvas.getBoundingClientRect = () => ({ width: 800, height: 520, left: 0, top: 0, right: 800, bottom: 520 });
  return { get, run, context };
}

test('graphData builds current-vault nodes and deduped resolved edges', () => {
  const f = fixture();
  const d = f.run('graphData()');
  assert.deepEqual(d.nodes.map((n) => n.id).sort(), ['a', 'b', 'c'], 'excludes other-vault note d');
  assert.equal(d.edges.length, 1, 'a-b and b-a dedupe to one edge');
  assert.equal(d.edges[0].source, 'a');
  assert.equal(d.edges[0].target, 'b');
  const byId = new Map(d.nodes.map((n) => [n.id, n]));
  assert.equal(byId.get('a').degree, 1);
  assert.equal(byId.get('b').degree, 1);
  assert.equal(byId.get('c').degree, 0, 'orphan note has zero degree');
});

test('renderGraph renders nodes, edges, current and orphan states', () => {
  const f = fixture();
  f.run('renderGraph()');
  const out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('data-graph-note="a"'));
  assert.ok(out.includes('data-graph-note="b"'));
  assert.ok(out.includes('data-graph-note="c"'));
  assert.ok(!out.includes('data-graph-note="d"'), 'other-vault note excluded');
  // v2.32 星座稿：小库（≤40）星图外观下节点全显标题，主标题 hub / 次标题 minor 两级。
  assert.ok(out.includes('class="graph-node current labeled hub"'), 'current note highlighted and labeled as a hub');
  assert.ok(out.includes('class="graph-node labeled hub"'), 'linked note labeled as a hub');
  assert.match(out, /class="graph-node labeled minor orphan"[^>]* data-graph-note="c"/, 'orphan note keeps the orphan mark while gaining a minor title');
  assert.ok(out.includes('class="graph-core"'), 'cosmos node core rendered');
  assert.equal((out.match(/class="graph-edge/g) || []).length, 1, 'one edge rendered');
});

test('local focus keeps only the depth-D BFS neighborhood and its inner edges', () => {
  const f = fixture({
    notes: [
      { id: 'a', vault: 'local', folder: '', title: '笔记甲', text: '[[笔记乙]]', deleted: false },
      { id: 'b', vault: 'local', folder: '', title: '笔记乙', text: '[[笔记丙]]', deleted: false },
      { id: 'c', vault: 'local', folder: '', title: '笔记丙', text: '没有链接', deleted: false },
      { id: 'd', vault: 'other', folder: '', title: '他库笔记', text: '[[笔记甲]]', deleted: false },
    ],
  });
  f.run("graphFocus='local';graphCenter='a'");
  f.run('graphDepth=1;renderGraph()');
  let out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('data-graph-note="a"'));
  assert.ok(out.includes('data-graph-note="b"'), 'depth 1 keeps the direct neighbor');
  assert.ok(!out.includes('data-graph-note="c"'), 'depth 1 drops the 2-hop note');
  assert.equal((out.match(/class="graph-edge/g) || []).length, 1, 'depth 1 keeps only inner edges');
  f.run('graphDepth=2;renderGraph()');
  out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('data-graph-note="c"'), 'depth 2 reaches the 2-hop note');
  assert.equal((out.match(/class="graph-edge/g) || []).length, 2, 'depth 2 keeps both edges');
});

test('graphLayout clusters linked notes closer than unlinked notes', () => {
  const f = fixture();
  const r = f.run('(function(){const p=graphLayout(graphData(),640,440);const a=p.get("a"),b=p.get("b"),c=p.get("c");return {ab:Math.hypot(a.x-b.x,a.y-b.y),ac:Math.hypot(a.x-c.x,a.y-c.y),bc:Math.hypot(b.x-c.x,b.y-c.y)};})()');
  assert.ok(r.ab < r.ac, `linked a-b (${r.ab.toFixed(1)}) should be closer than a-c (${r.ac.toFixed(1)})`);
  assert.ok(r.ab < r.bc, `linked a-b (${r.ab.toFixed(1)}) should be closer than b-c (${r.bc.toFixed(1)})`);
});

test('renderGraph shows empty state when the vault has no notes', () => {
  const f = fixture({ notes: [] });
  f.run('renderGraph()');
  assert.ok(f.get('graphCanvas').innerHTML.includes('当前库暂无笔记'));
});

test('v2.32 small vaults (≤40 nodes) label every node, splitting hubs and minor titles', () => {
  const f = fixture({
    notes: [
      { id: 'a', vault: 'local', folder: '', title: '笔记甲', text: '[[笔记乙]] [[笔记丙]] [[笔记丁]]', deleted: false },
      { id: 'b', vault: 'local', folder: '', title: '笔记乙', text: '[[笔记丙]]', deleted: false },
      { id: 'c', vault: 'local', folder: '', title: '笔记丙', text: '没有链接', deleted: false },
      { id: 'd', vault: 'local', folder: '', title: '笔记丁', text: '没有链接', deleted: false },
      { id: 'e', vault: 'local', folder: '', title: '笔记戊', text: '没有链接', deleted: false },
    ],
  });
  f.run('renderGraph()');
  const out = f.get('graphCanvas').innerHTML;
  const cls = (id) => out.match(new RegExp(`<g class="([^"]*)"[^>]* data-graph-note="${id}"`))[1];
  // 星图外观 + 节点数 ≤40：v2.32 取消「只有前 35% 显标题」，全部节点 labeled；
  // 度数达到 labelCut 的为 hub 主标题，其余为 minor 次标题（孤立节点仍保留 orphan 标记）。
  assert.match(cls('a'), /labeled hub/, 'hub a keeps the primary title');
  assert.match(cls('b'), /labeled hub/, 'b keeps the primary title');
  assert.match(cls('c'), /labeled hub/, 'c reaches the degree cutoff and is a hub');
  assert.equal(cls('d'), 'graph-node labeled minor', 'low-degree d now shows a minor title');
  assert.equal(cls('e'), 'graph-node labeled minor orphan', 'orphan e shows a minor title and keeps the orphan mark');
  // 大库（>40）仍走 labelCut 前 35% 分级：阈值公式与全显上限保留在源码守卫中。
  assert.match(html, /GRAPH_ALL_TITLES_MAX=40/);
  assert.match(html, /labelCut=degs\[Math\.min\(degs\.length-1,Math\.max\(2,Math\.floor\(degs\.length\*0\.35\)\)\)\]\|\|0/);
});

test('v2.32 folder tones use the 7-tone palette in sorted folder order and only cycle after 7 folders', () => {
  const f = fixture({
    notes: ['a', 'b', 'c'].map((id, i) => ({ id, vault: 'local', folder: ['', '项目', '日记'][i], title: `笔记${id}`, text: '', deleted: false })),
  });
  f.run('renderGraph()');
  let tones = f.run('new Map(graphToneMap)');
  assert.equal(tones.size, 3, 'three distinct top folders');
  assert.equal(new Set(tones.values()).size, 3, 'three distinct tones, no repetition');
  const palette = f.run('GRAPH_TONES');
  for (const [folder, tone] of tones) assert.ok(palette.includes(tone), `${folder} uses a palette tone`);

  const many = fixture({
    notes: ['f1', 'f2', 'f3', 'f4', 'f5', 'f6', 'f7', 'f8'].map((id) => ({ id, vault: 'local', folder: id, title: `笔记${id}`, text: '', deleted: false })),
  });
  many.run('renderGraph()');
  tones = many.run('new Map(graphToneMap)');
  assert.equal(tones.size, 8);
  assert.equal(new Set([...tones.values()].slice(0, 7)).size, 7, 'first seven folders get seven different tones');
  assert.equal(tones.get('f8'), tones.get('f1'), 'the 8th folder wraps around to the first tone');
});

test('search dims non-matching nodes, Enter selects the first match', () => {
  const f = fixture();
  f.run("graphQuery='笔记乙';renderGraph()");
  const out = f.get('graphCanvas').innerHTML;
  const cls = (id) => out.match(new RegExp(`<g class="([^"]*)"[^>]* data-graph-note="${id}"`))[1];
  assert.match(cls('b'), /match/, 'matching node is marked');
  assert.doesNotMatch(cls('a'), /match/, 'non-matching node is not marked');
  assert.ok(f.get('graphCanvas').classList.contains('searching'), 'searching state dims the rest');
  assert.match(html, /\$\('graphSearch'\)\.addEventListener\('input',\(\)=>\{graphQuery=\$\('graphSearch'\)\.value;renderGraph\(\);\}\)/);
  assert.match(html, /graphSearch'\)\.addEventListener\('keydown',e=>\{if\(e\.key==='Enter'\)\{const hit=currentNotes\(\)\.find\(n=>graphQuery\.trim\(\)&&n\.title\.toLowerCase\(\)\.includes\(graphQuery\.trim\(\)\.toLowerCase\(\)\)\);if\(hit\)graphSelect\(hit\.id\)/);
});

test('folder and orphan filters narrow the canvas and empty-filter state shows', () => {
  const f = fixture();
  f.run("graphHiddenFolders.add('根目录');renderGraph()");
  assert.ok(f.get('graphCanvas').innerHTML.includes('没有符合筛选的笔记'), 'hiding the only folder empties the canvas');
  assert.match(html, /graphHiddenFolders\.has\(f\)\?graphHiddenFolders\.delete\(f\):graphHiddenFolders\.add\(f\);renderGraph\(\);/, 'legend chips toggle folder visibility');

  const f2 = fixture();
  f2.run('graphShowOrphans=false;renderGraph()');
  const out = f2.get('graphCanvas').innerHTML;
  assert.ok(!out.includes('data-graph-note="c"'), 'orphan note hidden when the switch is off');
  assert.ok(out.includes('data-graph-note="a"'), 'linked notes stay visible');
});

test('v2.40 filter-empty state offers a reset button that restores the canvas', () => {
  // 筛选致空：空态文案下出现重置按钮（库本身有笔记）。
  const f = fixture();
  f.run("graphHiddenFolders.add('根目录');renderGraph()");
  let out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('没有符合筛选的笔记'), 'filter-empty copy stays');
  assert.match(out, /class="graph-empty-reset" id="graph-filter-reset"/, 'reset button renders in the filter-empty state');
  assert.match(out, /onclick="graphResetFilters\(\)"/, 'reset button is wired to graphResetFilters');
  // 点按等价调用：清空隐藏、孤立复位、重渲染后节点恢复，按钮随空态消失。
  f.run('graphResetFilters()');
  out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('data-graph-note="a"'), 'reset restores hidden notes');
  assert.ok(!out.includes('graph-filter-reset'), 'reset button disappears once the canvas has nodes again');
  assert.equal(f.run('graphHiddenFolders.size'), 0, 'reset clears hidden folders');
  assert.equal(f.run('graphShowOrphans'), true, 'reset restores the orphan switch');

  // 库本身无笔记：只有文案，不出现按钮（没有可重置的筛选）。
  const empty = fixture({ notes: [] });
  empty.run('renderGraph()');
  const emptyOut = empty.get('graphCanvas').innerHTML;
  assert.ok(emptyOut.includes('当前库暂无笔记'));
  assert.ok(!emptyOut.includes('graph-filter-reset'), 'no reset button when the vault itself has no notes');

  // 源级契约：重置函数体与 CSS 只引用既有 token。
  assert.match(html, /function graphResetFilters\(\)\{graphHiddenFolders\.clear\(\);graphShowOrphans=true;renderGraph\(\);\}/);
  assert.match(html, /\.graph-empty-actions \.graph-empty-reset\{[^}]*var\(--pill\)[^}]*var\(--line\)[^}]*var\(--float\)[^}]*\}/);
});

test('v2.45：当前视图无可见节点即隐藏「全库 / 本篇」视角分段（空库与筛选致空同口径）', () => {
  // 源级契约：renderGraphChrome 保留全量 full 供文件夹图例枚举，显隐改由第二参可见节点数决定。
  assert.match(html, /id="graphTabs"/, '视角分段容器有稳定 id 供显隐控制');
  assert.match(html, /function renderGraphChrome\(full,visibleCount\)\{\$\('graphTabs'\)\.classList\.toggle\('hidden',visibleCount===0\);/);
  // 调用处传子集 d 的节点数（筛选 / 视角裁剪后的可见数），不是全量 full。
  assert.match(html, /renderGraphChrome\(full,d\.nodes\.length\)/);

  // 空库：可见数为 0，分段整体隐藏。
  const empty = fixture({ notes: [] });
  empty.run('renderGraph()');
  assert.ok(empty.get('graphTabs').classList.contains('hidden'), 'tabs hidden when the vault itself has no notes');

  // 正常库：分段显示。
  const normal = fixture();
  normal.run('renderGraph()');
  assert.ok(!normal.get('graphTabs').classList.contains('hidden'), 'tabs visible when the canvas has nodes');

  // 筛选致空：可见数同样为 0，分段也隐藏（用户 2026-12-11 拍板，与空库同口径）；
  // 文件夹图例仍按全量 full 枚举，用户可点回文件夹或用「重置显示筛选」恢复。
  const filtered = fixture();
  filtered.run("graphHiddenFolders.add('根目录');renderGraph()");
  assert.ok(filtered.get('graphCanvas').innerHTML.includes('没有符合筛选的笔记'));
  assert.ok(filtered.get('graphTabs').classList.contains('hidden'), 'tabs also hidden when filters empty the canvas');
  const legendChips = filtered.get('graphLegend').querySelector('.graph-legend-chips');
  assert.ok(legendChips && legendChips.innerHTML.includes('data-graph-folder="根目录"'),
    'legend keeps full-vault folder chips so the filter can be toggled back while tabs are hidden');
});

test('graph markup is focusable, labeled and wrapped in a pan/zoom viewport group', () => {
  const f = fixture();
  f.run('renderGraph()');
  const out = f.get('graphCanvas').innerHTML;
  assert.ok(out.includes('<g class="graph-view">'), 'canvas content sits inside the viewport group');
  assert.match(out, /tabindex="0" role="button" aria-label="笔记甲，根目录，1 条链接，当前笔记"/, 'nodes read out title, folder, link count and current state');
  assert.match(out, /aria-label="笔记丙，根目录，0 条链接"/, 'orphan node also reads out its stats');
  assert.match(out, /data-graph-source="a" data-graph-target="b"/, 'edges carry endpoint ids for live position sync');
});

test('graph interaction wiring and constants stay guarded in the source', () => {
  assert.match(html, /function wireGraphInteractions\(/);
  assert.match(html, /function graphRelax\(rounds,pinnedId\)/);
  assert.match(html, /function graphHighlight\(id\)/);
  assert.match(html, /canvas\.addEventListener\('wheel'/);
  assert.match(html, /\{passive:false\}\)/, 'wheel zoom must be able to preventDefault');
  assert.match(html, /Math\.min\(3,Math\.max\(0\.4,s\.view\.scale\*factor\)\)/, 'zoom clamped to 0.4–3');
  assert.match(html, /drag\.moved<8/, 'tap vs drag separated by a movement threshold');
  assert.match(html, /\.graph-canvas\{[^}]*cursor:grab/);
  assert.match(html, /\.graph-node\.focus-dim\{opacity:\.3\}/);
  assert.match(html, /\.graph-node\.near circle,\.graph-node:focus circle\{stroke-width:2\.5\}/);
  assert.match(html, /paint-order:stroke/, 'node labels carve a paper halo so edges pass underneath text');
  assert.match(html, /function graphRadii\(/, 'radius table shared by layout and rendering');
  assert.match(html, /const min=rad\.get\(nodes\[i\]\.id\)\+rad\.get\(nodes\[j\]\.id\)\+20/, 'collision keeps node clearance');
  // v2.32 星座稿守卫：色序在第 5 位插入 note/tip 青色混色，danger 后移到第 6 位（小库不再出现红色）。
  assert.match(html, /const GRAPH_TONES=\['var\(--cb-note\)','var\(--cb-tip\)','var\(--cb-warn\)','var\(--cb-purple\)','color-mix\(in srgb,var\(--cb-note\) 50%,var\(--cb-tip\)\)','var\(--cb-danger\)','var\(--cb-gray\)'\]/, 'folder palette is the v2.32 seven-tone set with cyan inserted before danger');
  assert.match(html, /function graphSelect\(id\)/, 'single click selects without leaving');
  assert.match(html, /function graphFlyTo\(id\)/);
  assert.match(html, /Math\.max\(1\.15,Math\.min\(1\.45,s\.view\.scale\)\)/, 'fly-to zoom stays within 1.15–1.45');
  assert.match(html, /\$\('graphTools'\)\.onclick=\(\)=>\{const open=\$\('graphBody'\)\.classList\.toggle\('tools-open'\)/, 'filters, legend and minimap collapse behind 显示选项');
  assert.match(html, /classList\.toggle\('has-sel',!!graphSelected\)/, 'inspector card only shows on selection');
  assert.match(html, /classList\.toggle\('cosmos-page',graphCosmos\)/, 'immersive dark page class follows the cosmos switch');
  assert.match(html, /function graphInspectorRoom\(W\)\{if\(graphCosmos&&!graphSelected\)return 0/, 'canvas takes the full width when nothing is selected');
  assert.match(html, /\.window\.phone \.graph-minimap\{display:none\}/, 'minimap hidden on single screen');
  assert.match(html, /\.cosmos:not\(\.has-sel\) \.graph-inspector\{display:none\}/);
});

test('graphLayout collision pass keeps dense graphs from overlapping', () => {
  const dense = ['a', 'b', 'c', 'd', 'e'].map((id) => ({ id, vault: 'local', folder: '', title: id.toUpperCase(), text: ['a', 'b', 'c', 'd', 'e'].filter((o) => o !== id).map((o) => `[[${o.toUpperCase()}]]`).join(' '), deleted: false }));
  const f = fixture({ notes: dense });
  const r = f.run('(function(){const d=graphData(),p=graphLayout(d,640,440),rad=graphRadii(d);let min=Infinity;for(let i=0;i<d.nodes.length;i++)for(let j=i+1;j<d.nodes.length;j++){const a=p.get(d.nodes[i].id),b=p.get(d.nodes[j].id);min=Math.min(min,Math.hypot(a.x-b.x,a.y-b.y)-rad.get(d.nodes[i].id)-rad.get(d.nodes[j].id));}return min;})()');
  assert.ok(r >= 19.5, `K5 layout keeps node clearance ≥ 20 (got ${r.toFixed(2)})`);
});

test('interactions: tap selects, drag moves, pan pans, wheel zooms, dblclick opens and resets', () => {
  const f = fixture();
  const canvas = f.get('graphCanvas');
  const listeners = {};
  const svgStub = {
    getScreenCTM() { return { inverse() { return { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }; } }; },
    setPointerCapture() {},
  };
  const viewGStub = { attrs: {}, setAttribute(k, v) { this.attrs[k] = v; } };
  canvas.querySelector = (sel) => sel === 'svg' ? svgStub : sel === '.graph-view' ? viewGStub : null;
  canvas.querySelectorAll = () => [];
  canvas.addEventListener = (k, fn) => { (listeners[k] ??= []).push(fn); };
  f.context.DOMPoint = class {
    constructor(x, y) { this.x = x; this.y = y; }
    matrixTransform(m) { return { x: this.x * m.a + m.e, y: this.y * m.d + m.f }; }
  };
  let selections = 0;
  let closes = 0;
  f.context.selectNote = () => { selections += 1; };
  f.context.closeGraph = () => { closes += 1; };

  f.run('renderGraph()');
  assert.ok(listeners['pointerdown'] && listeners['pointermove'] && listeners['pointerup'] && listeners['wheel'] && listeners['dblclick'], 'pointer, wheel and dblclick handlers bound');

  const nodeG = { dataset: { graphNote: 'a' } };
  const onNode = { target: { closest: (sel) => sel === '.graph-node' ? nodeG : null } };

  // 单击（位移小于阈值）只选中，不打开也不退出
  listeners['pointerdown'][0]({ ...onNode, clientX: 300, clientY: 200, pointerId: 1 });
  assert.equal(f.run('graphInteractions.drag.id'), 'a');
  listeners['pointerup'][0]({});
  assert.equal(f.run('graphSelected'), 'a', 'tap selects the node without leaving');
  assert.equal(selections, 0, 'tap must not open the note');
  assert.equal(closes, 0, 'tap must not exit the graph');

  // 双击节点直接打开笔记并退出图谱
  listeners['dblclick'][0]({ ...onNode });
  assert.equal(selections, 1, 'double click opens the note');
  assert.equal(closes, 1, 'double click exits the graph view');

  // 拖拽节点（位移超阈值）只挪位置，不触发选中
  f.run("graphSelected=''");
  listeners['pointerdown'][0]({ ...onNode, clientX: 300, clientY: 200, pointerId: 1 });
  const before = f.run('JSON.stringify(graphInteractions.pos.get("a"))');
  listeners['pointermove'][0]({ ...onNode, clientX: 420, clientY: 260, pointerId: 1 });
  const after = f.run('JSON.stringify(graphInteractions.pos.get("a"))');
  assert.notEqual(before, after, 'drag moves the node');
  listeners['pointerup'][0]({});
  assert.equal(f.run('graphSelected'), '', 'drag beyond threshold must not select');

  // 拖空白平移画布
  f.run('graphInteractions.view={x:0,y:0,scale:1}');
  const onBlank = { target: { closest: () => null } };
  listeners['pointerdown'][0]({ ...onBlank, clientX: 100, clientY: 100, pointerId: 1 });
  assert.ok(canvas.classList.contains('grabbing'), 'pan shows the grabbing cursor state');
  listeners['pointermove'][0]({ ...onBlank, clientX: 160, clientY: 140, pointerId: 1 });
  let view = f.run('graphInteractions.view');
  assert.equal(view.x, 60);
  assert.equal(view.y, 40);
  assert.match(viewGStub.attrs.transform, /translate\(60\.00,40\.00\) scale\(1\.0000\)/, 'viewport group transform follows the pan');
  listeners['pointerup'][0]({});
  assert.ok(!canvas.classList.contains('grabbing'));

  // 滚轮以光标为中心缩放，并夹在 0.4–3
  listeners['wheel'][0]({ deltaY: -100, clientX: 320, clientY: 220, preventDefault() {} });
  view = f.run('graphInteractions.view');
  assert.ok(Math.abs(view.scale - 1.161834) < 1e-3, 'wheel zooms toward the cursor');
  assert.ok(Math.abs(view.x - 17.923) < 0.05 && Math.abs(view.y - 10.87) < 0.05);
  for (let i = 0; i < 20; i++) listeners['wheel'][0]({ deltaY: -1000, clientX: 320, clientY: 220, preventDefault() {} });
  assert.equal(f.run('graphInteractions.view.scale'), 3, 'zoom clamps at 3x');

  // 双击空白复位视口
  listeners['dblclick'][0]({ target: { closest: () => null } });
  view = f.run('graphInteractions.view');
  assert.deepEqual({ x: view.x, y: view.y, scale: view.scale }, { x: 0, y: 0, scale: 1 }, 'double click resets the viewport');

  // 重绘只重建状态，不重复绑事件；视口在重绘间保留
  f.run('renderGraph()');
  assert.equal(listeners['pointerdown'].length, 1, 'listeners bind once per canvas');
  view = f.run('graphInteractions.view');
  assert.deepEqual({ x: view.x, y: view.y, scale: view.scale }, { x: 0, y: 0, scale: 1 }, 're-render preserves the viewport');
});

test('v2.24 zoom label tracks scale as a rounded percentage and tap resets to 100%', () => {
  // 源级结构与样式守卫
  assert.match(html, /id="graphZoomLabel"[^>]*>100%</, 'label renders between zoom buttons at 100%');
  assert.match(html, /\.graph-zoom-label\{[^}]*font-family:var\(--mono\)[^}]*font-size:var\(--caption\)/, 'label uses mono/caption tokens');
  assert.match(html, /function graphApplyView\(\)[\s\S]*?graphZoomLabel[\s\S]*?Math\.round\(s\.view\.scale\*100\)\+'%'/, 'graphApplyView updates the rounded percentage');
  assert.match(html, /\$\('graphZoomLabel'\)\.onclick=\(\)=>\{if\(graphInteractions&&graphInteractions\.view\.scale!==1\)graphZoomBy\(1\/graphInteractions\.view\.scale\);\}/,
    'tap label zooms back to 100% via the stage-center anchor and is idempotent at 100%');

  // 行为：桩环境真实执行 graphZoomBy / graphApplyView
  const f = fixture();
  const canvas = f.get('graphCanvas');
  const svgStub = {
    getScreenCTM() { return { inverse() { return { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }; } }; },
    setPointerCapture() {},
  };
  const viewGStub = { attrs: {}, setAttribute(k, v) { this.attrs[k] = v; } };
  canvas.querySelector = (sel) => sel === 'svg' ? svgStub : sel === '.graph-view' ? viewGStub : null;
  canvas.querySelectorAll = () => [];
  f.run('renderGraph()');
  f.run('wireGraphInteractions(graphData(),graphLayout(graphData(),800,520))');

  const label = f.get('graphZoomLabel');
  f.run('graphZoomBy(1.25)');
  assert.equal(f.run('graphInteractions.view.scale'), 1.25);
  assert.equal(label.textContent, '125%', 'label follows zoom to a rounded percentage');
  assert.match(label.attrs['aria-label'], /当前缩放 125%，点按回到 100%/);

  f.run('graphZoomBy(0.8)');
  assert.equal(label.textContent, '100%', '1.25 * 0.8 = 1 rounds back to 100%');

  // 点按读数：非 100% 时归 1（源码守卫已验证 onclick 走 graphZoomBy(1/scale)），
  // 且保留平移（只改缩放，区别于 graphFit 的全归零）。桩元素无 onclick setter，直接执行等价表达式。
  f.run('graphInteractions.view.x=60;graphInteractions.view.y=40;graphZoomBy(1.25)');
  const panBefore = { x: f.run('graphInteractions.view.x'), y: f.run('graphInteractions.view.y') };
  f.run('if(graphInteractions.view.scale!==1)graphZoomBy(1/graphInteractions.view.scale)');
  const view = f.run('graphInteractions.view');
  assert.ok(Math.abs(view.scale - 1) < 1e-9, 'tap restores scale to 1');
  assert.notDeepEqual({ x: view.x, y: view.y }, { x: 0, y: 0 }, 'tap keeps the pan offset');
  assert.ok(Math.abs(view.x - panBefore.x) > 1e-9 || Math.abs(view.y - panBefore.y) > 1e-9,
    'stage-center anchor recomputes pan to hold the world center while preserving viewpoint');
  assert.equal(label.textContent, '100%');

  // 100% 时点按幂等 no-op（条件 scale!==1 不成立，不触发缩放）
  const scaleBefore = f.run('graphInteractions.view.scale');
  f.run('if(graphInteractions.view.scale!==1)graphZoomBy(1/graphInteractions.view.scale)');
  assert.equal(f.run('graphInteractions.view.scale'), scaleBefore, 'idempotent at 100%');

  // 边界：夹在 0.4–3，读数对应 40% / 300%
  for (let i = 0; i < 20; i++) f.run('graphZoomBy(0.2)');
  assert.equal(f.run('graphInteractions.view.scale'), 0.4);
  assert.equal(label.textContent, '40%', 'lower clamp reads 40%');
  for (let i = 0; i < 20; i++) f.run('graphZoomBy(5)');
  assert.equal(f.run('graphInteractions.view.scale'), 3);
  assert.equal(label.textContent, '300%', 'upper clamp reads 300%');
});

test('note pane menus open the graph centered on that pane note', () => {
  assert.match(html, /<button id="leftBacklinks">查看反链<\/button><button id="leftGraph">在图谱中查看<\/button>/);
  assert.match(html, /<button id="rightBacklinks">查看反链<\/button><button id="rightGraph">在图谱中查看<\/button>/);
  assert.match(html, /\$\('leftGraph'\)\.onclick=\(\)=>\{\$\('leftMore'\)&&\(\$\('leftMore'\)\.open=false\);if\(current\)openGraph\(true,current\);\}/);
  assert.match(html, /\$\('rightGraph'\)\.onclick=\(\)=>\{\$\('rightMore'\)&&\(\$\('rightMore'\)\.open=false\);if\(reference\)openGraph\(true,reference\);\}/);
  assert.match(html, /function openGraph\(push=true,centerId\)\{if\(graphOpen\)return;graphSelected=centerId\|\|''/);
  assert.match(html, /if\(centerId\)\{graphCenter=centerId;graphFocus='local';\}/);

  const f = fixture();
  f.run("openGraph(false,'b')");
  assert.equal(f.run('graphSelected'), 'b', 'opens with the pane note pre-selected');
  assert.equal(f.run('graphFocus'), 'local', 'opens in 本篇 perspective');
  assert.equal(f.run('graphCenter'), 'b', 'the pane note is the BFS center');
  assert.equal(f.run('graphOpen'), true);
});

/* ------------------- v2.41 视角可发现性 + 单屏文件夹筛选（AU-01 / AU-02） ------------------- */

test('v2.41 AU-01：禁用「本篇」不使用 disabled 属性，改 aria-disabled + toast 引导', () => {
  // setGraphFocus 不再写 .disabled（禁用按钮浏览器不派发 click，toast 永远不触发）。
  assert.doesNotMatch(html, /\$\('graphLocalTab'\)\.disabled\s*=/,
    'graphLocalTab 不得再设置 disabled 属性（否则 click 被浏览器吞掉，无引导反馈）');
  assert.match(html, /\$\('graphLocalTab'\)\.setAttribute\('aria-disabled',String\(!activeNoteId\(\)&&!graphCenter\)\)/,
    '禁用语义改用 aria-disabled 表达');
  assert.match(html, /#graphLocalTab\[aria-disabled="true"\]\{opacity:\.45;cursor:default\}/,
    '禁用视觉由 aria-disabled CSS 提供（opacity/cursor，token 风格无散写色值）');
  // 点击接线：禁用态 toast 且不切换；启用态走 setGraphFocus。
  const bindMatch = html.match(/\$\('graphLocalTab'\)\.onclick=\(\)=>\{([\s\S]*?)\};\$\('graphPage'\)/);
  assert.ok(bindMatch, 'graphLocalTab onclick 接线存在');
  assert.match(bindMatch[1], /getAttribute\('aria-disabled'\)==='true'/, '点击先判 aria-disabled');
  assert.match(bindMatch[1], /toast\('请先打开一篇笔记，再查看以该笔记为中心的图谱',false\)/, '禁用态弹与原生同文案的引导 toast');

  // 行为：无中心笔记时 aria-disabled=true，点击处理器只 toast 不切视角。
  const f = fixture();
  f.context.toastCalls = [];
  f.context.toast = (text) => { f.context.toastCalls.push(text); };
  f.run("current='';graphCenter='';setGraphFocus('global',false)");
  assert.equal(f.get('graphLocalTab').getAttribute('aria-disabled'), 'true', '无当前笔记时标记禁用语义');
  // 处理器体含顶层 return，vm 里包成 IIFE 执行。
  f.run('(function(){' + bindMatch[1] + '})()');
  assert.equal(f.context.toastCalls.length, 1, '禁用态点击应触发一次 toast');
  assert.match(f.context.toastCalls[0], /请先打开一篇笔记/);
  assert.equal(f.run('graphFocus'), 'global', '禁用态点击不得切到 local');

  // 有当前笔记时 aria-disabled=false，同一点击表达式放行 setGraphFocus。
  f.run("current='a';setGraphFocus('global',false)");
  assert.equal(f.get('graphLocalTab').getAttribute('aria-disabled'), 'false', '有笔记时取消禁用语义');
  f.run('(function(){' + bindMatch[1] + '})()');
  assert.equal(f.run('graphFocus'), 'local', '启用态点击应切到 local 视角');
  assert.equal(f.context.toastCalls.length, 1, '启用态点击不弹 toast');
});

test('v2.41 AU-02：phone 态不再无条件隐藏文件夹图例，tools-open 时随筛选面板展开', () => {
  // 两条旧的 phone display:none 规则必须消失。
  assert.doesNotMatch(html, /\.window\.phone \.graph-legend\{display:none\}/,
    '旧的 phone 无条件隐藏图例规则应删除');
  assert.doesNotMatch(html, /\.window\.phone \.cosmos\.tools-open \.graph-legend\{display:none\}/,
    '旧的 phone 星图展开态隐藏图例规则应删除');
  // 星图（cosmos）显隐仍由既有规则接管：默认隐藏、tools-open 展开。
  assert.match(html, /\.cosmos \.graph-filters,\.cosmos \.graph-legend,\.cosmos \.graph-minimap\{display:none\}/,
    '星图外观下图例默认隐藏规则保留');
  assert.match(html, /\.cosmos\.tools-open \.graph-legend\{display:flex;/,
    '星图外观展开显示选项时图例 flex 可见');
  // phone 仅保留宽度约束，不再 display:none。
  assert.match(html, /\.window\.phone \.graph-legend\{max-width:calc\(100% - var\(--s16\) \* 1\.4\)\}/,
    'phone 图例保留窄屏 max-width 约束');
  // 简洁外观（非 cosmos）图例本就常显：graphLegend DOM 与 chips 渲染链不变
  // （v2.45：renderGraphChrome 增第二参 visibleCount 只管视角分段显隐，图例仍按全量 full 枚举）。
  assert.match(html, /id="graphLegend" role="group" aria-label="按文件夹筛选"/);
  assert.match(html, /function renderGraphChrome\(full,visibleCount\)\{[\s\S]*?data-graph-folder/);
});
