/**
 * v2.99：Index 空栏展示树下沉为 WorkspaceEmptyPane。
 * 锁定被动 UI 边界、展示契约与数据 / 焦点归属；真实设备观感不在本测试内。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const read = (path) => readFileSync(fileURLToPath(new URL(`../../${path}`, import.meta.url)), 'utf8')
  .replace(/\r\n/g, '\n');
const index = read('entry/src/main/ets/pages/Index.ets');
const emptyPane = read('entry/src/main/ets/components/WorkspaceEmptyPane.ets');

function block(source, startMarker) {
  const start = source.indexOf(startMarker);
  assert.ok(start >= 0, `missing source block: ${startMarker}`);
  return source.slice(start);
}

test('v2.99 empty pane is a passive component with nine props and four callbacks', () => {
  assert.match(emptyPane, /@Component\s+export struct WorkspaceEmptyPane\s*\{/);
  const props = [...emptyPane.matchAll(/^\s*@Prop\s+(\w+)\s*:/gm)].map((match) => match[1]);
  assert.deepEqual(props, [
    'pane', 'noteCount', 'singleScreen', 'titleSize', 'topInset', 'active',
    'lastClosedPath', 'recentPaths', 'otherPanePath'
  ]);
  for (const pattern of [
    /^\s*onActivate:\s*\(\) => void\s*=\s*\(\): void => \{\};/m,
    /^\s*onNewNote:\s*\(\) => void\s*=\s*\(\): void => \{\};/m,
    /^\s*onOpenPath:\s*\(path: string\) => void\s*=\s*\(path: string\): void => \{\};/m,
    /^\s*onFocusRequest:\s*\(focusId: string\) => void\s*=\s*\(focusId: string\): void => \{\};/m
  ]) assert.match(emptyPane, pattern);
  assert.ok(!/@State\b/.test(emptyPane), 'empty pane must remain stateless');
  assert.ok(!/\bthis\.(setActivePane|openCreateNoteDialog|onSelectFile|consumeEmptyPaneFocus)\(/.test(emptyPane),
    'Index actions must stay behind callbacks');
  assert.ok(!/\b(FocusRequest|currentVaultNoteCount|paneRecentPaths|pendingEmptyPaneFocus)\b/.test(emptyPane));
  assert.ok(!/from ['"](@kit|@ohos|\.\.\/(model|git|pages)\/)/.test(emptyPane));
});

test('v2.99 Index removes the old builders and has one thin adapter with all parent-owned values', () => {
  assert.ok(index.includes("import { WorkspaceEmptyPane } from '../components/WorkspaceEmptyPane';"));
  assert.equal(index.split('WorkspaceEmptyPane({').length - 1, 1);
  assert.equal(index.split('this.EmptyPane(').length - 1, 3);
  assert.ok(!/^\s{2}(EmptyPaneAction|EmptyPaneRecentNote)\(/m.test(index));
  const adapter = index.slice(index.indexOf('  EmptyPane(pane: string) {'),
    index.indexOf('  /** 57.7：导航条避让高度'));
  for (const expected of [
    'pane: pane,',
    'noteCount: this.currentVaultNoteCount,',
    'singleScreen: this.isSingleScreenLayout(),',
    'titleSize: this.paneEmptyTitleSize(pane),',
    'topInset: Math.min(this.windowHeightVp * Size.paneEmptyTopRatio, Size.paneEmptyTopMax),',
    'active: this.activePane === pane,',
    'lastClosedPath: this.paneLastClosedPath(pane),',
    'recentPaths: this.paneRecentPaths(pane),',
    "otherPanePath: pane === 'right' ? this.currentFilePath : this.rightFilePath,",
    'onActivate: (): void => { this.setActivePane(pane, true); },',
    'this.openCreateNoteDialog(\'\', pane);',
    'onOpenPath: (path: string): void => { this.onSelectFile(path, pane, true); },',
    'onFocusRequest: (focusId: string): void => { this.consumeEmptyPaneFocus(pane, focusId); }'
  ]) assert.ok(adapter.includes(expected), `adapter changed: ${expected}`);
  for (const declaration of [
    'private paneLastClosedPath(pane: string): string {',
    'private paneEmptyTitleSize(pane: string): number {',
    'private paneRecentPaths(pane: string): string[] {',
    'private emptyPaneFocusId(pane: string): string {',
    'private consumeEmptyPaneFocus(pane: string, focusId: string): void {'
  ]) assert.ok(index.includes(declaration), `Index lost ownership: ${declaration}`);
  assert.ok(index.includes("import { imageToolbarItemWidth } from '../common/WorkspaceUi';"));
  assert.ok(!index.includes('paneEmptyPunctHang('));
  assert.ok(emptyPane.includes("import { paneEmptyPunctHang } from '../common/WorkspaceUi';"));
});

test('v2.99 empty pane keeps its visual tree and tokens', () => {
  const build = block(emptyPane, '  build() {');
  for (const expected of [
    "Text('曜石笔记')",
    '.letterSpacing(Size.paneEmptyBrandTracking)',
    '.offset({ x: Size.paneEmptyBrandTracking / 2 })',
    "Span(this.noteCount === 0 ? '空白，是最好的开始' : '把空间，留给思考')",
    "Span('。').letterSpacing(paneEmptyPunctHang(this.titleSize))",
    '.fontSize(this.titleSize)',
    '.fontWeight(Size.paneEmptyTitleWeight)',
    "Span('这个库还没有笔记。新建第一篇，开始写作')",
    "Span(this.singleScreen",
    "? '从文件列表选一篇笔记，或新建一篇' : '从文件列表选一篇，或拖到这一栏打开')",
    '.constraintSize({ maxWidth: Size.paneEmptyMaxW })',
    '.padding({\n        left: Space.s4,\n        right: Space.s4,\n        top: this.topInset,\n        bottom: Space.s8\n      })',
    '.scrollBar(BarState.Off)',
    '.edgeEffect(EdgeEffect.Spring)',
    ".backgroundColor($r('app.color.bg_card'))",
    '.onClick((): void => { this.onActivate(); })'
  ]) assert.ok(build.includes(expected), `empty pane visual changed: ${expected}`);
});

test('v2.99 all three actions route through callbacks and retain focus gates', () => {
  const action = block(emptyPane, '  EmptyPaneAction(focusId: string)');
  for (const expected of [
    "Icon('plus', Space.s4, $r('app.color.on_brand'))",
    "Text('新建笔记')",
    '.height(Size.touch)',
    '.borderRadius(Radius.full)',
    ".backgroundColor($r('app.color.brand'))",
    '.focusable(true)',
    '.id(focusId)',
    'focusId.length > 0',
    'this.onFocusRequest(focusId);',
    'this.onNewNote();',
    ".accessibilityText('新建笔记')"
  ]) assert.ok(action.includes(expected), `new-note action changed: ${expected}`);

  const recent = block(emptyPane, '  EmptyPaneRecentNote(path: string)');
  for (const expected of [
    "Icon('note', Space.s5, $r('app.color.text_tertiary'))",
    'Text(noteDisplayNameOfPath(path))',
    "path === this.otherPanePath ? ' · 另一栏已打开' : ''",
    '.height(Size.paneEmptyRecentRowH)',
    '.borderRadius(Radius.control)',
    '.onClick((): void => { this.onOpenPath(path); })',
    ".accessibilityText(noteDisplayNameOfPath(path) + '，' + noteFolderForPath(path) +",
    "path === this.otherPanePath ? '，另一栏已打开' : ''"
  ]) assert.ok(recent.includes(expected), `recent-note row changed: ${expected}`);

  for (const expected of [
    "this.EmptyPaneAction('pane-empty-new-' + this.pane)",
    'this.lastClosedPath.length > 0',
    ".id('pane-empty-reopen-' + this.pane)",
    "this.onFocusRequest('pane-empty-reopen-' + this.pane);",
    '.onClick((): void => { this.onOpenPath(this.lastClosedPath); })',
    "Text('最近打开')",
    'this.noteCount > 0 && this.recentPaths.length > 0',
    'ForEach(this.recentPaths, (path: string): void => {',
    'this.EmptyPaneRecentNote(path)',
    '}, (path: string): string => path)'
  ]) assert.ok(emptyPane.includes(expected), `empty-pane branch changed: ${expected}`);

  assert.match(emptyPane, /\.accessibilityText\(\(this\.pane === 'right' \? '右栏' : '左栏'\) \+\s*\(this\.active \? '已选择' : '未选择'\) \+ '，未打开笔记'\)/);
});
