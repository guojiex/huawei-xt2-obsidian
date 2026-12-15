import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

test('recordArea：Area 数值字段写入 [x,y,w,h]，字符串 / 缺省归一为 0', () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/common/PopupGeometry.ets', import.meta.url));
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  const { recordArea } = context.module.exports;

  const target = [9, 9, 9, 9];
  recordArea(target, {
    globalPosition: { x: 12, y: 34 },
    width: 100,
    height: 200
  });
  assert.deepEqual(target, [12, 34, 100, 200]);

  const fallback = [1, 1, 1, 1];
  recordArea(fallback, {
    globalPosition: { x: '12vp', y: undefined },
    width: '100%',
    height: null
  });
  assert.deepEqual(fallback, [0, 0, 0, 0]);
  assert.ok(!source.includes('this.'), '纯函数模块不得出现 this');
});

test('waitForPreviewReady：bridge 先就绪与超时先到都 resolve，且不 reject', async () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/common/PreviewReady.ets', import.meta.url));
  const start = source.indexOf('export function waitForPreviewReady');
  assert.ok(start >= 0, '找不到 waitForPreviewReady 起点');
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { waitForPreviewReady };', { loader: 'ts', format: 'cjs' }).code;
  const context = vm.createContext({
    module: { exports: {} },
    setTimeout: (fn, ms) => setTimeout(fn, ms),
    clearTimeout: (id) => clearTimeout(id),
    Promise
  });
  vm.runInContext(code, context);
  const { waitForPreviewReady } = context.module.exports;

  // 立即就绪：正常 resolve。
  let settled = false;
  await waitForPreviewReady({ waitUntilReady: async () => undefined }, 50).then(() => { settled = true; });
  assert.equal(settled, true);

  // 永不就绪：超时（20ms）兜底 resolve，不挂起也不 reject。
  const startTs = Date.now();
  await assert.doesNotReject(
    waitForPreviewReady({ waitUntilReady: () => new Promise(() => {}) }, 20));
  assert.ok(Date.now() - startTs >= 15, '必须等到超时窗口附近才返回');
});

test('源级：Index 三个方法已删除，改为消费 common 模块', () => {
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  for (const removed of [
    'private waitForPreviewReady(',
    'private shareLayoutWidthVp(',
    'private recordFormatArea('
  ]) {
    assert.ok(!indexSource.includes(removed), 'Index 残留已外移方法：' + removed);
  }
  assert.match(indexSource, /from '\.\.\/common\/PreviewReady'/);
  assert.match(indexSource, /from '\.\.\/common\/ShareLayout'/);
  assert.match(indexSource, /from '\.\.\/common\/PopupGeometry'/);
});
