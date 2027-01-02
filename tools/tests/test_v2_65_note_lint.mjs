import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { resolveSourcePath } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { buildSync } = require('esbuild');
const bundle = buildSync({
  entryPoints: [resolveSourcePath(new URL('../../entry/src/main/ets/model/NoteLint.ets', import.meta.url))],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  write: false,
  resolveExtensions: ['.ets', '.ts', '.js'],
  loader: { '.ets': 'ts' }
}).outputFiles[0].text;
const lintModule = { exports: {} };
new Function('module', 'exports', 'require', bundle)(lintModule, lintModule.exports, () => {
  throw new Error('unexpected runtime require');
});
const {
  NoteLint,
  NOTE_LINT_KIND_FENCE,
  NOTE_LINT_KIND_HEADING,
  NOTE_LINT_KIND_IMAGE,
  NOTE_LINT_LABEL_FENCE,
  NOTE_LINT_LABEL_HEADING,
  NOTE_LINT_LABEL_IMAGE,
  NOTE_LINT_EXCERPT_MAX
} = lintModule.exports;

const existsNone = () => false;

test('v2.65 fence: unclosed backtick and tilde fences report the opening line only', () => {
  const report = NoteLint.scan('intro\n\n```js\nconst a = 1;\n# not a heading\n![x](missing.png)\n', 'notes/a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].kind, NOTE_LINT_KIND_FENCE);
  assert.equal(report.issues[0].label, NOTE_LINT_LABEL_FENCE);
  assert.equal(report.issues[0].line, 3);
  assert.match(report.issues[0].message, /```/);
  assert.match(report.issues[0].message, /第 3 行/);
  assert.equal(report.issues[0].excerpt, '```js');
  assert.equal(report.lineCount, 7);

  const tilde = NoteLint.scan('~~~\ncode\n', 'a.md', existsNone);
  assert.equal(tilde.issues.length, 1);
  assert.equal(tilde.issues[0].kind, NOTE_LINT_KIND_FENCE);
  assert.equal(tilde.issues[0].line, 1);
  assert.match(tilde.issues[0].message, /~~~/);
});

test('v2.65 fence: closed fences (including longer opens) are clean and hide their contents', () => {
  const clean = '```js\n# no heading\n![x](missing.png)\n```\n\n~~~\ntext\n~~~\n\n# Title\n';
  assert.deepEqual(NoteLint.scan(clean, 'a.md', existsNone).issues, []);

  // 4 个反引号开栏，3 个反引号行不能闭合它 → 报开栏行；且围栏内标题 / 图片不报。
  const longer = '````\n```\n# inside\n![x](missing.png)\n';
  const report = NoteLint.scan(longer, 'a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].kind, NOTE_LINT_KIND_FENCE);
  assert.equal(report.issues[0].line, 1);

  // 同样 4 个反引号开栏，结尾 4 个反引号可闭合 → 干净。
  const closedLonger = '````\n```\n# inside\n![x](missing.png)\n````\n';
  assert.deepEqual(NoteLint.scan(closedLonger, 'a.md', existsNone).issues, []);
});

test('v2.65 heading: skips report jumps like H1 → H3 but not descending or gradual steps', () => {
  const report = NoteLint.scan('# A\n## B\n### C\n## D\n#### E\n###### F\n', 'a.md', existsNone);
  // H2(D) → H4(E)、H4(E) → H6(F) 都是跳跃；H3(C) → H2(D) 是下降不算。
  assert.equal(report.issues.length, 2);
  assert.equal(report.issues[1].line, 6);
  assert.match(report.issues[1].message, /H4/);
  assert.match(report.issues[1].message, /H6/);
  assert.equal(report.issues[0].kind, NOTE_LINT_KIND_HEADING);
  assert.equal(report.issues[0].label, NOTE_LINT_LABEL_HEADING);
  assert.equal(report.issues[0].line, 5);
  assert.match(report.issues[0].message, /H2/);
  assert.match(report.issues[0].message, /H4/);
  assert.equal(report.issues[0].excerpt, '#### E');
});

test('v2.65 heading: the first heading is never a jump, and headings in fences are ignored', () => {
  assert.deepEqual(NoteLint.scan('### Starts deep\n## back\n', 'a.md', existsNone).issues, []);
  const fenced = '```\n# fake\n###### fake deep\n```\n\n## real\n#### jump\n';
  const report = NoteLint.scan(fenced, 'a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].line, 7);
  assert.match(report.issues[0].message, /H2/);
});

test('v2.65 image: missing local image reports resolved vault path and line; existing path passes', () => {
  const content = '# T\n\n![alt](img/missing.png)\n![ok](img/ok.png)\n';
  const checked = [];
  const report = NoteLint.scan(content, 'notes/a.md', (p) => {
    checked.push(p);
    return p === 'notes/img/ok.png';
  });
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].kind, NOTE_LINT_KIND_IMAGE);
  assert.equal(report.issues[0].label, NOTE_LINT_LABEL_IMAGE);
  assert.equal(report.issues[0].line, 3);
  assert.match(report.issues[0].message, /notes\/img\/missing\.png/);
  assert.equal(report.issues[0].excerpt, '![alt](img/missing.png)');
  assert.deepEqual(checked, ['notes/img/missing.png', 'notes/img/ok.png']);
});

test('v2.65 image: angle-bracket and percent-encoded destinations resolve before existence check', () => {
  const seen = [];
  const toExists = (p) => {
    seen.push(p);
    return p === 'notes/assets/my image.png';
  };
  const ok = '![x](<assets/my%20image.png>)\n';
  assert.deepEqual(NoteLint.scan(ok, 'notes/a.md', toExists).issues, []);
  assert.ok(seen.includes('notes/assets/my image.png'));

  const missing = '![x](<assets/not%20here.png>)\n';
  const report = NoteLint.scan(missing, 'notes/a.md', toExists);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].line, 1);
  assert.match(report.issues[0].message, /notes\/assets\/not here\.png/);
});

test('v2.65 image: remote / data / protocol-relative / fragment destinations are skipped', () => {
  const content = [
    '![a](https://example.com/a.png)',
    '![b](http://example.com/b.png)',
    '![c](data:image/png;base64,AAAA)',
    '![d](//cdn.example.com/d.png)',
    '![e](#anchor)',
    ''
  ].join('\n');
  assert.deepEqual(NoteLint.scan(content, 'a.md', existsNone).issues, []);
});

test('v2.65 image: references inside inline code, fences and front matter are not reported', () => {
  const content = [
    '---',
    'title: ![x](missing-front.png)',
    '---',
    '',
    'Inline `![x](missing-inline.png)` is code.',
    '```',
    '![x](missing-fenced.png)',
    '```',
    '![x](missing-real.png)',
    ''
  ].join('\n');
  const report = NoteLint.scan(content, 'a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].kind, NOTE_LINT_KIND_IMAGE);
  assert.equal(report.issues[0].line, 9);
  assert.equal(report.issues[0].excerpt, '![x](missing-real.png)');
});

test('v2.65 image: line numbers after a closed fence stay correct (offsets preserved)', () => {
  const content = '```\nabcdefghij\n```\n\n![x](missing.png)\n';
  const report = NoteLint.scan(content, 'a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].line, 5);
  assert.equal(report.issues[0].excerpt, '![x](missing.png)');
});

test('v2.65 ordering + excerpt: issues sort by line; long excerpts are truncated', () => {
  const report = NoteLint.scan('# A\n### C\n![x](missing.png)\n', 'a.md', existsNone);
  assert.deepEqual(report.issues.map((i) => i.line + ':' + i.kind), ['2:heading', '3:image']);

  // 未闭合围栏与标题跳跃同篇出现时仍按行号排序。
  const mixed = NoteLint.scan('# A\n### C\n```\n![x](missing.png)\n', 'a.md', existsNone);
  assert.deepEqual(mixed.issues.map((i) => i.line + ':' + i.kind), ['2:heading', '3:fence']);

  const long = 'x'.repeat(300);
  const jump = NoteLint.scan('# A\n#### ' + long + '\n', 'a.md', existsNone);
  const headingIssue = jump.issues.find((i) => i.kind === NOTE_LINT_KIND_HEADING);
  assert.ok(headingIssue);
  assert.equal(headingIssue.excerpt.length, NOTE_LINT_EXCERPT_MAX + 1);
  assert.ok(headingIssue.excerpt.endsWith('…'));
});

test('v2.65 whitespace: CRLF input is normalized for scanning', () => {
  const report = NoteLint.scan('---\r\n---\r\n# A\r\n### C\r\n', 'a.md', existsNone);
  assert.equal(report.issues.length, 1);
  assert.equal(report.issues[0].line, 4);
  assert.ok(!report.issues[0].excerpt.includes('\r'));
});

test('v2.65 contract: lint runs automatically while editing and stays read-only', () => {
  const index = readText('../../entry/src/main/ets/pages/Index.ets');
  // 实时：编辑器 onChange 触发左右两栏的防抖扫描；加载 / 预览回写 / 双栏镜像也直接刷新计数。
  assert.ok(index.includes("this.scheduleNoteLint('left')"));
  assert.ok(index.includes("this.scheduleNoteLint('right')"));
  assert.ok(index.includes("this.applyNoteLintContent('left', targetVaultId, relPath, displayText)"));
  assert.ok(index.includes("this.applyNoteLintContent('right', targetVaultId, relPath, displayText)"));
  assert.ok(index.includes('this.applyNoteLintContent(pane, vaultId, notePath, content)'));
  assert.ok(index.includes('this.applyNoteLintContent(\'left\', vaultId, targetPath, text)'));
  assert.ok(index.includes('this.applyNoteLintContent(\'right\', vaultId, targetPath, text)'));
  // 状态栏是唯一入口：有计数才显示，问题数 > 0 时点击打开激活栏的明细。
  const status = readText('../../entry/src/main/ets/components/WorkspaceStatusBar.ets');
  assert.ok(index.includes('lintCount: this.activeLintCount(),'));
  assert.ok(index.includes('lintLabel: this.activeLintLabel(),'));
  assert.ok(index.includes('lintA11y: this.activeLintA11y(),'));
  assert.ok(status.includes('if (this.lintCount >= 0)'));
  assert.ok(status.includes('if (this.lintCount > 0) {\n          this.onOpenLint();'));
  assert.ok(status.includes('.accessibilityText(this.lintA11y)'));
  assert.ok(status.includes('this.lintCount === 0 ? $r(\'app.color.text_tertiary\') : $r(\'app.color.warning\')'));
  assert.ok(index.includes('处格式问题'));
  assert.ok(index.includes('格式正常'));
  assert.ok(index.includes("this.openNoteLintDialog(this.activePane === 'right' ? 'right' : 'left')"));
  // 不再有「⋯」菜单里的按需格式检查入口。
  assert.ok(!index.includes("'noteLint'"));
  assert.ok(index.includes('buildNoteLintReport'));
  const dialog = readText('../../entry/src/main/ets/components/NoteLintDialog.ets');
  assert.ok(dialog.includes('编辑时自动检查，不会修改笔记'));
  assert.ok(!dialog.includes("'重新检查'"));
  assert.ok(dialog.includes('关闭'));
  assert.ok(dialog.includes('notifyFailure(\'读取笔记内容失败\')'));
  assert.ok(dialog.includes('UtilityDialogShell'));
  assert.ok(dialog.includes('UtilityDialogAction'));
  assert.ok(dialog.includes('没有发现格式问题'));
  assert.ok(!/\b(write|writeSync|writeFileSync|AtomicFile|fileIo|renameSync|unlinkSync|openSync)\b/.test(dialog));

  // 纯逻辑：无系统 import；正文取用编辑器 bridge 或只读 NoteService.readNote，用 access.exists 判定。
  const lint = readText('../../entry/src/main/ets/model/NoteLint.ets');
  assert.ok(!/from ['"](@kit|@ohos)/.test(lint));
  const start = index.indexOf('private async buildNoteLintReport');
  const end = index.indexOf('private reloadNoteHistoryEntries', start);
  const buildBody = index.slice(start, end);
  assert.ok(start > 0 && end > start);
  assert.ok(buildBody.includes('access.exists(vaultPath)'));
  assert.ok(buildBody.includes('bridge.getContent()'));
  assert.ok(buildBody.includes('NoteService.readNote('));
  assert.ok(!/(writeNote|saveNote|writeSync|AtomicFile|fileIo|writeFileSync|renameSync|unlinkSync)/.test(buildBody));
});

test('v2.65 keyOf: result key joins vault id and note relative path with newline, distinct per pair', () => {
  assert.equal(NoteLint.keyOf('v1', 'notes/a.md'), 'v1\nnotes/a.md');
  assert.notEqual(NoteLint.keyOf('v1', 'notes/a.md'), NoteLint.keyOf('v2', 'notes/a.md'));
  assert.notEqual(NoteLint.keyOf('v1', 'notes/a.md'), NoteLint.keyOf('v1', 'notes/b.md'));
});

function readText(rel) {
  return readFileSync(new URL(rel, import.meta.url), 'utf8');
}
