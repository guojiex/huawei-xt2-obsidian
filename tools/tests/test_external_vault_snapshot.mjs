import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/ExternalVaultSnapshot.ets', import.meta.url));
const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
  loader: 'ts',
  format: 'cjs'
}).code;
const context = vm.createContext({ module: { exports: {} } });
vm.runInContext(code, context);
const { snapshotFingerprint, snapshotHasFile } = context.module.exports;

const entries = [
  { name: 'notes', isDir: true },
  { name: 'notes/a.md', isDir: false },
  { name: 'notes/b.md', isDir: false },
  { name: 'attachments', isDir: true }
];

test('snapshotFingerprint：目录 d: / 文件 f: 前缀，NUL 分隔，顺序敏感', () => {
  assert.equal(snapshotFingerprint(entries),
    'd:notes\u0000f:notes/a.md\u0000f:notes/b.md\u0000d:attachments');
  assert.equal(snapshotFingerprint([]), '');
  const reordered = [entries[1], entries[0], entries[2], entries[3]];
  assert.notEqual(snapshotFingerprint(reordered), snapshotFingerprint(entries));
});

test('snapshotHasFile：只认文件条目，目录同名不命中', () => {
  assert.equal(snapshotHasFile(entries, 'notes/a.md'), true);
  assert.equal(snapshotHasFile(entries, 'missing.md'), false);
  assert.equal(snapshotHasFile(entries, 'notes'), false, '目录条目不参与文件判定');
  assert.equal(snapshotHasFile([], 'a.md'), false);
});

test('源级：模块零 this / 零真机 kit，且 Index 已改为消费模块函数', () => {
  assert.ok(!source.includes('this.'), '纯函数模块不得出现 this');
  assert.ok(!/from '@kit\./.test(source), '不得依赖真机 kit');
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.ok(!indexSource.includes('private snapshotKey('), '旧私有方法必须删除');
  assert.ok(!indexSource.includes('private snapshotHasFile('), '旧私有方法必须删除');
  assert.match(indexSource, /from '\.\.\/model\/ExternalVaultSnapshot'/);
  assert.ok(indexSource.includes('snapshotFingerprint('));
});
