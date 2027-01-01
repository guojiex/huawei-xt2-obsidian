import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';

// ---------------------------------------------------------------------------
// v2.12「Git 库降级为本地库（可选清理 .git）」行为回归。
// 注册表侧走 esbuild + node:vm 真执行（test_vault_registry_names.mjs 同款 harness）：
// 软降级只翻 type、保留 git 字段、persist(true) 失败回滚、.git best-effort 清理。
// UI 侧（Index 删库令牌清理条件、DowngradeVaultDialog 文案铁律、原型锚点）走文本锚点。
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

function pushGitEntry(registry, overrides = {}) {
  const entry = {
    id: 'repo',
    vaultKey: 'repo-key',
    type: 'git',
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

test('软降级只翻 type，git 字段全部保留（可逆性）', () => {
  const { registry, fileOps } = createRegistry(['/sandbox/vaults/repo']);
  const entry = pushGitEntry(registry);

  const cleaned = registry.downgradeGitVaultToLocal('repo', false);

  assert.equal(cleaned, true, '未要求清理 .git 应返回 true');
  assert.equal(entry.type, 'local');
  assert.equal(entry.remote, 'https://example.invalid/repo.git');
  assert.equal(entry.branch, 'main');
  assert.equal(entry.pushBranch, 'xt2');
  assert.equal(entry.authUsername, 'user');
  assert.equal(entry.lastSyncAt, 12345);
  assert.equal(registry.state.currentVaultId, 'repo', '降级不得改动当前库指向');
  assert.ok(fileOps.some((op) => op[0] === 'persist'), '降级必须持久化注册表');
  assert.equal(fileOps.some((op) => op[1] === '/sandbox/vaults/repo'), false,
    '软降级不得触碰库目录本体（笔记与 mtime 零改动）');
});

test('list() 输出同步反映降级：type=local、remote 保留、pushBranch 不丢', () => {
  const { registry } = createRegistry(['/sandbox/vaults/repo']);
  pushGitEntry(registry);

  registry.downgradeGitVaultToLocal('repo', false);
  const listed = registry.list()[0];

  assert.equal(listed.type, 'local');
  assert.equal(listed.remote, 'https://example.invalid/repo.git');
  assert.equal(listed.branch, 'main');
  assert.equal(listed.pushBranch, 'xt2');
});

test('parseState 往返：降级后的 local 条目带 remote 字段可完整恢复', () => {
  const { registry } = createRegistry();
  const entry = pushGitEntry(registry);

  registry.downgradeGitVaultToLocal('repo', false);
  const restored = registry.parseState(JSON.stringify(registry.state));

  assert.equal(restored.vaults[0].type, 'local');
  assert.equal(restored.vaults[0].remote, 'https://example.invalid/repo.git');
  assert.equal(restored.vaults[0].pushBranch, 'xt2');
  assert.equal(restored.vaults[0].lastSyncAt, 12345);
});

test('非 Git 库与不存在的库拒绝降级', () => {
  const { registry } = createRegistry(['/sandbox/vaults/plain']);
  registry.state.vaults.push({ id: 'plain', vaultKey: 'k', type: 'local', createdAt: 1 });

  assert.throws(() => registry.downgradeGitVaultToLocal('plain', false), /目标不是已登记的 Git 库/);
  assert.throws(() => registry.downgradeGitVaultToLocal('missing', false), /库不存在/);
  assert.equal(registry.state.vaults[0].type, 'local');
});

test('persist(true) 失败时回滚内存 type 并抛错', () => {
  const { registry } = createRegistry(['/sandbox/vaults/repo']);
  const entry = pushGitEntry(registry);
  registry.persist = (mustSucceed = false) => {
    if (mustSucceed) throw new Error('preferences flush failed');
  };

  assert.throws(() => registry.downgradeGitVaultToLocal('repo', false), /preferences flush failed/);
  assert.equal(entry.type, 'git', '持久化失败必须恢复 type=git');
});

test('removeGitDir=true 时先持久化注册表，再 best-effort 删 vaults/<id>/.git', () => {
  const { registry, paths, fileOps } = createRegistry([
    '/sandbox/vaults/repo',
    '/sandbox/vaults/repo/.git'
  ]);
  pushGitEntry(registry);

  const cleaned = registry.downgradeGitVaultToLocal('repo', true);

  assert.equal(cleaned, true);
  assert.equal(paths.has('/sandbox/vaults/repo/.git'), false, '.git 必须被删除');
  assert.equal(paths.has('/sandbox/vaults/repo'), true, '库目录本体必须保留');
  assert.ok(fileOps.indexOf(['persist']) <
    fileOps.findIndex((op) => op[0] === 'rmdir' && op[1] === '/sandbox/vaults/repo/.git'),
    '注册表持久化必须发生在 .git 删除之前');
});

test('removeGitDir=true 但 .git 本就不存在：视为成功，无删除操作', () => {
  const { registry, fileOps } = createRegistry(['/sandbox/vaults/repo']);
  pushGitEntry(registry);

  const cleaned = registry.downgradeGitVaultToLocal('repo', true);

  assert.equal(cleaned, true);
  assert.equal(fileOps.some((op) => op[0] === 'rmdir' || op[0] === 'unlink'), false);
});

test('.git 清理失败不回滚降级：返回 false、type 保持 local', () => {
  const { registry, paths } = createRegistry([
    '/sandbox/vaults/repo',
    '/sandbox/vaults/repo/.git'
  ], {
    statSync(path) {
      if (path === '/sandbox/vaults/repo/.git') {
        throw new Error('读取 .git 失败');
      }
      return { isDirectory: () => true };
    }
  });
  const entry = pushGitEntry(registry);

  const cleaned = registry.downgradeGitVaultToLocal('repo', true);

  assert.equal(cleaned, false, '清理失败必须返回 false 供调用方 toast');
  assert.equal(entry.type, 'local', '清理失败不得回滚软降级');
  assert.equal(paths.has('/sandbox/vaults/repo/.git'), true, '.git 残件保留');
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
const prototype = readSourceFile(new URL(
  '../../docs/prototype/v2/index.html', import.meta.url));

test('删库令牌清理按 remote 兜底：降级残留 local+remote 也清令牌', () => {
  const deleteStart = indexSource.indexOf('private async doDeleteVault');
  assert.ok(deleteStart >= 0, 'doDeleteVault not found');
  const deleteBody = indexSource.slice(deleteStart, deleteStart + 4200);
  assert.match(deleteBody,
    /target\.type === 'git' \|\| target\.remote !== undefined/,
    '令牌清理条件必须扩展为 git 或带 remote 字段（防 AssetStoreKit 孤儿 alias）');
  assert.match(indexSource, /downgradeGitVaultToLocal/, 'Index 必须调用注册表降级方法');
});

test('降级弹窗：默认不勾选删除，勾选警示不可恢复，不出现备份话术（FR-011）', () => {
  const dialogStart = dialogsSource.indexOf('export struct DowngradeVaultDialog');
  assert.ok(dialogStart >= 0, 'DowngradeVaultDialog 必须存在');
  const dialogBody = dialogsSource.slice(dialogStart, dialogsSource.indexOf('}', dialogsSource.indexOf('build() {', dialogStart)));
  assert.match(dialogsSource, /@State removeGit: boolean = false/, '删除 .git 必须默认不勾');
  assert.match(dialogBody, /同时删除 Git 历史（\.git）/, '必须提供可选勾选删除 .git');
  assert.match(dialogBody, /未推送的本地提交将随 \.git 一并删除，不可恢复/, '勾选后必须警示不可恢复');
  assert.match(dialogBody, /远端仓库不受影响/, '说明必须声明远端不受影响');
  assert.doesNotMatch(dialogBody, /备份/, '删除确认文案不得出现备份话术（FR-011 铁律）');
});

test('库管理入口只对沙箱 Git 库显示「停止同步」', () => {
  // v2.83：门控与菜单项收进纯逻辑 VaultManagerActions，组件按菜单 kind 回调 onDowngrade。
  const actionsSource = readSourceFile(new URL(
    '../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
  assert.match(actionsSource,
    /if \(v\.type === 'git' && v\.rootKind !== 'external'\)/,
    '菜单项必须按 git + 非外部库分流');
  assert.match(managerSource, /onDowngrade/, '组件必须暴露 onDowngrade 回调');
  assert.match(indexSource, /onDowngrade: \(id: string\): void =>/, 'Index 必须接线 onDowngrade');
});

test('原型同步：降级按钮 + 确认弹窗 + 勾选警示', () => {
  assert.match(prototype, /data-vault-action="downgrade"/, '原型卡片必须有降级按钮');
  assert.match(prototype, /vaultActionRemoveGit/, '原型弹窗必须有删 .git 勾选');
  assert.match(prototype, /同时删除\s*\n?\s*Git 历史（\.git）|同时删除 Git 历史（\.git）/,
    '原型勾选文案必须与原生一致');
  assert.match(prototype, /未推送的本地提交将随 \.git\s*\n?\s*一并删除，不可恢复/,
    '原型警示文案必须与原生一致');
});
