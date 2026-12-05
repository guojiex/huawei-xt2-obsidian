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

/* --- 真源切片：Graph 常量（Tokens.ets）与显示名（NoteDisplayName.ets）--- */

const tokensSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));
const graphStart = tokensSource.indexOf('export class Graph');
assert.ok(graphStart >= 0, '找不到 Graph 类体（Tokens.ets）');
const Graph = runModule(transformSync(
  tokensSource.slice(graphStart).replace('export class Graph', 'class Graph') +
  '\nmodule.exports = { Graph };', { loader: 'ts', format: 'cjs' }).code).Graph;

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

test('buildData：顶层文件夹按名排序依次取色，同组同色，超 6 色回绕', () => {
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
  // 7 个不同顶层文件夹 → toneIndex 0–5 后回绕到 0。
  const wide = KGS.buildData(
    ['a/1.md', 'b/1.md', 'c/1.md', 'd/1.md', 'e/1.md', 'f/1.md', 'g/1.md'], []);
  const tones = wide.nodes.map((node) => node.toneIndex);
  assert.deepEqual(plain(tones), [0, 1, 2, 3, 4, 5, 0]);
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

test('edgeControlPoint：中点垂直偏移 ±0.13，方向由边键哈希奇偶决定', () => {
  const even = KGS.edgeControlPoint(0, 0, 100, 0, 'even-key');
  const odd = KGS.edgeControlPoint(0, 0, 100, 0, 'odd-key');
  // 水平边：控制点 x=中点 50，y=±13；两条不同键至少一条非零且方向由哈希奇偶定。
  assert.equal(even[0], 50);
  assert.equal(odd[0], 50);
  assert.ok(Math.abs(even[1]) === 13 || Math.abs(odd[1]) === 13);
  const sign = (KGS.hashOf('even-key') & 1) === 1 ? 13 : -13;
  assert.equal(even[1], sign);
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
const pageSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/KnowledgeGraphPage.ets', import.meta.url));
const wikiSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/WikiLinkService.ets', import.meta.url));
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
  assert.ok((indexSource.match(/if \(this\.vaultHasWikiLinks\) \{/g) || []).length >= 2,
    '「在图谱中查看」与「知识图谱」两处菜单入口必须由 vaultHasWikiLinks 闸门');
});
