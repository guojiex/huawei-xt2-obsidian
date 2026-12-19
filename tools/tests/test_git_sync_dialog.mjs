import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const source = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

function method(startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find GitSyncDialog method ${startMarker}`);
  return source.slice(start, end).trim();
}

const methodCode = transformSync(`
class GitSyncDialogHarness {
  ${method('  private trackingTargetLabel(): string {', '\n  private remoteStepIndex()')}
  ${method('  private remoteStepIndex(): number {', '\n  private progressStepLabels()')}
  ${method('  private progressStepLabels(): string[] {', '\n  private shouldCommitChanges()')}
  ${method('  private shouldCommitChanges(): boolean {', '\n  private waitingStatusText()')}
  ${method('  private primaryActionEnabled(): boolean {', '\n  private primaryActionLabel()')}
  ${method('  private primaryActionLabel(): string {', '\n  private saveBranch()')}
  ${method('  private canPush(): boolean {', '\n  private startBusy(')}
  ${method('  private startBusy(', '\n  private finishBusy()')}
  ${method('  private finishBusy(): void {', '\n  private setStep(')}
  ${method('  private setStep(', '\n  private showOperationFailure(')}
  ${method('  private makePullOptions(', '\n  private canPull()')}
  ${method('  private canPull(): boolean {', '\n  private async runPullAction()')}
  ${method('  private async runPullAction(): Promise<void> {', '\n  private showPullFailure(error')}
  ${method('  private showPullFailure(error: Error | Object): void {', '\n  private async runPrimaryAction()')}
  ${method('  private async runPrimaryAction(): Promise<void> {', '\n  private canPush()')}
  ${method('  private retryActionLabel(): string {', '\n  private retryActionEnabled()')}
  ${method('  private toggleTokenVisible(): void {', '\n  private retryActionLabel')}
  ${method('  private retryFailedOperation(): void {', '\n  private dismissResult()')}
  ${method('  private dismissResult(): void {', '\n  @Builder')}
}
module.exports = GitSyncDialogHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function createHarness(state = {}, action = async () => 'pushed', storedToken = null,
  cancelPull = async () => {}) {
  const calls = [];
  const actionOptions = [];
  const cancelCalls = [];
  const registry = {
    currentId: () => 'repo',
    vaultDirOf: () => '/vaults/repo',
    recordGitSync: () => {}
  };
  const module = { exports: {} };
  vm.runInNewContext(methodCode, {
    module,
    exports: module.exports,
    // v2.60：finishBusy 终态用 setTimeout(0) 驱动结果卡滚动；VM 内同步执行即可。
    setTimeout: (fn) => { fn(); },
    // v2.60：ArkUI Scroller 的 VM 桩；字段声明不在方法切片内，实例字段由 createHarness 注入。
    Scroller: class {
      scrollTo() {}
    },
    applyRemoteAuth: () => {},
    VaultRegistry: { get: () => registry },
    GitCredentialStore: { getToken: () => storedToken },
    GitNativeService: {
      action: async (options) => {
        calls.push(options.operation);
        actionOptions.push(options);
        return action(options);
      },
      cancelPull: async () => {
        cancelCalls.push('cancelPull');
        return cancelPull();
      }
    }
  });
  const dialog = new module.exports();
  Object.assign(dialog, {
    vaultId: 'repo',
    statusReady: true,
    statusEntryCount: 0,
    trackingKnown: false,
    aheadCount: 0,
    remoteBranchMissing: false,
    localCommitPending: false,
    syncIncludesCommit: false,
    pushBranch: 'phone/notes',
    trackingBranch: '',
    remoteLabel: '',
    authUsername: '',
    authorName: '',
    authorEmail: '',
    result: 'none',
    pullCancelling: false,
    // 字段声明不在 harness 方法切片内，显式补初值（与组件 @State 默认一致）。
    statusMessage: '',
    onBusyChange: () => {},
    onPulled: () => {},
    findVaultEntry: () => ({ id: 'repo', type: 'git' }),
    effectiveToken: () => '',
    isGitHubRemote: () => true,
    makeActionOptions: (operation) => ({ operation }),
    defaultCommitMessage: () => '更新 1 个文件（曜石笔记）',
    saveCredentialsAfterRemoteSuccess: () => {},
    refreshLocalStatus: () => {},
    showOperationFailure: () => {},
    dismiss: () => {},
    // v2.60：contentScroller 字段声明不在 harness 方法切片内，这里补等价实例并记录滚动。
    contentScroller: { scrollTargets: [], scrollTo(target) { this.scrollTargets.push(target); } },
    ...state
  });
  return { dialog, calls, actionOptions, cancelCalls };
}

test('first push is available only after the remote branch is confirmed missing', () => {
  assert.equal(createHarness().dialog.canPush(), false);
  assert.equal(createHarness({ remoteBranchMissing: true }).dialog.canPush(), true);
  assert.equal(createHarness({
    trackingKnown: true,
    aheadCount: 2
  }).dialog.canPush(), true);
  assert.equal(createHarness({
    trackingKnown: true,
    aheadCount: 0
  }).dialog.canPush(), false);
});

test('local changes remain pushable before remote status is known', () => {
  assert.equal(createHarness({ statusEntryCount: 1 }).dialog.canPush(), true);
  assert.equal(createHarness({ statusReady: false, statusEntryCount: 1 }).dialog.canPush(), false);
  assert.equal(createHarness({ localCommitPending: true }).dialog.canPush(), true);
});

test('progress steps match whether the sync needs a local commit', () => {
  const clean = createHarness();
  assert.equal(clean.dialog.remoteStepIndex(), 0);
  assert.deepEqual(Array.from(clean.dialog.progressStepLabels()), [
    '检查远端 phone/notes',
    '推送 phone/notes'
  ]);

  const changed = createHarness({ statusEntryCount: 2 });
  changed.dialog.syncIncludesCommit = true;
  assert.equal(changed.dialog.remoteStepIndex(), 2);
  assert.deepEqual(Array.from(changed.dialog.progressStepLabels()), [
    '暂存改动',
    '创建提交',
    '检查远端 phone/notes',
    '推送 phone/notes'
  ]);
});

test('missing clone metadata is shown as unknown instead of assuming main', () => {
  assert.equal(createHarness().dialog.trackingTargetLabel(), '跟踪分支未知');
  assert.equal(createHarness({ trackingBranch: 'master' }).dialog.trackingTargetLabel(), 'master');
});

test('retry after fetch succeeds and push fails stays push-only with newer worktree changes', async () => {
  const phases = [];
  let pushCount = 0;
  const { dialog, calls } = createHarness({
    statusEntryCount: 1,
    localCommitPending: true,
    commitMessage: '',
    authorName: '',
    authorEmail: '',
    showOperationFailure: () => { dialog.result = 'network'; }
  }, async (options) => {
    assert.equal(options.operation, 'push');
    pushCount++;
    if (pushCount === 1) {
      phases.push('fetch succeeded', 'push rejected');
      throw new Error('remote rejected update');
    }
    return 'pushed';
  });

  await dialog.runPrimaryAction();
  assert.deepEqual(calls, ['push']);
  assert.equal(dialog.localCommitPending, true);
  assert.equal(dialog.statusEntryCount, 1);
  assert.deepEqual(phases, ['fetch succeeded', 'push rejected']);
  assert.equal(dialog.syncIncludesCommit, false);
  assert.deepEqual(Array.from(dialog.progressStepLabels()), [
    '检查远端 phone/notes',
    '推送 phone/notes'
  ]);
  assert.equal(dialog.primaryActionLabel(), '推送');
  assert.equal(dialog.primaryActionEnabled(), true);

  dialog.dismissResult();
  await dialog.runPrimaryAction();
  assert.deepEqual(calls, ['push', 'push']);
  assert.equal(dialog.localCommitPending, false);
  assert.equal(dialog.statusEntryCount, 1);
});

test('blank commit messages use the generated default', async () => {
  const { dialog, calls, actionOptions } = createHarness({
    statusEntryCount: 1,
    commitMessage: '   ',
    authorName: 'Device',
    authorEmail: 'device@example.invalid'
  });

  assert.equal(dialog.primaryActionEnabled(), true);
  await dialog.runPrimaryAction();

  assert.deepEqual(calls, ['stage', 'commit', 'push']);
  const commit = actionOptions.find((options) => options.operation === 'commit');
  assert.equal(commit.message, '更新 1 个文件（曜石笔记）');
});

test('pull requires a tracking branch and ready status, but not a clean worktree (v2.58)', () => {
  assert.equal(createHarness().dialog.canPull(), false);
  assert.equal(createHarness({ trackingBranch: 'main' }).dialog.canPull(), true);
  // v2.58：脏工作区也允许拉取，逐文件冲突交给 native SAFE 判断。
  assert.equal(createHarness({
    trackingBranch: 'main',
    statusEntryCount: 1
  }).dialog.canPull(), true);
  assert.equal(createHarness({
    trackingBranch: 'main',
    statusReady: false
  }).dialog.canPull(), false);
  assert.equal(createHarness({
    trackingBranch: '',
    statusEntryCount: 1
  }).dialog.canPull(), false);
});

test('fast-forward pull fetches the tracking branch and refreshes the workspace', async () => {
  const pulledEvents = [];
  const { dialog, calls, actionOptions } = createHarness({
    trackingBranch: 'main',
    onPulled: () => { pulledEvents.push('pulled'); }
  }, async (options) => {
    assert.equal(options.operation, 'pull');
    return 'fast-forwarded';
  });

  await dialog.runPullAction();
  assert.deepEqual(calls, ['pull']);
  assert.deepEqual(pulledEvents, ['pulled']);
  const pullOptions = actionOptions.find((options) => options.operation === 'pull');
  assert.equal(pullOptions.targetBranch, 'main');
  assert.equal(dialog.result, 'success');
  assert.equal(dialog.resultTitle, '已拉取远端更新');
  assert.equal(dialog.pulling, false);
  assert.equal(dialog.busy, false);
});

test('v2.60: up-to-date pull shows a formal success card instead of the ephemeral status line', async () => {
  const pulledEvents = [];
  const { dialog, calls } = createHarness({
    trackingBranch: 'main',
    onPulled: () => { pulledEvents.push('pulled'); }
  }, async () => 'up-to-date');

  await dialog.runPullAction();
  assert.deepEqual(calls, ['pull']);
  // 无文件变化：不触发工作区刷新。
  assert.deepEqual(pulledEvents, []);
  // v2.60：up-to-date 与快进/合并同规格的成功结果卡（旧实现 result='none' + 会被立刻清空的 statusMessage）。
  assert.equal(dialog.result, 'success');
  assert.equal(dialog.resultTitle, '已是最新');
  assert.match(dialog.resultBody, /没有新提交，本地内容已是最新/);
  // 旧弱提示路径已移除：pull 不再写 statusMessage（其生命周期交还 refreshLocalStatus，桩下保持空串）。
  assert.equal(dialog.statusMessage, '');
  // 成功后操作选择复位推送，与另外两个成功分支同口径。
  assert.equal(dialog.selectedOp, 'push');
  assert.equal(dialog.pulling, false);
  assert.equal(dialog.busy, false);
});

test('v2.60: result card scrolling is wired to a shared Scroller and the busy teardown', async () => {
  // 源级结构契约：防止 Scroller 接线回退（VM harness 无 ArkUI Scroller 类型，走源码断言）。
  assert.match(source, /private contentScroller: Scroller = new Scroller\(\);/);
  const scrollBindings = source.match(/Scroll\(this\.contentScroller\)/g) ?? [];
  assert.equal(scrollBindings.length, 2, '单屏 Scroll 与宽屏左栏 Scroll 都必须绑定 contentScroller');
  assert.match(source, /private scrollResultIntoView\(\): void \{[\s\S]*?contentScroller\.scrollTo/);
  const finishBusy = method('  private finishBusy(): void {', '\n  private setStep(');
  assert.match(finishBusy, /this\.scrollResultIntoView\(\);/);
  // 无结果卡时不滚动。
  const scrollMethod = method('  private scrollResultIntoView(): void {', '\n  private setStep(');
  assert.match(scrollMethod, /if \(this\.result === 'none'\)/);

  // 行为契约：up-to-date 终态（success 卡）经 finishBusy 驱动一次滚到底；none 态不滚动。
  const pulled = [];
  const scrolled = createHarness({
    trackingBranch: 'main',
    onPulled: () => pulled.push('pulled')
  }, async () => 'up-to-date');
  await scrolled.dialog.runPullAction();
  assert.equal(scrolled.dialog.contentScroller.scrollTargets.length, 1);
  assert.equal(scrolled.dialog.contentScroller.scrollTargets[0].xOffset, 0);

  const idle = createHarness({ trackingBranch: 'main' });
  idle.dialog.finishBusy();
  assert.equal(idle.dialog.contentScroller.scrollTargets.length, 0);
});

test('v2.58: pull with local changes still starts the native operation (gating moved to SAFE checkout)', async () => {
  const { dialog, calls } = createHarness({
    trackingBranch: 'main',
    statusEntryCount: 2
  }, async () => 'fast-forwarded');

  await dialog.runPullAction();
  assert.deepEqual(calls, ['pull']);
});

test('pull failures are classified by the native error keywords', () => {
  const local = createHarness({ trackingBranch: 'main' }).dialog;
  local.showPullFailure(new Error('libgit2 pull failed (code -1): 工作区还有未提交更改，请先暂存并提交'));
  assert.equal(local.result, 'local');
  assert.equal(local.retryAction, 'pull');
  assert.equal(local.resultTitle, '本地有未提交更改');

  const stale = createHarness({ trackingBranch: 'main' }).dialog;
  stale.showPullFailure(new Error('libgit2 pull failed (code -1): 本地有未推送提交，拒绝合并；请先推送到远端或交由 PC 处理'));
  assert.equal(stale.result, 'stale');
  assert.equal(stale.retryAction, 'pull');
  assert.equal(stale.resultTitle, '本地有未推送提交');

  const auth = createHarness({ trackingBranch: 'main' }).dialog;
  auth.showPullFailure(new Error('libgit2 pull failed (code -1): request failed with status code: 401'));
  assert.equal(auth.result, 'auth');
  assert.equal(auth.requiresNewToken, true);
  assert.equal(auth.credentialEditorOpen, true);
  assert.equal(auth.retryActionLabel(), '验证并重试拉取');

  const network = createHarness({ trackingBranch: 'main' }).dialog;
  network.showPullFailure(new Error('libgit2 pull failed (code -1): failed to connect to host'));
  assert.equal(network.result, 'network');
  assert.equal(network.retryActionLabel(), '重试拉取');
});

test('retrying a failed pull goes back to the pull flow', async () => {
  const { dialog, calls } = createHarness({
    trackingBranch: 'main',
    result: 'network',
    retryAction: 'pull'
  }, async () => 'fast-forwarded');

  dialog.retryFailedOperation();
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.deepEqual(calls, ['pull']);
  assert.equal(dialog.result, 'success');
});

test('v2.56 pull is an operation row and the footer primary action follows the selected op', () => {
  // v2.56：拉取不再是正文链接，而是「选择操作」卡的常驻操作行；页脚主按钮随选中 op 分流。
  const oldBodyLinkGate = "if (!this.busy && this.result === 'none' && this.canPull()) {";
  assert.ok(!source.includes(oldBodyLinkGate), 'v2.56 移除正文 canPull 拉取链接门控');
  const selector = source.slice(source.indexOf('private OperationSelector()'),
    source.indexOf('private PullDetailCard()'));
  assert.ok(selector.includes("this.OperationRow('pull', 'restore', '拉取远端更新'"),
    '选择器内必须有常驻 pull 操作行');

  const footer = method('private DialogFooter() {', '\n  build()');
  assert.equal(footer.split('UtilityDialogAction(').length - 1, 4,
    '页脚保持 4 个调用点：取消/关闭 + 完成/重试/主按钮三选一');
  // 主按钮文案 / 颜色 / 启用 / 点击全部走 op 跟随方法，不再直接绑 runPrimaryAction。
  assert.ok(footer.includes('this.primaryActionLabel()'), '主按钮文案跟随 op');
  assert.ok(footer.includes('this.primaryActionTone()'), '主按钮 tone 跟随 op（discard 时 danger）');
  assert.ok(footer.includes('this.primaryActionEnabledForOp()'), '主按钮启用态跟随 op');
  assert.ok(footer.includes('this.runPrimaryActionForOp()'), '主按钮点击按 op 分流');
  // 分流方法：pull→runPullAction、discard→runDiscardLocal、其余→runPrimaryAction。
  const router = source.slice(source.indexOf('private runPrimaryActionForOp()'),
    source.indexOf('private saveBranch()'));
  assert.match(router, /op === 'pull'[\s\S]*?this\.runPullAction\(\)/);
  assert.match(router, /op === 'discard'[\s\S]*?this\.runDiscardLocal\(\)/);
  assert.match(router, /this\.runPrimaryAction\(\)/);
  // 缺提交者原因文案只在 push 选中态出现（pull/discard 不误显）。
  assert.match(footer, /this\.effectiveOp\(\) === 'push' && this\.shouldCommitChanges\(\)/);
});

test('v2.56 primary action label/enabled/tone branch by effective op', () => {
  // 就绪态三 op 文案；busy 态补全 discard 的「正在对齐远端…」。
  const label = method('private primaryActionLabel()', '\n  private primaryActionEnabledForOp()');
  assert.match(label, /this\.effectiveOp\(\) === 'pull'[\s\S]*?'拉取'/);
  assert.match(label, /this\.effectiveOp\(\) === 'discard'[\s\S]*?'丢弃并对齐'/);
  assert.match(label, /this\.effectiveOp\(\) === 'discard'[\s\S]*?'正在对齐远端…'/);
  const enabled = method('private primaryActionEnabledForOp()', '\n  private primaryActionTone()');
  assert.match(enabled, /op === 'pull'[\s\S]*?this\.canPull\(\)/);
  assert.match(enabled, /op === 'discard'[\s\S]*?this\.discardable\(\)/);
  const tone = method('private primaryActionTone()', '\n  private runPrimaryActionForOp()');
  assert.match(tone, /this\.effectiveOp\(\) === 'discard'[\s\S]*?'danger' : 'primary'/);
});

test('v2.56 VM harness stays push-default when selectedOp is undefined', () => {
  // 需求 56.5：esbuild 切片出的 harness 不声明 selectedOp（undefined），
  // effectiveOp 只做等值判断，push 链路行为与 v2.55 一致（见上方 runPrimaryAction 行为用例）。
  const { dialog } = createHarness({ statusEntryCount: 1 });
  assert.equal(dialog.primaryActionLabel(), '提交并推送', 'undefined selectedOp 必须按 push 默认态工作');
});

test('changes list forwards scroll gestures to the dialog body (keyboard avoidance)', () => {
  // 2026-11-16 键盘避让配套：内层改动清单默认 SELF_ONLY，滑到头不传外层；
  // 键盘弹出后外层正文可滚（壳限高扣 keyboardInsetPx），手势必须能链出去。
  assert.ok(source.includes('scrollForward: NestedScrollMode.SELF_FIRST'),
    '内层清单 scrollForward 必须 SELF_FIRST 链到外层');
  assert.ok(source.includes('scrollBackward: NestedScrollMode.SELF_FIRST'),
    '内层清单 scrollBackward 必须 SELF_FIRST 链到外层');
});

test('revealing the token backfills the locally stored token when the field is empty', () => {
  // 用户报告「访问令牌展示不了」：已存令牌从不回填输入框，点「显示」看到的是空字段。
  const { dialog } = createHarness({}, async () => 'pushed', 'gph_stored_token');
  dialog.tokenInput = '';
  dialog.tokenVisible = false;
  dialog.requiresNewToken = false;
  dialog.toggleTokenVisible();
  assert.equal(dialog.tokenVisible, true);
  assert.equal(dialog.tokenInput, 'gph_stored_token', '空字段点「显示」应回填本机已存令牌');
  // 再点「隐藏」只翻可见位，不清空内容。
  dialog.toggleTokenVisible();
  assert.equal(dialog.tokenVisible, false);
  assert.equal(dialog.tokenInput, 'gph_stored_token');
});

test('token reveal does not backfill the stored token when a new token is required', () => {
  // requiresNewToken（远端拒绝认证、必须换新令牌）时回填旧令牌会让重试带旧值空转。
  const { dialog } = createHarness({}, async () => 'pushed', 'gph_rejected');
  dialog.tokenInput = '';
  dialog.tokenVisible = false;
  dialog.requiresNewToken = true;
  dialog.toggleTokenVisible();
  assert.equal(dialog.tokenVisible, true);
  assert.equal(dialog.tokenInput, '', '换新令牌态不得回填被拒的旧令牌');
});

test('v2.70: only an active pull exposes an enabled cancel action', () => {
  const idle = createHarness({ trackingBranch: 'main' }).dialog;
  assert.equal(idle.footerSecondaryLabel(), '关闭');
  assert.equal(idle.footerSecondaryEnabled(), true);

  const pushing = createHarness({ busy: true, pulling: false, pullCancelling: false }).dialog;
  assert.equal(pushing.footerSecondaryLabel(), '取消');
  assert.equal(pushing.footerSecondaryEnabled(), false);

  const pulling = createHarness({
    busy: true, pulling: true, pullCancelling: false
  }).dialog;
  assert.equal(pulling.footerSecondaryLabel(), '取消');
  assert.equal(pulling.footerSecondaryEnabled(), true);

  const requested = createHarness({
    busy: true, pulling: true, pullCancelling: true
  }).dialog;
  assert.equal(requested.footerSecondaryLabel(), '正在取消…');
  assert.equal(requested.footerSecondaryEnabled(), false);
});

test('v2.70: active pull cancels native once, locks the button and shows a neutral retryable result', async () => {
  let rejectPull;
  let started;
  const pullStarted = new Promise((resolve) => { started = resolve; });
  const pulledEvents = [];
  const refreshes = [];
  const { dialog, actionOptions, cancelCalls } = createHarness({
    trackingBranch: 'main',
    onPulled: () => { pulledEvents.push('pulled'); },
    refreshLocalStatus: () => { refreshes.push('refresh'); }
  }, () => {
    started();
    return new Promise((_resolve, reject) => { rejectPull = reject; });
  });

  const running = dialog.runPullAction();
  await pullStarted;
  assert.equal(dialog.busy, true);
  assert.equal(dialog.pulling, true);
  assert.equal(dialog.footerSecondaryLabel(), '取消');
  assert.equal(dialog.footerSecondaryEnabled(), true);

  const first = dialog.cancelPull();
  const second = dialog.cancelPull();
  await Promise.all([first, second]);
  assert.equal(cancelCalls.length, 1, '重复点击只能调用一次 native cancelPull');
  assert.equal(dialog.pullCancelling, true);
  assert.equal(dialog.footerSecondaryLabel(), '正在取消…');
  assert.equal(dialog.footerSecondaryEnabled(), false);
  assert.equal(dialog.progressText, '正在取消拉取…');

  actionOptions[0].onProgress({ totalObjects: 5, receivedObjects: 1 });
  assert.equal(dialog.progressText, '正在取消拉取…', '进度回调不能覆盖正在取消文案');

  rejectPull(new Error('libgit2 pull failed (code -7): pull cancelled by user'));
  await running;
  assert.equal(dialog.result, 'cancelled');
  assert.equal(dialog.resultTitle, '已取消拉取');
  assert.match(dialog.resultBody, /本地分支与工作区未被改动/);
  assert.equal(dialog.progressText, '已取消');
  assert.equal(dialog.retryAction, 'pull');
  assert.equal(dialog.requiresNewToken, false);
  assert.equal(dialog.retryActionLabel(), '重试拉取');
  assert.deepEqual(pulledEvents, [], '取消不是成功，不触发 onPulled');
  assert.deepEqual(refreshes, ['refresh']);
  assert.equal(dialog.pulling, false);
  assert.equal(dialog.pullCancelling, false);
  assert.equal(dialog.busy, false);
});

test('v2.70: a failed native cancel request unlocks retry and leaves the pull running', async () => {
  const { dialog, cancelCalls } = createHarness({
    busy: true,
    pulling: true,
    pullCancelling: false
  }, async () => 'fast-forwarded', null, async () => {
    throw new Error('native module unavailable');
  });

  await dialog.cancelPull();
  assert.equal(cancelCalls.length, 1);
  assert.equal(dialog.pullCancelling, false);
  assert.equal(dialog.footerSecondaryEnabled(), true);
  assert.match(dialog.progressText, /取消失败，拉取仍在继续/);
  await dialog.cancelPull();
  assert.equal(cancelCalls.length, 2, '取消失败后应允许用户再次请求取消');
});

test('v2.70: a completed pull is not relabelled cancelled when cancel arrived too late', async () => {
  let resolvePull;
  let started;
  const pullStarted = new Promise((resolve) => { started = resolve; });
  const pulledEvents = [];
  const { dialog, actionOptions, cancelCalls } = createHarness({
    trackingBranch: 'main',
    onPulled: () => { pulledEvents.push('pulled'); }
  }, () => {
    started();
    return new Promise((resolve) => { resolvePull = resolve; });
  });

  const running = dialog.runPullAction();
  await pullStarted;
  await dialog.cancelPull();
  assert.equal(cancelCalls.length, 1);
  // 模拟 native 开始写本地后取消才到：按成功返回，不能被 UI 改写成取消。
  resolvePull('fast-forwarded');
  await running;
  assert.equal(dialog.result, 'success');
  assert.equal(dialog.resultTitle, '已拉取远端更新');
  assert.deepEqual(pulledEvents, ['pulled']);
  assert.equal(dialog.pullCancelling, false);
  assert.equal(actionOptions[0].operation, 'pull');
});

test('v2.70: non-pull busy work cannot call cancelPull', async () => {
  const { dialog, cancelCalls } = createHarness({
    busy: true,
    pulling: false,
    pullCancelling: false
  });
  await dialog.cancelPull();
  dialog.onFooterSecondaryAction();
  assert.deepEqual(cancelCalls, []);
  assert.equal(dialog.pullCancelling, false);
});

test('v2.70: cancelled result is classified before network/auth failures and stays retryable', () => {
  const dialog = createHarness({ trackingBranch: 'main' }).dialog;
  dialog.showPullFailure(new Error('libgit2 pull failed (code -7): pull cancelled by user'));
  assert.equal(dialog.result, 'cancelled');
  assert.equal(dialog.resultTitle, '已取消拉取');
  assert.equal(dialog.retryAction, 'pull');
  assert.equal(dialog.retryActionLabel(), '重试拉取');
  assert.equal(dialog.discardEntryVisible, false);
  assert.equal(dialog.requiresNewToken, false);
});

test('v2.72: network timeouts get a dedicated retryable pull card without auth or discard', () => {
  const timeout = createHarness({ trackingBranch: 'main' }).dialog;
  timeout.showPullFailure(new Error(
    'libgit2 pull failed (code -1): failed to connect to host: Operation timed out'));
  assert.equal(timeout.result, 'timeout');
  assert.equal(timeout.resultTitle, '拉取超时');
  assert.match(timeout.resultBody, /本地分支与工作区未被改动/);
  assert.equal(timeout.progressText, '超时');
  assert.equal(timeout.retryAction, 'pull');
  assert.equal(timeout.retryActionLabel(), '重试拉取');
  assert.equal(timeout.requiresNewToken, false);
  assert.equal(timeout.discardEntryVisible, false);
  assert.notEqual(timeout.credentialEditorOpen, true);

  const uppercase = createHarness({ trackingBranch: 'main' }).dialog;
  uppercase.showPullFailure(new Error('libgit2 pull failed: socket READ TIMEOUT'));
  assert.equal(uppercase.result, 'timeout');

  const cancelledDuringTimeout = createHarness({ trackingBranch: 'main' }).dialog;
  cancelledDuringTimeout.showPullFailure(new Error(
    'libgit2 pull failed: pull cancelled by user; read timed out'));
  assert.equal(cancelledDuringTimeout.result, 'cancelled');
});
