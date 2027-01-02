import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const source = readSourceFile(new URL('../../entry/src/main/ets/model/CaptureNoteLogic.ets', import.meta.url));
const code = transformSync(source.replace(/^import .*;\n/gm, ''), { loader: 'ts', format: 'cjs' }).code;
const context = vm.createContext({ module: { exports: {} } });
vm.runInContext(code, context);
const logic = context.module.exports;

const t = (y, m, d, h = 9, mi = 5, s = 7) => new Date(y, m - 1, d, h, mi, s);

test('79.2 标题只用来起文件名：清掉路径与非法字符，留空用保存时间', () => {
  assert.equal(logic.CAPTURE_FOLDER, '随手记');
  assert.equal(logic.captureFileTitle(' 给/李:经理* ', t(2026, 12, 31)), '给 李 经理');
  assert.equal(logic.captureFileTitle('..', t(2026, 12, 31)), '2026-12-31 090507');
  assert.equal(logic.captureFileTitle('', t(2026, 1, 2, 23, 59, 0)), '2026-01-02 235900');
  assert.equal(logic.captureFileTitle('  \t\u3000 ', t(2026, 1, 2)), '2026-01-02 090507');
  assert.equal(logic.captureFileTitle('../../../etc/passwd', t(2026, 1, 2)), 'etc passwd');
  assert.equal(logic.captureFileTitle('a\nb\0c', t(2026, 1, 2)), 'a b c');
});

test('79.2 纯 Markdown 符号 / 超长 / Unicode 标题都有确定可读结果', () => {
  assert.equal(logic.captureFileTitle('# [标题] ^', t(2026, 1, 2)), '标题');
  assert.equal(logic.captureFileTitle('#^[]<>', t(2026, 1, 2)), '2026-01-02 090507');
  assert.equal(logic.captureFileTitle('笔记', t(2026, 1, 2)), '笔记');
  const long = '字'.repeat(120);
  assert.equal(logic.captureFileTitle(long, t(2026, 1, 2)), '字'.repeat(60));
  assert.equal(logic.captureFileTitle('a'.repeat(59) + ' b', t(2026, 1, 2)).length, 59);
});

test('79.2 正文原样保真，只统一换行并补末尾一个换行；只有空白不能保存', () => {
  assert.equal(logic.captureBody('  第一行\r\n\r\n# 不是标题也不改'), '  第一行\n\n# 不是标题也不改\n');
  assert.equal(logic.captureBody('已有换行\n'), '已有换行\n');
  assert.equal(logic.captureBody('回车\r再一行\r'), '回车\n再一行\n');
  assert.equal(logic.captureBody('\n\n  \n'), '\n\n  \n');
  assert.equal(logic.captureBody('a\n\n\nb'), 'a\n\n\nb\n');
  assert.equal(logic.captureBody('中文 🎉 **加粗** `代码`'), '中文 🎉 **加粗** `代码`\n');
  assert.equal(logic.captureCanSave(' \n\t\u3000'), false);
  assert.equal(logic.captureCanSave(''), false);
  assert.equal(logic.captureCanSave(' 字 '), true);
});

test('79.1 / 79.5 未提交输入判定包含可选标题里的字', () => {
  assert.equal(logic.captureIsDirty({ title: '', body: '' }), false);
  assert.equal(logic.captureIsDirty({ title: ' \t\u3000', body: '\n ' }), false);
  assert.equal(logic.captureIsDirty({ title: '标', body: '' }), true);
  assert.equal(logic.captureIsDirty({ title: '', body: ' 正文 ' }), true);
});

test('79.2 / 79.3 同名依次 -2 / -3，不覆盖已有笔记', () => {
  const taken = new Set(['给 李 经理.md', '给 李 经理-2.md']);
  const exists = (name) => taken.has(name);
  assert.equal(logic.captureUniqueFileName('给 李 经理', () => false), '给 李 经理');
  assert.equal(logic.captureUniqueFileName('给 李 经理', exists), '给 李 经理-3');
  assert.equal(logic.captureUniqueFileName('2026-12-31 090507', exists), '2026-12-31 090507');
});

test('79.2 目标「随手记」被同名笔记占用时给出明确冲突，不另择隐藏目录', () => {
  assert.equal(logic.captureFolderBlockedReason(false, false), '');
  assert.equal(logic.captureFolderBlockedReason(true, true), '');
  assert.match(logic.captureFolderBlockedReason(true, false), /已是一篇笔记/);
});

test('79.2 / 79.3 纯规划：空正文拒绝，正常正文给出唯一相对路径与保真内容', () => {
  const files = new Set(['随手记/灵感.md']);
  const exists = (p) => files.has(p);
  const bad = logic.capturePlan('标题', ' \n\t ', t(2026, 12, 31), exists);
  assert.equal(bad.ok, false);
  assert.equal(bad.relPath, '');
  assert.match(bad.reason, /正文/);

  const first = logic.capturePlan('灵感', ' 第一行\r\n\r\n# 保留', t(2026, 12, 31), exists);
  assert.equal(first.ok, true);
  assert.equal(first.relPath, '随手记/灵感-2.md');
  assert.equal(first.content, ' 第一行\n\n# 保留\n');

  const fallback = logic.capturePlan('', '只有正文', t(2026, 12, 31, 9, 5, 7), exists);
  assert.equal(fallback.relPath, '随手记/2026-12-31 090507.md');
  assert.equal(fallback.content, '只有正文\n');
});

test('79.4 可读错误文案：目录占用 / 保存冲突 / 通用兜底，不暴露正文或底层路径', () => {
  assert.equal(logic.captureErrorMessage(new Error('「随手记」已是一篇笔记，无法建立同名文件夹')),
    '「随手记」名称已被占用，无法保存');
  assert.equal(logic.captureErrorMessage(new Error('CREATE_CONFLICT: 随手记/灵感.md')),
    '保存冲突，请重试');
  assert.equal(logic.captureErrorMessage(new Error('/data/storage/el2/base/files/x.md EACCES')),
    '保存失败，请检查知识库是否可写后重试');
  assert.equal(logic.captureErrorMessage({}), '保存失败，请检查知识库是否可写后重试');
});
