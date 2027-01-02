import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

// v2.74 全库待办：Index / VaultSidebar / TodoPage 之间的源级装配契约（74.2 / 74.3 / 74.4 / 74.5）。
// 纯解析、最小替换、排序筛选由 test_v2_74_todo_tasks.mjs 驱动；扫描由 test_v2_74_todo_scan.mjs 驱动。
const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const sidebar = readSourceFile(new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const todoPage = readSourceFile(new URL('../../entry/src/main/ets/components/TodoPage.ets', import.meta.url));
// 源码级负向断言（零持久化 / 零日志 / 零硬编码颜色）只看代码本体，避免注释里的说明文字误报。
const todoPageCode = todoPage.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
const todoTasks = readSourceFile(new URL('../../entry/src/main/ets/model/TodoTasks.ets', import.meta.url));
const todoScan = readSourceFile(new URL('../../entry/src/main/ets/model/TodoScanService.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));
const appJson = readSourceFile(new URL('../../AppScope/app.json5', import.meta.url));

/** 从 `signature` 起按花括号配对切出一个方法体（只用于 Index 私有方法源码）。 */
function methodBody(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, '找不到方法: ' + signature);
  let i = source.indexOf('{', start);
  assert.ok(i > 0, '方法缺少函数体: ' + signature);
  let depth = 0;
  for (; i < source.length; i++) {
    const ch = source.charAt(i);
    if (ch === '{') {
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) {
        return source.slice(start, i + 1);
      }
    }
  }
  throw new Error('花括号不配对: ' + signature);
}

const todoBlock = index.slice(
  index.indexOf('// ===== v2.74 全库待办：入口、扫描、写回与回原文定位 ====='),
  index.indexOf('/** 34.6：知识图谱整页隐藏系统栏')
);
assert.ok(todoBlock.length > 2000, 'Index 必须有 v2.74 待办装配区');
const builderBody = methodBody(index, '@Builder\n  TodoPane()');
const leaveBody = methodBody(index, 'private leaveSecondaryView(): void');
const refreshRegistryBody = methodBody(index, 'private refreshFromRegistry(): void');
const pageShowBody = methodBody(index, 'onPageShow(): void');
const refreshFileTreeBody = methodBody(index, 'private refreshFileTree(): void');

test('74.4 入口在侧栏工具区，不是第四个页签，并显示当前库未完成数', () => {
  assert.match(sidebar, /@Prop todoCount: number = -1;/);
  assert.match(sidebar, /onOpenTodo: \(\) => void = \(\) => \{\};/);
  assert.match(sidebar, /\.id\('vault-sidebar-todo'\)/);
  assert.match(sidebar, /\.onClick\(\(\): void => \{ this\.onOpenTodo\(\); \}\)/);
  assert.match(sidebar, /Icon\('task'/);
  assert.match(sidebar, /Text\('待办'\)/);
  assert.match(sidebar, /\.accessibilityText\('待办'/);
  assert.match(sidebar, /\.height\(Size\.touch\)/);
  assert.match(sidebar, /this\.todoCount >= 0/);
  assert.match(sidebar, /this\.todoCount\.toString\(\) \+ ' 项未完成'/);
  // 入口位于搜索框之后、三页签分段之前；三页签保持原样（不是第四页签）。
  const searchAt = sidebar.indexOf(".id('vault-sidebar-search')");
  const todoAt = sidebar.indexOf(".id('vault-sidebar-todo')");
  const filesTabAt = sidebar.indexOf("this.onSidebarTabChange('files')");
  assert.ok(searchAt > 0 && todoAt > searchAt && filesTabAt > todoAt, '待办入口应位于搜索框与三页签之间');
  assert.equal((sidebar.match(/onSidebarTabChange\('(files|tags|chapters)'\)/g) || []).length, 3,
    '待办不是侧栏第四个页签');
  assert.ok((sidebar.slice(0, todoAt).match(/if \(!this\.referenceOnly\) \{/g) || []).length === 1,
    '待办入口只出现在非 referenceOnly 的工具区');
  // 无库时禁用，不提供空库扫描入口。
  assert.match(sidebar, /\.enabled\(this\.currentVaultId\.length > 0\)/);
  // Index 把计数与回调接到侧栏。
  assert.match(index, /todoCount: this\.todoCount,/);
  assert.match(index, /onOpenTodo: \(\): void => \{\s*this\.closeNoteNavigation\(\);\s*void this\.openTodoPage\(\);\s*\},/);
});

test('74.4 独立全屏待办页绕过 Appbar，页头由 TodoPage 自绘并带返回', () => {
  assert.match(index, /import \{ TodoPage \} from '\.\.\/components\/TodoPage';/);
  const todoBranchAt = index.indexOf("} else if (this.topView === 'todo') {");
  const secondaryAt = index.indexOf('} else if (this.topView !== \'note\') {');
  assert.ok(todoBranchAt > 0 && secondaryAt > todoBranchAt,
    'todo 分支必须独立于 Appbar 的次级页分支');
  const branch = index.slice(todoBranchAt, secondaryAt);
  assert.match(branch, /this\.TodoPane\(\)/);
  assert.match(branch, /expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.TOP, SafeAreaEdge\.BOTTOM\]\)/);
  assert.doesNotMatch(branch, /this\.Appbar\(\)/, '待办页不叠加全局 Appbar（页面自绘页头）');
  // 页面在 build 中占满全屏；WorkSpace 仍保持挂载（visibility 隐藏，不卸载 Web）。
  assert.match(index, /\.visibility\(this\.topView === 'note' \? Visibility\.Visible : Visibility\.Hidden\)/);
  // TodoPage 组件契约：props / 回调逐项接到 Index 状态。
  for (const prop of ['vaultName', 'tasks', 'hasNotes', 'loading', 'refreshing', 'failedCount',
    'scanFailed', 'busyTaskId', 'errorMessage', 'noticeMessage', 'updatedLabel', 'today',
    'singleScreen', 'windowWidthVp']) {
    assert.match(builderBody, new RegExp(prop + ': '), 'TodoPane 缺 prop ' + prop);
  }
  for (const callback of ['onBack', 'onRefresh', 'onRetryFailed', 'onToggle', 'onOpenTask']) {
    assert.match(builderBody, new RegExp(callback + ': '), 'TodoPane 缺 callback ' + callback);
  }
  assert.match(builderBody, /vaultName: this\.currentVaultName\(\)/);
  assert.match(builderBody, /tasks: this\.todoTasks/);
  assert.match(builderBody, /today: this\.todoToday/);
  assert.match(builderBody, /singleScreen: this\.isSingleScreenLayout\(\)/);
  assert.match(builderBody, /windowWidthVp: this\.windowWidthVp/);
  assert.match(builderBody, /onBack: \(\): void => \{ this\.returnFromTodo\(\); \}/);
  assert.match(builderBody, /onRefresh: \(\): void => \{ void this\.refreshTodoPage\(\); \}/);
  assert.match(builderBody, /onRetryFailed: \(\): void => \{ void this\.refreshTodoPage\(\); \}/);
  assert.match(builderBody, /onToggle: \(task: TodoTask\): void => \{ void this\.toggleTodoFromPage\(task\); \}/);
  assert.match(builderBody, /onOpenTask: \(task: TodoTask\): void => \{ void this\.openTodoTaskSource\(task\); \}/);
  // TodoPage 自绘返回 / 标题 / 刷新且在源码里具备无障碍名称。
  assert.match(todoPage, /export struct TodoPage/);
  assert.match(todoPage, /全库待办/);
  assert.match(todoPage, /返回笔记/);
  assert.match(todoPage, /待办页|onBack/);
});

test('74.4 系统返回 / Esc 走 leaveSecondaryView 回到原笔记', () => {
  assert.match(index, /if \(this\.topView !== 'note'\) \{\s*this\.leaveSecondaryView\(\);\s*return true;\s*\}/);
  assert.match(leaveBody, /this\.topView === 'todo'/);
  assert.match(leaveBody, /this\.returnFromTodo\(\)/);
  const returnBody = methodBody(index, 'private returnFromTodo(): void');
  assert.match(returnBody, /this\.todoScanGeneration\+\+/);
  assert.match(returnBody, /this\.todoLoading = false/);
  assert.match(returnBody, /this\.todoRefreshing = false/);
  assert.match(returnBody, /this\.todoBusyTaskId = ''/);
  assert.match(returnBody, /this\.topView = 'note'/);
});

test('74.2 打开前先冲刷最新编辑，首读加载、刷新保留旧列表、过期 / 跨库回包丢弃', () => {
  const openBody = methodBody(index, 'private async openTodoPage(): Promise<void>');
  const previewFlushAt = openBody.indexOf('this.flushSimplePreviewChanges()');
  const saveFlushAt = openBody.indexOf('this.flushWorkspaceSaves()');
  const enterAt = openBody.indexOf("this.topView = 'todo'");
  const scanAt = openBody.indexOf('this.scanTodo(this.currentVaultId, false)');
  assert.ok(previewFlushAt > 0 && saveFlushAt > previewFlushAt && enterAt > saveFlushAt && scanAt > enterAt,
    '打开待办页前必须先同步简单模式预览并冲刷保存，再切 topView 并扫描');
  assert.match(openBody, /this\.todoLoading = true/);
  assert.match(openBody, /this\.todoTasks = \[\]/);
  assert.match(openBody, /this\.todoUpdatedLabel = ''/);
  assert.match(openBody, /this\.todoToday = todoLocalDate\(Date\.now\(\)\)/);

  const scanBody = methodBody(index, 'private async scanTodo(vaultId: string, keepList: boolean): Promise<void>');
  assert.match(scanBody, /const generation: number = \+\+this\.todoScanGeneration/);
  assert.match(scanBody, /if \(generation !== this\.todoScanGeneration \|\| vaultId !== this\.currentVaultId\) \{\s*return;/);
  assert.match(scanBody, /keepList && this\.todoUpdatedLabel\.length > 0/);
  assert.match(scanBody, /this\.todoRefreshing = true/);
  assert.match(scanBody, /this\.todoLoading = true/);
  assert.match(scanBody, /if \(outcome\.failed\)/);
  assert.match(scanBody, /this\.todoScanFailed = true/);
  assert.match(scanBody, /this\.todoTasks = \[\]/);
  assert.match(scanBody, /this\.todoHasNotes = false/);
  assert.match(scanBody, /this\.todoHasNotes = outcome\.totalNotes > 0/);
  assert.match(scanBody, /this\.todoFailedCount = outcome\.failedCount/);
  assert.match(scanBody, /this\.todoCount = outcome\.tasks\.length/);
  assert.match(scanBody, /this\.todoUpdatedLabel = '更新于 ' \+ todoClockLabel\(Date\.now\(\)\)/);

  const refreshBody = methodBody(index, 'private async refreshTodoPage(): Promise<void>');
  assert.match(refreshBody, /this\.topView !== 'todo' \|\| this\.todoLoading \|\| this\.todoRefreshing \|\|\s*this\.todoBusyTaskId\.length > 0/);
  assert.match(refreshBody, /this\.scanTodo\(this\.currentVaultId, true\)/);

  // 返回页面 / 前后台切换时刷新，旧列表仍可读；库切换换数据域。
  assert.match(pageShowBody, /this\.topView === 'todo'/);
  assert.match(pageShowBody, /void this\.scanTodo\(this\.currentVaultId, true\)/);
  assert.match(refreshRegistryBody, /const previousVaultId: string = this\.currentVaultId/);
  assert.match(refreshRegistryBody, /if \(previousVaultId !== this\.currentVaultId\)/);
  assert.match(refreshRegistryBody, /this\.todoScanGeneration\+\+/);
  assert.match(refreshRegistryBody, /this\.todoCountGeneration\+\+/);
  assert.match(refreshRegistryBody, /this\.todoTasks = \[\]/);
  assert.match(refreshRegistryBody, /void this\.scanTodo\(this\.currentVaultId, false\)/);

  // 笔记保存成功联动：待办页开着重扫，否则更新侧栏计数；文件树结构变化同理。
  const mayChanged = methodBody(index, 'private onTodoSourceMayHaveChanged(): void');
  assert.match(mayChanged, /this\.topView === 'todo'/);
  assert.match(mayChanged, /void this\.scanTodo\(this\.currentVaultId, true\)/);
  assert.match(mayChanged, /this\.scheduleTodoCountRefresh\(1800\)/);
  assert.equal((index.match(/this\.onTodoSourceMayHaveChanged\(\);/g) || []).length, 2,
    'flushSave / flushRightSave 成功路径各调用一次待办联动');
  assert.match(refreshFileTreeBody, /this\.scheduleTodoCountRefresh\(500\)/);

  // 侧栏计数：过期 / 跨库 / 待办页接管时丢弃，不覆盖当前域。
  const countBody = methodBody(index, 'private async refreshTodoCount(): Promise<void>');
  assert.match(countBody, /const generation: number = \+\+this\.todoCountGeneration/);
  assert.match(countBody, /generation !== this\.todoCountGeneration \|\| vaultId !== this\.currentVaultId \|\|\s*this\.topView === 'todo'/);
  assert.match(countBody, /this\.todoCount = outcome\.failed \? -1 : outcome\.tasks\.length/);
  const countTimerBody = methodBody(index, 'private scheduleTodoCountRefresh(delayMs: number = 0): void');
  assert.match(countTimerBody, /clearTimeout\(this\.todoCountTimer\)/);
  assert.match(countTimerBody, /if \(this\.topView === 'todo'\) \{\s*return;/);
  assert.doesNotMatch(countBody, /todoTasks =/);
  assert.match(index, /@State todoCount: number = -1;/);
});

test('74.3 勾选写回：编辑器最新 buffer 优先、前置条件保存、失败保持未完成', () => {
  const body = methodBody(index, 'private async toggleTodoFromPage(task: TodoTask): Promise<void>');
  assert.match(body, /private async toggleTodoFromPage\(task: TodoTask\)/);
  assert.match(body, /if \(this\.topView !== 'todo' \|\| this\.todoBusyTaskId\.length > 0 \|\| this\.currentVaultId\.length === 0\) \{\s*return;\s*\}/);
  const busySetAt = body.indexOf('this.todoBusyTaskId = task.id');
  const snapshotAt = body.indexOf('getContentSnapshot()');
  assert.ok(busySetAt > 0 && snapshotAt > busySetAt, '进入写回先置 busy（禁重复点击）再读最新正文');
  // 打开中的笔记优先取编辑器最新 buffer（含未保存编辑）：共享、左、右三态。
  assert.match(body, /this\.sharedNoteEditor\(\)\.getContentSnapshot\(\)/);
  assert.match(body, /this\.editorBridge\.getContentSnapshot\(\)/);
  assert.match(body, /this\.rightEditorBridge\.getContentSnapshot\(\)/);
  assert.match(body, /if \(!leftOpen && !rightOpen\) \{\s*const diskText: string \| null = NoteService\.tryReadNote\(VaultRegistry\.get\(\), vaultId, path\);/);
  assert.match(body, /this\.leftSession\.isFor\(vaultId, path\)/);
  assert.match(body, /this\.rightSession\.isFor\(vaultId, path\)/);
  assert.match(body, /const toggle: TodoToggleResult = toggleTodoTaskInText\(latestText, task\);/);
  assert.match(body, /await NoteService\.saveNote\(VaultRegistry\.get\(\), vaultId, path, toggle\.text, latestText\);/);
  // 保存失败：不改列表、不改编辑器内容，显示原因并重扫（stale / 冲突文案明确）。
  const saveAt = body.indexOf('await NoteService.saveNote(');
  const readPushAt = body.indexOf('await this.readAndPush(path, false)');
  const noticeAt = body.indexOf("this.todoNoticeMessage = '已完成「'");
  const rescanAt = body.indexOf('await this.scanTodo(vaultId, true)');
  assert.ok(saveAt > 0 && readPushAt > saveAt && noticeAt > readPushAt && rescanAt > noticeAt,
    '顺序：条件保存成功 → 重载打开中的编辑器 → 成功提示 → 重扫列表');
  assert.match(body, /this\.clearEditorDraftAfterSave\(vaultId, path, toggle\.text\)/);
  assert.match(body, /NoteHistoryService\.saveSnapshot\(VaultRegistry\.get\(\), vaultId, path, toggle\.text, 'auto'\)/);
  assert.match(body, /this\.readAndPush\(path, false\)/);
  assert.match(body, /this\.readRightAndPush\(path\)/);
  assert.match(body, /这一条没有改成已完成：原笔记内容已经变化，请刷新后再试。/);
  assert.match(body, /这一条没有改成已完成：保存时发现原笔记刚刚有了新改动。为避免覆盖，你的勾选没有写入。/);
  assert.match(body, /这一条没有改成已完成：保存失败，原笔记未改动。请稍后重试。/);
  assert.match(body, /STALE_CONTENT/);
  assert.match(body, /只改了这一行/);
  // 不得绕过既有写入层：无 openSync / AtomicFile 直写 / 第三套锁。
  assert.doesNotMatch(body, /openSync|writeAtomic|createEmptyNote|fileIo\.|AtomicFile/);
  // 失败收口：错误保留、列表重扫、任务不会被提前移除（不在此处改 todoTasks）。
  const failBody = methodBody(index, 'private finishTodoToggleFailure(message: string, vaultId: string): void');
  assert.match(failBody, /this\.todoBusyTaskId = ''/);
  assert.match(failBody, /this\.todoErrorMessage = message/);
  assert.match(failBody, /void this\.scanTodo\(vaultId, true\)/);
  assert.doesNotMatch(failBody, /todoTasks\s*=/);
  assert.doesNotMatch(body, /this\.todoTasks\s*=/);
});

test('74.3 点回原文复用打开 / 切栏链路，按最新正文重新定位，不改原文', () => {
  const body = methodBody(index, 'private async openTodoTaskSource(task: TodoTask): Promise<void>');
  assert.match(body, /if \(!NoteService\.exists\(VaultRegistry\.get\(\), vaultId, path\)\) \{/);
  assert.match(body, /来源笔记已不在当前库，这条待办可能已经移动或删除。/);
  assert.match(body, /this\.topView = 'note'/);
  assert.match(body, /this\.todoScanGeneration\+\+/);
  assert.match(body, /this\.onSelectFile\(path, pane, false\)/);
  assert.match(body, /await this\.waitForTodoSourceOpen\(pane, path, vaultId\)/);
  assert.match(body, /await editor\.getContent\(\)/);
  assert.match(body, /NoteService\.tryReadNote\(VaultRegistry\.get\(\), vaultId, path\)/);
  assert.match(body, /const offset: number = locateTodoTaskOffset\(content, task\)/);
  assert.match(body, /if \(offset < 0\) \{/);
  assert.match(body, /原文内容已变化，未能定位到这条待办/);
  assert.match(body, /editor\.scrollToOffset\(lineStart\)/);
  assert.match(body, /preview\.scrollToSourceLine\(target\)/);
  assert.match(body, /const lineStart: number = todoLineStartOffset\(content, offset\)/);
  // 只定位：不写正文、不改选区为任务文字、不保存。
  assert.doesNotMatch(body, /setContent\(|replaceBlockSource|insertText|applyFormat|saveNote|writeAtomic|openSync/);
  // 等待目标加载收尾：请求归零且路径就位，失败超时。
  const waitBody = methodBody(index, 'private async waitForTodoSourceOpen(pane: string, path: string, vaultId: string): Promise<boolean>');
  assert.match(waitBody, /this\.workspaceOpenRequests === 0 && this\.paneFilePath\(pane\) === path/);
  assert.match(waitBody, /this\.currentVaultId !== vaultId \|\| this\.topView !== 'note'/);
});

test('74.6 截止日期 / 负责人只由纯逻辑模块解析，页面只消费并注入本地 today', () => {
  assert.match(index, /import \{\s*TodoTask,\s*TodoToggleResult,\s*locateTodoTaskOffset,\s*todoClockLabel,\s*todoLineAtOffset,\s*todoLineStartOffset,\s*todoLocalDate,\s*todoShortText,\s*toggleTodoTaskInText\s*\} from '\.\.\/model\/TodoTasks';/);
  assert.match(index, /import \{ TodoScanOutcome \} from '\.\.\/model\/TodoScanService';/);
  assert.match(index, /import \{ scanTodoFor \} from '\.\.\/model\/TodoScanFlow';/);
  assert.match(index, /this\.todoToday = todoLocalDate\(Date\.now\(\)\)/);
  // Index / 侧栏不重复实现任务解析或排序（📅 解析只属于 TodoTasks 纯模块）。
  assert.doesNotMatch(todoBlock, /📅/);
  assert.doesNotMatch(sidebar, /📅/);
  assert.doesNotMatch(todoPageCode, /📅/);
  // 页面从 TodoTasks 取分组 / 排序 / 筛选 / 日期标签。
  for (const name of ['todoDueLabel', 'todoGroupByNote', 'todoSortByDue', 'todoAssigneeOptions',
    'todoFilterTasks', 'todoNormalizeAssignee', 'TODO_FILTER_ALL']) {
    assert.match(todoPage, new RegExp('\\b' + name + '\\b'), 'TodoPage 应复用纯函数 ' + name);
  }
  // 排序 / 筛选仅 @State，不落盘、不写偏好。
  assert.match(todoPage, /@State\s+(private\s+)?sortMode: string = 'note'/);
  assert.match(todoPage, /@State\s+(private\s+)?assignee: string = 'all'/);
  assert.doesNotMatch(todoPageCode, /PreferenceStore|AppStorage\.setOrCreate|AppStorage\.SetOrCreate|persist\(/);
  // 深色只走颜色资源 token。
  assert.doesNotMatch(todoPageCode, /#[0-9a-fA-F]{3,8}\b/);
  assert.match(todoPage, /\$r\('app\.color\./);
  // 纯解析模块零系统依赖 / 零日志。
  assert.doesNotMatch(todoTasks, /@kit|hilog|console\./);
  assert.doesNotMatch(todoScan, /@kit|hilog|console\./);
});

test('74.4/74.5 红线：零新权限 / 零新依赖 / 任务文字不进日志 / 不改原型', () => {
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.[A-Z_]+/g)].map((m) => m[0]);
  assert.deepEqual(permissions.sort(), ['ohos.permission.FILE_ACCESS_PERSIST', 'ohos.permission.INTERNET'],
    'v2.74 不新增任何权限');
  // 新模块不引入第三方依赖或系统 Kit。
  assert.doesNotMatch(todoTasks, /from '@|from "|require\(/);
  assert.doesNotMatch(todoScan, /from '@|from "|require\(/);
  assert.doesNotMatch(todoPageCode, /from '@kit\.(?!ArkUI)|hiAppEvent|http|socket/);
  // 任务文字（笔记内容）不进日志 / 埋点：新装配区不得把 task.text 传给日志。
  assert.doesNotMatch(todoBlock, /console\./);
  assert.doesNotMatch(todoBlock, /hilog\.[a-zA-Z]+\([^;]*task\.text/);
  assert.doesNotMatch(todoBlock, /hiAppEvent|analytics/i);
  assert.doesNotMatch(todoPageCode, /hilog\.|console\./);
  // Index 里 v2.74 新增的 hilog 只允许是自动历史留档失败，无内容 / 路径。
  const hlogs = todoBlock.match(/hilog\.[a-zA-Z]+\([^;]*\);/g) || [];
  for (const line of hlogs) {
    assert.doesNotMatch(line, /task\.text|latestText|toggle\.text|path\b|\.path/);
  }
  // 原型与 app 包名 / 版本号不被本版改动（纯功能版本，不升 versionName）。
  assert.match(appJson, /com\.jxg\.huaweiobsidian/);
  // 不新增持久化数据目录 / 权限 / 后台服务。
  assert.doesNotMatch(todoBlock, /preferences\.getPreferences|new PreferenceStore|setInterval\(/);
});
