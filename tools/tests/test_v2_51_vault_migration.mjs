// v2.51 需求 51.4 —— 发现状态机 rootKind 感知回归（迁移版安全前置）。
//
// 守护的修复（v2.38 planCloudDiscovery 的 id 盲匹配两缺陷）：
//   1. 缺陷①（阻断发现）：同 id 本机条目不再被算作 alreadyRegistered 吞掉云库发现，
//      改输出 conflicted 提示态（不自动登记、不覆盖）——全新安装默认库就叫
//      「我的笔记」，A 机迁云后 B 机必须能看到这个库的冲突提示；
//   2. 缺陷②（误摘数据）：tombstone 摘除只作用于本地 rootKind='cloud' 条目，
//      同 id 非云条目一律忽略，不误摘对端毫不相干的同名本机库；
//   3. 既有语义对云条目保持不变（幂等跳过 / 墓碑摘除）。
// 51.1–51.3 迁移引擎 / journal / 终检测试随落码追加到本文件。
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
  readSourceFile(modelUrl('CloudSyncService.ets'))
]);
const {
  CloudSyncService, planCloudDiscovery, emptyCloudManifest, newCloudManifestEntry,
  upsertCloudEntry, markCloudEntryTombstone, stringifyCloudManifest
} = bundle;

const T0 = 1_700_000_000_000;

/** 造一份含指定有效条目 + 墓碑条目的清单。 */
function manifestWith(ids, tombstonedIds = []) {
  let m = emptyCloudManifest(T0);
  for (const id of ids) {
    m = upsertCloudEntry(m, newCloudManifestEntry(id, id, T0), T0);
  }
  for (const id of tombstonedIds) {
    m = markCloudEntryTombstone(m, id, T0 + 10);
  }
  return m;
}

/* ---------------- 纯函数：rootKind 感知四态 ---------------- */

test('51.4 缺陷①：同 id 本机（sandbox）条目不再吞掉云库发现，改输出 conflicted 提示态', () => {
  const m = manifestWith(['我的笔记']);
  const plan = planCloudDiscovery(m, [{ id: '我的笔记', rootKind: 'sandbox' }]);
  assert.deepEqual(plain(plan.conflicted), ['我的笔记'], '同 id 非云条目进提示态');
  assert.deepEqual(plain(plan.toRegister), [], '不自动登记');
  assert.deepEqual(plain(plan.alreadyRegistered), [], '不再误判为已登记');
  assert.deepEqual(plain(plan.tombstoned), []);
});

test('51.4：外部目录库（rootKind=external）同 id 同样进 conflicted，不自动登记', () => {
  const m = manifestWith(['collab']);
  const plan = planCloudDiscovery(m, [{ id: 'collab', rootKind: 'external' }]);
  assert.deepEqual(plain(plan.conflicted), ['collab']);
  assert.deepEqual(plain(plan.toRegister), []);
});

test('51.4 缺陷②：tombstone 只摘本地云条目，同 id 本机（非云）条目一律忽略不误摘', () => {
  const m = manifestWith(['victim'], ['victim']);
  const plan = planCloudDiscovery(m, [{ id: 'victim', rootKind: 'sandbox' }]);
  assert.deepEqual(plain(plan),
    { toRegister: [], alreadyRegistered: [], tombstoned: [], conflicted: [] },
    '同 id 非云条目对墓碑零输出，绝不摘注册表');

  // 对照：同一墓碑对本地云条目正常输出摘除（既有语义不变）
  const cloudPlan = planCloudDiscovery(m, [{ id: 'victim', rootKind: 'cloud' }]);
  assert.deepEqual(plain(cloudPlan.tombstoned), ['victim']);
});

test('51.4：云条目既有语义不变——同 id 云条目幂等跳过，本地缺失照常 toRegister', () => {
  const m = manifestWith(['known', 'fresh']);
  const plan = planCloudDiscovery(m, [
    { id: 'known', rootKind: 'cloud' },
    { id: 'irrelevant', rootKind: 'sandbox' }
  ]);
  assert.deepEqual(plain(plan.alreadyRegistered), ['known']);
  assert.deepEqual(plain(plan.toRegister), ['fresh']);
  assert.deepEqual(plain(plan.conflicted), []);
});

test('51.4：conflicted 按 id 排序稳定；本地条目与 manifest 无交集时四列表全空', () => {
  const m = manifestWith(['b-name', 'a-name', 'c-name']);
  const plan = planCloudDiscovery(m, [
    { id: 'c-name', rootKind: 'sandbox' },
    { id: 'b-name', rootKind: 'external' },
    { id: 'a-name', rootKind: 'sandbox' }
  ]);
  assert.deepEqual(plain(plan.conflicted), ['a-name', 'b-name', 'c-name']);

  const quiet = planCloudDiscovery(m, [{ id: 'unrelated', rootKind: 'sandbox' }]);
  assert.deepEqual(plain(quiet),
    { toRegister: ['a-name', 'b-name', 'c-name'], alreadyRegistered: [], tombstoned: [], conflicted: [] });
});

/* ---------------- 服务层接线：conflicted 透传 ---------------- */

test('51.4 服务层接线：discoverCloudVaults 把 conflicted 原样透传（非空场景）', async () => {
  const m = manifestWith(['我的笔记']);
  const manifestText = stringifyCloudManifest(m);
  // 最小假端口：发现链路只读 manifest，sync / cache 不参与。
  const service = new CloudSyncService(
    {
      async start() {}, async stop() {}, async getLastSyncTime() { return 0; },
      onProgress() {}, offProgress() {}
    },
    {
      async start() {}, async startBatch(uris) { return uris.length; }, async stop() {}
    },
    {
      async readManifest() { return manifestText; }, async writeManifest() {}
    }
  );
  const plan = await service.discoverCloudVaults([{ id: '我的笔记', rootKind: 'sandbox' }]);
  assert.deepEqual(plain(plan.conflicted), ['我的笔记']);
});

/* ---------------- 源码断言：签名防回退 ---------------- */

test('51.4 源码断言：planCloudDiscovery 不再收 registeredIds 裸 id 集合（签名防回退）', () => {
  const source = readSourceFile(modelUrl('CloudManifest.ets'));
  assert.ok(!/registeredIds/.test(source), '旧的裸 id 签名不得回退');
  assert.ok(/CloudDiscoveryLocalEntry\[\]/.test(source), '入参必须是本地条目摘要（id + rootKind）');
  assert.ok(/conflicted: string\[\]/.test(source), 'CloudDiscoveryPlan 必须含 conflicted 输出');
});
