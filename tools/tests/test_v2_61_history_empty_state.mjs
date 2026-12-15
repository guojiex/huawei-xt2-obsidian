import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

// v2.61 版本历史空态契约（用户 m00001/m00044：空态不能只显示「还没有历史版本」，
// 要把当前版本作为可对照的只读行展示，并解释自动留档与手动留档）。
//
// 本文件为源级结构契约（同 test_note_history_dialog_footer.mjs 范式，不编译 ArkUI）：
// 1. 弹窗新增 loadCurrentWordCount 回调 prop，Index 侧用 countNonWhitespace 装配；
// 2. 空态渲染只读 CurrentVersionRow（当前版本/当前内容/字数 + line 描边），
//    行内无恢复图标、无 onClick、无障碍语义标注只读；
// 3. 空态旧字符串「还没有历史版本」移除，改为自动留档引导文案；
// 4. 有快照时的列表/预览/页脚路径不受影响（footer 锁由 v2.59 测试独立守住）。

const dialogSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/NoteHistoryDialog.ets',
  import.meta.url
));
const indexSource = readSourceFile(new URL(
  '../../entry/src/main/ets/pages/Index.ets',
  import.meta.url
));

/** 提取 `name(...) { ... }` 声明（@Builder/方法）的花括号体（含外层花括号）。 */
function extractBlock(source, marker) {
  const start = source.indexOf(marker);
  assert.notEqual(start, -1, marker + ' must exist');
  const braceStart = source.indexOf('{', start);
  let depth = 0;
  for (let i = braceStart; i < source.length; i += 1) {
    const ch = source[i];
    if (ch === '{') {
      depth += 1;
    } else if (ch === '}') {
      depth -= 1;
      if (depth === 0) {
        return source.slice(braceStart, i + 1);
      }
    }
  }
  throw new Error(marker + ' body not closed');
}

const currentRow = extractBlock(dialogSource, 'CurrentVersionRow()');
const dialogContent = extractBlock(dialogSource, 'DialogContent()');

test('dialog exposes a loadCurrentWordCount callback prop with explicit number type', () => {
  assert.match(dialogSource, /loadCurrentWordCount: \(\) => number = \(\): number => 0;/);
});

test('Index wires the callback to countNonWhitespace(noteHistoryCurrentContent())', () => {
  assert.match(indexSource,
    /loadCurrentWordCount: \(\): number => countNonWhitespace\(this\.noteHistoryCurrentContent\(\)\)/);
});

test('empty state renders the read-only current version row with token-only styling', () => {
  assert.match(currentRow, /Text\('当前版本'\)/);
  assert.match(currentRow, /Text\('当前内容'\)/);
  assert.match(currentRow, /this\.loadCurrentWordCount\(\) \+ ' 字'/);
  // 与 HistoryRow 同规格的胶囊 + 圆角，描边用既有 line token，零散写数值。
  assert.match(currentRow, /\.borderRadius\(Radius\.full\)/);
  assert.match(currentRow, /\.border\(\{ width: 1, color: \$r\('app\.color\.line'\) \}\)/);
  assert.match(currentRow, /\.backgroundColor\(\$r\('app\.color\.bg_secondary'\)\)/);
});

test('current version row is strictly read-only: no restore icon, no click, no preview action', () => {
  assert.doesNotMatch(currentRow, /Icon\(/, 'read-only row must not render any icon (no restore button)');
  assert.doesNotMatch(currentRow, /\.onClick\(/, 'read-only row must not be clickable');
  assert.doesNotMatch(currentRow, /openPreview|restore\(/, 'read-only row must not wire preview/restore');
  assert.match(currentRow, /\.accessibilityText\('当前版本，只读，暂无可恢复的历史快照'\)/);
});

test('empty branch drops the old placeholder and shows the auto-archive guidance', () => {
  const emptySplit = dialogContent.indexOf('this.entries.length === 0');
  assert.notEqual(emptySplit, -1, 'empty branch must remain keyed on entries.length === 0');
  const emptyBranch = dialogContent.slice(emptySplit);
  assert.doesNotMatch(emptyBranch, /还没有历史版本/, 'old empty placeholder must be removed');
  assert.match(emptyBranch, /this\.CurrentVersionRow\(\)/);
  assert.match(emptyBranch, /Text\('编辑保存后会自动留档；也可点下方「保存当前版本」立即留档。'\)/);
  assert.match(emptyBranch, /app\.color\.text_tertiary/);
});

test('list and preview branches and the footer action count stay untouched by the empty-state change', () => {
  // 列表 ForEach 与预览分支仍在 DialogContent 内。
  assert.match(dialogContent, /ForEach\(this\.entries, \(entry: NoteHistoryEntry\) =>/);
  assert.match(dialogContent, /this\.PreviewContent\(this\.entries\[this\.previewIndex\]\)/);
  // 页脚与 HistoryRow 未被空态改造波及：保存动作与预览三动作仍在。
  assert.match(dialogSource, /\(\) => '保存当前版本'/);
  assert.match(dialogSource, /\(\) => '恢复此版本'/);
  assert.match(dialogSource, /\(\) => '删除此版本'/);
  assert.match(dialogSource, /\(\) => '返回列表'/);
  // 文件头注释同步更新，不再宣称空态是「还没有历史版本」。
  assert.doesNotMatch(dialogSource, /空态「还没有历史版本」/);
});
