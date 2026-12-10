// v2.38 需求 38.4 增补 —— 跳转系统云空间设置的纯逻辑（CloudSystemSettings.ets）回归。
//
// 模块零 @kit / 零 UI / 零 IO，直接单文件剥 import 进 vm；全部断言走 plain() 归一，
// 规避 vm realm 原型不同导致的 deepEqual 假阴性。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule() {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/CloudSystemSettings.ets', import.meta.url))
    .replace(/^import .*;\n/gm, '');
  const code = transformSync(source, { loader: 'ts', format: 'cjs' }).code;
  const context = vm.createContext({ module: { exports: {} }, Math, JSON });
  vm.runInContext(code, context);
  return context.module.exports;
}

const mod = loadModule();

function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

test('跳转降级链固定为 deeplink → 云空间 App → 系统设置三档，顺序不可调换', () => {
  const targets = plain(mod.buildCloudSystemSettingsTargets('com.jxg.huaweiobsidian'));
  assert.deepEqual(targets.map((t) => t.kind), ['deeplink', 'cloudApp', 'settings']);
  assert.equal(targets.length, 3);
});

test('deeplink 目标携带 hicloud 云空间 URI，且不携带 startAbility 字段', () => {
  const [deeplink] = mod.buildCloudSystemSettingsTargets('com.jxg.huaweiobsidian');
  assert.equal(deeplink.kind, 'deeplink');
  assert.equal(deeplink.uri, 'hicloud://cloudDrive/getInfo?path=MainActivity');
  assert.equal(deeplink.bundleName, '');
  assert.equal(deeplink.abilityName, '');
});

test('云空间 App 目标为预置包名 MainAbility（待 38.6 真机核实，常量集中防散写）', () => {
  const [, cloudApp] = mod.buildCloudSystemSettingsTargets('com.jxg.huaweiobsidian');
  assert.equal(cloudApp.kind, 'cloudApp');
  assert.equal(cloudApp.bundleName, 'com.huawei.hmos.clouddrive');
  assert.equal(cloudApp.abilityName, 'MainAbility');
  assert.equal(cloudApp.uri, '');
});

test('系统设置目标携带设置包名、入口 Ability 与应用详情页 URI', () => {
  const [, , settings] = mod.buildCloudSystemSettingsTargets('com.jxg.huaweiobsidian');
  assert.equal(settings.kind, 'settings');
  assert.equal(settings.bundleName, 'com.huawei.hmos.settings');
  assert.equal(settings.abilityName, 'com.huawei.hmos.settings.MainAbility');
  assert.equal(settings.settingsUri, 'application_info_entry');
});

test('settings 目标的 pushParams 只放本应用包名（双包名运行时传入，不硬编码）', () => {
  const prod = plain(mod.buildSettingsPushParams('com.jxg.huaweiobsidian'));
  assert.deepEqual(prod, { pushParams: 'com.jxg.huaweiobsidian' });
  const dev = plain(mod.buildSettingsPushParams('com.jxg.huaweiobsidian.dev'));
  assert.deepEqual(dev, { pushParams: 'com.jxg.huaweiobsidian.dev' });
});

test('纯函数无副作用：重复构造降级链结果一致且不共享可变状态', () => {
  const first = plain(mod.buildCloudSystemSettingsTargets('a'));
  const second = plain(mod.buildCloudSystemSettingsTargets('a'));
  assert.deepEqual(first, second);
});

test('兜底手动路径与按钮文案非空，且口径指向「系统设置 → 华为账号 → 云空间」', () => {
  assert.match(mod.CLOUD_SETTINGS_FALLBACK_HINT, /系统设置/);
  assert.match(mod.CLOUD_SETTINGS_FALLBACK_HINT, /云空间/);
  assert.match(mod.CLOUD_SETTINGS_FALLBACK_HINT, /曜石笔记/);
  assert.equal(mod.CLOUD_OPEN_SYSTEM_SETTINGS_LABEL, '去系统云空间开启');
});

test('源码断言：模块零 @kit / 零 UI import，保持 node vm 可测', () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/CloudSystemSettings.ets', import.meta.url));
  assert.ok(!/from\s+'@kit\./.test(source), 'CloudSystemSettings 不得 import @kit.*');
  assert.ok(!/from\s+'@ohos\./.test(source), 'CloudSystemSettings 不得 import @ohos.*');
  assert.ok(!/from\s+'\.\.\/(components|pages|common\/Tokens)'/.test(source),
    'CloudSystemSettings 不得依赖 UI 层');
  // 隐私红线（硬约束 16）：禁止笔记内容类字段
  assert.ok(!/(noteContent|fileContent|wordCount)/.test(source),
    '系统设置引导模块不得携带笔记内容类字段');
});

test('源码断言：装配层 Index 按降级链实现跳转，且包名运行时获取不硬编码应用包名', () => {
  const index = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.ok(index.includes('openSystemCloudSettings'), 'Index 必须实现 openSystemCloudSettings');
  assert.ok(index.includes('getBundleInfoForSelfSync'), '包名必须运行时从 bundleManager 获取');
  assert.ok(!/['"]com\.jxg\.huaweiobsidian(\.dev)?['"]/.test(index),
    'Index 不得硬编码应用包名（双包共存，运行时获取）');
  assert.ok(index.includes('appLinkingOnly: false'),
    'hicloud 自定义 scheme 必须显式 appLinkingOnly:false');
  assert.ok(!/wantConstant/.test(index), '禁止引用废弃的 @ohos.ability.wantConstant');
  // 两个触发点都必须接上：设置页开关打开、云同步页未开启态按钮
  assert.ok(/if \(enabled\) \{[\s\S]*?openSystemCloudSettings/.test(index),
    '设置页开关翻 ON 必须触发系统设置引导');
  assert.ok(index.includes('onOpenSystemCloudSettings'), '云同步页回调必须接线');
});

test('源码断言：CloudSyncPage 未开启态渲染引导按钮且回调由装配层注入', () => {
  const page = readSourceFile(
    new URL('../../entry/src/main/ets/components/CloudSyncPage.ets', import.meta.url));
  assert.ok(page.includes('cloud-open-system-settings'), '引导按钮必须有稳定 id');
  assert.ok(page.includes('onOpenSystemCloudSettings'), '组件只发意图，不自行跳系统页');
  assert.ok(!/from\s+'@kit\./.test(page), '纯渲染组件不得直接 import @kit');
});
