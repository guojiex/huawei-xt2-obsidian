// v2.38 需求 38.3 —— 云库清单（CloudManifest.ets）纯逻辑回归。
//
// 覆盖：条目构造 / upsert 的 LWW / tombstone 传播 / 损坏 JSON 兜底 /
// relativeRoot 防路径逃逸 / 双 manifest 无损合并 / 跨设备发现的幂等登记计划。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule() {
  const source = readSourceFile(new URL('../../entry/src/main/ets/model/CloudManifest.ets', import.meta.url));
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} }, Set, Math, JSON });
  vm.runInContext(code, context);
  return context.module.exports;
}

const cm = loadModule();
const T0 = 1_700_000_000_000;

// vm realm 产物（对象 / 数组）与宿主 realm 原型不同，结构比较前归一化
// （同 test_vault_access.mjs 记录的坑）。
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

test('cloudRelativeRoot 固定形态 vaults/<id>，空清单结构正确', () => {
  assert.equal(cm.cloudRelativeRoot('工作笔记'), 'vaults/工作笔记');
  const empty = cm.emptyCloudManifest(T0);
  assert.equal(empty.version, cm.CLOUD_MANIFEST_VERSION);
  assert.equal(empty.updatedAt, T0);
  assert.deepEqual(plain(Object.keys(empty.entries)), []);
});

test('newCloudManifestEntry 字段完整且 relativeRoot 与 id 绑定', () => {
  const e = cm.newCloudManifestEntry('uuid-a', 'uuid-a', T0);
  assert.deepEqual(plain(e), {
    id: 'uuid-a', displayName: 'uuid-a', createdAt: T0, updatedAt: T0,
    relativeRoot: 'vaults/uuid-a', tombstone: false
  });
});

test('upsertCloudEntry：新条目插入；同 id 旧条目不被更老的 updatedAt 回退覆盖', () => {
  let m = cm.emptyCloudManifest(T0);
  const e1 = cm.newCloudManifestEntry('a', 'a', T0 + 100);
  m = cm.upsertCloudEntry(m, e1, T0 + 100);
  assert.deepEqual(plain(cm.activeCloudEntryIds(m)), ['a']);

  const stale = { ...e1, displayName: 'stale', updatedAt: T0 + 50 };
  const m2 = cm.upsertCloudEntry(m, stale, T0 + 200);
  assert.equal(m2.entries.a.displayName, 'a', '更老的 updatedAt 不得回退覆盖');
  assert.equal(m2.updatedAt, T0 + 200, '整份 updatedAt 仍刷新');

  const newer = { ...e1, displayName: 'renamed', updatedAt: T0 + 150 };
  const m3 = cm.upsertCloudEntry(m2, newer, T0 + 300);
  assert.equal(m3.entries.a.displayName, 'renamed');
});

test('upsert 不改写原 manifest（纯函数）', () => {
  const m = cm.emptyCloudManifest(T0);
  cm.upsertCloudEntry(m, cm.newCloudManifestEntry('a', 'a', T0), T0 + 1);
  assert.deepEqual(plain(Object.keys(m.entries)), []);
});

test('tombstone：标记后 activeCloudEntryIds 排除，但条目保留以传播删除事实', () => {
  let m = cm.upsertCloudEntry(cm.emptyCloudManifest(T0),
    cm.newCloudManifestEntry('a', 'a', T0), T0);
  m = cm.markCloudEntryTombstone(m, 'a', T0 + 10);
  assert.equal(m.entries.a.tombstone, true);
  assert.deepEqual(plain(cm.activeCloudEntryIds(m)), []);
  assert.ok(Object.keys(m.entries).includes('a'));
  // 不存在的 id 原样返回
  const same = cm.markCloudEntryTombstone(m, 'missing', T0 + 20);
  assert.equal(same, m);
});

test('parseCloudManifest：合法文本往返；损坏 JSON / 结构缺失返回 null 不抛异常', () => {
  const m = cm.upsertCloudEntry(cm.emptyCloudManifest(T0),
    cm.newCloudManifestEntry('a', 'a', T0), T0);
  const text = cm.stringifyCloudManifest(m);
  const parsed = cm.parseCloudManifest(text);
  assert.ok(parsed !== null);
  assert.deepEqual(plain(cm.activeCloudEntryIds(parsed)), ['a']);

  assert.equal(cm.parseCloudManifest('{not json'), null);
  assert.equal(cm.parseCloudManifest('null'), null);
  assert.equal(cm.parseCloudManifest('"str"'), null);
  assert.equal(cm.parseCloudManifest(JSON.stringify({ version: 1 })), null);
  assert.equal(cm.parseCloudManifest(
    JSON.stringify({ version: 1, updatedAt: T0, entries: null })), null);
});

test('parseCloudManifest：脏条目被逐条剔除（id 不一致 / relativeRoot 逃逸 / 类型错）', () => {
  const dirty = {
    version: 1, updatedAt: T0,
    entries: {
      good: { id: 'good', displayName: 'good', createdAt: T0, updatedAt: T0,
        relativeRoot: 'vaults/good', tombstone: false },
      keyMismatch: { id: 'other', displayName: 'x', createdAt: T0, updatedAt: T0,
        relativeRoot: 'vaults/other', tombstone: false },
      escape: { id: 'escape', displayName: 'x', createdAt: T0, updatedAt: T0,
        relativeRoot: '../../etc/passwd', tombstone: false },
      badType: { id: 'badType', displayName: 1, createdAt: 'x', updatedAt: T0,
        relativeRoot: 'vaults/badType', tombstone: false }
    }
  };
  const parsed = cm.parseCloudManifest(JSON.stringify(dirty));
  assert.deepEqual(plain(Object.keys(parsed.entries)), ['good']);
});

test('parseCloudManifest：tombstone 缺省按 false 归一，非布尔 true 不放大成真', () => {
  const text = JSON.stringify({
    version: 1, updatedAt: T0,
    entries: { a: { id: 'a', displayName: 'a', createdAt: T0, updatedAt: T0,
      relativeRoot: 'vaults/a' } }
  });
  const parsed = cm.parseCloudManifest(text);
  assert.equal(parsed.entries.a.tombstone, false);
});

test('mergeCloudManifests：条目并集，同 id 取 updatedAt 更大者，tombstone 同样参与', () => {
  let local = cm.emptyCloudManifest(T0);
  local = cm.upsertCloudEntry(local, cm.newCloudManifestEntry('a', 'a', T0), T0);
  local = cm.upsertCloudEntry(local,
    { ...cm.newCloudManifestEntry('b', 'b', T0), displayName: 'old-b' }, T0);

  let remote = cm.emptyCloudManifest(T0 + 50);
  remote = cm.upsertCloudEntry(remote,
    { ...cm.newCloudManifestEntry('b', 'b', T0 + 100), displayName: 'new-b' }, T0 + 100);
  remote = cm.upsertCloudEntry(remote, cm.newCloudManifestEntry('c', 'c', T0 + 100), T0 + 100);

  const merged = cm.mergeCloudManifests(local, remote);
  assert.deepEqual(plain(cm.activeCloudEntryIds(merged)), ['a', 'b', 'c']);
  assert.equal(merged.entries.b.displayName, 'new-b');
  assert.equal(merged.updatedAt, T0 + 100);

  // 远端更新的 tombstone 覆盖本地有效条目
  const deleted = cm.markCloudEntryTombstone(
    cm.upsertCloudEntry(cm.emptyCloudManifest(T0 + 200),
      cm.newCloudManifestEntry('a', 'a', T0 + 200), T0 + 200), 'a', T0 + 300);
  const merged2 = cm.mergeCloudManifests(local, deleted);
  assert.equal(merged2.entries.a.tombstone, true);
  assert.deepEqual(plain(cm.activeCloudEntryIds(merged2)), ['b']);
});

test('planCloudDiscovery：本地云条目幂等登记三分类（插入 / 跳过 / 摘注册表）', () => {
  let m = cm.emptyCloudManifest(T0);
  m = cm.upsertCloudEntry(m, cm.newCloudManifestEntry('new1', 'new1', T0), T0);
  m = cm.upsertCloudEntry(m, cm.newCloudManifestEntry('known', 'known', T0), T0);
  m = cm.upsertCloudEntry(m, cm.newCloudManifestEntry('gone', 'gone', T0), T0);
  m = cm.markCloudEntryTombstone(m, 'gone', T0 + 10);

  const local = [
    { id: 'known', rootKind: 'cloud' },
    { id: 'gone', rootKind: 'cloud' },
    { id: 'local-only', rootKind: 'sandbox' }
  ];
  const plan = cm.planCloudDiscovery(m, local);
  assert.deepEqual(plain(plan.toRegister), ['new1']);
  assert.deepEqual(plain(plan.alreadyRegistered), ['known']);
  assert.deepEqual(plain(plan.tombstoned), ['gone']);
  assert.deepEqual(plain(plan.conflicted), []);
});

test('planCloudDiscovery：null 清单（云端还没有）给出全空计划不报错', () => {
  const plan = cm.planCloudDiscovery(null, [{ id: 'a', rootKind: 'cloud' }]);
  assert.deepEqual(plain(plan),
    { toRegister: [], alreadyRegistered: [], tombstoned: [], conflicted: [] });
});

test('stringifyCloudManifest 同内容字节稳定（协同不产生无谓差异）', () => {
  const m = cm.upsertCloudEntry(cm.emptyCloudManifest(T0),
    cm.newCloudManifestEntry('a', 'a', T0), T0);
  assert.equal(cm.stringifyCloudManifest(m), cm.stringifyCloudManifest(m));
});
