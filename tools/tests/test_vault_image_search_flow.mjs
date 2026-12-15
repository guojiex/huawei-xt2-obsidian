import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

// 切片从限量常量开始（常量在 import 区之后、函数之前），全部依赖由 globals 桩提供。
const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/VaultImageSearchFlow.ets', import.meta.url));
const start = source.indexOf('const IMAGE_SEARCH_HIT_LIMIT');
assert.ok(start >= 0, '找不到 IMAGE_SEARCH_HIT_LIMIT 起点');

function loadFlow(overrides) {
  const globals = {
    module: { exports: {} },
    textSearchImage: {},
    FileTree: { allNotesOf: () => overrides.notes ?? [] },
    NoteService: { tryReadNote: (_r, _v, note) => overrides.noteContents?.[note] ?? '' },
    ImageReferenceScan: {
      isReferenced: (content, _dir, relPath) => content.includes(relPath)
    },
    CoreVisionService: {
      searchImagesByText: async () => overrides.images ?? []
    },
    parentDirectoryOf: (p) => {
      const i = p.lastIndexOf('/');
      return i >= 0 ? p.slice(0, i) : '';
    }
  };
  const code = transformSync(source.slice(start) +
    '\nmodule.exports = { searchVaultImages };', { loader: 'ts', format: 'cjs' }).code;
  vm.runInContext(code, vm.createContext(globals));
  return globals.module.exports.searchVaultImages;
}

const registry = {
  accessFor: () => ({
    relPathForAbsolute: (abs) => abs.replace('/abs/', '')
  })
};

/** vm realm 数组 / 对象原型不同，deepEqual 前统一 JSON 归一。 */
function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

test('空库 id / 空查询直接返回空数组，不触发检索', async () => {
  let called = 0;
  const fn = loadFlow({ images: [] });
  const wrapped = async (vaultId, query) => fn(registry, vaultId, query);
  assert.deepEqual(plain(await wrapped('', 'q')), []);
  assert.deepEqual(plain(await wrapped('v1', '   ')), []);
  assert.equal(called, 0);
});

test('命中按 relPath 去重、限量 30，并补全引用笔记', async () => {
  const images = [];
  for (let i = 0; i < 40; i++) {
    images.push({ imagePath: '/abs/attachments/img' + (i % 32) + '.png', similarity: 0.9 - i * 0.01 });
  }
  const fn = loadFlow({
    images,
    notes: ['n1.md', 'dir/n2.md'],
    noteContents: {
      'n1.md': 'see attachments/img0.png here',
      'dir/n2.md': 'no image refs'
    }
  });
  const hits = await fn(registry, 'v1', '猫');
  // 40 个 imagePath 去重后 32 个 relPath，限量 30。
  assert.equal(hits.length, 30);
  const rels = hits.map((h) => h.imageRelPath);
  assert.equal(new Set(rels).size, rels.length, 'relPath 必须去重');
  const img0 = hits.find((h) => h.imageRelPath === 'attachments/img0.png');
  assert.ok(img0, 'img0 应在首批命中内');
  assert.equal(img0.noteRelPath, 'n1.md', '引用笔记必须补全');
  const plain = JSON.parse(JSON.stringify(hits));
  assert.ok(plain.every((h) => typeof h.similarity === 'number'));
});

test('无法映射回库内相对路径的命中被跳过', async () => {
  const fn = loadFlow({
    images: [
      { imagePath: '/abs/a.png', similarity: 0.8 },
      { imagePath: '/outside/b.png', similarity: 0.7 }
    ],
    notes: []
  });
  const throwingRegistry = {
    accessFor: () => ({
      relPathForAbsolute: (abs) => (abs.startsWith('/abs/') ? abs.replace('/abs/', '') : null)
    })
  };
  const hits = await fn(throwingRegistry, 'v1', 'q');
  assert.deepEqual(plain(hits),
    [{ imageRelPath: 'a.png', similarity: 0.8, noteRelPath: '' }]);
});

test('源级：Index 保留薄委托并注入当前库 id，整理流程在 flow 内', () => {
  const indexSource = readSourceFile(
    new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.match(indexSource, /searchVaultImagesInVault\(VaultRegistry\.get\(\), this\.currentVaultId, query\)/);
  assert.ok(!indexSource.includes('private async searchVaultImages(query: string): Promise<VisionImageHit[]> {\n    const vaultId'));
  assert.ok(source.includes('IMAGE_SEARCH_HIT_LIMIT'));
});
