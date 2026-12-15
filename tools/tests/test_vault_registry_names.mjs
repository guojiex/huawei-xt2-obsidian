import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';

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

function createRegistry(vaultIds = [], existingPaths = [], ioOverrides = {}, externalAccessFactory = () => ({
  snapshot: () => [
    { name: 'note.md', isDir: false },
    { name: 'attachments', isDir: true }
  ]
}), cloudOverrides = {}) {
  const cloudState = {
    decision: 'other',
    storageOptionEnabled: false,
    cloudAccessFactory: () => ({ snapshot: () => [], kind: 'cloud' }),
    sandboxAccessFactory: () => ({ snapshot: () => [], kind: 'sandbox' }),
    ...cloudOverrides
  };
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
    createExternalVaultAccess: externalAccessFactory,
    // v2.38 云空间：剥掉 import 后这些符号必须由 vm globals 提供；默认关闭态，可经 cloudOverrides 翻转
    createSandboxVaultAccess: (...args) => cloudState.sandboxAccessFactory(...args),
    createCloudVaultAccess: (...args) => cloudState.cloudAccessFactory(...args),
    CLOUD_ROOT_KIND: 'cloud',
    cloudFactoryDecision: () => cloudState.decision,
    cloudStorageOptionEnabled: () => cloudState.storageOptionEnabled,
    fileIo,
    hilog: { warn() {}, info() {}, error() {}, debug() {} }
  });
  const registry = Object.create(VaultRegistry.prototype);
  registry.state = {
    vaults: vaultIds.map((id, index) => ({
      id,
      vaultKey: `key-${index}`,
      type: 'local',
      createdAt: index
    })),
    currentVaultId: vaultIds[0] ?? ''
  };
  registry.resolver = {
    vaultsRoot: () => '/sandbox/vaults',
    vaultDir: (id) => `/sandbox/vaults/${id}`,
    // v2.38 云空间根：与沙箱根平行的另一棵树，证明云库绝不落到 filesDir
    cloudVaultsRoot: () => '/cloud/vaults',
    cloudVaultDir: (id) => `/cloud/vaults/${id}`,
    gitImportMarkerDir: (id) => `/sandbox/vaults/.git-imports/${id}`,
    // v1.5 15.6：删库要顺带清掉 App 私有数据（回收站 / 草稿），两者都在沙箱里按 vaultKey 分目录。
    trashDir: (key) => `/sandbox/trash/${key}`,
    draftsVaultDir: (key) => `/sandbox/drafts/${key}`,
    // v2.17：版本历史快照同属 App 私有数据，删库随回收站 / 草稿一并清理。
    historyVaultDir: (key) => `/sandbox/note-history/${key}`
  };
  registry.ensureVaultsRoot = () => {};
  // v1.5：真机构造才会走到类字段初始化，这里用原型手工搭的对象得自己补上缓存 Map。
  registry.accessCache = new Map();
  registry.newVaultKey = () => 'new-key';
  registry.isSafeVaultKey = (key) => key.length > 0;
  registry.persist = () => { fileOps.push(['persist']); };
  return { registry, paths, fileOps };
}

test('vault names trim surrounding whitespace before removing every leading dot', () => {
  assert.equal(vaultModule.sanitizeVaultName(' .. '), '');
  assert.equal(vaultModule.sanitizeVaultName(' .folder '), 'folder');
  assert.equal(vaultModule.sanitizeVaultName('  ...notes  '), 'notes');
  assert.equal(vaultModule.sanitizeVaultName(' ../计划/草稿:\\?*"<>|\u0001 '), '计划草稿');
});

test('native create rejects a whitespace-wrapped dot-only name before filesystem access', () => {
  const { registry, fileOps } = createRegistry();

  assert.throws(() => registry.createLocal(' .. '), /库名不能为空/);
  assert.deepEqual(fileOps, []);
  assert.equal(registry.state.vaults.length, 0);
});

test('native ID selection checks registered IDs and orphan directories, and rename preview excludes itself', () => {
  const { registry } = createRegistry(
    ['阅读笔记', '阅读笔记-3'],
    ['/sandbox/vaults/阅读笔记-2']
  );

  assert.equal(registry.uniqueVaultId('阅读笔记', ''), '阅读笔记-4');
  assert.equal(registry.previewRenameId('阅读笔记', '阅读笔记'), '阅读笔记');
  assert.equal(registry.previewRenameId('阅读笔记', '阅读笔记-3'), '阅读笔记-3-2');
  assert.throws(() => registry.previewRenameId('阅读笔记', ' .. '), /库名不能为空/);
});

test('external registration stores the picker URI without copying or resolving it as a sandbox path', () => {
  const snapshots = [];
  const { registry, fileOps } = createRegistry([], [], {}, (uri) => ({
    snapshot() {
      snapshots.push(uri);
      return [
        { name: '嵌套/笔记.MARKDOWN', isDir: false },
        { name: '附件', isDir: true }
      ];
    }
  }));

  const entry = registry.registerExternal('My Notes', 'file://docs/picked/My%20Notes', 12345);

  assert.deepEqual(snapshots, ['file://docs/picked/My%20Notes']);
  assert.equal(entry.id, 'My Notes');
  assert.equal(entry.type, 'local');
  assert.equal(entry.rootKind, 'external');
  assert.equal(entry.rootUri, 'file://docs/picked/My%20Notes');
  assert.equal(entry.grantedAt, 12345);
  assert.equal(registry.accessCache.get(entry.id) !== undefined, true);
  assert.deepEqual(fileOps, [['persist']]);
});

test('external registration rejects a folder with no visible Markdown before changing registry state', () => {
  const { registry, fileOps } = createRegistry([], [], {}, () => ({ snapshot: () => [
    { name: 'attachments', isDir: true }
  ] }));

  assert.throws(() => registry.registerExternal('Empty', 'file://docs/empty', 12345), /没有可见的 Markdown/);
  assert.equal(registry.state.vaults.length, 0);
  assert.deepEqual(fileOps, []);
});

test('external registration rejects duplicate URIs and invalid URI or grant time', () => {
  const { registry } = createRegistry();
  registry.state.vaults.push({
    id: 'Existing', vaultKey: 'existing-key', type: 'local', createdAt: 1,
    rootKind: 'external', rootUri: 'file://docs/existing', grantedAt: 1
  });

  assert.throws(() => registry.registerExternal('Again', 'file://docs/existing', 2), /已经关联/);
  assert.throws(() => registry.registerExternal('Bad', '/ordinary/path', 2), /URI 无效/);
  assert.throws(() => registry.registerExternal('Bad', 'file://docs/bad', 0), /授权时间无效/);
  assert.equal(registry.state.vaults.length, 1);
});

test('external registration persistence failure rolls back the entry and accessor cache', () => {
  const { registry } = createRegistry();
  registry.persist = (mustSucceed = false) => {
    if (mustSucceed) throw new Error('preferences flush failed');
  };

  assert.throws(() => registry.registerExternal('Failure', 'file://docs/failure', 12345), /preferences flush failed/);
  assert.equal(registry.state.vaults.length, 0);
  assert.equal(registry.accessCache.size, 0);
});

test('Git push branch defaults to xt2 and stays with its vault through rename', () => {
  const { registry } = createRegistry([], ['/sandbox/vaults/repo']);
  const entry = registry.registerGit('repo', 'https://example.invalid/repo.git', 'main', '');

  assert.equal(entry.pushBranch, 'xt2');
  registry.updateGitPushBranch('repo', 'phone/notes');
  assert.equal(registry.list()[0].pushBranch, 'phone/notes');

  const renamed = registry.rename('repo', 'renamed');
  assert.equal(renamed.pushBranch, 'phone/notes');
  assert.equal(registry.list()[0].pushBranch, 'phone/notes');
});

test('Git push branches are isolated by vault', () => {
  const { registry } = createRegistry([], ['/sandbox/vaults/first', '/sandbox/vaults/second']);
  registry.registerGit('first', 'https://example.invalid/first.git', 'main', '');
  registry.registerGit('second', 'https://example.invalid/second.git', 'master', '');

  registry.updateGitPushBranch('first', 'phone/notes');
  registry.updateGitPushBranch('second', 'tablet/notes');

  assert.deepEqual(Array.from(registry.list(), (entry) => entry.pushBranch),
    ['phone/notes', 'tablet/notes']);
});

test('legacy Git registry entries without a push branch default to xt2', () => {
  const { registry } = createRegistry();

  const loaded = registry.parseState(JSON.stringify({
    vaults: [{ id: 'repo', type: 'git', createdAt: 1, branch: 'main' }],
    currentVaultId: 'repo'
  }));

  assert.equal(loaded.vaults[0].branch, 'main');
  assert.equal(loaded.vaults[0].pushBranch, 'xt2');
});

test('Git push branch persistence failure restores the previous per-vault value', () => {
  const { registry } = createRegistry();
  const entry = {
    id: 'repo', vaultKey: 'repo-key', type: 'git', createdAt: 1, pushBranch: 'xt2'
  };
  registry.state.vaults.push(entry);
  registry.persist = (mustSucceed = false) => {
    if (mustSucceed) throw new Error('preferences flush failed');
  };

  assert.throws(() => registry.updateGitPushBranch('repo', 'phone/notes'), /preferences flush failed/);
  assert.equal(entry.pushBranch, 'xt2');
});

test('rename to an occupied name takes the next suffix and leaves the other vault untouched', () => {
  const { registry, fileOps } = createRegistry(['A', 'A-2'], ['/sandbox/vaults/A', '/sandbox/vaults/A-2']);

  const renamed = registry.rename('A', 'A-2');

  assert.equal(renamed.id, 'A-2-2');
  assert.equal(registry.state.currentVaultId, 'A-2-2');
  assert.deepEqual(registry.state.vaults.map((vault) => vault.id), ['A-2-2', 'A-2']);
  assert.deepEqual(fileOps.filter((op) => op[0] === 'rename'),
    [['rename', '/sandbox/vaults/A', '/sandbox/vaults/A-2-2']]);
});

test('rename rejects an illegal name without touching the registry or the filesystem', () => {
  const { registry, fileOps } = createRegistry(['A'], ['/sandbox/vaults/A']);

  assert.throws(() => registry.rename('A', ' . '), /库名不能为空/);
  assert.deepEqual(fileOps, []);
  assert.deepEqual(registry.state.vaults.map((vault) => vault.id), ['A']);
  assert.equal(registry.state.currentVaultId, 'A');
});

test('removing the last vault empties the registry and the same name can be created again', () => {
  const { registry, fileOps } = createRegistry(['A'], ['/sandbox/vaults/A']);

  registry.remove('A');
  assert.equal(registry.state.vaults.length, 0);
  assert.equal(registry.state.currentVaultId, '');

  const recreated = registry.createLocal('A');
  assert.equal(recreated.id, 'A');
  assert.equal(recreated.type, 'local');
  assert.equal(registry.state.vaults.length, 1);
  assert.ok(fileOps.some((op) => op[0] === 'rmdir' && op[1] === '/sandbox/vaults/A'));
  assert.ok(fileOps.some((op) => op[0] === 'mkdir' && op[1] === '/sandbox/vaults/A'));
});

test('removing a vault also clears its trash and drafts directories', () => {
  const { registry, fileOps } = createRegistry(
    ['A'],
    ['/sandbox/vaults/A', '/sandbox/trash/key-0', '/sandbox/drafts/key-0']
  );

  registry.remove('A');

  // 按 vaultKey（不是 id）定位 —— 库改名之后私有数据仍找得到，这是 15.6 的要点。
  assert.ok(fileOps.some((op) => op[0] === 'rmdir' && op[1] === '/sandbox/trash/key-0'),
    '删库必须清掉该库的回收站');
  assert.ok(fileOps.some((op) => op[0] === 'rmdir' && op[1] === '/sandbox/drafts/key-0'),
    '删库必须清掉该库的草稿');
});

test('external vault removal persists detachment before clearing sandbox-private data', () => {
  const { registry, paths, fileOps } = createRegistry([], [
    '/sandbox/trash/external-key',
    '/sandbox/drafts/external-key'
  ]);
  registry.state.vaults.push({
    id: 'External', vaultKey: 'external-key', type: 'local', createdAt: 1,
    rootKind: 'external', rootUri: 'file://docs/external', grantedAt: 1
  });
  registry.state.currentVaultId = 'External';
  registry.persist = (mustSucceed = false) => {
    assert.equal(mustSucceed, true);
    fileOps.push(['persist-external-detach']);
    return true;
  };

  registry.remove('External');

  assert.equal(registry.state.vaults.length, 0);
  assert.ok(fileOps.findIndex((op) => op[0] === 'persist-external-detach') <
    fileOps.findIndex((op) => op[0] === 'rmdir' && op[1] === '/sandbox/trash/external-key'));
  assert.equal(paths.has('/sandbox/trash/external-key'), false);
  assert.equal(paths.has('/sandbox/drafts/external-key'), false);
  assert.equal(fileOps.some((op) => op[1] === '/sandbox/vaults/External'), false,
    '解除外部关联不得递归删除授权目录');
});

test('external vault removal persistence failure preserves private data and restores registry state', () => {
  const { registry, paths, fileOps } = createRegistry([], [
    '/sandbox/trash/external-key',
    '/sandbox/drafts/external-key'
  ]);
  const entry = {
    id: 'External', vaultKey: 'external-key', type: 'local', createdAt: 1,
    rootKind: 'external', rootUri: 'file://docs/external', grantedAt: 1
  };
  registry.state.vaults.push(entry);
  registry.state.currentVaultId = 'External';
  registry.accessCache.set('External', {});
  registry.persist = () => {
    fileOps.push(['persist-external-detach-failed']);
    throw new Error('preferences flush failed');
  };

  assert.throws(() => registry.remove('External'), /preferences flush failed/);

  assert.deepEqual(registry.state.vaults, [entry]);
  assert.equal(registry.state.currentVaultId, 'External');
  assert.equal(registry.accessCache.has('External'), false,
    '调用方已释放系统授权，失败时应忘记旧访问器');
  assert.equal(paths.has('/sandbox/trash/external-key'), true);
  assert.equal(paths.has('/sandbox/drafts/external-key'), true);
  assert.equal(fileOps.some((op) => op[0] === 'rmdir'), false,
    'Preferences 落盘失败时不得清除可恢复私有数据');
});

test('a failing private data cleanup does not resurrect a half-removed registry', () => {
  const { registry } = createRegistry(
    ['A'],
    ['/sandbox/vaults/A', '/sandbox/trash/key-0'],
    {
      statSync(path) {
        if (path === '/sandbox/trash/key-0') {
          throw new Error('回收站占用中');
        }
        return { isDirectory: () => true };
      }
    }
  );

  // 库目录已经删掉了，这里必须留一个「注册表已净」而不是抛回去变成半状态。
  registry.remove('A');
  assert.equal(registry.state.vaults.length, 0);
});

test('a failing vault tree removal keeps the entry and the current vault in the registry', () => {
  const { registry } = createRegistry(['A', 'B'], ['/sandbox/vaults/A', '/sandbox/vaults/B'], {
    statSync(path) {
      if (path === '/sandbox/vaults/A') {
        throw new Error('读取目录失败');
      }
      return { isDirectory: () => true };
    }
  });

  assert.throws(() => registry.remove('A'), /读取目录失败/);
  assert.deepEqual(registry.state.vaults.map((vault) => vault.id), ['A', 'B']);
  assert.equal(registry.state.currentVaultId, 'A');
});

test('first install creates only an empty personal vault (v1.82: no preset tutorial vault)', () => {
  const { registry } = createRegistry();

  registry.createInitialVaults();

  assert.deepEqual(registry.state.vaults.map((vault) => vault.id), [vaultModule.DEFAULT_VAULT_ID]);
  assert.equal(registry.state.currentVaultId, vaultModule.DEFAULT_VAULT_ID);
  assert.equal(registry.firstInstallNotePath(), '');
});

test('existing registries retain a valid first-install marker and ignore malformed values', () => {
  const { registry } = createRegistry();
  const vault = { id: 'local', vaultKey: 'key-0', type: 'local', createdAt: 0 };

  assert.equal(registry.parseState(JSON.stringify({ vaults: [vault], currentVaultId: 'local' }))?.initialNotePath,
    undefined);
  assert.equal(registry.parseState(JSON.stringify({
    vaults: [vault], currentVaultId: 'local', initialNotePath: '00_开始/快速上手.md'
  }))?.initialNotePath, '00_开始/快速上手.md');
  assert.equal(registry.parseState(JSON.stringify({
    vaults: [vault], currentVaultId: 'local', initialNotePath: 42
  }))?.initialNotePath, undefined);
});

test('first-install marker remains pending if the registry cannot persist its removal', () => {
  const { registry } = createRegistry();
  registry.state.initialNotePath = '00_开始/快速上手.md';
  registry.persist = () => false;

  assert.equal(registry.markFirstInstallNoteOpened(), false);
  assert.equal(registry.firstInstallNotePath(), '00_开始/快速上手.md');

  registry.persist = () => true;
  assert.equal(registry.markFirstInstallNoteOpened(), true);
  assert.equal(registry.firstInstallNotePath(), '');
});

// ---- v2.38 云空间协同库（38.2）：装配层分流与门控 ----

test('v2.38 accessFor：关闭态遇到历史 cloud 条目必须 block，绝不静默落到沙箱工厂', () => {
  const cloudCalls = [];
  const sandboxCalls = [];
  const { registry } = createRegistry(['c1'], [], {}, () => ({ snapshot: () => [] }), {
    decision: 'block',
    cloudAccessFactory: (...args) => {
      cloudCalls.push(args);
      return { snapshot: () => [], kind: 'cloud' };
    },
    sandboxAccessFactory: (...args) => {
      sandboxCalls.push(args);
      return { snapshot: () => [], kind: 'sandbox' };
    }
  });
  // 手工把条目标记成云库（模拟历史内测包写入的 rootKind='cloud'）
  registry.state.vaults[0].rootKind = 'cloud';

  assert.throws(() => registry.accessFor('c1'), /未启用华为云空间库/);
  assert.equal(registry.accessCache.has('c1'), false, 'block 时不得缓存任何访问器');
  assert.equal(cloudCalls.length, 0, 'block 时不得实例化云访问器');
  assert.equal(sandboxCalls.length, 0, 'block 时严禁退回沙箱工厂（会读错根）');
});

test('v2.38 accessFor：开关打开且条目是云库时走 createCloudVaultAccess 并缓存', () => {
  const cloudCalls = [];
  const { registry } = createRegistry(['c2'], [], {}, () => ({ snapshot: () => [] }), {
    decision: 'cloud',
    cloudAccessFactory: (...args) => {
      cloudCalls.push(args);
      return { snapshot: () => [], kind: 'cloud' };
    }
  });
  registry.state.vaults[0].rootKind = 'cloud';

  const access = registry.accessFor('c2');
  assert.equal(access.kind, 'cloud');
  assert.equal(cloudCalls.length, 1, '云库必须经云工厂装配');
  assert.equal(registry.accessCache.get('c2'), access, '云访问器同样进缓存，第二次命中缓存不重建');
  registry.accessFor('c2');
  assert.equal(cloudCalls.length, 1);
});

test('v2.38 accessFor：非云库条目（other）仍走沙箱工厂，云工厂零调用', () => {
  const cloudCalls = [];
  const sandboxCalls = [];
  const { registry } = createRegistry(['s1'], [], {}, () => ({ snapshot: () => [] }), {
    decision: 'other',
    cloudAccessFactory: (...args) => {
      cloudCalls.push(args);
      return { snapshot: () => [], kind: 'cloud' };
    },
    sandboxAccessFactory: (...args) => {
      sandboxCalls.push(args);
      return { snapshot: () => [], kind: 'sandbox' };
    }
  });

  const access = registry.accessFor('s1');
  assert.equal(access.kind, 'sandbox');
  assert.equal(sandboxCalls.length, 1);
  assert.equal(cloudCalls.length, 0, '普通沙箱库不得误走云工厂');
});

test('v2.38 createCloudVault：开关关闭时在任何文件操作前直接拒绝', () => {
  const { registry, fileOps } = createRegistry([], [], {}, () => ({ snapshot: () => [] }), {
    storageOptionEnabled: false
  });
  assert.throws(() => registry.createCloudVault('我的云库'), /未启用华为云空间库/);
  assert.equal(registry.state.vaults.length, 0, '拒绝时不得入表');
  assert.deepEqual(fileOps.filter((op) => op[0] === 'mkdir'), [], '拒绝时不得建任何目录');
});

test('v2.38 createCloudVault：打开后在 cloudFileDir 建库、入表打 cloud 标记、不碰沙箱根', () => {
  const { registry, fileOps } = createRegistry([], [], {}, () => ({ snapshot: () => [] }), {
    storageOptionEnabled: true
  });
  const entry = registry.createCloudVault('我的云库');

  assert.equal(entry.rootKind, 'cloud');
  assert.equal(typeof entry.grantedAt, 'number');
  const mkdirs = fileOps.filter((op) => op[0] === 'mkdir').map((op) => op[1]);
  assert.ok(mkdirs.some((p) => p.startsWith('/cloud/vaults/')),
    `云库目录必须建在 cloudFileDir 下，实际 mkdir：${JSON.stringify(mkdirs)}`);
  assert.ok(!mkdirs.some((p) => p.startsWith('/sandbox/vaults/')), '云库建库不得在 filesDir 沙箱根建目录');
  assert.ok(fileOps.some((op) => op[0] === 'persist'), '入表后必须持久化');
  assert.equal(registry.state.vaults[0].rootKind, 'cloud');
});

test('v2.38 parseState：rootKind=cloud 单字段即可作数（云库无授权 URI），半个标记不残留', () => {
  const { registry } = createRegistry();
  const parsed = registry.parseState(JSON.stringify({
    vaults: [
      { id: 'cloud-1', vaultKey: 'k1', type: 'local', createdAt: 1, rootKind: 'cloud' },
      { id: 'weird', vaultKey: 'k2', type: 'local', createdAt: 2, rootKind: 'cloud', rootUri: 'file://x' }
    ],
    currentVaultId: 'cloud-1'
  }));
  assert.equal(parsed.vaults[0].rootKind, 'cloud');
  assert.equal(parsed.vaults[0].rootUri, undefined, '云库不应带外部授权 URI');
  assert.equal(parsed.vaults[1].rootKind, 'cloud', 'cloud 判定只看 rootKind，附带的 rootUri 不影响云标记');
});

test('v2.38 ensureVaultDirs：云库条目跳过沙箱补建，绝不在 filesDir 制造同名空目录', () => {
  const { registry, fileOps } = createRegistry(['sand', 'cloudy']);
  registry.state.vaults[1].rootKind = 'cloud';
  registry.ensureVaultDirs();
  const mkdirs = fileOps.filter((op) => op[0] === 'mkdir').map((op) => op[1]);
  assert.ok(mkdirs.some((p) => p === '/sandbox/vaults/sand'), '沙箱库仍正常补建');
  assert.ok(!mkdirs.some((p) => p.includes('cloudy')), '云库不得在沙箱根被补建');
});

test('currentIsGitVault：当前库是 git 才为 true，无当前库 / 本地库均 false', () => {
  const { registry } = createRegistry();
  registry.state.vaults.push({ id: 'local-1', vaultKey: 'k1', type: 'local', createdAt: 1 });
  registry.state.vaults.push({ id: 'git-1', vaultKey: 'k2', type: 'git', createdAt: 2 });

  registry.state.currentVaultId = 'local-1';
  assert.equal(registry.currentIsGitVault(), false);

  registry.state.currentVaultId = 'git-1';
  assert.equal(registry.currentIsGitVault(), true);

  registry.state.currentVaultId = 'missing';
  assert.equal(registry.currentIsGitVault(), false);
});
