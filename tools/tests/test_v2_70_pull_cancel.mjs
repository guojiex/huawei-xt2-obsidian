import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const nativeSrc = readSourceFile(new URL(
  '../../native/git2_napi/src/libgit2_napi.c', import.meta.url));
const serviceSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/git/GitNativeService.ets', import.meta.url));
const dialogSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));
const mainDts = readSourceFile(new URL(
  '../../entry/src/main/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));
const testDts = readSourceFile(new URL(
  '../../entry/src/ohosTest/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));

function section(source, startMarker, endMarker, label) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start + startMarker.length);
  assert.ok(start >= 0, `missing start marker: ${label}`);
  assert.ok(end > start, `missing end marker: ${label}`);
  return source.slice(start, end);
}

test('v2.70 native: pull cancellation is an atomic generation scoped to pull work', () => {
  const work = section(nativeSrc, 'typedef struct {', '} git_operation_work_t;', 'operation work');
  assert.match(work, /unsigned long long pull_cancel_generation;/);
  assert.match(nativeSrc, /static const char \*const PULL_CANCELLED_DETAIL = "pull cancelled by user";/);
  assert.match(nativeSrc, /static unsigned long long g_pull_cancel_generation = 0;/);

  const helpers = section(nativeSrc, 'static unsigned long long current_pull_cancel_generation(void) {',
    '// 统一写入「已取消」错误详情', 'pull cancellation helpers');
  assert.match(helpers, /return __atomic_load_n\(&g_pull_cancel_generation, __ATOMIC_SEQ_CST\);/);
  assert.match(helpers, /\(void\)__atomic_add_fetch\(&g_pull_cancel_generation, 1, __ATOMIC_SEQ_CST\);/);
  assert.match(helpers, /strcmp\(work->operation, "pull"\) != 0/);
  assert.match(helpers, /return current_pull_cancel_generation\(\) != work->pull_cancel_generation;/);
  assert.match(helpers, /free\(work->error_message\);\s*work->error_message = detail;/);
  assert.ok(!helpers.includes('g_clone_mutex'), 'cancel must never wait on the worker-held mutex');

  const action = section(nativeSrc, 'static napi_value git_action_async(', 'static napi_value register_module(',
    'gitAction registration');
  const capture = action.indexOf('work->pull_cancel_generation = current_pull_cancel_generation();');
  const queue = action.lastIndexOf('napi_queue_async_work(env, work->async_work)');
  assert.ok(capture >= 0, 'gitAction must capture its cancellation generation');
  assert.ok(queue > capture, 'generation must be captured before the work is queued');

  const cancel = section(nativeSrc, 'static napi_value cancel_pull(', 'static napi_value clone_async(',
    'cancelPull N-API export');
  assert.match(cancel, /request_pull_cancel\(\);/);
  assert.match(nativeSrc, /\{"cancelPull", NULL, cancel_pull, NULL, NULL, NULL, napi_default, NULL\}/);
  assert.ok(!/clear_pull_cancel/.test(nativeSrc),
    'a stale cancel request must not poison a later pull which captures the newer generation');
});

test('v2.70 native: every fetch callback observes cancellation and aborts with GIT_EUSER', () => {
  const progress = section(nativeSrc, 'static int report_operation_progress(',
    'static int report_operation_sideband_progress(', 'transfer progress callback');
  const sideband = section(nativeSrc, 'static int report_operation_sideband_progress(',
    'static void emit_operation_phase(', 'sideband callback');
  const credentials = section(nativeSrc, 'static int acquire_operation_credentials(',
    'static int record_push_update(', 'credentials callback');

  for (const [name, body] of [['transfer progress', progress], ['sideband', sideband],
    ['credentials', credentials]]) {
    assert.match(body, /if \(pull_cancel_requested\(work\)\) \{\s*return GIT_EUSER;\s*\}/,
      `${name} must abort a cancelled fetch`);
  }
  const auth = section(nativeSrc, 'static int configure_remote_auth(', 'static int check_workdir_clean(',
    'remote callback setup');
  assert.match(auth, /callbacks->transfer_progress = report_operation_progress;/);
  assert.match(auth, /callbacks->sideband_progress = report_operation_sideband_progress;/);
  assert.match(auth, /callbacks->credentials = acquire_operation_credentials;/);
});

test('v2.70 native: cancellation is only checked before the local write phase starts', () => {
  const execute = section(nativeSrc, 'static void execute_git_operation(', 'static void complete_git_operation(',
    'native operation execution');
  const beforeLookup = execute.slice(execute.indexOf('if (git_repository_open_ext(&repository'),
    execute.indexOf('if (git_remote_lookup(&remote, repository, "origin")'));
  assert.match(beforeLookup, /if \(pull_cancel_requested\(work\)\)[\s\S]*?mark_pull_cancelled\(work, GIT_EUSER\);/,
    'a queued pull cancelled before it starts must not open a remote');

  const afterFetch = execute.slice(execute.indexOf('result = fetch_target_branch('),
    execute.indexOf('if (result == 0 && strcmp(work->operation, "push") == 0)'));
  assert.match(afterFetch,
    /if \(result != 0 && pull_cancel_requested\(work\)\) \{\s*mark_pull_cancelled\(work, GIT_EUSER\);\s*result = GIT_EUSER;\s*goto operation_failed;/,
    'a cancelled failed fetch must prefer the fixed cancellation error');

  const pullBranch = execute.slice(
    execute.indexOf('} else if (result == 0 && strcmp(work->operation, "pull") == 0) {'),
    execute.indexOf('} else if (result == 0 && strcmp(work->operation, "discardLocal") == 0) {'));
  const lastGate = pullBranch.indexOf('if (pull_cancel_requested(work)) {');
  const localWrite = pullBranch.indexOf('result = pull_target_branch(repository, work);');
  assert.ok(lastGate >= 0 && lastGate < localWrite,
    'the final cancellation gate must precede the first local write');
  assert.match(pullBranch,
    /if \(pull_cancel_requested\(work\)\) \{\s*mark_pull_cancelled\(work, GIT_EUSER\);\s*result = GIT_EUSER;\s*goto operation_failed;\s*\}\s*free\(work->result_text\);\s*work->result_text = NULL;\s*result = pull_target_branch/);
  const writePhase = pullBranch.slice(localWrite);
  assert.ok(!writePhase.includes('pull_cancel_requested'),
    'checkout, merge, and ref writes must not be interrupted halfway through');
});

test('v2.70 bridge: both N-API declarations and the ArkTS service expose cancelPull', () => {
  assert.equal(mainDts, testDts, 'main and ohosTest libgit2_napi declarations must stay byte-identical');
  assert.match(mainDts, /cancelClone\(\): void;\s*cancelPull\(\): void;\s*gitAction\(options: Git2ActionOptions\): Promise<string>;/);
  const service = section(serviceSrc, 'static async cancelPull(): Promise<void> {', 'static async repositoryState(',
    'GitNativeService.cancelPull');
  assert.match(service, /await GitNativeService\.nativeModule\(\);/);
  assert.match(service, /const fn: \(\) => void = native\.cancelPull;/);
  assert.match(service, /\n\s*fn\(\);/, 'cancelPull must invoke the native method');
});

test('v2.70 dialog: the footer exposes cancel only while pulling and guards duplicate requests', () => {
  assert.match(dialogSrc,
  /type GitSyncResult = 'none' \| 'success' \| 'cancelled' \| 'timeout' \| 'stale' \| 'auth' \| 'network' \| 'local' \| 'conflict';/);
  assert.match(dialogSrc, /@State pullCancelling: boolean = false;/);

  const pullOptions = section(dialogSrc, 'private makePullOptions(token: string): Git2ActionOptions {',
    'private canPull(): boolean {', 'pull options');
  assert.match(pullOptions, /onProgress:[\s\S]*?if \(this\.pullCancelling\) \{\s*return;\s*\}[\s\S]*?GitNativeService\.progressLabel/,
    'progress events must not replace the cancelling status with fetch counts');

  const runPull = section(dialogSrc, 'private async runPullAction(): Promise<void> {',
    'private async cancelPull(): Promise<void> {', 'runPullAction');
  assert.ok(runPull.indexOf('this.pullCancelling = false;') < runPull.indexOf('this.pulling = true;'),
    'each new pull must start with a fresh UI cancellation latch');
  assert.match(runPull, /} finally \{\s*this\.pulling = false;\s*this\.pullCancelling = false;\s*this\.finishBusy\(\);/);
  assert.match(runPull, /catch \(error\) \{\s*this\.showPullFailure\(error\);\s*await this\.refreshLocalStatus\(\);/);

  const cancel = section(dialogSrc, 'private async cancelPull(): Promise<void> {',
    'private footerSecondaryLabel(): string {', 'cancelPull UI method');
  assert.match(cancel, /if \(!this\.busy \|\| !this\.pulling \|\| this\.pullCancelling\) \{\s*return;\s*\}/);
  assert.match(cancel, /this\.pullCancelling = true;\s*this\.progressText = '正在取消拉取…';/);
  assert.match(cancel, /await GitNativeService\.cancelPull\(\);/);
  assert.match(cancel, /catch \(_error\) \{[\s\S]*?this\.pullCancelling = false;[\s\S]*?取消失败，拉取仍在继续/);

  const footer = section(dialogSrc, 'private footerSecondaryLabel(): string {',
    'private showPullFailure(error', 'footer secondary-action helpers');
  assert.match(footer, /if \(!this\.busy\) \{\s*return '关闭';\s*\}[\s\S]*?this\.pullCancelling \? '正在取消…' : '取消'/);
  assert.match(footer, /if \(!this\.busy\) \{\s*return true;\s*\}[\s\S]*?return this\.pulling && !this\.pullCancelling;/);
  assert.match(footer, /if \(!this\.busy\) \{\s*this\.dismiss\(\);\s*return;\s*\}\s*if \(this\.pulling\) \{\s*void this\.cancelPull\(\);/);

  const dialogFooter = section(dialogSrc, 'private DialogFooter() {', '\n  build()', 'DialogFooter builder');
  assert.match(dialogFooter, /this\.footerSecondaryLabel\(\)/);
  assert.match(dialogFooter, /this\.footerSecondaryEnabled\(\)/);
  assert.match(dialogFooter, /this\.onFooterSecondaryAction\(\)/);
  assert.ok(!dialogFooter.includes("this.busy ? '取消' : '关闭'"), 'the old always-disabled busy label is gone');
});

test('v2.70 dialog: native cancellation gets a neutral, retryable card with its own marker', () => {
  const failure = section(dialogSrc, 'private showPullFailure(error: Error | Object): void {',
    'private async runPrimaryAction()', 'pull failure classification');
  const marker = failure.indexOf("if (lower.includes('pull cancelled by user')) {");
  const network = failure.indexOf("this.result = 'network';");
  assert.ok(marker >= 0 && marker < network, 'the fixed cancellation marker must be classified before network');
  assert.match(failure.slice(marker, failure.indexOf('return;', marker)),
    /this\.result = 'cancelled';[\s\S]*?this\.retryAction = 'pull';[\s\S]*?this\.requiresNewToken = false;[\s\S]*?this\.discardEntryVisible = false;[\s\S]*?this\.resultTitle = '已取消拉取';[\s\S]*?this\.resultBody = '[^']*本地分支与工作区未被改动[^']*';[\s\S]*?this\.progressText = '已取消';/);

  const panel = section(dialogSrc, 'private ResultPanel() {', '@Builder', 'ResultPanel builder');
  assert.match(panel, /this\.result === 'success'[\s\S]*?this\.result === 'cancelled' \? \$r\('app\.color\.text_secondary'\) : \$r\('app\.color\.danger'\)/);
  assert.match(panel, /this\.result === 'success' \? \$r\('app\.color\.success_bg'\)\s*:\s*this\.result === 'cancelled' \? \$r\('app\.color\.bg_secondary'\) : \$r\('app\.color\.danger_bg'\)/);

  const retry = section(dialogSrc, 'private retryActionLabel(): string {',
    'private retryActionEnabled(): boolean {', 'retry action label');
  assert.match(retry, /if \(this\.retryAction === 'pull'\) \{\s*return this\.result === 'auth' \? '验证并重试拉取' : '重试拉取';/);
  const retryAction = section(dialogSrc, 'private retryFailedOperation(): void {',
    'private dismissResult(): void {', 'retry action');
  assert.match(retryAction, /const action: GitSyncRetryAction = this\.retryAction;\s*this\.dismissResult\(\);\s*if \(action === 'remoteStatus'\)/);
  assert.match(retryAction, /if \(action === 'pull'\) \{\s*void this\.runPullAction\(\);/);
});
