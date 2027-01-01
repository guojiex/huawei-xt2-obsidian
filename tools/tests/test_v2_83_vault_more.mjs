import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const actionsSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
const managerSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));
const prototypeSource = readSourceFile(
  new URL('../../docs/prototype/v2/index.html', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

const code = transformSync(actionsSource.replace(/^import .*;\n/gm, ''), {
  loader: 'ts',
  format: 'cjs'
}).code;
const moduleObj = { exports: {} };
vm.runInContext(code, vm.createContext({ module: moduleObj, exports: moduleObj.exports }));
const { VaultManagerActions } = moduleObj.exports;

function vault(overrides = {}) {
  return {
    id: 'v1',
    vaultKey: 'vault-key-1',
    type: 'local',
    createdAt: 1,
    ...overrides
  };
}

function plain(actions) {
  return JSON.parse(JSON.stringify(actions));
}

test('83.1 五种库卡片：常用项只有设为当前（非当前）+ 更多菜单项按门控与顺序生成', () => {
  assert.equal(VaultManagerActions.showsSetCurrent(false), true);
  assert.equal(VaultManagerActions.showsSetCurrent(true), false);

  // 1) 沙箱本地库：只有删除（危险色）
  assert.deepEqual(plain(VaultManagerActions.menuActions(vault({ rootKind: 'sandbox' }), false, '')),
    [{ kind: 'delete', label: '删除', id: 'vault-manager-delete-v1', tone: 'danger' }]);

  // 2) 沙箱 Git 库：停止同步 → 分隔 → 移除（危险色）
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'git', rootKind: 'sandbox' }), false, '')),
    [
      { kind: 'downgrade', label: '停止同步', id: 'vault-manager-downgrade-v1', tone: 'default' },
      { kind: 'separator', label: '', id: '', tone: '' },
      { kind: 'delete', label: '移除', id: 'vault-manager-delete-v1', tone: 'danger' }
    ]);

  // 3) 已降级本地库（保留 remote）：恢复同步 → 分隔 → 删除（危险色）
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'local', remote: 'https://example.com/r.git', rootKind: 'sandbox' }), false, '')),
    [
      { kind: 'upgrade', label: '恢复同步', id: 'vault-manager-upgrade-v1', tone: 'default' },
      { kind: 'separator', label: '', id: '', tone: '' },
      { kind: 'delete', label: '删除', id: 'vault-manager-delete-v1', tone: 'danger' }
    ]);

  // 4) 外部关联库：只有解除关联，普通色（非危险色）
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'local', rootKind: 'external' }), false, '')),
    [{ kind: 'delete', label: '解除关联', id: 'vault-manager-delete-v1', tone: 'default' }]);
  // 外部目录即使是 git 类型也不出现停止同步
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'git', rootKind: 'external' }), false, '')),
    [{ kind: 'delete', label: '解除关联', id: 'vault-manager-delete-v1', tone: 'default' }]);

  // 5) 云空间库：不迁移时只有删除；可迁移时迁移置首（保留原有迁移 id / 文案 / brand 色）
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'local', rootKind: 'cloud' }), false, '')),
    [{ kind: 'delete', label: '删除', id: 'vault-manager-delete-v1', tone: 'danger' }]);
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'local', rootKind: 'cloud' }), true, '迁回本机')),
    [
      { kind: 'migrate', label: '迁回本机', id: 'vault-manager-migrate-v1', tone: 'brand' },
      { kind: 'separator', label: '', id: '', tone: '' },
      { kind: 'delete', label: '删除', id: 'vault-manager-delete-v1', tone: 'danger' }
    ]);
  // 已降级且可迁移：迁移 → 恢复同步 → 分隔 → 删除
  assert.deepEqual(plain(VaultManagerActions.menuActions(
    vault({ type: 'local', remote: 'https://example.com/r.git', rootKind: 'sandbox' }),
    true, '迁到云空间')),
    [
      { kind: 'migrate', label: '迁到云空间', id: 'vault-manager-migrate-v1', tone: 'brand' },
      { kind: 'upgrade', label: '恢复同步', id: 'vault-manager-upgrade-v1', tone: 'default' },
      { kind: 'separator', label: '', id: '', tone: '' },
      { kind: 'delete', label: '删除', id: 'vault-manager-delete-v1', tone: 'danger' }
    ]);
});

test('83.1 卡片操作行只保留常用项 + 更多，次级操作不在行内平铺', () => {
  const moreIndex = managerSource.indexOf("Text('更多')");
  assert.ok(moreIndex > 0, '卡片操作行必须有「更多」按钮');
  assert.match(managerSource, /\.id\('vault-manager-more-' \+ v\.id\)/);
  assert.match(managerSource, /\.actionBtn\(\$r\('app\.color\.text_primary'\)\)/);
  assert.match(managerSource, /Text\('设为当前'\)/);
  assert.match(managerSource, /Text\('分享'\)/);
  assert.match(managerSource, /Text\('改名'\)/);
  for (const forbidden of ["Text('停止同步')", "Text('恢复同步')", "Text('删除')", "Text('解除关联')",
    "Text('移除')"]) {
    assert.ok(!managerSource.includes(forbidden), '操作行不应直接渲染次级操作：' + forbidden);
  }
  // 旧门控表达式只在纯逻辑中，组件通过 VaultManagerActions.menuActions 取菜单项
  assert.match(managerSource, /VaultManagerActions\.menuActions\(v, this\.canMigrate\(v\), this\.migrationLabel\(v\)\)/);
  assert.doesNotMatch(managerSource, /if \(v\.type === 'git' && v\.rootKind !== 'external'\)/);
});

test('83.2 更多菜单：bindPopup 写法、定宽 / 焦点 / Esc / 同一时刻只开一张卡', () => {
  assert.match(managerSource, /@State openMenuVaultId: string = '';/);
  assert.match(managerSource, /bindPopup\(this\.openMenuVaultId === v\.id,/);
  assert.match(managerSource, /builder: this\.VaultMoreMenu\(v\),/);
  assert.match(managerSource, /placement: Placement\.BottomRight,/);
  assert.match(managerSource, /autoCancel: true,/);
  assert.match(managerSource, /onStateChange: \(event: PopupStateChangeParam\): void => \{/);
  assert.match(managerSource, /accessibilityText\('更多操作：' \+ v\.id\)/);
  assert.match(managerSource, /\.width\(Space\.s16 \* 4\.25\)/);
  assert.match(managerSource, /\.focusable\(true\)/);
  assert.match(managerSource, /\.id\(item\.id\)/);
  assert.match(managerSource, /KeyCode\.KEYCODE_ESCAPE/);
  assert.match(managerSource, /FocusRequest\.safely\(this\.getUIContext\(\), 'vault-manager-more-' \+ v\.id\)/);
  // 菜单项选择顺序：先关菜单并归还焦点，再调用既有回调
  const runStart = managerSource.indexOf('private runMenuAction(');
  const runEnd = managerSource.indexOf('\n  @Builder', runStart);
  const runner = managerSource.slice(runStart, runEnd);
  const closeAt = runner.indexOf("this.openMenuVaultId = ''");
  const focusAt = runner.indexOf("FocusRequest.safely(this.getUIContext(), 'vault-manager-more-' + v.id)");
  const deleteAt = runner.indexOf('this.onDelete(v.id)');
  assert.ok(closeAt >= 0 && focusAt > closeAt && deleteAt > focusAt,
    '必须先关菜单 / 准备焦点返回，再调用原删除回调');
  assert.match(runner, /this\.onDowngrade\(v\.id\)/);
  assert.match(runner, /this\.onUpgrade\(v\.id\)/);
  assert.match(runner, /this\.onMigrate\(v\.id\)/);
  // 危险色只给非外部删除；解除关联普通色
  assert.match(actionsSource, /tone: v\.rootKind === 'external' \? 'default' : 'danger'/);
  assert.match(managerSource, /if \(tone === 'danger'\) \{\s*return \$r\('app\.color\.danger'\);/);
});

test('83.4 原型同步：卡片常用三项 + 更多按钮 + 弹出菜单装载次级操作', () => {
  assert.match(prototypeSource, /data-vault-more=/);
  assert.match(prototypeSource, /class="vault-card-menu hidden"/);
  assert.match(prototypeSource, /\.vault-card-menu\{/);
  assert.match(prototypeSource, /\.vault-card-menu-sep\{/);
  assert.match(prototypeSource, /data-vault-action="downgrade"/);
  assert.match(prototypeSource, /data-vault-action="upgrade"/);
  assert.match(prototypeSource, /data-vault-action="delete"/);
  assert.match(prototypeSource, /data-vault-danger="true"/);
  // 卡片操作行内不再平铺次级操作（降级 / 升级 / 删除只在菜单片段里）
  const actionsAt = prototypeSource.indexOf('class="vault-card-actions"');
  const moreWrapAt = prototypeSource.indexOf('class="vault-card-more-wrap"', actionsAt);
  assert.ok(actionsAt > 0 && moreWrapAt > actionsAt);
  const inlineActions = prototypeSource.slice(actionsAt, moreWrapAt);
  for (const action of ['downgrade', 'upgrade', 'delete']) {
    assert.ok(!inlineActions.includes('data-vault-action="' + action + '"'),
      '原型卡片行内不应再有 ' + action);
  }
});

test('83.6 无新权限 / 不扩大 @Link / 无新增菜单组件或日志', () => {
  const permissions = [...moduleJson.matchAll(/"name":\s*"(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(permissions.sort(), ['ohos.permission.FILE_ACCESS_PERSIST', 'ohos.permission.INTERNET']);
  assert.equal((managerSource.match(/@Link/g) || []).length, 1, 'VaultManagerView 保持唯一的既有 @Link vaults');
  const actionsCode = actionsSource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  assert.doesNotMatch(actionsCode, /@kit|hilog|console\.|preferences/);
  assert.doesNotMatch(managerSource, /hilog\.info\([^\n]*v\.id/);
});
