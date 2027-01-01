import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';
import { basePreferenceStoreSource, hilogStub } from './lib/preference_base.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const logicSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ContinueWorkspaceLogic.ets', import.meta.url));
const storeSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ContinueLaterStore.ets', import.meta.url));
const serviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/ContinueWorkspaceService.ets', import.meta.url));
const pageSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/ContinuePage.ets', import.meta.url));
const indexSource = readSourceFile(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const sidebarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/VaultSidebar.ets', import.meta.url));
const paneMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));
const workspaceMenuSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

const logicModule = { exports: {} };
vm.runInContext(transformSync(logicSource, { loader: 'ts', format: 'cjs' }).code, vm.createContext({
  module: logicModule,
  exports: logicModule.exports
}));
const { ContinueWorkspaceLogic } = logicModule.exports;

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

function createStore(initial = {}) {
  const persisted = { ...initial };
  const calls = [];
  const preferences = {
    getPreferencesSync(context, config) {
      calls.push(['open', config.name]);
      return {
        getSync(key, fallback) {
          calls.push(['get', key, fallback]);
          return Object.prototype.hasOwnProperty.call(persisted, key) ? persisted[key] : fallback;
        },
        putSync(key, value) {
          calls.push(['put', key, value]);
          persisted[key] = value;
        },
        flushSync() {
          calls.push(['flush']);
        }
      };
    }
  };
  const classSource = storeSource.slice(storeSource.indexOf('export class ContinueLaterStore'))
    .replace('export class ContinueLaterStore extends BasePreferenceStore {',
      'class ContinueLaterStore extends BasePreferenceStore {');
  const code = transformSync(
    `${basePreferenceStoreSource}\n${classSource}\nmodule.exports = ContinueLaterStore;`, {
      loader: 'ts',
      format: 'cjs'
    }).code;
  const moduleObj = { exports: {} };
  vm.runInContext(code, vm.createContext({
    module: moduleObj,
    exports: moduleObj.exports,
    preferences,
    console: { warn() {} },
    hilog: hilogStub
  }));
  return { store: new moduleObj.exports({ filesDir: '/test/files' }), persisted, calls };
}

test('76.2 最近编辑：按真实 mtime 降序取 5，同时间路径升序稳定，非 md 与缺失项不出现', () => {
  const mtimes = { 'a.md': 10, 'b.md': 20, 'c.md': 20, 'd.markdown': 5, 'e.md': 3, 'f.md': 1, 'g.md': 0 };
  const all = ['a.md', 'b.md', 'c.md', 'd.markdown', 'e.md', 'f.md', 'g.md', 'note.txt', '.hidden.md'];
  const selection = ContinueWorkspaceLogic.select(all, (p) => (p in mtimes ? mtimes[p] : NaN), [], [], true);
  assert.deepEqual(Array.from(selection.recent), ['b.md', 'c.md', 'a.md', 'd.markdown', 'e.md']);
  // 不足 5 篇全列
  const few = ContinueWorkspaceLogic.select(['a.md', 'b.md'], () => 1, [], [], true);
  assert.deepEqual(Array.from(few.recent), ['a.md', 'b.md']);
});

test('76.2 最近编辑不是最近打开：只变化 mtime 才重排，注入的打开顺序不参与', () => {
  const openedOrder = ['old.md', 'new.md'];
  const mtimes = { 'old.md': 100, 'new.md': 50 };
  const before = ContinueWorkspaceLogic.select(openedOrder, (p) => mtimes[p], [], [], true);
  assert.deepEqual(Array.from(before.recent), ['old.md', 'new.md']);
  // 模拟只读预览 / 打开不改 mtime → 次序不变
  const afterPreview = ContinueWorkspaceLogic.select(openedOrder, (p) => mtimes[p], [], [], true);
  assert.deepEqual(Array.from(afterPreview.recent), ['old.md', 'new.md']);
  // 实际文件改写改变 mtime → 重排
  mtimes['new.md'] = 200;
  const afterEdit = ContinueWorkspaceLogic.select(openedOrder, (p) => mtimes[p], [], [], true);
  assert.deepEqual(Array.from(afterEdit.recent), ['new.md', 'old.md']);
});

test('76.2 收藏只读投影：保留既有逆序（最新收藏在前）、过滤缺失与重复、不修改原数组', () => {
  const favoritesStored = ['a.md', 'missing.md', 'b.md', 'a.md'];
  const snapshot = favoritesStored.slice();
  const selection = ContinueWorkspaceLogic.select(['a.md', 'b.md', 'c.md'], () => NaN, favoritesStored, [], true);
  assert.deepEqual(Array.from(selection.favorites), ['a.md', 'b.md']);
  assert.deepEqual(Array.from(favoritesStored), snapshot);
  assert.deepEqual(Array.from(selection.candidates), ['c.md']);
});

test('76.3 稍后再看投影：最近加入在前、去重、过滤缺失，cleanedLater 作为清理结果', () => {
  const laterStored = ['c.md', 'missing.md', 'a.md', 'c.md'];
  const selection = ContinueWorkspaceLogic.select(['a.md', 'b.md', 'c.md'], () => NaN, [], laterStored, true);
  assert.deepEqual(Array.from(selection.later), ['c.md', 'a.md']);
  assert.deepEqual(Array.from(selection.cleanedLater), ['c.md', 'a.md']);
  assert.deepEqual(Array.from(selection.candidates), ['b.md']);
  // 快照截断时不得给出清理结论
  const truncated = ContinueWorkspaceLogic.select(['a.md'], () => 1, [], laterStored, false);
  assert.deepEqual(Array.from(truncated.cleanedLater), laterStored);
});

test('76.4 候选池与可注入随机：空池禁用返回空串，随机值边界稳定', () => {
  const times = { 'a.md': 1, 'b.md': 2, 'c.md': 3, 'd.md': 4, 'e.md': 5, 'f.md': 6 };
  const selection = ContinueWorkspaceLogic.select(['a.md', 'b.md', 'c.md', 'd.md', 'e.md', 'f.md'],
    (p) => times[p], ['d.md'], ['c.md'], true);
  // 最近编辑前 5 = f/e/d/c/b，收藏 d、稍后再看 c → 候选池只剩 a.md
  assert.deepEqual(Array.from(selection.recent), ['f.md', 'e.md', 'd.md', 'c.md', 'b.md']);
  assert.deepEqual(Array.from(selection.candidates), ['a.md']);
  assert.equal(ContinueWorkspaceLogic.pickOld(['a.md', 'b.md', 'c.md'], 0), 'a.md');
  assert.equal(ContinueWorkspaceLogic.pickOld(['a.md', 'b.md', 'c.md'], 0.5), 'b.md');
  assert.equal(ContinueWorkspaceLogic.pickOld(['a.md', 'b.md', 'c.md'], 1), 'c.md');
  assert.equal(ContinueWorkspaceLogic.pickOld(['a.md'], NaN), 'a.md');
  assert.equal(ContinueWorkspaceLogic.pickOld([], 0.5), '');
});

test('76.1 行信息：标题去后缀、文件夹相对路径与根目录、修改时间标签', () => {
  const row = ContinueWorkspaceLogic.rowOf('客户/合同/续约.MD', 1700000000, 1700001000000);
  assert.equal(row.title, '续约');
  assert.equal(row.folder, '客户/合同');
  assert.equal(ContinueWorkspaceLogic.rowOf('a.md', 0, Date.now()).folder, '根目录');
  assert.equal(ContinueWorkspaceLogic.rowOf('a.md', 0, Date.now()).timeLabel, '');
  const sameYear = new Date(2027, 0, 1, 10, 30).getTime() / 1000;
  const now = new Date(2027, 5, 1, 12, 0).getTime();
  assert.equal(ContinueWorkspaceLogic.timeLabel(sameYear, now), '01-01 10:30');
});

test('76.3 ContinueLaterStore：增删幂等、最近在前、跨实例持久、按库隔离且不碰其他偏好', () => {
  const fixture = createStore({ 'favorites_v1': '["keep.md"]' });
  assert.deepEqual(Array.from(fixture.store.load('v1')), []);
  assert.equal(fixture.store.toggle('v1', 'a.md'), true);
  assert.equal(fixture.store.toggle('v1', 'b.md'), true);
  assert.equal(fixture.store.toggle('v1', 'a.md'), false);
  assert.equal(fixture.store.toggle('v1', 'a.md'), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['a.md', 'b.md']);
  assert.equal(fixture.store.toggle('v2', 'x.md'), true);
  assert.deepEqual(Array.from(fixture.store.load('v2')), ['x.md']);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['a.md', 'b.md']);
  // 同店其他偏好不被改写
  assert.equal(fixture.persisted['favorites_v1'], '["keep.md"]');
  assert.equal(fixture.store.remove('v1', 'missing.md'), false);
  assert.equal(fixture.store.remove('v1', 'a.md'), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['b.md']);
  // 重开实例仍在
  const reopened = createStore(fixture.persisted);
  assert.deepEqual(Array.from(reopened.store.load('v1')), ['b.md']);
  assert.deepEqual(Array.from(reopened.store.load('v2')), ['x.md']);
});

test('76.3 ContinueLaterStore：损坏 / 重复 / 非字符串兜底与 prune 只清脏项', () => {
  assert.deepEqual(Array.from(createStore({ later_v1: '{bad' }).store.load('v1')), []);
  assert.deepEqual(Array.from(createStore({ later_v1: '{"a":1}' }).store.load('v1')), []);
  assert.deepEqual(Array.from(createStore({ later_v1: '["a.md",7,"a.md","","b.md","c.md"]' }).store.load('v1')),
    ['a.md', 'b.md', 'c.md']);
  const fixture = createStore({ later_v1: '["a.md","gone.md","b.md","a.md"]' });
  const pruned = fixture.store.prune('v1', ['a.md', 'b.md']);
  assert.deepEqual(Array.from(pruned), ['a.md', 'b.md']);
  assert.equal(fixture.persisted.later_v1, '["a.md","b.md"]');
});

test('76.3 ContinueLaterStore：改名 / 移动 retarget、回收 / 永久删除清理、新同名不复活', () => {
  const fixture = createStore();
  fixture.store.toggle('v1', 'folder/a.md');
  fixture.store.toggle('v1', 'b.md');
  // reset to known order
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['b.md', 'folder/a.md']);
  assert.equal(fixture.store.retarget('v1', 'folder/a.md', 'folder/x.md', false), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['b.md', 'folder/x.md']);
  assert.equal(fixture.store.retarget('v1', 'folder', 'renamed', true), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['b.md', 'renamed/x.md']);
  assert.equal(fixture.store.removeForPath('v1', 'renamed', true), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['b.md']);
  // 删除已清理：新同名路径不在清单里
  assert.equal(fixture.store.isLater('v1', 'renamed/x.md'), false);
  assert.equal(fixture.store.retarget('v1', 'b.md', 'renamed/x.md', false), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), ['renamed/x.md']);
  assert.equal(fixture.store.removePaths('v1', ['renamed/x.md']), true);
  assert.deepEqual(Array.from(fixture.store.load('v1')), []);
});

test('76.6 入口 / 页签 / 工作台结构与无新权限', () => {
  assert.match(sidebarSource, /onOpenContinue: \(\) => void = \(\) => \{\};/);
  assert.match(sidebarSource, /\.id\('vault-sidebar-continue'\)/);
  assert.match(sidebarSource, /this\.onOpenContinue\(\)/);
  assert.match(sidebarSource, /Text\('继续写'\)/);
  assert.equal((sidebarSource.match(/onSidebarTabChange\('(files|tags|chapters)'\)/g) || []).length, 3,
    '继续写不是第四个侧栏页签');
  const searchAt = sidebarSource.indexOf(".id('vault-sidebar-search')");
  const continueAt = sidebarSource.indexOf(".id('vault-sidebar-continue')");
  const todoAt = sidebarSource.indexOf(".id('vault-sidebar-todo')");
  const filesTabAt = sidebarSource.indexOf("this.onSidebarTabChange('files')");
  assert.ok(searchAt > 0 && continueAt > searchAt && todoAt > continueAt && filesTabAt > todoAt,
    '继续写入口在搜索框之后、待办与三页签之前');
  assert.match(indexSource, /onOpenContinue: \(\): void => \{\s*this\.closeNoteNavigation\(\);\s*this\.openContinueWorkspace\(\);\s*\},/);
  assert.match(indexSource, /\} else if \(this\.topView === 'continue'\) \{/);
  assert.match(pageSource, /export struct ContinuePage/);
  const pageCode = pageSource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  assert.equal(/#[0-9a-fA-F]{3,8}/.test(pageCode), false, 'ContinuePage 不得散写十六进制颜色');
  assert.equal(/Color\.(?!Transparent)[A-Z]/.test(pageCode), false, 'ContinuePage 不得散写 Color 枚举');
  assert.doesNotMatch(pageCode, /hilog|hiAppEvent|console\./);
  assert.doesNotMatch(pageCode, /preferences|writeFile|createNote|saveNote/);
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions.sort(), ['FILE_ACCESS_PERSIST', 'INTERNET']);
});

test('76.6 Index 方法契约：开页不触发保存 / 重载、晚回按代次丢弃、打开旧笔记走既有链路', () => {
  const open = methodBody(indexSource, 'private openContinueWorkspace(): void {');
  assert.doesNotMatch(open, /flushWorkspaceSaves|flushSimplePreviewChanges/);
  assert.doesNotMatch(open, /readAndPush|readRightAndPush/);
  assert.match(open, /this\.topView = 'continue';/);
  assert.match(open, /loadContinueWorkspace\(false\)/);
  assert.match(open, /loadContinueTodo\(\)/);
  const load = methodBody(indexSource, 'private async loadContinueWorkspace(keepOld: boolean): Promise<void> {');
  assert.match(load, /ContinueWorkspaceService\.loadFor/);
  assert.match(load, /generation !== this\.continueGeneration \|\| vaultId !== this\.currentVaultId/);
  assert.doesNotMatch(load, /flushWorkspaceSaves/);
  const openNote = methodBody(indexSource, 'private openContinueNote(relPath: string): void {');
  assert.match(openNote, /\.stat\(relPath\)/);
  assert.match(openNote, /this\.topView = 'note';/);
  assert.match(openNote, /this\.onSelectFile\(relPath, this\.activePane, true\);/);
  assert.doesNotMatch(openNote, /saveNote|writeFile|createNote|record\(/);
  const pick = methodBody(indexSource, 'private pickOlderFromContinue(): void {');
  assert.match(pick, /ContinueWorkspaceLogic\.pickOld\(this\.continueCandidates, Math\.random\(\)\)/);
  assert.match(pick, /this\.openContinueNote\(picked\)/);
  const todo = methodBody(indexSource, 'private async loadContinueTodo(): Promise<void> {');
  assert.match(todo, /scanTodoFor\(VaultRegistry\.get\(\), vaultId\)/);
  assert.doesNotMatch(todo, /parseTodo|readText|preferences/);
  assert.match(methodBody(indexSource, 'private leaveSecondaryView(): void {'),
    /this\.topView === 'continue'\) \{\s*this\.returnFromContinue\(\);/);
  const pageShow = methodBody(indexSource, 'onPageShow(): void {');
  assert.match(pageShow, /this\.topView === 'continue'[\s\S]*?loadContinueWorkspace\(true\)/);
  const registry = methodBody(indexSource, 'private refreshFromRegistry(): void {');
  assert.match(registry, /this\.continueGeneration\+\+;[\s\S]*?this\.topView === 'continue'[\s\S]*?loadContinueWorkspace\(false\)/);
});

test('76.2/76.3 最近编辑非打开记录、收藏只读、稍后再看接线与清理钩子', () => {
  const serviceCode = serviceSource.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  assert.doesNotMatch(serviceCode, /RecentOpenStore|recentOpen|readText|writeFile|hilog|hiAppEvent/);
  assert.match(serviceSource, /access\.snapshotReport\(\)/);
  assert.match(serviceSource, /access\.allNotes\(\)/);
  assert.match(serviceSource, /access\.stat\(/);
  assert.match(serviceSource, /laterStore\.prune\(vaultId, validPaths\)/);
  assert.match(serviceSource, /favoriteStore\.load\(vaultId\)/);
  // 菜单项：收藏之后、复制之前，动态 label 与门禁
  assert.match(paneMenuSource, /@Prop paneLater: boolean = false;/);
  assert.match(paneMenuSource, /this\.paneLater \? '移出稍后再看' : '稍后再看', this\.laterEnabled/);
  assert.match(workspaceMenuSource, /@Prop activeLater: boolean = false;/);
  assert.match(workspaceMenuSource, /this\.activeLater \? '移出稍后再看' : '稍后再看', this\.laterEnabled/);
  const paneFavAt = paneMenuSource.indexOf("this.PaneMoreMenuItem('favorite'");
  const paneLaterAt = paneMenuSource.indexOf("this.PaneMoreMenuItem('later'");
  const paneCopyAt = paneMenuSource.indexOf("this.PaneMoreMenuItem('copyNote'");
  assert.ok(paneFavAt >= 0 && paneLaterAt > paneFavAt && paneCopyAt > paneLaterAt);
  // Index 接线与持久清理钩子
  assert.match(indexSource, /paneLater: this\.isLaterNote\(this\.paneFilePath\(pane\)\)/);
  assert.match(indexSource, /onToggleLater: \(\): void => \{ this\.toggleLaterNote\(this\.paneFilePath\(pane\)\); \},/);
  assert.match(indexSource, /activeLater: this\.isLaterNote\(this\.activeFilePath\(\)\)/);
  assert.match(indexSource, /onToggleLater: \(\): void => \{ this\.toggleLaterNote\(this\.activeFilePath\(\)\); \},/);
  const rename = methodBody(indexSource, 'private async doRenamePath(relPath: string, isDir: boolean, newName: string): Promise<void> {');
  assert.match(rename, /ContinueLaterStore\)\.retarget\(this\.currentVaultId, relPath, mutation\.path, isDir\)/);
  const move = methodBody(indexSource, 'private async doMovePath(relPath: string, isDir: boolean, destDir: string): Promise<string> {');
  assert.match(move, /ContinueLaterStore\)\.retarget\(this\.currentVaultId, relPath, mutation\.path, isDir\)/);
  const trash = methodBody(indexSource, 'private async doTrashFile(relPath: string): Promise<void> {');
  assert.match(trash, /ContinueLaterStore\)\.removeForPath\(this\.currentVaultId, relPath, trashedIsDir\)/);
  const purge = methodBody(indexSource, 'private async doPurgeFromTrash(relPath: string): Promise<void> {');
  assert.match(purge, /ContinueLaterStore\)\.removeForPath\(this\.currentVaultId, relPath, true\)/);
  const empty = methodBody(indexSource, 'private async doEmptyTrash(relPaths: string[]): Promise<void> {');
  assert.match(empty, /ContinueLaterStore\)\.removePaths\(this\.currentVaultId, outcome\.succeeded\)/);
});

test('76.6 新增文件无内容日志 / 无新依赖 / 无待办解析复制', () => {
  for (const source of [logicSource, storeSource, serviceSource]) {
    const code = source.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
    assert.doesNotMatch(code, /hilog|hiAppEvent|console\.(log|info|warn|error)/);
  }
  assert.doesNotMatch(logicSource, /@kit\//);
  assert.doesNotMatch(serviceSource, /parseTodoTasks|TodoTask/);
});
