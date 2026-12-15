/*
 * v2.58「脏工作区也能拉取（git 逐文件判断，取消一刀切干净门控）」契约测试。
 *
 * 锁四件事：
 * 1. native pull_target_branch 不再调用 check_workdir_clean（push 路径仍可保留该函数）；
 * 2. 快进与分叉两条 pull 路径的 checkout 都是 GIT_CHECKOUT_SAFE（不用 FORCE / ALLOW_CONFLICTS）；
 * 3. merge_diverged_branch 在 git_commit_create 之前对 merged_tree 跑 GIT_CHECKOUT_DRY_RUN 预检，
 *    失败错误文案含「覆盖」「未提交」并在 commit 落库前 goto cleanup；内容冲突分支仍在写 tree 前中止；
 * 4. GitSyncDialog：canPull 不再因 statusEntryCount>0 禁用；「覆盖」错误落到 local 态、
 *    标题「本地改动会被覆盖」且露出丢弃入口；分叉署名区不再要求工作区干净。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const nativeSrc = readSourceFile(new URL('../../native/git2_napi/src/libgit2_napi.c', import.meta.url));
const dialogSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

// ---- native C 契约 ----

const mergeFnStart = nativeSrc.lastIndexOf('static int merge_diverged_branch');
const mergeFn = nativeSrc.slice(mergeFnStart,
  nativeSrc.indexOf('// v2.47：丢弃本地改动并对齐远端'));
const pullFnStart = nativeSrc.lastIndexOf('static int pull_target_branch');
const pullFn = nativeSrc.slice(pullFnStart, mergeFnStart);

test('v2.58 native: pull_target_branch no longer gates on a clean workdir', () => {
  // pull 函数体内不得再出现 check_workdir_clean 调用（函数本身可被 push 保留）。
  assert.ok(!pullFn.includes('check_workdir_clean'),
    'pull_target_branch 必须移除一刀切干净门控');
});

test('v2.58 native: check_workdir_clean retained for push but unused by pull', () => {
  // 函数定义仍在（push_target_branch 仍用），但全仓调用点里 pull 路径不再引用。
  assert.match(nativeSrc, /static int check_workdir_clean\(git_repository \*repository,/);
  const pushFnStart = nativeSrc.lastIndexOf('static int push_target_branch');
  const pushFn = nativeSrc.slice(pushFnStart, pullFnStart);
  assert.match(pushFn, /check_workdir_clean\(repository, work\)/, 'push 的干净门控保留');
});

test('v2.58 native: fast-forward checkouts use SAFE, and overwrite conflicts raise a fixed message', () => {
  // 两个快进 checkout 都是 SAFE（含 merge_analysis 防御分支与主分支）。
  const safeCheckouts = pullFn.match(/checkout_strategy = GIT_CHECKOUT_SAFE;/g) ?? [];
  assert.ok(safeCheckouts.length >= 2, '快进路径至少两处 SAFE checkout');
  assert.ok(!pullFn.includes('GIT_CHECKOUT_FORCE'), '禁止 FORCE');
  assert.ok(!pullFn.includes('ALLOW_CONFLICTS'), '禁止 ALLOW_CONFLICTS');
  // SAFE cancel 时给固定中文「覆盖」错误，供 ETS 分类（两处快进分支）。
  const overwriteMessages = pullFn.match(/远端更新会覆盖本地未提交的改动/g) ?? [];
  assert.ok(overwriteMessages.length >= 2, '两个快进分支都要给覆盖冲突的固定文案');
});

test('v2.58 native: diverged merge dry-runs SAFE checkout before creating the merge commit', () => {
  const dryRunIndex = mergeFn.indexOf('GIT_CHECKOUT_SAFE | GIT_CHECKOUT_DRY_RUN');
  const commitCreateIndex = mergeFn.indexOf('git_commit_create');
  const writeTreeIndex = mergeFn.indexOf('git_index_write_tree');
  assert.ok(dryRunIndex > 0, '必须有 SAFE|DRY_RUN 预检');
  assert.ok(writeTreeIndex < dryRunIndex, '预检在写 tree 之后');
  assert.ok(dryRunIndex < commitCreateIndex, 'DRY_RUN 预检必须在 git_commit_create 之前');
  // 预检对最终合并树执行、失败给「覆盖/未提交」文案并 goto cleanup（commit 不可达）。
  assert.match(mergeFn, /git_checkout_tree\(repository, \(const git_object \*\)merged_tree, &dryrun_options\)/);
  const dryRunBlock = mergeFn.slice(dryRunIndex, commitCreateIndex);
  assert.match(dryRunBlock, /远端更新会覆盖本地未提交的改动[\s\S]*?请先提交或丢弃这些改动后再拉取/);
  assert.match(dryRunBlock, /goto cleanup;/);
  // 正式 checkout 仍保留 SAFE 兜底，且在 commit 创建之后。
  const finalCheckout = mergeFn.indexOf('checkout_strategy = GIT_CHECKOUT_SAFE;');
  assert.ok(finalCheckout > commitCreateIndex, '正式 SAFE checkout 在 merge commit 落库之后');
  assert.ok(!mergeFn.includes('GIT_CHECKOUT_FORCE'), '分叉路径禁止 FORCE');
});

test('v2.58 native: content-conflict branch still aborts before writing a tree', () => {
  const conflictIndex = mergeFn.indexOf('git_index_has_conflicts(merge_index)');
  const writeTreeIndex = mergeFn.indexOf('git_index_write_tree');
  assert.ok(conflictIndex > 0 && conflictIndex < writeTreeIndex,
    '内容冲突仍须在写 tree 前中止');
  assert.match(mergeFn, /存在冲突，合并已中止/);
});

// ---- ETS 静态契约 ----

test('v2.58 dialog: canPull ignores uncommitted entry count', () => {
  assert.match(dialogSrc,
    /private canPull\(\): boolean \{\s*\n\s*return this\.trackingBranch\.length > 0 && this\.statusReady;\s*\n\s*\}/);
});

test('v2.58 dialog: overwrite failure maps to a local card titled 本地改动会被覆盖 with discard entry', () => {
  const fn = dialogSrc.slice(dialogSrc.indexOf('private showPullFailure('),
    dialogSrc.indexOf('private makeDiscardOptions('));
  // 「覆盖」分类必须排在旧「未提交更改」分类之前。
  const overwriteIndex = fn.indexOf("message.includes('覆盖')");
  const legacyIndex = fn.indexOf("message.includes('未提交更改')");
  assert.ok(overwriteIndex > 0 && overwriteIndex < legacyIndex, '覆盖分类优先于旧未提交分类');
  const branch = fn.slice(overwriteIndex, legacyIndex);
  assert.match(branch, /this\.result = 'local';/);
  assert.match(branch, /this\.resultTitle = '本地改动会被覆盖';/);
  assert.match(branch, /this\.discardEntryVisible = true;/);
});

test('v2.58 dialog: diverged signature editor no longer requires a clean worktree', () => {
  assert.match(dialogSrc,
    /if \(this\.trackingKnown && this\.aheadCount > 0 && this\.behindCount > 0\) \{/);
  assert.ok(!/aheadCount > 0 && this\.behindCount > 0 &&\s*\n\s*this\.statusEntryCount === 0/.test(dialogSrc),
    '分叉署名区不得再带工作区干净条件');
});

// ---- ETS VM 行为契约 ----

function method(source, startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find method ${startMarker}`);
  return source.slice(start, end).trim();
}

const methodCode = transformSync(`
class GitSyncDialogHarness {
  ${method(dialogSrc, '  private canPull(): boolean {', '\n  // ---- v2.56')}
  ${method(dialogSrc, '  private showPullFailure(error: Error | Object): void {', '\n  private makeDiscardOptions(')}
}
module.exports = GitSyncDialogHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function createHarness(state = {}) {
  const module = { exports: {} };
  vm.runInNewContext(methodCode, { module, exports: module.exports });
  const dialog = new module.exports();
  Object.assign(dialog, {
    statusReady: true,
    statusEntryCount: 0,
    trackingKnown: true,
    aheadCount: 0,
    behindCount: 0,
    trackingBranch: 'xt2',
    result: 'none',
    resultTitle: '',
    resultBody: '',
    retryAction: 'sync',
    requiresNewToken: false,
    discardEntryVisible: false,
    credentialEditorOpen: false,
    progressText: '',
    ...state
  });
  return dialog;
}

test('v2.58 behavior: dirty worktree with tracking branch can still pull', () => {
  const dirty = createHarness({ trackingBranch: 'xt2', statusReady: true, statusEntryCount: 4 });
  assert.equal(dirty.canPull(), true);
  const clean = createHarness({ trackingBranch: 'xt2', statusReady: true, statusEntryCount: 0 });
  assert.equal(clean.canPull(), true);
  // 状态未就绪或无跟踪分支仍禁用。
  assert.equal(createHarness({ trackingBranch: 'xt2', statusReady: false, statusEntryCount: 4 }).canPull(), false);
  assert.equal(createHarness({ trackingBranch: '', statusReady: true, statusEntryCount: 4 }).canPull(), false);
});

test('v2.58 behavior: overwrite error opens the local discard card; legacy dirty guard stays defensive', () => {
  const overwrite = createHarness({ trackingBranch: 'xt2' });
  overwrite.showPullFailure(new Error('libgit2 pull failed (code -1): 远端更新会覆盖本地未提交的改动，拉取已中止'));
  assert.equal(overwrite.result, 'local');
  assert.equal(overwrite.resultTitle, '本地改动会被覆盖');
  assert.equal(overwrite.retryAction, 'pull');
  assert.equal(overwrite.discardEntryVisible, true);

  // 旧「未提交更改」防御分类保留，正常不再由 native 触发。
  const legacy = createHarness({ trackingBranch: 'xt2' });
  legacy.showPullFailure(new Error('工作区还有未提交更改，请先暂存并提交'));
  assert.equal(legacy.result, 'local');
  assert.equal(legacy.resultTitle, '本地有未提交更改');
  assert.equal(legacy.discardEntryVisible, true);
});
