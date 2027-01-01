import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const relPath = 'entry/src/main/ets/model/CopyNoteLogic.ets';
const source = readSourceFile(new URL('../../' + relPath, import.meta.url));

function loadLogic() {
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

const logic = loadLogic();

const byteLen = (text) => Buffer.byteLength(text, 'utf8');

test('115.1 copyNotePath：同目录生成「篇名 副本」，同名依次「篇名 副本 N」', () => {
  const src = '10_写作/第 12 周教案.md';
  assert.equal(logic.copyNotePath(src, 1), '10_写作/第 12 周教案 副本.md');
  assert.equal(logic.copyNotePath(src, 2), '10_写作/第 12 周教案 副本 2.md');
  assert.equal(logic.copyNotePath(src, 10), '10_写作/第 12 周教案 副本 10.md');
  assert.equal(logic.copyNotePath(src, 999), '10_写作/第 12 周教案 副本 999.md');
  assert.equal(logic.copyNotePath('note.md', 1), 'note 副本.md', '根目录不产生前导斜杠');
  assert.equal(logic.copyNotePath('a/b/c.md', 3), 'a/b/c 副本 3.md');
});

test('115.1 扩展名保留原样：.md / .markdown / 大写 / 多点篇名', () => {
  assert.equal(logic.copyNotePath('a.markdown', 1), 'a 副本.markdown');
  assert.equal(logic.copyNotePath('a.markdown', 2), 'a 副本 2.markdown');
  assert.equal(logic.copyNotePath('dir/Note.MD', 1), 'dir/Note 副本.MD');
  assert.equal(logic.copyNotePath('note.v2.md', 1), 'note.v2 副本.md');
  assert.equal(logic.copyNoteFileName('a/b.markdown', 1), 'b 副本.markdown');
});

test('115.1 源路径校验：在线 Markdown 笔记之外一律不可复制', () => {
  const invalid = [
    '',
    '/a.md',
    'a/b/',
    'dir/',
    'a//b.md',
    'a/./b.md',
    'a/../b.md',
    '../b.md',
    '.hidden.md',
    'dir/.hidden.md',
    'a/b.png',
    'a/b.jpg',
    'a/b.txt',
    'a/b',
    'a/..md',
    '.md',
    'dir/.md',
    'a/b:c.md',
    'a/b?.md',
    'a/b*.md',
    'a/b".md',
    'a/b<.md',
    'a/b|.md',
    'a/b\\.md',
    'a/b\u0001.md',
    'a/b c.md'.replace(' ', '\u0007')
  ];
  for (const p of invalid) {
    assert.equal(logic.isCopyableNotePath(p), false, JSON.stringify(p));
    assert.equal(logic.copyNotePath(p, 1), '', JSON.stringify(p));
    assert.equal(logic.copyNoteFileName(p, 1), '', JSON.stringify(p));
  }
  const valid = [
    'a.md',
    'a.markdown',
    'dir/篇名.md',
    'dir with space/两个 空格.md',
    '10_写作/第 12 周教案.md',
    'dir/note.v2.md',
    '中文目录/👨‍👩‍👧.md',
    'dir/emoji🔥.md'
  ];
  for (const p of valid) {
    assert.equal(logic.isCopyableNotePath(p), true, JSON.stringify(p));
  }
});

test('115.1 序号越界或非整数返回空串', () => {
  for (const idx of [0, -1, 1.5, 1000, Number.NaN, Number.POSITIVE_INFINITY]) {
    assert.equal(logic.copyNoteFileName('a.md', idx), '', String(idx));
    assert.equal(logic.copyNotePath('dir/a.md', idx), '', String(idx));
  }
});

test('115.1 uniqueCopyNotePath：跳过已占用序号，不覆盖已有副本', () => {
  const src = 'dir/教案.md';
  const taken = new Set(['dir/教案 副本.md', 'dir/教案 副本 2.md']);
  const asked = [];
  const first = logic.uniqueCopyNotePath(src, (p) => {
    asked.push(p);
    return taken.has(p);
  });
  assert.equal(first, 'dir/教案 副本 3.md');
  assert.deepEqual(asked, ['dir/教案 副本.md', 'dir/教案 副本 2.md', 'dir/教案 副本 3.md']);
  assert.equal(logic.uniqueCopyNotePath(src, () => false), 'dir/教案 副本.md');
  let called = false;
  assert.equal(logic.uniqueCopyNotePath('a.png', () => {
    called = true;
    return false;
  }), '');
  assert.equal(called, false, '不可复制源不探询存在性');
});

test('115.1 长度：超长篇名按 UTF-8 字节截短主体，后缀与扩展名完整保留', () => {
  const stem = '教'.repeat(100); // 300 字节 > 源上限，先应判不可复制
  assert.equal(logic.isCopyableNotePath(stem + '.md'), false, '源名超过 255 字节不可复制');

  const longStem = '教'.repeat(80); // 240 字节 + ab = 242 字节（<=255 可复制）
  const src = longStem + 'ab.md';
  assert.equal(logic.isCopyableNotePath(src), true);
  for (const idx of [1, 2, 12]) {
    const name = logic.copyNoteFileName(src, idx);
    assert.ok(byteLen(name) <= 240, `副本名 ${byteLen(name)} 字节应 <= 240`);
    assert.ok(name.endsWith((idx === 1 ? ' 副本' : ' 副本 ' + idx) + '.md'));
    assert.ok(name.startsWith('教'), '保留篇名开头');
    // 截短后主体仍全是完整汉字，没有半个字符
    const stemPart = name.replace(/( 副本( \d+)?)\.md$/, '');
    assert.equal(stemPart, '教'.repeat(stemPart.length));
  }

  // 代理对（emoji）不被劈成半个
  const emojiStem = 'a' + '😀'.repeat(60); // 1 + 240 = 241 字节 + .md = 244，可复制
  const emojiSrc = emojiStem + '.md';
  assert.equal(logic.isCopyableNotePath(emojiSrc), true);
  const emojiName = logic.copyNoteFileName(emojiSrc, 1);
  assert.ok(byteLen(emojiName) <= 240);
  assert.ok(!/[\uD800-\uDBFF](?![\uDC00-\uDFFF])/.test(emojiName), '不得留孤立高代理');
  assert.ok(!/(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(emojiName), '不得留孤立低代理');
  assert.ok(emojiName.endsWith(' 副本.md'));

  // 源名 255 字节边界
  const maxAscii = 'x'.repeat(252) + '.md'; // 255 字节
  assert.equal(logic.isCopyableNotePath(maxAscii), true);
  assert.ok(byteLen(logic.copyNoteFileName(maxAscii, 1)) <= 240);
  assert.equal(logic.isCopyableNotePath('x'.repeat(253) + '.md'), false, '256 字节超源上限');
});

test('115.1 纯逻辑模块零 this / 零 kit / 零服务与日志依赖，导出齐备', () => {
  assert.ok(!source.includes('this.'), '纯逻辑模块不得出现 this');
  assert.ok(!source.includes('@kit.'), '不得引入 kit');
  const codeOnly = source.replace(/^\s*\*.*$/gm, '').replace(/^\s*\/\/.*$/gm, '');
  assert.ok(!/hilog|promptAction|hiAppEvent|VaultRegistry|NoteService|fs\.|fileIo/.test(codeOnly),
    '不得直接依赖注册表、服务、日志、埋点或文件系统');
  for (const fn of ['isCopyableNotePath', 'copyNoteFileName', 'copyNotePath', 'uniqueCopyNotePath']) {
    assert.match(source, new RegExp('export function ' + fn + '\\('));
  }
  for (const c of ['COPY_SOURCE_NAME_MAX_BYTES', 'COPY_NAME_MAX_BYTES', 'COPY_INDEX_MAX']) {
    assert.match(source, new RegExp('export const ' + c + '\\b'));
  }
});
