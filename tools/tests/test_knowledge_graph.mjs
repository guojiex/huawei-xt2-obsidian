/*
 * v2.13 知识图谱 —— 契约测试。
 *
 * 口径见 docs/releases/v2.13/需求文档.md（13.1–13.13；设计真源：原型三稿 13.19–13.22）。
 * 覆盖两层：
 *  1. 纯逻辑：KnowledgeGraphService —— 顶层文件夹排序取色（13.3）、本篇 BFS 深度裁剪 +
 *     文件夹隐藏 / 孤立开关（13.5 / 13.6）、标题分级阈值（13.3）、力导向布局确定性
 *     （同输入同输出）、视口拟合、边控制点、拖拽松弛钉住、摘要 / 字数（13.4）。
 *     Graph 常量与 noteDisplayNameOfPath 都直接从真实源码切片进 vm，不手抄数值（防漂移）。
 *  2. 源级断言：Index 接线（openKnowledgeGraph / returnFromGraph / GraphPane /
 *     graphEntryCenterPath / 双入口菜单行）、KnowledgeGraphPage entryCenterPath 分离
 *     （全库视角不预选中）、WikiLinkService.graphSnapshot 去重边 + \u0000 键 + 失败空快照、
 *     图谱红线（硬约束 16：不埋点不写日志 —— 两个新文件零 hilog）。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function runModule(code, globals = {}) {
  const context = vm.createContext(Object.assign({ module: { exports: {} }, console }, globals));
  vm.runInContext(code, context);
  return context.module.exports;
}

/* --- 真源切片：Space / Graph 常量（Tokens.ets）与显示名（NoteDisplayName.ets）--- */

const tokensSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));

// v2.35 35.6 起 Graph 类加载期引用 Space.s16（detailWideBottomGap），必须先切片 Space
// 并作为全局注入 Graph 的 vm；35.6 限高公式断言本身也需要 Space.s16 运行时值。
const spaceStart = tokensSource.indexOf('export class Space');
const spaceEnd = tokensSource.indexOf('}', spaceStart);
assert.ok(spaceStart >= 0 && spaceEnd > spaceStart, '找不到 Space 类体（Tokens.ets）');
const Space = runModule(transformSync(
  tokensSource.slice(spaceStart, spaceEnd + 1).replace('export class Space', 'class Space') +
  '\nmodule.exports = { Space };', { loader: 'ts', format: 'cjs' }).code).Space;

const graphStart = tokensSource.indexOf('export class Graph');
assert.ok(graphStart >= 0, '找不到 Graph 类体（Tokens.ets）');
const graphCode = transformSync(
  tokensSource.slice(graphStart).replace('export class Graph', 'class Graph') +
  '\nmodule.exports = { Graph };', { loader: 'ts', format: 'cjs' }).code;
const Graph = runModule(graphCode, { Space }).Graph;

const nameSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/NoteDisplayName.ets', import.meta.url));
const { noteDisplayNameOfPath } = runModule(transformSync(
  nameSource.replace(/^export /gm, '') +
  '\nmodule.exports = { noteDisplayNameOfPath };', { loader: 'ts', format: 'cjs' }).code);

/* --- 被测切片：KnowledgeGraphService（纯逻辑层，剥 import 后整体进 vm）--- */

const serviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/KnowledgeGraphService.ets', import.meta.url));
const KGS = runModule(transformSync(
  serviceSource.replace(/^import .*$/gm, '').replace('export class KnowledgeGraphService',
    'class KnowledgeGraphService') +
  '\nmodule.exports = { KnowledgeGraphService };', { loader: 'ts', format: 'cjs' }).code,
{ Graph: Graph, noteDisplayNameOfPath: noteDisplayNameOfPath }).KnowledgeGraphService;

/* --- 固定样本：三顶层文件夹（含根目录）+ 孤立节点 + 度数梯度 --- */

const FILES = [
  '项目/Alpha.md',
  '项目/Beta.md',
  '日记/2026-12-05.md',
  '日记/2026-12-04.md',
  'readme.md'
];
const EDGES = [
  { source: '项目/Alpha.md', target: '项目/Beta.md' },
  { source: '项目/Beta.md', target: '日记/2026-12-05.md' },
  { source: '日记/2026-12-05.md', target: 'readme.md' }
];

function filterOf(overrides) {
  return Object.assign({
    focus: 'global', centerPath: '', depth: 2, showOrphans: true, hiddenFolders: new Set()
  }, overrides);
}

function byPath(nodes) {
  const map = new Map();
  for (const node of nodes) {
    map.set(node.path, node);
  }
  return map;
}

/** vm realm 的数组 / 对象与主 realm 原型不同，deepEqual 判不等，先过 JSON 归一。 */
function plain(values) {
  return JSON.parse(JSON.stringify(values));
}

/* ------------------- 纯逻辑：buildData / 取色（13.3） ------------------- */

test('buildData：顶层文件夹按名排序依次取色，同组同色，超 7 色回绕（v2.35 35.4）', () => {
  const data = KGS.buildData(FILES, EDGES);
  const nodes = byPath(data.nodes);
  // 文件夹序：日(U+65E5) < 根(U+6839) < 项(U+9879) → 日记=0、根目录=1、项目=2。
  assert.equal(nodes.get('项目/Alpha.md').toneIndex, 2);
  assert.equal(nodes.get('日记/2026-12-04.md').toneIndex, 0);
  assert.equal(nodes.get('readme.md').toneIndex, 1);
  // 度数 = 去重无向边端点计数。
  assert.equal(nodes.get('项目/Alpha.md').degree, 1);
  assert.equal(nodes.get('项目/Beta.md').degree, 2);
  assert.equal(nodes.get('日记/2026-12-04.md').degree, 0);
  // 标题走显示名口径（剥 .md），目录字段为库根相对目录。
  assert.equal(nodes.get('项目/Alpha.md').title, 'Alpha');
  assert.equal(nodes.get('项目/Alpha.md').folder, '项目');
  assert.equal(nodes.get('项目/Alpha.md').topFolder, '项目');
  assert.equal(nodes.get('readme.md').folder, '');
  assert.equal(nodes.get('readme.md').topFolder, KGS.rootFolderLabel);
  // v2.35 35.4：toneCount=7，8 个不同顶层文件夹 → toneIndex 0–6 后回绕到 0。
  assert.equal(KGS.toneCount, 7);
  const wide = KGS.buildData(
    ['a/1.md', 'b/1.md', 'c/1.md', 'd/1.md', 'e/1.md', 'f/1.md', 'g/1.md', 'h/1.md'], []);
  const tones = wide.nodes.map((node) => node.toneIndex);
  assert.deepEqual(plain(tones), [0, 1, 2, 3, 4, 5, 6, 0]);
});

test('v2.35 35.4：7 色板新色序与混青常量（note→tip→warn→purple→青→danger→gray）', () => {
  assert.equal(Graph.toneCosmos.length, 7);
  assert.equal(Graph.tonePlain.length, 7);
  // 第 5 位（index 4）= note/tip 各 50% sRGB 混色，不新增色值。
  assert.equal(Graph.toneCosmos[4], '#68B6D0');
  assert.equal(Graph.tonePlain[4], '#13698E');
  // 红色后移到第 6 位（index 5）。
  assert.equal(Graph.toneCosmos[5], '#EF7A80');
  assert.equal(Graph.tonePlain[5], '#CF4048');
  // 首尾仍为 note / gray，色序 note→tip→warn→purple 不动。
  assert.equal(Graph.toneCosmos[0], '#5AA4FF');
  assert.equal(Graph.toneCosmos[3], '#A991F0');
  assert.equal(Graph.toneCosmos[6], '#9AA1AD');
  assert.equal(Graph.tonePlain[0], '#007DFF');
  assert.equal(Graph.tonePlain[6], '#7C8390');
});

test('topFolderOf / folderOf：根笔记归「根目录」，多级目录取首段 / 全路径', () => {
  assert.equal(KGS.topFolderOf('a/b/c.md'), 'a');
  assert.equal(KGS.topFolderOf('c.md'), KGS.rootFolderLabel);
  assert.equal(KGS.folderOf('a/b/c.md'), 'a/b');
  assert.equal(KGS.folderOf('c.md'), '');
});

test('hashOf：int32 回绕不抛错，同输入同输出（布局确定性前提）', () => {
  assert.equal(KGS.hashOf(''), 0);
  assert.equal(KGS.hashOf('a/b.md'), KGS.hashOf('a/b.md'));
  const wrapped = KGS.hashOf('x'.repeat(200));
  assert.ok(Number.isInteger(wrapped) && wrapped >= -2147483648 && wrapped <= 2147483647);
});

/* ------------------- 纯逻辑：subsetOf（13.5 / 13.6） ------------------- */

test('subsetOf：本篇 BFS 深度裁剪，只留两端都在内的边', () => {
  const data = KGS.buildData(FILES, EDGES);
  // 深度 1：Alpha + 直接邻居 Beta。
  const d1 = KGS.subsetOf(data, filterOf({ focus: 'local', centerPath: '项目/Alpha.md', depth: 1 }));
  assert.deepEqual(plain(d1.nodes.map((node) => node.path).sort()), ['项目/Alpha.md', '项目/Beta.md']);
  assert.equal(d1.edges.length, 1);
  // 深度 2：再纳入 Beta 的邻居 2026-12-05（readme 距 Alpha 3 跳，不含）。
  const d2 = KGS.subsetOf(data, filterOf({ focus: 'local', centerPath: '项目/Alpha.md', depth: 2 }));
  assert.equal(d2.nodes.length, 3);
  assert.equal(d2.edges.length, 2);
  // 深度 3：全链可达。
  const d3 = KGS.subsetOf(data, filterOf({ focus: 'local', centerPath: '项目/Alpha.md', depth: 3 }));
  assert.equal(d3.nodes.length, 4);
  assert.equal(d3.edges.length, 3);
  // 全局视角 + 保留孤立：不裁剪。
  const all = KGS.subsetOf(data, filterOf({}));
  assert.equal(all.nodes.length, 5);
  assert.equal(all.edges.length, 3);
});

test('subsetOf：孤立开关只砍度数 0 的节点，中心豁免（13.6）', () => {
  const data = KGS.buildData(FILES, EDGES);
  const noOrphans = KGS.subsetOf(data, filterOf({ showOrphans: false }));
  assert.deepEqual(plain(noOrphans.nodes.map((node) => node.path).sort()),
    ['readme.md', '日记/2026-12-05.md', '项目/Alpha.md', '项目/Beta.md']);
  // 中心是孤立节点时仍保留（本篇视角看单篇）。
  const loneCenter = KGS.subsetOf(data,
    filterOf({ focus: 'local', centerPath: '日记/2026-12-04.md', depth: 1, showOrphans: false }));
  assert.deepEqual(plain(loneCenter.nodes.map((node) => node.path)), ['日记/2026-12-04.md']);
});

test('subsetOf：隐藏顶层文件夹整组剔除，边随之裁掉', () => {
  const data = KGS.buildData(FILES, EDGES);
  const hidden = KGS.subsetOf(data, filterOf({ hiddenFolders: new Set(['项目']) }));
  assert.deepEqual(plain(hidden.nodes.map((node) => node.path).sort()),
    ['readme.md', '日记/2026-12-04.md', '日记/2026-12-05.md']);
  // Alpha–Beta 边两端都不在了；2026-12-05–readme 保留。
  assert.equal(hidden.edges.length, 1);
  assert.equal(hidden.edges[0].target, 'readme.md');
});

/* ------------------- 纯逻辑：isFilterEmptying（v2.40 40.1） ------------------- */

test('v2.40 isFilterEmptying：仅隐藏文件夹或关孤立才为真，视角参数不参与', () => {
  // 默认 filter：无显示筛选 → false。
  const baseline = filterOf({});
  assert.equal(KGS.isFilterEmptying(baseline), false);
  // 仅隐藏文件夹非空 → true。
  assert.equal(KGS.isFilterEmptying(filterOf({ hiddenFolders: new Set(['项目']) })), true);
  // 仅关闭孤立笔记 → true。
  assert.equal(KGS.isFilterEmptying(filterOf({ showOrphans: false })), true);
  // 两者叠加 → true。
  assert.equal(KGS.isFilterEmptying(
    filterOf({ showOrphans: false, hiddenFolders: new Set(['日记', '项目']) })), true);
  // 视角 / 深度 / 中心变化但显示筛选保持默认 → 仍 false。
  assert.equal(KGS.isFilterEmptying(
    filterOf({ focus: 'local', centerPath: '项目/Alpha.md', depth: 1 })), false);
  // 纯函数无副作用：输入集合与布尔不被修改。
  const folders = new Set(['项目']);
  const input = filterOf({ hiddenFolders: folders, showOrphans: false });
  KGS.isFilterEmptying(input);
  assert.equal(input.showOrphans, false);
  assert.deepEqual(plain(Array.from(input.hiddenFolders)), ['项目']);
});

/* ------------------- 纯逻辑：标题分级 / 半径 / 查找（13.3 / 13.20 / 13.6） ------------------- */

test('labelCutOf：度数降序取第 max(2, floor(N×35%)) 位，空集回 0', () => {
  const mk = (degrees) => degrees.map((degree, i) => ({ path: `n${i}.md`, title: `n${i}`,
    folder: '', topFolder: '根目录', degree, toneIndex: 0 }));
  // N=7：floor(7×0.35)=2 → 取第 3 大（降序 index 2）= 3。
  assert.equal(KGS.labelCutOf(mk([5, 4, 3, 2, 1, 1, 0])), 3);
  // 小库下限 2：N=3 全度数 1 → 取 index 2 → 1。
  assert.equal(KGS.labelCutOf(mk([1, 1, 1])), 1);
  assert.equal(KGS.labelCutOf(mk([])), 0);
  assert.equal(KGS.labelCutOf(mk([0, 0, 0, 0])), 0);
});

test('v2.35 35.2：showAllLabels 以 40 节点为界，isPrimaryLabel 复用 35% 分级', () => {
  const mk = (n) => Array.from({ length: n }, (_v, i) => ({ path: `n${i}.md`, title: `n${i}`,
    folder: '', topFolder: '根目录', degree: n - i, toneIndex: 0 }));
  assert.equal(KGS.showAllLabels(mk(0)), false);
  assert.equal(KGS.showAllLabels(mk(1)), true);
  assert.equal(KGS.showAllLabels(mk(Graph.labelAllNodeLimit)), true);
  assert.equal(KGS.showAllLabels(mk(Graph.labelAllNodeLimit + 1)), false);
  assert.equal(Graph.labelAllNodeLimit, 40);
  // 主 / 次判定与 labelCutOf 同口径：该样本降序 index 2 的度数为 5，degree≥5 为主标题。
  const nodes = mk(7);
  const cut = KGS.labelCutOf(nodes);
  assert.equal(cut, 5);
  assert.equal(KGS.isPrimaryLabel(nodes[0], cut), true);  // degree 7
  assert.equal(KGS.isPrimaryLabel(nodes[6], cut), false); // degree 1
  // 字号 / 字重 token：主 13px/600，次（星图）12px/500。
  assert.equal(Graph.labelPrimaryFont, 13);
  assert.equal(Graph.labelPrimaryWeight, 600);
  assert.equal(Graph.labelSecondaryFontCosmos, 12);
  assert.equal(Graph.labelSecondaryWeight, 500);
  assert.equal(Graph.labelSecondaryInkCosmos, '#9AA7C2');
});

test('v2.35 35.3：clusterLabelsOf 按顶层文件夹分群（质心横位 / 最高节点上 30vp），hitClusterLabel 胶囊命中', () => {
  const nodes = [
    { path: '项目/a.md', title: 'a', folder: '项目', topFolder: '项目', degree: 1, toneIndex: 0 },
    { path: '项目/b.md', title: 'b', folder: '项目', topFolder: '项目', degree: 1, toneIndex: 0 },
    { path: '日记/d.md', title: 'd', folder: '日记', topFolder: '日记', degree: 0, toneIndex: 1 },
    { path: 'r.md', title: 'r', folder: '', topFolder: KGS.rootFolderLabel, degree: 0, toneIndex: 2 },
  ];
  const points = new Map([
    ['项目/a.md', { x: 100, y: 200 }],
    ['项目/b.md', { x: 300, y: 100 }],
    ['日记/d.md', { x: 500, y: 400 }],
    ['r.md', { x: 50, y: 500 }],
  ]);
  const labels = KGS.clusterLabelsOf(nodes, points);
  const byFolder = new Map(labels.map((l) => [l.folder, l]));
  // 输出按文件夹名排序：日记 < 根目录 < 项目（vm 跨 realm 数组原型不同，逐项断言不用 deepEqual）。
  assert.equal(labels.length, 3);
  assert.equal(labels[0].folder, '日记');
  assert.equal(labels[1].folder, KGS.rootFolderLabel);
  assert.equal(labels[2].folder, '项目');
  const proj = byFolder.get('项目');
  assert.equal(proj.count, 2);
  assert.equal(proj.x, 200);                 // 质心 (100+300)/2
  assert.equal(proj.y, 100 - Graph.clusterLabelGapVp);  // 最高节点 y=100 上移 30
  assert.equal(proj.halfW, Graph.clusterHitW / 2);
  assert.equal(proj.halfH, Graph.clusterHitH / 2);
  // 单节点群：质心 = 自身 x。
  assert.equal(byFolder.get('日记').x, 500);
  assert.equal(byFolder.get('日记').count, 1);
  // 命中：胶囊内返回文件夹名，胶囊外返回空；反序遍历不影响单标签结果。
  assert.equal(KGS.hitClusterLabel(labels, 200, proj.y), '项目');
  assert.equal(KGS.hitClusterLabel(labels, 200 + proj.halfW, proj.y), '项目'); // 边界含等号
  assert.equal(KGS.hitClusterLabel(labels, 200 + proj.halfW + 1, proj.y), '');
  assert.equal(KGS.hitClusterLabel([], 0, 0), '');
  // 点坐标缺失的节点跳过但仍计篇数；整群无坐标则不入结果。
  const sparse = KGS.clusterLabelsOf(
    [{ path: '空群/x.md', title: 'x', folder: '空群', topFolder: '空群', degree: 0, toneIndex: 0 }],
    new Map());
  assert.equal(sparse.length, 0);
});

test('nodeRadius：星图 8–22 / 简洁 5–15 双档钳制（13.20）', () => {
  const mk = (degree) => ({ path: 'a.md', title: 'a', folder: '', topFolder: '根目录',
    degree, toneIndex: 0 });
  assert.equal(KGS.nodeRadius(mk(0), true), Graph.nodeRMin);
  assert.equal(KGS.nodeRadius(mk(100), true), Graph.nodeRMax);
  assert.equal(KGS.nodeRadius(mk(2), true), Graph.nodeRMin + 2 * Graph.nodeRGrowth);
  assert.equal(KGS.nodeRadius(mk(0), false), Graph.plainRMin);
  assert.equal(KGS.nodeRadius(mk(100), false), Graph.plainRMax);
});

test('matchesQuery：标题包含、大小写不敏感；空查询恒不命中', () => {
  const node = { path: '项目/Alpha.md', title: 'Alpha', folder: '项目',
    topFolder: '项目', degree: 0, toneIndex: 0 };
  assert.equal(KGS.matchesQuery(node, 'alp'), true);
  assert.equal(KGS.matchesQuery(node, 'ALPHA'), true);
  assert.equal(KGS.matchesQuery(node, '  '), false);
  assert.equal(KGS.matchesQuery(node, 'zzz'), false);
});

/* ------------------- 纯逻辑：详情 / 摘要 / 字数（13.4） ------------------- */

test('linksOf：出链 / 反链按方向分列，天然去重', () => {
  const data = KGS.buildData(FILES, EDGES);
  const links = KGS.linksOf(data, '日记/2026-12-05.md');
  assert.deepEqual(plain(links.out.map((item) => item.path)), ['readme.md']);
  assert.deepEqual(plain(links.back.map((item) => item.path)), ['项目/Beta.md']);
  assert.equal(links.out[0].title, 'readme');
});

test('neighborPathSets：35.5 热边方向分类的轻量邻接集合', () => {
  // 自定义边：A→B、B→A（双向）、A→C（两条同目标，验证 Set 去重）、D→A（反链）。
  const files = ['A.md', 'B.md', 'C.md', 'D.md'];
  const edges = [
    { source: 'A.md', target: 'B.md' },
    { source: 'B.md', target: 'A.md' },
    { source: 'A.md', target: 'C.md' },
    { source: 'A.md', target: 'C.md' },
    { source: 'D.md', target: 'A.md' }
  ];
  const data = KGS.buildData(files, edges);
  const sets = KGS.neighborPathSets(data, 'A.md');
  // 出链：B、C（C 两条边去重成一个路径）；反链：B、D；B 同时在两边 = 双向。
  assert.deepEqual(plain(Array.from(sets.outPaths).sort()), ['B.md', 'C.md']);
  assert.deepEqual(plain(Array.from(sets.backPaths).sort()), ['B.md', 'D.md']);
  assert.ok(sets.outPaths.has('B.md') && sets.backPaths.has('B.md'), 'B 应同时在出 / 反集合（双向）');
  // 孤立 / 不存在路径：两个空集合。
  const empty = KGS.neighborPathSets(data, 'C.md');
  assert.equal(empty.outPaths.size, 0);
  assert.equal(empty.backPaths.size, 1);
  assert.ok(empty.backPaths.has('A.md'));
  const missing = KGS.neighborPathSets(KGS.buildData([], []), 'x.md');
  assert.equal(missing.outPaths.size, 0);
  assert.equal(missing.backPaths.size, 0);
});

test('excerptOf：剥 frontmatter 与块级标记，压空白后截 90 字', () => {
  const raw = '---\ntitle: t\n---\n# 标题\n> 引用\n正文 `code` 与 ^block-id 标记\n继续';
  assert.equal(KGS.excerptOf(raw), '标题 引用 正文 code 与 标记 继续');
  const long = 'x'.repeat(200);
  assert.equal(KGS.excerptOf(long).length, Graph.excerptLen);
  // 无 frontmatter 时原样走替换链。
  assert.equal(KGS.excerptOf('# A\nB'), 'A B');
});

test('wordCountOf：去全部空白后的字符数', () => {
  assert.equal(KGS.wordCountOf('a b\nc\td'), 4);
  assert.equal(KGS.wordCountOf('   '), 0);
});

/* ------------------- 纯逻辑：布局 / 拟合 / 松弛 / 边控制点 ------------------- */

const LAYOUT_FILES = [];
for (let i = 0; i < 12; i++) {
  LAYOUT_FILES.push(`f${(i % 3)}/n${i}.md`);
}
const LAYOUT_EDGES = [];
for (let i = 0; i + 1 < LAYOUT_FILES.length; i++) {
  LAYOUT_EDGES.push({ source: LAYOUT_FILES[i], target: LAYOUT_FILES[i + 1] });
}
LAYOUT_EDGES.push({ source: LAYOUT_FILES[0], target: LAYOUT_FILES[11] });

test('layout：同输入同输出（确定性），每个节点都有坐标（13.10）', () => {
  const data = KGS.buildData(LAYOUT_FILES, LAYOUT_EDGES);
  const a = KGS.layout(data, 800, 600, true);
  const b = KGS.layout(data, 800, 600, true);
  assert.equal(a.size, LAYOUT_FILES.length);
  for (const path of LAYOUT_FILES) {
    const pa = a.get(path);
    const pb = b.get(path);
    assert.ok(pa, `缺坐标：${path}`);
    assert.equal(pa.x, pb.x);
    assert.equal(pa.y, pb.y);
    assert.ok(Number.isFinite(pa.x) && Number.isFinite(pa.y));
  }
  // 坐标随画布尺寸平移（同数据不同画布 → 中心不同）。
  const wide = KGS.layout(data, 1200, 600, true);
  assert.notEqual(wide.get(LAYOUT_FILES[0]).x, a.get(LAYOUT_FILES[0]).x);
});

test('layoutCoords：纯数组内核与 layout 坐标逐点等价（TaskPool DTO 边界）', () => {
  const data = KGS.buildData(LAYOUT_FILES, LAYOUT_EDGES);
  const nodeInputs = data.nodes.map((n) => ({ path: n.path, degree: n.degree, toneIndex: n.toneIndex }));
  const edgeInputs = data.edges.map((e) => ({ source: e.source, target: e.target }));
  const coords = KGS.layoutCoords(nodeInputs, edgeInputs, 800, 600, true);
  const viaLayout = KGS.layout(data, 800, 600, true);
  assert.equal(coords.length, LAYOUT_FILES.length);
  for (let i = 0; i < LAYOUT_FILES.length; i++) {
    const expected = viaLayout.get(LAYOUT_FILES[i]);
    assert.ok(Number.isFinite(coords[i].x) && Number.isFinite(coords[i].y), '坐标必须有限');
    assert.equal(coords[i].x, expected.x, `x 不一致：${LAYOUT_FILES[i]}`);
    assert.equal(coords[i].y, expected.y, `y 不一致：${LAYOUT_FILES[i]}`);
  }
  // 空输入安全空操作，不抛错（空库进图谱路径）。vm 跨上下文数组不做引用 deepEqual，只验长度。
  assert.equal(KGS.layoutCoords([], [], 800, 600, true).length, 0);
});

test('capGlobalData(data, cap)：超限按度数降序截前 cap 个 + 诱导子图边，未超限 / cap≤0 原样返回（2026-12-13 全库展示上限，验收反馈改显式 cap）', () => {
  // 200 节点星形：中心度 199、叶子度 1（同度按路径升序打破平级，确定性裁剪）。
  const files = [];
  for (let i = 0; i < 200; i++) {
    files.push(`c/n${String(i).padStart(3, '0')}.md`);
  }
  const starEdges = [];
  for (let i = 1; i < 200; i++) {
    starEdges.push({ source: files[0], target: files[i] });
  }
  const data = KGS.buildData(files, starEdges);
  assert.equal(data.nodes.length, 200);
  const capped = KGS.capGlobalData(data, 100);
  assert.equal(capped.nodes.length, 100, '超限必须截到显式传入的 cap');
  const keptPaths = new Set(capped.nodes.map((n) => n.path));
  assert.ok(keptPaths.has(files[0]), '最高度节点（中心）必须保留');
  assert.ok(!keptPaths.has(files[199]), '同度且路径排序最后的节点应被裁');
  // 度数门限：保留集最小度 ≥ 被裁集最大度。
  let keptMin = Infinity;
  for (const n of capped.nodes) {
    keptMin = Math.min(keptMin, n.degree);
  }
  let cutMax = -1;
  for (const n of data.nodes) {
    if (!keptPaths.has(n.path)) {
      cutMax = Math.max(cutMax, n.degree);
    }
  }
  assert.ok(keptMin >= cutMax, `度数门限破坏：保留最小 ${keptMin} < 裁掉最大 ${cutMax}`);
  // 边是诱导子图：两端都必须在保留集内。
  for (const e of capped.edges) {
    assert.ok(keptPaths.has(e.source) && keptPaths.has(e.target), '诱导子图边泄漏到被裁节点');
  }
  // 确定性：两次裁剪路径序列一致；入参不被修改。
  const again = KGS.capGlobalData(data, 100);
  assert.deepEqual(
    capped.nodes.map((n) => n.path),
    again.nodes.map((n) => n.path));
  assert.equal(data.nodes.length, 200, '入参 nodes 不得被就地修改');
  assert.equal(data.edges.length, 199, '入参 edges 不得被就地修改');
  // 未超限：原样返回同一引用（小库零开销）。
  const small = KGS.buildData(LAYOUT_FILES, LAYOUT_EDGES);
  assert.equal(KGS.capGlobalData(small, Graph.globalViewNodeCapMin), small);
  // cap ≤ 0 防御性原样返回（动态 cap 异常时不清空视图）。
  assert.equal(KGS.capGlobalData(data, 0), data);
});

test('dynamicGlobalCap：上限随舞台面积动态——单屏 16 / 全展开 44，clamp 到 [12, 64]（2026-12-13 验收反馈「无论单屏还是三屏都太多了」二次收紧）', () => {
  // XT2 实测舞台尺寸（vp）：首轮固定 150 → 动态 32/89 仍太密，二次验收拍板再砍半。
  assert.equal(KGS.dynamicGlobalCap(380, 689), 16, '单屏舞台（XT2 实测 380×689）应展示 16 个');
  assert.equal(KGS.dynamicGlobalCap(1061.333, 671), 44, '全展开舞台（XT2 实测 1061.333×671）应展示 44 个');
  // clamp：极小窗落地板、超大窗顶天花板。
  assert.equal(KGS.dynamicGlobalCap(100, 100), Graph.globalViewNodeCapMin, '极小舞台应落地板 12');
  assert.equal(KGS.dynamicGlobalCap(2000, 1200), Graph.globalViewNodeCap, '超大舞台应顶天花板 64');
  // 非法尺寸（≤0）：回落绝对上限，不清空视图。
  assert.equal(KGS.dynamicGlobalCap(0, 689), Graph.globalViewNodeCap);
  assert.equal(KGS.dynamicGlobalCap(380, 0), Graph.globalViewNodeCap);
  // token 锁定：密度预算 / 地板 / 天花板。
  assert.equal(Graph.globalViewNodeArea, 16000);
  assert.equal(Graph.globalViewNodeCapMin, 12);
  assert.equal(Graph.globalViewNodeCap, 64);
});

test('layoutCoords：大库（>bigGraphNodes）数值不爆炸——711 节点 2316 边全有限、几乎全不重叠、被硬夹紧（2026-12-13 全库同点修复）', () => {
  // 2026-12-13 XT2 真机事故复现场景：用户库 711 篇 / 2316 条链接，修复前布局坐标
  // 数值发散到 1e+37（6 节点粘死同点），fitToViewport 把爆炸坐标压回一点、
  // 全库 711 节点只剩 8 个位置。修复 = 大库分支螺旋初始化 + 单轮位移退火封顶 +
  // 坐标硬夹紧（详见 v2.53 需求文档 53.1）。
  const nodeInputs = [];
  for (let i = 0; i < 711; i++) {
    nodeInputs.push({ path: `vault/f${i % 5}/note_${i}.md`, degree: 0, toneIndex: i % 9 });
  }
  const edgeInputs = [];
  for (let i = 0; i < 2316; i++) {
    const a = i % 711;
    const b = (i * 7 + 3) % 711;
    if (a !== b) {
      edgeInputs.push({ source: nodeInputs[a].path, target: nodeInputs[b].path });
      nodeInputs[a].degree++;
      nodeInputs[b].degree++;
    }
  }
  const coords = KGS.layoutCoords(nodeInputs, edgeInputs, 1061, 671, true);
  assert.equal(coords.length, 711);
  const distinct = new Set();
  let minX = Infinity;
  let maxX = -Infinity;
  for (const c of coords) {
    assert.ok(Number.isFinite(c.x) && Number.isFinite(c.y), '坐标必须有限（数值爆炸回归）');
    distinct.add(`${c.x.toFixed(1)},${c.y.toFixed(1)}`);
    minX = Math.min(minX, c.x);
    maxX = Math.max(maxX, c.x);
  }
  assert.ok(distinct.size >= 700, `大库原始坐标应几乎全不重叠（实际 distinct=${distinct.size}/711）`);
  assert.ok(maxX - minX <= 4 * Math.max(1061, 671) + 1,
    `坐标必须被硬夹紧在舞台中心 ±2×舞台跨度内（实际 X 跨度=${maxX - minX}）`);
});

test('fitToViewport：就地改写，全部坐标落进 pad 留白后的可视区', () => {
  const data = KGS.buildData(LAYOUT_FILES, LAYOUT_EDGES);
  const points = KGS.layout(data, 800, 600, true);
  KGS.fitToViewport(points, data.nodes, 800, 600, true);
  for (const path of LAYOUT_FILES) {
    const p = points.get(path);
    assert.ok(p.x >= 80 - 1e-6 && p.x <= 720 + 1e-6, `x 越界：${path} ${p.x}`);
    assert.ok(p.y >= 104 - 1e-6 && p.y <= 600 - 84 + 1e-6, `y 越界：${path} ${p.y}`);
  }
  // 空集早退不抛错。
  KGS.fitToViewport(new Map(), [], 800, 600, true);
});

test('projectPoints：从全量布局投影子集坐标，复制不污染缓存，缺坐标回落中心', () => {
  const mkNode = (path) => ({ path, title: path, folder: '', topFolder: '根目录', degree: 0, toneIndex: 0 });
  const source = new Map([
    ['a.md', { x: 10, y: 20 }],
    ['b.md', { x: 30, y: 40 }],
    ['c.md', { x: 50, y: 60 }],
  ]);
  const nodes = [mkNode('a.md'), mkNode('b.md')];
  const projected = KGS.projectPoints(source, nodes, 400, 300);
  assert.equal(projected.size, 2);
  assert.deepEqual(plain(projected.get('a.md')), { x: 10, y: 20 });
  assert.deepEqual(plain(projected.get('b.md')), { x: 30, y: 40 });
  // 返回的是副本：改写投影结果不得反向污染缓存坐标。
  projected.get('a.md').x = 999;
  assert.equal(source.get('a.md').x, 10);
  // 缺坐标（防御）回落到给定舞台中心，不产生 undefined。
  const missing = KGS.projectPoints(source, [mkNode('zzz.md')], 400, 300);
  assert.deepEqual(plain(missing.get('zzz.md')), { x: 400, y: 300 });
  // 空子集安全空操作。
  assert.equal(KGS.projectPoints(source, [], 400, 300).size, 0);
});

test('edgeControlPoint：中点垂直偏移 0.05×边长（封顶 30px），方向由边键哈希奇偶决定', () => {
  const even = KGS.edgeControlPoint(0, 0, 100, 0, 'even-key');
  const odd = KGS.edgeControlPoint(0, 0, 100, 0, 'odd-key');
  // 水平边：控制点 x=中点 50，y=±min(0.05×100, 30)=±5；两条不同键至少一条非零且方向由哈希奇偶定。
  assert.equal(even[0], 50);
  assert.equal(odd[0], 50);
  assert.ok(Math.abs(even[1]) === 5 || Math.abs(odd[1]) === 5);
  const sign = (KGS.hashOf('even-key') & 1) === 1 ? 5 : -5;
  assert.equal(even[1], sign);
  // 长边封顶：2000px 水平边偏移 = min(0.05×2000, 30) = 30，不再随边长放大。
  const longEven = KGS.edgeControlPoint(0, 0, 2000, 0, 'even-key');
  const longOdd = KGS.edgeControlPoint(0, 0, 2000, 0, 'odd-key');
  assert.equal(Math.abs(longEven[1]), 30);
  assert.equal(Math.abs(longOdd[1]), 30);
  // 零长边退化为中点。
  const zero = KGS.edgeControlPoint(40, 40, 40, 40, 'k');
  assert.equal(zero[0], 40);
  assert.equal(zero[1], 40);
});

test('relax：钉住节点位置不动，其余节点就地松弛', () => {
  const data = KGS.buildData(LAYOUT_FILES, LAYOUT_EDGES);
  const points = KGS.layout(data, 800, 600, true);
  KGS.fitToViewport(points, data.nodes, 800, 600, true);
  const pinned = LAYOUT_FILES[5];
  const before = { x: points.get(pinned).x, y: points.get(pinned).y };
  KGS.relax(points, data, 800, 600, true, 3, pinned);
  const after = points.get(pinned);
  assert.equal(after.x, before.x);
  assert.equal(after.y, before.y);
  // 未钉住的节点仍留在图内（有限坐标）。
  for (const path of LAYOUT_FILES) {
    const p = points.get(path);
    assert.ok(Number.isFinite(p.x) && Number.isFinite(p.y));
  }
});

test('空库与空边：buildData / layout / subsetOf 全部安全空操作', () => {
  const empty = KGS.buildData([], []);
  assert.equal(empty.nodes.length, 0);
  assert.equal(empty.edges.length, 0);
  assert.equal(KGS.layout(empty, 800, 600, true).size, 0);
  const sub = KGS.subsetOf(empty, filterOf({ focus: 'local', centerPath: 'x.md', depth: 2 }));
  assert.equal(sub.nodes.length, 0);
  assert.deepEqual(plain(KGS.linksOf(empty, 'x.md')), { out: [], back: [] });
});

/* ------------------- 源级断言：Index 接线与页面 / 数据源 ------------------- */

const indexSource = readSourceFile(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const workspaceMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const paneMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));
const pageSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/KnowledgeGraphPage.ets', import.meta.url));
const wikiSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/WikiLinkService.ets', import.meta.url));
const taskSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/KnowledgeGraphLayoutTask.ets', import.meta.url));
const serviceText = serviceSource;

test('源级：Index 双入口接线（应用组全库视角 + 笔记组本篇视角）', () => {
  // 应用组：openKnowledgeGraph('')；笔记组：传当前笔记路径。
  assert.ok(indexSource.includes("void this.openKnowledgeGraph('')"), '应用组入口缺失');
  assert.ok(indexSource.includes('void this.openKnowledgeGraph(this.activeFilePath())'),
    '笔记组入口缺失');
  // topView 分发 + 返回链路。
  assert.ok(indexSource.includes("} else if (this.topView === 'graph') { this.returnFromGraph(); }")
    || (indexSource.includes("} else if (this.topView === 'graph') {")
      && indexSource.includes('this.returnFromGraph();')), 'leaveSecondaryView 图谱分支缺失');
  assert.ok(indexSource.includes('this.GraphPane()'), 'build 分发缺 GraphPane');
  assert.ok(indexSource.includes('entryCenterPath: this.graphEntryCenterPath'),
    '入口中心笔记未传入页面');
  // 进入前冲刷未落盘编辑（图谱读盘需要最新内容）。
  assert.ok(indexSource.includes('private async openKnowledgeGraph'),
    'openKnowledgeGraph 方法缺失');
  // v2.13 缺陷修复（2026-12-06）：打开笔记必须同时退出图谱全屏页（13.4「双击 / 打开笔记 = 直接打开并退出图谱」）。
  assert.ok(/onOpenNote: \(path: string\): void => \{[\s\S]*?this\.onSelectFile\(path, this\.activePane, true\);[\s\S]*?this\.returnFromGraph\(\);/.test(indexSource),
    'GraphPane onOpenNote 必须先选中文件再 returnFromGraph 退出图谱（首版漏切 topView 致点了没反应）');
});

test('源级：KnowledgeGraphPage 入口中心与当前笔记环分离（全库视角不预选中）', () => {
  assert.ok(pageSource.includes('@Prop entryCenterPath'), 'entryCenterPath 属性缺失');
  assert.ok(pageSource.includes('this.entryCenterPath'), 'aboutToAppear 未消费入口中心');
});

test('源级：WikiLinkService.graphSnapshot 去重无向边 + \\u0000 键 + 失败空快照', () => {
  assert.ok(wikiSource.includes('static graphSnapshot'), 'graphSnapshot 缺失');
  assert.ok(wikiSource.includes('\\u0000'), '边去重键必须用 \\u0000 转义文本（NUL 字节事故）');
  assert.ok(wikiSource.includes('failed: true'), '失败分支缺 failed 空快照');
});

test('源级：图谱红线 —— 服务层与页面零 hilog / 零埋点（硬约束 16）', () => {
  assert.ok(!serviceText.includes('hilog'), '纯逻辑层不得写日志');
  assert.ok(!pageSource.includes('hilog'), '图谱页面不得写日志');
  assert.ok(!pageSource.includes('hiAppEvent'), '图谱页面不得埋点');
});

/* ------------------- 源级断言：验收反馈修复（2026-12-05 第二轮） ------------------- */

test('源级：graph_* 8 位色值必须是 ARGB 字节序（黄色按钮事故防回归）', () => {
  const colorJson = readSourceFile(
    new URL('../../entry/src/main/resources/base/element/color.json', import.meta.url));
  // ArkUI 资源色是 #AARRGGBB；误用 Web 的 #RRGGBBAA 会把 graph_line 解析成不透明亮黄 #FFFF1F。
  assert.ok(colorJson.includes('"value": "#A6FFFFFF"'), 'graph_star 应为白 65%（ARGB 序）');
  assert.ok(colorJson.includes('"value": "#1FFFFFFF"'), 'graph_line 应为白 12%（ARGB 序）');
  assert.ok(colorJson.includes('"value": "#B80B1230"'), 'graph_float 应为深空蓝 72%（ARGB 序）');
  assert.ok(!colorJson.includes('#FFFFFF1F') && !colorJson.includes('#0B1230B8'),
    '不得残留 Web 字节序的 graph_* 色值');
});

test('源级：图谱默认外观跟随系统主题（浅色→简洁，深色→星图）', () => {
  assert.ok(pageSource.includes("AppStorage.get<string>('appTheme') === 'dark'"),
    'cosmos 默认值应读 AppStorage appTheme（EntryAbility 发布的 light/dark）');
});

test('源级：空双链库隐藏图谱入口（hasLinks + 两处入口闸门）', () => {
  assert.ok(wikiSource.includes('static hasLinks'), 'WikiLinkService.hasLinks 缺失');
  assert.ok(indexSource.includes('private scheduleWikiLinkPresenceRefresh'),
    '空闲复查双链存在性的调度方法缺失');
  // v2.73：两处菜单入口随菜单族下沉，闸门迁到 WorkspaceMoreMenu 的 hasWikiLinks @Prop；
  // Index 计算 hasWikiLinks: this.vaultHasWikiLinks 传下去，Pane menu 同样接该闸门。
  assert.ok((workspaceMenuSource.match(/if \(this\.hasWikiLinks\) \{/g) || []).length >= 2,
    '「在图谱中查看」与「知识图谱」两处菜单入口必须由 hasWikiLinks 闸门');
  assert.match(workspaceMenuSource, /@Prop hasWikiLinks: boolean = false;/);
  assert.match(indexSource, /hasWikiLinks: this\.vaultHasWikiLinks,/);
  assert.match(paneMenuSource, /if \(this\.hasWikiLinks\) \{/);
});

/* ------------------- 动效纯逻辑：缓动曲线（13.13 / 13.14） ------------------- */

test('cubicBezierAt：端点 0/1，中段连续，popEase 过冲 > 1 后回落（原型 1:1）', () => {
  assert.equal(KGS.cubicBezierAt(0.2, 1.5, 0.4, 1, 0), 0);
  assert.equal(KGS.cubicBezierAt(0.2, 1.5, 0.4, 1, 1), 1);
  // 钳制：越界入参安全。
  assert.equal(KGS.cubicBezierAt(0.2, 1.5, 0.4, 1, -0.5), 0);
  assert.equal(KGS.cubicBezierAt(0.2, 1.5, 0.4, 1, 1.5), 1);
  // pop 曲线中段过冲超过 1（cubic-bezier(.2,1.5,.4,1) 的定义行为）。
  let peak = 0;
  for (let i = 1; i < 100; i++) {
    const v = KGS.popEaseAt(i / 100);
    assert.ok(v >= -1e-9, 'pop 缓动不得为负');
    peak = Math.max(peak, v);
  }
  assert.ok(peak > 1.02 && peak < 1.3, `pop 过冲异常：${peak}`);
  assert.ok(KGS.popEaseAt(0.999) < 1.001, 'pop 结尾应回落到 1');
  // easeOut 单调不减。
  let prev = -1;
  for (let i = 0; i <= 100; i++) {
    const v = KGS.easeOutAt(i / 100);
    assert.ok(v >= prev - 1e-9, 'easeOut 必须单调不减');
    prev = v;
  }
  assert.equal(KGS.easeOutAt(1), 1);
});

test('flyEaseAt：e = 1-(1-k)³，0.5 → 0.875，端点 0/1', () => {
  assert.equal(KGS.flyEaseAt(0), 0);
  assert.equal(KGS.flyEaseAt(1), 1);
  assert.equal(KGS.flyEaseAt(0.5), 0.875);
  assert.ok(KGS.flyEaseAt(0.25) > 0.25 && KGS.flyEaseAt(0.25) < KGS.flyEaseAt(0.5),
    '飞行缓动应先快后慢');
});

test('quadPointAt：端点重合、k=0.5 落中点、越界钳制', () => {
  assert.equal(KGS.quadPointAt(0, 0, 50, 100, 100, 0, 0)[0], 0);
  assert.equal(KGS.quadPointAt(0, 0, 50, 100, 100, 0, 1)[0], 100);
  // 对称控制点：k=0.5 恰为折半混合（x=50，y=50）。
  assert.equal(KGS.quadPointAt(0, 0, 50, 100, 100, 0, 0.5)[0], 50);
  assert.equal(KGS.quadPointAt(0, 0, 50, 100, 100, 0, 0.5)[1], 50);
  assert.equal(KGS.quadPointAt(0, 0, 50, 100, 100, 0, 2)[0], 100);
});

/* ------------------- 动效纯逻辑：入场 / 回放编排（13.13 / 13.15） ------------------- */

test('introDelaysOf：距舞台中心升序 × 34ms 错峰，无坐标排最后', () => {
  const mk = (path, x, y) => ({ path, x, y });
  const points = new Map([
    ['a.md', mk('a.md', 400, 300)], // 舞台正中心 → rank 0
    ['b.md', mk('b.md', 500, 300)], // 距中心 100
    ['c.md', mk('c.md', 300, 300)], // 距中心 100（与 b 平手按路径 c > b）
    ['d.md', mk('d.md', 0, 0)]
  ]);
  const nodes = ['d.md', 'c.md', 'a.md', 'b.md'].map((p) => ({ path: p, title: p }));
  const delays = KGS.introDelaysOf(points, nodes, 800, 600);
  assert.equal(delays.get('a.md'), 0);
  assert.equal(delays.get('b.md'), Graph.introStaggerMs);
  assert.equal(delays.get('c.md'), Graph.introStaggerMs * 2);
  assert.equal(delays.get('d.md'), Graph.introStaggerMs * 3);
  assert.equal(Graph.introStaggerMs, 34);
});

test('replayDelaysOf：mtime 升序 × 170ms，缺时间排最后、路径字典序决平手', () => {
  const nodes = ['z.md', 'm.md', 'a.md', 'n.md'].map((p) => ({ path: p, title: p }));
  const mtimes = new Map([['m.md', 200], ['a.md', 100], ['n.md', 150]]);
  const delays = KGS.replayDelaysOf(nodes, mtimes);
  assert.equal(delays.get('a.md'), 0);
  assert.equal(delays.get('n.md'), Graph.replayStaggerMs);
  assert.equal(delays.get('m.md'), Graph.replayStaggerMs * 2);
  assert.equal(delays.get('z.md'), Graph.replayStaggerMs * 3);
  assert.equal(Graph.replayStaggerMs, 170);
  // 两个缺时间节点按路径字典序，保证确定性。
  const ties = KGS.replayDelaysOf(
    [{ path: 'y.md' }, { path: 'x.md' }], new Map());
  assert.equal(ties.get('x.md'), 0);
  assert.equal(ties.get('y.md'), Graph.replayStaggerMs);
});

test('buildData：mtimes 透传进 GraphData，缺省为空 Map（13.15 数据链）', () => {
  const mtimes = new Map([['项目/Alpha.md', 12345]]);
  const data = KGS.buildData(FILES, EDGES, mtimes);
  assert.equal(data.mtimes.get('项目/Alpha.md'), 12345);
  assert.equal(data.mtimes.has('readme.md'), false);
  // subsetOf 保留 mtimes 引用（回放视角下仍可读时间）。
  const sub = KGS.subsetOf(data, filterOf({ focus: 'local', centerPath: '项目/Alpha.md', depth: 1 }));
  assert.equal(sub.mtimes.get('项目/Alpha.md'), 12345);
  const bare = KGS.buildData(FILES, EDGES);
  assert.equal(bare.mtimes.size, 0);
});

test('Graph 动效常量切片：与原型数值一致（防漂移）', () => {
  assert.equal(Graph.introNodeDurMs, 750);
  assert.equal(Graph.introEdgeDurMs, 900);
  assert.equal(Graph.introEdgeExtraMs, 120);
  assert.equal(Graph.introLabelDelayMs, 300);
  assert.equal(Graph.introLabelDurMs, 500);
  assert.equal(Graph.flyDurMs, 560);
  assert.equal(Graph.flowPeriodMs, 1400);
  assert.equal(Graph.flowDashOn, 0.03);
  assert.equal(Graph.flowDashOff, 0.022);
  assert.equal(Graph.flowOffset, 0.052);
  assert.equal(Graph.flowWidthPlain, 2);
  assert.equal(Graph.flowWidthCosmos, 2.2);
  assert.equal(Graph.flowInkPlain, '#007DFF');
  // v2.35 35.5 链接方向（原型 .graph-edge.hot.out/.back/.both，v4 段）。
  assert.equal(Graph.dirFlowPeriodMs, 1200);
  assert.equal(Graph.dirOutWidth, 2.4);
  assert.equal(Graph.dirOutDashOn, 0.05);
  assert.equal(Graph.dirOutDashOff, 0.012);
  assert.equal(Graph.dirOutOffset, 0.062);
  assert.equal(Graph.dirBackWidth, 2.6);
  assert.equal(Graph.dirBackDashOn, 0.001);
  assert.equal(Graph.dirBackDashOff, 0.03);
  assert.equal(Graph.dirBackOffset, 0.031);
  assert.equal(Graph.dirBackAlpha, 0.8);
  assert.equal(Graph.pulsePeriodMs, 2400);
  assert.equal(Graph.pulseScaleFrom, 0.85);
  assert.equal(Graph.pulseScaleTo, 1.7);
  assert.equal(Graph.pulseAlphaFrom, 0.8);
  assert.equal(Graph.pulseLoopCount, 3);
  assert.equal(Graph.replayEdgeExtraMs, 60);
  assert.equal(Graph.replayEndHoldMs, 1800);
  assert.equal(Graph.animFrameMs, 16);
});

/* ------------------- 源级断言：动效接线（13.13 / 13.14 / 13.15） ------------------- */

test('源级：页面动效状态机 —— 16ms 帧驱动 + 生命周期清理', () => {
  assert.ok(pageSource.includes('@Prop reduceMotion'), 'reduceMotion 属性缺失');
  assert.ok(pageSource.includes('setInterval'), '帧驱动 setInterval 缺失');
  assert.ok(pageSource.includes('clearInterval'), 'clearInterval 缺失');
  assert.ok(pageSource.includes('aboutToDisappear'), 'aboutToDisappear 缺失');
  assert.ok(pageSource.includes('this.stopTicker();'), 'aboutToDisappear 未停帧驱动');
  assert.ok(pageSource.includes('private animTick()'), 'animTick 缺失');
});

test('源级：applyFilters(intro) —— 入场只在该播的时机播', () => {
  // 打开（aboutToAppear）/ 切视角 / 切深度 → true；外观与筛选开关 → false。
  assert.ok(pageSource.includes('private async applyFilters(intro: boolean)'), '签名未带 intro 参数');
  assert.ok(pageSource.includes('this.applyFilters(!this.introPlayed)'), 'onStageArea 未用 introPlayed 闸门');
  assert.ok(pageSource.includes('this.applyFilters(false)'), '筛选 / 外观开关应传 false');
});

test('源级：冻屏修复 —— 布局走 TaskPool 子线程 + 大库迭代收敛（2026-12-06 THREAD_BLOCK_6S）', () => {
  // 进入图谱页时主线程 vSyncTask 曾被同步 layout 占满 7s+ 触发冻屏；
  // 修复 = 布局移出主线程（TaskPool）+ 节点超阈值时收敛迭代轮数。
  assert.ok(pageSource.includes('await computeGraphLayoutAsync('), '布局未走 TaskPool 异步');
  assert.ok(pageSource.includes('this.layoutSeq'), '异步布局竞态闸门缺失（只采纳最新结果）');
  assert.ok(!pageSource.includes('KnowledgeGraphService.layout(view'), '页面不得再同步调用 layout');
  assert.ok(serviceText.includes('Graph.bigGraphIterations'), '大库迭代未收敛');
});

test('源级：全库 filter 复用全量布局缓存，不再每次重跑 O(n²) 布局（2026-12-07 卡顿修复）', () => {
  // 背景：全库视角点文件夹图例 / 孤立开关 / 星图外观都重跑一整遍力导向布局，
  // 且每次向 TaskPool 派发不可取消的重型任务，连点即任务堆积、表现为一直刷新卡住。
  // 修复 = 全量布局只算一次缓存（globalLayout）+ 在途 Promise 去重（globalLayoutInFlight），
  // global 筛选只 projectPoints 投影缓存坐标 + fitToViewport（O(n)）；本篇真裁剪才重新布局。
  assert.ok(pageSource.includes('private globalLayout: Map<string, GraphPoint> | null = null;'),
    '全库全量布局缓存字段缺失');
  assert.ok(pageSource.includes('private globalLayoutInFlight: Promise<Map<string, GraphPoint>> | null = null;'),
    '在途布局去重字段缺失');
  assert.ok(pageSource.includes('private async resolveGlobalLayout(source: GraphData, cap: number)'),
    '全量布局缓存 / 去重解析方法缺失（须带 cap 缓存键）');
  // 2026-12-13 全库展示上限：缓存布局的入参从全量 full 改为裁剪后的 layoutSource
  // （先 capGlobalData 再筛），保证布局与视图同源——projectPoints 不 miss；
  // 验收反馈改动态上限后 cap 本身也是缓存键——折叠 / 展开切换必须重排。
  assert.ok(/if \(this\.viewFocus === 'global'\) \{[\s\S]*?this\.resolveGlobalLayout\(layoutSource, globalCap\)/.test(pageSource),
    '全库视角必须经 resolveGlobalLayout 复用缓存，而非重新布局');
  assert.ok(pageSource.includes('KnowledgeGraphService.dynamicGlobalCap(this.stageW, this.stageH)'),
    '全库展示上限必须随舞台面积动态计算（验收反馈：单屏 / 多屏不同量级）');
  assert.ok(pageSource.includes('KnowledgeGraphService.capGlobalData(full, globalCap)'),
    '全库视角必须先经 capGlobalData 按连接度裁剪（用户拍板「要做限制」）');
  assert.ok(pageSource.includes('private globalLayoutCap: number = -1;'),
    '布局缓存必须带 cap 键（折叠切换 cap 变化时旧缓存失效，防 projectPoints miss）');
  assert.ok(pageSource.includes('private globalLayoutInFlightCap: number = -1;'),
    '在途布局任务必须带 cap 键（旧 cap 任务完成不得污染新缓存）');
  assert.ok(pageSource.includes('subsetOf(layoutSource, filter)'),
    '视图裁剪必须与布局同源（layoutSource），防 projectPoints miss 回落中心');
  assert.ok(pageSource.includes('KnowledgeGraphService.projectPoints('),
    '全库筛选未走 projectPoints 坐标投影');
  // 缓存只在 resolveGlobalLayout 内赋值一次（字段声明的 = null 带类型注解，不计），
  // applyFilters 不得清空 / 重算它。
  const cacheAssigns = (pageSource.match(/this\.globalLayout = layout;/g) || []).length;
  assert.equal(cacheAssigns, 1, `globalLayout 应只在 resolveGlobalLayout 缓存命中处赋值一次（实际 ${cacheAssigns}）`);
  // 本篇（local）真 BFS 裁剪仍按子集异步布局。
  assert.ok(/} else \{[\s\S]*?computeGraphLayoutAsync\(nodeInputs, edgeInputs,[\s\S]*?this\.stageW, this\.stageH, this\.cosmos\)/.test(pageSource),
    '本篇视角真裁剪必须仍按子集异步布局');
  // 2026-12-13 空图修复防回归：TaskPool 不接受 ArkUI 响应式 Proxy / 嵌套 Map，
  // 入参必须是逐字段浅拷贝的纯数组 DTO（GraphLayoutNodeInput / GraphLayoutEdgeInput），
  // 不得再把 @State fullData/view（GraphData，含 mtimes: Map）直接传进任务。
  assert.ok(pageSource.includes('GraphLayoutNodeInput[]') && pageSource.includes('GraphLayoutEdgeInput[]'),
    'TaskPool 入参必须声明为纯数组 DTO 类型');
  assert.ok(!/computeGraphLayoutAsync\((view|full),/.test(pageSource),
    '禁止把 GraphData 响应式对象直接传入 TaskPool（Proxy 序列化失败会导致空图）');
  assert.ok(taskSource.includes('GraphLayoutCoord[]'),
    'TaskPool 任务必须返回纯坐标数组 DTO，由主线程组装 Map');
  // 纯逻辑层提供可单测的投影函数。
  assert.ok(serviceText.includes('static projectPoints('), 'KnowledgeGraphService.projectPoints 缺失');
});

test('源级：孤儿帧驱动防护 —— 页面销毁后异步布局续体不得重启 16ms 定时器（2026-12-06 返回后全局卡顿）', () => {
  // 退出图谱页时布局仍在 TaskPool 跑：aboutToDisappear 已 stopTicker，
  // 布局完成后续体若再 startIntro/drawGraph → ensureTicker 重启孤儿定时器，
  // 全图 16ms 重绘挂在别的页面 → 全局卡顿。
  assert.ok(pageSource.includes('private disposed: boolean = false;'), 'disposed 标记缺失');
  assert.ok(/aboutToDisappear\(\): void \{[\s\S]*?this\.disposed = true;[\s\S]*?this\.stopTicker\(\);/.test(pageSource),
    'aboutToDisappear 未置 disposed + 停帧驱动');
  assert.ok(pageSource.includes('if (seq !== this.layoutSeq || this.disposed)'), '异步布局续体未判 disposed');
  assert.ok(/private ensureTicker\(\): void \{[\s\S]*?this\.disposed/.test(pageSource),
    'ensureTicker 未挡 disposed');
  assert.ok(/private animTick\(\): void \{[\s\S]*?this\.disposed[\s\S]*?this\.stopTicker\(\);/.test(pageSource),
    'animTick 未在 disposed 后自停');
});

test('源级：回放角标文案与帧进度（13.15）', () => {
  assert.ok(pageSource.includes('第 '), '「第 k / N 篇」文案缺失');
  assert.ok(pageSource.includes(' / '), '分隔符缺失');
  assert.ok(pageSource.includes(' 篇 · '), '标题连接符缺失');
  assert.ok(pageSource.includes('回放完成 · '), '完成文案缺失');
  assert.ok(pageSource.includes('private startReplay()'), 'startReplay 缺失');
  assert.ok(pageSource.includes('private replayTick('), 'replayTick 缺失');
  assert.ok(pageSource.includes('this.ReplayRow()'), '面板缺回放入口');
  assert.ok(pageSource.includes('this.ReplayCaption()'), 'build 缺回放角标挂载');
  // 回放先清空选中（原型行为：replayMode 不受选中态影响）。
  assert.ok(/private startReplay\(\): void \{[\s\S]*?this\.deselect\(\);/.test(pageSource),
    'startReplay 应先 deselect');
});

test('源级：13.14 流动虚线 / 脉冲环 / 镜头飞行接线', () => {
  assert.ok(pageSource.includes('setLineDash'), '流动虚线 setLineDash 缺失');
  assert.ok(pageSource.includes('lineDashOffset'), 'lineDashOffset 缺失');
  assert.ok(pageSource.includes('Graph.dirFlowPeriodMs'), '35.5 热边流线周期常量未引用');
  assert.ok(pageSource.includes('Graph.pulsePeriodMs'), '脉冲周期常量未引用');
  assert.ok(pageSource.includes('Graph.flyDurMs'), '飞行时长常量未引用');
  assert.ok(pageSource.includes('KnowledgeGraphService.flyEaseAt'), '飞行缓动未接服务层');
  // 手势打断飞行：拖拽 / 捏合 / 缩放按钮 / 重置 / 缩略图跳转。
  const cancels = (pageSource.match(/this\.flyActive = false;/g) || []).length;
  assert.ok(cancels >= 7, `飞行打断点不足（期望 ≥7 处，实际 ${cancels}）`);
});

test('源级：当前笔记脉冲环限次播放，全库视角不再 16ms 永久重绘（2026-12-13 卡死修复）', () => {
  // 背景：GraphPane 恒传 currentNotePath=activeFilePath()，全库入口（centerPath=''）下
  // 该路径也恒在 points 中，旧实现 animTick 的 looping 因此恒真，setInterval 永不自停，
  // 稳态每帧全量 drawGraph（全部边/节点/标题/背景），进入全库视角即卡死。
  assert.ok(pageSource.includes('private pulseUntilTs: number = 0;'), '脉冲截止时间戳字段缺失');
  assert.ok(/this\.pulseUntilTs = Date\.now\(\) \+ Graph\.pulsePeriodMs \* Graph\.pulseLoopCount;/.test(pageSource),
    '每次视图落地应按 pulsePeriodMs × pulseLoopCount 重开脉冲窗口');
  // animTick 的当前笔记保活必须带窗口条件，禁止回到无界 currentNotePath 判定。
  assert.ok(/const currentPulsing: boolean = this\.currentNotePath\.length > 0[\s\S]*?this\.points\.has\(this\.currentNotePath\)[\s\S]*?now < this\.pulseUntilTs/.test(pageSource),
    'animTick 必须在 pulseUntilTs 窗口内才因当前笔记保活帧驱动');
  assert.ok(!/const looping: boolean = \(this\.selectedPath[\s\S]*?\|\| \(this\.currentNotePath\.length > 0 && this\.points\.has\(this\.currentNotePath\)\);/.test(pageSource),
    '禁止恢复无窗口的 currentNotePath looping 判定（会让全库视角永久重绘）');
  // drawGraph 脉冲环分支同样受窗口门控，窗口外保留静态白芯 + 色调环。
  assert.ok(/else if \(node\.path === this\.currentNotePath[\s\S]*?this\.pulseUntilTs > 0 && now < this\.pulseUntilTs\) \{/.test(pageSource),
    '脉冲环绘制必须受 pulseUntilTs 窗口门控');
});

test('源级：TaskPool 布局在途不误显筛选空态、不隐藏视角分段（2026-12-13 空态误显修复）', () => {
  // 背景：applyFilters 是 async，await 布局期间 viewNoteCount 仍为初值 0，
  // 旧实现先显示「没有符合筛选的笔记」并隐藏「全库 / 本篇」分段，布局落地后才刷出，进页闪烁。
  assert.ok(pageSource.includes('@State private layoutPending: boolean = false;'),
    'layoutPending 状态缺失');
  assert.ok(/this\.layoutPending = true;/.test(pageSource), 'applyFilters 入口应置 layoutPending');
  assert.ok(/this\.layoutPending = false;/.test(pageSource), '布局落地 / 异常路径应复位 layoutPending');
  // StageMessage：loading 与 layoutPending 同归加载文案；筛选空态分支必须在两者之后。
  assert.ok(/if \(this\.loading \|\| this\.layoutPending\) \{[\s\S]*?正在读取知识库…/.test(pageSource),
    '布局在途应显「正在读取知识库…」而非筛选空态');
  const loadingAt = pageSource.indexOf('if (this.loading || this.layoutPending)');
  const emptyAt = pageSource.indexOf("} else if (this.viewNoteCount === 0) {");
  assert.ok(loadingAt >= 0 && emptyAt > loadingAt, '筛选空态分支必须排在布局在途分支之后');
  // 视角分段守卫：布局在途也保留，避免先退场再刷出。
  assert.ok(/if \(this\.viewNoteCount > 0 \|\| this\.layoutPending\) \{[\s\S]*?this\.FocusChips\(\)/.test(pageSource),
    'FocusChips 守卫应纳入 layoutPending');
  // 异常路径不能让加载文案永久停留（无日志无埋点，守硬约束 16）。
  const catchMatch = pageSource.match(/\} catch \{([\s\S]*?)\n  \}/);
  assert.ok(catchMatch && catchMatch[1].includes('this.layoutPending = false;'),
    'TaskPool 异常的 catch 必须复位 layoutPending');
  assert.ok(!pageSource.includes('hilog') && !pageSource.includes('hiAppEvent'), '修复不得引入日志 / 埋点');
});

test('源级：35.5 链接方向 —— 热边出 / 反 / 双向三分类与端点对调', () => {
  // 服务层邻接集合接入页面热边锚点（选中优先，无选中用悬停）。
  assert.ok(pageSource.includes('KnowledgeGraphService.neighborPathSets'),
    '未接 neighborPathSets');
  assert.ok(/const hotAnchor: string = selVisible \? sel : hov;/.test(pageSource),
    '热边锚点未按「选中优先、悬停兜底」取值');
  // 分类判定：出 / 反两集合查对端，双向 = 同时在两集合。
  assert.ok(pageSource.includes('const isOut: boolean = dirSets.outPaths.has(other);'),
    '出链分类缺失');
  assert.ok(pageSource.includes('const isBack: boolean = dirSets.backPaths.has(other);'),
    '反链分类缺失');
  // 反链单边端点对调，让虚线流动方向恒沿「写链接方 → 被链接方」。
  assert.ok(/const drawFromAnchor: boolean = isBack && !isOut;/.test(pageSource),
    '反链端点对调条件缺失（双向不应对调）');
  // 出链实线流 / 反链点线流（圆头 + 80% 透明）。
  assert.ok(pageSource.includes('Graph.dirOutDashOn'), '出链 dash 常量未引用');
  assert.ok(pageSource.includes('Graph.dirBackDashOn'), '反链 dash 常量未引用');
  assert.ok(pageSource.includes("ctx.lineCap = 'round'"), '反链圆头缺失（CanvasLineCap 字符串联合）');
  assert.ok(pageSource.includes('Graph.dirBackAlpha'), '反链 80% 不透明常量未引用');
  // 减弱动效：停流（offset=0）但保留 dash 形态（原型 reduced-motion 同口径）。
  assert.ok(/this\.reduceMotion \? 0\s*\n?\s*: -len \* Graph\.dirBackOffset/.test(pageSource),
    '反链未在 reduceMotion 下停流');
});

test('源级：35.6 详情卡精简 —— 分段页签、字数并入文件夹行、限高公式、隐摘要', () => {
  // 新增页签状态，默认 out（原型 graphInspectorTab='out'）。
  assert.ok(/@State private graphInspectorTab: string = 'out';/.test(pageSource),
    'graphInspectorTab 状态缺失或默认值非 out');
  // 选中新节点 / 取消选中都把页签复位 out（不跨节点记忆）。
  const loadDetailBody = pageSource.slice(pageSource.indexOf('private loadDetail('),
    pageSource.indexOf('private selectNode('));
  assert.ok(/this\.graphInspectorTab = 'out';/.test(loadDetailBody),
    'loadDetail 未把方向页签复位 out');
  // 三格统计删除：不再有独立「字数」标题列，字数并入文件夹行（「N 字」）。
  assert.ok(!/Text\('字数'\)/.test(pageSource), '三格统计的「字数」列应删除');
  assert.ok(pageSource.includes("this.detailWordCount.toString() + ' 字'"),
    '字数未并入文件夹行');
  // 摘要状态与渲染全删（单屏隐藏不够，需求是结构删除；Service.excerptOf 纯函数保留）。
  assert.ok(!/detailExcerpt/.test(pageSource), 'detailExcerpt 状态应清理');
  assert.ok(!/KnowledgeGraphService\.excerptOf\(text\)/.test(pageSource),
    '页面不再为详情卡计算 excerpt');
  // 分段页签构建器与两个方向页签（含 18vp 实线 / 点状小样例）。
  assert.ok(pageSource.includes('DirectionTab('), 'DirectionTab 构建器缺失');
  assert.ok(/this\.DirectionTab\('out', '链接到', this\.detailLinks\.out\.length\)/.test(pageSource),
    '「链接到」页签缺失或计数未接 detailLinks.out');
  assert.ok(/this\.DirectionTab\('back', '被引用', this\.detailLinks\.back\.length\)/.test(pageSource),
    '「被引用」页签缺失或计数未接 detailLinks.back');
  assert.ok(pageSource.includes('Graph.detailSwatchW'), '页签小样例宽度 token 未引用');
  // 一次只渲染当前页签列表，空列表有「暂无」。
  assert.ok(pageSource.includes('private detailTabItems(): GraphLinkItem[]'),
    'detailTabItems 单列表取值方法缺失');
  assert.ok(/ForEach\(this\.detailTabItems\(\)/.test(pageSource),
    '未按当前页签渲染单一列表');
  assert.ok(pageSource.includes("Text('暂无')"), '空列表「暂无」提示缺失');
  // 页签切换只改临时状态。
  assert.ok(/this\.graphInspectorTab = kind;/.test(pageSource), '页签 onClick 未切换状态');
  // 限高：宽屏绝对值公式（画布高 − 84 − s16×3.4），单屏比例 44%。
  assert.ok(pageSource.includes('private detailWideMaxHeight(): number'),
    '宽屏限高公式方法缺失');
  assert.ok(/this\.stageH - Graph\.detailTop - Graph\.detailWideBottomGap/.test(pageSource),
    '宽屏限高公式与原型 calc(100% - 84px - s16*3.4) 不一致');
  assert.equal(Graph.detailMaxHRatio, 0.44, '单屏详情卡限高应为 44%');
  assert.equal(Graph.detailWideBottomGap, Space.s16 * 3.4, '宽屏底部让位公式应 = s16×3.4');
  assert.equal(Graph.detailTabMinH, 32, '页签按钮最小高应为 s8=32');
  assert.equal(Graph.detailSwatchW, 18, '页签小样例宽应为 18vp');
  assert.equal(Graph.detailSwatchOutWidth, 2, '出链小样例实线粗应为 2vp');
  assert.equal(Graph.detailSwatchBackWidth, 3, '反链点线粗应为 3vp');
  assert.equal(Graph.detailSwatchDotGap, 2, '反链圆点间隙应为 2vp');
  assert.ok(pageSource.includes('Row({ space: Graph.detailSwatchDotGap })'),
    '反链点状样例容器间隙未收口到 token（硬约束 17）');
  // 旧 0.62 比例限高已停用删除。
  assert.ok(!('detailMaxWideHRatio' in Graph), 'detailMaxWideHRatio 应已删除');
  // 不得使用未核实的 accessibilityState 通用属性（SDK 无此声明）。
  assert.ok(!/accessibilityState\(/.test(pageSource), '禁止使用 SDK 未声明的 accessibilityState');
});

test('源级：Index 把 snapshot.mtimes 传给 buildData（mtime 回退链路）', () => {
  assert.ok(indexSource.includes('snapshot.mtimes'),
    'loadGraphDataForGraph 未透传 mtimes');
  assert.ok(wikiSource.includes('mtimes: Map<string, number>'),
    'WikiLinkGraphSnapshot 缺 mtimes 字段');
  assert.ok(/graphSnapshot[\s\S]*?mtimeSec/.test(wikiSource),
    'graphSnapshot 未用 stat().mtimeSec 填 mtimes');
});

/* ------------------- 源级断言：滚轮 / 触控板（13.7） ------------------- */

test('源级：13.7 滚轮缩放 —— onAxisEvent 通用事件接线（旧「Canvas 无滚轮」结论已推翻）', () => {
  assert.ok(pageSource.includes('.onAxisEvent((event: AxisEvent): void => { this.onStageAxis(event); })'),
    '画布未接 onAxisEvent');
  assert.ok(pageSource.includes('private onStageAxis('), 'onStageAxis 处理器缺失');
  assert.ok(pageSource.includes('private zoomAt('), '光标锚点缩放 zoomAt 缺失');
  assert.ok(pageSource.includes('event.scrollStep'), '滚轮步长未读');
  assert.ok(pageSource.includes('AxisAction.CANCEL'), '未忽略 CANCEL 轴事件');
  assert.ok(pageSource.includes('Graph.wheelStepMax'), '步长钳制常量未引用');
  assert.ok(pageSource.includes('getHorizontalAxisValue'), '触控板横轴位移未读');
  assert.ok(pageSource.includes('getVerticalAxisValue'), '触控板纵轴位移未读');
  // 滚轮走光标锚点：zoomAt 必须以事件坐标（非画布中心）为锚。
  assert.ok(/private onStageAxis[\s\S]*?this\.zoomAt\(event\.x, event\.y,/.test(pageSource),
    '滚轮缩放未用事件坐标做锚点');
  // 按钮缩放复用 zoomAt（画布中心锚点）。
  assert.ok(/private zoomStep[\s\S]*?this\.zoomAt\(this\.stageW \/ 2, this\.stageH \/ 2,/.test(pageSource),
    '缩放按钮应经 zoomAt 委托（中心锚点）');
  assert.ok(!pageSource.includes('无滚轮缩放'), '页头不得残留「无滚轮缩放」旧偏离结论');
  assert.equal(Graph.wheelStepMax, 3);
});

/* ------------------- 源级断言：v2.24 缩放百分比读数（AK-01 / AK-02 / AK-03） ------------------- */

test('源级：v2.24 读数状态与统一写入口 applyZoom —— zoom 只在 applyZoom 内赋值', () => {
  assert.ok(pageSource.includes("@State private zoomLabel: string = '100%';"), '响应式读数状态缺失');
  assert.ok(/private applyZoom\(value: number\): void \{[\s\S]*?this\.zoom = value;[\s\S]*?this\.zoomLabel = Math\.round\(value \* 100\) \+ '%';/.test(pageSource),
    'applyZoom 必须同写 zoom 与百分比读数（Math.round(zoom*100)+%）');
  // 除 applyZoom 内部那一处外，不得再有直接 this.zoom 赋值——全部 6 个写入点收口。
  const directWrites = (pageSource.match(/this\.zoom =/g) || []).length;
  assert.equal(directWrites, 1, `zoom 直接赋值应只剩 applyZoom 内 1 处（实际 ${directWrites}）`);
  // 6 个写入点：reload 重置、飞行 tick、reduceMotion 即时定位、zoomAt、resetView、捏合 movePinch。
  assert.equal((pageSource.match(/this\.applyZoom\(/g) || []).length, 6, '6 个缩放写入点都应走 applyZoom');
  assert.ok(pageSource.includes('this.applyZoom(1);'), 'reload / resetView 归 1 走 applyZoom');
  assert.ok(pageSource.includes('this.applyZoom(this.flyFromZoom + (this.flyToZoom - this.flyFromZoom) * e);'),
    '镜头飞行 tick 走 applyZoom（读数随帧变化）');
  assert.ok(pageSource.includes('this.applyZoom(toZoom);'), 'reduceMotion 即时定位走 applyZoom');
  assert.ok(pageSource.includes('this.applyZoom(target);'), 'zoomAt / movePinch 钳制结果走 applyZoom');
});

test('源级：v2.24 ZoomLabel 读数 —— token 化、等宽、点按经中心锚点归 100%、读屏可达（v2.31 去嵌套胶囊）', () => {
  assert.ok(pageSource.includes('ZoomLabel()'), 'ZoomLabel 构建器缺失');
  // 读数绑定响应式状态，等宽小字 + token 视觉（硬约束 17：不散写色值 / 字号）。
  assert.ok(/Text\(this\.zoomLabel\)[\s\S]*?\.fontSize\(FontSize\.caption\)[\s\S]*?\.fontFamily\('monospace'\)[\s\S]*?\.fontColor\(\$r\('app\.color\.text_secondary'\)\)/.test(pageSource),
    '读数应是 caption 等宽 text_secondary 文本');
  // v2.31：读数不自带底色 / 边框（轨道容器独占浮层语言），防旧的嵌套胶囊回归。
  const labelBody = pageSource.slice(pageSource.indexOf('ZoomLabel() {'),
    pageSource.indexOf('MinimapAndZoom() {'));
  assert.ok(!/\.backgroundColor\(/.test(labelBody) && !/\.border\(/.test(labelBody),
    '读数不得自带底色 / 边框（v2.31 轨道容器独占，AQ-02）');
  // 触控热区与按钮同尺寸（Graph.floatBtn 40vp），读数即热区。
  assert.ok(/ZoomLabel[\s\S]*?\.width\(Graph\.floatBtn\)[\s\S]*?\.height\(Graph\.floatBtn\)/.test(pageSource),
    '读数点击热区应与浮动按钮同尺寸');
  // 点按以舞台中心为锚点归 100%（复用 zoomStep → zoomAt 中心锚点，非直接赋值）。
  assert.ok(/ZoomLabel[\s\S]*?\.onClick\(\(\): void => \{ this\.zoomStep\(1 \/ this\.zoom\); \}\)/.test(pageSource),
    '点按读数应经 zoomStep(1/zoom) 走中心锚点缩放');
  // 读屏：ambient 枚举 AccessibilityRoleType.BUTTON（硬约束 18：禁止凭记忆写 AccessRole）。
  assert.ok(pageSource.includes('.accessibilityRole(AccessibilityRoleType.BUTTON)'), '读数角色应为 BUTTON');
  assert.ok(pageSource.includes(".accessibilityText('缩放 ' + this.zoomLabel + '，点按回到 100%')"),
    '读数读屏文案缺失');
  assert.ok(!pageSource.includes('AccessRole.'), '不得使用未核实的 AccessRole 枚举名');
  // 插在缩小键与适应窗口键之间。
  assert.ok(/this\.ZoomOutBtn\(\)\s*\n\s*this\.ZoomLabel\(\)\s*\n\s*this\.ZoomFitBtn\(\)/.test(pageSource),
    '读数应位于 ZoomOutBtn 与 ZoomFitBtn 之间');
});

test('源级：v2.24 resetView 仍全归零（与读数点按的「只改缩放、保留平移」语义区分）', () => {
  assert.ok(/private resetView\(\): void \{[\s\S]*?this\.applyZoom\(1\);[\s\S]*?this\.panX = 0;[\s\S]*?this\.panY = 0;/.test(pageSource),
    '适应窗口必须 zoom=1 且 panX/panY 全归零');
});

test('源级：v2.13 缺陷修复 —— 星图悬浮顶栏必须顶部通栏定位，不得被 Stack 默认居中', () => {
  // 切出 CosmosTopBar 构建器体（到下一个 @Builder 的 PlainTopBar 为止）。
  const cosmosStart = pageSource.indexOf('CosmosTopBar() {');
  const plainStart = pageSource.indexOf('PlainTopBar() {');
  assert.ok(cosmosStart >= 0 && plainStart > cosmosStart, 'CosmosTopBar / PlainTopBar 构建器应存在且顺序固定');
  const cosmosBody = pageSource.slice(cosmosStart, plainStart);
  // 它是 Stack 的浮层子组件：必须显式贴顶（原型 .cosmos-page .graph-bar: position:absolute; inset:0 0 auto）。
  assert.ok(/\.position\(\{ x: 0, y: 0 \}\)/.test(cosmosBody), '星图顶栏缺少 position(0,0)，会被 Stack 默认居中到画布正中');
  assert.ok(/\.markAnchor\(\{ x: 0, y: 0 \}\)/.test(cosmosBody), '星图顶栏缺少 markAnchor(0,0) 对齐左上角');
  // 简洁顶栏在 Stack 外（外层 Column 顶部），不得带浮层定位，两者定位范式不能串。
  const plainBody = pageSource.slice(plainStart, pageSource.indexOf('/* ---- 画布覆盖层 ---- */'));
  assert.ok(!/\.position\(/.test(plainBody), '简洁顶栏在外层 Column 内，不应有 Stack 浮层 position 定位');
  // build() 里 CosmosTopBar 只能在 cosmos 分支的 Stack 内出现，PlainTopBar 在 Stack 外。
  const buildStart = pageSource.lastIndexOf('build() {');
  const buildBody = pageSource.slice(buildStart);
  assert.ok(/if \(!this\.cosmos\) \{\s*\n\s*this\.PlainTopBar\(\)/.test(buildBody), '简洁顶栏应在 Stack 外按 !cosmos 渲染');
  assert.ok(/Stack\(\) \{[\s\S]*?if \(this\.cosmos\) \{\s*\n\s*this\.CosmosTopBar\(\)/.test(buildBody), '星图顶栏应在 Stack 浮层内按 cosmos 渲染');
});

test('源级：覆盖页「打开笔记」接线审计 —— 每条打开路径都必须切回 topView=note（2026-12-06 同类缺陷普查）', () => {
  // 背景：v2.13 首版 GraphPane.onOpenNote 只 onSelectFile 没切 topView，全屏图谱盖住笔记点了没反应。
  // 普查后确认另一条覆盖页打开路径 AgentPane.onOpenNote 走 loadAgentNote，其内部必须切 topView='note'。
  // 1) 图谱：onSelectFile 后紧跟 returnFromGraph（回到 graphReturnView，从笔记进即回 note）。
  assert.ok(/onOpenNote: \(path: string\): void => \{[\s\S]*?this\.onSelectFile\(path, this\.activePane, true\);[\s\S]*?this\.returnFromGraph\(\);/.test(indexSource),
    'GraphPane onOpenNote 必须 onSelectFile + returnFromGraph 成对');
  // 2) Agent：openAgentNote → loadAgentNote，方法体内必须显式 topView = note（否则 Agent 全屏页不退出）。
  assert.ok(/private async loadAgentNote\(path: string\): Promise<void> \{[\s\S]*?this\.topView = 'note';/.test(indexSource),
    'loadAgentNote 必须在打开笔记时把 topView 切回 note');
  // 3) 次级页返回分发 leaveSecondaryView 必须覆盖全部非 note 的 topView，无悬空视图。
  for (const view of ['history', 'settings', 'vaults', 'stats', 'gitsync', 'graph']) {
    assert.ok(indexSource.includes(`this.topView === '${view}'`), `leaveSecondaryView 缺少 ${view} 分支`);
  }
  // 4) Agent 引用树（referenceOnly）行点击走 onReferenceNote 而非 onSelectFile，故其 VaultSidebar 不传 onSelectFile 是设计内行为，不是漏接。
  const treeSource = readSourceFile(
    new URL('../../entry/src/main/ets/components/FileTreeView.ets', import.meta.url));
  assert.ok(/else if \(this\.referenceOnly\) \{\s*\n\s*this\.onReferenceNote\(n\.relPath, this\.vaultId\);/.test(treeSource),
    'referenceOnly 树行点击应走 onReferenceNote（与 onSelectFile 互斥）');
});

test('源级：v2.28 图谱浮层禁止 position 与 offset 同用，四个浮层改 Edges 定位（AM-01）', () => {
  // 背景：position 与 offset 同用时只有 position 生效、offset 被忽略（api_notes L 组），
  // 曾导致齿轮按钮压住图例 chip、右下缩放组贴边。防回归：舞台浮层一律 Edges 定位，零 .offset(。
  assert.ok(!pageSource.includes('.offset('),
    'KnowledgeGraphPage 不得再使用 .offset()（与 position 同用会被忽略，普通布局流场景也已无残留）');

  // 切出四个浮层构建器体（按 @Builder 边界切片），各自断言 Edges 表达式。
  function builderBody(name, nextMarker) {
    const start = pageSource.indexOf(name);
    assert.ok(start >= 0, `构建器 ${name} 缺失`);
    const end = nextMarker ? pageSource.indexOf(nextMarker, start) : pageSource.length;
    assert.ok(end > start, `找不到 ${name} 的下一边界 ${nextMarker}`);
    return pageSource.slice(start, end);
  }

  const optionsBody = builderBody('OptionsAndLegend() {', 'ToolsButton() {');
  assert.ok(/\.position\(\{ left: Space\.s4, bottom: Space\.s4 \+ Graph\.floatBtn \+ Space\.s2 \}\)/.test(optionsBody),
    '显示选项面板应 Edges 定位：left=s4，bottom=s4+floatBtn+s2（面板底高于按钮顶 s2，几何上不重叠）');
  assert.ok(!/\.markAnchor\(/.test(optionsBody), '显示选项面板不得再用 markAnchor');

  const toolsBody = builderBody('ToolsButton() {', '/* ---- 缩略图与缩放 ---- */');
  assert.ok(/\.position\(\{ left: Space\.s4, bottom: Space\.s4 \}\)/.test(toolsBody),
    '齿轮按钮应 Edges 定位：left/bottom 均为 s4');
  assert.ok(!/\.markAnchor\(/.test(toolsBody), '齿轮按钮不得再用 markAnchor');

  const minimapBody = builderBody('MinimapAndZoom() {', '/* ---- 详情卡');
  assert.ok(/\.position\(\{ right: Space\.s4, bottom: Space\.s4 \}\)/.test(minimapBody),
    '右下缩略图+缩放组应 Edges 定位：right/bottom 均为 s4');
  assert.ok(!/\.markAnchor\(/.test(minimapBody), '右下控件组不得再用 markAnchor');

  const detailStart = pageSource.indexOf('DetailCard() {');
  assert.ok(detailStart >= 0, 'DetailCard 构建器缺失');
  const detailBody = pageSource.slice(detailStart, pageSource.indexOf('build() {', detailStart));
  // 单屏右下 / 宽屏右上（top=Graph.detailTop）两条分支，right 恒为 s4。
  assert.ok(/\.position\(this\.singleScreen\s*\n?\s*\? \{ right: Space\.s4, bottom: Space\.s4 \}\s*\n?\s*: \{ right: Space\.s4, top: Graph\.detailTop \}\)/.test(detailBody),
    '详情卡应 Edges 条件定位：单屏 right/bottom=s4，宽屏 right=s4/top=detailTop');
  assert.ok(!/\.markAnchor\(/.test(detailBody), '详情卡不得再用 markAnchor');
});

test('源级：v2.28 Edges 定位只引用 token，不裸写边距数值（硬约束 17）', () => {
  // 四条新 position 语句的 Edges 对象内只能出现 Space.* / Graph.* token 与关键字，不允许数字字面量。
  const edgePositions = pageSource.match(/\.position\(\{[^}]*\}\)|\.position\(this\.singleScreen[\s\S]*?Graph\.detailTop \}\)/g) || [];
  const edges = edgePositions.filter((line) => /left:|right:|top:|bottom:/.test(line));
  assert.equal(edges.length, 4, `应恰好 4 条 Edges 定位（面板/按钮/右下组/详情卡），实际 ${edges.length}`);
  for (const edge of edges) {
    const inner = edge.slice(edge.indexOf('(') + 1);
    // 数字只允许以 token 成员形式出现（点号之后，如 Space.s4 / Graph.floatBtn 不含数字；
    // 独立数字字面量 = 数字前一个非空白字符不是点号）。
    const bareNumbers = inner.match(/(?<![.\w])\d+/g);
    assert.equal(bareNumbers, null,
      `Edges 定位内不得出现裸数字字面量：${edge.trim()}（只能引用 Space/Graph token）`);
  }
});

test('源级：35.7 显示选项按钮加文字 —— 齿轮圆钮改胶囊（图标 20vp + 文案）', () => {
  const start = pageSource.indexOf('ToolsButton() {');
  const end = pageSource.indexOf('/* ---- 缩略图与缩放 ---- */', start);
  const body = pageSource.slice(start, end);
  // 胶囊要素：文字「显示选项」、图标与文字间距 s1、内距 0 s3 0 s2、高 40 全圆角。
  assert.ok(/Text\('显示选项'\)/.test(body), '「显示选项」文案缺失');
  assert.ok(/Row\(\{ space: Space\.s1 \}\)/.test(body), '胶囊图标与文字间距应为 Space.s1');
  assert.ok(/\.padding\(\{ left: Space\.s2, right: Space\.s3, top: 0, bottom: 0 \}\)/.test(body),
    '胶囊内距应为 padding 0 s3 0 s2');
  assert.ok(/\.height\(Graph\.floatBtn\)/.test(body), '胶囊高度应保持 floatBtn 40vp');
  assert.ok(!/\.width\(Graph\.floatBtn\)/.test(body),
    '胶囊宽度应随内容自适应，不再固定为 floatBtn 方形');
  assert.ok(/SymbolGlyph\(symbolGlyphOf\('settings'\)\)[\s\S]*?\.fontSize\(Graph\.toolsBtnIcon\)/
    .test(body), '齿轮图标应改为 Graph.toolsBtnIcon(20vp)');
  assert.equal(Graph.toolsBtnIcon, 20, 'toolsBtnIcon 应为 20vp（原型 v4 svg 20×20）');
  assert.ok(/\.borderRadius\(Radius\.full\)/.test(body), '胶囊应保持全圆角');
  // 底色 / 描边沿用 uiFloat / uiLine，点击语义与 Edges 定位不变。
  assert.ok(/\.backgroundColor\(this\.uiFloat\(\)\)/.test(body), '胶囊底色应沿用 uiFloat');
  assert.ok(/\.border\(\{ width: 1, color: this\.uiLine\(\) \}\)/.test(body),
    '胶囊描边应沿用 uiLine');
  assert.ok(/this\.toolsOpen = !this\.toolsOpen/.test(body), '点击切换 toolsOpen 语义不得改变');
  assert.ok(/\.position\(\{ left: Space\.s4, bottom: Space\.s4 \}\)/.test(body),
    'Edges 定位不得改变（面板让位公式依赖 floatBtn 底边距）');
});

test('源级：v2.29 孤立笔记开关默认显示，对齐 13.6 / 原型（AN-01）', () => {
  // 背景：原生首版把 showOrphans 初值写成 false，全库视角默认剔除全部 degree=0 节点，
  // 双链稀疏的库默认空图（本篇视角因中心豁免仍有结果）。13.6 与原型默认值都是显示。
  assert.ok(pageSource.includes('@State private showOrphans: boolean = true;'),
    'showOrphans 初值必须为 true（默认显示孤立笔记，对齐 v2.13 需求 13.6 与原型 graphShowOrphans）');
  assert.ok(!pageSource.includes('@State private showOrphans: boolean = false;'),
    'showOrphans 不得保留 false 初值（v2.29 已改回默认显示）');
});

test('源级：v2.30 OptionRow 去按值布尔参数，builder 内直读 @State 避开 L-7 快照（AP-01）', () => {
  // 背景：@Builder 按值实参是调用时快照（api_notes L-7），旧 OptionRow(label,key,on:boolean)
  // 导致三个开关点击后功能生效但「开/关」文字与底色冻结。防回归：不得再出现按值布尔形参/实参。
  assert.ok(pageSource.includes('OptionRow(label: string, key: string)'),
    'OptionRow 签名只能是 (label, key)，不得带按值布尔 on 参数（L-7 快照缺陷根因）');
  assert.ok(!pageSource.includes('OptionRow(label: string, key: string, on: boolean)'),
    '不得恢复旧的按值布尔形参 on: boolean');
  for (const call of [
    "this.OptionRow('孤立笔记', 'orphans')",
    "this.OptionRow('全部标题', 'labels')",
    "this.OptionRow('星图外观', 'cosmos')",
  ]) {
    assert.ok(pageSource.includes(call), `调用点应为两参数形态：${call}`);
  }
  assert.ok(!/this\.OptionRow\([^)]*this\.(showOrphans|allLabels|cosmos)\)/.test(pageSource),
    '调用点不得再把 @State 布尔作为第三个实参按值传入');
  // 状态读取收口到 optionStateOf，builder 内直读三个 @State。
  assert.ok(/private optionStateOf\(key: string\): boolean/.test(pageSource),
    '应提供 optionStateOf(key) 按 key 直读 @State');
  const stateOfBody = pageSource.slice(pageSource.indexOf('optionStateOf(key: string)'));
  for (const state of ['this.showOrphans', 'this.allLabels', 'this.cosmos']) {
    assert.ok(stateOfBody.includes(state), `optionStateOf 必须直读 ${state}`);
  }
});

test('源级：v2.30 三个显示选项开关整改为系统 Switch 且 onChange 走 flipOption（AP-01）', () => {
  // 切出 OptionRow builder 体（到 optionStateOf 定义前），断言 Switch 接线与无 Row 级 onClick。
  const start = pageSource.indexOf('OptionRow(label: string, key: string)');
  assert.ok(start >= 0, 'OptionRow builder 缺失');
  const body = pageSource.slice(start, pageSource.indexOf('optionStateOf(key: string)', start));
  assert.ok(body.includes('Toggle({ type: ToggleType.Switch, isOn: this.optionStateOf(key) })'),
    '右侧控件应为 ToggleType.Switch，isOn 直读 optionStateOf(key) 随 @State 重渲染');
  assert.ok(!/Text\(on \? '开' : '关'\)/.test(body),
    '旧的「开/关」文字开关应移除，状态改由 Switch 表达');
  assert.ok(/\.onChange\(\(\): void => \{ this\.flipOption\(key\); \}\)/.test(body),
    'Switch 的 onChange 必须走既有 flipOption(key)，功能链路不变');
  assert.ok(!/\.onClick\(/.test(body),
    'OptionRow 行容器不得挂 onClick（点击统一由 Toggle.onChange 承载，避免一次点击双重翻转）');
  assert.ok(!/uiChipBg\(on\)/.test(body),
    '旧的按值 on 驱动的 chip 底色应移除（开关状态完全由 Switch 自身表达）');
});

test('源级：v2.31 缩放轨道统一对齐 —— 轨道容器独占底色边框，四控件同轴同尺寸（AQ-01 / AQ-02）', () => {
  // 切出 MinimapAndZoom 构建器体（到详情卡注释前）。
  const start = pageSource.indexOf('MinimapAndZoom() {');
  assert.ok(start >= 0, 'MinimapAndZoom 构建器缺失');
  const body = pageSource.slice(start, pageSource.indexOf('/* ---- 详情卡', start));
  // 轨道容器：uiFloat 底 + uiLine 边 + Radius.full + Space.s1 内距与间距收口到 Column。
  assert.ok(/Column\(\{ space: Space\.s1 \}\)[\s\S]*?this\.ZoomInBtn\(\)[\s\S]*?this\.ZoomFitBtn\(\)[\s\S]*?\.padding\(Space\.s1\)[\s\S]*?\.borderRadius\(Radius\.full\)[\s\S]*?\.backgroundColor\(this\.uiFloat\(\)\)[\s\S]*?\.border\(\{ width: 1, color: this\.uiLine\(\) \}\)/.test(body),
    '缩放轨道容器应独占浮层语言：uiFloat 底 / uiLine 边 / Radius.full / Space.s1（设计稿 §2.2）');
  // 三个图标按钮（放大 / 缩小 / 适应）：统一 Graph.floatBtn 尺寸，不带各自底色边框。
  const iconBtns = [
    ['ZoomInBtn() {', 'ZoomOutBtn() {'],
    ['ZoomOutBtn() {', 'ZoomFitBtn() {'],
    ['ZoomFitBtn() {', 'ZoomLabel() {'],
  ].map(([name, next]) => {
    const s = pageSource.indexOf(name);
    assert.ok(s >= 0, `构建器 ${name} 缺失`);
    const e = pageSource.indexOf(next, s);
    assert.ok(e > s, `找不到 ${name} 的下一边界 ${next}`);
    return pageSource.slice(s, e);
  });
  for (const [i, btn] of iconBtns.entries()) {
    assert.ok(/\.width\(Graph\.floatBtn\)[\s\S]*?\.height\(Graph\.floatBtn\)/.test(btn),
      `图标按钮 ${i} 应统一 Graph.floatBtn(40vp) 方形`);
    assert.ok(!/\.border\(/.test(btn), '图标按钮不得自带边框（轨道容器独占，v2.31 去独立圆钮）');
    assert.ok(!/\.backgroundColor\(/.test(btn), '图标按钮不得自带底色（轨道容器独占）');
  }
  // 缩略图仍在轨道外左侧（v2.28 Edges 定位不回归）。
  assert.ok(/\.position\(\{ right: Space\.s4, bottom: Space\.s4 \}\)/.test(body),
    '右下缩略图+缩放组应保持 Edges 定位：right/bottom 均为 s4');
});

/* ------------------- v2.35 第四稿「星座」源级断言（35.1–35.7） ------------------- */

test('源级：35.1 扁平星核 —— 去白色高光渐变，实心 + 偏亮描边 + 柔光，当前笔记反相白芯', () => {
  // 旧玻璃弹珠画法（白色高光渐变 + #FFFFFFF2 中心高光）必须移除。
  assert.ok(!pageSource.includes('#FFFFFFF2'), '旧的白色高光核心色 #FFFFFFF2 应移除（去玻璃质感）');
  assert.ok(!/createRadialGradient\(p\.x - r \* 0\.3/.test(pageSource),
    '旧的偏移高光径向渐变应移除（扁平星核不再有左上角高光点）');
  // 柔光常量与偏亮描边色板存在，且色板与 7 色板同序同长。
  assert.equal(Graph.toneEdgeCosmos.length, 7, '偏亮描边色板应与 7 色板同序同长');
  assert.ok(Graph.coreEdgeWidth === 2 && Graph.coreSelectedWidth === 3
    && Graph.coreCurrentRingWidth === 4, '星核描边：常态 2 / 选中 3 / 当前笔记环 4');
  assert.ok(Graph.coreGlowAlpha === 0.32 && Graph.coreGlowAlphaOrphan === 0.14,
    '柔光强度：常规 .32 / 孤立 .14（原型 drop-shadow 与 dim 观感）');
  // 核心绘制：当前笔记反相白芯（fillStyle = labelInk），其余实心 tone；描边走偏亮色板。
  const coreSnippet = pageSource.slice(pageSource.indexOf('v2.35 35.1 扁平星核'));
  assert.ok(coreSnippet.includes('isCurrent ? Graph.labelInk : tone'),
    '当前笔记核心应反相为白芯，其余为 tone 实心');
  assert.ok(coreSnippet.includes('Graph.toneEdgeCosmos[node.toneIndex'),
    '常态描边应取偏亮描边色板（tone 45% + ink 55% 预算值）');
  assert.ok(coreSnippet.includes('Graph.coreCurrentRingWidth'),
    '当前笔记应画 4vp 色调环');
  // 选中环宽度接 Graph.coreSelectedWidth（3vp）。
  assert.ok(pageSource.includes('this.cosmos ? Graph.coreSelectedWidth : 2.5'),
    '选中环：星图 3vp 白描边，简洁外观维持 2.5vp');
});

test('源级：35.2 小库（≤40）全显标题，主次分级只改字号 / 颜色且交互提亮', () => {
  // 显隐门：smallLibrary 直接放行，不再走旧的 labelCut 显隐。
  assert.ok(pageSource.includes('if (this.smallLibrary)'),
    'showLabelOf 应在小库时直接返回 true（全显标题）');
  assert.ok(pageSource.includes('KnowledgeGraphService.showAllLabels(view.nodes)'),
    'smallLibrary 应由 showAllLabels(view.nodes) 在 rebuildView 计算');
  // 主次分级：primary 取 isPrimaryLabel 或交互高亮；次标题用独立字号 / muted 色。
  assert.ok(pageSource.includes('KnowledgeGraphService.isPrimaryLabel(node, this.labelCut)'),
    '主 / 次标题应复用 labelCut 同口径判定');
  assert.ok(pageSource.includes('Graph.labelSecondaryInkCosmos'),
    '星图次标题应用 graph_muted 色（#9AA7C2）');
  assert.ok(pageSource.includes('Graph.labelPrimaryFont') &&
    pageSource.includes('Graph.labelSecondaryFontCosmos'),
    '主 13px / 次 12px 字号必须走 token，禁止散写');
  // 次标题在悬停 / 选中 / 当前笔记 / 邻居时提亮：highlighted 进入 primary 条件。
  const labelBlock = pageSource.slice(pageSource.indexOf('v2.35 35.2：小库全显'));
  assert.ok(/neighbors\.has\(node\.path\)[\s\S]*?primary/.test(labelBlock),
    '邻居等交互态应把次标题提升为主标题色');
});

test('源级：35.3 星座标签 —— 聚焦态、他组 14% 降透明、命中优先、读屏按钮与 Esc 取消', () => {
  // 状态与几何字段。
  assert.ok(pageSource.includes("@State private graphFolderFocus: string = ''"),
    '应有文件夹聚焦状态 graphFolderFocus');
  assert.ok(pageSource.includes('private clusterLabels: GraphClusterLabel[] = []'),
    '应有世界坐标星座标签几何字段');
  assert.ok(pageSource.includes('KnowledgeGraphService.clusterLabelsOf(view.nodes, this.points)'),
    'rebuildView 应按当前视图重算星座标签');
  // 他组降透明：节点与边都叠乘 clusterFocusDimAlpha（14%）。
  assert.equal(Graph.clusterFocusDimAlpha, 0.14);
  assert.ok(pageSource.includes('node.topFolder !== this.graphFolderFocus'),
    '聚焦时他组节点应降到 14%');
  assert.ok(pageSource.includes('srcNode.topFolder !== this.graphFolderFocus'),
    '聚焦时他组 / 跨组边应降到 14%');
  // 标签命中优先于节点（CLUSTER_HIT_PREFIX 前缀区分路径）。
  assert.ok(pageSource.includes('KnowledgeGraphService.hitClusterLabel(this.clusterLabels'),
    'hitTest 应先判星座标签胶囊');
  assert.ok(pageSource.includes('CLUSTER_HIT_PREFIX'),
    '标签命中应以前缀与真实笔记路径区分，避免误入节点选中 / 双击链路');
  // 聚焦切换：再点取消、空白取消、Esc 取消。
  assert.ok(pageSource.includes('private toggleFolderFocus(folder: string)'),
    '应有聚焦切换方法（同标签再点取消）');
  assert.ok(pageSource.includes('this.clearFolderFocus();'),
    '空白点按应同时退出文件夹聚焦');
  assert.ok(pageSource.includes('KeyCode.KEYCODE_ESCAPE') &&
    pageSource.includes('private onStageKey(event: KeyEvent)'),
    'Esc 应退出文件夹聚焦');
  assert.ok(pageSource.includes("import { KeyCode } from '@ohos.multimodalInput.keyCode'"),
    'KeyCode 应显式 import（不 import 编译报 10505001 Cannot find name）');
  assert.ok(pageSource.includes('.focusable(true)'),
    'Canvas 需 focusable(true) 才能接收 onKeyEvent 的 Esc');
  // 读屏：透明 ArkUI 按钮承载，带文件夹 / 篇数 / 聚焦态文案与 BUTTON 角色。
  assert.ok(/ForEach\(this\.clusterLabelScreens[\s\S]*?accessibilityRole\(AccessibilityRoleType\.BUTTON\)/.test(pageSource),
    '星座标签应有随投影定位的透明读屏按钮（BUTTON 角色）');
  assert.ok(pageSource.includes("篇，点按'") &&
    pageSource.includes("(this.graphFolderFocus === label.folder ? '取消' : '')") &&
    pageSource.includes("+ '聚焦')"),
    '读屏 / 按钮文案应含篇数与聚焦 / 取消聚焦三元态');
  // 选中节点时非聚焦标签 35%。
  assert.equal(Graph.clusterLabelSelAlpha, 0.35);
  assert.ok(pageSource.includes('Graph.clusterLabelSelAlpha'),
    '已选中节点时非聚焦星座标签应降到 35%');
  // 圆角胶囊不得用未核实的 ctx.roundRect（硬约束 18）；注释提及不算，只禁真实调用。
  assert.ok(!/ctx\.roundRect\(/.test(pageSource),
    'Canvas 圆角胶囊应用 arcTo 四段实现，不得调用未核实的 ctx.roundRect');
  assert.ok((pageSource.match(/ctx\.arcTo\(/g) ?? []).length >= 4,
    '聚焦胶囊应用四段 arcTo 画圆角矩形');
});

test('源级：v2.40 筛选致空空态一键恢复（AT-01）', () => {
  // 服务层纯函数被页面引用，判定口径只有一处真源。
  assert.ok(pageSource.includes('KnowledgeGraphService.isFilterEmptying') ||
    pageSource.includes('private displayFilterActive(): boolean'),
    '页面应通过 isFilterEmptying 同口径的 displayFilterActive 决定按钮显隐');
  assert.ok(/private displayFilterActive\(\): boolean \{\s*return this\.hiddenFolders\.length > 0 \|\| !this\.showOrphans;\s*\}/.test(pageSource),
    'displayFilterActive 应直读 @State：hiddenFolders 非空或孤立关闭即真');
  // 空态分支的重置按钮：id、文案、显隐条件、点击接线。
  assert.ok(pageSource.includes("Button('重置显示筛选')"), '空态应有「重置显示筛选」按钮');
  assert.ok(/\.id\('graph-filter-reset'\)/.test(pageSource), '按钮 id 应为 graph-filter-reset');
  assert.ok(/if \(this\.displayFilterActive\(\)\) \{[\s\S]*?graph-filter-reset/.test(pageSource),
    '按钮只在存在可重置显示筛选时渲染');
  assert.ok(/\.onClick\(\(\): void => \{ this\.resetGraphFilters\(\); \}\)/.test(pageSource),
    '按钮点击应调 resetGraphFilters');
  // 重置方法体：两复位 + 非动效重筛，且不碰视角 / 深度 / 外观。
  const resetMatch = pageSource.match(/private resetGraphFilters\(\): void \{([\s\S]*?)\n  \}/);
  assert.ok(resetMatch, '应有 resetGraphFilters 方法');
  const resetBody = resetMatch[1];
  assert.ok(resetBody.includes('this.hiddenFolders = [];'), '重置应清空 hiddenFolders');
  assert.ok(resetBody.includes('this.showOrphans = true;'), '重置应把孤立开关复位为开（v2.29 默认）');
  assert.ok(resetBody.includes('this.applyFilters(false);'), '重置后应非动效重跑筛选');
  assert.ok(!/this\.(viewFocus|depth|searchQuery|allLabels|cosmos|graphFolderFocus)\s*=/.test(resetBody),
    '重置不得改动视角 / 深度 / 搜索 / 全部标题 / 星图外观 / 星座聚焦');
  // 库本身无笔记分支（fullData 空）不得出现重置按钮：切出该分支切片确认不含 id。
  const noNoteBranch = pageSource.slice(
    pageSource.indexOf('this.fullData === null || this.fullData.nodes.length === 0'),
    pageSource.indexOf("} else if (this.viewNoteCount === 0)"));
  assert.ok(noNoteBranch.length > 0 && !noNoteBranch.includes('graph-filter-reset'),
    '库无笔记空态不得渲染重置按钮');
  // token only：按钮只引用 token / 既有封装，不散写色值数值。
  const btnSlice = pageSource.slice(pageSource.indexOf("Button('重置显示筛选')"),
    pageSource.indexOf('.accessibilityText', pageSource.indexOf("Button('重置显示筛选')")));
  assert.ok(btnSlice.includes('this.uiFloat()') && btnSlice.includes('this.uiLine()') &&
    btnSlice.includes('Radius.full') && btnSlice.includes('Graph.floatBtn'),
    '按钮颜色 / 圆角 / 尺寸只走 token 与既有封装（硬约束 17）');
  assert.ok(!/#[0-9A-Fa-f]{6}/.test(btnSlice), '按钮不得散写 hex 色值');
});

/* ------------------- v2.41 视角可发现性 + 单屏文件夹筛选（AU-01 / AU-02） ------------------- */

test('源级：v2.41 41.1 禁用「本篇」点击有 toast 引导，且不用 enabled(false) 吞事件（AU-01）', () => {
  // 统一入口存在，禁用态拦截 toast、启用态走纯切换。
  assert.ok(/private onFocusChipClick\(key: string, enabled: boolean\): void \{[\s\S]*?if \(!enabled\) \{[\s\S]*?promptAction\.showToast\(\{ message: '请先打开一篇笔记，再查看以该笔记为中心的图谱' \}\);/.test(pageSource),
    'onFocusChipClick 禁用态必须弹静态引导 toast（文案不含笔记内容，守硬约束 16）');
  const handlerBody = pageSource.match(/private onFocusChipClick\(key: string, enabled: boolean\): void \{([\s\S]*?)\n  \}/);
  assert.ok(handlerBody && /this\.switchFocus\(key\);/.test(handlerBody[1]), '启用态应继续调用 switchFocus');
  assert.ok(pageSource.includes("import { promptAction } from '@kit.ArkUI';"), 'promptAction 应显式 import');
  // 关键修复：禁用组件在 ArkUI 不派发 onClick，会让 toast 永远不触发——FocusChip 不得再用 .enabled(false)。
  const chipStart = pageSource.indexOf('FocusChip(label: string, key: string, enabled: boolean)');
  assert.ok(chipStart >= 0, 'FocusChip 构建器缺失');
  const chipBody = pageSource.slice(chipStart, pageSource.indexOf('FocusChips() {', chipStart));
  assert.ok(!/\.enabled\(enabled\)/.test(chipBody), 'FocusChip 不得用 .enabled(enabled)（禁用态不派发 onClick，toast 无法触发）');
  assert.ok(/\.opacity\(enabled \? 1 : 0\.4\)/.test(chipBody), '禁用视觉应只靠 opacity 表达');
  assert.ok(/this\.onFocusChipClick\(key, enabled\)/.test(chipBody), '点击必须统一走 onFocusChipClick，不直接内联 switchFocus');
  // switchFocus 保持纯切换、不得弹 toast（详情卡「以此为中心」复用路径不命中禁用态）。
  const switchBody = pageSource.match(/private switchFocus\(key: string\): void \{([\s\S]*?)\n  \}/);
  assert.ok(switchBody && !switchBody[1].includes('promptAction'), 'switchFocus 不得包含 toast');
  // 无障碍文案保留禁用引导。
  assert.ok(chipBody.includes('，请先打开一篇笔记'), '禁用态应有读屏引导文案');
});

test('源级：v2.41 41.2 文件夹图例单屏渲染，缩略图单屏守卫保持不动（AU-02）', () => {
  // 旧守卫 `!this.singleScreen && this.legendFolders.length > 0` 必须消失。
  assert.ok(!/!this\.singleScreen && this\.legendFolders\.length > 0/.test(pageSource),
    '文件夹图例不得再被 singleScreen 整体隐藏（单屏用户反馈 filter 不能动的根因）');
  assert.ok(/if \(this\.legendFolders\.length > 0\) \{/.test(pageSource),
    '空文件夹守卫保留：单屏 / 宽屏共用同一套 LegendChip 与 hiddenFolders');
  // 缩略图 + 缩放轨道的单屏信息密度守卫是 v2.13 刻意决策，本版不扩大，必须原样保留。
  assert.ok(/if \(this\.toolsOpen && !this\.singleScreen\) \{/.test(pageSource),
    'MinimapAndZoom 的 singleScreen 守卫不得被本版误删');
  // 面板改 Scroll 防单屏内容超高，Edges 定位与面板宽度不变。
  assert.ok(/\.constraintSize\(\{ maxHeight: '60%' \}\)[\s\S]*?\.edgeEffect\(EdgeEffect\.Spring\)[\s\S]*?\.scrollBar\(BarState\.Off\)/.test(pageSource),
    '选项面板应用 Scroll + 60% 高度约束 + Spring 回弹 + 隐藏滚动条');
  assert.ok(/\.position\(\{ left: Space\.s4, bottom: Space\.s4 \+ Graph\.floatBtn \+ Space\.s2 \}\)/.test(pageSource),
    '面板 Edges 定位（left s4 / 底边距 floatBtn+s2）不得改变');
});

test('源级：v2.41 图谱红线不回归 —— 零 hilog / 零埋点，promptAction 不属于埋点（硬约束 16）', () => {
  assert.ok(!pageSource.includes('hilog'), '图谱页面不得写日志');
  assert.ok(!pageSource.includes('hiAppEvent'), '图谱页面不得埋点');
});

/* ------------------- v2.45 视图无可见节点即隐藏「全库 / 本篇」视角分段（AX-01 / AX-02） ------------------- */

test('源级：v2.45 BarRow 内 FocusChips 仅在当前视图有可见节点时渲染（AX-01）', () => {
  const barStart = pageSource.indexOf('BarRow() {');
  assert.ok(barStart >= 0, 'BarRow 构建器存在');
  const barEnd = pageSource.indexOf('@Builder', barStart);
  const barBody = pageSource.slice(barStart, barEnd);
  const chipsAt = barBody.indexOf('this.FocusChips()');
  assert.ok(chipsAt >= 0, 'BarRow 仍应构建 FocusChips（只加条件，不删构建器）');
  // 守卫用视图节点数 viewNoteCount：空库 / 筛选致空 / 未加载（初值 0）统一退场。
  // 2026-12-13：布局在途（layoutPending）例外保留，避免进页先退场再刷出的闪烁。
  const guard = barBody.slice(Math.max(0, chipsAt - 260), chipsAt);
  assert.ok(/if \(this\.viewNoteCount > 0 \|\| this\.layoutPending\) \{/.test(guard),
    'FocusChips 应被 viewNoteCount > 0 || layoutPending 的 if 守卫包裹');
});

test('源级：v2.45 守卫口径锁定 viewNoteCount，不得改回全量数据（AX-01 防漂移）', () => {
  const barStart = pageSource.indexOf('BarRow() {');
  const barEnd = pageSource.indexOf('@Builder', barStart);
  const barBody = pageSource.slice(barStart, barEnd);
  // 连注释一起扫：BarRow 内出现全量数据标识符即视为口径漂移（筛选致空时全量非 0 会错误保留）。
  assert.ok(!barBody.includes('fullData'),
    'BarRow 不得引用全量数据——筛选致空时全量仍非 0，会让空画面保留无意义的视角分段');
  // FocusChips / FocusChip / 统一点击入口保持 v2.41 语义，本版只改调用点渲染条件。
  assert.ok(/FocusChips\(\) \{[\s\S]*?this\.FocusChip\('全库', 'global', true\)/.test(pageSource),
    'FocusChips 构建器本体与「全库」分段保持不变');
  assert.ok(/this\.onFocusChipClick\(key, enabled\)/.test(pageSource),
    'v2.41 的 onFocusChipClick 统一入口（含禁用 toast）不得被本版破坏');
});

test('源级：Canvas 全透明停收口 Graph.transparent，页面不散写 #00000000（硬约束 17）', () => {
  assert.match(tokensSource, /static readonly transparent: string = '#00000000';/,
    'Tokens.Graph 必须定义全透明停常量');
  const transparentOccurrences = pageSource.split("'#00000000'").length - 1;
  assert.equal(transparentOccurrences, 0,
    'KnowledgeGraphPage 不得内联 #00000000，渐变全透明停统一走 Graph.transparent');
  assert.ok(pageSource.includes('Graph.transparent'), '页面必须消费 Graph.transparent');
});
