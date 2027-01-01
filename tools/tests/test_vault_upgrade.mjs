import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';

// ---------------------------------------------------------------------------
// v2.18「本地库升回 Git 库」行为回归（v2.81 用户可见文案改为「恢复同步」）。
// 注册表侧走 esbuild + node:vm 真执行（test_vault_downgrade.mjs 同款 harness）：
// 升回只翻 type='git'、前置 local+remote、persist(true) 失败回滚、不触碰库目录。
// UI 侧（UpgradeVaultDialog 文案、库管理入口条件、Index 接线、错误阶段、原型锚点）
// 走文本锚点。reattach 分流不在本文件覆盖：GitSyncDialog 的 missingGit 是
// repositoryState 打开失败 + probeMissingGit 的通用判断，天然覆盖升回后缺 .git。
// ---------------------------------------------------------------------------

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
import { readSourceFile } from './lib/source.mjs';

function loadModule(source, globals = {}) {
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} }, ...globals });
  vm.runInContext(code, context);
  return context.module.exports;
}

const vaultModule = loadModule(readSourceFile(
  new URL('../../entry/src/main/ets/model/Vault.ets', import.meta.url)));
const registrySource = readSourceFile(
  new URL('../../entry/src/main/ets/model/VaultRegistry.ets', import.meta.url));

function createRegistry(existingPaths = [], ioOverrides = {}) {
  const paths = new Set(existingPaths);
  const fileOps = [];
  const fileIo = {
    accessSync(path) { return paths.has(path); },
    mkdirSync(path) { fileOps.push(['mkdir', path]); paths.add(path); },
    renameSync(source, target) { fileOps.push(['rename', source, target]); },
    statSync(path) { fileOps.push(['stat', path]); return { isDirectory: () => true }; },
    listFileSync(path) { fileOps.push(['list', path]); return []; },
    unlinkSync(path) { fileOps.push(['unlink', path]); paths.delete(path); },
    rmdirSync(path) { fileOps.push(['rmdir', path]); paths.delete(path); },
    ...ioOverrides
  };
  const { VaultRegistry } = loadModule(registrySource, {
    DEFAULT_VAULT_ID: vaultModule.DEFAULT_VAULT_ID,
    SAMPLE_VAULT_ID: vaultModule.SAMPLE_VAULT_ID,
    sanitizeVaultName: vaultModule.sanitizeVaultName,
    createExternalVaultAccess: () => ({ snapshot: () => [] }),
    // v2.38 云空间：剥掉 import 后这些符号必须由 vm globals 提供（默认关，测试不触达云路径）
    createCloudVaultAccess: () => ({ snapshot: () => [], kind: 'cloud' }),
    CLOUD_ROOT_KIND: 'cloud',
    cloudFactoryDecision: () => 'other',
    cloudStorageOptionEnabled: () => false,
    fileIo,
    hilog: { warn() {}, info() {}, error() {}, debug() {} }
  });
  const registry = Object.create(VaultRegistry.prototype);
  registry.resolver = {
    vaultsRoot: () => '/sandbox/vaults',
    vaultDir: (id) => `/sandbox/vaults/${id}`,
    trashDir: (key) => `/sandbox/trash/${key}`,
    draftsVaultDir: (key) => `/sandbox/drafts/${key}`
  };
  registry.accessCache = new Map();
  registry.state = { vaults: [], currentVaultId: '' };
  registry.persist = () => { fileOps.push(['persist']); };
  return { registry, paths, fileOps };
}

/** v2.12 软降级后的库：type='local' 但 remote / branch / pushBranch 等全部保留。 */
function pushDowngradedEntry(registry, overrides = {}) {
  const entry = {
    id: 'repo',
    vaultKey: 'repo-key',
    type: 'local',
    createdAt: 1,
    remote: 'https://example.invalid/repo.git',
    branch: 'main',
    pushBranch: 'xt2',
    authUsername: 'user',
    lastSyncAt: 12345,
    ...overrides
  };
  registry.state.vaults.push(entry);
  registry.state.currentVaultId = entry.id;
  return entry;
}

test('升回只翻 type=git，保留字段与当前库指向，不触碰库目录', () => {
  const { registry, fileOps } = createRegistry(['/sandbox/vaults/repo']);
  const entry = pushDowngradedEntry(registry);

  registry.upgradeLocalVaultToGit('repo');

  assert.equal(entry.type, 'git');
  assert.equal(entry.remote, 'https://example.invalid/repo.git');
  assert.equal(entry.branch, 'main');
  assert.equal(entry.pushBranch, 'xt2');
  assert.equal(entry.authUsername, 'user');
  assert.equal(entry.lastSyncAt, 12345);
  assert.equal(registry.state.currentVaultId, 'repo', '升回不得改动当前库指向');
  assert.ok(fileOps.some((op) => op[0] === 'persist'), '升回必须持久化注册表');
  assert.equal(fileOps.some((op) => op[1] === '/sandbox/vaults/repo'), false,
    '升回不得触碰库目录本体（笔记与 mtime 零改动）');
});

test('升回 + 降级往返：字段与令牌线索不丢，可反复切换', () => {
  const { registry } = createRegistry(['/sandbox/vaults/repo', '/sandbox/vaults/repo/.git']);
  const entry = pushDowngradedEntry(registry);

  registry.upgradeLocalVaultToGit('repo');
  registry.downgradeGitVaultToLocal('repo', false);
  registry.upgradeLocalVaultToGit('repo');

  assert.equal(entry.type, 'git');
  assert.equal(entry.remote, 'https://example.invalid/repo.git');
  assert.equal(entry.pushBranch, 'xt2');
});

test('list() 输出同步反映升回：type=git、remote 保留', () => {
  const { registry } = createRegistry(['/sandbox/vaults/repo']);
  pushDowngradedEntry(registry);

  registry.upgradeLocalVaultToGit('repo');
  const listed = registry.list()[0];

  assert.equal(listed.type, 'git');
  assert.equal(listed.remote, 'https://example.invalid/repo.git');
  assert.equal(listed.pushBranch, 'xt2');
});

test('纯本地库（无 remote）、Git 库与不存在的库拒绝升回', () => {
  const { registry } = createRegistry(['/sandbox/vaults/plain']);
  registry.state.vaults.push({ id: 'plain', vaultKey: 'k', type: 'local', createdAt: 1 });
  registry.state.vaults.push({ id: 'stillgit', vaultKey: 'g', type: 'git', createdAt: 1, remote: 'https://x/y.git' });

  assert.throws(() => registry.upgradeLocalVaultToGit('plain'), /目标不是可升回的本地库/);
  assert.throws(() => registry.upgradeLocalVaultToGit('stillgit'), /目标不是可升回的本地库/);
  assert.throws(() => registry.upgradeLocalVaultToGit('missing'), /库不存在/);
  assert.equal(registry.state.vaults[0].type, 'local');
  assert.equal(registry.state.vaults[1].type, 'git');
});

test('persist(true) 失败时回滚内存 type 并抛错', () => {
  const { registry } = createRegistry(['/sandbox/vaults/repo']);
  const entry = pushDowngradedEntry(registry);
  registry.persist = (mustSucceed = false) => {
    if (mustSucceed) throw new Error('preferences flush failed');
  };

  assert.throws(() => registry.upgradeLocalVaultToGit('repo'), /preferences flush failed/);
  assert.equal(entry.type, 'local', '持久化失败必须恢复 type=local');
});

// ---------------------------------------------------------------------------
// UI 侧文本锚点。
// ---------------------------------------------------------------------------

const dialogsSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/VaultDialogs.ets', import.meta.url));
const managerSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));
const indexSource = readSourceFile(new URL(
  '../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const errorStoreSource = readSourceFile(new URL(
  '../../entry/src/main/ets/model/RecentErrorStore.ets', import.meta.url));
const prototype = readSourceFile(new URL(
  '../../docs/prototype/v2/index.html', import.meta.url));

test('升回弹窗：说明分流文案、路径行、按钮，不出现备份话术（FR-011）', () => {
  const dialogStart = dialogsSource.indexOf('export struct UpgradeVaultDialog');
  assert.ok(dialogStart >= 0, 'UpgradeVaultDialog 必须存在');
  const dialogEnd = dialogsSource.indexOf('\n}', dialogsSource.indexOf('build() {', dialogStart));
  const dialogBody = dialogsSource.slice(dialogStart, dialogEnd);
  assert.match(dialogBody, /笔记内容保持不变/, '必须声明笔记内容不变');
  assert.match(dialogBody, /远端仓库不受影响/, '必须声明远端仓库不受影响');
  assert.match(dialogBody, /首次同步前需在同步页重新关联远端/, '必须明示 .git 已删分流');
  assert.match(dialogBody, /Text\(this\.vaultId\)/, '必须显示库名（v2.81 后不再是 vaults/<id> 路径行）');
  assert.match(dialogBody, /'取消'/, '必须有取消按钮');
  assert.match(dialogBody, /'恢复同步'/, '确认按钮文案必须是「恢复同步」');
  assert.doesNotMatch(dialogBody, /备份/, '升回确认文案不得出现备份话术（FR-011 铁律）');
});

test('库管理入口只对降级保留 remote 的沙箱本地库显示「恢复同步」', () => {
  // v2.83：门控与菜单项收进纯逻辑 VaultManagerActions，组件按菜单 kind 回调 onUpgrade。
  const actionsSource = readSourceFile(new URL(
    '../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
  assert.match(actionsSource,
    /if \(v\.type === 'local' && v\.remote !== undefined && v\.rootKind !== 'external'\)/,
    '菜单项必须按 local + remote 保留 + 非外部库分流');
  assert.match(actionsSource, /vault-manager-upgrade-/, '恢复同步菜单项必须有稳定 id 锚点');
  assert.match(managerSource, /onUpgrade/, '组件必须暴露 onUpgrade 回调');
  assert.match(dialogsSource, /恢复同步后：重新出现在同步入口/, '升回确认框必须说明恢复的同步能力');
  assert.match(dialogsSource, /Text\(this\.remote\)/, '升回确认框必须展示保留的远端地址');
  assert.doesNotMatch(managerSource, /降级时保留的远端配置/,
    'v2.92 对齐原型后不再在卡片列表下重复技术说明；升回语义由确认框承载');
});

test('Index 接线：弹窗 → doUpgradeVault → 注册表升回 + 失败阶段 upgrade', () => {
  assert.match(indexSource, /UpgradeVaultDialog/, 'Index 必须导入并拉起升回弹窗');
  assert.match(indexSource, /upgradeLocalVaultToGit/, 'Index 必须调用注册表升回方法');
  assert.match(indexSource, /onUpgrade: \(id: string\): void =>/, 'Index 必须接线 onUpgrade');
  assert.match(indexSource, /'恢复同步失败', error, 'vault', 'upgrade'/,
    '升回失败必须走 toastRegistryError 并标 upgrade 阶段');
  assert.match(indexSource, /phase = 'upgrade'/, 'toastRegistryError 必须有升回分支');
  assert.match(indexSource, /已恢复同步/, '成功 toast 文案');
});

test('RecentErrorStore：upgrade 阶段入枚举、白名单与中文标签', () => {
  assert.match(errorStoreSource, /'downgrade' \| 'upgrade';/, 'RecentErrorPhase 必须含 upgrade');
  assert.match(errorStoreSource, /'downgrade', 'upgrade'/, 'PHASE_VALUES 白名单必须含 upgrade');
  assert.match(errorStoreSource, /case 'upgrade': return '升回';/, '阶段中文标签');
});

test('原型同步：降级标记 downgraded 演示态 + 升回按钮/弹窗/确认翻转', () => {
  assert.match(prototype, /vault\.downgraded=true/, '降级确认必须标记 downgraded 演示态');
  assert.match(prototype, /data-vault-action="upgrade"/, '原型卡片必须有升回按钮');
  assert.match(prototype, /v\.type==='local'&&v\.downgraded/, '升回按钮只对降级演示态本地库显示');
  assert.match(prototype, /'恢复同步？'/, '原型弹窗标题');
  assert.match(prototype, /vault\.type='git';delete vault\.downgraded/,
    '原型确认必须翻回 git 并清掉降级标记');
  assert.match(prototype, /toast\('已恢复同步'/, '原型 toast 文案');
});
