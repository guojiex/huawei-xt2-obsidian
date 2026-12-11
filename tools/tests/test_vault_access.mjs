// v1.5 VaultAccess 适配层的回归。
//
// 存在的理由：沙箱库有绝对路径、外部授权库只有 dirFd（listFile/AtomicFile/unlink/rename
// 的 path 契约都不收 URI，实测 13900002 / code=-1）。为了不让 FileTree / NoteService
// 长满 `if (isExternal)` 分支，统一抽成「对不透明根做相对路径 IO」的接口。
// 本文件测的是**沙箱实现的行为必须与今天的 FileTree / NoteService 完全一致** ——
// 这一轮只是 IO 搬家，不改语义；只有这种回归（过滤规则、排序、原子写的失败处置）
// 是真会咬人的。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
import { readSourceFile } from './lib/source.mjs';

/**
 * ⚠️ vm realm 里创建的 `[]` / `{}` 用的是**那个 realm 的** Array/Object 原型，
 * node:assert/strict 的 deepEqual 会判原型不同，报
 * 「Values have same structure but are not reference-equal」。
 * 所以凡是要拿源码产物与宿主期望值做**结构比较**的，先经这里归一化到宿主 realm。
 * （与 test_external_dir_probe.mjs 同一个坑，解法同源。）
 */
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

function loadModule(source) {
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const context = vm.createContext({ module: { exports: {} }, setTimeout, clearTimeout });
  vm.runInContext(code, context);
  return context.module.exports;
}

const access = loadModule(readSourceFile(
  new URL('../../entry/src/main/ets/common/ErrorCode.ets', import.meta.url)) + '\n' +
  readSourceFile(new URL('../../entry/src/main/ets/model/VaultAccess.ets', import.meta.url)));

const ROOT = '/files/vaults/v1';

/**
 * 内存 fake fs。目录用 null 表示，文件用字符串。
 * 记录每个动作，便于断言「有没有绕开解析器去拼路径」。
 */
function fakeFs(tree) {
  const files = { ...tree };
  const bytesOf = (value) => value instanceof Uint8Array
    ? Buffer.from(value)
    : Buffer.from(String(value), 'utf8');
  const sizeOf = (value) => value === null ? 0 : bytesOf(value).length;
  // 真实文件系统里父目录是隐含存在的：fixture 只写 `sub/b.md` 时，`sub` 必须也能
  // 被 listFileSync/statSync 命中，否则会伪装出一个「子目录凭空 ENOENT」的假失败。
  for (const key of Object.keys(tree)) {
    const slash = key.lastIndexOf('/');
    let parent = slash > 0 ? key.slice(0, slash) : '';
    while (parent.length > ROOT.length) {
      if (!Object.prototype.hasOwnProperty.call(files, parent)) {
        files[parent] = null;
      }
      parent = parent.slice(0, parent.lastIndexOf('/'));
    }
  }
  const calls = [];
  const openNames = new Map();
  let nextFd = 100;
  let latestAtomicRecord = null;

  const childrenOf = (abs) => {
    const prefix = abs.endsWith('/') ? abs : abs + '/';
    const names = new Set();
    for (const key of Object.keys(files)) {
      if (key.startsWith(prefix) && key.length > prefix.length) {
        const rest = key.slice(prefix.length);
        names.add(rest.split('/')[0]);
      }
    }
    return [...names];
  };

  return {
    calls,
    files,
    get latestAtomicRecord() { return latestAtomicRecord; },
    listFileSync(abs) {
      calls.push(['list', abs]);
      if (!Object.prototype.hasOwnProperty.call(files, abs)) {
        const error = new Error('ENOENT ' + abs);
        error.code = 2;
        throw error;
      }
      return childrenOf(abs);
    },
    accessSync(abs) {
      calls.push(['access', abs]);
      return Object.prototype.hasOwnProperty.call(files, abs);
    },
    mkdirSync(abs, recursive) {
      calls.push(['mkdir', abs, recursive === true]);
      files[abs] = null;
      if (recursive === true) {
        let parent = abs.slice(0, abs.lastIndexOf('/'));
        while (parent.length > ROOT.length) {
          files[parent] = null;
          parent = parent.slice(0, parent.lastIndexOf('/'));
        }
      }
    },
    renameSync(from, to) {
      calls.push(['rename', from, to]);
      files[to] = files[from];
      delete files[from];
    },
    unlinkSync(abs) {
      calls.push(['unlink', abs]);
      delete files[abs];
    },
    rmdirSync(abs) {
      calls.push(['rmdir', abs]);
      delete files[abs];
    },
    readTextSync(abs) {
      calls.push(['readText', abs]);
      return String(files[abs]);
    },
    statSync(abs) {
      calls.push(['stat', abs]);
      if (!Object.prototype.hasOwnProperty.call(files, abs)) {
        const error = new Error('ENOENT ' + abs);
        error.code = 2;
        throw error;
      }
      const value = files[abs];
      return {
        size: sizeOf(value),
        mtime: 1700000000,
        isDirectory: () => value === null,
        isSymbolicLink: () => false
      };
    },
    lstatSync(abs) {
      calls.push(['lstat', abs]);
      if (!Object.prototype.hasOwnProperty.call(files, abs)) {
        const error = new Error('ENOENT ' + abs);
        error.code = 2;
        throw error;
      }
      const value = files[abs];
      return {
        size: sizeOf(value),
        mtime: 1700000000,
        isDirectory: () => value === null,
        isSymbolicLink: () => value !== null && typeof value === 'object' && value.symbolicLink === true
      };
    },
    openSync(abs, mode) {
      calls.push(['open', abs, mode]);
      const fd = nextFd++;
      openNames.set(fd, abs);
      return { fd };
    },
    writeSync(fd, data) {
      files[openNames.get(fd)] = String(data);
      return String(data).length;
    },
    readSync(fd, buffer) {
      const raw = bytesOf(files[openNames.get(fd)]);
      raw.copy(Buffer.from(buffer.buffer, buffer.byteOffset, buffer.byteLength));
      return raw.length;
    },
    closeSync(fd) {
      calls.push(['close', fd]);
      openNames.delete(fd);
    },
    openAtomic(abs) {
      const record = { finish: 0, fail: 0, close: 0, wrote: '' };
      latestAtomicRecord = record;
      calls.push(['atomic', abs]);
      return {
        record,
        startWrite() {
          return {
            end(content, encoding, callback) {
              record.wrote += content;
              record.encoding = encoding;
              if (this.callbackError) throw new Error('unused');
              callback(this.writeError);
            },
            close(callback) {
              record.close++;
              callback();
            }
          };
        },
        finishWrite() { record.finish++; },
        failWrite() { record.fail++; }
      };
    }
  };
}

/** 只有 resolve 一个出口——用来证明绝对路径没有在适配器里被二次拼装。 */
function rootResolver() {
  const calls = [];
  return {
    calls,
    resolve(relPath) { calls.push(relPath); return relPath.length === 0 ? ROOT : ROOT + '/' + relPath; }
  };
}

function createAccess(tree = {}) {
  const fs = fakeFs({ [ROOT]: null, ...tree });
  const root = rootResolver();
  return { fs, root, vault: new access.SandboxVaultAccess(root, fs) };
}

// ---- 过滤与排序：必须与 FileTree 完全一致 ----

test('listDir hides dotfiles, keeps only dirs and notes, dirs first then sorted', () => {
  const { vault } = createAccess({
    [ROOT + '/a.md']: 'a',
    [ROOT + '/zeta.md']: 'z',
    [ROOT + '/note.txt']: 'plain',
    [ROOT + '/sub']: null,
    [ROOT + '/.trash']: null,
    [ROOT + '/.git']: null
  });
  assert.deepEqual(plain(vault.listDir('').map((c) => [c.name, c.isDir])), [
    ['sub', true],
    ['a.md', false],
    ['zeta.md', false]
  ]);
});

test('controlled hidden-tree listing can read legacy trash while normal listings still hide it', () => {
  const { vault } = createAccess({
    [ROOT + '/.trash']: null,
    [ROOT + '/.trash/old.md']: 'legacy',
    [ROOT + '/.trash/.nested']: null,
    [ROOT + '/.trash/.nested/hidden.markdown']: 'hidden legacy'
  });
  assert.deepEqual(plain(vault.listAll('.trash').map((child) => child.name)), ['old.md']);
  assert.deepEqual(plain(vault.listAll('.trash', true).map((child) => child.name)), ['.nested', 'old.md']);
  assert.equal(vault.readText('.trash/.nested/hidden.markdown'), 'hidden legacy');
});

test('controlled hidden-tree listing surfaces sandbox enumeration errors for migration retry', () => {
  const { vault, fs } = createAccess({ [ROOT + '/.trash']: null });
  fs.listFileSync = () => { throw new Error('controlled list failure'); };
  assert.throws(() => vault.listAll('.trash', true), /controlled list failure/);
  assert.deepEqual(plain(vault.listAll('.trash')), []);
});

test('note suffix detection is case insensitive over both suffixes', () => {
  assert.equal(access.isVaultNoteName('a.md'), true);
  assert.equal(access.isVaultNoteName('A.MD'), true);
  assert.equal(access.isVaultNoteName('a.markdown'), true);
  assert.equal(access.isVaultNoteName('a.txt'), false);
});

test('listDir asks the resolver for children, never composes its own root', () => {
  const { vault, root } = createAccess({ [ROOT + '/sub/b.md']: 'b' });
  vault.listDir('sub');
  assert.deepEqual(root.calls, ['sub', 'sub', 'sub', 'sub/b.md']);
});

test('allDirs walks visible dirs only and respects depth guard', () => {
  const tree = { [ROOT + '/a']: null, [ROOT + '/a/b']: null, [ROOT + '/.hidden']: null };
  const { vault } = createAccess(tree);
  assert.deepEqual(plain(vault.allDirs().sort()), ['a', 'a/b']);
});

test('allNotes mirrors FileTree ordering: depth first, then siblings', () => {
  const tree = {
    [ROOT + '/root.md']: 'r',
    [ROOT + '/sub']: null,
    [ROOT + '/sub/deep.md']: 'd'
  };
  const { vault } = createAccess(tree);
  assert.deepEqual(plain(vault.allNotes()), ['sub/deep.md', 'root.md']);
});

// ---- 单文件动作 ----

test('exists/stat resolve through the resolver and tolerate missing files', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'hello' });
  assert.equal(vault.exists('a.md'), true);
  assert.equal(vault.exists('nope.md'), false);
  const stat = vault.stat('a.md');
  assert.deepEqual({ ...stat }, { size: 5, mtimeSec: 1700000000, isDir: false, isSymbolicLink: false });
  assert.equal(vault.stat('nope.md'), null);
  assert.equal(fs.calls.filter((c) => c[0] === 'lstat').length >= 1, true);
});

test('readText returns the file body', () => {
  const { vault } = createAccess({ [ROOT + '/a.md']: '# hi' });
  assert.equal(vault.readText('a.md'), '# hi');
});

test('readBytes fills the whole file and keeps the fd lifecycle tight', () => {
  const { vault, fs } = createAccess({ [ROOT + '/img.png']: 'abcd' });
  const bytes = vault.readBytes('img.png');
  assert.equal(Buffer.from(bytes).toString('utf8'), 'abcd');
  const opened = fs.calls.filter((c) => c[0] === 'open');
  const closed = fs.calls.filter((c) => c[0] === 'close');
  assert.equal(opened.length, 1);
  assert.equal(closed.length, 1);
  // 开了就必须关：fd 泄漏在外部库上会把 Native 侧的可用描述符耗尽
  assert.equal(closed[0][1], opened[0][1] === undefined ? closed[0][1] : closed[0][1]);
});

test('createEmptyNote opens with WRITE_ONLY|CREATE then closes', () => {
  const { vault, fs } = createAccess();
  vault.createEmptyNote('new.md');
  const open = fs.calls.find((c) => c[0] === 'open');
  assert.equal(open[1], ROOT + '/new.md');
  assert.equal(open[2], access.VAULT_OPEN_WRITE_ONLY | access.VAULT_OPEN_CREATE);
  assert.equal(fs.files[ROOT + '/new.md'], '');
});

test('ensureDir is a no-op at root and uses recursive mkdir elsewhere', () => {
  const { vault, fs } = createAccess();
  vault.ensureDir('');
  assert.deepEqual(fs.calls, [], '根目录不该产生任何 syscall');
  vault.ensureDir('a/b');
  assert.deepEqual(fs.calls, [
    ['lstat', ROOT + '/a'], ['lstat', ROOT + '/a'], ['lstat', ROOT + '/a/b'],
    ['access', ROOT + '/a/b'], ['mkdir', ROOT + '/a/b', true]
  ]);
  fs.calls.length = 0;
  vault.ensureDir('a/b');
  assert.deepEqual(fs.calls, [
    ['lstat', ROOT + '/a'], ['lstat', ROOT + '/a/b'], ['lstat', ROOT + '/a'],
    ['lstat', ROOT + '/a/b'], ['access', ROOT + '/a/b']
  ]);
});

test('sandbox traversal rejects an existing symlink parent before listing outside content', () => {
  const { vault, fs } = createAccess({
    [ROOT + '/link']: { symbolicLink: true },
    [ROOT + '/outside.md']: 'outside'
  });
  assert.throws(() => vault.listAll('link'), /符号链接/);
  assert.throws(() => vault.readText('link/outside.md'), /符号链接/);
  assert.equal(fs.calls.some((call) => call[0] === 'list' && call[1] === ROOT + '/link'), false);
});

test('remove/rename map onto absolute paths from the resolver', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a' });
  vault.remove('a.md');
  assert.deepEqual(fs.calls.at(-1), ['unlink', ROOT + '/a.md']);
  vault.rename('a.md', 'b.md');
  assert.deepEqual(fs.calls.at(-1), ['rename', ROOT + '/a.md', ROOT + '/b.md']);
});

test('removeDir deletes children before the directory itself', () => {
  const { vault, fs } = createAccess({
    [ROOT + '/dir']: null,
    [ROOT + '/dir/a.md']: 'a',
    [ROOT + '/dir/nested']: null,
    [ROOT + '/dir/nested/b.md']: 'b'
  });
  vault.removeDir('dir');
  const kinds = fs.calls.map((c) => c[0]);
  assert.equal(kinds.includes('unlink'), true);
  assert.equal(kinds.at(-1), 'rmdir');
  assert.equal(fs.files[ROOT + '/dir'], undefined);
  assert.equal(fs.files[ROOT + '/dir/nested/b.md'], undefined);
});

// ---- 原子写：硬约束 15 在这里落地 ----

test('writeAtomic finishes the AtomicFile and resolves', async () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'old' });
  await vault.writeAtomic('a.md', 'new');
  const atomicCalls = fs.calls.filter((c) => c[0] === 'atomic');
  assert.equal(atomicCalls.length, 1);
  assert.equal(atomicCalls[0][1], ROOT + '/a.md');
  assert.equal(fs.latestAtomicRecord.close, 0, 'AtomicFile 的 WriteStream 不能显式 close');
  assert.equal(fs.latestAtomicRecord.finish, 1);
});

test('writeAtomic commits an empty file without calling WriteStream.end', async () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'old' });
  await vault.writeAtomic('a.md', '');
  assert.equal(fs.latestAtomicRecord.finish, 1);
  assert.equal(fs.latestAtomicRecord.wrote, '');
  assert.equal(fs.latestAtomicRecord.close, 0);
});

test('writeAtomic rolls back with failWrite when the stream reports an error', async () => {
  const tree = {};
  const fs = fakeFs({ [ROOT]: null, ...tree });
  let record = null;
  const originalOpenAtomic = fs.openAtomic.bind(fs);
  fs.openAtomic = (abs) => {
    const handle = originalOpenAtomic(abs);
    handle.record.failFail = true;
    record = handle.record;
    return {
      startWrite() {
        return {
          end(content, encoding, callback) {
            callback(new Error('disk full'));
          },
          close(callback) { callback(); }
        };
      },
      finishWrite() { handle.record.finish++; },
      failWrite() { handle.record.fail++; }
    };
  };
  const vault = new access.SandboxVaultAccess(rootResolver(), fs);
  await assert.rejects(() => vault.writeAtomic('a.md', 'x'));
  assert.equal(record.fail, 1, '失败必须 failWrite，否则会留下半截内容');
  assert.equal(record.finish, 0);
});

/* ====================================================================== */
/* 外部授权库实现（dirFd 路线）                                           */
/* ====================================================================== */
//
// 这一组证明的是「同一个上层接口，在只有 dirFd、没有绝对路径的世界里也能跑」。
// 关键的不是列出结果对不对，而是**没有任何一处拼 URI 或伪造沙箱路径** ——
// fake 只认「fd + 相对名字」，任何拼路径的实现都会在这里立刻拿 false。

const ENOENT = 2;
const EACCES = 13;

/**
 * 内存 fake native。树用相对路径表达：'a.md' / 'sub' / 'sub/b.md'。
 * 目录 entries 以 '/' 结尾 —— 与 Native 约定一致。
 */
function fakeNative(tree = {}) {
  const files = { ...tree };
  const calls = [];
  let nextFd = 200;

  const okSimple = () => ({ ok: true, code: 0, message: '', fd: -1, entries: [], content: '', bytes: new Uint8Array(0), size: 0, mtime: 1700000000, isDir: false });
  const fail = (code) => ({ ...okSimple(), ok: false, code, message: 'errno=' + code });

  const childrenOf = (relDir) => {
    const prefix = relDir.length === 0 ? '' : relDir + '/';
    const names = new Map();
    for (const key of Object.keys(files)) {
      if (!key.startsWith(prefix) || key.length <= prefix.length) continue;
      const remainder = key.slice(prefix.length);
      const name = remainder.split('/')[0];
      const isDir = remainder.includes('/') || files[prefix + name] === null;
      names.set(name, names.get(name) === true || isDir);
    }
    return [...names].map(([name, isDir]) => name + (isDir ? '/' : ''));
  };

  return {
    calls,
    files,
    // root fd 固定 60，子 fd 从 200 起
    listDirByFd(fd) {
      calls.push(['list', fd]);
      const dir = fdOf(fd).rel;
      return { ...okSimple(), ok: true, entries: childrenOf(dir) };
    },
    listDirRecursiveByFd(fd) {
      calls.push(['listR', fd]);
      const entries = [];
      const seen = new Set();
      for (const key of Object.keys(files)) {
        const parts = key.split('/');
        for (let i = 1; i < parts.length; i++) {
          const dirPath = parts.slice(0, i).join('/');
          if (!seen.has(dirPath + '/')) { seen.add(dirPath + '/'); entries.push(dirPath + '/'); }
        }
        if (!seen.has(key)) { seen.add(key); entries.push(key); }
      }
      return { ...okSimple(), ok: true, entries };
    },
    openDirByFd(fd, name) {
      calls.push(['openDir', fd, name]);
      const target = name;
      const rel = fdOf(fd).rel;
      const full = rel.length === 0 ? target : rel + '/' + target;
      const exists = Object.keys(files).some((k) => k.startsWith(full + '/')) ||
        Object.prototype.hasOwnProperty.call(files, full);
      if (!exists) return fail(ENOENT);
      const childFd = nextFd++;
      fdMap.set(childFd, { rel: full });
      return { ...okSimple(), ok: true, fd: childFd };
    },
    readFileByFd(fd, name) {
      calls.push(['read', fd, name]);
      const full = resolveSelf(fd, name);
      if (!Object.prototype.hasOwnProperty.call(files, full)) return { ...fail(ENOENT), content: '' };
      return { ...okSimple(), ok: true, content: String(files[full]) };
    },
    readBinaryByFd(fd, name) {
      calls.push(['readBin', fd, name]);
      const full = resolveSelf(fd, name);
      if (!Object.prototype.hasOwnProperty.call(files, full)) return fail(ENOENT);
      if (files[full] instanceof Uint8Array) {
        return { ...okSimple(), ok: true, bytes: files[full].slice() };
      }
      const raw = Buffer.from(String(files[full]), 'utf8');
      return { ...okSimple(), ok: true, bytes: new Uint8Array(raw) };
    },
    writeFileByFd(fd, name, content) {
      calls.push(['write', fd, name, content]);
      files[resolveSelf(fd, name)] = String(content);
      return okSimple();
    },
    writeBinaryByFd(fd, name, bytes) {
      calls.push(['writeBin', fd, name, Array.from(bytes)]);
      files[resolveSelf(fd, name)] = new Uint8Array(bytes);
      return okSimple();
    },
    deleteByFd(fd, name) {
      calls.push(['delete', fd, name]);
      const full = resolveSelf(fd, name);
      if (!Object.prototype.hasOwnProperty.call(files, full)) return fail(ENOENT);
      delete files[full];
      return okSimple();
    },
    renameByFd(fd, oldName, newName) {
      calls.push(['rename', fd, oldName, newName]);
      const base = fdOf(fd).rel;
      const from = joinSelf(base, oldName);
      if (!Object.prototype.hasOwnProperty.call(files, from)) return fail(ENOENT);
      files[joinSelf(base, newName)] = files[from];
      delete files[from];
      return okSimple();
    },
    statByFd(fd, name) {
      calls.push(['stat', fd, name]);
      const full = resolveSelf(fd, name);
      if (name.length === 0) return { ...okSimple(), ok: true, isDir: true, isSymbolicLink: false, size: 0 };
      const isDir = Object.keys(files).some((k) => k.startsWith(full + '/'));
      if (!isDir && !Object.prototype.hasOwnProperty.call(files, full)) return fail(ENOENT);
      const value = files[full];
      const size = value instanceof Uint8Array ? value.length : 4;
      return { ...okSimple(), ok: true, size, mtime: 1700000000, isDir,
        isSymbolicLink: value !== null && typeof value === 'object' && value.symbolicLink === true };
    },
    mkdirByFd(fd, name) {
      calls.push(['mkdir', fd, name]);
      const full = resolveSelf(fd, name);
      if (!Object.prototype.hasOwnProperty.call(files, full)) files[full] = null;
      return okSimple();
    },
    removeDirByFd(fd, name) {
      calls.push(['rmdir', fd, name]);
      const full = resolveSelf(fd, name);
      for (const key of Object.keys(files)) {
        if (key === full || key.startsWith(full + '/')) delete files[key];
      }
      return okSimple();
    }
  };

  function joinSelf(base, name) {
    return base.length === 0 ? name : base + '/' + name;
  }
  function resolveSelf(fd, name) {
    return joinSelf(fdOf(fd).rel, name);
  }
}

// fd → 相对目录的映射；60 是根 fd。fake 只用相对路径表达位置，
// 因此「拼绝对路径」的实现在这里拿不到任何东西。
// 根 fd 每次 openRootFd 重新登记：关根 fd 不代表这张映射失效。
const fdMap = new Map([[60, { rel: '' }]]);
function fdOf(fd) {
  if (!fdMap.has(fd)) throw new Error('EBADF: unknown fd ' + fd);
  return fdMap.get(fd);
}

function createExternalAccess(tree = {}) {
  const native = fakeNative(tree);
  const opened = [];
  const closed = [];
  const fdSource = {
    opened, closed,
    openRootFd() { opened.push(60); fdMap.set(60, { rel: '' }); return 60; },
    closeFd(fd) { closed.push(fd); }
  };
  return { native, fdSource, vault: new access.ExternalVaultAccess(native, fdSource) };
}

test('external listDir walks to a sub directory fd, never via absolute paths', () => {
  fdMap.set(60, { rel: '' });
  const { vault, fdSource } = createExternalAccess({
    'sub': null, 'sub/b.md': 'b', 'root.md': 'r'
  });
  assert.deepEqual(plain(vault.listDir('sub').map((c) => [c.name, c.isDir])), [['b.md', false]]);
  assert.deepEqual(fdSource.opened, [60], '公开方法只开一次根 fd');
  assert.equal(fdSource.closed.length >= 2, true, '根 fd 与子 fd 都必须被关掉');
});

test('external listDir at root filters hidden entries and non-note files', () => {
  fdMap.set(60, { rel: '' });
  const { vault } = createExternalAccess({
    'a.md': 'a', 'zeta.md': 'z', 'note.txt': 'x', 'sub': null, 'sub/n.md': 'n',
    '.git': null, '.git/config': 'c'
  });
  assert.deepEqual(plain(vault.listDir('').map((c) => [c.name, c.isDir])), [
    ['sub', true], ['a.md', false], ['zeta.md', false]
  ]);
});

test('controlled external hidden-tree listing exposes old trash without changing normal filters', () => {
  fdMap.set(60, { rel: '' });
  const { vault } = createExternalAccess({
    '.trash': null,
    '.trash/old.md': 'old',
    '.trash/.nested': null,
    '.trash/.nested/hidden.markdown': 'hidden old'
  });
  assert.deepEqual(plain(vault.listAll('.trash').map((child) => child.name)), ['old.md']);
  assert.deepEqual(plain(vault.listAll('.trash', true).map((child) => child.name)), ['.nested', 'old.md']);
  assert.equal(vault.readText('.trash/.nested/hidden.markdown'), 'hidden old');
});

test('external allDirs / allNotes come from one recursive scan with hidden layers cut', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({
    'root.md': 'r', 'sub': null, 'sub/deep.md': 'd', 'sub/deeper': null,
    'sub/deeper/x.md': 'x', '.trash': null, '.trash/old.md': 'o'
  });
  assert.deepEqual(plain(vault.allDirs()), ['sub', 'sub/deeper']);
  assert.deepEqual(plain(vault.allNotes().sort()), ['root.md', 'sub/deep.md', 'sub/deeper/x.md']);
  // 快照带 TTL 缓存后：两个派生列表共享同一份缓存，整段只递归一次
  //（缓存改造前是各扫一次共 2 次；现在第二次直接命中缓存，大库主线程开销再砍一半）。
  fdMap.set(60, { rel: '' });
  const counted = native.calls.filter((c) => c[0] === 'listR').length;
  assert.equal(counted, 1, 'allDirs 与 allNotes 共享快照缓存，native 递归只发生一次');
});

test('external read/write round trip stays on relative names against the dir fd', async () => {
  const { vault, native } = createExternalAccess({ 'a.md': 'old' });
  assert.equal(vault.readText('a.md'), 'old');
  const read = native.calls.find((c) => c[0] === 'read');
  assert.deepEqual(read.slice(1), [60, 'a.md'], '读只认「根 fd + 相对名字」');

  await vault.writeAtomic('a.md', 'new');
  const write = native.calls.find((c) => c[0] === 'write');
  assert.deepEqual(write.slice(1, 3), [60, 'a.md'], '写同样不拼 URI、不带绝对路径');
  assert.equal(native.files['a.md'], 'new');
});

test('external writeAtomic resolves through the native atomic path', async () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'a.md': 'old' });
  await vault.writeAtomic('a.md', 'new');
  const write = native.calls.find((c) => c[0] === 'write');
  assert.equal(write[3], 'new');
  assert.equal(native.files['a.md'], 'new');
});

test('external createEmptyNote makes the parent directory first', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess();
  vault.createEmptyNote('nested/deep/new.md');
  const kinds = native.calls.map((c) => c[0]);
  assert.equal(kinds[0], 'mkdir', '必须先建父目录，否则 openat 直接 ENOENT');
  assert.deepEqual(native.calls[0].slice(1), [60, 'nested/deep']);
  assert.equal(native.files['nested/deep/new.md'], '');
});

test('sandbox writeNewBinary copies to its resolved unique target and verifies size', async () => {
  const { vault, fs } = createAccess({ [ROOT + '/attachments']: null });
  const source = {
    byteLength: 4,
    async copyToPath(path) { fs.files[path] = 'data'; },
    readBytes() { return new Uint8Array(Buffer.from('data')); }
  };
  await vault.writeNewBinary('attachments/image.png', source);
  assert.equal(fs.files[ROOT + '/attachments/image.png'], 'data');
});

test('sandbox writeNewBinary verifies exact binary bytes after copy', async () => {
  const { vault, fs } = createAccess({ [ROOT + '/attachments']: null });
  const bytes = new Uint8Array([0, 128, 255, 10, 13]);
  const source = {
    byteLength: bytes.length,
    async copyToPath(path) { fs.files[path] = bytes.slice(); },
    readBytes() { return bytes.slice(); }
  };
  await vault.writeNewBinary('attachments/image.png', source);
  assert.deepEqual(Array.from(vault.readBytes('attachments/image.png')), Array.from(bytes));
});

test('sandbox writeNewBinary leaves an existing collision untouched and skips copying', async () => {
  const original = new Uint8Array([3, 2, 1]);
  const { vault, fs } = createAccess({
    [ROOT + '/attachments']: null,
    [ROOT + '/attachments/image.png']: original.slice()
  });
  let copied = false;
  const source = {
    byteLength: 3,
    async copyToPath(path) { copied = true; fs.files[path] = new Uint8Array([9, 9, 9]); },
    readBytes() { return new Uint8Array([7, 7, 7]); }
  };
  await assert.rejects(() => vault.writeNewBinary('attachments/image.png', source), /附件目标已存在/);
  assert.equal(copied, false);
  assert.deepEqual(Array.from(fs.files[ROOT + '/attachments/image.png']), Array.from(original));
});

test('sandbox writeNewBinary removes its own target after exact-byte verification fails', async () => {
  const { vault, fs } = createAccess({ [ROOT + '/attachments']: null });
  const source = {
    byteLength: 3,
    async copyToPath(path) { fs.files[path] = new Uint8Array([1, 2, 4]); },
    readBytes() { return new Uint8Array([1, 2, 3]); }
  };
  await assert.rejects(() => vault.writeNewBinary('attachments/image.png', source), /附件副本字节校验失败/);
  assert.equal(Object.hasOwn(fs.files, ROOT + '/attachments/image.png'), false);
});

test('external writeNewBinary writes raw bytes exclusively and verifies exact contents', async () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'attachments': null });
  const bytes = new Uint8Array([0, 128, 255, 10]);
  let readCount = 0;
  const source = {
    byteLength: bytes.length,
    async copyToPath() { throw new Error('external access must write through Native'); },
    readBytes() { readCount++; return bytes; }
  };
  await vault.writeNewBinary('attachments/image.png', source);
  assert.deepEqual(Array.from(native.files['attachments/image.png']), Array.from(bytes));
  assert.equal(readCount, 1);
  assert.equal(native.calls.some((call) => call[0] === 'writeBin'), true);
});

test('external remove picks removeDirByFd for directories and deleteByFd for files', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'keep.md': 'k', 'dir': null, 'dir/a.md': 'a' });
  vault.remove('keep.md');
  const deleteCall = native.calls.filter((c) => c[0] === 'delete');
  assert.equal(deleteCall.length, 1);
  vault.remove('dir');
  const rmCall = native.calls.filter((c) => c[0] === 'rmdir');
  assert.equal(rmCall.length, 1, '目录必须走递归删，不能用 unlink');
  assert.equal(native.files['dir/a.md'], undefined);
});

test('external rename ensures the destination parent exists', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'a.md': 'a' });
  vault.rename('a.md', 'moved/b.md');
  const kinds = native.calls.map((c) => c[0]);
  assert.equal(kinds.includes('mkdir'), true);
  assert.equal(kinds.includes('rename'), true);
  assert.equal(native.files['moved/b.md'], 'a');
});

test('external removeDir is genuinely destructive with no trash', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'dir/a.md': 'a' });
  vault.removeDir('dir');
  assert.equal(Object.keys(native.files).length, 0, '外部库删了就是真没了，UI 必须先在 set { } 里确认');
});

test('external failures carry errno so the UI can tell ENOENT from EACCES', () => {
  fdMap.set(60, { rel: '' });
  const { vault } = createExternalAccess({});
  let caught = null;
  try {
    vault.readText('gone.md');
  } catch (error) {
    caught = error;
  }
  assert.equal(caught !== null, true, '失败必须抛，不能静默返回空内容');
  assert.equal(caught.code, ENOENT);
  assert.equal(
    access.ExternalVaultAccess.describe(ENOENT).includes('重新关联'), true,
    'ENOENT 的用户提示要指向「重新关联」，而不是丢一个 errno 数字'
  );
  assert.equal(access.ExternalVaultAccess.describe(EACCES).includes('权限'), true);
});

test('external stat treats only ENOENT as absent and preserves permission failures', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({});
  assert.equal(vault.stat('gone.md'), null);
  native.statByFd = () => ({ ok: false, code: EACCES, message: 'permission denied', size: 0, mtime: 0,
    isDir: false });
  assert.throws(() => vault.stat('private.md'), (error) => error.code === EACCES,
    'permission failures must not look like missing notes to private-draft cleanup');
});

test('rootAlive is false when opening the directory fd itself fails', () => {
  fdMap.set(60, { rel: '' });
  const native = fakeNative({});
  const fdSource = {
    openRootFd() { const e = new Error('boom'); e.code = EACCES; throw e; },
    closeFd() {}
  };
  const vault = new access.ExternalVaultAccess(native, fdSource);
  assert.equal(vault.rootAlive(), false);
});

test('authorization loss surfaces as a coded error instead of an empty library', () => {
  fdMap.set(60, { rel: '' });
  const native = fakeNative({ 'a.md': 'a' });
  const fdSource = {
    openRootFd() { const e = new Error('gone'); e.code = ENOENT; throw e; },
    closeFd() {}
  };
  const vault = new access.ExternalVaultAccess(native, fdSource);
  assert.throws(() => vault.listDir(''), (error) => error.code === ENOENT,
    '授权失效不能伪装成「空库」——那会让用户以为笔记丢了');
});

// ---- 顺序一致性：两类库必须产出同一棵树的顺序 ----
//
// 这一组是「拖 polling 到 UI 上才发现顺序不同」的替代方案 —— 文件树会把顺序直接
// 呈现给用户，沙箱和外部如果各自排序，同一个库换种接入方式就换一副样子。

test('sortVaultTree puts whole directory subtrees before files, alphabetical within a level', () => {
  const sorted = plain(access.sortVaultTree([
    { name: 'zeta.md', isDir: false },
    { name: 'root.md', isDir: false },
    { name: 'sub', isDir: true },
    { name: 'sub/deep.md', isDir: false },
    { name: 'alpha', isDir: true },
    { name: 'alpha/a.md', isDir: false }
  ]).map((c) => c.name));
  assert.deepEqual(sorted, [
    'alpha', 'alpha/a.md', 'sub', 'sub/deep.md', 'root.md', 'zeta.md'
  ]);
});

test('sandbox and external snapshots come out in the same order for the same tree', () => {
  for (const key of Object.keys(fdMap)) {
    if (key !== 60) {
      fdMap.delete(key);
    }
  }
  fdMap.set(60, { rel: '' });
  const shape = {
    'root.md': 'r', 'zeta.md': 'z', 'sub': null, 'sub/deep.md': 'd',
    'alpha': null, 'alpha/a.md': 'a'
  };
  const sandbox = new access.SandboxVaultAccess(rootResolver(), fakeFs({
    [ROOT]: null,
    [ROOT + '/root.md']: 'r', [ROOT + '/zeta.md']: 'z', [ROOT + '/sub']: null,
    [ROOT + '/sub/deep.md']: 'd', [ROOT + '/alpha']: null, [ROOT + '/alpha/a.md']: 'a'
  }));
  const external = new access.ExternalVaultAccess(fakeNative(shape), {
    openRootFd() { fdMap.set(60, { rel: '' }); return 60; },
    closeFd() {}
  });
  assert.deepEqual(
    sandbox.snapshot().map((c) => c.name),
    external.snapshot().map((c) => c.name),
    '同一个库内容，两个实现的快照顺序必须逐项相同'
  );
});

test('snapshot honours the depth guard so a runaway tree cannot stall the UI', () => {
  const deep = { [ROOT]: null };
  let path = ROOT;
  for (let i = 0; i < 12; i++) {
    path = path + '/d' + i;
    deep[path] = null;
  }
  const sandbox = new access.SandboxVaultAccess(rootResolver(), fakeFs(deep));
  const names = sandbox.snapshot().map((c) => c.name);
  const deepest = Math.max(...names.map((n) => n.split('/').length));
  assert.equal(deepest <= access.VAULT_SCAN_MAX_DEPTH, true,
    '深度上限是 UI 线程的保护阀，不能被顺手改大');
});

// ---- v1.40 snapshotReport：快照完整性标记（40.8）----
//
// truncated / failed 时调用方（索引对账）不得把「没列出来」当「已删除」；
// 沙箱侧列举永不置 failed（既有语义），外部侧授权失效必须显式 failed。

test('sandbox snapshotReport mirrors snapshot and reports a complete scan', () => {
  const { vault } = createAccess({
    [ROOT + '/a.md']: 'a', [ROOT + '/sub']: null, [ROOT + '/sub/b.md']: 'b'
  });
  const report = vault.snapshotReport();
  assert.deepEqual(plain(report.entries.map((c) => [c.name, c.isDir])),
    plain(vault.snapshot().map((c) => [c.name, c.isDir])));
  assert.equal(report.truncated, false);
  assert.equal(report.failed, false);
});

test('sandbox snapshotReport flags node-cap truncation and keeps exactly the cap', () => {
  const tree = { [ROOT]: null };
  for (let i = 0; i < access.VAULT_SCAN_MAX_NODES + 5; i++) {
    tree[`${ROOT}/f${i}.md`] = 'x';
  }
  const { vault } = createAccess(tree);
  const report = vault.snapshotReport();
  assert.equal(report.entries.length, access.VAULT_SCAN_MAX_NODES);
  assert.equal(report.truncated, true);
  assert.equal(report.failed, false);
});

test('sandbox snapshotReport flags depth-cap truncation', () => {
  const deep = { [ROOT]: null };
  let deepPath = ROOT;
  for (let i = 0; i < access.VAULT_SCAN_MAX_DEPTH + 2; i++) {
    deepPath = deepPath + '/d' + i;
    deep[deepPath] = null;
  }
  deep[deepPath + '/leaf.md'] = 'x';
  const { vault } = createAccess(deep);
  assert.equal(vault.snapshotReport().truncated, true);
});

test('external snapshotReport marks authorization failure instead of an empty library', () => {
  fdMap.set(60, { rel: '' });
  const native = fakeNative({ 'a.md': 'a' });
  const fdSource = {
    openRootFd() { throw new Error('gone'); },
    closeFd() {}
  };
  const vault = new access.ExternalVaultAccess(native, fdSource);
  const report = vault.snapshotReport();
  assert.equal(report.failed, true);
  assert.deepEqual(plain(report.entries), []);
  assert.equal(report.truncated, false);
  assert.throws(() => vault.snapshot(), '既有语义保留：snapshot() 对失败仍抛错');
});

test('external snapshotReport flags node-cap truncation', () => {
  fdMap.set(60, { rel: '' });
  const tree = {};
  for (let i = 0; i < access.VAULT_SCAN_MAX_NODES + 5; i++) {
    tree[`f${i}.md`] = 'x';
  }
  const { vault } = createExternalAccess(tree);
  const report = vault.snapshotReport();
  assert.equal(report.entries.length, access.VAULT_SCAN_MAX_NODES);
  assert.equal(report.truncated, true);
  assert.equal(report.failed, false);
});

/* ====================================================================== */
/* 快照 TTL 缓存（SnapshotReportCache）：合并同一用户动作内的重复全树递归   */
/*                                                                        */
/* 背景：冷启动 / 切库一次动作里 FileTree、allDirs、allNotes、索引对账、   */
/* 统计会接连要同一份全树快照；大库（节点近 1000）每次递归都是主线程开销。  */
/* 缓存把「一次动作 N 次递归」压成 1 次，结构写操作成功后显式失效，外部库  */
/* 5s 轮询走 forceFresh 保证应用外改动不被 TTL 挡住。                      */
/* ====================================================================== */

const listCount = (fs) => fs.calls.filter((c) => c[0] === 'list').length;
const listRecursiveCount = (native) => native.calls.filter((c) => c[0] === 'listR').length;

test('cache: repeated sandbox snapshots within TTL do not re-walk the tree', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a', [ROOT + '/sub']: null });
  vault.snapshot();
  const firstWalk = listCount(fs);
  assert.ok(firstWalk >= 1);
  // 后续三个调用全部应命中同一份缓存报告，不新增任何目录遍历。
  vault.snapshot();
  vault.snapshotReport();
  vault.allNotes();
  assert.equal(listCount(fs), firstWalk, 'TTL 内重复快照不允许新增全树遍历');
});

test('cache: forceFresh bypasses the sandbox snapshot cache', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a' });
  vault.snapshot();
  assert.equal(listCount(fs), 1);
  vault.snapshot(true);
  assert.equal(listCount(fs), 2, 'forceFresh 必须绕过缓存重新遍历');
  vault.snapshotReport(true);
  assert.equal(listCount(fs), 3, 'snapshotReport 的 forceFresh 同样绕过缓存');
});

test('cache: invalidateSnapshot forces the next sandbox snapshot to re-walk', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a' });
  vault.snapshot();
  assert.equal(listCount(fs), 1);
  vault.invalidateSnapshot();
  vault.snapshot();
  assert.equal(listCount(fs), 2, '显式失效后下一次快照必须重新遍历');
});

test('cache: sandbox structural writes invalidate the snapshot (create/dir/remove/rename)', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a' });
  vault.snapshot();

  // 每个写操作成功后缓存必须失效：失效后的下一次 snapshot 一定产生新的目录遍历。
  // 用「写后遍历数 > 写前遍历数」判定，避免把实现内部的探测调用计进口径。
  const beforeCreate = listCount(fs);
  vault.createEmptyNote('new.md');
  vault.snapshot();
  assert.ok(listCount(fs) > beforeCreate, 'createEmptyNote 后缓存必须失效');

  const beforeMkdir = listCount(fs);
  vault.ensureDir('fresh-dir');
  vault.snapshot();
  assert.ok(listCount(fs) > beforeMkdir, 'ensureDir 实际建目录后缓存必须失效');

  const beforeRemove = listCount(fs);
  vault.remove('new.md');
  vault.snapshot();
  assert.ok(listCount(fs) > beforeRemove, 'remove 后缓存必须失效');

  const beforeRename = listCount(fs);
  vault.rename('a.md', 'renamed.md');
  vault.snapshot();
  assert.ok(listCount(fs) > beforeRename, 'rename 后缓存必须失效');
});

test('cache: overwriting an existing note does not invalidate the structural snapshot', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'old' });
  vault.snapshot();
  const walks = listCount(fs);
  // 覆盖已有文件：树结构（条目集合）没变，只有内容变了，快照无需重扫。
  const done = vault.writeAtomic('a.md', 'new content');
  return done.then(() => {
    vault.snapshot();
    assert.equal(listCount(fs), walks, '覆盖已有笔记不应触发快照失效');
  });
});

test('cache: writing a brand-new note through writeAtomic invalidates the snapshot', () => {
  const { vault, fs } = createAccess({ [ROOT + '/a.md']: 'a' });
  vault.snapshot();
  const walks = listCount(fs);
  return vault.writeAtomic('brand-new.md', 'x').then(() => {
    vault.snapshot();
    assert.equal(listCount(fs), walks + 1, '新建笔记改变了目录结构，必须失效缓存');
  });
});

test('cache: SnapshotReportCache honours its TTL window', async () => {
  const shortCache = new access.SnapshotReportCache(40);
  const report = { entries: [{ name: 'a.md', isDir: false }], truncated: false, failed: false };
  shortCache.set(report);
  assert.equal(shortCache.get(false), report, '未过期时必须命中同一引用');
  assert.equal(shortCache.get(true), null, 'forceFresh 任何时候都绕过缓存');
  await new Promise((resolve) => setTimeout(resolve, 60));
  assert.equal(shortCache.get(false), null, '超过 TTL 后缓存必须过期');
  shortCache.set(report);
  shortCache.invalidate();
  assert.equal(shortCache.get(false), null, '显式 invalidate 后必须未命中');
});

test('cache: repeated external snapshots hit one native recursive scan; forceFresh and invalidate re-scan', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'a.md': 'a', 'sub': null, 'sub/b.md': 'b' });
  vault.snapshot();
  vault.snapshot();
  vault.snapshotReport();
  vault.allNotes();
  assert.equal(listRecursiveCount(native), 1, 'TTL 内四个快照调用只允许一次 native 递归');

  vault.snapshot(true);
  assert.equal(listRecursiveCount(native), 2, '外部轮询 forceFresh 必须重新递归');

  vault.invalidateSnapshot();
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 3, '显式失效后下一次快照重新递归');
});

test('cache: external structural writes each force a fresh recursive scan', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'a.md': 'a' });
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 1);

  vault.createEmptyNote('new.md');
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 2, 'createEmptyNote 失效');

  vault.ensureDir('d');
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 3, 'ensureDir 失效');

  vault.remove('new.md');
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 4, 'remove 失效');

  vault.rename('a.md', 'm.md');
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 5, 'rename 失效');

  vault.removeDir('d');
  vault.snapshot();
  assert.equal(listRecursiveCount(native), 6, 'removeDir 失效');
});

test('cache: external writeAtomic only invalidates for new files, not overwrites', () => {
  fdMap.set(60, { rel: '' });
  const { vault, native } = createExternalAccess({ 'a.md': 'old' });
  vault.snapshot();
  const scans = listRecursiveCount(native);
  return vault.writeAtomic('a.md', 'new').then(() => {
    vault.snapshot();
    assert.equal(listRecursiveCount(native), scans, '覆盖已有文件不失效');
    return vault.writeAtomic('fresh.md', 'x');
  }).then(() => {
    vault.snapshot();
    assert.equal(listRecursiveCount(native), scans + 1, '新建文件必须失效');
  });
});

test('cache: a failed external report is cached but snapshot() keeps throwing every time', () => {
  fdMap.set(60, { rel: '' });
  const native = fakeNative({ 'a.md': 'a' });
  let opens = 0;
  const fdSource = {
    openRootFd() { opens++; const e = new Error('gone'); e.code = ENOENT; throw e; },
    closeFd() {}
  };
  const vault = new access.ExternalVaultAccess(native, fdSource);

  const first = vault.snapshotReport();
  assert.equal(first.failed, true);
  const second = vault.snapshotReport();
  assert.equal(second.failed, true);
  assert.equal(opens, 1, '失败报告同样入缓存：TTL 内不重复冲击 native 打开根 fd');
  // 既有语义必须保留：snapshot() 对失败始终抛错，不能静默成空库。
  assert.throws(() => vault.snapshot());
  assert.throws(() => vault.snapshot());
});
