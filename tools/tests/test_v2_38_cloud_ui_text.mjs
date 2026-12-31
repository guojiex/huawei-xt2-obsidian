// v2.38 需求 38.4 —— 云空间同步 UI 文案 / 视觉映射（CloudUiText.ets）纯逻辑回归。
//
// CloudUiText 依赖 CloudSyncState / CloudFeature（常量）/ Vault（接口，编译期擦除）。
// 按依赖顺序拼接三个 .ets、剥掉 import 后进同一个 vm realm，类型 import 随剥离消失。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadModule() {
  const base = new URL('../../entry/src/main/ets/model/', import.meta.url);
  const parts = [
    'CloudSyncState.ets', // 类型 + 快照工厂
    'CloudFeature.ets',   // CLOUD_ROOT_KIND 常量
    'CloudUiText.ets'     // 被测映射
  ];
  const source = parts
    .map((name) => readSourceFile(new URL(name, base)))
    .join('\n')
    .replace(/^import .*;\n/gm, '');
  const code = transformSync(source, { loader: 'ts', format: 'cjs' }).code;
  const context = vm.createContext({ module: { exports: {} }, Math, JSON, Date });
  vm.runInContext(code, context);
  return context.module.exports;
}

const ui = loadModule();

function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

function snapshot(overrides) {
  return Object.assign({
    status: 'connected', lastSuccessAt: 0, lastErrorCode: 0, successCount: 0
  }, overrides);
}

function vault(overrides) {
  return Object.assign({
    id: 'work', vaultKey: 'k-work', type: 'local', createdAt: 1, rootKind: 'cloud'
  }, overrides);
}

test('pill 文案四态：未开启/已连接/同步中/失败（三个失败态同文案）', () => {
  assert.equal(ui.cloudPillText('disabled'), '未开启');
  assert.equal(ui.cloudPillText('connected'), '已连接');
  assert.equal(ui.cloudPillText('syncing'), '同步中');
  assert.equal(ui.cloudPillText('failedNetwork'), '同步失败');
  assert.equal(ui.cloudPillText('failedCloud'), '同步失败');
  assert.equal(ui.cloudPillText('failedLowBattery'), '同步失败');
});

test('pill 视觉键：灰/蓝/红语义，组件据此映射 token 颜色', () => {
  assert.equal(ui.cloudPillTone('disabled'), 'neutral');
  assert.equal(ui.cloudPillTone('connected'), 'brand');
  assert.equal(ui.cloudPillTone('syncing'), 'brand');
  assert.equal(ui.cloudPillTone('failedNetwork'), 'danger');
  assert.equal(ui.cloudPillTone('failedCloud'), 'danger');
  assert.equal(ui.cloudPillTone('failedLowBattery'), 'danger');
});

test('状态卡图标语义随状态变化，禁用占位仅同步中出现', () => {
  assert.equal(ui.cloudCardIcon('disabled'), 'idle');
  assert.equal(ui.cloudCardIcon('connected'), 'connected');
  assert.equal(ui.cloudCardIcon('syncing'), 'syncing');
  assert.equal(ui.cloudCardIcon('failedCloud'), 'failed');
  const card = ui.buildCloudStateCard(snapshot({ status: 'syncing' }), 2);
  assert.equal(card.primaryDisabled, true);
  assert.equal(card.primaryLabel, '同步中…');
  assert.equal(ui.buildCloudStateCard(snapshot({ status: 'connected' }), 2).primaryDisabled, false);
});

test('标题与主按钮覆盖全部六态（含低电量独立文案）', () => {
  assert.equal(ui.cloudStateTitle('disabled'), '未开启华为云空间同步');
  assert.equal(ui.cloudStateTitle('connected'), '已连接华为云空间');
  assert.equal(ui.cloudStateTitle('syncing'), '正在同步…');
  assert.equal(ui.cloudStateTitle('failedNetwork'), '上次同步失败：网络不可用');
  assert.equal(ui.cloudStateTitle('failedLowBattery'), '上次同步失败：电量不足');
  assert.equal(ui.cloudStateTitle('failedCloud'), '上次同步失败：云端暂未就绪');
  assert.equal(ui.cloudPrimaryLabel('disabled'), '我已开启，重新检测');
  assert.equal(ui.cloudPrimaryLabel('connected'), '立即同步');
  assert.equal(ui.cloudPrimaryLabel('failedNetwork'), '重试');
});

test('未开启态：显示三步引导，文案与设计 §3 一致', () => {
  const card = ui.buildCloudStateCard(snapshot({ status: 'disabled' }), 0);
  assert.equal(card.showGuide, true);
  assert.equal(ui.CLOUD_GUIDE_STEPS.length, 3);
  assert.ok(ui.CLOUD_GUIDE_STEPS[0].includes('登录华为账号'));
  assert.ok(ui.CLOUD_GUIDE_STEPS[1].includes('云空间'));
  assert.ok(ui.CLOUD_GUIDE_STEPS[2].includes('新建云空间库'));
  // 其余态不显示引导
  assert.equal(ui.buildCloudStateCard(snapshot({ status: 'connected' }), 1).showGuide, false);
});

test('已连接摘要：HH:MM + 库数量；无成功记录时省略时间只留数量', () => {
  // 2023-11-14 22:45 本地（用固定偏移构造，避免依赖运行机器时区）
  const at = new Date(2023, 10, 14, 22, 45, 0).getTime();
  assert.equal(ui.formatCloudSyncTime(at), '22:45');
  assert.equal(ui.formatCloudSyncTime(0), '');
  const summary = ui.cloudConnectedSummary(snapshot({ lastSuccessAt: at }), 2);
  assert.equal(summary, '上次同步 22:45 · 2 个云空间库');
  const noTime = ui.cloudConnectedSummary(snapshot({ lastSuccessAt: 0 }), 0);
  assert.equal(noTime, '0 个云空间库');
});

test('buildCloudStateCard 是组件唯一消费结构：六态字段齐全且类型正确', () => {
  const statuses = ['disabled', 'connected', 'syncing', 'failedNetwork', 'failedCloud', 'failedLowBattery'];
  for (const status of statuses) {
    const card = ui.buildCloudStateCard(snapshot({ status }), 3);
    const keys = Object.keys(plain(card)).sort();
    assert.deepEqual(keys,
      ['body', 'icon', 'pillText', 'pillTone', 'primaryDisabled', 'primaryLabel', 'showGuide', 'title']);
    assert.equal(typeof card.title, 'string');
    assert.equal(typeof card.body, 'string');
  }
});

test('库标签 / 副文案：v2.81 去技术词后卡片副文案不再出现库目录路径', () => {
  assert.equal(ui.cloudVaultTag(vault()), '华为云空间');
  assert.equal(ui.cloudVaultTag(vault({ rootKind: 'external' })), '本地目录');
  assert.equal(ui.cloudVaultTag(vault({ rootKind: undefined, type: 'git' })), 'Git');
  assert.equal(ui.cloudVaultTag(vault({ rootKind: undefined, type: 'local' })), '本地');
  assert.equal(ui.cloudVaultSubtitle(vault()), '华为云空间 · 已同步');
  assert.equal(ui.cloudVaultPathLabel(vault()), 'cloud/work');
  assert.equal(ui.cloudVaultSubtitle(vault({ rootKind: 'external' })),
    '已关联原目录 · 直接读写，不复制文件');
  assert.equal(ui.cloudVaultSubtitle(vault({ rootKind: undefined, type: 'git' })), '通过 Git 同步');
  assert.equal(ui.cloudVaultSubtitle(vault({ rootKind: undefined, type: 'local' })), '仅存在本机');
  assert.ok(!ui.cloudVaultSubtitle(vault({ rootKind: undefined, type: 'local' })).includes('vaults/'));
  assert.equal(ui.isCloudVault(vault()), true);
  assert.equal(ui.isCloudVault(vault({ rootKind: 'external' })), false);
});

test('新建库存储位置段选：标题/说明/目录前缀随选择切换（设计 §4）', () => {
  assert.equal(ui.cloudStorageLabel(ui.CLOUD_STORAGE_LOCAL), '本机');
  assert.equal(ui.cloudStorageLabel(ui.CLOUD_STORAGE_CLOUD), '华为云空间');
  assert.equal(ui.cloudCreateDialogTitle(ui.CLOUD_STORAGE_LOCAL), '新建本地笔记库');
  assert.equal(ui.cloudCreateDialogTitle(ui.CLOUD_STORAGE_CLOUD), '新建云空间笔记库');
  assert.equal(ui.cloudCreateDialogDescription(ui.CLOUD_STORAGE_LOCAL),
    '在本机新建一个独立笔记库，不会同步到其他设备，与现有库互不影响。');
  assert.ok(ui.cloudCreateDialogDescription(ui.CLOUD_STORAGE_CLOUD).includes('华为云空间'));
  assert.equal(ui.cloudCreateDirPrefix(ui.CLOUD_STORAGE_LOCAL), 'vaults/');
  assert.equal(ui.cloudCreateDirPrefix(ui.CLOUD_STORAGE_CLOUD), 'cloud/');
  assert.ok(ui.CLOUD_OPTION_DISABLED_HINT.includes('系统设置'));
});

test('使用注意卡四条恒定，且明确云库不参与 Git', () => {
  assert.equal(ui.CLOUD_NOTICE_LINES.length, 4);
  assert.ok(ui.CLOUD_NOTICE_LINES.some((line) => line.includes('不参与 Git 同步')));
  assert.ok(ui.CLOUD_NOTICE_LINES.some((line) => line.includes('联网取回')));
});

test('同步范围卡（用户 m07708）：讲清上云内容与只留本机的内容，边界与 §5 数据隔离一致', () => {
  assert.equal(ui.CLOUD_SCOPE_TITLE, '同步范围');
  assert.equal(ui.CLOUD_SCOPE_SYNC_LINES.length, 3);
  assert.equal(ui.CLOUD_SCOPE_LOCAL_LINES.length, 3);
  // 上云：只覆盖云库子树（正文 / 附件 / 目录变更）
  assert.ok(ui.CLOUD_SCOPE_SYNC_LINES.some((line) => line.includes('Markdown 笔记正文')));
  assert.ok(ui.CLOUD_SCOPE_SYNC_LINES.some((line) => line.includes('图片、附件')));
  assert.ok(ui.CLOUD_SCOPE_SYNC_LINES.some((line) => line.includes('新建、修改、删除、重命名')));
  // 不上云：其余库 + App 私有数据（注册表 / 令牌 / 历史 / 索引 / 回收站）
  assert.ok(ui.CLOUD_SCOPE_LOCAL_LINES.some((line) => line.includes('本机库、外部目录库、Git 库')));
  assert.ok(ui.CLOUD_SCOPE_LOCAL_LINES.some((line) => line.includes('库注册表、Git 账号令牌')));
  assert.ok(ui.CLOUD_SCOPE_LOCAL_LINES.some((line) => line.includes('笔记历史、搜索索引、回收站')));
  // 脚注：已有本机库不自动迁移
  assert.ok(ui.CLOUD_SCOPE_FOOTNOTE.includes('不会被自动迁移或上传'));
  // 未开启态正文与新建云库说明都指向同步范围，不再只说「自动保持一致」
  const disabledCard = ui.buildCloudStateCard(snapshot({ status: 'disabled' }), 0);
  assert.ok(disabledCard.body.includes('笔记正文、图片附件'));
  assert.ok(ui.cloudCreateDialogDescription(ui.CLOUD_STORAGE_CLOUD).includes('不上云'));
});

test('源码断言：零 @kit / 零 UI import，颜色只出语义键不出 hex', () => {
  const source = readSourceFile(
    new URL('../../entry/src/main/ets/model/CloudUiText.ets', import.meta.url));
  assert.ok(!/from\s+'@kit\./.test(source));
  assert.ok(!/from\s+'@ohos\./.test(source));
  assert.ok(!/#[0-9A-Fa-f]{6}/.test(source), '文案层不得散写 hex（硬约束 17）');
});
