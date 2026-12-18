// 代码重构分析 2.2（2026-12-04）：偏好店名注册表防漂移回归。
//
// ApplicationBackupService 的备份清单改为消费 model/PreferenceStoreRegistry.ets 的
// PREFERENCE_STORE_NAMES（由各 Store 类的 PREF_NAME 编译期引用拼出）。本测试做三件事：
// 1. 扫描 entry/src/main/ets 全部 .ets 的 `PREF_NAME: string = '...'` 声明 ——
//    任何新 Store 忘记进注册表都会漏备份，这里直接让测试变红（防「新增 Store 忘记登记」）。
// 2. 注册表数组里的每个 `<类>.PREF_NAME` 引用必须能解析到真实声明（防「引用悬空」）。
// 3. 备份服务必须从注册表消费清单（防「清单回退成手写字符串」）。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { readSourceFile } from './lib/source.mjs';

const ETS_ROOT = fileURLToPath(new URL('../../entry/src/main/ets', import.meta.url));

function walkEtsFiles(dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkEtsFiles(full));
    } else if (entry.name.endsWith('.ets')) {
      out.push(full);
    }
  }
  return out;
}

/** 收集「类 → PREF_NAME 字面值」；PREF_NAME 归属声明之前最近的 class。 */
function classPrefNames(source) {
  const classes = [];
  for (const m of source.matchAll(/(?:export\s+)?class\s+(\w+)/g)) {
    classes.push({ name: m[1], index: m.index });
  }
  const result = [];
  for (const m of source.matchAll(/\bPREF_NAME\s*:\s*string\s*=\s*'([^']+)'/g)) {
    let owner = null;
    for (const c of classes) {
      if (c.index < m.index) {
        owner = c.name;
      } else {
        break;
      }
    }
    result.push({ cls: owner, name: m[1] });
  }
  return result;
}

const scanned = [];
for (const file of walkEtsFiles(ETS_ROOT)) {
  for (const found of classPrefNames(readFileSync(file, 'utf-8'))) {
    scanned.push(found);
  }
}
assert.ok(scanned.length >= 14, '扫描到的 PREF_NAME 声明数量异常');

const classToName = new Map(scanned.map((s) => [s.cls, s.name]));
for (const [cls, name] of classToName) {
  assert.ok(cls !== null, `PREF_NAME '${name}' 必须声明在 class 内`);
}

const registrySource = readSourceFile(new URL(
  '../../entry/src/main/ets/model/PreferenceStoreRegistry.ets', import.meta.url));
const arrayBody = /export const PREFERENCE_STORE_NAMES: string\[\] = \[([\s\S]*?)\];/.exec(registrySource);
assert.ok(arrayBody !== null, '注册表缺少 PREFERENCE_STORE_NAMES 数组');
const arrayClasses = [...arrayBody[1].matchAll(/(\w+)\.PREF_NAME/g)].map((m) => m[1]);
assert.ok(arrayClasses.length >= 14, '注册表数组条目数量异常');
const registryNames = arrayClasses.map((cls) => {
  assert.ok(classToName.has(cls), `注册表引用的 ${cls} 没有 PREF_NAME 声明`);
  return classToName.get(cls);
});

test('注册表店名无重复且与全部 PREF_NAME 声明一致（新增 Store 必须登记）', () => {
  assert.deepEqual([...new Set(registryNames)], registryNames, '注册表店名重复');
  const registered = new Set(registryNames);
  for (const { cls, name } of scanned) {
    assert.ok(registered.has(name), `${cls} 的店名 '${name}' 未登记进 PREFERENCE_STORE_NAMES`);
  }
});

test('注册表店名清单与既定备份范围一致（15 家，增删须有意为之）', () => {
  assert.deepEqual([...registryNames].sort(), [
    'agent_settings',
    'app_update_check',
    'appearance_preferences',
    'cloud_feature_preferences',
    'editor_preferences',
    'file_tree_state',
    'pane_layout',
    'recent_error_diagnostics',
    'recent_open_state',
    'screensaver_preferences',
    'share_image_preferences',
    'vault_registry',
    'vault_stats_preferences',
    'workspace_session',
    'xiaoyi_entry_preferences'
  ]);
});

test('应用备份清单必须消费注册表单一真源，不得回退手写字符串', () => {
  const backupSource = readSourceFile(new URL(
    '../../entry/src/main/ets/model/ApplicationBackupService.ets', import.meta.url));
  assert.match(backupSource, /from '\.\/PreferenceStoreRegistry'/);
  assert.match(backupSource, /PREFERENCE_STORE_NAMES\.slice\(\)/);
  // git_sync 可能含明文令牌，只能以 LEGACY_GIT_PREFERENCES 常量出现，绝不进备份清单
  assert.doesNotMatch(backupSource, /APPLICATION_PREFERENCE_STORES: string\[\] = \[/);
});
