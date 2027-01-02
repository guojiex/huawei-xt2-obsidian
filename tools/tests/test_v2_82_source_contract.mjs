import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const logic = readSourceFile(new URL('../../entry/src/main/ets/model/QuickNoteLogic.ets', import.meta.url));
const topbarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceTopBarButtons.ets', import.meta.url));
const appbarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceAppbar.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

function method(signature) {
  const start = index.indexOf(signature);
  assert.ok(start >= 0, `找不到 Index 方法：${signature}`);
  return index.slice(start, index.indexOf('\n  }', start) + 4);
}

function count(source, text) {
  return source.split(text).length - 1;
}

const appbar = appbarSource;
const quickAt = topbarSource.indexOf('export struct WorkspaceQuickNoteButton');
const button = topbarSource.slice(quickAt, topbarSource.indexOf('export struct WorkspaceGitAheadBadge', quickAt));
const quickAdapter = index.slice(index.indexOf('  QuickNoteButton() {'),
  index.indexOf('\n  @Builder\n  WorkspaceLayoutButton()', index.indexOf('  QuickNoteButton() {')));
const onTap = method('  private async onQuickNoteTap(): Promise<void> {');
const discard = method('  private async discardQuickNoteIfBlank(vaultId: string, path: string): Promise<void> {');
const focusBody = method('  private focusQuickNoteBody(pane: string): void {');
const selectFile = method('  private onSelectFile(relPath: string, targetPane: string = this.activePane, returnFocus: boolean = false): void {');
const closePane = index.slice(index.indexOf('  private async closePaneNote(paneName: string): Promise<void> {'),
  index.indexOf('\n  private focusPaneBody(', index.indexOf('  private async closePaneNote(paneName: string): Promise<void> {')));
const switchVault = index.slice(index.indexOf('  private async switchVault(id: string): Promise<void> {'),
  index.indexOf('\n  private async doCreateVault', index.indexOf('  private async switchVault(id: string): Promise<void> {')));
const adoptSwitch = method('  private async adoptExternalVaultSwitch(): Promise<void> {');

test('82.2 顶栏按钮挂在笔记视图分支，且位于布局按钮 / 更多菜单之前', () => {
  const branch = appbar.slice(appbar.indexOf("if (this.topView === 'note')"));
  assert.match(branch, /this\.quickNoteButton\(\)/);
  assert.ok(branch.indexOf('this.quickNoteButton()') < branch.indexOf('this.workspaceLayoutButton()'));
  assert.ok(branch.indexOf('this.workspaceLayoutButton()') < branch.indexOf('this.moreMenuButton()'));
  assert.match(index, /quickNoteButton: \(\): void => \{ this\.QuickNoteButton\(\); \},/);
  assert.match(index, /workspaceLayoutButton: \(\): void => \{ this\.WorkspaceLayoutButton\(\); \},/);
  assert.match(index, /moreMenuButton: \(\): void => \{ this\.MoreMenuButton\(\); \},/);
  // 所有断点同一 @Builder，不做 SM/MD/LG 分支（D5：单屏、双栏、三栏都显示）。
  assert.ok(!button.includes('isSingleScreenLayout') && !button.includes('breakpoint'));
});

test('82.2 按钮图标 / 热区 / 读屏 / token 符合 D5', () => {
  assert.match(button, /Icon\('plus', Space\.s5, \$r\('app\.color\.text_secondary'\)\)/);
  assert.match(button, /\.width\(Size\.touch\)/);
  assert.match(button, /\.height\(Size\.touch\)/);
  assert.match(button, /\.borderRadius\(Radius\.icon\)/);
  assert.match(button, /\.id\('quick-note-button'\)/);
  assert.match(button, /\.accessibilityText\('新建笔记'\)/);
  assert.match(button, /\.accessibilityTextHint\(this\.hint\)/);
  // 颜色只用 token，不散写十六进制 / Color 常量。
  assert.ok(!/#|0x|Color\.(Red|Blue|Black|White)/.test(button));
  // 不可用 / 创建中禁用并说明原因（状态由 Index 适配层算成 @Prop 传入）。
  assert.match(button, /\.opacity\(this\.dimmed \? 0\.4 : 1\)/);
  assert.match(quickAdapter, /WorkspaceQuickNoteButton\(\{/);
  assert.match(quickAdapter, /dimmed: this\.quickNoteBlockedReason\(\)\.length > 0 \|\| this\.quickNoteCreating,/);
  assert.match(quickAdapter, /hint: this\.quickNoteButtonHint\(\),/);
  assert.match(quickAdapter, /onTap: \(\): void => \{ void this\.onQuickNoteTap\(\); \}/);
});

test('82.2 一键新建先过切走保护，再复用 createNote；防重入与库切换锁定', () => {
  assert.match(onTap, /if \(this\.quickNoteCreating\)/);
  assert.match(onTap, /const vaultId: string = this\.currentVaultId;/);
  assert.ok(onTap.indexOf('flushRightSave(') < onTap.indexOf('NoteService.createNote('));
  assert.ok(onTap.indexOf('flushSave(') < onTap.indexOf('NoteService.createNote('));
  assert.match(onTap, /if \(!canLeave \|\| this\.currentVaultId !== vaultId\)/);
  assert.match(onTap, /NoteService\.createNote\(reg, vaultId, NoteService\.normalizeRelPath\(raw\)\)/);
  assert.ok(!onTap.includes('createEmptyNote('), '不得另写一套建文件代码');
  assert.match(onTap, /this\.quickNotePaths\.push\(actual\)/);
  assert.match(onTap, /this\.onSelectFile\(actual, this\.activePane, true\)/);
  assert.match(onTap, /this\.revealPath = actual/);
  assert.match(onTap, /this\.refreshFileTree\(\)/);
  assert.match(onTap, /this\.smMode = 'edit'/);
  assert.match(onTap, /this\.toastRegistryError\('新建笔记失败', error, 'file', 'create'\)/);
  assert.match(onTap, /\} finally \{[\s\S]*this\.quickNoteCreating = false;/);
});

test('82.2 时间戳命名 + 当前文件夹经唯一 VaultAccess 解析，不自动改名', () => {
  assert.match(onTap, /const name: string = quickNoteName\(new Date\(\)\)/);
  assert.match(onTap, /const dir: string = quickNoteDir\(this\.activeFilePath\(\),/);
  assert.match(onTap, /reg\.accessFor\(vaultId\)\.stat\(candidate\)/);
  assert.match(onTap, /return stat !== null && stat\.isDir/);
  assert.ok(!onTap.includes('renamePath('), '本版不按第一行改名');
  assert.ok(!onTap.includes('CreateNoteDialog'), '不改原有 + 对话框入口');
  assert.match(index, /import \{ QuickNoteDiscardInput, quickNoteDir, quickNoteName, shouldDiscardQuickNote \} from '\.\.\/model\/QuickNoteLogic'/);
});

test('82.2 聚焦按模式走 PreviewBridge / EditorBridge，不用 requestFocus 强抢', () => {
  assert.match(focusBody, /this\.previewBridgeForPane\(pane\)\.focusFirstEditableBlock\(\)/);
  assert.match(focusBody, /\.focus\(\)/);
  assert.match(focusBody, /this\.experienceMode === 'professional'/);
  assert.ok(!focusBody.includes('requestFocus'));
  assert.match(onTap, /this\.focusQuickNoteBody\(this\.activePane\)/);
});

test('82.3 空笔记清理由纯逻辑判定 + deleteNoteIfUnchanged 复核，失败静默', () => {
  assert.match(discard, /shouldDiscardQuickNote\(input\)/);
  assert.match(discard, /NoteService\.tryReadNote\(reg, vaultId, path\)/);
  assert.match(discard, /WorkspaceEditGuard\.isUnsaved\(vaultId, path\)/);
  assert.match(discard, /NoteService\.deleteNoteIfUnchanged\(reg, vaultId, path, diskContent \?\? ''\)/);
  assert.match(discard, /this\.forgetQuickNotePath\(path\)/);
  assert.match(discard, /this\.refreshFileTree\(\)/);
  assert.ok(!discard.includes('promptAction.showToast'), '删除静默、不弹提示');
  assert.ok(!discard.includes('hiAppEvent'), '不进埋点');
});

test('82.3 三个离开点与改名 / 移动成功点全部接线', () => {
  assert.match(selectFile, /void this\.discardQuickNoteIfBlank\(this\.currentVaultId, leavingPath\)/);
  assert.match(closePane, /void this\.discardQuickNoteIfBlank\(vaultId, path\)/);
  assert.match(switchVault, /await this\.discardQuickNoteIfBlank\(previousVaultId, previousFilePath\)/);
  assert.match(switchVault, /await this\.discardQuickNoteIfBlank\(previousVaultId, previousRightFilePath\)/);
  assert.match(adoptSwitch, /await this\.discardQuickNoteIfBlank\(leavingVaultId, leavingLeft\)/);
  assert.equal(count(index, 'this.forgetQuickNotePath(relPath)'), 2, '改名 / 移动成功后各移除一次');
  assert.match(index, /private quickNotePaths: string\[\] = \[\]/, '集合仅内存、不持久化');
});

test('82.4 不新增权限、不写笔记内容进日志 / 埋点（硬约束 13 / 16）', () => {
  const perms = moduleJson.slice(moduleJson.indexOf('"requestPermissions"'),
    moduleJson.indexOf('"extensionAbilities"'));
  const names = [...perms.matchAll(/"name": "(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(names, ['ohos.permission.INTERNET', 'ohos.permission.FILE_ACCESS_PERSIST']);
  const newCode = onTap + discard + button + focusBody;
  assert.ok(!newCode.includes('hiAppEvent'), '埋点禁止');
  assert.ok(!/hilog\.[a-z]+\([^)]*(path|actual|content|diskContent|name)/.test(newCode),
    '不得把笔记路径 / 内容写进日志');
});

test('82.1 纯逻辑模块零 kit / 零 UI，四个导出函数齐备', () => {
  assert.ok(!logic.includes('@kit.'));
  assert.ok(!logic.includes('this.'));
  for (const fn of ['quickNoteName', 'quickNoteDir', 'isQuickNoteBlank', 'shouldDiscardQuickNote']) {
    assert.match(logic, new RegExp('export function ' + fn + '\\('));
  }
  assert.match(logic, /export interface QuickNoteDiscardInput/);
});
