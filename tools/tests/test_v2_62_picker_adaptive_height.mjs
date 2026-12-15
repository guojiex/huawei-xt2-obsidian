import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v2.62：新建/移动对话框内联目录选择器高度自适应（backlog 行 52）。
// 纯源级契约断言（零 VM 依赖）：锁定显式内容高度 + maxHeight 双保险形态与 token 引用，
// 防止回退为固定 160vp 框体（项少留白）与裸数值散写（硬约束 17）。
const dialogSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/NoteDialogs.ets', import.meta.url));
const tokensSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));

function countMatches(source, pattern) {
  return (source.match(pattern) || []).length;
}

test('Tokens.ets defines the picker height cap and row gap tokens with unchanged values', () => {
  assert.match(tokensSource, /static readonly dialogPickerMaxH: number = 160;/);
  assert.match(tokensSource, /static readonly dialogPickerRowGap: number = 2;/);
});

test('both dialog structs own a pickerHeight() with the content-height formula', () => {
  // 两个 struct（CreateNoteDialog / MovePathDialog）各一份同构方法
  assert.equal(countMatches(dialogSource, /private pickerHeight\(\): number \{/g), 2);
  const methodBodies = dialogSource.match(/private pickerHeight\(\): number \{[\s\S]*?\n  \}/g) || [];
  assert.equal(methodBodies.length, 2);
  for (const body of methodBodies) {
    assert.match(body, /const rowCount: number = this\.dirs\.length \+ 1;/);
    assert.match(body, /const contentH: number = rowCount \* Size\.touch \+ \(rowCount - 1\) \* Size\.dialogPickerRowGap \+ Space\.s1 \* 2;/);
    assert.match(body, /return Math\.min\(contentH, Size\.dialogPickerMaxH\);/);
  }
});

test('both inline pickers use adaptive height with token cap and token row gap', () => {
  assert.equal(countMatches(dialogSource, /Column\(\{ space: Size\.dialogPickerRowGap \}\)/g), 2);
  assert.equal(countMatches(dialogSource, /\.height\(this\.pickerHeight\(\)\)/g), 2);
  assert.equal(countMatches(dialogSource, /\.constraintSize\(\{ maxHeight: Size\.dialogPickerMaxH \}\)/g), 2);
});

test('no bare 160 cap or bare space:2 remains in the dialog source', () => {
  assert.doesNotMatch(dialogSource, /maxHeight: 160/);
  assert.doesNotMatch(dialogSource, /Column\(\{ space: 2 \}\)/);
});

test('picker structural contracts are preserved (spring edge effect, root rows, shell count)', () => {
  // 两处 Spring 边缘效果保留（内部滚手感不变）
  assert.equal(countMatches(dialogSource, /\.edgeEffect\(EdgeEffect\.Spring\)/g), 2);
  // 根目录行文案两态保留
  assert.match(dialogSource, /this\.DirItem\('', '根目录'\)/);
  assert.match(dialogSource, /this\.DirItem\('', '根目录（库顶层）'\)/);
  // UtilityDialogShell 用法计数不回退（test_utility_dialog_shell 锁定 6/6，这里交叉守一道）
  assert.equal(countMatches(dialogSource, /UtilityDialogShell\(/g), 6);
  // 读屏展开/收起契约保留
  assert.equal(countMatches(dialogSource, /，已展开' : '，已收起'\)/g), 2);
});
