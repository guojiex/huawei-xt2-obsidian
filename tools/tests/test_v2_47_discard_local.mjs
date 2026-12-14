/*
 * v2.47「拉取受阻时丢弃本地改动并对齐远端」——native 数据层 + 类型声明 + ArkTS 接线契约测试。
 *
 * 锁六件事：
 * 1. native discard_local_to_remote：分支一致性 / 远端存在性校验、未跟踪碰撞检查先于
 *    GIT_RESET_HARD、未跟踪文件绝不主动删除、成功标记 "discarded"；
 * 2. discardLocal 进白名单且复用 fetch 链路（认证/CA/进度），fetch 成功后才调 reset；
 * 3. get_repository_state 新增 untrackedCount 出参（GIT_STATUS_WT_NEW 计数，trash 口径一致）；
 * 4. 两份 Index.d.ts 字节一致且均含 discardLocal 联合成员与 untrackedCount 字段；
 * 5. GitSyncDialog：危险入口只在 pull 的 local/stale 失败态露出、promptAction 两步确认、
 *    取消零 native 调用、成功走 onDiscarded（区别于 pull 的 onPulled）、失败分类保留「库未变」语义；
 * 6. Index 侧 onDiscarded 接线到 refreshWorkspaceAfterDiscard，其中清未保存守卫并作废整库草稿。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const nativeSrc = readSourceFile(new URL('../../native/git2_napi/src/libgit2_napi.c', import.meta.url));
const dtsMain = readSourceFile(new URL(
  '../../entry/src/main/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));
const dtsTest = readSourceFile(new URL(
  '../../entry/src/ohosTest/cpp/types/libgit2_napi/Index.d.ts', import.meta.url));
const dialog = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));
const indexEts = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const guardSrc = readSourceFile(new URL(
  '../../entry/src/main/ets/model/WorkspaceEditGuard.ets', import.meta.url));

// ---- native C 契约 ----

test('v2.47 native: reset header included and discard_local_to_remote declared+wired', () => {
  assert.match(nativeSrc, /#include <git2\/reset\.h>/);
  assert.match(nativeSrc, /static int discard_local_to_remote\(git_repository \*repository,\s*\n\s*git_operation_work_t \*work\)/);
  // 白名单：discardLocal 是受校验的合法 operation。
  assert.match(nativeSrc, /strcmp\(work->operation, "discardLocal"\) != 0/);
});

test('v2.47 native: discardLocal reuses the fetch/auth path and only resets after fetch succeeds', () => {
  // fetch/push/pull/discardLocal 共用 origin 查找、CA 配置与 configure_remote_auth。
  assert.match(nativeSrc, /strcmp\(work->operation, "discardLocal"\) == 0\) \{\s*\n\s*if \(git_remote_lookup/);
  // fetch 成功之后才进入 discard 实现。
  assert.match(nativeSrc,
    /else if \(result == 0 && strcmp\(work->operation, "discardLocal"\) == 0\) \{\s*\n\s*free\(work->result_text\);\s*\n\s*work->result_text = NULL;\s*\n\s*result = discard_local_to_remote\(repository, work\);/);
});

test('v2.47 native: untracked collision check runs before any reset and aborts with zero mutation', () => {
  const fn = nativeSrc.slice(nativeSrc.indexOf('static int discard_local_to_remote'),
    nativeSrc.indexOf('// v2.10：重新关联远端'));
  const collisionIndex = fn.indexOf('git_tree_entry_bypath');
  const resetIndex = fn.indexOf('git_reset(');
  assert.ok(collisionIndex > 0 && resetIndex > collisionIndex,
    '碰撞检查必须先于 git_reset，保证中止时库零改动');
  // 命中碰撞即报「同名…已中止」并 goto cleanup，reset 不可达。
  assert.match(fn, /与远端内容同名，已中止；请改名或移走该文件后重试/);
  assert.match(fn, /goto cleanup;\s*\n\s*\}\s*\n\s*if \(lookup_result != GIT_ENOTFOUND\)/);
  // 状态扫描包含未跟踪项且递归未跟踪目录，trash 路径跳过。
  assert.match(fn, /GIT_STATUS_OPT_INCLUDE_UNTRACKED \|\s*\n\s*GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS/);
  assert.match(fn, /\(entry->status & GIT_STATUS_WT_NEW\) == 0/);
  assert.match(fn, /if \(path == NULL \|\| is_trash_path\(path\)\)/);
  // 函数体内绝不主动删除未跟踪文件（无 unlink/rmap/rddir 类调用）。
  assert.ok(!/git_index_remove|unlink|git_repository_set_workdir|rmdir/.test(fn),
    'discard 不得删除未跟踪文件');
});

test('v2.47 native: branch and remote-guard errors plus HARD reset success marker', () => {
  const fn = nativeSrc.slice(nativeSrc.indexOf('static int discard_local_to_remote'),
    nativeSrc.indexOf('// v2.10：重新关联远端'));
  assert.match(fn, /当前分支与目标分支不一致，请先切换到目标分支再对齐远端/);
  assert.match(fn, /远端没有目标分支，无法对齐/);
  assert.match(fn, /git_reset\(repository, \(git_object \*\)remote_commit, GIT_RESET_HARD, NULL\)/);
  assert.match(fn, /work->result_text = strdup\("discarded"\)/);
  // 成功才置 result=0；strdup 失败仍返回 -1。
  assert.match(fn, /result = work->result_text != NULL \? 0 : -1;/);
});

test('v2.47 native: repository state reports untrackedCount from WT_NEW entries', () => {
  assert.match(nativeSrc, /size_t untracked_count = 0;/);
  assert.match(nativeSrc, /if \(\(flags & GIT_STATUS_WT_NEW\) != 0\) \{\s*\n\s*untracked_count\+\+;\s*\n\s*\}/);
  assert.match(nativeSrc, /napi_create_double\(env, \(double\)untracked_count, &untracked_count_value\)/);
  assert.match(nativeSrc, /napi_set_named_property\(env, result, "untrackedCount", untracked_count_value\)/);
});

// ---- 类型声明 ----

test('v2.47 d.ts: both declarations identical and expose discardLocal + untrackedCount', () => {
  assert.equal(dtsMain, dtsTest, 'main 与 ohosTest 类型声明必须字节一致');
  for (const dts of [dtsMain, dtsTest]) {
    assert.match(dts, /operation: 'stage' \| 'commit' \| 'fetch' \| 'push' \| 'pull' \| 'discardLocal' \| 'reattach';/);
    assert.match(dts, /untrackedCount: number;/);
  }
});

// ---- GitSyncDialog 静态契约 ----

test('v2.47 dialog: discard entry gated to pull local/stale failure states only', () => {
  // v2.57 门控：非忙碌 + retryAction='pull' + 结果为 local/stale/conflict + discardEntryVisible
  // （身份缺失类 local 卡该位为 false，不露出危险入口）。
  assert.match(dialog,
    /if \(!this\.busy && this\.retryAction === 'pull' &&\s*\n\s*\(this\.result === 'local' \|\| this\.result === 'stale' \|\| this\.result === 'conflict'\) &&\s*\n\s*this\.discardEntryVisible\) \{\s*\n\s*Text\('丢弃本地改动，对齐远端'\)/);
  // 危险色 + 破坏性读屏文案。
  assert.match(dialog, /\.fontColor\(\$r\('app\.color\.danger'\)\)/);
  assert.match(dialog, /\.accessibilityText\('丢弃本地改动并对齐远端，破坏性操作，需二次确认'\)/);
  // 正常流程的页脚不含丢弃入口。
  const footer = dialog.slice(dialog.indexOf('private DialogFooter() {'), dialog.indexOf('build() {'));
  assert.ok(!footer.includes('丢弃'), '页脚不得出现破坏性丢弃入口');
});

test('v2.47 dialog: makeDiscardOptions targets discardLocal with tracking branch and auth wiring', () => {
  const fn = dialog.slice(dialog.indexOf('private makeDiscardOptions'),
    dialog.indexOf('private async runDiscardLocal'));
  assert.match(fn, /operation: 'discardLocal'/);
  assert.match(fn, /repositoryPath: VaultRegistry\.get\(\)\.vaultDirOf\(this\.vaultId\)/);
  assert.match(fn, /targetBranch: this\.trackingBranch/);
  assert.match(fn, /applyRemoteAuth\(options, this\.remoteLabel, this\.authUsername\.trim\(\), token\)/);
});

test('v2.47 dialog: two-step confirmation lists N/M/K and danger button is index 1', () => {
  const fn = dialog.slice(dialog.indexOf('private async runDiscardLocal'),
    dialog.indexOf('private showDiscardFailure'));
  assert.match(fn, /title: '丢弃本地改动，对齐远端？'/);
  assert.match(fn, /将丢弃 ' \+ this\.statusEntryCount\.toString\(\) \+ ' 处未提交更改/);
  assert.match(fn, /个未推送提交将被放弃，且无法找回/);
  assert.match(fn, /个未跟踪文件会原样保留/);
  // 取消按钮 index 0 用次要色，确认按钮 index 1 用 danger。
  assert.match(fn, /\{ text: '取消', color: \$r\('app\.color\.text_secondary'\) \},\s*\n\s*\{ text: '丢弃并对齐', color: \$r\('app\.color\.danger'\) \}/);
  // 只有 confirmResult.index === 1 才继续，其余零副作用返回。
  assert.match(fn, /if \(confirmResult\.index !== 1\) \{\s*\n\s*return;\s*\n\s*\}/);
  // 成功走 onDiscarded 而非 onPulled。
  assert.match(fn, /if \(discardResult === 'discarded'\) \{\s*\n\s*this\.onDiscarded\(\);/);
  assert.ok(!/this\.onPulled\(\)/.test(fn), 'discard 成功不得触发 pull 刷新回调');
});

test('v2.47 dialog: failure classifier keeps local-library-unchanged wording', () => {
  const fn = dialog.slice(dialog.indexOf('private showDiscardFailure'),
    dialog.indexOf('/** v2.10：远端地址校验'));
  // 碰撞 → local 态且明确「已中止且本地库内容未变」。
  assert.match(fn, /message\.includes\('同名'\) \|\| message\.includes\('中止'\)/);
  assert.match(fn, /this\.resultTitle = '存在同名未跟踪文件'/);
  assert.match(fn, /this\.resultBody = '已中止且本地库内容未变。'/);
  // 认证失败固定 retryAction='pull' 并打开令牌编辑器。
  assert.match(fn, /this\.retryAction = 'pull'/);
  assert.match(fn, /this\.result = 'auth';\s*\n\s*this\.requiresNewToken = true/);
  // 其余网络/分支类失败都强调本地库内容未变。
  const unchangedCount = (fn.match(/本地库内容未变/g) || []).length;
  assert.ok(unchangedCount >= 3, '三类失败文案都应声明本地库内容未变');
});

// ---- VM 行为：确认/取消/成功/失败 ----

function method(startMarker, endMarker) {
  const start = dialog.indexOf(startMarker);
  const end = dialog.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find method ${startMarker}`);
  return dialog.slice(start, end).trim();
}

// 只切 discard 三方法；startBusy/finishBusy 依赖 shouldCommitChanges/FocusRequest 等
// 一整套 ArkUI 成员，VM 行为测试里以实例桩覆盖（见 createHarness 的 Object.assign）。
const harnessCode = transformSync(`
class GitSyncDialogHarness {
  ${method('  private makeDiscardOptions(token: string): Git2ActionOptions {', '\n  private async runDiscardLocal')}
  ${method('  private async runDiscardLocal(): Promise<void> {', '\n  private showDiscardFailure')}
  ${method('  private showDiscardFailure(error: Error | Object): void {', '\n  /** v2.10：远端地址校验')}
}
module.exports = GitSyncDialogHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function createHarness(options = {}) {
  const calls = [];
  const actionOptions = [];
  const discardedEvents = [];
  const pulledEvents = [];
  const confirmIndex = options.confirmIndex ?? 1;
  const registry = {
    currentId: () => 'repo',
    vaultDirOf: () => '/vaults/repo',
    recordGitSync: () => {}
  };
  const module = { exports: {} };
  const sandbox = {
    module,
    exports: module.exports,
    applyRemoteAuth: () => {},
    VaultRegistry: { get: () => registry },
    GitNativeService: {
      progressLabel: () => '进度',
      action: async (opts) => {
        calls.push(opts.operation);
        actionOptions.push(opts);
        return options.actionResult instanceof Error
          ? Promise.reject(options.actionResult)
          : (options.actionResult ?? 'discarded');
      }
    }
  };
  // ArkUI 资源/装饰器在纯逻辑切片里只以 $r(...) 调用出现（确认按钮颜色），给个恒等桩。
  sandbox.$r = (id) => id;
  vm.runInNewContext(harnessCode, sandbox);
  const dlg = new module.exports();
  Object.assign(dlg, {
    vaultId: 'repo',
    busy: false,
    pulling: false,
    // v2.56：操作选择状态与复位桩（真实复位即把选中操作钉回 push）。
    selectedOp: 'push',
    resetSelectedOpToPush: () => { dlg.selectedOp = 'push'; },
    trackingBranch: 'main',
    remoteLabel: 'github.com/o/r',
    authUsername: '',
    statusEntryCount: 2,
    aheadCount: 1,
    untrackedCount: 3,
    result: 'local',
    retryAction: 'pull',
    requiresNewToken: false,
    credentialEditorOpen: false,
    progressText: '',
    statusMessage: '',
    resultTitle: '',
    resultBody: '',
    // busy 生命周期以桩覆盖，避免引入真实 startBusy 的 ArkUI 依赖；断言只关心最终态。
    startBusy: () => { dlg.busy = true; },
    finishBusy: () => { dlg.busy = false; },
    onBusyChange: () => {},
    effectiveToken: () => '',
    isGitHubRemote: () => true,
    saveCredentialsAfterRemoteSuccess: () => {},
    refreshLocalStatus: async () => {},
    onDiscarded: () => { discardedEvents.push('discarded'); },
    onPulled: () => { pulledEvents.push('pulled'); },
    startBusyInner: null,
    getUIContext: () => ({
      getPromptAction: () => ({
        showDialog: async () => ({ index: confirmIndex })
      })
    })
  }, options.state ?? {});
  return { dlg, calls, actionOptions, discardedEvents, pulledEvents };
}

test('v2.47 VM: confirming the dialog runs discardLocal once and fires onDiscarded only', async () => {
  const { dlg, calls, actionOptions, discardedEvents, pulledEvents } =
    createHarness({ confirmIndex: 1 });
  await dlg.runDiscardLocal();
  assert.deepEqual(calls, ['discardLocal']);
  assert.deepEqual(discardedEvents, ['discarded']);
  assert.deepEqual(pulledEvents, []);
  assert.equal(actionOptions[0].targetBranch, 'main');
  assert.equal(dlg.result, 'success');
  assert.equal(dlg.resultTitle, '已对齐远端');
  assert.equal(dlg.busy, false);
  assert.equal(dlg.pulling, false);
  assert.match(dlg.resultBody, /未跟踪文件已保留/);
});

test('v2.47 VM: canceling the confirmation makes zero native calls', async () => {
  const { dlg, calls, discardedEvents } = createHarness({ confirmIndex: 0 });
  await dlg.runDiscardLocal();
  assert.deepEqual(calls, []);
  assert.deepEqual(discardedEvents, []);
  assert.equal(dlg.busy, false, '取消不得进入忙碌态');
});

test('v2.47 VM: busy guard and empty tracking branch block the operation', async () => {
  const busy = createHarness({ state: { busy: true } });
  await busy.dlg.runDiscardLocal();
  assert.deepEqual(busy.calls, []);

  const noBranch = createHarness({ state: { trackingBranch: '' } });
  await noBranch.dlg.runDiscardLocal();
  assert.deepEqual(noBranch.calls, []);
});

test('v2.47 VM: non-GitHub remote without username opens credential editor instead of calling native', async () => {
  const { dlg, calls } = createHarness({
    state: {
      effectiveToken: () => 'some-token',
      isGitHubRemote: () => false,
      authUsername: ''
    }
  });
  await dlg.runDiscardLocal();
  assert.deepEqual(calls, []);
  assert.equal(dlg.result, 'auth');
  assert.equal(dlg.credentialEditorOpen, true);
  assert.equal(dlg.retryAction, 'pull');
});

test('v2.47 VM: collision error is classified local with zero-mutation wording', async () => {
  const { dlg, calls } = createHarness({
    actionResult: new Error('未跟踪文件 notes/new.md 与远端内容同名，已中止；请改名或移走该文件后重试')
  });
  await dlg.runDiscardLocal();
  assert.deepEqual(calls, ['discardLocal']);
  assert.equal(dlg.result, 'local');
  assert.equal(dlg.resultTitle, '存在同名未跟踪文件');
  assert.match(dlg.resultBody, /已中止且本地库内容未变/);
  assert.equal(dlg.busy, false);
});

test('v2.47 VM: auth failure flips to auth state and opens the token editor', async () => {
  const { dlg } = createHarness({
    actionResult: new Error('request failed with status code: 401')
  });
  await dlg.runDiscardLocal();
  assert.equal(dlg.result, 'auth');
  assert.equal(dlg.requiresNewToken, true);
  assert.equal(dlg.credentialEditorOpen, true);
});

test('v2.47 VM: unexpected result text leaves the dialog in none status without onDiscarded', async () => {
  const { dlg, discardedEvents } = createHarness({ actionResult: 'up-to-date' });
  await dlg.runDiscardLocal();
  assert.equal(dlg.result, 'none');
  assert.match(dlg.statusMessage, /本地已与远端/);
  assert.deepEqual(discardedEvents, []);
});

// ---- Index 接线与守卫/草稿作废 ----

test('v2.47 Index: GitSyncPane wires onDiscarded to the dedicated workspace refresh', () => {
  assert.match(indexEts, /onDiscarded: \(\): void => \{ void this\.refreshWorkspaceAfterDiscard\(\); \}/);
  const fn = indexEts.slice(indexEts.indexOf('private async refreshWorkspaceAfterDiscard'),
    indexEts.indexOf('private resetSaveFeedback'));
  assert.match(fn, /WorkspaceEditGuard\.clearVault\(vaultId\)/);
  assert.match(fn, /NoteDraftService\.discardVault\(VaultRegistry\.get\(\), vaultId\)/);
  assert.match(fn, /FullTextSearchService\.invalidateReconcile\(vaultId\)/);
  assert.match(fn, /this\.refreshFileTree\(\)/);
  assert.match(fn, /await this\.refreshWorkspaceAfterXiaoyi\(\)/);
  // 草稿清理失败被吞掉且不阻断主刷新。
  assert.match(fn, /catch \(_error\)/);
});

test('v2.47 WorkspaceEditGuard.clearVault removes both panes of the vault and no other vault', () => {
  assert.match(guardSrc, /static clearVault\(vaultId: string\): void/);
  const fn = guardSrc.slice(guardSrc.indexOf('static clearVault'));
  assert.match(fn, /const leftPrefix: string = '\["left","' \+ vaultId \+ '"'/);
  assert.match(fn, /const rightPrefix: string = '\["right","' \+ vaultId \+ '"'/);
  assert.match(fn, /unsaved\.forEach\(\(key: string\): void => \{[\s\S]*?unsaved\.delete\(key\)/);
  // 空 vaultId 直接返回，避免误清。
  assert.match(fn, /if \(vaultId\.length === 0\) \{\s*\n\s*return;\s*\n\s*\}/);
});
