import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

function loadEts(relPath, globals = {}) {
  const source = readSourceFile(new URL('../../' + relPath, import.meta.url));
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} }, ...globals });
  vm.runInContext(code, context);
  return { exports: context.module.exports, source };
}

test('WorkspaceKeys：NUL 复合键与表格焦点 id 口径稳定', () => {
  const { exports: keys } = loadEts('entry/src/main/ets/common/WorkspaceKeys.ets');
  assert.equal(keys.staleSaveNoticeKey('v1', 'a/b.md'), 'v1\u0000a/b.md');
  assert.equal(keys.tableGridCellFocusId('left', 3, 4), 'table-grid-left-3-4');
  assert.equal(keys.tableGridCellFocusId('right', 0, 0), 'table-grid-right-0-0');
});

test('WorkspaceUi：胶囊宽度满足触控下限，句号悬挂为负字距且只依赖 token', () => {
  // 完整 Tokens.ets 依赖 curves 等真机全局，无法整文件进 vm；这里只注入被消费的三个
  // token 类，取值与 Tokens.ets 当前定义一致（FontSize.caption=12、Size.touch=48、
  // Space.s2=8、Size.paneEmptyPunctHangRatio=0.55）。
  const FontSize = { caption: 12 };
  const Size = { touch: 48, paneEmptyPunctHangRatio: 0.55 };
  const Space = { s2: 8 };
  const { exports: ui, source } = loadEts('entry/src/main/ets/common/WorkspaceUi.ets', {
    FontSize, Size, Space
  });
  // 短标签也不低于 48 触控高。
  assert.equal(ui.imageToolbarItemWidth(''), 48);
  assert.ok(ui.imageToolbarItemWidth('很长的标签名') >= 48);
  // 悬挂值 = -字号 × 0.55，比例来自 Size.paneEmptyPunctHangRatio。
  assert.equal(ui.paneEmptyPunctHang(20), -11);
  assert.ok(!source.includes('this.'), '纯函数模块不得出现 this');
});

test('源级：Index 四个私有几何/键方法已删除，改为消费 common 模块', () => {
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  for (const removed of [
    'private staleSaveNoticeKey(',
    'private tableGridCellFocusId(',
    'private paneEmptyPunctHang(',
    'private imageToolbarItemWidth('
  ]) {
    assert.ok(!indexSource.includes(removed), 'Index 残留已外移方法：' + removed);
  }
  assert.match(indexSource, /from '\.\.\/common\/WorkspaceKeys'/);
  assert.match(indexSource, /from '\.\.\/common\/WorkspaceUi'/);
  // 字段名（数组）不受影响，仍保留。
  assert.ok(indexSource.includes('staleSaveNoticeKeys'));
});
