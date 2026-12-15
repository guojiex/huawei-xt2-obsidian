import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/ImageOcrFlow.ets', import.meta.url));
const start = source.indexOf('export async function handleImageOcrRequest');
assert.ok(start >= 0, '找不到 handleImageOcrRequest 起点');

function loadFlow(overrides) {
  const delivered = [];
  const bridge = {
    deliverImageOcrResult: (requestId, ok, textB64, messageB64) =>
      delivered.push({ requestId, ok, textB64, messageB64 })
  };
  const globals = {
    module: { exports: {} },
    BridgeCodec: { encode: (s) => 'enc:' + s },
    vaultAbsolutePathFor: overrides.absPathResolver,
    CoreVisionService: {
      recognizeImageText: overrides.recognize ?? (async () => '识别文本')
    }
  };
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { handleImageOcrRequest };', {
    loader: 'ts',
    format: 'cjs'
  }).code;
  vm.runInContext(code, vm.createContext(globals));
  return { fn: globals.module.exports.handleImageOcrRequest, delivered, bridge };
}

const registry = {};

test('当前笔记不可用：不触达服务，回推 ok=false 通用文案', async () => {
  const { fn, delivered, bridge } = loadFlow({
    absPathResolver: () => '/abs/a.png'
  });
  await fn(registry, bridge, 1, '', 'note.md', 'a.png');
  await fn(registry, bridge, 2, 'v1', '', 'a.png');
  assert.equal(delivered.length, 2);
  assert.deepEqual(delivered.map((d) => d.messageB64),
    ['enc:当前笔记不可用', 'enc:当前笔记不可用']);
  assert.ok(delivered.every((d) => d.ok === false));
});

test('绝对路径解析失败：回推「图片不可用」，不触达识别服务', async () => {
  let called = 0;
  const { fn, delivered, bridge } = loadFlow({
    absPathResolver: () => null,
    recognize: async () => { called++; return 'x'; }
  });
  await fn(registry, bridge, 3, 'v1', 'note.md', 'a.png');
  assert.equal(called, 0);
  assert.equal(delivered[0].messageB64, 'enc:图片不可用，无法识别');
});

test('识别成功：正文经 BridgeCodec 回推 ok=true', async () => {
  const { fn, delivered, bridge } = loadFlow({
    absPathResolver: () => '/abs/a.png'
  });
  await fn(registry, bridge, 4, 'v1', 'note.md', 'a.png');
  assert.equal(delivered[0].ok, true);
  assert.equal(delivered[0].textB64, 'enc:识别文本');
  assert.equal(delivered[0].messageB64, '');
});

test('识别抛错：回推可重试文案且不向上抛，正文零改动', async () => {
  const { fn, delivered, bridge } = loadFlow({
    absPathResolver: () => '/abs/a.png',
    recognize: async () => { throw new Error('kit timeout'); }
  });
  await assert.doesNotReject(fn(registry, bridge, 5, 'v1', 'note.md', 'a.png'));
  assert.equal(delivered[0].ok, false);
  assert.equal(delivered[0].messageB64, 'enc:识别失败，请重试');
  assert.ok(!delivered[0].messageB64.includes('kit timeout'), '失败细节不跨桥（硬约束 16）');
});

test('源级：flow 不埋点不打日志，Index 保留同名薄方法并注入 pane 上下文', () => {
  assert.ok(!source.includes('hilog') && !source.includes('hiAppEvent'));
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.match(indexSource, /from '\.\.\/model\/ImageOcrFlow'/);
  assert.ok(indexSource.includes('private async handleImageOcrRequest('));
});
