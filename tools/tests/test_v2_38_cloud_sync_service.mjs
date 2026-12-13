// v2.38 需求 38.2/38.3/38.4 —— CloudSyncService 设备无关编排层回归。
//
// 守护的设计底线：
//   1. CloudSyncService 零 @kit import：FileSync / CloudFileCache / manifest 都由命名端口注入，
//      这里用假端口回放，真机行为隔离在 CloudSyncDevice（另有源码断言守护，不进 vm）；
//   2. triggerSync 节流（10s 窗口，过频不发起 start）、成败都回灌四态状态机；
//   3. progress 回调的 ErrorType（1-8）与 start 拒绝的 2240000x 是两套编号，必须翻译；
//   4. prepareCloudRead：仅云端（location=2）才缓存，双端/仅本地直接读；并发闸 ≤10、同 URI 去重、
//      失败返 failed 带码，绝不返回空内容冒充成功；
//   5. manifest 发现 / 登记 / 墓碑的读-改-写接线，null / 损坏清单安全退化。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

/**
 * 同 realm 串接多个 .ets（CloudSyncService 依赖 CloudSyncState / CloudManifest，
 * 必须共享类身份与函数引用）。每个文件独立 module 对象防导出互相覆盖，最后合并导出。
 */
function loadBundle(sources, globals = {}) {
  const context = vm.createContext({
    setTimeout, clearTimeout, Promise, Map, Set, Math, JSON, ...globals
  });
  const merged = {};
  for (const source of sources) {
    const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
      loader: 'ts',
      format: 'cjs'
    }).code;
    const moduleObj = { exports: {} };
    context.module = moduleObj;
    context.exports = moduleObj.exports;
    vm.runInContext(code, context);
    Object.assign(merged, moduleObj.exports);
  }
  return merged;
}

const modelUrl = (name) => new URL(`../../entry/src/main/ets/model/${name}`, import.meta.url);

const bundle = loadBundle([
  readSourceFile(modelUrl('CloudSyncState.ets')),
  readSourceFile(modelUrl('CloudManifest.ets')),
  readSourceFile(modelUrl('VaultMigration.ets')),
  readSourceFile(modelUrl('CloudSyncService.ets'))
]);
const {
  CloudSyncService,
  cloudErrorCodeFromProgressError,
  CLOUD_SYNC_STATE_COMPLETED, CLOUD_SYNC_STATE_UPLOADING, CLOUD_SYNC_STATE_DOWNLOADING,
  CLOUD_SYNC_STATE_UPLOAD_FAILED, CLOUD_SYNC_STATE_DOWNLOAD_FAILED, CLOUD_SYNC_STATE_STOPPED
} = bundle;

const T0 = 1_700_000_000_000;

/** 可控时钟：手工推进，避免真实计时导致节流断言 flaky。 */
function fakeClock(start = T0) {
  let t = start;
  return { now: () => t, advance: (ms) => { t += ms; return t; } };
}

/** 假 FileSync 端口：记录 start 调用、可控制 resolve/reject、可主动派发 progress。 */
function fakeSyncPort() {
  const calls = { start: 0, stop: 0, lastSync: 12345, attached: 0, detached: 0 };
  let handler = null;
  return {
    calls,
    async start() { calls.start += 1; if (this._reject) { const e = this._reject; this._reject = null; throw e; } },
    async stop() { calls.stop += 1; },
    async getLastSyncTime() { return calls.lastSync; },
    onProgress(h) { calls.attached += 1; handler = h; },
    offProgress() { calls.detached += 1; handler = null; },
    /** 测试驱动：模拟系统 progress 回调。 */
    emit(syncState, errorType) { if (handler) handler(syncState, errorType); },
    rejectNext(code) { this._reject = { code }; }
  };
}

/** 假 CloudFileCache 端口：记录 start 的 URI、支持挂起（测并发闸排队）与失败。 */
function fakeCachePort() {
  const started = [];
  const gates = new Map();
  return {
    started,
    /** 让某 URI 的 start 挂起，直到测试调 release。 */
    hold(uri) { gates.set(uri, []); },
    release(uri, error) { const waiters = gates.get(uri); if (waiters) { waiters.forEach((w) => w(error)); gates.delete(uri); } },
    failNext(uri, code) { this._fail = { uri, code }; },
    async start(uri) {
      started.push(uri);
      if (this._fail && this._fail.uri === uri) {
        const { code } = this._fail; this._fail = null;
        const err = new Error('cache fail'); err.code = code; throw err;
      }
      if (gates.has(uri)) {
        await new Promise((resolve, reject) => {
          gates.get(uri).push((err) => err ? reject(err) : resolve());
        });
      }
    },
    async startBatch(uris) { return uris.length; },
    async stop() {}
  };
}

/** 假 manifest 存储：内存文本，null 表示云端尚无清单。 */
function fakeManifestStore(initial = null) {
  let text = initial;
  const writes = [];
  return {
    writes,
    async readManifest() { return text; },
    async writeManifest(next) { writes.push(next); text = next; },
    raw() { return text; }
  };
}

function makeService(overrides = {}) {
  const clock = overrides.clock ?? fakeClock();
  const syncPort = overrides.syncPort ?? fakeSyncPort();
  const cachePort = overrides.cachePort ?? fakeCachePort();
  const manifestPort = overrides.manifestPort ?? fakeManifestStore();
  const service = new CloudSyncService(syncPort, cachePort, manifestPort, clock.now);
  return { service, clock, syncPort, cachePort, manifestPort };
}

/* ---------------- progress ErrorType → 2240000x 纯翻译 ---------------- */

test('progress ErrorType 与 start 拒绝码是两套编号：网络/低电量/其余分别翻译', () => {
  assert.equal(cloudErrorCodeFromProgressError(1), 22400002); // NETWORK_UNAVAILABLE
  assert.equal(cloudErrorCodeFromProgressError(2), 22400002); // WIFI_UNAVAILABLE
  assert.equal(cloudErrorCodeFromProgressError(3), 22400003); // BATTERY_LEVEL_LOW
  assert.equal(cloudErrorCodeFromProgressError(4), 22400003); // BATTERY_LEVEL_WARNING
  assert.equal(cloudErrorCodeFromProgressError(5), 22400001); // CLOUD_STORAGE_FULL → 云端未就绪
  assert.equal(cloudErrorCodeFromProgressError(8), 22400001); // REMOTE_SERVER_ABNORMAL
});

/* ---------------- triggerSync：节流与四态回灌 ---------------- */

test('初始快照 disabled；attach 后首次 triggerSync 放行并经历 syncing→connected', async () => {
  const { service, syncPort } = makeService();
  service.attach();
  assert.equal(syncPort.calls.attached, 1);
  assert.equal(service.currentSnapshot().status, 'disabled');

  const fired = await service.triggerSync();
  assert.equal(fired, true);
  assert.equal(syncPort.calls.start, 1);
  assert.equal(service.currentSnapshot().status, 'connected');
  assert.equal(service.currentSnapshot().successCount, 1);

  service.detach();
  assert.equal(syncPort.calls.detached, 1);
});

test('节流：10s 窗口内第二次 triggerSync 不发起 start 并返回 false', async () => {
  const { service, clock, syncPort } = makeService();
  assert.equal(await service.triggerSync(), true);
  clock.advance(5_000);
  const second = await service.triggerSync();
  assert.equal(second, false);
  assert.equal(syncPort.calls.start, 1, '被节流拦下，不应再调端口 start');
  clock.advance(5_001); // 跨过 10s 窗口
  assert.equal(await service.triggerSync(), true);
  assert.equal(syncPort.calls.start, 2);
});

test('start 拒绝（22400002 网络）回灌 failedNetwork，且返回 true（已发起、非节流）', async () => {
  const syncPort = fakeSyncPort();
  syncPort.rejectNext(22400002);
  const { service } = makeService({ syncPort });
  const fired = await service.triggerSync();
  assert.equal(fired, true);
  const snap = service.currentSnapshot();
  assert.equal(snap.status, 'failedNetwork');
  assert.equal(snap.lastErrorCode, 22400002);
  assert.equal(snap.successCount, 0);
});

test('从未成功时 start 撞 22400001 呈现 disabled（引导卡），有成功后才是 failedCloud', async () => {
  const syncPort = fakeSyncPort();
  syncPort.rejectNext(22400001);
  const { service } = makeService({ syncPort });
  await service.triggerSync();
  assert.equal(service.currentSnapshot().status, 'disabled');
  assert.equal(service.currentSnapshot().lastErrorCode, 22400001);

  // 再来一次成功，随后同样的 22400001 应呈现 failedCloud（重试卡）
  const syncPort2 = fakeSyncPort();
  const ctx2 = makeService({ syncPort: syncPort2 });
  await ctx2.service.triggerSync(); // 成功
  ctx2.clock.advance(11_000); // 跨过 10s 节流窗口，否则第二次 start 被节流拦下
  syncPort2.rejectNext(22400001);
  await ctx2.service.triggerSync();
  assert.equal(ctx2.service.currentSnapshot().status, 'failedCloud');
});

test('非 BusinessError（无数字 code）保守归云端未就绪 22400001', async () => {
  const syncPort = fakeSyncPort();
  syncPort._reject = new Error('plain failure'); // 无 code 字段
  const { service } = makeService({ syncPort });
  await service.triggerSync();
  assert.equal(service.currentSnapshot().status, 'disabled');
  assert.equal(service.currentSnapshot().lastErrorCode, 22400001);
});

/* ---------------- progress 回调 → 状态机 ---------------- */

test('progress：COMPLETED→connected，UPLOADING/DOWNLOADING→syncing，STOPPED 不改态', async () => {
  const { service, syncPort } = makeService();
  service.attach();
  syncPort.emit(CLOUD_SYNC_STATE_UPLOADING, 0);
  assert.equal(service.currentSnapshot().status, 'syncing');
  syncPort.emit(CLOUD_SYNC_STATE_COMPLETED, 0);
  assert.equal(service.currentSnapshot().status, 'connected');

  syncPort.emit(CLOUD_SYNC_STATE_DOWNLOADING, 0);
  assert.equal(service.currentSnapshot().status, 'syncing');
  syncPort.emit(CLOUD_SYNC_STATE_STOPPED, 0);
  assert.equal(service.currentSnapshot().status, 'syncing', '系统主动停止不等于失败，保持当前态');
});

test('progress：DOWNLOAD_FAILED + ErrorType=1 翻译成 22400002 网络失败态', async () => {
  const { service, syncPort } = makeService();
  service.attach();
  syncPort.emit(CLOUD_SYNC_STATE_COMPLETED, 0); // 先有成功，避免被启发式打成 disabled
  syncPort.emit(CLOUD_SYNC_STATE_DOWNLOAD_FAILED, 1); // 网络不可用
  assert.equal(service.currentSnapshot().status, 'failedNetwork');
  assert.equal(service.currentSnapshot().lastErrorCode, 22400002);
});

test('progress：UPLOAD_FAILED + ErrorType=3 翻译成 22400003 低电量态', async () => {
  const { service, syncPort } = makeService();
  service.attach();
  syncPort.emit(CLOUD_SYNC_STATE_COMPLETED, 0);
  syncPort.emit(CLOUD_SYNC_STATE_UPLOAD_FAILED, 3);
  assert.equal(service.currentSnapshot().status, 'failedLowBattery');
});

/* ---------------- prepareCloudRead：位掩码分支 / 并发闸 / 去重 / 失败 ---------------- */

test('仅本地(1)/双端(3)直接 ready 且不触发缓存；仅云端(2)缓存成功后才 ready', async () => {
  const { service, cachePort } = makeService();
  const local = await service.prepareCloudRead('file://local', 1);
  assert.deepEqual(plain(local), { kind: 'ready', uri: 'file://local', errorCode: 0 });
  const both = await service.prepareCloudRead('file://both', 3);
  assert.equal(both.kind, 'ready');

  const cloud = await service.prepareCloudRead('file://cloud', 2);
  assert.equal(cloud.kind, 'ready');
  assert.deepEqual(plain(cachePort.started), ['file://cloud'], '只有仅云端文件触发了缓存');
});

test('仅云端缓存失败返 failed 带码，绝不返回空内容冒充成功', async () => {
  const cachePort = fakeCachePort();
  cachePort.failNext('file://x', 13900025);
  const { service } = makeService({ cachePort });
  const result = await service.prepareCloudRead('file://x', 2);
  assert.equal(result.kind, 'failed');
  assert.equal(result.uri, 'file://x');
  assert.equal(result.errorCode, 13900025);
});

test('同一 URI 的并发读复用一个在途缓存，只调一次端口 start', async () => {
  const cachePort = fakeCachePort();
  cachePort.hold('file://dup');
  const { service } = makeService({ cachePort });
  const p1 = service.prepareCloudRead('file://dup', 2);
  const p2 = service.prepareCloudRead('file://dup', 2);
  // 两个读都挂在同一个在途任务上，端口只被调一次
  assert.equal(cachePort.started.filter((u) => u === 'file://dup').length, 1);
  cachePort.release('file://dup');
  const [r1, r2] = await Promise.all([p1, p2]);
  assert.equal(r1.kind, 'ready');
  assert.equal(r2.kind, 'ready');
  assert.equal(service.cacheInFlightCount(), 0, '完成后闸位成对释放');
});

test('并发闸：在途达 10 后第 11 个排队，有完成后才放行，最终计数归零', async () => {
  const cachePort = fakeCachePort();
  const uris = [];
  for (let i = 0; i < 10; i++) {
    const uri = `file://hold-${i}`;
    uris.push(uri);
    cachePort.hold(uri);
  }
  const { service } = makeService({ cachePort });
  // 前 10 个各占一个闸位（不同 URI，不复用在途）
  const first10 = uris.map((uri) => service.prepareCloudRead(uri, 2));
  // 等一个微任务周期让闸门计数落定
  await Promise.resolve(); await Promise.resolve();
  assert.equal(service.cacheInFlightCount(), 10);

  // 第 11 个不同 URI：应排队等待，不立即占闸
  cachePort.hold('file://hold-10');
  const queued = service.prepareCloudRead('file://hold-10', 2);
  await Promise.resolve(); await Promise.resolve();
  assert.equal(service.cacheInFlightCount(), 10, '满额时第 11 个排队，闸位不超 10');
  assert.equal(cachePort.started.includes('file://hold-10'), false, '排队者尚未调端口 start');

  // 释放一个在途，排队者被唤醒并占闸
  cachePort.release(uris[0]);
  await first10[0];
  await Promise.resolve(); await Promise.resolve();
  assert.equal(cachePort.started.includes('file://hold-10'), true, '腾出闸位后排队者放行');

  // 全部释放，收敛到 ready 且计数归零
  for (let i = 1; i < 10; i++) cachePort.release(uris[i]);
  cachePort.release('file://hold-10');
  const results = await Promise.all([...first10, queued]);
  assert.ok(results.every((r) => r.kind === 'ready'));
  assert.equal(service.cacheInFlightCount(), 0);
});

/* ---------------- manifest 发现 / 登记 / 墓碑 ---------------- */

test('discoverCloudVaults：无清单（null）给全空计划不报错', async () => {
  const { service } = makeService();
  const plan = await service.discoverCloudVaults([{ id: 'local-1', rootKind: 'cloud' }]);
  assert.deepEqual(plain(plan),
    { toRegister: [], alreadyRegistered: [], tombstoned: [], conflicted: [] });
});

test('discoverCloudVaults：损坏清单安全退化为空计划，不拖垮发现链路', async () => {
  const manifestPort = fakeManifestStore('{broken json');
  const { service } = makeService({ manifestPort });
  const plan = await service.discoverCloudVaults([]);
  assert.deepEqual(plain(plan),
    { toRegister: [], alreadyRegistered: [], tombstoned: [], conflicted: [] });
});

test('discoverCloudVaults：云端有效条目按本地云条目登记情况三分类', async () => {
  const clock = fakeClock();
  // 先造一份含 new/known/gone(tombstone) 的清单文本
  const seedStore = fakeManifestStore();
  const seeder = makeService({ clock, manifestPort: seedStore }).service;
  await seeder.recordCloudVault('new1', 'new1');
  await seeder.recordCloudVault('known', 'known');
  await seeder.recordCloudVault('gone', 'gone'); // 先登记再删，墓碑条目才会保留在清单里
  await seeder.markCloudVaultRemoved('gone');
  const text = seedStore.raw();

  const manifestPort = fakeManifestStore(text);
  const { service } = makeService({ clock, manifestPort });
  const plan = await service.discoverCloudVaults([
    { id: 'known', rootKind: 'cloud' },
    { id: 'gone', rootKind: 'cloud' },
    { id: 'local-only', rootKind: 'sandbox' }
  ]);
  assert.deepEqual(plain(plan.toRegister), ['new1']);
  assert.deepEqual(plain(plan.alreadyRegistered), ['known']);
  assert.deepEqual(plain(plan.tombstoned), ['gone']);
  assert.deepEqual(plain(plan.conflicted), []);
});

test('recordCloudVault：从空清单读-改-写，落盘文本可往返且只含库级元数据', async () => {
  const manifestPort = fakeManifestStore();
  const { service } = makeService({ manifestPort });
  await service.recordCloudVault('uuid-a', 'uuid-a');
  assert.equal(manifestPort.writes.length, 1);
  const parsed = JSON.parse(manifestPort.raw());
  assert.equal(parsed.version, 1);
  assert.deepEqual(plain(Object.keys(parsed.entries)), ['uuid-a']);
  const entry = parsed.entries['uuid-a'];
  assert.equal(entry.relativeRoot, 'vaults/uuid-a');
  assert.equal(entry.tombstone, false);
  // 隐私：条目只允许库级字段，不得混入正文 / 文件名级信息
  assert.deepEqual(plain(Object.keys(entry).sort()),
    ['createdAt', 'displayName', 'id', 'relativeRoot', 'tombstone', 'updatedAt']);
});

test('recordCloudVault 两次：同文件读-改-写追加，不覆盖前一条目', async () => {
  const clock = fakeClock();
  const manifestPort = fakeManifestStore();
  const { service } = makeService({ clock, manifestPort });
  await service.recordCloudVault('a', 'a');
  clock.advance(100);
  await service.recordCloudVault('b', 'b');
  const parsed = JSON.parse(manifestPort.raw());
  assert.deepEqual(plain(Object.keys(parsed.entries).sort()), ['a', 'b']);
});

test('markCloudVaultRemoved：条目标墓碑但保留 key（删除事实随协同传播）', async () => {
  const manifestPort = fakeManifestStore();
  const { service } = makeService({ manifestPort });
  await service.recordCloudVault('a', 'a');
  await service.markCloudVaultRemoved('a');
  const parsed = JSON.parse(manifestPort.raw());
  assert.equal(parsed.entries.a.tombstone, true);
  assert.ok('a' in parsed.entries, '不物理删 key');
});

test('lastSyncTime 透传端口值', async () => {
  const { service } = makeService();
  assert.equal(await service.lastSyncTime(), 12345);
});

/* ---------------- 源码断言：零 @kit 红线 ---------------- */

test('源码断言：CloudSyncService 零 @kit / @ohos 系统 import（真机能力全在设备层）', () => {
  const source = readSourceFile(modelUrl('CloudSyncService.ets'));
  assert.ok(!/from\s+'@kit\./.test(source));
  assert.ok(!/from\s+'@ohos\./.test(source));
});

test('源码断言：设备层 CloudSyncDevice 是唯一系统 import 点且显式 implements 三个命名端口', () => {
  const source = readSourceFile(modelUrl('CloudSyncDevice.ets'));
  assert.ok(/from\s+'@ohos\.file\.cloudSync'/.test(source));
  assert.ok(/implements\s+CloudFileSyncPort/.test(source));
  assert.ok(/implements\s+CloudFileCachePort/.test(source));
  assert.ok(/implements\s+CloudManifestStorePort/.test(source));
  // manifest 写必须走 AtomicFile 工具，不能裸 writeSync 覆盖
  assert.ok(/atomicWriteText/.test(source));
});
