import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
import { readSourceFile } from './lib/source.mjs';

// ---------------------------------------------------------------------------
// v1.36 从 ZIP 导入：ZipImportService（行为，Node 真实 deflate 交叉验证）。
// 纯逻辑文件零 @kit 依赖，可整体 transform 后在 vm 中运行。
// ---------------------------------------------------------------------------

const serviceSource = readSourceFile(new URL('../../entry/src/main/ets/model/ZipImportService.ets', import.meta.url));
const serviceCode = transformSync(serviceSource, { loader: 'ts', format: 'cjs' }).code;
const serviceContext = vm.createContext({ module: { exports: {} } });
vm.runInContext(serviceCode, serviceContext);
const ZipImportService = serviceContext.module.exports.ZipImportService;
const ZipImportError = serviceContext.module.exports.ZipImportError;

assert.ok(typeof ZipImportService.parse === 'function', 'ZipImportService.parse 应可导出');
assert.ok(typeof ZipImportService.extract === 'function', 'ZipImportService.extract 应可导出');

// ---------------------------- 测试用 ZIP 构造器 ----------------------------

const CRC_TABLE = (() => {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) {
      c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
})();

function crc32Of(buffer) {
  let c = 0xFFFFFFFF;
  for (let i = 0; i < buffer.length; i++) {
    c = CRC_TABLE[(c ^ buffer[i]) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) >>> 0;
}

function buildZip(entries, opts = {}) {
  const chunks = [];
  const central = [];
  let offset = 0;
  for (const entry of entries) {
    const nameBuf = Buffer.from(entry.name, 'utf8');
    const data = Buffer.isBuffer(entry.data) ? entry.data : Buffer.from(entry.data || '', 'utf8');
    const method = entry.method === undefined ? 8 : entry.method;
    const flags = (entry.flags || 0) | 0x800;
    const stored = method === 8 ? zlib.deflateRawSync(data) : data;
    const crc = entry.crc === undefined ? crc32Of(data) : entry.crc;
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(flags, 6);
    local.writeUInt16LE(method, 8);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(stored.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    local.writeUInt16LE(0, 28);
    chunks.push(local, nameBuf, stored);
    const centralHeader = Buffer.alloc(46);
    centralHeader.writeUInt32LE(0x02014b50, 0);
    centralHeader.writeUInt16LE(flags, 8);
    centralHeader.writeUInt16LE(method, 10);
    centralHeader.writeUInt16LE(entry.dosTime || 0, 12);
    centralHeader.writeUInt16LE(entry.dosDate || 0, 14);
    centralHeader.writeUInt32LE(crc, 16);
    centralHeader.writeUInt32LE(stored.length, 20);
    centralHeader.writeUInt32LE(data.length, 24);
    centralHeader.writeUInt16LE(nameBuf.length, 28);
    centralHeader.writeUInt16LE(entry.extraLength || 0, 30);
    centralHeader.writeUInt16LE(entry.commentLength || 0, 32);
    centralHeader.writeUInt32LE(entry.extAttr || 0, 38);
    centralHeader.writeUInt32LE(entry.localOffset === undefined ? offset : entry.localOffset, 42);
    central.push(Buffer.concat([centralHeader, nameBuf]));
    offset += local.length + nameBuf.length + stored.length;
  }
  const centralBuf = Buffer.concat(central);
  const centralStart = offset;
  const eocd = Buffer.alloc(22);
  const count = opts.entryCount === undefined ? entries.length : opts.entryCount;
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(count, 8);
  eocd.writeUInt16LE(count, 10);
  eocd.writeUInt32LE(opts.cdSize === undefined ? centralBuf.length : opts.cdSize, 12);
  eocd.writeUInt32LE(opts.cdOffset === undefined ? centralStart : opts.cdOffset, 16);
  const comment = opts.comment ? Buffer.from(opts.comment, 'utf8') : Buffer.alloc(0);
  eocd.writeUInt16LE(comment.length, 20);
  return Buffer.concat([...chunks, centralBuf, eocd, comment]);
}

function createMockReader(buffer) {
  const bytes = new Uint8Array(buffer);
  return {
    size: async () => bytes.length,
    readAt: async (offset, length) => bytes.slice(offset, offset + length)
  };
}

function createMockWriter() {
  const files = new Map();
  const order = [];
  return {
    files,
    order,
    writeFile: async (relativePath, data) => {
      order.push(relativePath);
      files.set(relativePath, Buffer.from(data));
    }
  };
}

const nodeInflate = {
  inflateRaw: async (compressed) => new Uint8Array(zlib.inflateRawSync(Buffer.from(compressed)))
};

async function parseKind(zipBuffer, limits) {
  try {
    await ZipImportService.parse(createMockReader(zipBuffer), limits || ZipImportService.DEFAULT_LIMITS);
    return null;
  } catch (error) {
    return error.kind || `no-kind:${error.message}`;
  }
}

async function parseError(zipBuffer, limits) {
  try {
    await ZipImportService.parse(createMockReader(zipBuffer), limits || ZipImportService.DEFAULT_LIMITS);
    return null;
  } catch (error) {
    return error;
  }
}

async function extractKind(zipBuffer, parsed, writer, hooks) {
  try {
    await ZipImportService.extract(createMockReader(zipBuffer), writer || createMockWriter(),
      nodeInflate, parsed, hooks || {});
    return null;
  } catch (error) {
    return error.kind || `no-kind:${error.message}`;
  }
}

const smallLimits = {
  maxEntries: 5000,
  maxTotalUncompressed: 512 * 1024 * 1024,
  maxSingleUncompressed: 64 * 1024 * 1024,
  maxNameBytes: 1024
};

// vm realm 与断言侧原型不同，JSON 往返归一后再比较。
const plain = (value) => JSON.parse(JSON.stringify(value));

// ------------------------------- parse 行为 -------------------------------

test('v1.36 parse 统计笔记/图片/跳过文件并给出唯一顶层文件夹', async () => {
  const zip = buildZip([
    { name: 'MyVault/' },
    { name: 'MyVault/note.md', data: '# 笔记' },
    { name: 'MyVault/sub/图片.png', data: Buffer.from([0x89, 0x50, 0x4E, 0x47]) },
    { name: 'MyVault/other.txt', data: 'misc' },
    { name: 'MyVault/.git/config', data: 'hidden' },
    { name: 'MyVault/.trash/deleted.md', data: 'hidden' },
    { name: 'outside.md' }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.noteCount, 2);
  assert.equal(parsed.imageCount, 1);
  assert.equal(parsed.skippedCount, 1); // other.txt；隐藏项与目录不计
  assert.equal(parsed.topFolder, ''); // 既有 MyVault/ 又有根级 outside.md
  assert.equal(parsed.totalUncompressed > 0, true);
  const names = parsed.entries.map((entry) => entry.name).sort();
  assert.deepEqual(plain(parsed.entries.map((entry) => entry.name).sort()),
    ['MyVault/note.md', 'MyVault/sub/图片.png', 'outside.md']);
});

test('v1.36 parse 顶层文件夹唯一且无根级文件时返回该文件夹名', async () => {
  const zip = buildZip([
    { name: '我的库/' },
    { name: '我的库/a.md', data: 'a' },
    { name: '我的库/deep/b/b.md', data: 'b' }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.topFolder, '我的库');
  assert.equal(parsed.noteCount, 2);
});

test('v1.36 parse 全根级文件时 topFolder 为空串', async () => {
  const zip = buildZip([{ name: 'a.md', data: 'a' }, { name: 'img/pic.jpg', data: 'x' }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.topFolder, '');
});

test('v1.36 parse 两个不同顶层文件夹时 topFolder 为空串', async () => {
  const zip = buildZip([{ name: 'A/a.md', data: 'a' }, { name: 'B/b.md', data: 'b' }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.topFolder, '');
});

test('v1.36 parse 跳过目录条目不要求其本地文件头有效', async () => {
  // 目录条目在 parse 阶段即被跳过（不读本地文件头），常规 ZIP 中目录条目带头也不受影响。
  const zip = buildZip([{ name: 'dir/' }, { name: 'dir/a.md', data: 'a' }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.noteCount, 1);
  assert.equal(parsed.entries.length, 1);
});

test('v1.36 EOCD 注释存在时仍能定位（含伪签名）', async () => {
  const zip = buildZip(
    [{ name: 'a.md', data: 'a' }],
    { comment: '尾注 PK\u0005\u0006 嵌入注释中不应干扰' }
  );
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.noteCount, 1);
});

// ------------------------------- 安全校验 ---------------------------------

test('v1.36 36.5 拒绝 .. 越级、绝对路径、反斜杠、盘符、空段与 . 段', async () => {
  const bad = [
    { name: '../evil.md', data: 'x' },
    { name: 'a/../../evil.md', data: 'x' },
    { name: '/abs.md', data: 'x' },
    { name: 'a\\b.md', data: 'x' },
    { name: 'C:drive.md', data: 'x' },
    { name: 'a//b.md', data: 'x' },
    { name: 'a/./b.md', data: 'x' },
    { name: './a.md', data: 'x' }
  ];
  for (const entry of bad) {
    const zip = buildZip([entry]);
    assert.equal(await parseKind(zip), 'unsafe', `条目 ${entry.name} 应判 unsafe`);
  }
});

test('v1.36 36.5 拒绝控制字符与超长条目名', async () => {
  const control = buildZip([{ name: 'a\u0000b.md', data: 'x' }]);
  assert.equal(await parseKind(control), 'unsafe');
  const longLimits = Object.assign({}, smallLimits, { maxNameBytes: 10 });
  const long = buildZip([{ name: 'aaaaaaaaaaaa.md', data: 'x' }]);
  assert.equal(await parseKind(long, longLimits), 'over_limit');
});

test('v1.36 36.5 拒绝加密条目', async () => {
  const zip = buildZip([{ name: 'a.md', data: 'x', flags: 0x1 }]);
  assert.equal(await parseKind(zip), 'encrypted');
});

test('v1.36 36.5 拒绝不支持的压缩方法', async () => {
  const zip = buildZip([{ name: 'a.md', data: 'x', method: 12 }]);
  assert.equal(await parseKind(zip), 'corrupt');
});

test('v1.36 36.5 拒绝符号链接条目', async () => {
  const zip = buildZip([{ name: 'link.md', data: '/target', extAttr: (0xA1FF << 16) >>> 0 }]);
  assert.equal(await parseKind(zip), 'unsafe');
});

test('v1.36 36.5 拒绝 ZIP64 标记与多盘分卷', async () => {
  // 把中央目录首条目的 uncompressedSize 改成 0xFFFFFFFF（ZIP64 标记）
  const crafted = buildZip([{ name: 'a.md', data: 'x' }]);
  const cdStart = crafted.readUInt32LE(crafted.length - 6);
  crafted.writeUInt32LE(0xFFFFFFFF, cdStart + 24);
  assert.equal(await parseKind(crafted), 'over_limit');

  // 多盘分卷：diskStart !== 0 → corrupt
  const multiDisk = buildZip([{ name: 'a.md', data: 'x' }]);
  const cdStart2 = multiDisk.readUInt32LE(multiDisk.length - 6);
  multiDisk.writeUInt16LE(1, cdStart2 + 34);
  assert.equal(await parseKind(multiDisk), 'corrupt');
});

test('v1.36 36.5 条目数 / 单文件 / 总量上限', async () => {
  const two = buildZip([{ name: 'a.md', data: 'x' }, { name: 'b.md', data: 'y' }]);
  const entryLimit = Object.assign({}, smallLimits, { maxEntries: 1 });
  assert.equal(await parseKind(two, entryLimit), 'over_limit');

  const big = buildZip([{ name: 'a.md', data: 'x'.repeat(20) }]);
  const singleLimit = Object.assign({}, smallLimits, { maxSingleUncompressed: 10 });
  assert.equal(await parseKind(big, singleLimit), 'over_limit');

  const pair = buildZip([{ name: 'a.md', data: 'x'.repeat(10) }, { name: 'b.md', data: 'y'.repeat(10) }]);
  const totalLimit = Object.assign({}, smallLimits, { maxTotalUncompressed: 15 });
  assert.equal(await parseKind(pair, totalLimit), 'over_limit');
});

test('备份超限报错点名文件与大小（2026-11-24 用户反馈）', async () => {
  // 单文件超限：错误信息必须包含条目名、实际大小与上限值，不许再只说「超出大小上限」。
  const big = buildZip([{ name: '我的库/attachments/录像.mp4', data: 'x'.repeat(20) }]);
  const singleLimit = Object.assign({}, smallLimits, { maxSingleUncompressed: 10 });
  const singleError = await parseError(big, singleLimit);
  assert.equal(singleError.kind, 'over_limit');
  assert.match(singleError.message, /我的库\/attachments\/录像\.mp4/);
  assert.match(singleError.message, /解压后约 20 字节/);
  assert.match(singleError.message, /超过单文件上限 10 字节/);

  // 总量超限：包含累计总量与上限值。
  const pair = buildZip([{ name: 'a.md', data: 'x'.repeat(10) }, { name: 'b.md', data: 'y'.repeat(10) }]);
  const totalLimit = Object.assign({}, smallLimits, { maxTotalUncompressed: 15 });
  const totalError = await parseError(pair, totalLimit);
  assert.equal(totalError.kind, 'over_limit');
  assert.match(totalError.message, /约 20 字节/);
  assert.match(totalError.message, /上限 15 字节/);

  // 条目数超限：包含实际条目数与上限值。
  const two = buildZip([{ name: 'a.md', data: 'x' }, { name: 'b.md', data: 'y' }]);
  const entryLimit = Object.assign({}, smallLimits, { maxEntries: 1 });
  const entryError = await parseError(two, entryLimit);
  assert.equal(entryError.kind, 'over_limit');
  assert.match(entryError.message, /2 个条目/);
  assert.match(entryError.message, /上限 1/);

  // formatBytes：1024 进制；GB 两位 / MB、KB 一位小数 / 不足 1KB 显示字节数。
  assert.equal(ZipImportService.formatBytes(128 * 1024 * 1024), '128.0 MB');
  assert.equal(ZipImportService.formatBytes(1024 * 1024 * 1024), '1.00 GB');
  assert.equal(ZipImportService.formatBytes(1536), '1.5 KB');
  assert.equal(ZipImportService.formatBytes(512), '512 字节');
  assert.equal(ZipImportService.formatBytes(20), '20 字节');
});

test('v1.36 不是笔记库 ZIP（无 Markdown）或空 ZIP 时拒绝', async () => {
  const onlyText = buildZip([{ name: 'a.txt', data: 'x' }]);
  assert.equal(await parseKind(onlyText), 'not_vault');
  const onlyImage = buildZip([{ name: 'a.png', data: 'x' }]);
  assert.equal(await parseKind(onlyImage), 'not_vault');
  const empty = buildZip([], { entryCount: 0 });
  assert.equal(await parseKind(empty), 'not_vault');
});

test('v1.36 非法 / 截断 ZIP 报 corrupt', async () => {
  assert.equal(await parseKind(Buffer.from('这不是一个zip文件，真的不是')), 'corrupt');
  assert.equal(await parseKind(Buffer.alloc(10)), 'corrupt');
  const zip = buildZip([{ name: 'a.md', data: 'x' }]);
  assert.equal(await parseKind(zip.subarray(0, zip.length - 8)), 'corrupt');
  const badCdOffset = buildZip([{ name: 'a.md', data: 'x' }], { cdOffset: 1 });
  assert.equal(await parseKind(badCdOffset), 'corrupt');
});

// ------------------------------- extract 行为 -----------------------------

test('v1.36 36.4 extract 只写笔记与图片并保持相对结构（含中文）', async () => {
  const noteText = '# 标题\n\n正文';
  const pngBytes = Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);
  const zip = buildZip([
    { name: 'MyVault/' },
    { name: 'MyVault/笔记.md', data: noteText },
    { name: 'MyVault/attachments/图 1.png', data: pngBytes, method: 0 },
    { name: 'MyVault/.skip.md', data: 'hidden' },
    { name: 'MyVault/other.txt', data: 'skip' }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  const writer = createMockWriter();
  const written = await ZipImportService.extract(createMockReader(zip), writer, nodeInflate, parsed, {});
  assert.equal(written, 2);
  assert.deepEqual(writer.order, ['MyVault/笔记.md', 'MyVault/attachments/图 1.png']);
  assert.equal(writer.files.get('MyVault/笔记.md').toString('utf8'), noteText);
  assert.deepEqual(writer.files.get('MyVault/attachments/图 1.png'), pngBytes);
});

test('v1.36 36.7 extract 每条目回报进度', async () => {
  const zip = buildZip([{ name: 'a.md', data: '1' }, { name: 'b.md', data: '2' }, { name: 'c.md', data: '3' }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  const progress = [];
  await ZipImportService.extract(createMockReader(zip), createMockWriter(), nodeInflate, parsed, {
    onProgress: (done, total) => progress.push([done, total])
  });
  assert.deepEqual(progress, [[1, 3], [2, 3], [3, 3]]);
});

test('v1.36 36.5 extract 在条目间响应取消', async () => {
  const zip = buildZip([{ name: 'a.md', data: '1' }, { name: 'b.md', data: '2' }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  const writer = createMockWriter();
  let checks = 0;
  const kind = await extractKind(zip, parsed, writer, {
    isCancelled: () => {
      checks++;
      return checks > 1;
    }
  });
  assert.equal(kind, 'cancelled');
  assert.equal(writer.order.length, 1); // 第一条已写入，第二条开始前取消
});

test('v1.36 36.7 extract 校验 CRC 与长度，损坏时报 corrupt', async () => {
  const badCrc = buildZip([{ name: 'a.md', data: 'x', crc: 0xDEADBEEF }]);
  const parsedCrc = await ZipImportService.parse(createMockReader(badCrc), ZipImportService.DEFAULT_LIMITS);
  assert.equal(await extractKind(badCrc, parsedCrc), 'corrupt');

  // 本地文件头签名错误 → corrupt
  const zip = buildZip([{ name: 'a.md', data: 'x' }]);
  zip.writeUInt32LE(0x11111111, 0);
  const parsedBad = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(await extractKind(zip, parsedBad), 'corrupt');
});

test('v1.36 crc32 与标准测试向量一致', () => {
  assert.equal(ZipImportService.crc32(new TextEncoder().encode('123456789')), 0xCBF43926);
  assert.equal(ZipImportService.crc32(new Uint8Array(0)), 0);
});

test('v1.36 36.2 分类覆盖 markdown 大小写与全部支持图片扩展名', () => {
  assert.equal(ZipImportService.classifyEntryName('a.md'), 'note');
  assert.equal(ZipImportService.classifyEntryName('a.MD'), 'note');
  assert.equal(ZipImportService.classifyEntryName('a.markdown'), 'note');
  assert.equal(ZipImportService.classifyEntryName('dir/b.PNG'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.JPG'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.jpeg'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.gif'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.webp'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.svg'), 'image');
  assert.equal(ZipImportService.classifyEntryName('b.txt'), 'skip');
  assert.equal(ZipImportService.classifyEntryName('b'), 'skip');
  assert.equal(ZipImportService.classifyEntryName('.md'), 'skip');
  assert.equal(ZipImportService.classifyEntryName('b.md/'), 'skip');
});

// ---------------------------- v1.72 mtime 保真 ----------------------------

// 2026-06-15（DOS 日期位：年自 1980 起）
const DOS_DATE_20260615 = ((2026 - 1980) << 9) | (6 << 5) | 15;

test('v1.72 parse 读取 central directory DOS 时间并按本地时区解码为 Epoch 毫秒', async () => {
  const dosTime = (14 << 11) | (30 << 5) | (20 >> 1); // 14:30:20（2 秒粒度）
  const zip = buildZip([{ name: 'a.md', data: 'x', dosDate: DOS_DATE_20260615, dosTime }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.entries[0].modifiedAtMs, new Date(2026, 5, 15, 14, 30, 20).getTime());
});

test('v1.72 parse 非法 DOS 时间（13 月）回退为 0', async () => {
  const badDate = ((2026 - 1980) << 9) | (13 << 5) | 1;
  const zip = buildZip([{ name: 'a.md', data: 'x', dosDate: badDate, dosTime: 0 }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.entries[0].modifiedAtMs, 0);
});

test('v1.72 72.2 extract preserveMtime 逐条目回填；时间为 0 的条目跳过', async () => {
  const goodTime = (9 << 11) | (0 << 5) | 0; // 09:00:00
  const zip = buildZip([
    { name: 'a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: goodTime },
    { name: 'b.md', data: '2' } // DOS 时间为 0 → modifiedAtMs 0 → 不回填
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  const base = createMockWriter();
  const restored = [];
  const writer = {
    writeFile: base.writeFile,
    setModifiedTime: (relativePath, modifiedAtMs) => restored.push([relativePath, modifiedAtMs])
  };
  const written = await ZipImportService.extract(createMockReader(zip), writer, nodeInflate, parsed,
    { preserveMtime: true });
  assert.equal(written, 2);
  assert.deepEqual(restored, [['a.md', new Date(2026, 5, 15, 9, 0, 0).getTime()]]);
});

test('v1.72 72.3 未开 preserveMtime 不调用 setModifiedTime；writer 未实现该方法时不崩', async () => {
  const zip = buildZip([{ name: 'a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: 0 }]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  let called = 0;
  const countingWriter = {
    writeFile: createMockWriter().writeFile,
    setModifiedTime: () => { called++; }
  };
  await ZipImportService.extract(createMockReader(zip), countingWriter, nodeInflate, parsed, {});
  assert.equal(called, 0);
  // writer 未实现 setModifiedTime（可选方法）且开启 preserveMtime：不抛错，照常写文件
  const written = await ZipImportService.extract(createMockReader(zip), createMockWriter(), nodeInflate,
    parsed, { preserveMtime: true });
  assert.equal(written, 1);
});

// ---------------------- v1.72 方案 B：yaoshi-mtime.json ----------------------

test('v1.72 方案 B parse 默认 profile 捕获时间表候选：不进 entries、不计 skippedCount', async () => {
  const manifest = JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: 1750000000000 }] });
  const zip = buildZip([
    { name: 'a.md', data: '1' },
    { name: 'yaoshi-mtime.json', data: manifest }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.entries.length, 1);
  assert.equal(parsed.entries[0].name, 'a.md');
  assert.equal(parsed.skippedCount, 0);
  assert.equal(parsed.noteCount, 1);
  assert.equal(parsed.manifestCandidate.name, 'yaoshi-mtime.json');
  assert.equal(parsed.manifestCandidate.kind, 'skip');
});

test('v1.72 方案 B parse 显式 profile 未开 readMtimeManifest：候选为 null，.json 回归 v1.36 skip 计数', async () => {
  const manifest = JSON.stringify({ version: 1, files: [] });
  const zip = buildZip([
    { name: 'a.md', data: '1' },
    { name: 'yaoshi-mtime.json', data: manifest }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS, {
    allowHiddenEntries: false,
    acceptAllFiles: false,
    requireMarkdown: true
  });
  assert.equal(parsed.manifestCandidate, null);
  assert.equal(parsed.skippedCount, 1);
});

test('v1.72 方案 B extract 时间表优先于 DOS；未覆盖条目回落 DOS；stored 时间表也能读', async () => {
  const goodTime = (9 << 11) | (0 << 5) | 0; // 09:00:00
  const dosMtime = new Date(2026, 5, 15, 9, 0, 0).getTime();
  const manifest = JSON.stringify({
    version: 1,
    files: [
      { path: 'a.md', mtimeMs: 1750000000000 },
      { path: 'sub/b.md', mtimeMs: 1740000000000 }
    ]
  });
  const zip = buildZip([
    { name: 'a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: goodTime },
    { name: 'sub/b.md', data: '2', dosDate: DOS_DATE_20260615, dosTime: goodTime },
    { name: 'c.md', data: '3', dosDate: DOS_DATE_20260615, dosTime: goodTime },
    { name: 'yaoshi-mtime.json', data: manifest, method: 0 } // stored 条目
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.topFolder, '');
  const base = createMockWriter();
  const restored = [];
  const writer = {
    writeFile: base.writeFile,
    setModifiedTime: (relativePath, modifiedAtMs) => restored.push([relativePath, modifiedAtMs])
  };
  await ZipImportService.extract(createMockReader(zip), writer, nodeInflate, parsed,
    { preserveMtime: true });
  assert.equal(base.files.size, 3); // 时间表本身不落盘
  assert.deepEqual(restored.sort(), [
    ['a.md', 1750000000000],
    ['c.md', dosMtime],
    ['sub/b.md', 1740000000000]
  ]);
});

test('v1.72 方案 B topFolder 前缀注册：ZIP 整体套一层目录时时间表仍命中', async () => {
  const manifest = JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: 1750000000000 }] });
  const zip = buildZip([
    { name: 'payload/a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: 0 },
    { name: 'payload/yaoshi-mtime.json', data: manifest }
  ]);
  const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
  assert.equal(parsed.topFolder, 'payload');
  assert.equal(parsed.manifestCandidate.name, 'payload/yaoshi-mtime.json');
  const base = createMockWriter();
  const restored = [];
  const writer = {
    writeFile: base.writeFile,
    setModifiedTime: (relativePath, modifiedAtMs) => restored.push([relativePath, modifiedAtMs])
  };
  await ZipImportService.extract(createMockReader(zip), writer, nodeInflate, parsed,
    { preserveMtime: true });
  // DOS 时间为 0，若无时间表命中则不会回填；此处证明前缀注册生效
  assert.deepEqual(restored, [['payload/a.md', 1750000000000]]);
});

test('v1.72 方案 B 时间表非法（版本 / 坏 JSON / 不安全路径 / 非法 mtime / CRC）逐项回落 DOS', async () => {
  const goodTime = (9 << 11) | (0 << 5) | 0; // 09:00:00
  const dosMtime = new Date(2026, 5, 15, 9, 0, 0).getTime();
  const cases = [
    { label: 'version', data: JSON.stringify({ version: 2, files: [{ path: 'a.md', mtimeMs: 1750000000000 }] }) },
    { label: 'badjson', data: '{"version":1,"files":[' },
    { label: 'unsafe-path', data: JSON.stringify({ version: 1, files: [{ path: '../a.md', mtimeMs: 1750000000000 }] }) },
    { label: 'null-mtime', data: JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: null }] }) },
    { label: 'zero-mtime', data: JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: 0 }] }) },
    { label: 'future-mtime', data: JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: 99999999999999 }] }) },
    { label: 'files-not-array', data: JSON.stringify({ version: 1, files: 'x' }) }
  ];
  for (const item of cases) {
    const zip = buildZip([
      { name: 'a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: goodTime },
      { name: 'yaoshi-mtime.json', data: item.data }
    ]);
    const parsed = await ZipImportService.parse(createMockReader(zip), ZipImportService.DEFAULT_LIMITS);
    const restored = [];
    const writer = {
      writeFile: createMockWriter().writeFile,
      setModifiedTime: (relativePath, modifiedAtMs) => restored.push([relativePath, modifiedAtMs])
    };
    await ZipImportService.extract(createMockReader(zip), writer, nodeInflate, parsed,
      { preserveMtime: true });
    assert.deepEqual(restored, [['a.md', dosMtime]], `case ${item.label} 应回落 DOS 时间`);
  }
  // CRC 不一致：整表忽略
  const crcZip = buildZip([
    { name: 'a.md', data: '1', dosDate: DOS_DATE_20260615, dosTime: goodTime },
    {
      name: 'yaoshi-mtime.json',
      data: JSON.stringify({ version: 1, files: [{ path: 'a.md', mtimeMs: 1750000000000 }] }),
      crc: 12345
    }
  ]);
  const crcParsed = await ZipImportService.parse(createMockReader(crcZip), ZipImportService.DEFAULT_LIMITS);
  const crcRestored = [];
  const crcWriter = {
    writeFile: createMockWriter().writeFile,
    setModifiedTime: (relativePath, modifiedAtMs) => crcRestored.push([relativePath, modifiedAtMs])
  };
  await ZipImportService.extract(createMockReader(crcZip), crcWriter, nodeInflate, crcParsed,
    { preserveMtime: true });
  assert.deepEqual(crcRestored, [['a.md', dosMtime]]);
});

test('v1.72 72.1/72.2 导出侧时间表写入与导入侧 manifest/DOS 接线（源断言）', () => {
  const deviceSource = readSourceFile(new URL('../../entry/src/main/ets/model/ZipImportDevice.ets', import.meta.url));
  const shareSource = readSourceFile(new URL('../../entry/src/main/ets/model/ShareArchiveService.ets', import.meta.url));
  // TempVaultZipWriter.setModifiedTime：纵深防御路径解析 + utimes + 失败仅 hilog 告警错误码（不记路径）
  assert.match(deviceSource, /setModifiedTime\(relativePath: string, modifiedAtMs: number\): void \{/);
  assert.match(deviceSource,
    /fileIo\.utimes\(TempVaultZipWriter\.resolveUnderRoot\(this\.rootDir, relativePath\), modifiedAtMs\);/);
  assert.match(deviceSource, /hilog\.warn\(0x0000, 'ZipImportDevice', '导入回填文件时间失败 %\{public\}d', err\.code\);/);
  // importZipBackup 开启 preserveMtime（重构分析 1.4 起随迁入 ZipImportFlow.ets）
  assert.match(flowSource, /\{ preserveMtime: true, onProgress: onProgress \}/);
  // 方案 B：导出侧不再回填 payload mtime，改为收集源 mtime 写 yaoshi-mtime.json 时间表
  assert.doesNotMatch(shareSource, /restorePayloadMtime/);
  assert.doesNotMatch(shareSource, /fileIo\.utimes/);
  assert.match(shareSource, /import \{ ZipImportService \} from '\.\/ZipImportService';/);
  assert.match(shareSource, /const manifest: MtimeManifest = \{\r?\n\s*version: ZipImportService\.MTIME_MANIFEST_VERSION,\r?\n\s*files: entries\r?\n\s*\};/);
  assert.match(shareSource,
    /registry\.sharePath\(payloadRel \+ '\/' \+ ZipImportService\.MTIME_MANIFEST_NAME\),\r?\n\s*JSON\.stringify\(manifest\)\);/);
  // 两类写入（收录文件 / 范围外图片）都收集源 mtime；时间表路径用 ZIP 内归档路径
  assert.match(shareSource, /const sourceMtimeMs: number = ShareArchiveService\.statMtimeMs\(vaultAccess, item\.path\);/);
  assert.match(shareSource, /manifestEntries\.push\(\{ path: item\.path, mtimeMs: sourceMtimeMs \}\);/);
  assert.match(shareSource, /const sourceMtimeMs: number = ShareArchiveService\.statMtimeMs\(vaultAccess, sourcePath\);/);
  assert.match(shareSource, /manifestEntries\.push\(\{ path: targetPath, mtimeMs: sourceMtimeMs \}\);/);
  // 时间表在 compressFile 之前写进 payload
  assert.match(shareSource,
    /ShareArchiveService\.writeMtimeManifest\(registry, payloadRel, manifestEntries\);\r?\n\s*const name: string = ShareArchiveService\.archiveName\(vaultId, folderPath\);/);
  // 导入侧：默认 profile 开 manifest 捕获；extract 读表优先、回落 DOS
  assert.match(serviceSource, /readMtimeManifest: true/);
  assert.match(serviceSource, /MTIME_MANIFEST_NAME: string = 'yaoshi-mtime\.json';/);
  assert.match(serviceSource,
    /decoded === ZipImportService\.MTIME_MANIFEST_NAME \|\|\r?\n\s*decoded\.endsWith\('\/' \+ ZipImportService\.MTIME_MANIFEST_NAME\)/);
  assert.match(serviceSource, /const restoredMtime: number = mtimeOverrides\.get\(entry\.name\) \?\? entry\.modifiedAtMs;/);
  assert.match(serviceSource, /!ZipImportService\.isSafeManifestPath\(path\) \|\|/);
});

// ---------------------------------------------------------------------------
// v1.36 Index.ets 编排与 VaultRegistry 复用（源断言：36.1–36.7 接线不回归）。
// ---------------------------------------------------------------------------

const indexSource = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const flowSource = readSourceFile(new URL('../../entry/src/main/ets/model/ZipImportFlow.ets', import.meta.url));
const registrySource = readSourceFile(new URL('../../entry/src/main/ets/model/VaultRegistry.ets', import.meta.url));

test('v1.36 36.6 Index 清理暂存残留：启动清根、弹窗关闭清状态、临时目录后缀同源', () => {
  // 2026-11-13 起临时目录后缀不再本地自抄，与 VaultRegistry 的 GIT_IMPORTING_SUFFIX 同源。
  // 重构分析 1.4 起 ZIP 导入编排迁入 model/ZipImportFlow.ets，断言同步迁移。
  assert.match(flowSource, /import \{ GIT_IMPORTING_SUFFIX, VaultRegistry \} from '\.\/VaultRegistry';/);
  // aboutToAppear 尾部：启动即清 staging 根，残留不跨启动累积
  assert.match(indexSource, /this\.startExternalVaultPolling\(\);\r?\n\s*this\.cleanupZipImportStaging\(\);/);
  // 弹窗取消/关闭同步清理 zip 解析与暂存。
  // v1.69（4fede1d 在导入弹窗内完成 Git 导入）起由 clearImportDraft 更名 clearImportDialogState，
  // GitImportDraftStore.clear() 随弹窗内闭环移除；此处同步断言新形态。
  assert.match(indexSource, /const clearImportDialogState = \(\): void => \{\r?\n\s*this\.pendingExternalDirectory = null;\r?\n\s*this\.cleanupZipImportState\(\);/);
  assert.match(indexSource, /onCancel: clearImportDialogState/);
  assert.match(indexSource, /onChooseZip: \(\): Promise<ZipChooseOutcome> => this\.chooseZipBackup\(\)/);
  assert.match(indexSource, /onImportZip: \(name: string, onProgress: \(done: number, total: number\) => void\): Promise<ZipImportOutcome> =>/);
  // Index 侧保留薄委托（懒加载 flow），流程实现在 ZipImportFlow.ets。
  assert.match(indexSource, /private zipImport\(\): ZipImportFlow \{/);
  assert.match(indexSource, /private cleanupZipImportStaging\(\): void \{/);
  assert.match(flowSource, /cleanupZipImportState\(\): void \{[\s\S]*?removeStagingFile\(this\.pendingZipStagingPath\)/);
  assert.match(flowSource, /private removePathTreeForImport\(/);
});

test('v1.36 36.1/36.2 chooseZipBackup：取消保原状态、暂存复制、解析预览与默认库名（源断言）', () => {
  // 选择器异常按取消处理（36.1：取消回到原状态，不弹失败）
  assert.match(flowSource, /catch \(_error\) \{\r?\n\s*\/\/ 选择器异常按取消处理（36\.1：取消回到原状态）\r?\n\s*picked = null;\r?\n\s*\}/);
  assert.match(flowSource, /status: 'cancelled', kind: 'corrupt', detail: '', fileName: '', summary: '', defaultVaultName: ''/);
  // 每次选择先清旧暂存与旧解析结果
  assert.match(flowSource, /this\.cleanupZipImportState\(\);\r?\n\s*const fileName: string = picked\.fileName\.length > 0 \? picked\.fileName : '备份\.zip';/);
  // staging 文件名带时间戳，避免重名覆盖
  assert.match(flowSource, /resolveZipImportStaging\('import-' \+ Date\.now\(\)\.toString\(\) \+ '\.zip'\)/);
  assert.match(flowSource, /await copyPickerZipToStaging\(picked\.uri, stagingPath\)/);
  assert.match(flowSource, /parsed = await ZipImportService\.parse\(reader, ZipImportService\.DEFAULT_LIMITS\);/);
  assert.match(flowSource, /' 篇笔记 · ' \+ parsed\.imageCount\.toString\(\) \+/);
  assert.match(flowSource, /' 张图片 · 跳过 ' \+ parsed\.skippedCount\.toString\(\) \+ ' 个其他文件'/);
  assert.match(flowSource, /defaultVaultName: (?:this\.)?registry\.uniqueVaultId\(sanitizeVaultName\(baseName\), ''\)/);
  assert.match(flowSource, /this\.pendingZipParse = parsed;\r?\n\s*this\.pendingZipStagingPath = stagingPath;/);
  // 失败清理暂存半成品并回填 failed
  assert.match(flowSource, /removeStagingFile\(stagingPath\);\r?\n\s*this\.pendingZipParse = null;/);
});

test('v1.36 36.3–36.7 importZipBackup：空间预检、隔离解压、原子登记与失败清理（源断言）', () => {
  // 弹窗状态与暂存不一致（stale）按 io 失败，不落盘；46.9 失败携带底层错误 detail
  assert.match(flowSource, /const stale: ZipImportOutcome = \{\r?\n\s*status: 'failed', kind: 'io', detail: '暂存的解析结果已失效，请重新选择 ZIP 文件', result: null\r?\n\s*\};/);
  assert.match(flowSource, /const tempId: string = (?:this\.)?registry\.uniqueVaultId\(finalId \+ GIT_IMPORTING_SUFFIX, ''\);/);
  assert.match(flowSource, /registry\.beginGitImport\(finalId, tempId\);/);
  // 36.7 空间预检：解压总量超过剩余空间按 no_space 失败，不报告虚假成功
  assert.match(flowSource, /freeBytesUnder\(resolver\.vaultsRoot\(\)\) < parsed\.totalUncompressed/);
  assert.match(flowSource, /throw new ZipImportError\('no_space', '设备存储空间不足'\);/);
  assert.match(flowSource, /fileIo\.mkdirSync\(tempDir, true\);/);
  assert.match(flowSource, /new TempVaultZipWriter\(tempDir\), new ZlibRawInflate\(\), parsed,/);
  // extract 防御：写入条数与解析结果不一致按 corrupt
  assert.match(flowSource, /if \(written !== parsed\.entries\.length\) \{\r?\n\s*throw new ZipImportError\('corrupt', 'ZIP 数据损坏'\);/);
  // 36.3 只新建、不覆盖：目标目录已存在即拒绝
  assert.match(flowSource, /if \(fileIo\.accessSync\(finalDir\)\) \{\r?\n\s*throw new ZipImportError\('io', '目标库目录已存在，拒绝覆盖'\);/);
  assert.match(flowSource, /fileIo\.renameSync\(tempDir, finalDir\);/);
  assert.match(flowSource, /const entry: VaultEntry = (?:this\.)?registry\.registerImportedLocal\(finalId\);/);
  assert.match(flowSource, /registry\.finishGitImport\(finalId, tempId\);/);
  // 成功 toast 与切库留在 Index 侧薄委托（UI 副作用不进 flow）。
  assert.match(indexSource, /'已导入 ' \+ outcome\.result\.noteCount\.toString\(\) \+ ' 篇笔记'/);
  assert.match(indexSource, /void this\.switchVault\(outcome\.result\.vaultId\);/);
  // 失败清理：删临时目录树 + 撤销导入标记（残留留给启动恢复）
  assert.match(flowSource, /this\.removePathTreeForImport\(tempDir\);/);
  assert.match(flowSource, /registry\.cleanupGitImport\(finalId, tempId\);/);
});

test('v1.36 36.6 Registry 提供本地导入登记并沿用 git 导入标记机制（源断言）', () => {
  assert.match(registrySource, /registerImportedLocal\(id: string\): VaultEntry \{/);
  assert.match(registrySource, /beginGitImport\(finalId: string, importingId: string\): void \{/);
  assert.match(registrySource, /finishGitImport\(finalId: string, importingId: string\): void \{/);
  assert.match(registrySource, /cleanupGitImport\(finalId: string, importingId: string\): void \{/);
  assert.match(registrySource, /this\.recoverGitImportResidues\(\);/);
});

// ------------------------------- v2.8 上限提高 -------------------------------

test('v2.8 DEFAULT_LIMITS 全局提高：10000 条目 / 1GB 总量 / 128MB 单文件（值 + 源 + 行为）', async () => {
  // 值断言（vm realm 内真实常量；条目名字节上限不变）
  assert.equal(ZipImportService.DEFAULT_LIMITS.maxEntries, 10000);
  assert.equal(ZipImportService.DEFAULT_LIMITS.maxTotalUncompressed, 1024 * 1024 * 1024);
  assert.equal(ZipImportService.DEFAULT_LIMITS.maxSingleUncompressed, 128 * 1024 * 1024);
  assert.equal(ZipImportService.DEFAULT_LIMITS.maxNameBytes, 1024);
  // 源断言（防回退到 v1.36 定值）
  assert.match(serviceSource, /maxEntries: 10000,/);
  assert.match(serviceSource, /maxTotalUncompressed: 1024 \* 1024 \* 1024,/);
  assert.match(serviceSource, /maxSingleUncompressed: 128 \* 1024 \* 1024,/);
  // 行为：介于旧 64MB 与新 128MB 之间的单文件按 DEFAULT_LIMITS 放行；v1.36 单文件口径按 over_limit 拒
  const big = Buffer.alloc(70 * 1024 * 1024, 0);
  const zip = buildZip([
    { name: 'MyVault/' },
    { name: 'MyVault/note.md', data: '# 笔记' },
    { name: 'MyVault/big.bin', data: big }
  ]);
  assert.equal(await parseKind(zip), null);
  const v136Single = {
    maxEntries: 10000,
    maxTotalUncompressed: 1024 * 1024 * 1024,
    maxSingleUncompressed: 64 * 1024 * 1024,
    maxNameBytes: 1024
  };
  assert.equal(await parseKind(zip, v136Single), 'over_limit');
});
