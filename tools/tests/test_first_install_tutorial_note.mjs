import assert from 'node:assert/strict';
import looseAssert from 'node:assert';
import { test } from 'node:test';
import fs from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const source = fs.readFileSync(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
const start = source.indexOf('  private async initializeWorkspaceSession(): Promise<void> {');
const end = source.indexOf('\n  private restoreWorkspaceScrollPositions(): void {', start);
assert.ok(start >= 0 && end > start, 'could not find workspace initialization method');
const method = source.slice(start, end).replace('  private async initializeWorkspaceSession()',
  '  async initializeWorkspaceSession()');
const durationStart = source.indexOf('  private workspaceMotionParams(): AnimateParam {');
const durationEnd = source.indexOf('\n  private topViewMotionParams(): AnimateParam {', durationStart);
assert.ok(durationStart >= 0 && durationEnd > durationStart, 'could not find workspace motion params method');
const durationMethod = source.slice(durationStart, durationEnd).replace('  private workspaceMotionParams()',
  '  workspaceMotionParams()');
const code = transformSync(`class IndexHarness { ${durationMethod} ${method} }\nmodule.exports = IndexHarness;`, {
  loader: 'ts',
  format: 'cjs'
}).code;
const switchStart = source.indexOf('  private async switchVault(id: string): Promise<void> {');
const switchEnd = source.indexOf('\n  private doCreateVault(', switchStart);
assert.ok(switchStart >= 0 && switchEnd > switchStart, 'could not find vault switch method');
const switchMethod = source.slice(switchStart, switchEnd).replace('  private async switchVault',
  '  async switchVault');
const switchCode = transformSync(`class VaultSwitchHarness { ${switchMethod} }\nmodule.exports = VaultSwitchHarness;`, {
  loader: 'ts',
  format: 'cjs'
}).code;

function createHarness({ readable = true, saved = true, onRead = null, onWait = null } = {}) {
  const calls = [];
  const registry = {
    firstInstallNotePath: () => '00_开始/快速上手.md',
    currentId: () => 'tutorial',
    markFirstInstallNoteOpened: () => { calls.push('mark-opened'); return true; }
  };
  const context = vm.createContext({
    module: { exports: {} },
    VaultRegistry: { get: () => registry },
    SAMPLE_VAULT_ID: 'tutorial',
    Motion: { durNav: 240, springStandard: 'spring-standard' },
    Curve: { Linear: 'linear' }
  });
  vm.runInContext(code, context);
  const IndexHarness = context.module.exports;
  const index = new IndexHarness();
  index.workspaceSessionRestoreStarted = false;
  index.pendingWorkspaceSession = null;
  index.navigationAnimationsEnabled = false;
  index.workspaceInitialRenderReady = false;
  index.splitDragging = false;
  index.currentFilePath = '';
  index.waitForInitialWorkspaceSurfaces = async () => {
    if (typeof onWait === 'function') await onWait();
  };
  index.readAndPush = async (path) => {
    calls.push(`open:${path}`);
    if (typeof onRead === 'function') onRead();
    return path.length === 0 || readable;
  };
  index.flushWorkspaceSessionSave = () => { calls.push('save-session'); return saved; };
  // v2.93：首屏恢复完成后再补完迁移，本文件不涉及迁移，挂空实现。
  index.sweepCommittedMigrations = () => {};
  return { index, calls };
}

test('workspace navigation stays unanimated through first-session restore, then enables the spring curve', async () => {
  const observedParams = [];
  const { index } = createHarness({ onRead: () => observedParams.push(index.workspaceMotionParams()) });

  // v2.26：首屏就绪前 duration 0 + 线性直跟，不套弹簧（沿用旧 duration:0 门控语义）。
  // 用 looseAssert.deepEqual：harness 在独立 vm realm 里构造对象，原型不同，strict 会触发引用不等。
  looseAssert.deepEqual(index.workspaceMotionParams(), { duration: 0, curve: 'linear' });
  await index.initializeWorkspaceSession();

  looseAssert.deepEqual(observedParams, [{ duration: 0, curve: 'linear' }]);
  assert.equal(index.navigationAnimationsEnabled, true);
  // 就绪后改走弹簧；弹簧忽略 duration（api_notes AU1），故参数里不带 duration。
  looseAssert.deepEqual(index.workspaceMotionParams(), { curve: 'spring-standard' });
});

test('first install opens the tutorial note and clears its marker only after a saved workspace snapshot', async () => {
  const { index, calls } = createHarness();

  await index.initializeWorkspaceSession();

  assert.equal(index.currentFilePath, '00_开始/快速上手.md');
  assert.equal(index.workspaceInitialRenderReady, true);
  assert.deepEqual(calls, ['open:00_开始/快速上手.md', 'save-session', 'mark-opened']);
});

test('failed workspace snapshot leaves the first-install marker for the next launch', async () => {
  const { index, calls } = createHarness({ saved: false });

  await index.initializeWorkspaceSession();

  assert.equal(index.currentFilePath, '00_开始/快速上手.md');
  assert.equal(index.workspaceInitialRenderReady, true);
  assert.deepEqual(calls, ['open:00_开始/快速上手.md', 'save-session']);
});

test('missing tutorial note falls back to an empty workspace without clearing its marker', async () => {
  const { index, calls } = createHarness({ readable: false });

  await index.initializeWorkspaceSession();

  assert.equal(index.currentFilePath, '');
  assert.equal(index.workspaceInitialRenderReady, true);
  assert.deepEqual(calls, ['open:00_开始/快速上手.md', 'open:']);
});

test('cold-start workspace stays covered until its visible Web surface is ready', async () => {
  let finishSurfaceWait;
  const { index } = createHarness({ onRead: () => {} });
  index.waitForInitialWorkspaceSurfaces = () => new Promise((resolve) => {
    finishSurfaceWait = resolve;
  });

  const restoration = index.initializeWorkspaceSession();
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(index.workspaceInitialRenderReady, false);

  finishSurfaceWait();
  await restoration;
  assert.equal(index.workspaceInitialRenderReady, true);
});

test('switching libraries persists the new empty workspace even when the switch starts in a secondary view', async () => {
  const calls = [];
  let currentVaultId = 'tutorial';
  const context = vm.createContext({
    module: { exports: {} },
    VaultRegistry: { get: () => ({
      setCurrent(id) { currentVaultId = id; },
      currentId: () => currentVaultId
    }) }
  });
  vm.runInContext(switchCode, context);
  const VaultSwitchHarness = context.module.exports;
  const index = new VaultSwitchHarness();
  index.currentVaultId = 'tutorial';
  index.topView = 'vaults';
  index.workspaceSessionSavingEnabled = false;
  index.flushWorkspaceSaves = async () => true;
  index.refreshSharedEditability = async () => {};
  // v1.47 47.4（进行中）switchVault 先取目标库工作区会话：无历史会话时走原「清空双栏」路径
  index.ensureWorkspaceSessionStore = () => {};
  index.workspaceSessionStore = { loadFor: () => null };
  index.stopWorkspaceSessionSaving = () => { index.workspaceSessionSavingEnabled = false; };
  index.refreshFromRegistry = () => { index.currentVaultId = currentVaultId; };
  index.readAndPush = async () => true;
  index.readRightAndPush = async () => true;
  index.flushWorkspaceSessionSave = (force) => {
    calls.push({ force, enabled: index.workspaceSessionSavingEnabled });
    return true;
  };
  // v1.58 58.2：switchVault 成功尾部会安排连写条空闲重算（原生弹窗数据源）
  index.scheduleIdleStatsRefresh = () => {};
  // 后续版本在 switchVault 上追加的清理 / 复查 / 失败反馈依赖（与本用例断言无关，挂空实现）。
  index.discardQuickNoteIfBlank = async () => {};
  index.scheduleWikiLinkPresenceRefresh = () => {};
  index.showFailureFeedback = () => {};
  index.setSidebarCollapsed = () => {};
  index.setDrawerOpen = () => {};
  index.restoreWorkspaceScrollPositions = () => {};
  index.leftOpenRequestId = 0;
  index.rightOpenRequestId = 0;
  index.toastRegistryError = (title, error) => { throw new Error(`${title}: ${error.message}`); };

  await index.switchVault('local');

  assert.equal(index.currentVaultId, 'local');
  assert.deepEqual(calls, [{ force: true, enabled: true }]);
});
