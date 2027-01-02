import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const dialog = readSourceFile(new URL('../../entry/src/main/ets/components/CaptureNoteDialog.ets', import.meta.url));
const sidebar = readSourceFile(new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const workspaceMenu = readSourceFile(new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const noteService = readSourceFile(new URL('../../entry/src/main/ets/model/NoteService.ets', import.meta.url));
const icons = readSourceFile(new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url));
const captureLogic = readSourceFile(new URL('../../entry/src/main/ets/model/CaptureNoteLogic.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

function method(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `找不到源码片段：${signature}`);
  return source.slice(start, source.indexOf('\n  }', start) + 4);
}

function slice(source, startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `切片失败：${startMarker}`);
  return source.slice(start, end);
}

const backPress = method(index, '  onBackPress(): boolean {');
const openDialog = method(index, '  private openCaptureDialog(): void {');
const onSave = method(index, '  private async onCaptureSave(');
const onOpen = method(index, '  private onCaptureOpenSaved(');
const onDraft = method(index, '  private onCaptureDraftChange(');
const errorMessage = slice(captureLogic, 'export function captureErrorMessage(', '\n/**\n * 保存前的纯规划');
const sidebarWiring = slice(index, '      onCreateNote: (): void => {', '      onCreateInDir:');
const workspaceWiring = slice(index, '      readingCoverAvailable: this.readingCoverAvailable(this.activeNotePane()),',
  '      onToggleBacklinks: (): void => { this.toggleBacklinks(this.activeNotePane()); },');
const draftFor = method(index, '  private captureDraftFor(vaultId: string): CaptureDraft {');
const captureService = method(noteService, '  static async captureNote(');

test('79.1 入口紧邻侧栏「＋」，更多菜单同名可达，无当前笔记也能打开', () => {
  assert.match(sidebar, /id\('vault-sidebar-quick-capture'\)/);
  assert.match(sidebar, /Icon\('capture', Size\.treeIcon, \$r\('app\.color\.text_secondary'\)\)/);
  assert.match(sidebar, /@Prop captureEnabled: boolean = false;/);
  assert.match(sidebar, /\.accessibilityText\(this\.captureHint\)/);
  assert.match(sidebarWiring, /captureEnabled: this\.captureEnabled\(\),/);
  assert.match(sidebarWiring, /onOpenCapture: \(\): void => \{/);
  assert.match(workspaceMenu, /MobileMoreMenuItem\('capture', 'capture', '随手记', this\.captureEnabled/);
  assert.match(workspaceWiring, /captureEnabled: this\.captureEnabled\(\),/);
  assert.match(workspaceWiring, /onOpenCapture: \(\): void => \{ this\.openCaptureDialog\(\); \},/);
  assert.match(icons, /const P_CAPTURE: string = 'M4 20h4L19 9l-4-4L4 16zM14 20h6';/);
  assert.match(icons, /name === 'capture'/);
});

test('79.1 面板三态：输入 / 确认放弃 / 已保存，空白正文禁用保存且有说明', () => {
  assert.match(dialog, /@State private stage: string = 'edit';/);
  assert.match(dialog, /Text\('放弃这次输入？'\)/);
  assert.match(dialog, /Text\('还没保存，放弃后找不回。'\)/);
  assert.match(dialog, /Text\('已保存'\)/);
  assert.match(dialog, /Text\('存到「随手记」，不离开当前笔记'\)/);
  assert.match(dialog, /Text\('请先输入正文'\)/);
  assert.match(dialog, /'capture-save'\)/);
  assert.match(dialog, /'capture-cancel'\)/);
  assert.match(dialog, /'capture-keep'\)/);
  assert.match(dialog, /'capture-drop'\)/);
  assert.match(dialog, /'capture-done'\)/);
  assert.match(dialog, /'capture-again'\)/);
  assert.match(dialog, /'capture-open'\)/);
  assert.match(dialog, /UtilityDialogAction\(UIUtils\.makeBinding<string>\(\(\) => '保存'\), 'primary',/);
  assert.match(dialog, /UIUtils\.makeBinding<boolean>\(\(\) => captureCanSave\(this\.draftBody\) && !this\.saving\)/);
  assert.match(dialog, /UtilityDialogShell\(\{/);
  assert.match(dialog, /singleScreen: this\.singleScreen/);
});

test('79.1 / 79.5 有未提交输入时返回键 / Esc / × 先确认，保存后关闭不再询问', () => {
  assert.match(backPress, /if \(this\.captureCtl\) \{\s*this\.requestCloseCapture\(\);\s*return true;\s*\}/);
  assert.match(openDialog, /autoCancel: false,/);
  assert.match(openDialog, /cancel: \(\): void => \{\s*this\.requestCloseCapture\(\);/);
  assert.match(openDialog, /onWillDismiss: \(action: DismissDialogAction\): void => \{\s*this\.requestCloseCapture\(\);/);
  assert.match(dialog, /private requestClose\(\): void \{\s*if \(this\.stage === 'edit' && this\.isDirty\(\)\) \{\s*this\.stage = 'confirm';/);
  assert.match(dialog, /onClose: \(\): void => \{\s*this\.requestClose\(\);/);
  assert.match(dialog, /private dropDraft\(\): void \{/);
});

test('79.3 D4 保存成功不跳转、不重载当前笔记、不触碰编辑器 buffer', () => {
  assert.match(openDialog, /this\.captureVaultId = vaultId;/);
  assert.doesNotMatch(openDialog, /this\.(onSelectFile|flushSave)\(|this\.revealPath\s*=/);
  assert.match(onSave, /NoteService\.captureNote\(/);
  assert.match(onSave, /this\.refreshFileTree\(\);/);
  assert.doesNotMatch(onSave, /this\.(onSelectFile|loadFile|flushSave)\(|this\.revealPath\s*=/);
  assert.match(onOpen, /this\.onSelectFile\(relPath, this\.activePane, true\);/);
  assert.match(dialog, /this\.closeNow\(\);\s*this\.onOpenSaved\(path\);/);
});

test('79.4 草稿按目标库留在内存，输入 / 保存 / 关闭不泄露正文到日志埋点', () => {
  assert.match(index, /private captureDrafts: Map<string, CaptureDraft> = new Map<string, CaptureDraft>\(\);/);
  assert.match(index, /private captureVaultId: string = '';/);
  assert.match(draftFor, /this\.captureDrafts\.set\(vaultId, draft\)/);
  assert.match(onDraft, /draft\.title = title;/);
  assert.match(onDraft, /draft\.body = body;/);
  assert.match(onSave, /vaultId !== this\.currentVaultId/);
  assert.match(errorMessage, /'保存失败，请检查知识库是否可写后重试'/);
  assert.match(onSave, /captureErrorMessage\(error\)/);
  assert.doesNotMatch(index, /hilog\.[a-z]+\([^)]*captureDraft|hilog\.[a-z]+\([^)]*captureBody/);
  assert.doesNotMatch(dialog, /hilog|hiAppEvent/);
});

test('79.2 / 79.3 服务层只经锁定库 VaultAccess，原子创建、目录占用报冲突', () => {
  assert.match(captureService, /registry\.accessFor\(vaultId\)/);
  assert.match(captureService, /captureFolderBlockedReason\(folder !== null, folder !== null && folder\.isDir\)/);
  assert.match(captureService, /access\.ensureDir\(CAPTURE_FOLDER\)/);
  assert.match(captureService, /NoteService\.createNoteWithContent\(registry, vaultId, rel, content\)/);
  assert.match(captureService, /message\.indexOf\('CREATE_CONFLICT'\) !== 0/);
  assert.doesNotMatch(captureService, /filesDir|TRUNC|renameSync/);
});

test('79.4 无新增权限、无第三方依赖、无新增主导航页签', () => {
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
  assert.match(dialog, /UtilityDialogShell\(\{/);
  assert.doesNotMatch(dialog, /Tabs\(|TabContent\(/);
});
