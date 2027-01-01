import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const noteServiceSource = readSourceFile(new URL('../../entry/src/main/ets/model/NoteService.ets', import.meta.url));
const logicSource = readSourceFile(new URL('../../entry/src/main/ets/model/CopyNoteLogic.ets', import.meta.url));

function loadLogic() {
  const code = transformSync(logicSource.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} } });
  vm.runInContext(code, context);
  return context.module.exports;
}

function extractMethod(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `找不到方法：${signature}`);
  const open = source.indexOf('{', start);
  assert.ok(open > start);
  let depth = 0;
  for (let i = open; i < source.length; i++) {
    const ch = source[i];
    if (ch === '{') depth++;
    if (ch === '}') {
      depth--;
      if (depth === 0) {
        return source.slice(start, i + 1);
      }
    }
  }
  throw new Error('方法花括号未闭合');
}

const methodSource = extractMethod(noteServiceSource, '  static async copyNoteAsNew(')
  .replace(/^\s*static async copyNoteAsNew\(/, 'export async function copyNoteAsNew(');

const logic = loadLogic();

function loadCopyNoteAsNew() {
  const code = transformSync(
    `const COPY_NOTE_RETRY_LIMIT: number = 8;\n${methodSource}\n`, {
      loader: 'ts',
      format: 'cjs'
    }).code;
  return code;
}

function makeHarness(options = {}) {
  const source = options.source ?? '10_写作/第 12 周教案.md';
  const files = new Map();
  if (!options.missingSource) {
    files.set(source, options.sourceContent ?? '# 原笔记');
  }
  for (const p of options.existing ?? []) {
    files.set(p, '既有笔记');
  }
  const conflicts = new Set(options.conflictPaths ?? []);
  const calls = { create: [], exists: [] };
  const NoteService = {
    exists(_registry, _vaultId, relPath) {
      calls.exists.push(relPath);
      return files.has(relPath);
    },
    async createNoteWithContent(_registry, vaultId, relPath, content) {
      calls.create.push({ vaultId, relPath, content });
      if (options.conflictAlways) {
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      if (conflicts.has(relPath)) {
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      if (options.failMessage) {
        throw new Error(options.failMessage);
      }
      if (files.has(relPath)) {
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      files.set(relPath, content);
    }
  };
  return { files, calls, NoteService, source };
}

function makeCopyFn(harness) {
  const code = loadCopyNoteAsNew();
  const moduleObj = { exports: {} };
  const context = vm.createContext({
    module: moduleObj,
    exports: moduleObj.exports,
    NoteService: harness.NoteService,
    isCopyableNotePath: logic.isCopyableNotePath,
    uniqueCopyNotePath: logic.uniqueCopyNotePath,
    Error
  });
  vm.runInContext(code, context);
  const fn = context.copyNoteAsNew || moduleObj.exports.copyNoteAsNew;
  assert.equal(typeof fn, 'function', 'copyNoteAsNew 未能从源码切片加载');
  return fn;
}

test('115.2 逐字复制：正文与 frontmatter、图片引用原样写入同目录「篇名 副本」', async () => {
  const content = '---\ntags:\n  - 教案\nalias: "第 12 周"\n---\n\n# 第 12 周教案\n\n- [ ] 复习\n\n![[附件/截图.png]]\n![](images/图.png)\n\n末尾无换行';
  const harness = makeHarness({ sourceContent: content });
  const copyNoteAsNew = makeCopyFn(harness);
  const created = await copyNoteAsNew({}, 'vault-a', harness.source, content);

  assert.equal(created, '10_写作/第 12 周教案 副本.md');
  assert.equal(harness.calls.create.length, 1);
  assert.equal(harness.calls.create[0].vaultId, 'vault-a');
  assert.equal(harness.files.get(created), content, '内容需逐字一致（含 CRLF / 换行习惯 / 图片引用）');
  assert.deepEqual([...harness.files.keys()].sort(), [harness.source, created].sort(),
    '只新增副本一篇，不复制图片附件、不改原笔记');
  assert.equal(harness.files.get(harness.source), content, '原笔记内容不变');
});

test('115.2 同名冲突：已有「副本」「副本 2」时生成「副本 3」，不覆盖', async () => {
  const src = 'dir/教案.md';
  const content = '# 教案';
  const harness = makeHarness({
    source: src,
    sourceContent: content,
    existing: ['dir/教案 副本.md', 'dir/教案 副本 2.md']
  });
  const copyNoteAsNew = makeCopyFn(harness);
  const created = await copyNoteAsNew({}, 'v', src, content);
  assert.equal(created, 'dir/教案 副本 3.md');
  assert.equal(harness.calls.create.length, 1);
  assert.equal(harness.calls.create[0].relPath, 'dir/教案 副本 3.md');
  assert.equal(harness.files.get('dir/教案 副本.md'), '既有笔记', '既有副本不被覆盖');
});

test('115.2 并发冲突重试：create 报 CREATE_CONFLICT 时跳到下一序号', async () => {
  const src = 'dir/教案.md';
  const content = '# 教案';
  const harness = makeHarness({
    source: src,
    sourceContent: content,
    conflictPaths: ['dir/教案 副本.md']
  });
  const copyNoteAsNew = makeCopyFn(harness);
  const created = await copyNoteAsNew({}, 'v', src, content);
  assert.equal(created, 'dir/教案 副本 2.md');
  assert.deepEqual(harness.calls.create.map((c) => c.relPath),
    ['dir/教案 副本.md', 'dir/教案 副本 2.md'], '冲突后按新序号重试');
  assert.equal(harness.files.has('dir/教案 副本.md'), false, '冲突路径不落任何内容');
  assert.equal(harness.files.get('dir/教案 副本 2.md'), content);
});

test('115.2 写入失败回滚：只读 / 存储错误原样抛出，不重试、不留半成品、不动原笔记', async () => {
  const src = 'dir/教案.md';
  const content = '# 教案\n正文';
  const harness = makeHarness({
    source: src,
    sourceContent: content,
    failMessage: '该目录所在的存储处于只读状态'
  });
  const copyNoteAsNew = makeCopyFn(harness);
  await assert.rejects(() => copyNoteAsNew({}, 'v', src, content), /只读状态/);
  assert.equal(harness.calls.create.length, 1, '非冲突错误不重试序号');
  assert.deepEqual([...harness.files.keys()], [src], '目标路径无半成品，原笔记未变');
  assert.equal(harness.files.get(src), content);
});

test('115.2 源不存在 / 非 Markdown 源：前置拒绝且不触发写入', async () => {
  const missing = makeHarness({ missingSource: true });
  const fnMissing = makeCopyFn(missing);
  await assert.rejects(() => fnMissing({}, 'v', missing.source, '# x'), /原笔记已不存在/);
  assert.equal(missing.calls.create.length, 0);
  assert.equal(missing.calls.exists.includes(missing.source), true);

  const image = makeHarness({ source: '10_写作/附件.png' });
  const fnImage = makeCopyFn(image);
  await assert.rejects(() => fnImage({}, 'v', image.source, 'binary'), /只能复制 Markdown 笔记/);
  assert.equal(image.calls.exists.length, 0, '非法源不探询也不写入');
  assert.equal(image.calls.create.length, 0);
});

test('115.2 连续同名竞争到上限：停止重试并给出失败，不写任何路径', async () => {
  const src = 'dir/a.md';
  const harness = makeHarness({ source: src, conflictAlways: true });
  const copyNoteAsNew = makeCopyFn(harness);
  await assert.rejects(() => copyNoteAsNew({}, 'v', src, '# x'), /副本创建失败/);
  assert.equal(harness.calls.create.length, 8);
  assert.deepEqual([...harness.files.keys()], [src]);
});

test('115.2 源级：复用 createNoteWithContent / 保存队列，不直接写文件、不碰附件与关系', () => {
  assert.match(methodSource, /NoteService\.createNoteWithContent\(registry, vaultId, candidate, content\)/);
  assert.match(methodSource, /uniqueCopyNotePath\(sourceRelPath/);
  assert.match(methodSource, /CREATE_CONFLICT/);
  assert.match(methodSource, /attempted\.push\(candidate\)/);
  assert.ok(!/writeAtomic|fileIo|fs\.|copyFile|renameSync|remove\(/.test(methodSource),
    '不得另写一套文件写入 / 复制附件');
  assert.ok(!/readAsset|NoteImageService|VisionIndexSync|TrashService|History/.test(methodSource),
    '不复制附件 / 不写历史');
  assert.ok(!/hilog|hiAppEvent|promptAction/.test(methodSource), '服务层不打印路径 / 内容、不埋点');
  assert.ok(!/sourceRelPath, content\)/.test(methodSource.replace(/candidate, content\)/g, '')),
    '不得把正文写回源路径');
});
