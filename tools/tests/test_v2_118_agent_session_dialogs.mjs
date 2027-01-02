import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const dialogs = readSourceFile(
  new URL('../../entry/src/main/ets/components/AgentSessionDialogs.ets', import.meta.url));
const workspace = readSourceFile(
  new URL('../../entry/src/main/ets/components/AgentWorkspace.ets', import.meta.url));
const settings = readSourceFile(
  new URL('../../entry/src/main/ets/components/SettingsView.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('118.1 两个弹窗均收编 UtilityDialogShell 与 UtilityDialogAction', () => {
  assert.match(dialogs, /import \{ UtilityDialogAction, UtilityDialogShell \} from '\.\/UtilityDialogShell';/);
  const renameStart = dialogs.indexOf('export struct RenameAgentSessionDialog {');
  const deleteStart = dialogs.indexOf('export struct DeleteAgentSessionDialog {');
  assert.ok(renameStart > 0 && deleteStart > renameStart, '两个弹窗必须都存在');
  const rename = dialogs.slice(renameStart, deleteStart);
  const del = dialogs.slice(deleteStart);
  for (const block of [rename, del]) {
    assert.match(block, /UtilityDialogShell\(\{/);
    assert.match(block, /UtilityDialogAction\(UIUtils\.makeBinding/);
    for (const prop of ['@Prop singleScreen: boolean = false;', '@Prop windowWidthVp: number = 0;',
      '@Prop windowHeightVp: number = 0;']) {
      assert.ok(block.includes(prop), '缺窗口参数: ' + prop);
    }
    assert.match(block, /onClose: \(\): void => \{ this\.controller\?\.close\(\); \}/);
  }
  assert.ok(!dialogs.includes('Radius.dialog'), '手写弹窗外壳应已删除');
  assert.ok(!/@kit\.|promptAction|hilog|preferences|fileIo/.test(dialogs.replace("import { UIUtils } from '@kit.ArkUI';", '')),
    '弹窗不得引入其它系统 kit / 服务 / 日志 / 存储');
});

test('118.1 文案与交互语义原样保留：标题 / 空名提示 / 禁用与危险样式', () => {
  assert.match(dialogs, /title: '重命名对话'/);
  assert.match(dialogs, /closeLabel: '关闭重命名对话'/);
  assert.match(dialogs, /title: '删除这段对话？'/);
  assert.match(dialogs, /closeLabel: '关闭删除对话确认'/);
  for (const phrase of ["placeholder: '对话名称'", "Text('对话名称不能为空')",
    'this.titleDraft.trim().length > 0', "() => '取消'", "() => '保存'", "() => '删除对话'",
    "'danger'", '此操作无法恢复。' ]) {
    assert.ok(dialogs.includes(phrase), '缺文案或样式: ' + phrase);
  }
  assert.match(dialogs, /initialTitle: string = '';/);
  assert.match(dialogs, /@State titleDraft: string = '';/);
  assert.match(dialogs, /aboutToAppear\(\): void \{/);
  assert.match(dialogs, /const title: string = this\.titleDraft\.trim\(\);/);
});

test('118.2 两处调用方补三窗口参数与控制器选项，业务与调用点不变', () => {
  const renameCall = workspace.slice(workspace.indexOf('private openRenameSessionDialog('),
    workspace.indexOf('private async renameSession('));
  for (const wiring of [
    'RenameAgentSessionDialog({',
    'initialTitle: session.title,',
    'singleScreen: singleScreen,',
    'windowWidthVp: this.windowWidthVp,',
    'windowHeightVp: this.windowHeightVp,',
    'alignment: singleScreen ? DialogAlignment.Bottom : DialogAlignment.Center,',
    'autoCancel: true,',
    'customStyle: true',
    'this.renameSession(session.id, title)'
  ]) {
    assert.ok(renameCall.includes(wiring), '重命名弹窗接线缺: ' + wiring);
  }
  assert.match(workspace, /const singleScreen: boolean = this\.breakpoint === 'sm' \|\| this\.singleLandscape;/);

  const deleteCall = settings.slice(settings.indexOf('private openDeleteSessionDialog('),
    settings.indexOf('private async deleteSession('));
  for (const wiring of [
    'DeleteAgentSessionDialog({',
    'title: session.title,',
    'vaultName: this.vaultName(session.vaultId),',
    'singleScreen: this.singleScreenLayout,',
    'windowWidthVp: this.windowWidthVp,',
    'windowHeightVp: this.windowHeightVp,',
    'alignment: this.singleScreenLayout ? DialogAlignment.Bottom : DialogAlignment.Center,',
    'autoCancel: true,',
    'customStyle: true',
    'this.deleteSession(session)'
  ]) {
    assert.ok(deleteCall.includes(wiring), '删除弹窗接线缺: ' + wiring);
  }
  // 不新增权限 / 依赖 / 埋点。
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
  assert.ok(!/hiAppEvent/.test(dialogs), '本版不得新增埋点');
});
