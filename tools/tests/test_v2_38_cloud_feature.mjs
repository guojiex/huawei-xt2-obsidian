// v2.38 需求 38.1 —— 云空间特性开关（CloudFeature.ets）纯逻辑回归。
//
// 守护的交付策略（docs/releases/v2.38/需求文档.md §1.1）：
// 能力全量实现但默认隐身；关闭态下入口 / 路由 / 段选 / 云工厂分支全部不可达，
// 历史注册表若带 rootKind='cloud' 条目必须显式 block，禁止静默读错目录。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule() {
  const source = readSourceFile(new URL('../../entry/src/main/ets/model/CloudFeature.ets', import.meta.url));
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

const cf = loadModule();

test('特性默认关闭：所有入口判定默认值都是 false', () => {
  assert.equal(cf.cloudSyncFeatureEnabled(), false);
  assert.equal(cf.cloudEntryVisible(), false);
  assert.equal(cf.cloudRouteReachable(), false);
  assert.equal(cf.cloudStorageOptionEnabled(), false);
});

test('override 可显式打开，且只影响当次调用（默认常量不被改写）', () => {
  assert.equal(cf.cloudSyncFeatureEnabled(true), true);
  assert.equal(cf.cloudEntryVisible(true), true);
  assert.equal(cf.cloudRouteReachable(true), true);
  assert.equal(cf.cloudStorageOptionEnabled(true), true);
  // 再取默认值仍是 false：override 不是全局状态翻转
  assert.equal(cf.cloudSyncFeatureEnabled(), false);
  assert.equal(cf.cloudSyncFeatureEnabled(false), false);
});

test('isCloudRootKind 只认 cloud 字符串，缺省/其他值均为 false', () => {
  assert.equal(cf.isCloudRootKind('cloud'), true);
  assert.equal(cf.isCloudRootKind('sandbox'), false);
  assert.equal(cf.isCloudRootKind('external'), false);
  assert.equal(cf.isCloudRootKind(undefined), false);
  assert.equal(cf.isCloudRootKind(''), false);
});

test('cloudFactoryDecision：非云库条目恒为 other，与开关无关', () => {
  assert.equal(cf.cloudFactoryDecision(undefined), 'other');
  assert.equal(cf.cloudFactoryDecision('sandbox'), 'other');
  assert.equal(cf.cloudFactoryDecision('external'), 'other');
  assert.equal(cf.cloudFactoryDecision('sandbox', true), 'other');
});

test('cloudFactoryDecision：云库条目在开关打开时走 cloud 分支', () => {
  assert.equal(cf.cloudFactoryDecision('cloud', true), 'cloud');
});

test('cloudFactoryDecision：关闭态遇到历史 cloud 条目必须 block，绝不静默读沙箱路径', () => {
  assert.equal(cf.cloudFactoryDecision('cloud'), 'block');
  assert.equal(cf.cloudFactoryDecision('cloud', false), 'block');
});

test('云库路径常量符合 vaults/<id> 物理布局约定', () => {
  assert.equal(cf.CLOUD_ROOT_KIND, 'cloud');
  assert.equal(cf.CLOUD_VAULTS_GROUP, 'vaults');
  assert.equal(cf.CLOUD_MANIFEST_NAME, '.cloud-manifest.json');
});

test('源码断言：开关模块零 @kit / 零 UI import，保持 node vm 可测', () => {
  const source = readSourceFile(new URL('../../entry/src/main/ets/model/CloudFeature.ets', import.meta.url));
  assert.ok(!/from\s+'@kit\./.test(source), 'CloudFeature 不得 import @kit.*');
  assert.ok(!/from\s+'@ohos\./.test(source), 'CloudFeature 不得 import @ohos.*');
  assert.ok(!/import\s+\{[^}]*\}\s+from\s+'\.\.\/(components|pages|common\/Tokens)'/.test(source),
    'CloudFeature 不得依赖 UI 层');
});
