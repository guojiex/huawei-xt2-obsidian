/**
 * v2.17 · 17.4 定向测试：NoteHistoryService（版本历史存储层）。
 *
 * 模式同 test_note_draft_recovery.mjs：esbuild transformSync + Node vm，
 * mock fileIo / hilog / Date，内联依赖源码（AtomicWrite + countNonWhitespace）。
 * 覆盖：auto 节流（含跨重启持久化）、manual / pre_restore 不节流、上限 20 淘汰、
 * 倒序列表、读 / 删单条、index 损坏兜底、永久删除联动、改名 / 移动跟随与合并。
 * v2.63：saveSnapshot 返回值三态化（added/deduped/throttled）+ 相邻同内容去重
 * （只比最新一条快照正文，命中只推进 timestamp、不增条目 / 快照文件）。
 */
import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const serviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/NoteHistoryService.ets', import.meta.url));
const atomicWriteSource = readSourceFile(
  new URL('../../entry/src/main/ets/common/AtomicWrite.ets', import.meta.url))
  .replace(/^import .*;\n/gm, '');
const statsSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/VaultStatsService.ets', import.meta.url));
const isWhitespaceSource = statsSource.match(/function isWhitespaceCode[\s\S]*?\n}/)[0];
const countSource = statsSource.match(/export function countNonWhitespace[\s\S]*?\n}/)[0];

const HISTORY_ROOT = '/private/note-history';

function makeRegistry() {
  return {
    resolveHistorySnapshotIn: (vaultId, relPath, name) =>
      HISTORY_ROOT + '/' + vaultId + '/' + relPath + '.h/' + name,
    historyNoteDirOf: (vaultId, relPath) => HISTORY_ROOT + '/' + vaultId + '/' + relPath + '.h',
    historyVaultDirOf: (vaultId) => HISTORY_ROOT + '/' + vaultId,
    historySubtreeDirOf: (vaultId, dirRelPath) => HISTORY_ROOT + '/' + vaultId + '/' + dirRelPath
  };
}

function loadHistoryService(initialFiles = new Map(), initialDirs = new Set()) {
  const files = new Map(initialFiles);
  const directories = new Set(initialDirs);
  const now = { value: 1733300000000 };
  const listChildren = (path) => {
    const prefix = path.endsWith('/') ? path : path + '/';
    const names = new Set();
    const scan = (collection) => {
      for (const key of collection) {
        if (key.startsWith(prefix)) {
          const rest = key.slice(prefix.length);
          if (rest.length > 0 && !rest.includes('/')) {
            names.add(rest);
          }
        }
      }
    };
    scan(files.keys());
    scan(directories);
    return [...names];
  };
  const context = vm.createContext({
    module: { exports: {} },
    setTimeout,
    clearTimeout,
    Date: { now: () => now.value },
    fileIo: {
      accessSync(path) { return files.has(path) || directories.has(path); },
      readTextSync(path) {
        if (!files.has(path)) {
          throw new Error('not found: ' + path);
        }
        return files.get(path);
      },
      unlinkSync(path) { files.delete(path); },
      // 模拟真实 mkdirSync 语义（防 2026-12-15 真机 bug 回归）：默认非递归，
      // 父目录缺失抛 ENOENT；recursion=true 时补齐全部祖先段。
      mkdirSync(path, recursion) {
        if (recursion) {
          const segments = path.split('/');
          let current = segments[0];
          for (let i = 1; i < segments.length; i++) {
            current = current + '/' + segments[i];
            directories.add(current);
          }
          return;
        }
        const parent = path.slice(0, path.lastIndexOf('/'));
        if (parent.length > 0 && !directories.has(parent)) {
          throw new Error('ENOENT: mkdirSync non-recursive, parent missing: ' + path);
        }
        directories.add(path);
      },
      renameSync(from, to) {
        if (files.has(from)) {
          files.set(to, files.get(from));
          files.delete(from);
          return;
        }
        if (directories.has(from)) {
          const prefix = from.endsWith('/') ? from : from + '/';
          for (const key of [...files.keys()]) {
            if (key.startsWith(prefix)) {
              files.set(to + '/' + key.slice(prefix.length), files.get(key));
              files.delete(key);
            }
          }
          for (const key of [...directories]) {
            if (key === from || key.startsWith(prefix)) {
              directories.add(key === from ? to : to + '/' + key.slice(prefix.length));
              directories.delete(key);
            }
          }
          return;
        }
        throw new Error('rename source not found: ' + from);
      },
      listFileSync(path) { return listChildren(path); },
      statSync(path) {
        return { isDirectory: () => directories.has(path) && !files.has(path) };
      },
      rmdirSync(path) { directories.delete(path); },
      AtomicFile: class {
        constructor(path) { this.path = path; }
        startWrite() {
          return { end: (content, encoding, callback) => { files.set(this.path, content); callback(); } };
        }
        finishWrite() {}
        failWrite() { files.delete(this.path); }
      }
    },
    hilog: { info() {}, warn() {}, error() {} }
  });
  const compiled = transformSync(
    atomicWriteSource + '\n' +
    isWhitespaceSource + '\n' +
    countSource + '\n' +
    serviceSource.replace(/^import .*;\n/gm, '') + '\nmodule.exports = NoteHistoryService;',
    { loader: 'ts', format: 'cjs' }
  ).code;
  vm.runInContext(compiled, context);
  return { NoteHistoryService: context.module.exports, files, directories, now, registry: makeRegistry() };
}

test('auto snapshots are throttled per note; manual and pre_restore bypass the throttle', async () => {
  const { NoteHistoryService, now, registry } = loadHistoryService();
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'one', 'auto'), 'added');
  now.value += 60 * 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'two', 'auto'), 'throttled',
    'auto within the 10-minute interval must be skipped');
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'two', 'manual'), 'added');
  now.value += 1;
  // v2.63：pre_restore 文本必须与上一条不同，否则会走相邻去重而不是新增。
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'two-pr', 'pre_restore'),
    'added');
  let entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 3);
  assert.equal(entries[0].source, 'pre_restore', 'list is newest-first');
  assert.equal(entries[2].source, 'auto');
  now.value += 10 * 60 * 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'three', 'auto'), 'added',
    'auto resumes after the interval elapses');
  entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 4);
  // 节流按笔记独立：另一篇不受 a.md 的 auto 影响。
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'b.md', 'one', 'auto'), 'added');
});

test('auto throttle persists across restarts via the on-disk index', async () => {
  const first = loadHistoryService();
  assert.equal(await first.NoteHistoryService.saveSnapshot(
    first.registry, 'v', 'a.md', 'one', 'auto'), 'added');
  first.now.value += 60 * 1000;
  const restarted = loadHistoryService(first.files, first.directories);
  restarted.now.value = first.now.value;
  assert.equal(await restarted.NoteHistoryService.saveSnapshot(
    restarted.registry, 'v', 'a.md', 'two', 'auto'), 'throttled',
    'throttle must survive service restarts');
  restarted.now.value += 10 * 60 * 1000;
  assert.equal(await restarted.NoteHistoryService.saveSnapshot(
    restarted.registry, 'v', 'a.md', 'two', 'auto'), 'added');
});

test('snapshot word count follows countNonWhitespace', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'ab c\n\r d ', 'manual');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries[0].wordCount, 4);
});

test('keeps at most 20 snapshots per note, evicting the oldest entry and its file', async () => {
  const { NoteHistoryService, files, now, registry } = loadHistoryService();
  for (let i = 0; i < 22; i++) {
    now.value += 1000;
    assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'v' + i, 'manual'), 'added');
  }
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 20);
  assert.equal(NoteHistoryService.readSnapshot(registry, 'v', 'a.md', entries[19].id), 'v2',
    'the oldest surviving snapshot is the 21st save');
  assert.equal(files.has(registry.resolveHistorySnapshotIn('v', 'a.md', entries[19].id + '.md')), true);
  const evicted = '1733300001000-0.md';
  assert.equal(files.has(registry.resolveHistorySnapshotIn('v', 'a.md', evicted)), false,
    'evicted snapshot files must be deleted');
});

test('readSnapshot returns the stored text and throws for missing entries', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'hello', 'manual');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(NoteHistoryService.readSnapshot(registry, 'v', 'a.md', entries[0].id), 'hello');
  assert.throws(() => NoteHistoryService.readSnapshot(registry, 'v', 'a.md', 'missing-0'));
});

test('deleteSnapshot removes the entry and its file; unknown ids report false', async () => {
  const { NoteHistoryService, files, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'hello', 'manual');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(await NoteHistoryService.deleteSnapshot(registry, 'v', 'a.md', entries[0].id), true);
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 0);
  assert.equal(files.has(registry.resolveHistorySnapshotIn('v', 'a.md', entries[0].id + '.md')), false);
  assert.equal(await NoteHistoryService.deleteSnapshot(registry, 'v', 'a.md', entries[0].id), false);
});

test('a corrupted index reads as empty history without blocking new snapshots', async () => {
  const { NoteHistoryService, files, registry } = loadHistoryService();
  files.set(registry.resolveHistorySnapshotIn('v', 'a.md', 'index.json'), '{invalid json');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 0);
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'fresh', 'manual'), 'added');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 1);
});

test('discardPath clears one note history; the subtree variant clears the whole directory', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'dir/a.md', 'a', 'manual');
  await NoteHistoryService.saveSnapshot(registry, 'v', 'dir/b.md', 'b', 'manual');
  await NoteHistoryService.saveSnapshot(registry, 'v', 'c.md', 'c', 'manual');
  await NoteHistoryService.discardPath(registry, 'v', 'dir', true);
  assert.equal(NoteHistoryService.list(registry, 'v', 'dir/a.md').length, 0);
  assert.equal(NoteHistoryService.list(registry, 'v', 'dir/b.md').length, 0);
  assert.equal(NoteHistoryService.list(registry, 'v', 'c.md').length, 1,
    'history outside the discarded subtree must survive');
  await NoteHistoryService.discardPath(registry, 'v', 'c.md', false);
  assert.equal(NoteHistoryService.list(registry, 'v', 'c.md').length, 0);
});

test('retarget moves history along with a rename when the target has none', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'old.md', 'content', 'manual');
  await NoteHistoryService.retarget(registry, 'v', 'old.md', 'new.md', false);
  assert.equal(NoteHistoryService.list(registry, 'v', 'old.md').length, 0);
  const moved = NoteHistoryService.list(registry, 'v', 'new.md');
  assert.equal(moved.length, 1);
  assert.equal(NoteHistoryService.readSnapshot(registry, 'v', 'new.md', moved[0].id), 'content');
});

test('retarget merges into existing target history, resolving id conflicts by suffixing', async () => {
  const { NoteHistoryService, now, registry } = loadHistoryService();
  // 两篇同毫秒留档 → 相同快照 id，合并时必须换名避开覆盖。
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'from-a', 'manual');
  await NoteHistoryService.saveSnapshot(registry, 'v', 'b.md', 'from-b', 'manual');
  now.value += 1000;
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'from-a-2', 'manual');
  await NoteHistoryService.retarget(registry, 'v', 'a.md', 'b.md', false);
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 0);
  const merged = NoteHistoryService.list(registry, 'v', 'b.md');
  assert.equal(merged.length, 3);
  const texts = Array.from(merged.map((entry) =>
    NoteHistoryService.readSnapshot(registry, 'v', 'b.md', entry.id))).sort();
  assert.deepEqual(texts, ['from-a', 'from-a-2', 'from-b']);
});

test('retarget for directories moves the whole subtree history', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'dir/a.md', 'a', 'manual');
  await NoteHistoryService.retarget(registry, 'v', 'dir', 'renamed', true);
  assert.equal(NoteHistoryService.list(registry, 'v', 'dir/a.md').length, 0);
  const moved = NoteHistoryService.list(registry, 'v', 'renamed/a.md');
  assert.equal(moved.length, 1);
  assert.equal(NoteHistoryService.readSnapshot(registry, 'v', 'renamed/a.md', moved[0].id), 'a');
});

/* ---- v2.63 相邻同内容去重 ---- */

test('v2.63 identical consecutive manual saves dedupe into one entry with a refreshed timestamp', async () => {
  const { NoteHistoryService, files, now, registry } = loadHistoryService();
  assert.equal(
    await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'same text', 'manual'), 'added');
  const first = NoteHistoryService.list(registry, 'v', 'a.md')[0];
  now.value += 5000;
  assert.equal(
    await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'same text', 'manual'), 'deduped');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 1, 'duplicate content must not add a row');
  assert.equal(entries[0].id, first.id, 'entry id stays unchanged on dedupe');
  assert.equal(entries[0].source, 'manual', 'source stays unchanged on dedupe');
  assert.equal(entries[0].wordCount, first.wordCount, 'wordCount stays unchanged on dedupe');
  assert.equal(entries[0].timestamp, now.value, 'timestamp advances to the new save time');
  const noteDir = HISTORY_ROOT + '/v/a.md.h/';
  const snapshotFiles = [...files.keys()].filter((p) => p.startsWith(noteDir) && p.endsWith('.md'));
  assert.equal(snapshotFiles.length, 1, 'no extra snapshot file may be written on dedupe');
});

test('v2.63 auto throttle takes precedence; identical content dedupes only after the interval', async () => {
  const { NoteHistoryService, now, registry } = loadHistoryService();
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'body', 'auto'), 'added');
  const firstTs = NoteHistoryService.list(registry, 'v', 'a.md')[0].timestamp;
  now.value += 60 * 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'body', 'auto'),
    'throttled');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md')[0].timestamp, firstTs,
    'a throttled save must not refresh the timestamp');
  now.value += 10 * 60 * 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'body', 'auto'),
    'deduped');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 1);
  assert.equal(entries[0].timestamp, now.value);
});

test('v2.63 different content after a dedupe adds a new entry', async () => {
  const { NoteHistoryService, now, registry } = loadHistoryService();
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'x', 'manual'), 'added');
  now.value += 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'x', 'manual'), 'deduped');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 1);
  now.value += 1000;
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'y', 'manual'), 'added');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  assert.equal(entries.length, 2);
  assert.equal(entries[0].timestamp > entries[1].timestamp, true, 'list stays newest-first');
});

test('v2.63 a pre_restore save identical to the latest snapshot also dedupes', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  assert.equal(
    await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'current', 'manual'), 'added');
  assert.equal(
    await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'current', 'pre_restore'), 'deduped');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 1);
});

test('v2.63 same word count but different text is not treated as a duplicate', async () => {
  const { NoteHistoryService, registry } = loadHistoryService();
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'ab', 'manual'), 'added');
  assert.equal(await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'ba', 'manual'), 'added',
    'wordCount alone must never decide equality');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 2);
});

test('v2.63 a missing latest snapshot file falls back to added instead of throwing', async () => {
  const { NoteHistoryService, files, registry } = loadHistoryService();
  await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'body', 'manual');
  const entries = NoteHistoryService.list(registry, 'v', 'a.md');
  files.delete(registry.resolveHistorySnapshotIn('v', 'a.md', entries[0].id + '.md'));
  assert.equal(
    await NoteHistoryService.saveSnapshot(registry, 'v', 'a.md', 'body', 'manual'), 'added',
    'a lost snapshot file must not block re-archiving');
  assert.equal(NoteHistoryService.list(registry, 'v', 'a.md').length, 2);
});

test('v2.63 dedup survives a service restart via the persisted index and snapshot file', async () => {
  const first = loadHistoryService();
  await first.NoteHistoryService.saveSnapshot(first.registry, 'v', 'a.md', 'persisted', 'manual');
  first.now.value += 2000;
  const restarted = loadHistoryService(first.files, first.directories);
  restarted.now.value = first.now.value;
  assert.equal(
    await restarted.NoteHistoryService.saveSnapshot(
      restarted.registry, 'v', 'a.md', 'persisted', 'manual'),
    'deduped');
  assert.equal(
    restarted.NoteHistoryService.list(restarted.registry, 'v', 'a.md').length, 1);
});
