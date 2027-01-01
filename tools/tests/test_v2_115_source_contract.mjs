import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const fileTree = readSourceFile(new URL('../../entry/src/main/ets/components/FileTreeView.ets', import.meta.url));
const sidebar = readSourceFile(new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const paneMenu = readSourceFile(new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));
const workspaceMenu = readSourceFile(new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const noteService = readSourceFile(new URL('../../entry/src/main/ets/model/NoteService.ets', import.meta.url));
const icons = readSourceFile(new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url));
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

const blocked = method(index, '  private copyNoteBlockedReason(sourcePath: string): string {');
const sourceOpen = method(index, '  private copyNoteSourceOpen(sourcePath: string): boolean {');
const sourceMarkdown = method(index, '  private async copyNoteSourceMarkdown(vaultId: string, sourcePath: string): Promise<string> {');
const onCopy = method(index, '  private async onCopyNoteTap(sourcePath: string, targetPane: string): Promise<void> {');
const paneMoreWiring = slice(index, '  PaneMoreButton(pane: string) {', '  @Builder\n  EmptyPane(pane: string) {');
const workspaceMoreWiring = slice(index, '  MoreMenuButton() {', '  @Builder\n  NoteNavigation(asDrawer: boolean) {');
const treeWiring = slice(index, '      onSharePath: (relPath: string, isDir: boolean): void => {', '      onSwipeDelete: (relPath: string): void => {');
const swipeBar = slice(fileTree, '  SwipeBar(n: TreeNode) {', '  @Builder\n  PathMenuItem(');
const pathMenu = slice(fileTree, '  PathActionsMenu(n: TreeNode) {', '  @Builder\n  TreeList() {');
const runPathAction = method(fileTree, '  private runPathMenuAction(node: TreeNode, action: string): void {');

test('115.2 文件行左滑条：改名 / 复制 / 移动 / 删除，复制只在文件分支', () => {
  const dirBranchEnd = swipeBar.indexOf('} else {');
  assert.ok(dirBranchEnd > 0, 'SwipeBar 应有目录 / 文件分支');
  const dirBranch = swipeBar.slice(swipeBar.indexOf('if (n.isDir) {'), dirBranchEnd);
  assert.ok(!dirBranch.includes("Text('复制')"), '目录行左滑条不出复制');
  const renameAt = swipeBar.indexOf("Text('改名')");
  const copyAt = swipeBar.indexOf("Text('复制')");
  const moveAt = swipeBar.indexOf("Text('移动')");
  const deleteAt = swipeBar.indexOf("Text('删除')");
  assert.ok(renameAt > dirBranchEnd && copyAt > renameAt && moveAt > copyAt && deleteAt > moveAt,
    '文件行顺序应为 改名 → 复制 → 移动 → 删除');
  assert.match(swipeBar, /\.accessibilityText\('复制为新笔记：' \+ n\.name\)/);
  assert.match(swipeBar, /this\.onCopyPath\(n\.relPath\)/);
});

test('115.2 文件行 ⋯ 菜单（长按 / 右键）加「复制为新笔记」，并走统一动作分发', () => {
  assert.match(pathMenu, /this\.PathMenuItem\(n, 'copy', '复制为新笔记', 'copyNote', false, false\)/);
  const copyIndex = pathMenu.indexOf("this.PathMenuItem(n, 'copy', '复制为新笔记'");
  const renameIndex = pathMenu.indexOf("this.PathMenuItem(n, 'rename', '改名'");
  const moveIndex = pathMenu.indexOf("this.PathMenuItem(n, 'move', '移动'");
  assert.ok(renameIndex >= 0 && copyIndex > renameIndex && moveIndex > copyIndex,
    '复制项位于改名之后、移动之前');
  assert.match(runPathAction, /\} else if \(action === 'copy' && !node\.isDir\) \{[\s\S]*?this\.onCopyPath\(node\.relPath\);/);
});

test('115.2 侧栏只透传 onCopyPath，回调由 Index 提供', () => {
  assert.match(fileTree, /onCopyPath: \(relPath: string\) => void = \(relPath: string\) => \{\};/);
  assert.match(sidebar, /onCopyPath: \(relPath: string\) => void = \(relPath: string\) => \{\};/);
  assert.match(sidebar, /onCopyPath: \(relPath: string\): void => \{ this\.onCopyPath\(relPath\); \},/);
  assert.match(treeWiring, /onCopyPath: \(relPath: string\): void => \{[\s\S]*?void this\.onCopyNoteTap\(relPath, this\.activePane\);/);
});

test('115.2 当前笔记「更多」菜单（单屏 + 左右栏）：收藏之后加「复制为新笔记」并受门禁控制', () => {
  assert.match(paneMenu, /@Prop copyNoteEnabled: boolean = false;/);
  assert.match(paneMenu, /onCopyNote: \(\) => void = \(\): void => \{\};/);
  assert.match(paneMenu, /this\.PaneMoreMenuItem\('copyNote', 'copyNote', '复制为新笔记', this\.copyNoteEnabled/);
  const favoriteAt = paneMenu.indexOf("this.PaneMoreMenuItem('favorite'");
  const copyAt = paneMenu.indexOf("this.PaneMoreMenuItem('copyNote'");
  const backlinkAt = paneMenu.indexOf("this.PaneMoreMenuItem('backlinks'");
  assert.ok(favoriteAt >= 0 && copyAt > favoriteAt && backlinkAt > copyAt, '栏菜单顺序：收藏 → 复制 → 反链');
  assert.match(paneMenu, /\.opacity\(isEnabled \? 1 : 0\.4\)/);
  assert.match(paneMenu, /\.enabled\(isEnabled\)/);

  assert.match(workspaceMenu, /@Prop copyNoteEnabled: boolean = false;/);
  assert.match(workspaceMenu, /onCopyNote: \(\) => void = \(\): void => \{\};/);
  assert.match(workspaceMenu, /this\.MobileMoreMenuItem\('copyNote', 'copyNote', '复制为新笔记',\s*this\.copyNoteEnabled/);
  const wFavoriteAt = workspaceMenu.indexOf("this.MobileMoreMenuItem('favorite'");
  const wCopyAt = workspaceMenu.indexOf("this.MobileMoreMenuItem('copyNote'");
  const wBacklinkAt = workspaceMenu.indexOf("this.MobileMoreMenuItem('backlinks'");
  assert.ok(wFavoriteAt >= 0 && wCopyAt > wFavoriteAt && wBacklinkAt > wCopyAt, '单屏更多菜单顺序：收藏 → 复制 → 反链');
});

test('115.2 入口接线：栏菜单取 paneFilePath(pane)，顶栏取 activeFilePath / activeNotePane', () => {
  assert.match(paneMoreWiring, /copyNoteEnabled: this\.copyNoteBlockedReason\(this\.paneFilePath\(pane\)\)\.length === 0,/);
  assert.match(paneMoreWiring, /onCopyNote: \(\): void => \{ void this\.onCopyNoteTap\(this\.paneFilePath\(pane\), pane\); \},/);
  assert.match(workspaceMoreWiring, /copyNoteEnabled: this\.copyNoteBlockedReason\(this\.activeFilePath\(\)\)\.length === 0,/);
  assert.match(workspaceMoreWiring,
    /onCopyNote: \(\): void => \{ void this\.onCopyNoteTap\(this\.activeFilePath\(\), this\.activeNotePane\(\)\); \},/);
});

test('115.2 复制图标自绘兜底：copyNote 已登记 pathOf 且只用直线命令', () => {
  assert.match(icons, /const P_COPY_NOTE: string = '[^']+';/);
  const pathMatch = icons.match(/const P_COPY_NOTE: string = '([^']+)';/);
  assert.ok(pathMatch);
  assert.ok(!/[Aa]/.test(pathMatch[1]), 'scalePath 只支持直线命令，不得含弧线命令');
  assert.match(icons, /\} else if \(name === 'copyNote'\) \{\s*return P_COPY_NOTE;/);
});

test('115.2 门禁：只对在线 Markdown 笔记可用，库不可用给出原因', () => {
  assert.match(index, /import \{ isCopyableNotePath \} from '\.\.\/model\/CopyNoteLogic';/);
  assert.match(blocked, /if \(this\.currentVaultId\.length === 0\)/);
  assert.match(blocked, /if \(sourcePath\.length === 0\)/);
  assert.match(blocked, /if \(!isCopyableNotePath\(sourcePath\)\)/);
  assert.match(blocked, /return '只能复制 Markdown 笔记';/);
  assert.match(blocked, /snapshotReport\(\)/);
  assert.match(blocked, /if \(report\.failed\) \{[\s\S]*?return '当前知识库不可用';/);
  assert.match(sourceOpen, /if \(this\.topView !== 'note'\)/);
  assert.match(sourceOpen, /!this\.isSingleScreenLayout\(\) && sourcePath === this\.rightFilePath/);
});

test('115.2 取正文不保存原笔记：打开中优先编辑器正文，否则读盘', () => {
  assert.match(sourceMarkdown, /this\.copyNoteSourceOpen\(sourcePath\)/);
  assert.match(sourceMarkdown, /this\.flushSimplePreviewChanges\(\)/);
  assert.match(sourceMarkdown, /const bridge: EditorBridge = this\.editorBridgeForPath\(sourcePath\);/);
  assert.match(sourceMarkdown, /const live: string = await bridge\.getContent\(\);/);
  assert.match(sourceMarkdown, /NoteService\.tryReadNote\(VaultRegistry\.get\(\), vaultId, sourcePath\)/);
  assert.ok(!/flushSave|flushRightSave|saveNote|\.save\(/.test(sourceMarkdown), '复制前不得保存原笔记');
});

test('115.2 onCopyNoteTap：防重入 → 取正文 → 服务复制 → 打开副本并刷新树', () => {
  assert.match(onCopy, /if \(this\.copyNoteBusy\)/);
  assert.match(onCopy, /const reason: string = this\.copyNoteBlockedReason\(sourcePath\);/);
  assert.match(onCopy, /promptAction\.showToast\(\{ message: reason \}\);/);
  assert.match(onCopy, /const vaultId: string = this\.currentVaultId;/);
  assert.match(onCopy, /const pane: string = targetPane === 'right' \? 'right' : 'left';/);
  assert.ok(onCopy.indexOf('copyNoteSourceMarkdown(') < onCopy.indexOf('NoteService.copyNoteAsNew('));
  assert.match(onCopy, /await NoteService\.copyNoteAsNew\(VaultRegistry\.get\(\), vaultId,\s*sourcePath, content\)/);
  const afterCopy = onCopy.slice(onCopy.indexOf('NoteService.copyNoteAsNew('));
  assert.ok(afterCopy.indexOf('if (this.currentVaultId !== vaultId)') >= 0,
    '异步途中切库则不再打开副本');
  assert.ok(afterCopy.indexOf('this.onSelectFile(created, pane, true)') >= 0);
  assert.ok(afterCopy.indexOf('this.revealPath = created') >= 0);
  assert.ok(afterCopy.indexOf('this.refreshFileTree()') >= 0);
  assert.ok(afterCopy.indexOf('this.focusQuickNoteBody(pane)') >= 0);
  assert.match(onCopy, /this\.toastRegistryError\('复制笔记失败', error, 'file', 'create'\)/);
  assert.match(onCopy, /\} finally \{[\s\S]*?this\.copyNoteBusy = false;/);
  assert.ok(!/flushSave|flushRightSave|saveNote\(/.test(onCopy), '复制链路不自动保存原笔记');
  assert.ok(!/quickNotePaths/.test(onCopy), '副本不加入一键新建空笔记清理集合');
  assert.ok(!/favoriteStore|pinStore|pinPaths|RecentOpenStore|NoteHistoryService|laterStore/i.test(onCopy),
    '不复制收藏 / 置顶 / 稍后再看 / 历史');
  assert.ok(!/hiAppEvent/.test(onCopy), '不进埋点');
});

test('115.2 约束：不新增权限、不把路径 / 正文写进日志', () => {
  const perms = moduleJson.slice(moduleJson.indexOf('"requestPermissions"'),
    moduleJson.indexOf('"extensionAbilities"'));
  const names = [...perms.matchAll(/"name": "(ohos\.permission\.[^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(names, ['ohos.permission.INTERNET', 'ohos.permission.FILE_ACCESS_PERSIST']);
  const added = blocked + sourceOpen + sourceMarkdown + onCopy + swipeBar + pathMenu + paneMenu + workspaceMenu;
  assert.ok(!/hilog\.[a-z]+\([^)]*(path|sourcePath|content|created|relPath)/.test(added),
    '不得把笔记路径 / 正文写进日志');
  assert.match(noteService, /import \{ isCopyableNotePath, uniqueCopyNotePath \} from '\.\/CopyNoteLogic';/);
});
