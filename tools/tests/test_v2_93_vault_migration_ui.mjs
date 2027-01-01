// v2.93 —— 已有库迁入/迁出华为云空间：入口、弹窗与 Index 装配回归。
//
// 这一版不重写 v2.51 的迁移引擎，只验证把已有引擎接到真实用户路径上：
//   1. migrationEntryAvailability 的 特性 × 云状态 × 库类型 门控矩阵；
//   2. VaultManagerView 的「迁到云空间 / 迁回本机 / 继续迁移」按钮与门控；
//   3. VaultMigrationDialog 的三态文案、进度、取消 / 重试 / 放弃、隐私与 token 约束；
//   4. Index 的懒装配、关闭释放、启动 / 进库管理 sweep、提交后刷新与弹窗接线。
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

function loadBundle(sources) {
  const context = vm.createContext({ setTimeout, clearTimeout, Promise, Map, Set, Math, JSON });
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

function between(source, start, end) {
  const from = source.indexOf(start);
  assert.ok(from >= 0, `源码缺少片段：${start}`);
  const to = source.indexOf(end, from + start.length);
  assert.ok(to > from, `源码缺少结束片段：${end}`);
  return source.slice(from, to);
}

const migrationModelUrl = new URL('../../entry/src/main/ets/model/VaultMigration.ets', import.meta.url);
const migration = loadBundle([readSourceFile(migrationModelUrl)]);
const {
  migrationEntryAvailability,
  MIGRATION_TO_CLOUD,
  MIGRATION_TO_LOCAL
} = migration;

const indexSrc = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const managerSrc = readSourceFile(new URL('../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));
const dialogSrc = readSourceFile(new URL('../../entry/src/main/ets/components/VaultMigrationDialog.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

/* ---------------- 纯逻辑门控矩阵 ---------------- */

test('93.4 门控矩阵：特性关 / 云状态未就绪时所有库都不显示迁移入口', () => {
  const entries = [
    ['sandbox', 'local'],
    ['cloud', 'local'],
    ['external', 'local'],
    ['sandbox', 'git']
  ];
  for (const [rootKind, vaultType] of entries) {
    for (const [featureEnabled, cloudStateReady] of [
      [false, true], [true, false], [false, false]
    ]) {
      const result = migrationEntryAvailability(rootKind, vaultType, featureEnabled, cloudStateReady);
      assert.deepEqual(plain(result), { direction: 'none', guide: 'none' },
        `${rootKind}/${vaultType} feature=${featureEnabled} ready=${cloudStateReady}`);
    }
  }
});

test('93.4 门控矩阵：就绪时本机普通库迁云、云库迁回本机', () => {
  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'local', true, true)),
    { direction: 'to-cloud', guide: 'none' });
  assert.deepEqual(plain(migrationEntryAvailability('cloud', 'local', true, true)),
    { direction: 'to-local', guide: 'none' });
  assert.equal(MIGRATION_TO_CLOUD, 'to-cloud');
  assert.equal(MIGRATION_TO_LOCAL, 'to-local');
});

test('93.4 门控矩阵：Git 库先降级、外部目录库不迁，二者都不显示按钮', () => {
  const git = migrationEntryAvailability('sandbox', 'git', true, true);
  assert.deepEqual(plain(git), { direction: 'none', guide: 'git-downgrade-first' });

  for (const vaultType of ['local', 'git']) {
    const external = migrationEntryAvailability('external', vaultType, true, true);
    assert.deepEqual(plain(external), { direction: 'none', guide: 'none' });
  }

  assert.deepEqual(plain(migrationEntryAvailability('sandbox', 'unknown', true, true)),
    { direction: 'none', guide: 'none' });
  assert.deepEqual(plain(migrationEntryAvailability('', 'local', true, true)),
    { direction: 'to-cloud', guide: 'none' }, '空 rootKind 沿用 sandbox 默认值');
});

/* ---------------- VaultManagerView：入口与按钮 ---------------- */

test('93.4 VaultManagerView：按钮受 cloudFeatureEnabled / cloudStateReady 双重门控', () => {
  const canMigrate = between(managerSrc, 'private canMigrate(', 'private vaultHasNoNotes(');
  assert.match(canMigrate, /if \(!this\.cloudFeatureEnabled \|\| !this\.cloudStateReady\)/);
  assert.match(canMigrate, /return false;/);
  assert.match(canMigrate, /this\.pendingMigrationDirection\(v\)\.length > 0/);
  assert.match(canMigrate, /this\.migrationDirection\(v\) !== 'none'/);
});

test('93.4 VaultManagerView：迁移按钮文案、id 与回调只在 canMigrate 为真时渲染', () => {
  const label = between(managerSrc, 'private migrationLabel(', 'private canMigrate(');
  assert.match(label, /return '继续迁移';/);
  assert.match(label, /this\.migrationDirection\(v\) === MIGRATION_TO_CLOUD \? '迁到云空间' : '迁回本机'/);

  // v2.83：迁移项收进卡片「更多」菜单；门控 / 文案 / id 在纯逻辑，组件按 kind 回调。
  const actionsSrc = readSourceFile(new URL(
    '../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
  assert.match(actionsSrc, /label: migrationLabel,/);
  assert.match(actionsSrc, /id: 'vault-manager-migrate-' \+ v\.id,/);
  assert.match(actionsSrc, /tone: 'brand'/);
  const runner = between(managerSrc, 'private runMenuAction(', '@Builder');
  assert.match(runner, /if \(action\.kind === 'migrate'\) \{\s*this\.onMigrate\(v\.id\);/);
});

/* ---------------- VaultMigrationDialog：三态、进度与隐私 ---------------- */

test('93.4 弹窗：确认态区分迁云 / 迁回，含量级、后果与同名警示', () => {
  assert.match(dialogSrc, /return this\.isToCloud\(\) \? '迁到云空间？' : '迁回本机？'/);
  assert.match(dialogSrc, /同账号设备将自动看到它/);
  assert.match(dialogSrc, /迁移成功后，原本机目录会被删除；迁移失败或取消时原库不受影响/);
  assert.match(dialogSrc, /this\.vaultName === '我的笔记'/);
  assert.match(dialogSrc, /其他设备没有同名本机库/);
  assert.match(dialogSrc, /迁回后，其他同账号设备将不再看到这个库/);
  assert.match(dialogSrc, /仅存云端的文件需要先联网取回，请保持网络连接/);
  assert.match(dialogSrc, /共 ' \+ this\.fileCount \+ ' 个文件 · 约 ' \+ migrationFormatSize\(this\.totalBytes\)/);
});

test('93.4 弹窗：运行态显示篇数 / 百分比 / 取回批次，仅 copying 可取消', () => {
  assert.match(dialogSrc, /Text\('已复制 ' \+ this\.copiedFiles \+ ' \/ ' \+ this\.totalFiles \+ ' 篇'\)/);
  assert.match(dialogSrc, /Text\(this\.progressPercent\(\) \+ '%'\)/);
  assert.match(dialogSrc, /正在取回云端文件：' \+ this\.fetchDone \+ ' \/ ' \+ this\.fetchTotal \+ ' 批'/);
  assert.match(dialogSrc, /this\.mode === MODE_RUNNING && this\.progressPhase === MIGRATION_PHASE_COPYING/);
  assert.match(dialogSrc, /!this\.copyFinished && !this\.cancelling && !this\.abandoning/);
  assert.match(dialogSrc, /this\.cancelRequested = true;/);
  assert.match(dialogSrc, /shouldContinue: \(\): boolean => !this\.cancelRequested/);
  assert.match(dialogSrc, /this\.controller\?\.close\(\);/);
});

test('93.4 弹窗：失败态区分 pre/post-commit，重试 / 放弃 / 继续完成不越权', () => {
  assert.match(dialogSrc, /'迁移未完成，原库未受影响。'/);
  assert.match(dialogSrc, /'迁移已提交，但收尾未完成，请继续完成迁移。'/);
  assert.match(dialogSrc, /return this\.postCommit \? '继续完成' : '重试'/);
  assert.match(dialogSrc, /if \(!this\.postCommit\) \{[\s\S]*?'放弃迁移'/);
  assert.match(dialogSrc, /if \(this\.postCommit\) \{[\s\S]*?不能放弃/);
  assert.match(dialogSrc, /migrationHasPendingJournal\(stage(?:: string)?\)[\s\S]*?MIGRATION_STAGE_COMPLETED/);
});

test('93.4 弹窗：迁移已提交后收尾刷新异常不反报失败，仍关闭弹窗', () => {
  const success = between(dialogSrc, 'if (result.completed) {', 'if (result.cancelled) {');
  assert.match(success, /await this\.onCompleted\(this\.vaultId, this\.migrationDirection, result\);/);
  assert.match(success, /catch \(error\)/);
  assert.match(success, /this\.controller\?\.close\(\);/);
});

test('93.4 弹窗：running 时关闭入口被拦截，避免半途卸载迁移状态', () => {
  const close = between(dialogSrc, 'private closeDialog(): void {', 'private async abandon(');
  assert.match(close, /if \(this\.mode === MODE_RUNNING\) \{\s*return;\s*\}/);
  assert.match(close, /this\.controller\?\.close\(\);/);
});

test('93.4 弹窗：只用 token 样式、不读写文件 / 拼路径、不申请权限', () => {
  assert.doesNotMatch(dialogSrc, /\.(fontSize|padding|borderRadius|height|width|margin)\(\s*\d/);
  assert.match(dialogSrc, /FontSize\.|Space\.|Radius\.|Weight\./);
  assert.doesNotMatch(dialogSrc, /\b(fileIo|fs)\./);
  assert.doesNotMatch(dialogSrc, /filesDir|cloudFileDir|abilityContext|getContext\(/);
  assert.doesNotMatch(dialogSrc, /path\.(join|resolve)|@kit\.CoreFileKit/);
  assert.doesNotMatch(dialogSrc, /ohos\.permission\.|requestPermissionsFromUser/);
  assert.match(dialogSrc, /const MODE_CONFIRM: string = 'confirm';/);
  assert.match(dialogSrc, /const MODE_RUNNING: string = 'running';/);
  assert.match(dialogSrc, /const MODE_FAILED: string = 'failed';/);
});

/* ---------------- Index：装配、sweep 与提交后刷新 ---------------- */

test('93.4 Index：懒装配 VaultMigrationService，关闭特性时释放并清空待续标记', () => {
  assert.match(indexSrc, /private migrationService: VaultMigrationService \| null = null;/);
  assert.match(indexSrc, /private ensureMigrationService\(\): VaultMigrationService \| null/);
  const ensure = between(indexSrc, 'private ensureMigrationService()', 'private refreshMigrationPending()');
  assert.match(ensure, /if \(!this\.cloudFeatureOn\) \{\s*return null;\s*\}/);
  assert.match(ensure, /const cloud: CloudSyncService \| null = this\.ensureCloudService\(\);/);
  assert.match(ensure, /if \(cloud === null\) \{\s*return null;\s*\}/);
  assert.match(ensure, /this\.migrationService = new VaultMigrationService\(/);
  assert.match(ensure, /VaultRegistry\.get\(\)\.abilityContext\(\), VaultRegistry\.get\(\), cloud\)/);

  const feature = between(indexSrc, 'private setCloudSyncFeatureEnabled(', 'private ensureScreenSaverPreferenceStore()');
  assert.match(feature, /this\.migrationService = null;/);
  assert.match(feature, /this\.migrationPendingIds = \[\];/);
  assert.match(feature, /this\.migrationPendingDirections = \[\];/);
  assert.match(feature, /this\.cloudService\.detach\(\);/);
});

test('93.4 Index：进库管理页懒装配并回灌快照，随后 sweep；刷新注册表同步待续标记', () => {
  const open = between(indexSrc, 'private async openVaultManager(', 'private async openVaultStats(');
  assert.match(open, /if \(this\.cloudFeatureOn\)/);
  assert.match(open, /const cloud: CloudSyncService \| null = this\.ensureCloudService\(\);/);
  assert.match(open, /this\.ensureMigrationService\(\);/);
  assert.match(open, /this\.cloudSyncSnapshot = cloud\.currentSnapshot\(\);/);
  assert.match(open, /await this\.sweepCommittedMigrations\(\);/);

  const refresh = between(indexSrc, 'private refreshFromRegistry(): void {', 'private refreshVaultManagerShareSummaries()');
  assert.match(refresh, /this\.refreshMigrationPending\(\);/);
});

test('93.4 Index：启动恢复后会补跑 sweep，且 sweep 单飞', () => {
  const appear = between(indexSrc, '  aboutToAppear(): void {', '  private async loadAgentKitSlot');
  assert.match(appear, /void this\.initializeWorkspaceSession\(\);/);
  const startup = between(indexSrc, 'private async initializeWorkspaceSession(): Promise<void> {',
    'private async applyWorkspaceSession(');
  assert.match(startup, /workspaceInitialRenderReady = true;[\s\S]*?void this\.sweepCommittedMigrations\(\);/);

  const singleFlight = between(indexSrc, 'private sweepCommittedMigrations(): Promise<number> {', 'private async runMigrationSweep()');
  assert.match(singleFlight, /if \(this\.migrationSweepTask !== null\) \{\s*return this\.migrationSweepTask;\s*\}/);
  assert.match(singleFlight, /this\.migrationSweepTask = task;/);
  assert.match(singleFlight, /this\.migrationSweepTask = null;/);
});

test('93.4 Index：sweep 自动补完已提交 journal 后刷新注册表 / 云库行 / 当前工作区', () => {
  const sweep = between(indexSrc, 'private async runMigrationSweep()', 'private async openSystemCloudSettings()');
  assert.match(sweep, /completed = await service\.sweepCommitted\(\);/);
  assert.match(sweep, /this\.refreshMigrationPending\(\);/);
  assert.match(sweep, /this\.refreshFromRegistry\(\);/);
  assert.match(sweep, /this\.refreshCloudVaultRows\(\);/);
  assert.match(sweep, /await this\.refreshWorkspaceAfterPull\(\);/);
  assert.match(sweep, /this\.currentVaultId\.length > 0/);
});

test('93.4 Index：迁移确认弹窗接线、冲突预检、取消 / 放弃与续跑分支', () => {
  const open = between(indexSrc, 'private async openMigrationDialog(', 'private async finishMigrationSuccess(');
  assert.match(open, /if \(!this\.cloudFeatureOn\) \{\s*return;\s*\}/);
  assert.match(open, /if \(!await this\.flushWorkspaceSaves\(\)\)/);
  assert.match(open, /await this\.migrationSweepTask;/);
  assert.match(open, /service\.targetOccupied\(id, direction\)/);
  assert.match(open, /'目标位置已有同名内容，请先重命名后再迁移'/);
  assert.match(open, /new CustomDialogController\(\{/);
  assert.match(open, /builder: VaultMigrationDialog\(\{/);
  assert.match(open, /migrationDirection: direction,/);
  assert.match(open, /onAbandon:/);
  assert.match(open, /await service\.abandon\(vaultId\);/);
  assert.match(open, /'已取消迁移，原库未受影响'/);
  assert.match(open, /'已放弃迁移，原库未受影响'/);
  assert.match(open, /onCompleted:/);
  assert.match(open, /await this\.finishMigrationSuccess\(vaultId, runDirection\)/);
  assert.match(open, /autoCancel: false,/);
  assert.match(open, /customStyle: true/);
  assert.match(open, /pendingDirection\.length > 0 && journal === null/);
});

test('93.4 Index：成功后刷新摘要 / 注册表 / 云库行 / 当前工作区，并 toast 对应方向', () => {
  const finish = between(indexSrc, 'private async finishMigrationSuccess(', 'private createCloudVaultFromSyncPage()');
  assert.match(finish, /this\.refreshMigrationPending\(\);/);
  assert.match(finish, /this\.refreshVaultManagerShareSummaries\(\);/);
  assert.match(finish, /this\.refreshFromRegistry\(\);/);
  assert.match(finish, /this\.refreshCloudVaultRows\(\);/);
  assert.match(finish, /await this\.refreshWorkspaceAfterPull\(\);/);
  assert.match(finish, /runDirection === MIGRATION_TO_CLOUD \? '已迁移到华为云空间' : '已迁回本机'/);
});

test('93.4 Index → VaultManagerView：迁移 props 与回调已真实透传', () => {
  const managerCall = between(indexSrc, 'VaultManagerView({', 'GitSyncPane()');
  assert.match(managerCall, /cloudFeatureEnabled: this\.cloudFeatureOn,/);
  assert.match(managerCall, /cloudStateReady: this\.cloudFeatureOn && this\.cloudSyncSnapshot\.status !== 'disabled',/);
  assert.match(managerCall, /migrationPendingIds: this\.migrationPendingIds,/);
  assert.match(managerCall, /migrationPendingDirections: this\.migrationPendingDirections,/);
  assert.match(managerCall, /onMigrate: \(id: string\): void => \{ void this\.openMigrationDialog\(id\); \},/);
  assert.match(managerSrc, /onMigrate: \(id: string\) => void = \(id: string\) => \{\};/);
});

test('93.4 无新增权限：迁移组件不申请权限，模块权限清单保持现状', () => {
  const permissions = [...moduleJson.matchAll(/"name":\s*"(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['ohos.permission.INTERNET', 'ohos.permission.FILE_ACCESS_PERSIST']);
  assert.doesNotMatch(dialogSrc, /ohos\.permission\.|requestPermissionsFromUser/);
});
