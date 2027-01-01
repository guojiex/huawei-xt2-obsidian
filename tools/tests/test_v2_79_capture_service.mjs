import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const noteServiceSource = readSourceFile(new URL('../../entry/src/main/ets/model/NoteService.ets', import.meta.url));
const logicSource = readSourceFile(new URL('../../entry/src/main/ets/model/CaptureNoteLogic.ets', import.meta.url));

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
      if (depth === 0) return source.slice(start, i + 1);
    }
  }
  throw new Error('方法花括号未闭合');
}

const logicCode = transformSync(logicSource.replace(/^import .*;\n/gm, ''), {
  loader: 'ts', format: 'cjs'
}).code;
const logicCtx = vm.createContext({ module: { exports: {} } });
vm.runInContext(logicCode, logicCtx);
const logic = logicCtx.module.exports;

const methodSource = extractMethod(noteServiceSource, '  static async captureNote(')
  .replace(/^\s*static async captureNote\(/, 'export async function captureNote(');

function makeHarness(options = {}) {
  const entries = new Map();
  if (options.folderOccupiedByFile) {
    entries.set('随手记', false); // false = 非目录
  }
  for (const p of options.existing ?? []) {
    entries.set(p, { text: options.existingContent ?? '既有笔记', isDir: false });
  }
  const calls = { stat: [], ensureDir: [], create: [], vaultIds: [] };
  let conflictOnce = options.conflictOnce ?? false;
  const NoteService = {
    async createNoteWithContent(registry, vaultId, relPath, content) {
      calls.vaultIds.push(vaultId);
      calls.create.push({ relPath, content });
      if (conflictOnce) {
        conflictOnce = false;
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      if (options.conflictAlways) {
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      if (options.failMessage) {
        throw new Error(options.failMessage);
      }
      if (entries.has(relPath)) {
        throw new Error('CREATE_CONFLICT：目标笔记路径已被占用，未覆盖现有文件。');
      }
      entries.set(relPath, { text: content, isDir: false });
    }
  };
  const access = {
    stat(relPath) {
      calls.stat.push(relPath);
      const found = entries.get(relPath);
      if (found === undefined) return null;
      return typeof found === 'boolean'
        ? { isDir: found }
        : { isDir: found.isDir === true };
    },
    ensureDir(relDir) {
      calls.ensureDir.push(relDir);
      if (entries.get(relDir) === false) {
        throw new Error('目标不是文件夹');
      }
      if (!entries.has(relDir)) entries.set(relDir, { isDir: true });
    }
  };
  const registry = {
    accessFor(vaultId) {
      calls.vaultIds.push(vaultId);
      return access;
    }
  };
  const code = `
    const CAPTURE_FOLDER = ${JSON.stringify(logic.CAPTURE_FOLDER)};
    const CAPTURE_NOTE_RETRY_LIMIT = ${logic.CAPTURE_NOTE_RETRY_LIMIT};
    const captureCanSave = __logic.captureCanSave;
    const captureFolderBlockedReason = __logic.captureFolderBlockedReason;
    const captureBody = __logic.captureBody;
    const captureFileTitle = __logic.captureFileTitle;
    const captureUniqueFileName = __logic.captureUniqueFileName;
    ${methodSource}
    module.exports = { captureNote };
  `;
  const compiled = transformSync(code, { loader: 'ts', format: 'cjs' }).code;
  const ctx = vm.createContext({ module: { exports: {} }, NoteService, __logic: logic });
  vm.runInContext(compiled, ctx);
  return { ...ctx.module.exports, entries, calls, registry };
}

const now = new Date(2026, 11, 31, 9, 5, 7);

test('79.2 / 79.3 首次保存：建「随手记」目录并恰好落一篇保真普通 .md', async () => {
  const h = makeHarness({});
  const rel = await h.captureNote(h.registry, 'vault-A', ' 给/李:经理* ', '  第一行\r\n\r\n# 不改写', now);
  assert.equal(rel, '随手记/给 李 经理.md');
  assert.deepEqual(h.calls.ensureDir, ['随手记']);
  assert.equal(h.calls.create.length, 1);
  assert.equal(h.entries.get(rel).text, '  第一行\n\n# 不改写\n');
  assert.deepEqual([...new Set(h.calls.vaultIds)], ['vault-A']);
});

test('79.3 同名 / 清理后同名一律不覆盖，依次 -2 / -3', async () => {
  const h = makeHarness({ existing: ['随手记/给 李 经理.md', '随手记/给 李 经理-2.md'] });
  const rel = await h.captureNote(h.registry, 'vault-A', '给:李*经理', '新正文', now);
  assert.equal(rel, '随手记/给 李 经理-3.md');
  assert.equal(h.entries.get('随手记/给 李 经理.md').text, '既有笔记');
  assert.equal(h.entries.get('随手记/给 李 经理-2.md').text, '既有笔记');
  assert.equal(h.entries.get(rel).text, '新正文\n');
});

test('79.3 并发竞争由真实创建冲突重算序号，已有稿件逐字不变', async () => {
  const h = makeHarness({ conflictOnce: true });
  const rel = await h.captureNote(h.registry, 'vault-A', '灵感', '想到什么', now);
  assert.equal(rel, '随手记/灵感-2.md');
  assert.equal(h.calls.create.length, 2);
  assert.equal(h.calls.create[0].content, '想到什么\n');
  assert.equal(h.calls.create[1].content, '想到什么\n');
});

test('79.2 「随手记」已被同名笔记占用：明确报错，不建目录不覆盖', async () => {
  const h = makeHarness({ folderOccupiedByFile: true });
  await assert.rejects(
    () => h.captureNote(h.registry, 'vault-A', '标题', '正文', now),
    /已是一篇笔记/
  );
  assert.equal(h.calls.ensureDir.length, 0);
  assert.equal(h.calls.create.length, 0);
});

test('79.3 写入失败保留输入（由面板层保留），不重试不产生重复稿', async () => {
  const h = makeHarness({ failMessage: '磁盘空间不足' });
  await assert.rejects(
    () => h.captureNote(h.registry, 'vault-A', '标题', '正文', now),
    /磁盘空间不足/
  );
  assert.equal(h.calls.create.length, 1);
  assert.equal([...h.entries.keys()].filter((p) => p.startsWith('随手记/')).length, 0);
});

test('79.3 持续冲突在有限次数内失败，不无限重算也不覆盖', async () => {
  const h = makeHarness({ conflictAlways: true });
  await assert.rejects(
    () => h.captureNote(h.registry, 'vault-A', '标题', '正文', now),
    /随手记保存失败/
  );
  assert.equal(h.calls.create.length, logic.CAPTURE_NOTE_RETRY_LIMIT);
});

test('79.2 空白正文拒绝且不触碰文件系统；空标题用时间名，同秒连记不撞', async () => {
  const h = makeHarness({});
  await assert.rejects(
    () => h.captureNote(h.registry, 'vault-A', '标题', ' \n\t\u3000', now),
    /正文/
  );
  assert.equal(h.calls.stat.length, 0);
  assert.equal(h.calls.create.length, 0);
  assert.equal(await h.captureNote(h.registry, 'vault-A', '', '第一条', now), '随手记/2026-12-31 090507.md');
  assert.equal(await h.captureNote(h.registry, 'vault-A', '', '第二条', now), '随手记/2026-12-31 090507-2.md');
  assert.equal(h.entries.get('随手记/2026-12-31 090507.md').text, '第一条\n');
  assert.equal(h.entries.get('随手记/2026-12-31 090507-2.md').text, '第二条\n');
});
