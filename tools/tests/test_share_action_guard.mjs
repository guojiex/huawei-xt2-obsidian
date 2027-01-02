import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const userErrorSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/UserErrorMessages.ets', import.meta.url));
const guardSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ShareActionGuard.ets', import.meta.url));
// 与既有分享弹窗测试同口径：shareFailureMessage 在宿主域创建（Error 的 instanceof 才是同 realm）。
const userErrorCode = transformSync(`
${userErrorSource.replace(/^export /gm, '')}
module.exports = { shareFailureMessage };
`, { loader: 'ts', format: 'cjs' }).code;
const userErrorModule = { exports: {} };
new Function('module', 'exports', userErrorCode)(userErrorModule, userErrorModule.exports);
const { shareFailureMessage } = userErrorModule.exports;
const guardCode = transformSync(`
${guardSource.replace(/^import .*;\n/gm, '').replace(/^export /gm, '')}
module.exports = { ShareActionGuard };
`, { loader: 'ts', format: 'cjs' }).code;
const moduleObj = { exports: {} };
vm.runInContext(guardCode, vm.createContext({
  module: moduleObj, exports: moduleObj.exports, shareFailureMessage
}));
const { ShareActionGuard } = moduleObj.exports;

function createHarness(options = {}) {
  const state = { busy: !!options.busy, error: options.error ?? '', calls: [] };
  return {
    state,
    handlers: {
      setBusy: (busy) => {
        state.busy = busy;
        state.calls.push(['busy', busy]);
      },
      clearError: () => {
        state.error = '';
        state.calls.push(['clear']);
      },
      setError: (message) => {
        state.error = message;
        state.calls.push(['error', message]);
      }
    }
  };
}

test('ShareActionGuard.run: 正常执行走 置忙 → 清错误 → 执行 → 复位', async () => {
  const { state, handlers } = createHarness({ error: '旧错误' });
  let ran = 0;
  await ShareActionGuard.run(state.busy, handlers.setBusy, handlers.clearError, handlers.setError,
    'handoff', async () => {
      ran++;
      assert.equal(state.busy, true);
      assert.equal(state.error, '');
    });
  assert.equal(ran, 1);
  assert.equal(state.busy, false);
  assert.equal(state.error, '');
  assert.deepEqual(state.calls, [['busy', true], ['clear'], ['busy', false]]);
});

test('ShareActionGuard.run: 忙碌期间再次调用直接返回，不改状态也不执行动作', async () => {
  const { state, handlers } = createHarness({ busy: true, error: '保留' });
  let ran = 0;
  await ShareActionGuard.run(state.busy, handlers.setBusy, handlers.clearError, handlers.setError,
    'handoff', async () => { ran++; });
  assert.equal(ran, 0);
  assert.equal(state.busy, true);
  assert.equal(state.error, '保留');
  assert.deepEqual(state.calls, []);
});

test('ShareActionGuard.run: 动作抛出后写入真实错误信息并在 finally 复位', async () => {
  const { state, handlers } = createHarness();
  await ShareActionGuard.run(state.busy, handlers.setBusy, handlers.clearError, handlers.setError,
    'handoff', async () => { throw new Error('target unavailable'); });
  assert.equal(state.busy, false);
  assert.equal(state.error, 'target unavailable');
  assert.deepEqual(state.calls, [['busy', true], ['clear'], ['error', 'target unavailable'], ['busy', false]]);
});

test('ShareActionGuard.run: 空错误信息按 phase 回退阶段说明，不串用其它阶段文案', async () => {
  for (const [phase, expected] of [
    ['file_prepare', /文件准备失败/],
    ['text_prepare', /文本准备失败/],
    ['image_prepare', /长图准备失败/],
    ['handoff', /系统分享交接未完成/]
  ]) {
    const { state, handlers } = createHarness();
    await ShareActionGuard.run(state.busy, handlers.setBusy, handlers.clearError, handlers.setError,
      phase, async () => { throw new Error(''); });
    assert.equal(state.busy, false);
    assert.match(state.error, expected, phase);
  }
});

test('v2.119 源级：4 个分享弹窗的 share / confirm / retry 统一走 ShareActionGuard.run', () => {
  const dialogs = ['ShareFilePreviewDialog', 'ShareTextPreviewDialog', 'ShareImagePreviewDialog',
    'SharePdfPreviewDialog'];
  for (const name of dialogs) {
    const source = readSourceFile(
      new URL(`../../entry/src/main/ets/components/${name}.ets`, import.meta.url));
    assert.match(source, /import \{ ShareActionGuard \} from '\.\.\/model\/ShareActionGuard';/, name);
    assert.match(source, /ShareActionGuard\.run\(/, name);
  }
  const file = readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareFilePreviewDialog.ets', import.meta.url));
  const text = readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareTextPreviewDialog.ets', import.meta.url));
  assert.doesNotMatch(file, /shareFailureMessage/, '文件预览不再内联错误映射');
  assert.doesNotMatch(text, /shareFailureMessage/, '文本预览不再内联错误映射');
  // 图片 / PDF 的 generatePreview 仍保留自定义阶段（取消过滤 / regeneratePending），只复用 share。
  for (const [name, source] of [['ShareImagePreviewDialog', readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareImagePreviewDialog.ets', import.meta.url))],
    ['SharePdfPreviewDialog', readSourceFile(
      new URL('../../entry/src/main/ets/components/SharePdfPreviewDialog.ets', import.meta.url))]]) {
    assert.match(source, /generatePreview\(\): Promise<void>/, name + ' 仍保留自定义生成链');
    assert.ok(source.indexOf('ShareActionGuard.run(') > source.indexOf('generatePreview(): Promise<void>'),
      name + ' 的 ShareActionGuard 只用于 share');
  }
});
