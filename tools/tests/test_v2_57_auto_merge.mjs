/*
 * v2.57「拉取分叉时无冲突自动合并（merge commit）」——native 数据层 + ArkTS 接线契约测试。
 *
 * 锁五件事：
 * 1. native merge_diverged_branch：仅在内存 index 上 git_merge_commits，冲突经
 *    git_index_has_conflicts 检出并在任何 checkout 之前中止（工作区零改动）；
 *    无冲突才 write_tree → 两父 merge commit → SAFE checkout → 前移分支引用，成功标记 "merged"；
 * 2. 身份与 create_commit 同源（work->author_name/author_email），缺失在写 tree 前明确报错；
 * 3. pull_target_branch 分流：behind=0 归 up-to-date，ahead>0 且 behind>0 走 merge，其余快进；
 * 4. GitSyncDialog：'merged' 走成功卡且复位操作选择，'冲突'/'提交者名称和邮箱' 失败分类正确，
 *    分叉且干净时 makePullOptions 带署名、canPull 不排斥 ahead；
 * 5. 旧「手机端不做合并 / 拒绝合并」文案在原生页面无残留。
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
const syncPageSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/pages/SyncPage.ets', import.meta.url));

// ---- native C 契约 ----

test('v2.57 native: merge header included and merge_diverged_branch declared', () => {
  assert.match(nativeSrc, /#include <git2\/merge\.h>/);
  assert.match(nativeSrc,
    /static int merge_diverged_branch\(git_repository \*repository,\s*\n\s*git_operation_work_t \*work,\s*\n\s*git_commit \*local_commit,\s*\n\s*git_commit \*remote_commit\)/);
});

// 前置声明与定义同名（static 前向声明在前），定义取最后一处。
const mergeFnStart = nativeSrc.lastIndexOf('static int merge_diverged_branch');
const mergeFn = nativeSrc.slice(mergeFnStart,
  nativeSrc.indexOf('// v2.47：丢弃本地改动并对齐远端'));
const pullFnStart = nativeSrc.lastIndexOf('static int pull_target_branch');
const pullFn = nativeSrc.slice(pullFnStart, mergeFnStart);

test('v2.57 native: conflict precheck runs on an in-memory index before any checkout', () => {
  // 合并只写内存 index，不调用会落工作区/仓库 index 的 git_merge。
  assert.match(mergeFn, /git_merge_commits\(&merge_index, repository, local_commit, remote_commit/);
  assert.ok(!/[^_a-z]git_merge\(/.test(mergeFn), '不得调用会 checkout + 写仓库 index 的 git_merge()');
  const conflictIndex = mergeFn.indexOf('git_index_has_conflicts(merge_index)');
  const checkoutIndex = mergeFn.indexOf('git_checkout_tree');
  const writeTreeIndex = mergeFn.indexOf('git_index_write_tree');
  assert.ok(conflictIndex > 0, '必须用 git_index_has_conflicts 预检冲突');
  assert.ok(writeTreeIndex > conflictIndex, '无冲突才允许写 tree');
  assert.ok(checkoutIndex > conflictIndex, 'checkout 必须在冲突预检之后');
  // 冲突分支：错误文案跨两行字符串字面量，随后 goto cleanup，checkout 不可达。
  assert.match(mergeFn, /if \(git_index_has_conflicts\(merge_index\)\) \{\s*\n\s*work->error_message = strdup\("拉取的远端改动与本地未推送提交存在冲突[\s\S]*?请交由 PC 处理冲突"\);\s*\n\s*goto cleanup;\s*\n\s*\}/);
});

test('v2.57 native: merge commit carries two parents, same identity source, and "merged" marker', () => {
  const fn = mergeFn;
  // 身份缺失在写 tree 之前中止，关键词与 ETS 分类约定一致。
  const identityIndex = fn.indexOf('自动合并需要提交者名称和邮箱');
  assert.ok(identityIndex > 0 && identityIndex < fn.indexOf('git_index_write_tree'),
    '身份缺失必须在写 tree 前报错');
  assert.match(fn, /git_signature_new\(&author, work->author_name, work->author_email/);
  // 两父：本地 HEAD 在前，远端 tip 在后。
  assert.match(fn, /parents\[0\] = local_commit;\s*\n\s*parents\[1\] = remote_commit;/);
  assert.match(fn, /git_commit_create\([^;]*merged_tree, 2, parents\)/);
  // 成功才前移分支引用并置 merged。
  const setRefIndex = fn.indexOf('git_reference_set_target');
  const mergedIndex = fn.indexOf('strdup("merged")');
  assert.ok(setRefIndex > 0 && mergedIndex > setRefIndex, '先前移引用再标记 merged');
  assert.match(fn, /"pull: merge"/);
  assert.match(fn, /work->result_text = strdup\("merged"\)/);
});

test('v2.57 native: pull_target_branch routes diverged pulls to merge and keeps fast-forward path', () => {
  const fn = pullFn;
  // behind=0 一律 up-to-date（含 ahead>0 但远端未前进），不再出现旧的 ahead 拒绝文案。
  assert.ok(!fn.includes('本地有未推送提交，拒绝合并'), '旧的 ahead 拒绝逻辑必须移除');
  assert.match(fn, /if \(behind == 0\) \{[\s\S]*?strdup\("up-to-date"\)/);
  // 分叉分支先做只读 merge_analysis 防御性分流，再进 merge_diverged_branch。
  // 该 libgit2 版本签名是 5 参（含 preference_out），heads 必须是 annotated_commit。
  assert.match(fn, /git_annotated_commit_lookup\(&remote_annotated, repository, &remote_oid\)/);
  assert.match(fn, /git_merge_analysis\(&analysis, &preference, repository, their_heads, 1\)/);
  assert.match(fn, /git_annotated_commit_free\(remote_annotated\)/);
  assert.match(fn, /GIT_MERGE_ANALYSIS_UP_TO_DATE/);
  assert.match(fn, /GIT_MERGE_ANALYSIS_FASTFORWARD/);
  // ahead>0 且 behind>0 走 merge_diverged_branch，commit 由 pull_target_branch 解析后传入。
  assert.match(fn, /if \(ahead > 0\) \{[\s\S]*?result = merge_diverged_branch\(repository, work, local_commit, remote_commit\);/);
  // 快进路径与结果标记保留。
  assert.match(fn, /git_reference_set_target\(&local_branch, head, &remote_oid,\s*\n\s*"pull: fast-forward"\)/);
  assert.match(fn, /strdup\("fast-forwarded"\)/);
});

// ---- ETS 静态契约 ----

test('v2.57 dialog: conflict result type and merged branch exist', () => {
  assert.match(dialogSrc,
  /type GitSyncResult = 'none' \| 'success' \| 'cancelled' \| 'timeout' \| 'stale' \| 'auth' \| 'network' \| 'local' \| 'conflict';/);
  assert.match(dialogSrc, /else if \(pullResult === 'merged'\) \{/);
  assert.match(dialogSrc, /this\.resultTitle = '已合并远端更新';/);
});

test('v2.57 dialog: pull failure classification covers conflict and missing identity', () => {
  const fn = dialogSrc.slice(dialogSrc.indexOf('private showPullFailure('),
    dialogSrc.indexOf('private makeDiscardOptions('));
  assert.match(fn, /message\.includes\('冲突'\)[\s\S]*?this\.result = 'conflict';/);
  assert.match(fn, /message\.includes\('提交者名称和邮箱'\)[\s\S]*?this\.resultTitle = '需要提交者署名';/);
  // 身份缺失卡不露出丢弃入口；冲突卡露出。
  const conflictBranch = fn.slice(fn.indexOf("message.includes('冲突')"), fn.indexOf("message.includes('提交者名称和邮箱')"));
  const identityBranch = fn.slice(fn.indexOf("message.includes('提交者名称和邮箱')"),
    fn.indexOf("message.includes('未推送提交')"));
  assert.match(conflictBranch, /this\.discardEntryVisible = true;/);
  assert.ok(!identityBranch.includes('discardEntryVisible = true'), '署名缺失卡不得露出丢弃入口');
});

test('v2.57 dialog: canPull does not reject unpushed commits and pull options carry identity', () => {
  // v2.58 修订：canPull 不再要求工作区干净（statusEntryCount 门控移除），这里只锁定 ahead 不被排斥。
  assert.match(dialogSrc,
    /private canPull\(\): boolean \{\s*\n\s*return this\.trackingBranch\.length > 0 && this\.statusReady;\s*\n\s*\}/);
  const fn = dialogSrc.slice(dialogSrc.indexOf('private makePullOptions('),
    dialogSrc.indexOf('private canPull()'));
  assert.match(fn, /if \(name\.length > 0\) \{\s*\n\s*options\.authorName = name;\s*\n\s*\}/);
  assert.match(fn, /if \(email\.length > 0\) \{\s*\n\s*options\.authorEmail = email;\s*\n\s*\}/);
});

test('v2.57 dialog: diverged worktree exposes an inline merge identity editor', () => {
  // v2.58 修订：署名区只看分叉（ahead>0 且 behind>0），不再附加工作区干净条件。
  assert.match(dialogSrc,
    /if \(this\.trackingKnown && this\.aheadCount > 0 && this\.behindCount > 0\) \{/);
  assert.match(dialogSrc, /'合并提交者名称 · 必填'/);
  assert.match(dialogSrc, /'合并提交者邮箱 · 必填'/);
});

test('v2.57: legacy "no merge on phone" copy is gone from native pages', () => {
  assert.ok(!dialogSrc.includes('手机端不做合并'), 'GitSyncDialog 不得残留旧文案');
  assert.ok(!dialogSrc.includes('拒绝拉取，手机端'), 'GitSyncDialog 不得残留旧拒绝文案');
  assert.ok(!syncPageSrc.includes('手机端不合并'), 'SyncPage 不得残留旧文案');
});

// ---- ETS VM 行为契约（沿用 test_git_sync_dialog 的方法提取 harness）----

function method(source, startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find method ${startMarker}`);
  return source.slice(start, end).trim();
}

const methodCode = transformSync(`
class GitSyncDialogHarness {
  ${method(dialogSrc, '  private makePullOptions(', '\n  private canPull()')}
  ${method(dialogSrc, '  private canPull(): boolean {', '\n  private async runPullAction()')}
  ${method(dialogSrc, '  private async runPullAction(): Promise<void> {', '\n  private showPullFailure(error')}
  ${method(dialogSrc, '  private showPullFailure(error: Error | Object): void {', '\n  private makeDiscardOptions(')}
}
module.exports = GitSyncDialogHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function createHarness(state = {}, action = async () => 'pushed') {
  const calls = [];
  const actionOptions = [];
  const registry = {
    currentId: () => 'repo',
    vaultDirOf: () => '/vaults/repo'
  };
  const module = { exports: {} };
  vm.runInNewContext(methodCode, {
    module,
    exports: module.exports,
    applyRemoteAuth: () => {},
    VaultRegistry: { get: () => registry },
    GitNativeService: {
      action: async (options) => {
        calls.push(options.operation);
        actionOptions.push(options);
        return action(options);
      }
    }
  });
  const dialog = new module.exports();
  Object.assign(dialog, {
    vaultId: 'repo',
    statusReady: true,
    statusEntryCount: 0,
    trackingKnown: true,
    aheadCount: 0,
    behindCount: 0,
    pushBranch: 'xt2',
    trackingBranch: 'xt2',
    remoteLabel: '',
    authUsername: '',
    authorName: '',
    authorEmail: '',
    result: 'none',
    resultTitle: '',
    resultBody: '',
    busy: false,
    pulling: false,
    selectedOp: 'push',
    progressText: '',
    statusMessage: '',
    credentialEditorOpen: false,
    retryAction: 'sync',
    requiresNewToken: false,
    discardEntryVisible: false,
    onPulled: () => {},
    effectiveToken: () => '',
    isGitHubRemote: () => true,
    startBusy: () => {},
    finishBusy: () => {},
    setStep: () => {},
    resetSelectedOpToPush: () => { dialog.selectedOp = 'push'; },
    saveCredentialsAfterRemoteSuccess: () => {},
    refreshLocalStatus: async () => {},
    ...state
  });
  return { dialog, calls, actionOptions };
}

test('v2.57 behavior: merged pull result shows the success card and resets op to push', async () => {
  const pulled = [];
  const { dialog, calls } = createHarness({
    trackingBranch: 'xt2',
    authorName: '张三',
    authorEmail: 'zhang@example.invalid',
    onPulled: () => pulled.push('pulled')
  }, async () => 'merged');

  await dialog.runPullAction();
  assert.deepEqual(calls, ['pull']);
  assert.deepEqual(pulled, ['pulled']);
  assert.equal(dialog.result, 'success');
  assert.equal(dialog.resultTitle, '已合并远端更新');
  assert.equal(dialog.selectedOp, 'push');
  assert.equal(dialog.pulling, false);
});

test('v2.57 behavior: diverged pull options forward the author identity', async () => {
  const { dialog, actionOptions } = createHarness({
    trackingBranch: 'xt2',
    authorName: '李四',
    authorEmail: 'li@example.invalid'
  }, async () => 'up-to-date');

  await dialog.runPullAction();
  const pullOptions = actionOptions.find((options) => options.operation === 'pull');
  assert.equal(pullOptions.authorName, '李四');
  assert.equal(pullOptions.authorEmail, 'li@example.invalid');
});

test('v2.57 behavior: conflict error maps to the conflict card with discard entry', () => {
  const { dialog } = createHarness({ trackingBranch: 'xt2' });
  dialog.showPullFailure(new Error('libgit2 pull failed (code -1): 拉取的远端改动与本地未推送提交存在冲突，合并已中止'));
  assert.equal(dialog.result, 'conflict');
  assert.equal(dialog.resultTitle, '自动合并遇到冲突');
  assert.equal(dialog.retryAction, 'pull');
  assert.equal(dialog.discardEntryVisible, true);
});

test('v2.57 behavior: missing identity maps to a local card without discard entry', () => {
  const { dialog } = createHarness({ trackingBranch: 'xt2' });
  dialog.showPullFailure(new Error('libgit2 pull failed (code -1): 自动合并需要提交者名称和邮箱，请先在同步页填写后再拉取'));
  assert.equal(dialog.result, 'local');
  assert.equal(dialog.resultTitle, '需要提交者署名');
  assert.equal(dialog.discardEntryVisible, false);
});

test('v2.57 behavior: clean diverged worktree still allows pulling (ahead alone never blocks)', () => {
  const diverged = createHarness({
    trackingBranch: 'xt2',
    trackingKnown: true,
    aheadCount: 2,
    behindCount: 3,
    statusEntryCount: 0
  }).dialog;
  assert.equal(diverged.canPull(), true);
});
