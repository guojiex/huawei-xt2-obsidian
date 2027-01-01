// v2.81 界面去技术词 —— 81.2 纯文案函数 + 81.1/81.2 源级护栏（对齐原型 v2 与设计说明）。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const LOGIC_REL = 'entry/src/main/ets/model/PaneTitleText.ets';
const logicSource = readSourceFile(new URL('../../' + LOGIC_REL, import.meta.url));

function loadLogic() {
  const code = transformSync(logicSource.replace(/^import .*;\n/gm, ''), {
    loader: 'ts', format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

const logic = loadLogic();
const read = (rel) => readSourceFile(new URL('../../' + rel, import.meta.url));
const index = read('entry/src/main/ets/pages/Index.ets');
const dialogs = read('entry/src/main/ets/components/VaultDialogs.ets');
const manager = read('entry/src/main/ets/components/VaultManagerView.ets');
const cloudText = read('entry/src/main/ets/model/CloudUiText.ets');
const managerText = read('entry/src/main/ets/model/VaultManagerText.ets');
const importDialog = read('entry/src/main/ets/components/ImportVaultDialog.ets');
const sharePanel = read('entry/src/main/ets/components/ShareFlowPanel.ets');
const sharePreview = read('entry/src/main/ets/components/ShareFilePreviewDialog.ets');
const noteShareService = read('entry/src/main/ets/model/NoteShareService.ets');
const agentKitSlot = read('entry/src/main/ets/components/AgentKitSlot.ets');
const settings = read('entry/src/main/ets/components/SettingsView.ets');
const prototype = read('docs/prototype/v2/index.html');

test('81.2 paneLocationText：有目录显示「位于 目录 /」，根目录回落', () => {
  assert.equal(logic.paneLocationText('山野手记/日常/冬日散步.md'), '位于 山野手记/日常 /');
  assert.equal(logic.paneLocationText('日常/冬日散步.md'), '位于 日常 /');
  assert.equal(logic.paneLocationText('冬日散步.md'), '位于 库根目录');
  assert.equal(logic.paneLocationText(''), '位于 库根目录');
  assert.equal(logic.paneLocationText('/冬日散步.md'), '位于 库根目录');
});

test('81.2 paneTitleAccessibility：标题，位于 …（D2 读屏文本）', () => {
  assert.equal(logic.paneTitleAccessibility('冬日散步', '山野手记/日常/冬日散步.md'),
    '冬日散步，位于 山野手记/日常 /');
  assert.equal(logic.paneTitleAccessibility('冬日散步', '冬日散步.md'), '冬日散步，位于 库根目录');
});

test('81.2 PaneTitleText 是零依赖纯逻辑模块', () => {
  assert.doesNotMatch(logicSource, /from\s+'@kit\./);
  assert.doesNotMatch(logicSource, /from\s+'@ohos\./);
  assert.doesNotMatch(logicSource, /#[0-9A-Fa-f]{6}/, '文案层不得散写 hex（硬约束 17）');
});

test('81.2 栏头：简单模式显示名、专业模式仍走 paneFilePath，长按气泡只读', () => {
  const start = index.indexOf('  PaneTitle($$: PaneHeadParam) {');
  const end = index.indexOf('\n  @Builder', start);
  const paneTitle = index.slice(start, end);
  assert.ok(start >= 0 && end > start, '必须能定位 PaneTitle');
  assert.match(paneTitle, /Text\(this\.experienceMode === 'simple'\s*\? noteDisplayNameOfPath\(this\.paneFilePath\(\$\$\.pane\)\) : this\.paneFilePath\(\$\$\.pane\)\)/);
  assert.match(paneTitle, /paneTitleAccessibility\(noteDisplayNameOfPath\(/);
  assert.match(paneTitle, /\.gesture\(LongPressGesture\(\)\.onAction/);
  assert.match(paneTitle, /this\.paneLocationPopupPane = \$\$\.pane/);
  assert.match(paneTitle, /\.bindPopup\(this\.paneLocationPopupPane === \$\$\.pane && this\.experienceMode === 'simple'/);
  assert.match(paneTitle, /builder: this\.PaneLocationHint\(\$\$\.pane\)/);
  assert.match(paneTitle, /onWillDismiss: \(action: DismissPopupAction\)/);
  assert.match(index, /Text\(paneLocationText\(this\.paneFilePath\(pane\)\)\)/);
  assert.match(index, /@State paneLocationPopupPane: string = '';/);
});

test('81.1 #3/#8/#10/#11：删除/降级/升回/改名/新建预览去掉目录路径与技术词', () => {
  assert.doesNotMatch(dialogs, /vaults\/|Agent 对话|转为本地库|升回 Git 库/);
  assert.match(dialogs, /AI 对话记录（含草稿）与撤销记录/);
  assert.match(dialogs, /Text\(this\.vaultId\)/);
  assert.match(dialogs, /title: '停止同步？'/);
  assert.match(dialogs, /title: '恢复同步？'/);
  assert.match(dialogs, /UIUtils\.makeBinding<string>\(\(\) => '停止同步'\)/);
  assert.match(dialogs, /UIUtils\.makeBinding<string>\(\(\) => '恢复同步'\)/);
  assert.match(dialogs, /return this\.initialName \+ ' → ' \+ id/);
  assert.match(dialogs, /与现有库重名，已自动改为「/);
  assert.match(dialogs, /return '名称：' \+ id/);
  assert.doesNotMatch(dialogs, /cloudCreateDirPrefix/, '新建预览不再拼库目录前缀');
});

test('81.1 #5–#9：库卡片与新建说明不出现 vaults/ 前缀', () => {
  assert.match(cloudText, /return entry\.type === 'git' \? '通过 Git 同步' : '仅存在本机';/);
  assert.match(cloudText, /'华为云空间 · 已同步'/);
  assert.match(cloudText, /在本机新建一个独立笔记库，不会同步到其他设备，与现有库互不影响。/);
  const managerMetaBody = managerText.slice(managerText.indexOf('export function vaultManagerMeta'));
  assert.doesNotMatch(managerMetaBody, /vaults\/|cloud\/|Git 仓库|不参与同步/);
  assert.match(managerMetaBody, /已关联原目录 · 直接读写，不复制文件/);
});

test('81.1 #8 #13 管理页：按钮改词，技术说明卡保持不回归', () => {
  // v2.83：次级操作文案迁入「更多」菜单纯逻辑 VaultManagerActions。
  const actions = readSourceFile(new URL(
    '../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
  assert.match(actions, /label: '停止同步'/);
  assert.match(actions, /label: '恢复同步'/);
  assert.doesNotMatch(manager + actions, /转为本地库|升回 Git 库|本地库改名会改 vaults\/|降级时保留的远端配置/);
});

test('81.1 #14 导入库 Git 段：预览显示库名，不显示 vaults/ 路径', () => {
  assert.match(importDialog, /Text\('将导入为新库「'/);
  assert.doesNotMatch(importDialog, /目标知识库：vaults\//);
});

test('81.1 #15 分享：原始笔记文件口径落到原生与注释', () => {
  assert.match(sharePanel, /fileOptionLabel = '原始笔记文件'/);
  assert.match(sharePanel, /fileOptionDetail = '可用其他笔记应用打开并继续编辑。'/);
  assert.match(sharePreview, /'ZIP 分享' : '原始笔记文件'/);
  assert.match(sharePreview, /'1 个 ZIP' : '1 个笔记文件'/);
  assert.match(noteShareService, /「ZIP 压缩包」或「原始笔记文件」/);
});

test('81.1 #8 Index 成功/失败 toast 与错误标题改词', () => {
  assert.match(index, /case '停止同步失败':/);
  assert.match(index, /case '恢复同步失败':/);
  assert.match(index, /message: '已停止同步'/);
  assert.match(index, /message: '已恢复同步'/);
  assert.match(index, /this\.toastRegistryError\('停止同步失败', error, 'vault', 'downgrade'\)/);
  assert.match(index, /this\.toastRegistryError\('恢复同步失败', error, 'vault', 'upgrade'\)/);
});

test('81.3 未核实小艺按钮标题命名规范，#1/#2 暂留现文案（不阻塞其余行）', () => {
  assert.match(agentKitSlot, /title: 'Agent 对话'/);
  assert.match(settings, /开启后在笔记页顶栏显示 Agent 对话入口；关闭后隐藏/);
  assert.match(prototype, /<span>Agent 对话<\/span>/);
});

test('81.1 排除项保持：设置诊断真实路径、Git 同步页术语、专业模式源码说明', () => {
  assert.match(settings, /return 'vaults\/' \+ this\.currentVaultId;/);
  assert.match(settings, /使用 Markdown 源码、预览和双栏布局。/);
  assert.match(importDialog, /连接远端 Git 仓库/);
  assert.match(prototype, /\$\('settingsVaultPath'\)\.textContent='vaults\/'\+activeVault/);
});
