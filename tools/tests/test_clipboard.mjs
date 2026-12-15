import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

// 切片跳过 import 区，pasteboard / promptAction 由 globals 桩提供。
const source = readSourceFile(
  new URL('../../entry/src/main/ets/common/Clipboard.ets', import.meta.url));
const start = source.indexOf('export async function copyPlainText');
assert.ok(start >= 0, '找不到 copyPlainText 起点');

function loadFlow(pasteboardStub) {
  const toasts = [];
  const failureCallbacks = [];
  const globals = {
    module: { exports: {} },
    pasteboard: pasteboardStub,
    promptAction: { showToast: (p) => toasts.push(p.message) }
  };
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { copyPlainText };', { loader: 'ts', format: 'cjs' }).code;
  vm.runInContext(code, vm.createContext(globals));
  return { fn: globals.module.exports.copyPlainText, toasts, failureCallbacks };
}

const okBoard = {
  MIMETYPE_TEXT_PLAIN: 'text/plain',
  getSystemPasteboard: () => ({
    setData: async () => undefined
  }),
  createData: (mimeType, value) => ({ mimeType, value })
};

test('copyPlainText：成功路径写 text/plain 并提示成功文案', async () => {
  const writes = [];
  const stub = {
    MIMETYPE_TEXT_PLAIN: 'text/plain',
    getSystemPasteboard: () => ({
      setData: async (data) => writes.push(data)
    }),
    createData: (mimeType, value) => ({ mimeType, value })
  };
  const { fn, toasts } = loadFlow(stub);
  await fn('正文', '已复制', '复制失败');
  assert.deepEqual(writes, [{ mimeType: 'text/plain', value: '正文' }]);
  assert.deepEqual(toasts, ['已复制']);
});

test('copyPlainText：剪贴板抛错时提示失败文案、绝不向上抛，并触发 onFailure', async () => {
  const failingBoard = {
    MIMETYPE_TEXT_PLAIN: 'text/plain',
    getSystemPasteboard: () => ({
      setData: async () => { throw new Error('board unavailable'); }
    }),
    createData: okBoard.createData
  };
  const { fn, toasts } = loadFlow(failingBoard);
  let failureFired = 0;
  await assert.doesNotReject(fn('x', '已复制', '复制失败', () => { failureFired++; }));
  assert.deepEqual(toasts, ['复制失败']);
  assert.equal(failureFired, 1);
});

test('copyPlainText：未传 onFailure 时失败也只提示，不抛错', async () => {
  const failingBoard = {
    MIMETYPE_TEXT_PLAIN: 'text/plain',
    getSystemPasteboard: () => ({
      setData: async () => { throw new Error('board unavailable'); }
    }),
    createData: okBoard.createData
  };
  const { fn, toasts } = loadFlow(failingBoard);
  await assert.doesNotReject(fn('x', '已复制', '复制失败'));
  assert.deepEqual(toasts, ['复制失败']);
});

test('源级：模块是统一出口，四个原调用方不再直连 pasteboard', () => {
  assert.ok(!source.includes('this.'), '纯函数模块不得出现 this');
  const files = [
    'entry/src/main/ets/pages/Index.ets',
    'entry/src/main/ets/components/BlockPropertyPanel.ets',
    'entry/src/main/ets/components/VaultImagePaneView.ets',
    'entry/src/main/ets/components/SettingsView.ets'
  ];
  for (const rel of files) {
    const text = readSourceFile(new URL('../../' + rel, import.meta.url));
    assert.ok(!text.includes('getSystemPasteboard'), rel + ' 不得再直连 getSystemPasteboard');
    assert.ok(text.includes('copyPlainText'), rel + ' 必须消费统一出口');
  }
});
