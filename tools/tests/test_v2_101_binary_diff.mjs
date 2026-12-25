/*
 * v2.101：Git 同步页非文本（二进制）文件不展示逐行差异。
 *
 * 锁四件事：
 * 1. native getFileDiffs 输出 binary 标记：已跟踪二进制不再标 truncated；未跟踪二进制保留条目且不产文本行；
 * 2. 两份 Index.d.ts 声明同步 binary: boolean；
 * 3. 同步页清单统计显示「二进制」，右栏对二进制只显示说明、不渲染逐行行，也不显示「差异过大」；
 * 4. 默认选中优先首个文本文件，全部为二进制时选中首个二进制文件。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const nativeSrc = readSourceFile(new URL('../../native/git2_napi/src/libgit2_napi.c', import.meta.url));
const dtsMain = readSourceFile(new URL('../../entry/src/main/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));
const dtsTest = readSourceFile(new URL('../../entry/src/ohosTest/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));
const dialog = readSourceFile(new URL('../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

test('v2.101 native marks tracked and untracked binaries without text lines', () => {
  // 结构体带 binary 字段；已跟踪二进制只标 binary，不再伪装成 truncated。
  assert.match(nativeSrc, /bool truncated;\s*bool binary;/);
  const fileCb = nativeSrc.slice(nativeSrc.indexOf('static int yaoshi_diff_file_cb'),
    nativeSrc.indexOf('static int yaoshi_diff_line_cb'));
  assert.match(fileCb, /GIT_DIFF_FLAG_BINARY/);
  assert.match(fileCb, /->binary = true;/);
  assert.ok(!/->truncated = true/.test(fileCb), 'binary must not be reported as truncated');
  // 二进制文件即使有行回调也不产文本行。
  const lineCb = nativeSrc.slice(nativeSrc.indexOf('static int yaoshi_diff_line_cb'),
    nativeSrc.indexOf('/* Read an untracked/added file from disk'));
  assert.match(lineCb, /if \(c->current->binary\) return 0;/);
  // 未跟踪文件不再因 binary flag 被跳过，读 blob 后判二进制并保留条目。
  assert.match(nativeSrc, /if \(path != NULL\) yaoshi_diff_add_whole_file\(c, repo, path\);/);
  assert.ok(!/\(e->index_to_workdir->flags & GIT_DIFF_FLAG_BINARY\) == 0\)\s*\n\s*yaoshi_diff_add_whole_file/.test(nativeSrc),
    'untracked binary files must not be dropped before detection');
  const wholeFile = nativeSrc.slice(nativeSrc.indexOf('static void yaoshi_diff_add_whole_file'),
    nativeSrc.indexOf('static void free_pathspec_strings'));
  assert.match(wholeFile, /git_blob_is_binary\(blob\)/);
  assert.match(wholeFile, /f->binary = true;/);
  // 无行条目过滤必须保留 binary。
  assert.match(nativeSrc, /f->line_count == 0 && !f->truncated && !f->binary/);
  // N-API 输出 binary 字段。
  assert.match(nativeSrc, /napi_set_named_property\(env, file_obj, "binary", value\)/);
});

test('v2.101 both Index.d.ts declare binary identically', () => {
  assert.equal(dtsMain, dtsTest, 'main and ohosTest declarations must match');
  for (const dts of [dtsMain, dtsTest]) {
    assert.match(dts, /export interface Git2FileDiff \{[\s\S]*?binary: boolean;[\s\S]*?\}/);
  }
});

test('v2.101 sync page shows binary label instead of line stats', () => {
  const statFn = dialog.slice(dialog.indexOf('  private diffStatOf'),
    dialog.indexOf('  private isBinaryDiffPath'));
  assert.match(statFn, /if \(file\.binary\) \{\s*return '二进制';/);
  assert.match(dialog, /private isBinaryDiffPath\(path: string\): boolean/);
});

test('v2.101 binary files never render line diff or truncation warning', () => {
  const panel = dialog.slice(dialog.indexOf('  private DiffPanel'),
    dialog.indexOf('  @Builder\n  private DiffLineRow'));
  assert.match(panel, /if \(this\.activeFileDiff\.binary\) \{/);
  assert.match(panel, /非文本文件，不展示逐行差异/);
  // 二进制分支在 truncated / Scroll / DiffLineRow 之前分流：用 else 包住原有逐行渲染。
  const binaryBranch = panel.slice(panel.indexOf('if (this.activeFileDiff.binary)'),
    panel.indexOf('if (this.activeFileDiff.truncated)'));
  assert.ok(!binaryBranch.includes('ForEach(this.activeFileDiff.lines'), 'binary branch must not render lines');
  assert.ok(!binaryBranch.includes('此文件差异过大'), 'binary branch must not show truncation warning');
  const elseBranch = panel.slice(panel.indexOf('if (this.activeFileDiff.truncated)'));
  assert.match(elseBranch, /ForEach\(this\.activeFileDiff\.lines/);
  assert.match(elseBranch, /this\.DiffLineRow\(line, index\)/);
  // 头部说明也对二进制给出明确文案。
  assert.match(panel, /this\.activeFileDiff\.binary \? '二进制文件：不展示逐行差异'/);
});

test('v2.101 auto-select prefers first text file and falls back to first binary', () => {
  const fn = dialog.slice(dialog.indexOf('  private autoSelectFirstDiff'),
    dialog.indexOf('  private activeDiffPath'));
  assert.match(fn, /if \(cached\.binary\) \{/);
  assert.match(fn, /firstBinary = cached;/);
  assert.match(fn, /if \(firstBinary !== null\) \{\s*this\.expandedDiffPath = firstBinary\.path;\s*this\.activeFileDiff = firstBinary;/);
  // 文本文件分支仍在二进制跳过之后立即选中并 return。
  const textBranch = fn.slice(fn.indexOf('if (cached.binary)'), fn.indexOf('if (firstBinary !== null)'));
  assert.match(textBranch, /this\.expandedDiffPath = change\.path;\s*this\.activeFileDiff = cached;\s*return;/);
});

test('v2.101 accessibility distinguishes binary explanation from line diff', () => {
  assert.match(dialog, /的二进制文件说明（右侧显示）/);
  assert.match(dialog, /的逐行差异（右侧显示）/);
  assert.match(dialog, /isBinaryDiffPath\(change\.path\)/);
});
