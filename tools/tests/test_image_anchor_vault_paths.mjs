import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

/** vm realm 数组原型与主 realm 不同，deepEqual 会假阴性，统一 JSON 归一。 */
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

test('resolveImageSourceRange：行内区间优先、块区间兜底、双非法提示并返回 [-1,-1]', () => {
  const toasts = [];
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/common/ImageAnchor.ets', import.meta.url));
  const start = source.indexOf('export function resolveImageSourceRange');
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { resolveImageSourceRange };', {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({
    module: { exports: {} },
    promptAction: { showToast: (p) => toasts.push(p.message) }
  });
  vm.runInContext(code, context);
  const { resolveImageSourceRange } = context.module.exports;

  // 合法行内区间（落在块区间内）→ 行内优先。
  const inline = { from: 10, to: 100, inlineIndex: 2, itemFrom: 30, itemTo: 40 };
  assert.deepEqual(plain(resolveImageSourceRange('left', inline)), [30, 40]);

  // 无行内标注但块区间合法 → 块兜底。
  const blockOnly = { from: 10, to: 100, inlineIndex: -1, itemFrom: -1, itemTo: 0 };
  assert.deepEqual(plain(resolveImageSourceRange('left', blockOnly)), [10, 100]);

  // 行内越出块区间 → 不信行内，退回块。
  const overflow = { from: 10, to: 100, inlineIndex: 0, itemFrom: 5, itemTo: 40 };
  assert.deepEqual(plain(resolveImageSourceRange('left', overflow)), [10, 100]);

  // 双非法 → 提示 + [-1,-1]。
  const invalid = { from: -1, to: 0, inlineIndex: -1, itemFrom: -1, itemTo: 0 };
  assert.deepEqual(plain(resolveImageSourceRange('left', invalid)), [-1, -1]);
  assert.deepEqual(toasts, ['图片定位信息已失效，请重新点按图片']);
});

test('vaultAbsolutePathFor：正常透传绝对路径，空参与异常都收敛为 null 且不抛', async () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/common/VaultPaths.ets', import.meta.url));
  const start = source.indexOf('export function vaultAbsolutePathFor');
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { vaultAbsolutePathFor };', {
    loader: 'ts',
    format: 'cjs'
  }).code;

  const okRegistry = {
    accessFor: (id) => ({
      absolutePathFor: (rel) => '/sandbox/' + id + '/' + rel
    })
  };
  const ctx1 = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, ctx1);
  assert.equal(ctx1.module.exports.vaultAbsolutePathFor(okRegistry, 'v1', 'a/b.png'),
    '/sandbox/v1/a/b.png');
  assert.equal(ctx1.module.exports.vaultAbsolutePathFor(okRegistry, '', 'a.png'), null);
  assert.equal(ctx1.module.exports.vaultAbsolutePathFor(okRegistry, 'v1', ''), null);

  const throwingRegistry = { accessFor: () => { throw new Error('no access'); } };
  assert.equal(
    ctx1.module.exports.vaultAbsolutePathFor(throwingRegistry, 'v1', 'a.png'), null);
});

test('源级：Index 两个私有方法已删除，改为消费 common 模块', () => {
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.ok(!indexSource.includes('private resolveImageSourceRange('));
  assert.ok(!indexSource.includes('private vaultAbsolutePathFor('));
  assert.match(indexSource, /from '\.\.\/common\/ImageAnchor'/);
  assert.match(indexSource, /from '\.\.\/common\/VaultPaths'/);
});
