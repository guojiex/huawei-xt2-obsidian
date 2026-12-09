// v2.38 需求 38.2 —— 云空间库访问层（CloudVaultAccess + 云路径解析）纯逻辑回归。
//
// 守护的设计底线：
//   1. CloudVaultAccess 只换 kind 与根，IO 全部继承 SandboxVaultAccess —— 不重写任何
//      文件动作，AtomicFile 原子语义 / 符号链接防护 / 隐藏项过滤原样保留；
//   2. 云库绝对路径只从 context.cloudFileDir 这一个 Context 属性拼出（硬约束 14），
//      物理布局 cloudFileDir/vaults/<id>，与沙箱 filesDir/vaults/<id> 同构；
//   3. manifest 文件名以点开头，走专用方法，不被 requireSafeSegment 拦截；
//   4. 特性开关关闭时，历史 cloud 条目的工厂决策是 block（不静默退回沙箱路径）。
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
 * 剥掉 import 后在同一 vm realm 里串接多个 .ets 源文件，返回共享的 module.exports。
 * 与 test_vault_access.mjs 同套路；CloudVaultAccess 依赖 VaultAccess 的基类，
 * VaultPathResolver 依赖 CloudFeature 常量，必须放进同一个 realm 才能共享类身份。
 */
function loadBundle(sources) {
  // 每个源文件给独立的 module 对象：esbuild cjs 产物会整体重赋 module.exports，
  // 共用一个会被后加载文件冲掉前面的导出（CloudVaultAccess 与 CloudFeature 同 realm 时踩过）。
  // 类身份仍共享同一个 realm（vm context），instanceof 不受影响；最后把各文件导出合并。
  const context = vm.createContext({ setTimeout, clearTimeout });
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
const commonUrl = (name) => new URL(`../../entry/src/main/ets/common/${name}`, import.meta.url);

const bundle = loadBundle([
  readSourceFile(commonUrl('ErrorCode.ets')),
  readSourceFile(modelUrl('CloudFeature.ets')),
  readSourceFile(modelUrl('VaultAccess.ets'))
]);

const resolverBundle = loadBundle([
  readSourceFile(modelUrl('CloudFeature.ets')),
  readSourceFile(modelUrl('VaultPathResolver.ets'))
]);

/** 最小内存 fs：只实现 CloudVaultAccess 一次读写会触达的动作。 */
function fakeFs() {
  const files = new Map();
  const calls = [];
  const ensureParents = (abs) => {
    let slash = abs.lastIndexOf('/');
    let parent = abs.slice(0, slash);
    while (parent.length > 0 && !files.has(parent)) {
      files.set(parent, null);
      slash = parent.lastIndexOf('/');
      parent = parent.slice(0, slash);
    }
  };
  return {
    calls,
    listFileSync(abs) {
      calls.push(['list', abs]);
      const prefix = abs.endsWith('/') ? abs : abs + '/';
      const names = new Set();
      for (const key of files.keys()) {
        if (key.startsWith(prefix) && key.length > prefix.length) {
          names.add(key.slice(prefix.length).split('/')[0]);
        }
      }
      return [...names];
    },
    accessSync(abs) {
      calls.push(['access', abs]);
      return files.has(abs);
    },
    mkdirSync(abs, recursive) {
      calls.push(['mkdir', abs, recursive === true]);
      files.set(abs, null);
      if (recursive === true) {
        ensureParents(abs);
      }
    },
    renameSync() {
      throw new Error('本用例不涉及 rename');
    },
    unlinkSync() {
      throw new Error('本用例不涉及 unlink');
    },
    rmdirSync() {
      throw new Error('本用例不涉及 rmdir');
    },
    readTextSync(abs) {
      calls.push(['readText', abs]);
      return String(files.get(abs) ?? '');
    },
    statSync(abs) {
      if (!files.has(abs)) {
        const error = new Error('ENOENT ' + abs);
        error.code = 2;
        throw error;
      }
      const value = files.get(abs);
      return { size: value === null ? 0 : String(value).length, mtime: 1700000000,
        isDirectory: () => value === null, isSymbolicLink: () => false };
    },
    lstatSync(abs) {
      if (!files.has(abs)) {
        const error = new Error('ENOENT ' + abs);
        error.code = 2;
        throw error;
      }
      const value = files.get(abs);
      return { size: value === null ? 0 : String(value).length, mtime: 1700000000,
        isDirectory: () => value === null, isSymbolicLink: () => false };
    },
    openSync() {
      throw new Error('本用例不涉及 openSync');
    },
    writeSync() {
      throw new Error('本用例不涉及 writeSync');
    },
    readSync() {
      throw new Error('本用例不涉及 readSync');
    },
    closeSync() {
      throw new Error('本用例不涉及 closeSync');
    },
    openAtomic(abs) {
      calls.push(['atomic', abs]);
      return {
        startWrite() {
          return {
            end(content, _encoding, callback) {
              files.set(abs, String(content));
              callback();
            }
          };
        },
        finishWrite() {},
        failWrite() {}
      };
    }
  };
}

/** 固定云根的 resolver：把库内相对路径解析到 cloudFileDir/vaults/<id> 之下。 */
function cloudRootResolver(cloudBase) {
  return {
    resolve(relPath) {
      return relPath.length === 0 ? cloudBase : cloudBase + '/' + relPath;
    }
  };
}

const CLOUD_FILE_DIR = '/data/storage/el2/cloud';
const VAULT_ID = 'v-cloud-1';
const CLOUD_VAULT_BASE = `${CLOUD_FILE_DIR}/vaults/${VAULT_ID}`;

test('CloudVaultAccess 的 kind 是 cloud，且是 SandboxVaultAccess 的子类', () => {
  const access = new bundle.CloudVaultAccess(cloudRootResolver(CLOUD_VAULT_BASE), fakeFs());
  assert.equal(access.kind, 'cloud');
  assert.ok(access instanceof bundle.SandboxVaultAccess,
    'CloudVaultAccess 必须继承沙箱实现以复用全部 IO 与防护');
  assert.ok(bundle.CloudVaultAccess !== bundle.SandboxVaultAccess, '仍是独立类，不替换沙箱实现');
});

test('VaultAccessKind 联合包含 cloud，且三态字符串稳定', () => {
  // 联合类型在运行时擦除，这里改由工厂决策与 kind 行为间接守护；
  // 直接断言 CloudVaultAccess 实例与沙箱实例 kind 不同，证明第三态真实存在。
  const cloud = new bundle.CloudVaultAccess(cloudRootResolver(CLOUD_VAULT_BASE), fakeFs());
  const sandbox = new bundle.SandboxVaultAccess(
    cloudRootResolver('/data/storage/el2/base/haps/entry/files/vaults/v1'), fakeFs());
  assert.equal(cloud.kind, 'cloud');
  assert.equal(sandbox.kind, 'sandbox');
  assert.notEqual(cloud.kind, sandbox.kind);
});

test('云库读写走 cloudFileDir 前缀，绝不落到 filesDir 沙箱根', async () => {
  const fs = fakeFs();
  const access = new bundle.CloudVaultAccess(cloudRootResolver(CLOUD_VAULT_BASE), fs);
  await access.writeAtomic('notes/hello.md', '# 你好');
  const atomicCall = fs.calls.find((c) => c[0] === 'atomic');
  assert.ok(atomicCall !== undefined, '写动作必须经 AtomicFile（硬约束 15 不降级）');
  const target = atomicCall[1];
  assert.ok(target.startsWith(CLOUD_VAULT_BASE + '/'),
    `云库写入目标应在 cloudFileDir/vaults/<id> 下，实际：${target}`);
  assert.ok(!target.includes('/files/vaults/'), '云库写入不得落到 filesDir 沙箱库根');
  assert.equal(target, `${CLOUD_VAULT_BASE}/notes/hello.md`);
  // 读回应命中同一云路径，证明根解析在读写两侧一致
  assert.equal(access.readText('notes/hello.md'), '# 你好');
  const readCall = fs.calls.find((c) => c[0] === 'readText');
  assert.equal(readCall[1], `${CLOUD_VAULT_BASE}/notes/hello.md`);
});

test('云库继承隐藏项过滤：点开头文件/目录不进 listDir', () => {
  const fs = fakeFs();
  fs.mkdirSync(CLOUD_VAULT_BASE, true);
  fs.mkdirSync(`${CLOUD_VAULT_BASE}/sub`, true);
  fs.openAtomic && fs.mkdirSync(`${CLOUD_VAULT_BASE}/.git`, true);
  const access = new bundle.CloudVaultAccess(cloudRootResolver(CLOUD_VAULT_BASE), fs);
  // 用原子写造两个可见笔记 + 一个点开头文件
  const put = (rel, content) => {
    const atomic = fs.openAtomic(`${CLOUD_VAULT_BASE}/${rel}`);
    atomic.startWrite().end(content, 'utf8', () => {});
    atomic.finishWrite();
  };
  put('a.md', 'a');
  put('.secret.md', 's');
  const names = access.listDir('').map((c) => c.name);
  assert.deepEqual(plain(names), ['sub', 'a.md']);
});

test('VaultPathResolver 云路径：cloudVaultsRoot / cloudVaultDir 只从 cloudFileDir 拼', () => {
  const fakeContext = { filesDir: '/data/storage/el2/base/haps/entry/files', cloudFileDir: CLOUD_FILE_DIR };
  const resolver = new resolverBundle.VaultPathResolver(fakeContext);
  assert.equal(resolver.cloudVaultsRoot(), `${CLOUD_FILE_DIR}/vaults`);
  assert.equal(resolver.cloudVaultDir(VAULT_ID), `${CLOUD_FILE_DIR}/vaults/${VAULT_ID}`);
  // 沙箱根仍只从 filesDir 拼，两棵根互不串台
  assert.equal(resolver.vaultsRoot(), '/data/storage/el2/base/haps/entry/files/vaults');
  assert.ok(!resolver.cloudVaultsRoot().includes('/files/'));
});

test('VaultPathResolver.cloudVaultDir 复用段消毒：拒绝路径穿越与非法段', () => {
  const fakeContext = { filesDir: '/files', cloudFileDir: CLOUD_FILE_DIR };
  const resolver = new resolverBundle.VaultPathResolver(fakeContext);
  assert.throws(() => resolver.cloudVaultDir('../escape'), /路径段/);
  assert.throws(() => resolver.cloudVaultDir('a/b'), /路径段/);
  assert.throws(() => resolver.cloudVaultDir('.hidden'), /路径段/);
});

test('cloudManifestFile 走专用方法：点开头文件名不被段消毒拦截，定位在云 vaults 根', () => {
  const fakeContext = { filesDir: '/files', cloudFileDir: CLOUD_FILE_DIR };
  const resolver = new resolverBundle.VaultPathResolver(fakeContext);
  const manifest = resolver.cloudManifestFile();
  assert.equal(manifest, `${CLOUD_FILE_DIR}/vaults/.cloud-manifest.json`);
  assert.ok(manifest.endsWith('/.cloud-manifest.json'));
});

test('joinCheckedForCloud 拒绝绝对路径与 .. 穿越，正常相对路径拼在云库 base 下', () => {
  const fakeContext = { filesDir: '/files', cloudFileDir: CLOUD_FILE_DIR };
  const resolver = new resolverBundle.VaultPathResolver(fakeContext);
  const base = resolver.cloudVaultDir(VAULT_ID);
  assert.equal(resolver.joinCheckedForCloud(base, 'notes/x.md'), `${base}/notes/x.md`);
  assert.throws(() => resolver.joinCheckedForCloud(base, '../x.md'), /不允许/);
  assert.throws(() => resolver.joinCheckedForCloud(base, '/etc/passwd'), /不允许/);
});

test('工厂决策与 CloudVaultAccess 联动：开关打开走 cloud，关闭遇历史 cloud 条目 block', () => {
  // 复刻 VaultRegistry.accessFor 的决策片段（不引入 preferences/hilog 重依赖）：
  // cloudFactoryDecision 是唯一分流依据，block 时不得 new 任何访问器。
  assert.equal(bundle.cloudFactoryDecision('cloud', false), 'block');
  assert.equal(bundle.cloudFactoryDecision('cloud', true), 'cloud');
  assert.equal(bundle.cloudFactoryDecision(undefined, true), 'other');
  assert.equal(bundle.cloudFactoryDecision('external', false), 'other');
  // 关闭态 block 必须能被上层识别为「不支持」而非静默落到沙箱（other 才会走沙箱工厂）
  assert.notEqual(bundle.cloudFactoryDecision('cloud', false), 'other');
});
