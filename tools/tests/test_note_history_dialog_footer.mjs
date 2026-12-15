import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

// v2.59 回归锁（用户 m00001：单屏版本历史「保存当前版本」按钮被拉成一长条）。
//
// 根因：UtilityDialogAction 内 Text 带 .layoutWeight(singleScreen ? 1 : 0)，
// 而 layoutWeight 只在父容器主轴（Row=横向）参与剩余空间分配。列表态页脚原先把
// 唯一按钮直挂 Column（主轴纵向），layoutWeight 对横向宽度无效，按钮反被 Column
// 交叉轴 stretch 拉成弹窗全宽。修复是给按钮套一个 width('100%') 的 Row 宿主，
// 与全仓其余弹窗页脚（NoteDialogs / VaultDialogs / GitSyncDialog 等）同范式。
//
// 本文件为源级结构契约：不编译 ArkUI，只锁定 DialogFooter 两个分支的宿主层级，
// 防止列表态回退成 Column 直挂，同时防止预览态三按钮行被误改。

const source = readSourceFile(new URL(
  '../../entry/src/main/ets/components/NoteHistoryDialog.ets',
  import.meta.url
));

function dialogFooterBody() {
  const start = source.indexOf('DialogFooter()');
  assert.notEqual(start, -1, 'DialogFooter builder must exist');
  const braceStart = source.indexOf('{', start);
  let depth = 0;
  for (let i = braceStart; i < source.length; i += 1) {
    const ch = source[i];
    if (ch === '{') {
      depth += 1;
    } else if (ch === '}') {
      depth -= 1;
      if (depth === 0) {
        return source.slice(braceStart + 1, i);
      }
    }
  }
  throw new Error('DialogFooter body not closed');
}

const footer = dialogFooterBody();
const branchSplit = footer.indexOf('} else {');
assert.notEqual(branchSplit, -1, 'DialogFooter must keep the preview/list if-else split');
const previewBranch = footer.slice(0, branchSplit);
const listBranch = footer.slice(branchSplit + '} else {'.length);

test('list-state save action is hosted by a full-width Row, not directly by the Column', () => {
  const saveMarker = "() => '保存当前版本'";
  const saveIdx = listBranch.indexOf(saveMarker);
  assert.notEqual(saveIdx, -1, 'list branch must render the 保存当前版本 action');
  const head = listBranch.slice(0, saveIdx);
  // 从外到内的结构必须是 Column → Row → UtilityDialogAction：
  // 按钮与最近的容器声明之间只允许出现 Row，不允许直接落在 Column 里。
  const lastColumn = head.lastIndexOf('Column(');
  const lastRow = head.lastIndexOf('Row(');
  assert.ok(lastRow > lastColumn,
    '保存当前版本 must be wrapped by a Row inside the outer Column (Column-direct child stretches to full width)');
  assert.match(head.slice(lastRow), /Row\(\{ space: Space\.s2 \}\)/);
  // 修饰链在动作调用闭合之后，对整个 list 分支断言（该分支只有这一个 Row）。
  assert.match(listBranch,
    /Row\(\{ space: Space\.s2 \}\)[\s\S]*?\.width\('100%'\)\s*\.justifyContent\(FlexAlign\.Center\)/);
  // 回调与动作语义不变：仍是 brand 按钮、点击走 saveCurrent。
  assert.match(listBranch, /UtilityDialogAction\(UIUtils\.makeBinding<string>\(\(\) => '保存当前版本'\), 'brand'/);
  assert.match(listBranch, /this\.saveCurrent\(\);/);
  // 说明文案保留在 Row 外层（Column 直接子项），全宽居中。
  assert.match(listBranch, /Text\('按保存留档；恢复前会自动保存当前内容，可再次恢复回来。'\)/);
  assert.match(listBranch, /\.textAlign\(TextAlign\.Center\)/);
});

test('preview-state three-action Row keeps equal split and responsive justification', () => {
  assert.match(previewBranch, /Row\(\{ space: Space\.s2 \}\) \{/);
  for (const label of ['返回列表', '删除此版本', '恢复此版本']) {
    assert.match(previewBranch, new RegExp(`\\(\\) => '${label}'`), `preview branch must keep ${label}`);
  }
  assert.match(previewBranch, /\.justifyContent\(this\.singleScreen \? FlexAlign\.SpaceBetween : FlexAlign\.End\)/);
  // 三个按钮都保留 singleScreen 透传（layoutWeight 等分契约在 UtilityDialogAction 内部）。
  assert.equal((previewBranch.match(/this\.singleScreen, UIUtils\.makeBinding<boolean>/g) ?? []).length, 3);
});

test('footer contains exactly four utility actions and no stray footer containers', () => {
  assert.equal((footer.match(/UtilityDialogAction\(/g) ?? []).length, 4,
    'three preview actions + one list action, no count drift');
  assert.equal((footer.match(/^\s*Column\(/gm) ?? []).length, 1,
    'only the list-state outer Column may exist in the footer');
  assert.equal((footer.match(/^\s*Row\(/gm) ?? []).length, 2,
    'one Row per branch (preview three-action row + list single-action row)');
});
