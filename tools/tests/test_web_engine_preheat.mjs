import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// 冷启动优化 §8：EntryAbility 在工作区 NWeb 创建前预热 ArkWeb 内核。
// 这些断言锁定 SDK JSDoc 的硬约束（@ohos.web.webview.d.ts，@since 9 / API 26 可用）：
// 全局一次、禁止异步线程（否则系统崩溃）、预热失败不得阻断启动，以及「不进首帧关键路径」
// 这一本仓自己的落点决策。源码级走查，真正的体感收益由用户在 XT2 真机复测。
const source = readSourceFile(
  new URL('../../entry/src/main/ets/entryability/EntryAbility.ets', import.meta.url));

function methodBody(startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  assert.ok(start >= 0, `找不到方法起点：${startMarker}`);
  const end = source.indexOf(endMarker, start);
  assert.ok(end > start, `找不到方法终点：${endMarker}`);
  return source.slice(start, end);
}

test('EntryAbility imports webview from @kit.ArkWeb and calls the static kernel preload API', () => {
  assert.match(source, /import\s*\{\s*webview\s*\}\s*from\s*'@kit\.ArkWeb';/);
  assert.match(source, /webview\.WebviewController\.initializeWebEngine\(\);/);
  // 只允许用官方内核预加载，不引入 prepareForPageLoad（本仓页面是 resource://rawfile，预连接无意义）。
  assert.doesNotMatch(source, /prepareForPageLoad/);
  assert.doesNotMatch(source, /setLazyInitializeWebEngine/);
});

test('kernel preload runs at most once per process behind a boolean guard', () => {
  const body = methodBody('  private preheatWebEngine(): void {', '\n  onWindowStageDestroy(): void {');
  assert.match(body, /if \(this\.webEnginePreheatStarted\) \{\s*return;\s*\}/);
  assert.match(body, /this\.webEnginePreheatStarted = true;/);
  // 全工程只应有一次真实 API 调用（在 preheatWebEngine 内；注释里的方法名不计入）。
  const calls = source.match(/webview\.WebviewController\.initializeWebEngine\(\);/g) ?? [];
  assert.equal(calls.length, 1, 'initializeWebEngine 只能被调用一次');
  assert.match(source, /private webEnginePreheatStarted: boolean = false;/);
});

test('kernel preload stays on the main thread — no TaskPool/background thread, only a setTimeout(0) hop', () => {
  // SDK 原文：initializeWebEngine cannot be called in an asynchronous thread, otherwise the
  // system breaks down. 预热方法整体跑在主线程，只能经主线程 setTimeout 回调进入。
  // 断言收窄到预热方法体，避免被文件里其他无关代码或注释干扰。
  const preheatBody = methodBody('  private preheatWebEngine(): void {',
    '\n  onWindowStageDestroy(): void {');
  assert.doesNotMatch(preheatBody, /taskpool|TaskPool|new Worker|ThreadWorker/);
  const schedule = methodBody('    // 冷启动优化 §8', '\n  }\n\n  /**\n   * 冷启动预热 ArkWeb 内核');
  assert.match(schedule, /setTimeout\(\(\): void => \{\s*this\.preheatWebEngine\(\);\s*\}, 0\);/);
});

test('preheat is scheduled after loadContent returns, keeping it out of the first-frame critical path', () => {
  const loadContentAt = source.indexOf('windowStage.loadContent(this.resolveInitialPage()');
  const scheduleAt = source.indexOf('this.preheatWebEngine();');
  assert.ok(loadContentAt >= 0 && scheduleAt > loadContentAt,
    '预热安排必须在 loadContent 触发之后，不能挡首帧');
  // 备份恢复失败走 loadContent(恢复页) 后 early return，那条路径不得安排预热。
  const recoveryReturnAt = source.indexOf("windowStage.loadContent('pages/ApplicationBackupRecoveryPage'");
  assert.ok(recoveryReturnAt >= 0);
  assert.ok(recoveryReturnAt < loadContentAt);
});

test('a preload failure is swallowed so app startup never depends on ArkWeb preheating', () => {
  const body = methodBody('  private preheatWebEngine(): void {', '\n  onWindowStageDestroy(): void {');
  const tryAt = body.indexOf('try {');
  const callAt = body.indexOf('initializeWebEngine()');
  const catchAt = body.indexOf('} catch (error) {');
  assert.ok(tryAt >= 0 && callAt > tryAt && catchAt > callAt,
    'initializeWebEngine 必须包在 try/catch 内');
  assert.match(body, /hilog\.error\(/);
  // catch 内只记录、不 rethrow。
  const catchBlock = body.slice(catchAt);
  assert.doesNotMatch(catchBlock, /throw\s/);
});
