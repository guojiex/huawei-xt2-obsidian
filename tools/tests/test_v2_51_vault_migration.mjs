// v2.51 需求 51.4 —— 发现状态机 rootKind 感知回归（迁移版安全前置）。
//
// 守护的修复（v2.38 planCloudDiscovery 的 id 盲匹配两缺陷）：
//   1. 缺陷①（阻断发现）：同 id 本机条目不再被算作 alreadyRegistered 吞掉云库发现，
//      改输出 conflicted 提示态（不自动登记、不覆盖）——全新安装默认库就叫
//      「我的笔记」，A 机迁云后 B 机必须能看到这个库的冲突提示；
//   2. 缺陷②（误摘数据）：tombstone 摘除只作用于本地 rootKind='cloud' 条目，
//      同 id 非云条目一律忽略，不误摘对端毫不相干的同名本机库；
//   3. 既有语义对云条目保持不变（幂等跳过 / 墓碑摘除）。
// 51.1 迁移引擎纯逻辑测试已入；设备执行层 / 51.2–51.3 UI 测试随落码追加到本文件。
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

/* ================================================================
 * 51.1 迁移引擎纯逻辑：阶段状态机 / journal / 预检 / 终检 / sweep
 * ================================================================ */

const migrationBundle = loadBundle([readSourceFile(modelUrl('VaultMigration.ets'))]);
const {
  MIGRATION_JOURNAL_SCHEMA_VERSION, MIGRATION_TO_CLOUD, MIGRATION_TO_LOCAL,
  MIGRATION_PHASE_COPYING, MIGRATION_PHASE_VERIFYING, MIGRATION_PHASE_COMMITTED,
  MIGRATION_PHASE_MANIFEST_WRITTEN, MIGRATION_PHASE_DONE,
  MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
  MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_TOMBSTONE_MANIFEST,
  MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH,
  MIGRATION_STAGE_NONE, MIGRATION_STAGE_PRE_COMMIT, MIGRATION_STAGE_POST_COMMIT,
  MIGRATION_STAGE_COMPLETED,
  newMigrationJournal, parseMigrationJournal, stringifyMigrationJournal,
  withMigrationPhase, migrationEntryAvailability, migrationTargetConflicted,
  compareMigrationTrees, remainingMigrationSteps, planMigrationSweep
} = migrationBundle;

test('51.1 journal：工厂起点 copying，序列化往返稳定，字段恰为五项（硬约束 16）', () => {
  const journal = newMigrationJournal(MIGRATION_TO_CLOUD, 'vault-1700000000000-3', T0);
  assert.equal(journal.phase, MIGRATION_PHASE_COPYING);
  assert.equal(journal.schemaVersion, MIGRATION_JOURNAL_SCHEMA_VERSION);
  const text = stringifyMigrationJournal(journal);
  const parsedKeys = Object.keys(JSON.parse(text)).sort();
  assert.deepEqual(parsedKeys,
    ['direction', 'phase', 'schemaVersion', 'startedAt', 'vaultKey'],
    'journal 字段集封闭：schemaVersion / direction / vaultKey / phase / startedAt');
  assert.deepEqual(plain(parseMigrationJournal(text)), plain(journal), 'stringify → parse 往返无损');
});

test('51.1 journal：损坏 / 非法输入一律按可弃处理返回 null，多余键被剥离', () => {
  assert.equal(parseMigrationJournal('{oops'), null, '坏 JSON');
  assert.equal(parseMigrationJournal('null'), null);
  assert.equal(parseMigrationJournal('[]'), null);
  const base = {
    schemaVersion: MIGRATION_JOURNAL_SCHEMA_VERSION, direction: MIGRATION_TO_LOCAL,
    vaultKey: 'vault-1', phase: MIGRATION_PHASE_COMMITTED, startedAt: T0
  };
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, schemaVersion: 2 })), null, 'schema 版本不认');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, direction: 'sideways' })), null, '未知方向');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, phase: 'halfway' })), null, '未知阶段');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, vaultKey: '../escape' })), null, 'vaultKey 逃逸段');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, vaultKey: '' })), null, 'vaultKey 空');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, startedAt: 'now' })), null, 'startedAt 非数字');
  assert.equal(parseMigrationJournal(JSON.stringify({ ...base, phase: undefined })), null, '缺字段');
  // 多余键不带入（硬约束 16：字段集封闭，脏数据里的笔记名等绝不进 journal）
  const cleaned = parseMigrationJournal(JSON.stringify({ ...base, noteTitles: ['a.md'], extra: 'x' }));
  assert.ok(cleaned !== null);
  assert.deepEqual(Object.keys(cleaned).sort(),
    ['direction', 'phase', 'schemaVersion', 'startedAt', 'vaultKey'], '多余键被剥离');
  assert.equal(Object.keys(newMigrationJournal(MIGRATION_TO_CLOUD, 'vault-x', T0)).length, 5);
});

test('51.1 阶段状态机：只许单步向前（同阶段幂等），回退 / 跳步 / 未知阶段抛错', () => {
  const journal = newMigrationJournal(MIGRATION_TO_LOCAL, 'vault-2', T0);
  const verifying = withMigrationPhase(journal, MIGRATION_PHASE_VERIFYING);
  assert.equal(verifying.phase, MIGRATION_PHASE_VERIFYING);
  assert.equal(journal.phase, MIGRATION_PHASE_COPYING, '原对象不可变');
  assert.equal(verifying.startedAt, T0, '推进不改其余字段');
  assert.equal(verifying.vaultKey, 'vault-2');
  assert.equal(
    withMigrationPhase(verifying, MIGRATION_PHASE_VERIFYING).phase,
    MIGRATION_PHASE_VERIFYING, '同阶段幂等重写允许');
  assert.throws(() => withMigrationPhase(verifying, MIGRATION_PHASE_COPYING), /单步向前/);
  assert.throws(() => withMigrationPhase(journal, MIGRATION_PHASE_DONE), /单步向前/, '禁跳步落盘');
  assert.throws(() => withMigrationPhase(journal, 'halfway'), /未知迁移阶段/);
});

test('51.1 入口门控矩阵（D5）：本机库迁云 / 云库迁回 / Git 指引 / 外部不迁 / 开关与云状态门', () => {
  const on = true;
  const ready = true;
  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'local', on, ready)),
    { direction: MIGRATION_TO_CLOUD, guide: 'none' });
  assert.deepEqual(plain(migrationEntryAvailability('', 'local', on, ready)),
    { direction: MIGRATION_TO_CLOUD, guide: 'none' }, '老条目缺 rootKind 按沙箱处理');
  assert.deepEqual(plain(migrationEntryAvailability('cloud', 'local', on, ready)),
    { direction: MIGRATION_TO_LOCAL, guide: 'none' });
  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'git', on, ready)),
    { direction: 'none', guide: 'git-downgrade-first' }, 'Git 库先走 v2.12 转本地');
  assert.deepEqual(plain(migrationEntryAvailability('external', 'local', on, ready)),
    { direction: 'none', guide: 'none' }, '外部目录库不迁');
  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'local', false, ready)),
    { direction: 'none', guide: 'none' }, '特性开关关：不可见');
  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'local', on, false)),
    { direction: 'none', guide: 'none' }, '云状态未就绪：不可见');
  assert.deepEqual(plain(migrationEntryAvailability('cloud', 'local', false, ready)),
    { direction: 'none', guide: 'none' }, '云库同样受开关保护');
});

test('51.1 目标冲突预检（D5）：目标已存在非空且无本库 journal 才中止', () => {
  assert.equal(migrationTargetConflicted(true, true, false), true, '占位且非本库 → 中止提示先改名');
  assert.equal(migrationTargetConflicted(true, true, true), false, '有 journal = 本库续跑，覆盖重拷');
  assert.equal(migrationTargetConflicted(true, false, false), false, '空目录不冲突');
  assert.equal(migrationTargetConflicted(false, false, false), false, '不存在不冲突');
});

test('51.1 终检（D4）：文件数与字节数一致才 pass，差异只输出计数', () => {
  const src = { fileCount: 12, totalBytes: 3456 };
  assert.deepEqual(plain(compareMigrationTrees(src, { fileCount: 12, totalBytes: 3456 })),
    { pass: true, fileCountDiff: 0, bytesDiff: 0 });
  const shortFall = compareMigrationTrees(src, { fileCount: 10, totalBytes: 3456 });
  assert.equal(shortFall.pass, false, '文件数缺失 → 中止并提示重试');
  assert.deepEqual([shortFall.fileCountDiff, shortFall.bytesDiff], [-2, 0]);
  const sizeDrift = compareMigrationTrees(src, { fileCount: 12, totalBytes: 4000 });
  assert.equal(sizeDrift.pass, false, '字节数漂移 → 中止');
  assert.deepEqual([sizeDrift.fileCountDiff, sizeDrift.bytesDiff], [0, 544]);
});

test('51.1 剩余步骤：两方向 × 各阶段续跑计划；D8 顺序红线（删云目录先于 tombstone）', () => {
  // to-cloud：write-manifest 先于 delete-source（manifest 缺写由启动 sweep 补）
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_CLOUD, MIGRATION_PHASE_COPYING)),
    [MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
      MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_CLOUD, MIGRATION_PHASE_VERIFYING)),
    [MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
      MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_CLOUD, MIGRATION_PHASE_COMMITTED)),
    [MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_CLOUD, MIGRATION_PHASE_MANIFEST_WRITTEN)),
    [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_CLOUD, MIGRATION_PHASE_DONE)),
    [MIGRATION_STEP_FINISH]);
  // to-local（D8）：commit 后先删云目录（delete-source）再 tombstone，禁止 tombstone 先行
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_LOCAL, MIGRATION_PHASE_COPYING)),
    [MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
      MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_LOCAL, MIGRATION_PHASE_COMMITTED)),
    [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(remainingMigrationSteps(MIGRATION_TO_LOCAL, MIGRATION_PHASE_MANIFEST_WRITTEN)),
    [MIGRATION_STEP_FINISH], 'to-local manifest-written 阶段源已删（D8 顺序），只剩收尾');
  assert.throws(() => remainingMigrationSteps('sideways', MIGRATION_PHASE_COPYING), /非法/);
  assert.throws(() => remainingMigrationSteps(MIGRATION_TO_CLOUD, 'halfway'), /非法/);
});

test('51.1 sweep 计划（D2）：pre-commit 呈中断态、post-commit 幂等补完、done 只剩清理', () => {
  // 无 journal
  assert.deepEqual(plain(planMigrationSweep(null)),
    { stage: MIGRATION_STAGE_NONE, autoComplete: false, steps: [] });
  // 崩溃点① copying 中断 / ② verifying 失败：源未动，不自动跑，交给用户「重试 / 放弃」（D7）
  const copying = newMigrationJournal(MIGRATION_TO_CLOUD, 'vault-3', T0);
  assert.deepEqual(plain(planMigrationSweep(copying)),
    { stage: MIGRATION_STAGE_PRE_COMMIT, autoComplete: false, steps: [] });
  const verifying = withMigrationPhase(copying, MIGRATION_PHASE_VERIFYING);
  assert.deepEqual(plain(planMigrationSweep(verifying)),
    { stage: MIGRATION_STAGE_PRE_COMMIT, autoComplete: false, steps: [] });
  // 崩溃点③ commit 后 manifest 前崩溃：补写 manifest 条目 + 删源目录（幂等）
  const committed = withMigrationPhase(verifying, MIGRATION_PHASE_COMMITTED);
  const committedPlan = planMigrationSweep(committed);
  assert.equal(committedPlan.stage, MIGRATION_STAGE_POST_COMMIT);
  assert.equal(committedPlan.autoComplete, true);
  assert.deepEqual(plain(committedPlan.steps),
    [MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH]);
  assert.deepEqual(plain(planMigrationSweep(committed)), plain(committedPlan), 'sweep 幂等：重复输出一致');
  // 崩溃点④ manifest 后源删除前崩溃：只剩删源 + 收尾
  const manifestWritten = withMigrationPhase(committed, MIGRATION_PHASE_MANIFEST_WRITTEN);
  assert.deepEqual(plain(planMigrationSweep(manifestWritten)),
    { stage: MIGRATION_STAGE_POST_COMMIT, autoComplete: true,
      steps: [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH] });
  // to-local 同款：committed 后按 D8 顺序补完
  const toLocalCommitted = withMigrationPhase(
    withMigrationPhase(newMigrationJournal(MIGRATION_TO_LOCAL, 'vault-4', T0),
      MIGRATION_PHASE_VERIFYING),
    MIGRATION_PHASE_COMMITTED);
  assert.deepEqual(plain(planMigrationSweep(toLocalCommitted).steps),
    [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH]);
  // done：只剩清 journal
  const done = withMigrationPhase(
    withMigrationPhase(toLocalCommitted, MIGRATION_PHASE_MANIFEST_WRITTEN),
    MIGRATION_PHASE_DONE);
  assert.deepEqual(plain(planMigrationSweep(done)),
    { stage: MIGRATION_STAGE_COMPLETED, autoComplete: true, steps: [MIGRATION_STEP_FINISH] });
});

test('51.1 源码断言：VaultMigration 零 import（vm 可测铁律），resolver 提供唯一 journal 路径（硬约束 14）', () => {
  const source = readSourceFile(modelUrl('VaultMigration.ets'));
  assert.ok(!/^import /m.test(source), 'VaultMigration.ets 必须零 import（vm 装载约束）');
  assert.ok(/migrationJournalFile/.test(readSourceFile(modelUrl('VaultPathResolver.ets'))),
    'journal 路径只从 VaultPathResolver 取');
});
