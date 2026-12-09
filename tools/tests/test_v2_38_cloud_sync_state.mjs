// v2.38 需求 38.4 —— 云空间同步状态机（CloudSyncState.ets）纯逻辑回归。
//
// 覆盖：四态归约（含「从未成功 + 22400001 → disabled」启发式）、错误码映射、
// Location=2 按需缓存判定、FileSync.start 节流、CloudFileCache 并发闸。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule() {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/CloudSyncState.ets', import.meta.url));
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} }, Math, JSON });
  vm.runInContext(code, context);
  return context.module.exports;
}

const cs = loadModule();
const T0 = 1_700_000_000_000;

// vm realm 产物与宿主 realm 原型不同，结构比较前归一化（同 test_vault_access.mjs 的坑）。
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

test('初始快照为 disabled、零成功零错误', () => {
  assert.deepEqual(plain(cs.initialCloudSyncSnapshot()), {
    status: 'disabled', lastSuccessAt: 0, lastErrorCode: 0, successCount: 0
  });
});

test('错误码映射：22400002 网络 / 22400003 低电量 / 其余保守归云端未就绪', () => {
  assert.equal(cs.cloudStatusFromErrorCode(22400002), 'failedNetwork');
  assert.equal(cs.cloudStatusFromErrorCode(22400003), 'failedLowBattery');
  assert.equal(cs.cloudStatusFromErrorCode(22400001), 'failedCloud');
  assert.equal(cs.cloudStatusFromErrorCode(99999999), 'failedCloud');
});

test('事件序列：started→syncing，succeeded→connected 且累计成功次数', () => {
  let s = cs.initialCloudSyncSnapshot();
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncStarted' });
  assert.equal(s.status, 'syncing');
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncSucceeded', at: T0 });
  assert.equal(s.status, 'connected');
  assert.equal(s.lastSuccessAt, T0);
  assert.equal(s.successCount, 1);
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncSucceeded', at: T0 + 1000 });
  assert.equal(s.successCount, 2);
  assert.equal(s.lastSuccessAt, T0 + 1000);
});

test('从未成功时撞 22400001 呈现 disabled（引导卡），不误导成普通故障', () => {
  let s = cs.initialCloudSyncSnapshot();
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncStarted' });
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncFailed', code: 22400001, at: T0 });
  assert.equal(s.status, 'disabled');
  assert.equal(s.lastErrorCode, 22400001);
});

test('有过成功记录后再撞 22400001 呈现 failedCloud（重试卡）', () => {
  let s = cs.initialCloudSyncSnapshot();
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncSucceeded', at: T0 });
  s = cs.reduceCloudSyncEvent(s, { kind: 'syncFailed', code: 22400001, at: T0 + 1 });
  assert.equal(s.status, 'failedCloud');
});

test('网络 / 低电量失败态与错误码落盘，成功时间不被失败覆盖', () => {
  let s = cs.reduceCloudSyncEvent(cs.initialCloudSyncSnapshot(),
    { kind: 'syncSucceeded', at: T0 });
  const net = cs.reduceCloudSyncEvent(s,
    { kind: 'syncFailed', code: 22400002, at: T0 + 1 });
  assert.equal(net.status, 'failedNetwork');
  assert.equal(net.lastSuccessAt, T0);
  const batt = cs.reduceCloudSyncEvent(s,
    { kind: 'syncFailed', code: 22400003, at: T0 + 1 });
  assert.equal(batt.status, 'failedLowBattery');
});

test('recheck 与 syncStarted 同效：回 syncing 并清错误码', () => {
  let s = cs.reduceCloudSyncEvent(cs.initialCloudSyncSnapshot(),
    { kind: 'syncFailed', code: 22400002, at: T0 });
  s = cs.reduceCloudSyncEvent(s, { kind: 'recheck' });
  assert.equal(s.status, 'syncing');
  assert.equal(s.lastErrorCode, 0);
});

test('reduce 是纯函数：原快照不被改写', () => {
  const s0 = cs.initialCloudSyncSnapshot();
  cs.reduceCloudSyncEvent(s0, { kind: 'syncSucceeded', at: T0 });
  assert.equal(s0.status, 'disabled');
  assert.equal(s0.successCount, 0);
});

test('Location 位掩码：仅云端（CLOUD 位置、LOCAL 位无）才需要按需缓存', () => {
  // 数值与 SDK LocationType 位标志对齐：LOCAL=1<<0=1、CLOUD=1<<1=2、双端按位或=3
  assert.equal(cs.CLOUD_LOCATION_LOCAL_BIT, 1);
  assert.equal(cs.CLOUD_LOCATION_CLOUD_BIT, 2);
  assert.equal(cs.CLOUD_LOCATION_BOTH, 3);
  assert.equal(cs.cloudFileNeedsCache(2), true); // 仅云端
  assert.equal(cs.cloudFileNeedsCache(1), false); // 仅本地
  assert.equal(cs.cloudFileNeedsCache(3), false); // 双端：本地已有实体，直接读
});

test('Location 判定按位与而非线性相等：叠加未知高位标志不误判', () => {
  // 将来 SDK 若给 LocationType 叠加别的位（如 1<<2=4），仅云端基值 2 加上高位仍是仅云端
  assert.equal(cs.cloudFileNeedsCache(2 | 4), true, 'CLOUD 位 + 未知高位、无 LOCAL 位 → 仍需缓存');
  assert.equal(cs.cloudFileNeedsCache(3 | 4), false, '双端 + 未知高位 → 本地可读，不缓存');
});

test('FileSync.start 节流：窗口内拒绝，窗口外与首次放行', () => {
  const min = cs.CLOUD_SYNC_MIN_INTERVAL_MS;
  assert.equal(min, 10000);
  assert.equal(cs.canTriggerFileSync(T0, 0, min), true);
  assert.equal(cs.canTriggerFileSync(T0 + 100, T0, min), false);
  assert.equal(cs.canTriggerFileSync(T0 + min, T0, min), true);
  assert.equal(cs.canTriggerFileSync(T0 + min + 1, T0, min), true);
});

test('CloudFileCache 并发闸：上限 10，在途达上限拒绝，完成后恢复', () => {
  assert.equal(cs.CLOUD_CACHE_MAX_CONCURRENT, 10);
  assert.equal(cs.canStartCloudCache(0, 10), true);
  assert.equal(cs.canStartCloudCache(9, 10), true);
  assert.equal(cs.canStartCloudCache(10, 10), false);
});

test('源码断言：状态机零 @kit import，错误码与 AN 组数字一致', () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/CloudSyncState.ets', import.meta.url));
  assert.ok(!/from\s+'@kit\./.test(source));
  assert.ok(!/from\s+'@ohos\./.test(source));
  assert.ok(source.includes('22400001') && source.includes('22400002') &&
    source.includes('22400003'));
});
