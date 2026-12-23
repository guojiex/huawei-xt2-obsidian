/**
 * v2.97：Index 撤销条展示下沉为 WorkspaceUndoBar。
 * 锁定被动 UI 边界、两处挂载与既有撤销链的归属；真实设备观感不在本测试内。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const read = (path) => readFileSync(fileURLToPath(new URL(`../../${path}`, import.meta.url)), 'utf8')
  .replace(/\r\n/g, '\n');
const index = read('entry/src/main/ets/pages/Index.ets');
const undo = read('entry/src/main/ets/components/WorkspaceUndoBar.ets');

function componentBuild() {
  const start = undo.indexOf('  build() {');
  assert.ok(start >= 0, 'missing WorkspaceUndoBar build');
  return undo.slice(start);
}

test('v2.97 undo bar is a passive component with three props and two callbacks', () => {
  assert.match(undo, /@Component\s+export struct WorkspaceUndoBar\s*\{/);
  const props = [...undo.matchAll(/^\s*@Prop\s+(\w+)\s*:/gm)].map((match) => match[1]);
  assert.deepEqual(props, ['message', 'tableUndoAvailable', 'trashUndoAvailable']);
  assert.match(undo, /^\s*onUndoTableEdit:\s*\(\) => void\s*=\s*\(\): void => \{\};/m);
  assert.match(undo, /^\s*onUndoTrashRestore:\s*\(\) => void\s*=\s*\(\): void => \{\};/m);
  assert.ok(!/^\s*@(State|Builder|Link|Provide|Consume|ObjectLink|Watch|StorageProp|StorageLink)\b/m.test(undo));
  assert.ok(!/\b(UndoSnap|undoSnap|undoTimer|setTimeout|clearTimeout|TrashService|VaultRegistry|AtomicFile)\b/.test(undo));
  assert.ok(!/from ['"](@kit|@ohos|\.\.\/(model|git|pages)\/)/.test(undo));
});

test('v2.97 Index removes the old undo builder and has exactly two passive mounts', () => {
  assert.ok(index.includes("import { WorkspaceUndoBar } from '../components/WorkspaceUndoBar';"));
  assert.equal((index.match(/\bWorkspaceUndoBar\(\{/g) ?? []).length, 2);
  assert.ok(!/\bUndoBar\(\)\s*\{/.test(index), 'old UndoBar builder must be removed');
  assert.ok(!index.includes('this.UndoBar()'));
  assert.ok(index.includes('if (this.undoVisible) {\n              WorkspaceUndoBar({'));
  assert.ok(index.includes('if (this.undoVisible && this.immersivePane.length === 0) {\n        WorkspaceUndoBar({'));
  for (const [key, expected] of [
    ['message', 'message: this.undoMsg,'],
    ['tableUndoAvailable', 'tableUndoAvailable: this.tableEditUndoState !== null,'],
    ['trashUndoAvailable', 'trashUndoAvailable: this.undoSnap !== null,'],
    ['onUndoTableEdit', 'onUndoTableEdit: (): void => { void this.undoTableEdit(); },'],
    ['onUndoTrashRestore', 'onUndoTrashRestore: (): void => { void this.undoTrashRestore(); }'],
  ]) {
    assert.equal(index.split(expected).length - 1, 2, `expected both mounts to pass ${key}`);
  }
});

test('v2.97 Index still owns undo state timing and both existing action chains', () => {
  for (const declaration of [
    '@State undoVisible: boolean = false;',
    "@State undoMsg: string = '';",
    'private undoSnap: UndoSnap | null = null;',
    'private tableEditUndoState: TableEditUndoState | null = null;',
    'private undoTimer: number = -1;',
    'private showUndo(msg: string, snap: UndoSnap | null): void {',
    'private hideUndo(): void {',
    'private async undoTrashRestore(): Promise<void> {',
    'private async undoTableEdit(): Promise<void> {',
  ]) assert.ok(index.includes(declaration), `missing Index undo ownership: ${declaration}`);
  assert.ok(index.includes('this.tableEditUndoState = null;'));
  assert.ok(index.includes('if (this.undoTimer !== -1) {\n      clearTimeout(this.undoTimer);'));
  assert.ok(index.includes('}, Motion.snack);'));
  assert.ok(!/\b(showUndo|hideUndo|undoTrashRestore|undoTableEdit)\b/.test(undo), 'undo behavior must stay in Index');
});

test('v2.97 undo bar keeps the snack visual tree and action token styles', () => {
  const build = componentBuild();
  assert.ok(build.includes('Row({ space: Space.s4 }) {'));
  assert.ok(build.includes('Text(this.message)'));
  for (const style of [
    '.fontSize(FontSize.body2)',
    ".fontColor($r('app.color.snack_text'))",
    ".fontColor($r('app.color.snack_action'))",
    '.fontWeight(FontWeight.Medium)',
    '.maxLines(1)',
    '.textOverflow({ overflow: TextOverflow.Ellipsis })',
    '.layoutWeight(1)',
    ".constraintSize({ maxWidth: '86%' })",
    '.padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })',
    '.borderRadius(Radius.snack)',
    ".backgroundColor($r('app.color.snack_bg'))",
    ".shadow({ radius: 30, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 10 })",
    '.margin({ bottom: Space.s6 })',
  ]) assert.ok(build.includes(style), `undo bar style changed: ${style}`);
  assert.equal((build.match(/Text\('撤销'\)/g) ?? []).length, 2);
});

test('v2.97 table undo keeps priority and both actions are gated by their parent flags', () => {
  const build = componentBuild();
  const tableBranch = build.indexOf('if (this.tableUndoAvailable) {');
  const trashBranch = build.indexOf('} else if (this.trashUndoAvailable) {');
  assert.ok(tableBranch >= 0 && trashBranch > tableBranch);
  assert.ok(build.indexOf('this.onUndoTableEdit();') > tableBranch);
  assert.ok(build.indexOf('this.onUndoTableEdit();') < trashBranch);
  assert.ok(build.indexOf('this.onUndoTrashRestore();') > trashBranch);
  assert.ok(!build.includes('this.undoTableEdit()'));
  assert.ok(!build.includes('this.undoTrashRestore()'));
});
