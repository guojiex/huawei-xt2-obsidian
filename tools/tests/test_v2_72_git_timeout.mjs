import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const nativeSrc = readSourceFile(new URL(
  '../../native/git2_napi/src/libgit2_napi.c', import.meta.url));
const dialogSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

function section(source, startMarker, endMarker, label) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start + startMarker.length);
  assert.ok(start >= 0, `missing start marker: ${label}`);
  assert.ok(end > start, `missing end marker: ${label}`);
  return source.slice(start, end);
}

test('v2.72 native: libgit2 initialization configures finite connect and I/O timeouts', () => {
  assert.match(nativeSrc, /#define GIT_NETWORK_CONNECT_TIMEOUT_MS 15000/);
  assert.match(nativeSrc, /#define GIT_NETWORK_IO_TIMEOUT_MS 30000/);
  const init = section(nativeSrc, 'static void initialize_libgit2(void) {',
    'static bool ensure_libgit2_initialized(void) {', 'libgit2 initialization');
  assert.match(init,
    /if \(git_libgit2_init\(\) < 0\) \{\s*g_init_result = -1;\s*return;\s*\}\s*if \(git_libgit2_opts\(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT,\s*GIT_NETWORK_CONNECT_TIMEOUT_MS\) < 0 \|\|\s*git_libgit2_opts\(GIT_OPT_SET_SERVER_TIMEOUT,\s*GIT_NETWORK_IO_TIMEOUT_MS\) < 0\) \{[\s\S]*?g_init_result = -1;\s*return;\s*\}\s*g_init_result = 0;/,
    'both timeouts must be configured before initialization reports success');
  assert.ok(init.indexOf('GIT_OPT_SET_SERVER_CONNECT_TIMEOUT') <
    init.indexOf('GIT_OPT_SET_SERVER_TIMEOUT'), 'connect timeout is set before the I/O timeout');

  assert.equal((nativeSrc.match(/git_libgit2_init\(\)/g) ?? []).length, 1,
    'libgit2 is initialized exactly once through pthread_once');
  assert.equal((nativeSrc.match(/GIT_OPT_SET_SERVER_CONNECT_TIMEOUT/g) ?? []).length, 1,
    'connect timeout is process-wide and set at the one initialization boundary');
  assert.equal((nativeSrc.match(/\bGIT_OPT_SET_SERVER_TIMEOUT\b/g) ?? []).length, 1,
    'I/O timeout is process-wide and set at the one initialization boundary');
  const ensure = section(nativeSrc, 'static bool ensure_libgit2_initialized(void) {',
    'static bool set_progress_number', 'initialization gate');
  assert.match(ensure, /pthread_once\(&g_init_once, initialize_libgit2\) == 0 && g_init_result >= 0/,
    'a failed timeout setup must make initialization fail closed');

  const execute = section(nativeSrc, 'static void execute_git_operation(',
    'static void complete_git_operation(', 'native operation execution');
  assert.match(execute, /if \(!ensure_libgit2_initialized\(\)\)[\s\S]*?g_clone_mutex/,
    'git operations must enter libgit2 through the timeout-configured initialization gate');
});

test('v2.72 native: existing pull cancellation checks still win before local writes', () => {
  const execute = section(nativeSrc, 'static void execute_git_operation(',
    'static void complete_git_operation(', 'native operation execution');
  assert.match(execute,
    /result = fetch_target_branch\(remote, work, &callbacks, &headers\);[\s\S]*?if \(result != 0 && pull_cancel_requested\(work\)\) \{\s*mark_pull_cancelled\(work, GIT_EUSER\);/,
    'a timed-out fetch with a cancellation request must still be reported as cancelled');
  const pullBranch = section(
    execute,
    '} else if (result == 0 && strcmp(work->operation, "pull") == 0) {',
    '} else if (result == 0 && strcmp(work->operation, "discardLocal") == 0) {',
    'pull branch');
  assert.ok(pullBranch.indexOf('if (pull_cancel_requested(work)) {') <
    pullBranch.indexOf('result = pull_target_branch(repository, work);'),
  'a timeout before the local write phase must not have advanced into pull_target_branch');
});

test('v2.72 dialog: timeout is a dedicated result after cancellation and before auth/network', () => {
  assert.match(dialogSrc,
    /type GitSyncResult = 'none' \| 'success' \| 'cancelled' \| 'timeout' \| 'stale' \| 'auth' \| 'network' \| 'local' \| 'conflict';/);
  const failure = section(dialogSrc, 'private showPullFailure(error: Error | Object): void {',
    'private async runPrimaryAction()', 'pull failure classification');
  const cancelAt = failure.indexOf("if (lower.includes('pull cancelled by user')) {");
  const timeoutAt = failure.indexOf(
    "if (lower.includes('timed out') || lower.includes('timeout')) {");
  const networkAt = failure.indexOf("this.result = 'network';");
  assert.ok(cancelAt >= 0 && timeoutAt > cancelAt && networkAt > timeoutAt,
    'the timeout branch must follow cancellation and precede ordinary network classification');

  const branch = failure.slice(timeoutAt, failure.indexOf('return;', timeoutAt));
  assert.match(branch,
    /this\.result = 'timeout';[\s\S]*?this\.retryAction = 'pull';[\s\S]*?this\.requiresNewToken = false;[\s\S]*?this\.discardEntryVisible = false;[\s\S]*?this\.resultTitle = '拉取超时';[\s\S]*?this\.resultBody = '[^']*本地分支与工作区未被改动[^']*';[\s\S]*?this\.progressText = '超时';/);
  assert.doesNotMatch(branch, /this\.result = '(?:cancelled|network|auth|local|conflict|success)'/);
  assert.doesNotMatch(branch, /saveCredential|onPulled|refreshLocalStatus/);
  assert.match(failure, /const lower: string = message\.toLowerCase\(\);/);
});
