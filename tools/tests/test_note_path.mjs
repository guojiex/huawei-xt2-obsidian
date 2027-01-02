import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

// NotePath.ets 是零依赖纯函数模块：剥掉 import / 注释后在 vm 里直接装载。
const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const sourceUrl = new URL('../../entry/src/main/ets/common/NotePath.ets', import.meta.url);
const source = readSourceFile(sourceUrl);
const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
  loader: 'ts',
  format: 'cjs'
}).code;
const context = vm.createContext({ module: { exports: {} } });
vm.runInContext(code, context);
const { noteFileName, parentDirectoryOf, noteFolderForPath, imageFileExtension } =
  context.module.exports;

test('noteFileName：取最后一段，无分隔符返回原路径', () => {
  assert.equal(noteFileName('a/b/c.md'), 'c.md');
  assert.equal(noteFileName('root.md'), 'root.md');
  assert.equal(noteFileName('a/b/'), '');
});

test('parentDirectoryOf：父目录相对路径，无根时空串', () => {
  assert.equal(parentDirectoryOf('a/b/c.md'), 'a/b');
  assert.equal(parentDirectoryOf('c.md'), '');
  assert.equal(parentDirectoryOf('a/b'), 'a');
});

test('noteFolderForPath：无根统一「根目录」文案，其余同父目录', () => {
  assert.equal(noteFolderForPath('c.md'), '根目录');
  assert.equal(noteFolderForPath('a/c.md'), 'a');
  assert.equal(noteFolderForPath('a/b/c.md'), 'a/b');
});

test('imageFileExtension：小写不含点，无扩展名 / 点在目录段时为空串', () => {
  assert.equal(imageFileExtension('a/b.PNG'), 'png');
  assert.equal(imageFileExtension('a/b.tar.gz'), 'gz');
  assert.equal(imageFileExtension('a/b'), '');
  // .hidden：点在首位且无分隔符，沿用迁移前 Index 原逻辑（dot > slash → 取点后串），不改语义
  assert.equal(imageFileExtension('.hidden'), 'hidden');
  assert.equal(imageFileExtension('a.dir/b'), '');
  assert.equal(imageFileExtension('a/b.'), '');
});

test('源级：NotePath 只导出四个纯函数且无任何 this / 真机 SDK 依赖', () => {
  assert.equal(noteFileName('x/y.md'), 'y.md', 'vm 装载结果可复算');
  assert.ok(!source.includes('this.'), '纯函数模块不得出现 this');
  assert.ok(!/from '@kit\./.test(source), '不得依赖真机 kit');
  const exportsCount = (source.match(/export function /g) || []).length;
  assert.equal(exportsCount, 4);
});

test('源级：Index 不再内联路径手剥私有方法，统一走 common/NotePath（重构分析 1.4 延伸）', () => {
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  for (const removed of [
    'private noteTitleForPath(',
    'private paneNoteTitle(',
    'private noteFolderForPath(',
    'private imageFileExtension(',
    'private parentDirectoryOf('
  ]) {
    assert.ok(!indexSource.includes(removed), 'Index 残留已外移方法：' + removed);
  }
  assert.match(indexSource, /from '\.\.\/common\/NotePath'/);
  assert.ok(indexSource.includes('parentDirectoryOf('), '调用点必须改为模块函数');
  // v2.99 空栏展示树下沉后，noteFolderForPath 的调用点迁至 WorkspaceEmptyPane。
  const emptyPaneSource = readSourceFile(
    new URL('../../entry/src/main/ets/components/WorkspaceEmptyPane.ets', import.meta.url));
  assert.ok(emptyPaneSource.includes('noteFolderForPath('), '调用点必须改为模块函数');
});
