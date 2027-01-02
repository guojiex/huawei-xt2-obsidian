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

// 真源 Tokens 切片（只取 Graph 类），与 test_knowledge_graph 同口径。
const tokensSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));
const spaceStart = tokensSource.indexOf('export class Space');
const spaceEnd = tokensSource.indexOf('}', spaceStart);
const Space = runModule(transformSync(
  tokensSource.slice(spaceStart, spaceEnd + 1).replace('export class Space', 'class Space') +
  '\nmodule.exports = { Space };', { loader: 'ts', format: 'cjs' }).code).Space;
const graphStart = tokensSource.indexOf('export class Graph');
const Graph = runModule(transformSync(
  tokensSource.slice(graphStart).replace('export class Graph', 'class Graph') +
  '\nmodule.exports = { Graph };', { loader: 'ts', format: 'cjs' }).code, { Space }).Graph;

const mathSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/KnowledgeGraphDrawMath.ets', import.meta.url));
const pageSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/KnowledgeGraphPage.ets', import.meta.url));
const math = runModule(transformSync(
  mathSource.replace(/^import .*;\n/gm, '').replace(/^export /gm, '') +
  '\nmodule.exports = { hexWithAlpha, quadLengthOf, touchDistance, edgeControlPoint };',
  { loader: 'ts', format: 'cjs' }).code,
{
  Graph,
  KnowledgeGraphService: {
    quadPointAt: (ax, ay, cx, cy, bx, by, t) => {
      const u = 1 - t;
      return [
        u * u * ax + 2 * u * t * cx + t * t * bx,
        u * u * ay + 2 * u * t * cy + t * t * by
      ];
    }
  }
});

test('hexWithAlpha: #RRGGBB + alpha → rgba() 字符串，逐位保留小数', () => {
  assert.equal(math.hexWithAlpha('#FF8000', 0.5), 'rgba(255,128,0,0.5)');
  assert.equal(math.hexWithAlpha('#000000', 0), 'rgba(0,0,0,0)');
  assert.equal(math.hexWithAlpha('#FFFFFF', 1), 'rgba(255,255,255,1)');
  assert.equal(math.hexWithAlpha('#0A141E', 0.16), 'rgba(10,20,30,0.16)');
});

test('quadLengthOf: 直线控制点长度等于线段长，弯曲线长介于弦长与控制多边形之间', () => {
  const straight = math.quadLengthOf({ x: 0, y: 0 }, [5, 0], { x: 10, y: 0 });
  assert.ok(Math.abs(straight - 10) < 1e-6, '直线应约等于 10，实际 ' + straight);
  const curved = math.quadLengthOf({ x: 0, y: 0 }, [5, 10], { x: 10, y: 0 });
  assert.ok(curved > 10, '弯曲应大于弦长');
  assert.ok(curved < 2 * Math.sqrt(25 + 100), '弯曲应小于两条控制边之和');
  assert.equal(math.quadLengthOf({ x: 3, y: 4 }, [3, 4], { x: 3, y: 4 }), 0);
});

test('touchDistance: 欧氏距离，支持负数与零点', () => {
  assert.equal(math.touchDistance(0, 0, 3, 4), 5);
  assert.equal(math.touchDistance(-1, -1, -1, -1), 0);
  assert.equal(math.touchDistance(2, 5, 2, 1), 4);
});

test('edgeControlPoint: 水平边中点沿垂直方向偏移 ±min(edgeBend*len, edgeBendMax)，零长边回落中点', () => {
  const expected = Math.min(Graph.edgeBend * 10, Graph.edgeBendMax);
  const up = math.edgeControlPoint(0, 0, 10, 0, 1);
  assert.equal(up[0], 5);
  assert.ok(Math.abs(up[1] - expected) < 1e-9);
  const down = math.edgeControlPoint(0, 0, 10, 0, -1);
  assert.equal(down[0], 5);
  assert.ok(Math.abs(down[1] + expected) < 1e-9);
  // 超长边被 edgeBendMax 钳制。
  const long = math.edgeControlPoint(0, 0, 100000, 0, 1);
  assert.ok(Math.abs(long[1] - Graph.edgeBendMax) < 1e-9, '偏移应被 edgeBendMax 钳制');
  // 零长边不除零。
  const zero = math.edgeControlPoint(4, 6, 4, 6, 1);
  assert.equal(zero.length, 2);
  assert.equal(zero[0], 4);
  assert.equal(zero[1], 6);
  // 垂直边：法线转成水平偏移。
  const vertical = math.edgeControlPoint(0, 0, 0, 10, 1);
  assert.ok(Math.abs(vertical[0] + expected) < 1e-9);
  assert.equal(vertical[1], 5);
});

test('源级：知识图谱画布数学已外移纯模块，页面保留绘图编排', () => {
  assert.match(pageSource, /from '\.\.\/model\/KnowledgeGraphDrawMath';/);
  for (const name of ['hexWithAlpha(', 'quadLengthOf(', 'touchDistance(', 'edgeControlPoint(']) {
    assert.ok(pageSource.includes(name), '页面应调用 ' + name);
  }
  for (const gone of ['private hexWithAlpha(', 'private quadLengthOf(', 'private touchDist(']) {
    assert.ok(!pageSource.includes(gone), '页面不应再定义 ' + gone);
  }
  assert.ok(mathSource.includes('export function hexWithAlpha(')
    && mathSource.includes('export function quadLengthOf(')
    && mathSource.includes('export function touchDistance(')
    && mathSource.includes('export function edgeControlPoint('));
  assert.ok(!/hilog|hiAppEvent|console\./.test(mathSource.replace(/\/\*[\s\S]*?\*\//g, '')),
    '纯数学模块不得写日志或埋点');
});
