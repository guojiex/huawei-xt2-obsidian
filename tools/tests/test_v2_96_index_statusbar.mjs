/**
 * v2.96：Index 底部状态栏 UI 下沉。
 * 只锁定组件边界、父级接线与等价展示；README/构建/设备验收不在本测试内。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const read = (path) => readFileSync(fileURLToPath(new URL(`../../${path}`, import.meta.url)), 'utf8');
const index = read('entry/src/main/ets/pages/Index.ets');
const status = read('entry/src/main/ets/components/WorkspaceStatusBar.ets');

function workspaceContent() {
  const start = index.indexOf('  NoteWorkspaceContent() {');
  const end = index.indexOf('\n  @Builder', start + 10);
  assert.ok(start >= 0 && end > start, 'missing NoteWorkspaceContent builder');
  return index.slice(start, end);
}

test('v2.96 status bar is a passive component with seven props and one callback', () => {
  assert.match(status, /@Component\s+export struct WorkspaceStatusBar\s*\{/);
  const props = [...status.matchAll(/^\s*@Prop\s+(\w+)\s*:/gm)].map((match) => match[1]);
  assert.deepEqual(props, [
    'saveFeedbackMounted', 'saveFeedbackOpacity', 'lintCount', 'lintLabel', 'lintA11y',
    'charCountText', 'offsetY',
  ]);
  assert.match(status, /^\s*onOpenLint:\s*\(\) => void\s*=\s*\(\): void => \{\};/m);
  assert.equal([...status.matchAll(/^\s*@Builder\s*$/gm)].length, 2);
  assert.ok(!/@(State|Link|Provide|Consume|ObjectLink|Watch|StorageProp|StorageLink)\b/.test(status));
  assert.ok(!/\b(EditorBridge|VaultRegistry|VaultAccess|NoteService|AtomicFile|fileIo|persist|save)\w*\(/.test(status));
  assert.ok(!/from ['"](@kit|@ohos|\.\.\/(model|git)\/)/.test(status));
});

test('v2.96 Index mounts the status bar once and removes the three local builders', () => {
  assert.ok(index.includes("import { WorkspaceStatusBar } from '../components/WorkspaceStatusBar';"));
  assert.equal((index.match(/\bWorkspaceStatusBar\(\{/g) ?? []).length, 1);
  assert.ok(!/\bStatusbar\(\)\s*\{/.test(index), 'old Statusbar builder must be removed');
  assert.ok(!/\bNoteLintStatus\(\)\s*\{/.test(index), 'old NoteLintStatus builder must be removed');
  assert.ok(!/\bSaveFeedback\(\)\s*\{/.test(index), 'old SaveFeedback builder must be removed');
  assert.ok(!index.includes('this.Statusbar()'));
  assert.ok(!index.includes('this.NoteLintStatus()'));
  assert.ok(!index.includes('this.SaveFeedback()'));
});

test('v2.96 parent still owns the state and passes current values to its status bar', () => {
  const workspace = workspaceContent();
  assert.ok(workspace.includes('WorkspaceStatusBar({'));
  for (const wiring of [
    'saveFeedbackMounted: this.saveFeedbackMounted,',
    'saveFeedbackOpacity: this.saveFeedbackOpacity,',
    'lintCount: this.activeLintCount(),',
    'lintLabel: this.activeLintLabel(),',
    'lintA11y: this.activeLintA11y(),',
    "charCountText: (this.activePane === 'right' ? this.rightEditorLen : Math.max(0, this.editorLen)).toString() + ' 字',",
    'offsetY: this.navClearanceVp(),',
    "this.openNoteLintDialog(this.activePane === 'right' ? 'right' : 'left');",
  ]) assert.ok(workspace.includes(wiring), `missing status bar wiring: ${wiring}`);
  assert.ok(index.includes('@State saveFeedbackMounted: boolean = false;'));
  assert.ok(index.includes('@State saveFeedbackOpacity: number = 0;'));
  assert.ok(index.includes('private activeLintCount(): number'));
  assert.ok(index.includes('private activeLintLabel(): string'));
  assert.ok(index.includes('private activeLintA11y(): string'));
  assert.ok(index.includes('openNoteLintDialog(pane: string): void'));
  assert.ok(index.includes('private navClearanceVp(): number'));
  assert.ok(index.includes("@StorageProp('navIndicatorHeightPx')"));
  assert.ok(index.includes('px2vp(Math.max(0, this.navIndicatorHeightPx))'));
});

test('v2.96 bottom row keeps the original visual order and token styles', () => {
  const build = status.slice(status.indexOf('  build() {'));
  const order = ['this.SaveFeedback()', 'Blank()', 'this.NoteLintStatus()', 'Text(this.charCountText)']
    .map((item) => build.indexOf(item));
  assert.ok(order.every((position) => position >= 0));
  assert.deepEqual([...order].sort((left, right) => left - right), order);
  for (const style of [
    '.width(\'100%\')\n    .height(Size.statusbarH)',
    '.padding({ left: Space.s3, right: Space.s3 })',
    '.alignItems(VerticalAlign.Center)',
    '.border({ width: { top: 1 }, color: $r(\'app.color.line\') })',
    '.backgroundColor($r(\'app.color.bg_card\'))',
    '.offset({ y: this.offsetY })',
  ]) assert.ok(build.includes(style), `status bar style changed: ${style}`);
  assert.ok(build.includes('.fontSize(FontSize.caption)'));
  assert.ok(build.includes('.fontColor($r(\'app.color.text_tertiary\'))'));
  assert.ok(build.includes('.textOverflow({ overflow: TextOverflow.Ellipsis })'));
});

test('v2.96 save feedback remains conditional and non-interactive', () => {
  const saved = status.slice(status.indexOf('  SaveFeedback() {'), status.indexOf('  build() {'));
  assert.ok(saved.includes('if (this.saveFeedbackMounted)'));
  assert.ok(saved.includes('Row({ space: Space.s2 })'));
  assert.ok(saved.includes('.width(Space.s2)\n          .height(Space.s2)'));
  assert.ok(saved.includes('.borderRadius(Radius.full)'));
  assert.ok(saved.includes(".backgroundColor($r('app.color.success'))"));
  assert.ok(saved.includes("Text('更改已保存在本地')"));
  assert.ok(saved.includes('.opacity(this.saveFeedbackOpacity)'));
  assert.ok(saved.includes('.animation({ curve: Motion.springStandard })'));
  assert.ok(saved.includes('.hitTestBehavior(HitTestMode.None)'));
});

test('v2.96 lint status keeps hidden, clean and warning states with guarded opening', () => {
  const lint = status.slice(status.indexOf('  NoteLintStatus() {'), status.indexOf('  SaveFeedback() {'));
  assert.ok(lint.includes('if (this.lintCount >= 0)'));
  assert.ok(lint.includes('Text(this.lintLabel)'));
  assert.ok(lint.includes(".fontColor(this.lintCount === 0 ? $r('app.color.text_tertiary') : $r('app.color.warning'))"));
  assert.ok(lint.includes('.maxLines(1)\n          .textOverflow({ overflow: TextOverflow.Ellipsis })'));
  assert.ok(lint.includes('.height(Size.statusbarH)'));
  assert.ok(lint.includes('.padding({ left: Space.s2, right: Space.s2 })'));
  assert.ok(lint.includes('.margin({ right: Space.s2 })'));
  assert.ok(lint.includes('.accessibilityGroup(true)'));
  assert.ok(lint.includes('.accessibilityText(this.lintA11y)'));
  assert.ok(lint.includes('if (this.lintCount > 0) {\n          this.onOpenLint();\n        }'));
  assert.ok(!lint.includes('openNoteLintDialog'));
});
