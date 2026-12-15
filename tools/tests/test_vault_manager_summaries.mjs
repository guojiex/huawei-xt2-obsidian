import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/VaultManagerSummaries.ets', import.meta.url));

function loadModule(overrides = {}) {
  const registry = {
    list: () => overrides.entries ?? [
      { id: 'v1', rootKind: 'sandbox' },
      { id: 'v2', rootKind: 'cloud' },
      { id: 'v3', rootKind: 'cloud' }
    ]
  };
  const globals = {
    module: { exports: {} },
    CLOUD_ROOT_KIND: 'cloud',
    ShareArchiveService: {
      countScope: (_reg, vaultId) => {
        if (overrides.failVault === vaultId) {
          throw new Error('scope unavailable');
        }
        return { noteCount: overrides.counts?.[vaultId] ?? 0 };
      }
    }
  };
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  vm.runInContext(code, vm.createContext(globals));
  return { exports: globals.module.exports, registry };
}

test('buildVaultManagerShareSummaries：逐库计数，单库失败给 -1 不中断', () => {
  const { exports, registry } = loadModule({
    counts: { v1: 3, v2: 7 },
    failVault: 'v3'
  });
  const summaries = exports.buildVaultManagerShareSummaries(registry);
  assert.deepEqual(JSON.parse(JSON.stringify(summaries)), [
    { vaultId: 'v1', noteCount: 3 },
    { vaultId: 'v2', noteCount: 7 },
    { vaultId: 'v3', noteCount: -1 }
  ]);
});

test('buildCloudVaultRows：只收 cloud 库，篇数取摘要快照、缺省 0', () => {
  const { exports, registry } = loadModule();
  const rows = exports.buildCloudVaultRows(registry, [
    { vaultId: 'v2', noteCount: 12 },
    { vaultId: 'gone', noteCount: 99 }
  ]);
  assert.deepEqual(JSON.parse(JSON.stringify(rows)), [
    { id: 'v2', noteCount: 12 },
    { id: 'v3', noteCount: 0 }
  ]);
});

test('源级：两接口权威定义在 model，Index 只回填 @State', () => {
  assert.match(source, /export interface VaultManagerShareSummary/);
  assert.match(source, /export interface CloudVaultRow/);
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.match(indexSource, /this\.vaultManagerShareSummaries = buildVaultManagerShareSummaries\(VaultRegistry\.get\(\)\)/);
  assert.match(indexSource, /buildCloudVaultRows\(VaultRegistry\.get\(\), this\.vaultManagerShareSummaries\)/);
  // 组件侧 re-export 保持旧 import 路径。
  const manager = readSourceFile(
    new URL('../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));
  const cloudPage = readSourceFile(
    new URL('../../entry/src/main/ets/components/CloudSyncPage.ets', import.meta.url));
  assert.match(manager, /import \{ VaultManagerShareSummary \} from '\.\.\/model\/VaultManagerSummaries'/);
  assert.match(manager, /export \{ VaultManagerShareSummary \};/);
  assert.match(cloudPage, /import \{ CloudVaultRow \} from '\.\.\/model\/VaultManagerSummaries'/);
  assert.match(cloudPage, /export \{ CloudVaultRow \};/);
});
