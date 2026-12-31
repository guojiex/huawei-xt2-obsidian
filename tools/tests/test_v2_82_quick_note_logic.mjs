import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const relPath = 'entry/src/main/ets/model/QuickNoteLogic.ets';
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

test('82.1 quickNoteName：本地时间补零成 YYYY-MM-DD HH.mm', () => {
  // 用本地构造函数而非 ISO 串，避免 UTC 与本地时区错位。
  assert.equal(logic.quickNoteName(new Date(2026, 11, 20, 9, 30)), '2026-12-20 09.30');
  assert.equal(logic.quickNoteName(new Date(2026, 0, 2, 0, 5)), '2026-01-02 00.05');
  assert.equal(logic.quickNoteName(new Date(2027, 9, 31, 23, 59)), '2027-10-31 23.59');
  assert.match(logic.quickNoteName(new Date()), /^\d{4}-\d{2}-\d{2} \d{2}\.\d{2}$/);
});

test('82.1 quickNoteName 结果经 normalizeRelPath 消毒后合法', () => {
  const name = logic.quickNoteName(new Date(2026, 11, 20, 9, 30));
  // 文件名只含数字、连字符、空格与点；冒号等非法字符不出现。
  assert.ok(!/[\\/:*?"<>|]/.test(name));
  assert.equal(name.endsWith('.md'), false, '.md 由 NoteService.normalizeRelPath 补');
});

test('82.1 quickNoteDir：父目录 / 根目录回落 / 目录失效', () => {
  const yes = () => true;
  const no = () => false;
  assert.equal(logic.quickNoteDir('', yes), '');
  assert.equal(logic.quickNoteDir('note.md', yes), '');
  assert.equal(logic.quickNoteDir('a/b/note.md', yes), 'a/b');
  assert.equal(logic.quickNoteDir('10_写作/中文 目录/笔记.md', yes), '10_写作/中文 目录');
  assert.equal(logic.quickNoteDir('a/b/note.md', no), '', '父目录不存在回落库根');
  assert.equal(logic.quickNoteDir('/note.md', yes), '', '异常前导斜杠不产生父目录');
});

test('82.1 isQuickNoteBlank：与编辑器 trim 同口径的 Unicode 空白', () => {
  for (const blank of ['', '  \n\t\r', '\u3000', '\u00A0', '\uFEFF', ' \u3000\n\t']) {
    assert.equal(logic.isQuickNoteBlank(blank), true, JSON.stringify(blank));
  }
  for (const written of ['a', '# 标题', '- 列表项', '\n* * *\n', '。']) {
    assert.equal(logic.isQuickNoteBlank(written), false, JSON.stringify(written));
  }
});

test('82.1 shouldDiscardQuickNote：四个条件全满足才删', () => {
  const base = {
    createdByQuickNote: true,
    pathUnchanged: true,
    hasUnsavedChanges: false,
    diskContent: '  \n'
  };
  assert.equal(logic.shouldDiscardQuickNote(base), true);
  assert.equal(logic.shouldDiscardQuickNote({ ...base, createdByQuickNote: false }), false,
    '对话框 / 其他入口建的空笔记不清理');
  assert.equal(logic.shouldDiscardQuickNote({ ...base, pathUnchanged: false }), false,
    '改名 / 移动后不清理');
  assert.equal(logic.shouldDiscardQuickNote({ ...base, hasUnsavedChanges: true }), false,
    '有未保存修改不清理');
  assert.equal(logic.shouldDiscardQuickNote({ ...base, diskContent: '写了一个字' }), false,
    '写过字不清理');
  assert.equal(logic.shouldDiscardQuickNote({ ...base, diskContent: null }), false,
    '读不到磁盘内容不清理');
});

test('82.1 源级：纯函数模块无 this / @kit / 日志 / 权限依赖', () => {
  assert.ok(!source.includes('this.'), '纯逻辑模块不得出现 this');
  assert.ok(!source.includes('@kit.'), '不得引入 kit');
  // 注释里会提到共用函数与注册表作为设计说明，护栏只查实际代码行。
  const codeOnly = source.replace(/^\s*\*.*$/gm, '').replace(/^\s*\/\/.*$/gm, '');
  assert.ok(!/hilog|promptAction|hiAppEvent|VaultRegistry|NoteService/.test(codeOnly),
    '不得直接依赖注册表、服务、日志或埋点');
  for (const fn of ['quickNoteName', 'quickNoteDir', 'isQuickNoteBlank', 'shouldDiscardQuickNote']) {
    assert.match(source, new RegExp('export function ' + fn + '\\('));
  }
});
