import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';

const indexSource = fs.readFileSync(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
const topbarSource = fs.readFileSync(new URL('../../entry/src/main/ets/components/WorkspaceTopBarButtons.ets', import.meta.url), 'utf8')
  .replace(/\r\n/g, '\n');
const iconSource = fs.readFileSync(new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url), 'utf8');
const apiNotes = fs.readFileSync(new URL('../../docs/harmonyos/api_notes.md', import.meta.url), 'utf8');
const buttonStart = topbarSource.indexOf('  FocusModeButton() {');
const buttonEnd = topbarSource.indexOf('\n  @Builder', buttonStart);
assert.ok(buttonStart >= 0 && buttonEnd > buttonStart, 'could not find FocusModeButton');
const focusButton = topbarSource.slice(buttonStart, buttonEnd);
const referenceToggleStart = indexSource.indexOf('  private toggleReference(): void {');
const referenceToggleEnd = indexSource.indexOf('\n  private isReferenceShown(): boolean {', referenceToggleStart);
assert.ok(referenceToggleStart >= 0 && referenceToggleEnd > referenceToggleStart,
  'could not find toggleReference');
const referenceToggle = indexSource.slice(referenceToggleStart, referenceToggleEnd);
const referenceButtonStart = topbarSource.indexOf('  ReferencePaneButton() {');
const referenceButtonEnd = topbarSource.indexOf('\n  build() {', referenceButtonStart);
assert.ok(referenceButtonStart >= 0 && referenceButtonEnd > referenceButtonStart,
  'could not find ReferencePaneButton');
const referenceButton = topbarSource.slice(referenceButtonStart, referenceButtonEnd);

test('native focus entry switches its custom icon, accessible name, hint and selected token', () => {
  // v1.48/W-01：图标名+色改 if/else 分支（全局 @Builder 按值实参首帧固化，L-7/Z2），断言同步新写法
  assert.match(focusButton,
    /if \(this\.focused\) \{\s*Icon\('columns', Space\.s5, \$r\('app\.color\.brand'\)\)\s*\} else \{\s*Icon\('focus', Space\.s5, \$r\('app\.color\.text_secondary'\)\)/);
  assert.match(focusButton, /this\.focused \? '退出专注模式' : '进入专注模式'/);
  assert.match(focusButton, /this\.focused \? '恢复目录和参考栏' : '隐藏目录和参考栏，聚焦当前笔记'/);
  assert.match(focusButton, /this\.focused \? \$r\('app\.color\.brand_bg'\) : Color\.Transparent/);
  assert.match(focusButton, /this\.onToggleFocus\(\)/);
});

test('custom icon is used and focus entry replaces split entry for an active two-pane layout', () => {
  assert.match(iconSource, /const P_EXIT_FOCUS: string = '[^']+'/);
  assert.match(iconSource, /name === 'exitFocus'[\s\S]*?return P_EXIT_FOCUS/);
  assert.doesNotMatch(focusButton, /sys\.symbol\./);
  assert.match(topbarSource, /if \(this\.canToggleFocus\) \{\s*this\.FocusModeButton\(\)\s*\} else if \(!this\.singleScreen\) \{\s*this\.ReferencePaneButton\(\)/);
  assert.match(indexSource, /WorkspaceLayoutButtons\(\{\s*canToggleFocus: this\.canToggleFocus\(\),\s*focused: this\.focused,\s*referenceShown: this\.isReferenceShown\(\),\s*singleScreen: this\.isSingleScreenLayout\(\),/);
  assert.match(indexSource, /private canToggleFocus\(\): boolean \{\s*if \(this\.focused\) \{\s*return true;/);
  assert.match(indexSource, /const bothPanesOpen: boolean = this\.currentFilePath\.length > 0 && this\.rightFilePath\.length > 0;/);
  assert.match(indexSource, /if \(this\.isSingleScreenLayout\(\) \|\| !bothPanesOpen\) \{\s*return false;/);
  assert.match(indexSource, /return this\.isReferenceShown\(\);/);
  assert.doesNotMatch(indexSource, /openProfessionalReferencePane/);
  assert.doesNotMatch(referenceToggle, /experienceMode|selectEditorExperience/);
  assert.doesNotMatch(referenceButton, /experienceMode|切换到专业/);
  assert.match(indexSource, /private isReferenceShown\(\): boolean \{\s*if \(!this\.referenceVisible \|\| this\.focused\)/);
});

test('focus preference restoration, explicit toggle, and its current API floor remain wired', () => {
  assert.match(indexSource, /this\.focused = session\.focused/);
  assert.match(indexSource, /private toggleFocus\(\): void \{\s*if \(!this\.focused && !this\.canToggleFocus\(\)\) \{\s*return;\s*\}\s*this\.focused = !this\.focused;\s*if \(!this\.focused\) \{\s*this\.focusNavigationOpen = false;\s*\}\s*this\.scheduleWorkspaceSessionSave\(\)/);
  assert.match(indexSource, /private onHamburger\(\): void \{[\s\S]*?if \(this\.focused\) \{\s*this\.focusNavigationOpen = !this\.focusNavigationOpen;\s*return;\s*\}/);
  assert.doesNotMatch(indexSource, /if \(this\.focused\) \{\s*this\.toggleFocus\(\)/);
  assert.match(apiNotes, /accessibilityText\(value: string\)` 与 `accessibilityTextHint\(value: string\)` 均自 API 12 起/);
});
