import { promptAction, UIUtils } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { GitCredentialStore } from '../git/GitCredentialStore';
import { GitBranchNameValidation, validateGitBranchName } from '../git/GitBranchName';
import { GitNativeService } from '../git/GitNativeService';
import { applyRemoteAuth, isGitHubRemote } from '../git/GitRemoteAuth';
import { Git2ActionOptions, Git2DiffLine, Git2FileChange, Git2FileDiff, Git2FileDiffs, Git2Progress, Git2RepositoryState } from 'libgit2_napi.so';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { VaultEntry } from '../model/Vault';
import { VaultRegistry } from '../model/VaultRegistry';
import { FontSize, Radius, Size, Space, Weight } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { FocusRequest } from '../common/FocusRequest';
import { UtilityDialogAction } from './UtilityDialogShell';

type GitSyncResult = 'none' | 'success' | 'cancelled' | 'timeout' | 'stale' | 'auth' | 'network' | 'local' | 'conflict';
type GitSyncRetryAction = 'sync' | 'remoteStatus' | 'pull';

/**
 * git pathspec 是通配符语法：把文件路径按字面匹配使用时，
 * 需转义 `\` `*` `?` `[`，否则文件名里带这些字符会匹配错文件。
 */
function escapeDiffPathspec(path: string): string {
  let escaped: string = '';
  for (let i = 0; i < path.length; i++) {
    const ch: string = path.charAt(i);
    if (ch === '\\' || ch === '*' || ch === '?' || ch === '[') {
      escaped += '\\';
    }
    escaped += ch;
  }
  if (escaped.startsWith(':')) {
    escaped = '\\:' + escaped.substring(1);
  }
  return escaped;
}

/** v1.76：同步从 CustomDialog 浮窗改为占满内容区的全屏页（与设置页同范式）。 */
@Component
export struct GitSyncDialog {
  @Prop vaultId: string = '';
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  @State pushBranch: string = 'xt2';
  @State branchDraft: string = 'xt2';
  @State branchEditing: boolean = false;
  @State branchError: string = '';
  @State remoteLabel: string = '';
  @State transportLabel: string = 'HTTPS';
  @State trackingBranch: string = '';
  @State authUsername: string = '';
  @State tokenInput: string = '';
  @State tokenVisible: boolean = false;
  @State credentialEditorOpen: boolean = false;
  @State retryAction: GitSyncRetryAction = 'sync';
  // v2.57：拉取失败卡是否露出「丢弃本地改动，对齐远端」入口；身份缺失类 local 卡不露出。
  @State discardEntryVisible: boolean = false;
  @State requiresNewToken: boolean = false;
  @State hasStoredToken: boolean = false;
  @State statusReady: boolean = false;
  @State trackingKnown: boolean = false;
  @State remoteBranchMissing: boolean = false;
  @State localCommitPending: boolean = false;
  @State syncIncludesCommit: boolean = false;
  @State aheadCount: number = 0;
  @State behindCount: number = 0;
  @State statusEntryCount: number = 0;
  // v2.47：未跟踪文件数（native untrackedCount），丢弃对齐二次确认展示「保留 K 个」。
  @State untrackedCount: number = 0;
  @State changes: Git2FileChange[] = [];
  // v1.75 逐行差异：手风琴单开路径 + 当前展示数据 + 展开中状态。
  // diffCache 是普通字段（Map 变化不触发 V1 @State 刷新），用 diffVersion 递增驱动 UI 更新。
  @State expandedDiffPath: string = '';
  @State activeFileDiff: Git2FileDiff | null = null;
  @State diffLoading: boolean = false;
  @State diffVersion: number = 0;
  private diffCache: Map<string, Git2FileDiff | null> = new Map<string, Git2FileDiff | null>();
  // 点选请求序号：异步取数回来时只 applied 到仍在选中的那个请求，防止过期结果覆盖当前右栏。
  private diffRequestId: number = 0;
  @State lastPushAt: number = 0;
  @State commitMessage: string = '';
  @State authorName: string = '';
  @State authorEmail: string = '';
  @State busy: boolean = false;
  @State checkingRemoteOnly: boolean = false;
  @State progressText: string = '';
  @State currentStep: number = -1;
  @State completedStep: number = -1;
  @State statusMessage: string = '';
  @State result: GitSyncResult = 'none';
  @State resultTitle: string = '';
  @State resultBody: string = '';
  @State pulling: boolean = false;
  // v2.70：已请求取消拉取，native 返回前锁住取消按钮并压住进度更新。
  @State pullCancelling: boolean = false;
  // v2.56：操作优先——就绪态选中的操作（push / pull / discard），详情区与页脚主按钮跟随它切换。
  @State selectedOp: string = 'push';
  // v2.10：恢复后缺 .git 的库进入「重新关联远端」卡片态（应用备份不含 Git 历史）。
  @State missingGit: boolean = false;
  @State reattachUrl: string = '';
  @State reattachError: string = '';
  onBusyChange: (busy: boolean) => void = (_busy: boolean) => {};
  /** v1.76：请求退出全屏页（Index 收到后把 topView 切回 note 并还原焦点）。 */
  onDismiss: () => void = () => {};
  onPulled: () => void = () => {};
  /** v2.47：discardLocal 成功回调（Index 侧清守卫/草稿并强制重读，区别于 pull 的保守刷新）。 */
  onDiscarded: () => void = () => {};

  private hasDismissed: boolean = false;
  // v2.60：内容区滚动控制器，单屏 Scroll 与宽屏左栏 Scroll 互斥挂载共用一个实例。
  private contentScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.expandedDiffPath = '';
    this.activeFileDiff = null;
    this.diffCache.clear();
    // v2.56：每次打开默认选中推送操作（对齐原型 openGitSync 的 op='push' 复位）。
    this.selectedOp = 'push';
    const entry: VaultEntry | null = this.findVaultEntry();
    if (entry === null) {
      this.showLocalFailure('当前 Git 库不可用，请返回主页重新打开同步页。');
      return;
    }
    this.pushBranch = entry.pushBranch ?? 'xt2';
    this.branchDraft = this.pushBranch;
    this.trackingBranch = entry.branch ?? '';
    this.authUsername = entry.authUsername ?? '';
    this.lastPushAt = entry.lastSyncAt ?? 0;
    this.remoteLabel = this.remoteHostPath(entry.remote ?? '');
    this.transportLabel = (entry.remote ?? '').toLowerCase().startsWith('https://') ? 'HTTPS' : 'Git';
    this.reattachUrl = entry.remote ?? '';
    this.commitMessage = '更新 0 个文件（曜石笔记）';
    try {
      const storedToken: string | null = GitCredentialStore.getToken(this.vaultId);
      this.hasStoredToken = storedToken !== null && storedToken.length > 0;
      if (!this.hasStoredToken) {
        this.credentialEditorOpen = true;
      }
    } catch (_error) {
      this.hasStoredToken = false;
      this.credentialEditorOpen = true;
    }
    void this.refreshLocalStatus();
  }

  private findVaultEntry(): VaultEntry | null {
    const entries: VaultEntry[] = VaultRegistry.get().list();
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].id === this.vaultId && entries[i].type === 'git') {
        return entries[i];
      }
    }
    return null;
  }

  private remoteHostPath(url: string): string {
    const scheme: number = url.indexOf('://');
    const authorityStart: number = scheme >= 0 ? scheme + 3 : 0;
    const authorityEnd: number = url.indexOf('/', authorityStart);
    const authority: string = url.substring(authorityStart,
      authorityEnd >= 0 ? authorityEnd : url.length);
    const host: string = authority.substring(authority.lastIndexOf('@') + 1).split(':')[0];
    if (authorityEnd < 0) {
      return host;
    }
    let pathEnd: number = url.length;
    const query: number = url.indexOf('?', authorityEnd);
    const fragment: number = url.indexOf('#', authorityEnd);
    if (query >= 0 && query < pathEnd) {
      pathEnd = query;
    }
    if (fragment >= 0 && fragment < pathEnd) {
      pathEnd = fragment;
    }
    return host + url.substring(authorityEnd, pathEnd);
  }

  private async refreshLocalStatus(): Promise<void> {
    if (VaultRegistry.get().currentId() !== this.vaultId) {
      this.statusReady = false;
      this.statusMessage = '当前库已切换，请返回主页重新打开同步页。';
      return;
    }
    try {
      const registry: VaultRegistry = VaultRegistry.get();
      const state: Git2RepositoryState =
        await GitNativeService.repositoryState(registry.vaultDirOf(this.vaultId), this.pushBranch);
      this.statusReady = true;
      this.missingGit = false;
      this.trackingKnown = state.trackingKnown;
      this.aheadCount = state.aheadCount;
      this.behindCount = state.behindCount;
      this.statusEntryCount = state.statusEntryCount;
      this.untrackedCount = state.untrackedCount;
      this.changes = state.changes;
      if (this.trackingKnown && this.aheadCount === 0) {
        this.localCommitPending = false;
      }
      this.commitMessage = this.defaultCommitMessage();
      this.statusMessage = '';
      void this.loadFileDiffs();
    } catch (_error) {
      // v2.10：仓库打不开且 .git 缺失（典型：应用备份恢复后）→ 进「重新关联远端」卡片态。
      if (this.probeMissingGit()) {
        this.missingGit = true;
        this.statusReady = false;
        this.statusMessage = '';
        return;
      }
      this.statusReady = false;
      this.statusMessage = '无法读取本地 Git 状态；请刷新后再决定是否推送。';
    }
  }

  /** v2.10：复核 vaultDir 下是否真的没有 .git（fileIo 不可用时维持原报错路径）。 */
  private probeMissingGit(): boolean {
    try {
      return !fileIo.accessSync(VaultRegistry.get().vaultDirOf(this.vaultId) + '/.git');
    } catch (_error) {
      return false;
    }
  }

  // v1.75：一次 native 调用取回全部未提交文件的逐行差异，缓存在 diffCache。
  // 失败只影响行尾统计 / 展开视图，不阻断提交推送主流程。
  private async loadFileDiffs(): Promise<void> {
    this.diffCache.clear();
    try {
      const result: Git2FileDiffs = await GitNativeService.fileDiffs(
        VaultRegistry.get().vaultDirOf(this.vaultId));
      for (const file of result.files) {
        this.diffCache.set(file.path, file);
      }
    } catch (_error) {
      // 逐行差异不可用时保留清单本身；展开会给出「无法读取」提示。
    }
    this.diffVersion++;
    this.autoSelectFirstDiff();
  }

  /** v1.77：进入同步页即选中首个有差异的文件，右栏不再是一大片空白占位。 */
  private autoSelectFirstDiff(): void {
    if (this.expandedDiffPath.length > 0 || this.changes.length === 0) {
      return;
    }
    let firstBinary: Git2FileDiff | null = null;
    for (const change of this.changes) {
      const cached: Git2FileDiff | null | undefined = this.diffCache.get(change.path);
      if (cached !== undefined && cached !== null) {
        if (cached.binary) {
          if (firstBinary === null) {
            firstBinary = cached;
          }
          continue;
        }
        this.expandedDiffPath = change.path;
        this.activeFileDiff = cached;
        return;
      }
    }
    // 全部改动都是二进制文件时选中首个并显示说明，避免右栏落到「无法读取逐行差异」。
    if (firstBinary !== null) {
      this.expandedDiffPath = firstBinary.path;
      this.activeFileDiff = firstBinary;
    }
  }

  // ForEach keyGenerator 是延迟闭包，内部会丢失 else 分支对 activeFileDiff 的非空窄化；
  // 用方法直读 @State 取路径（api_notes L-7 同款修法），避免非空断言。
  private activeDiffPath(): string {
    return this.activeFileDiff === null ? '' : this.activeFileDiff.path;
  }

  private diffStatOf(path: string): string {
    const file: Git2FileDiff | null | undefined = this.diffCache.get(path);
    if (file === undefined || file === null) {
      return '';
    }
    if (file.binary) {
      return '二进制';
    }
    let added: number = 0;
    let removed: number = 0;
    for (const line of file.lines) {
      if (line.origin === '+') added++;
      else if (line.origin === '-') removed++;
    }
    return '+' + added.toString() + ' −' + removed.toString();
  }

  private isBinaryDiffPath(path: string): boolean {
    const file: Git2FileDiff | null | undefined = this.diffCache.get(path);
    return file !== undefined && file !== null && file.binary;
  }

  private async toggleDiff(path: string): Promise<void> {
    if (this.expandedDiffPath === path) {
      this.expandedDiffPath = '';
      this.activeFileDiff = null;
      // 收起后丢弃仍在途的取数结果，避免迟到的响应把右栏填回来。
      this.diffRequestId++;
      return;
    }
    this.expandedDiffPath = path;
    this.diffRequestId++;
    const requestId: number = this.diffRequestId;
    const cached: Git2FileDiff | null | undefined = this.diffCache.get(path);
    if (cached !== undefined) {
      // 命中含负缓存（null）：预取上限之外 / 无行差异的文件直接落「无法读取」，不再重取。
      this.activeFileDiff = cached;
      return;
    }
    // 缓存未命中（预取未完成 / 超出预取文件数上限 / 预取失败）：
    // 只取当前这一个文件的差异，不再全仓重算（全量是同步 native 调用，会卡住 UI 线程）。
    this.diffLoading = true;
    try {
      const result: Git2FileDiffs = await GitNativeService.fileDiffs(
        VaultRegistry.get().vaultDirOf(this.vaultId), { paths: [escapeDiffPathspec(path)] });
      if (requestId !== this.diffRequestId) {
        return;
      }
      let found: Git2FileDiff | null = null;
      for (const file of result.files) {
        if (file.path === path) {
          found = file;
        }
      }
      this.diffCache.set(path, found);
      this.activeFileDiff = found;
    } catch (_error) {
      if (requestId !== this.diffRequestId) {
        return;
      }
      this.activeFileDiff = null;
    }
    this.diffLoading = false;
    this.diffVersion++;
  }

  private defaultCommitMessage(): string {
    return '更新 ' + this.changes.length.toString() + ' 个文件（曜石笔记）';
  }

  private defaultBranchMessage(): string {
    const validation: GitBranchNameValidation = validateGitBranchName(this.branchDraft);
    if (!validation.valid) {
      return validation.reason;
    }
    if (this.trackingBranch.length > 0 && this.branchDraft === this.trackingBranch) {
      return '推送会直接更新远端 ' + this.trackingBranch +
        '，仍只允许快进；建议使用单独分支，在电脑上合并。';
    }
    return '只影响当前库；在电脑上把该分支合并到 ' + this.trackingTargetLabel() + '。';
  }

  private isTrackingBranchTarget(): boolean {
    return this.trackingBranch.length > 0 && this.pushBranch === this.trackingBranch;
  }

  private trackingTargetLabel(): string {
    return this.trackingBranch.length > 0 ? this.trackingBranch : '跟踪分支未知';
  }

  private remoteStepIndex(): number {
    return this.syncIncludesCommit ? 2 : 0;
  }

  private progressStepLabels(): string[] {
    return this.syncIncludesCommit
      ? ['暂存改动', '创建提交', '检查远端 ' + this.pushBranch, '推送 ' + this.pushBranch]
      : ['检查远端 ' + this.pushBranch, '推送 ' + this.pushBranch];
  }

  private shouldCommitChanges(): boolean {
    return this.statusEntryCount > 0 && !this.localCommitPending;
  }

  private waitingStatusText(): string {
    if (this.remoteBranchMissing) {
      return '已确认远端无此分支 · ' + this.statusEntryCount.toString() + ' 个未提交改动';
    }
    if (this.trackingKnown) {
      return this.aheadCount.toString() + ' 个已提交 · ' +
        this.statusEntryCount.toString() + ' 个未提交改动';
    }
    if (this.localCommitPending) {
      return '本地提交待远端确认 · ' + this.statusEntryCount.toString() + ' 个未提交改动';
    }
    return '待推送数量未知 · ' + this.statusEntryCount.toString() + ' 个未提交改动';
  }

  private primaryActionEnabled(): boolean {
    return !this.busy && this.canPush() &&
      (!this.shouldCommitChanges() || (this.authorName.trim().length > 0 &&
        this.authorEmail.trim().length > 0));
  }

  private primaryActionLabel(): string {
    if (this.busy) {
      if (this.pulling) {
        return '正在拉取…';
      }
      if (this.effectiveOp() === 'discard') {
        return '正在对齐远端…';
      }
      return this.checkingRemoteOnly ? '正在检查远端…' : '正在推送…';
    }
    // v2.56：就绪态文案跟随选中操作；push 保持 v2.55 原口径（harness 行为测试依赖）。
    if (this.effectiveOp() === 'pull') {
      return '拉取';
    }
    if (this.effectiveOp() === 'discard') {
      return '丢弃并对齐';
    }
    return this.shouldCommitChanges() ? '提交并推送' : '推送';
  }

  /** v2.56：页脚主按钮启用态跟随选中操作（仅就绪态分流；busy/结果态由调用点统一处理）。 */
  private primaryActionEnabledForOp(): boolean {
    if (this.busy) {
      return false;
    }
    const op: string = this.effectiveOp();
    if (op === 'pull') {
      return this.canPull();
    }
    if (op === 'discard') {
      return this.discardable();
    }
    return this.primaryActionEnabled();
  }

  /** v2.56：页脚主按钮危险色仅用于就绪态选中丢弃操作。 */
  private primaryActionTone(): string {
    return !this.busy && this.result === 'none' && this.effectiveOp() === 'discard'
      ? 'danger' : 'primary';
  }

  /** v2.56：页脚主按钮点击跟随选中操作。 */
  private runPrimaryActionForOp(): void {
    const op: string = this.effectiveOp();
    if (op === 'pull') {
      void this.runPullAction();
      return;
    }
    if (op === 'discard') {
      void this.runDiscardLocal();
      return;
    }
    void this.runPrimaryAction();
  }

  private saveBranch(): void {
    const validation: GitBranchNameValidation = validateGitBranchName(this.branchDraft);
    if (!validation.valid) {
      this.branchError = validation.reason;
      return;
    }
    try {
      VaultRegistry.get().updateGitPushBranch(this.vaultId, this.branchDraft);
      this.pushBranch = this.branchDraft;
      this.remoteBranchMissing = false;
      this.branchEditing = false;
      this.branchError = '';
      this.result = 'none';
      void this.refreshLocalStatus();
      this.focusBranchChange();
      promptAction.showToast({ message: '当前库将推送到 ' + this.pushBranch });
    } catch (_error) {
      this.branchError = '分支设置未能保存，请重试。';
    }
  }

  private restoreDefaultBranch(): void {
    this.branchDraft = 'xt2';
    this.branchError = '';
  }

  private cancelBranchEdit(): void {
    this.branchDraft = this.pushBranch;
    this.branchError = '';
    this.branchEditing = false;
    this.focusBranchChange();
  }

  private focusBranchChange(): void {
    setTimeout((): void => {
      FocusRequest.safely(this.getUIContext(), 'git-sync-branch-change');
    }, 0);
  }

  private onBranchKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (event.keyCode === KeyCode.KEYCODE_ENTER) {
      this.saveBranch();
      return true;
    }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      this.cancelBranchEdit();
      return true;
    }
    return false;
  }

  private effectiveToken(): string {
    if (this.tokenInput.length > 0) {
      return this.tokenInput;
    }
    try {
      return GitCredentialStore.getToken(this.vaultId) ?? '';
    } catch (_error) {
      return '';
    }
  }

  private isGitHubRemote(): boolean {
    // remoteLabel 是 host/path 形式；git/GitRemoteAuth 的 host 解析兼容该形态。
    return isGitHubRemote(this.remoteLabel);
  }

  private makeActionOptions(operation: 'stage' | 'commit' | 'fetch' | 'push',
    token: string, trackSyncProgress: boolean = false): Git2ActionOptions {
    const options: Git2ActionOptions = {
      operation: operation,
      repositoryPath: VaultRegistry.get().vaultDirOf(this.vaultId),
      targetBranch: this.pushBranch,
      onProgress: (progress: Git2Progress): void => {
        this.progressText = GitNativeService.progressLabel(progress);
        if (!trackSyncProgress || !this.busy || progress.operation === undefined) {
          return;
        }
        const step: number = this.remoteStepIndex() + (progress.operation === 'push' ? 1 : 0);
        const label: string = progress.operation === 'push'
          ? '推送到 ' + this.pushBranch + '…'
          : '检查远端 ' + this.pushBranch + '…';
        if (this.currentStep !== step) {
          this.setStep(step, label);
        } else {
          this.progressText = GitNativeService.progressLabel(progress);
        }
      }
    };
    applyRemoteAuth(options, this.remoteLabel, this.authUsername.trim(), token);
    return options;
  }

  private saveCredentialsAfterRemoteSuccess(token: string): void {
    try {
      VaultRegistry.get().updateGitAuthUsername(this.vaultId,
        this.isGitHubRemote() ? '' : this.authUsername.trim());
    } catch (_error) {
      this.statusMessage = '远端操作已完成，但用户名设置未能保存。';
    }
    if (token.length > 0) {
      try {
        GitCredentialStore.saveToken(this.vaultId, token);
        this.hasStoredToken = true;
        this.credentialEditorOpen = false;
        this.tokenInput = '';
        this.tokenVisible = false;
        this.requiresNewToken = false;
      } catch (_error) {
        this.statusMessage = '令牌未能安全保存；下次同步时需要重新填写。';
      }
    }
  }

  private async refreshRemoteStatus(): Promise<void> {
    if (this.busy || !this.statusReady || VaultRegistry.get().currentId() !== this.vaultId) {
      return;
    }
    const token: string = this.effectiveToken();
    if (token.length > 0 && !this.isGitHubRemote() && this.authUsername.trim().length === 0) {
      this.result = 'auth';
      this.resultTitle = '需要用户名';
      this.resultBody = '请填写此 Git 服务对应的用户名后重试。';
      this.retryAction = 'remoteStatus';
      this.requiresNewToken = false;
      this.credentialEditorOpen = true;
      return;
    }
    this.remoteBranchMissing = false;
    this.startBusy(true);
    this.progressText = '正在检查远端 ' + this.pushBranch + '…';
    try {
      const result: string = await GitNativeService.action(this.makeActionOptions('fetch', token));
      this.saveCredentialsAfterRemoteSuccess(token);
      await this.refreshLocalStatus();
      this.remoteBranchMissing = result === 'missing';
      this.result = 'none';
      this.statusMessage = result === 'missing'
        ? '远端尚无 ' + this.pushBranch + ' 分支；本地跟踪状态仍未知。'
        : '已更新 ' + this.pushBranch + ' 的本地跟踪状态。';
    } catch (error) {
      this.showOperationFailure(error, '远端状态检查');
    } finally {
      this.finishBusy();
    }
  }

  private makePullOptions(token: string): Git2ActionOptions {
    const options: Git2ActionOptions = {
      operation: 'pull',
      repositoryPath: VaultRegistry.get().vaultDirOf(this.vaultId),
      targetBranch: this.trackingBranch,
      onProgress: (progress: Git2Progress): void => {
        if (this.pullCancelling) {
          return;
        }
        this.progressText = GitNativeService.progressLabel(progress);
      }
    };
    // v2.57：分叉自动合并要建 merge commit，身份与 commit 同源；非空才带，空值由 native 明确报错引导。
    const name: string = this.authorName.trim();
    const email: string = this.authorEmail.trim();
    if (name.length > 0) {
      options.authorName = name;
    }
    if (email.length > 0) {
      options.authorEmail = email;
    }
    applyRemoteAuth(options, this.remoteLabel, this.authUsername.trim(), token);
    return options;
  }

  // v2.58：脏工作区也允许拉取。是否会覆盖本地未提交改动交给 native 的 GIT_CHECKOUT_SAFE
  // 逐文件判断，按钮不再因 statusEntryCount > 0 而禁用。
  private canPull(): boolean {
    return this.trackingBranch.length > 0 && this.statusReady;
  }

  // ---- v2.56 操作优先：选择器门控 / 切换 / 摘要 / 归一化（承接原型 v2.54 renderGitSync 规则）----

  /** 丢弃操作是否可用：有跟踪分支且存在可丢弃内容（未提交更改或未推送提交），与 v2.52 直接入口同口径。 */
  private discardable(): boolean {
    return this.trackingBranch.length > 0 &&
      (this.statusEntryCount > 0 || (this.trackingKnown && this.aheadCount > 0));
  }

  /**
   * 渲染时取的有效操作：discard 在内容变为不可丢弃时自动回落 push（原型 renderGitSync 顶部同款自愈）。
   * 纯函数不改 @State，供 @Builder 与按钮分流统一调用。
   */
  private effectiveOp(): string {
    // 只做等值判断、不访问 .length：测试 VM harness 无 selectedOp 字段（undefined）时安全回落 push（需求 56.5）。
    if (this.selectedOp === 'discard') {
      return this.discardable() ? 'discard' : 'push';
    }
    if (this.selectedOp === 'pull') {
      return 'pull';
    }
    return 'push';
  }

  /** 切换选中操作：忙碌中禁切；收起令牌编辑器并把结果态回就绪（等价原型 done→ready、tokenEditing=false）。 */
  private selectOp(op: string): void {
    if (this.busy) {
      return;
    }
    if (op === 'discard' && !this.discardable()) {
      return;
    }
    this.selectedOp = op;
    this.credentialEditorOpen = false;
    this.result = 'none';
    this.resultTitle = '';
    this.resultBody = '';
  }

  /** 结果卡失败入口切到丢弃操作：先回就绪再选中，让用户先看丢弃详情再由页脚危险按钮进两步确认。 */
  private selectDiscardFromResult(): void {
    this.result = 'none';
    this.resultTitle = '';
    this.resultBody = '';
    this.credentialEditorOpen = false;
    this.selectedOp = 'discard';
  }

  /** 推送操作行副文（原型 ops[0] 三态口径）。 */
  private pushOpSubtitle(): string {
    if (this.statusEntryCount > 0) {
      const commitPart: string = this.trackingKnown && this.aheadCount > 0
        ? this.aheadCount.toString() + ' 个已提交待推送' : '无已提交待推送';
      return this.statusEntryCount.toString() + ' 个文件改动 · ' + commitPart;
    }
    if (this.trackingKnown && this.aheadCount > 0) {
      return '仅推送 ' + this.aheadCount.toString() + ' 个已提交，工作区干净';
    }
    return '本地没有待推送的内容';
  }

  /** 拉取操作行副文（原型 ops[1]：behind 优先；只陈述当前分叉事实，不预判合并结果）。 */
  private pullOpSubtitle(): string {
    if (this.behindCount > 0) {
      const base: string = '远端 ' + this.trackingTargetLabel() + ' 已前进 ' +
        this.behindCount.toString() + ' 个提交';
      if (this.trackingKnown && this.aheadCount > 0) {
        return base + '；本地有 ' + this.aheadCount.toString() + ' 个未推送提交，已分叉';
      }
      return base;
    }
    return '本地与远端 ' + this.trackingTargetLabel() + ' 一致';
  }

  /** v2.57：拉取详情卡「当前状态」主文案，只展示当前事实（领先 / 落后 / 工作区），不写操作规则。 */
  private pullStatusHeadline(): string {
    if (this.behindCount > 0) {
      if (this.trackingKnown && this.aheadCount > 0) {
        return '本地与远端已分叉：本地领先 ' + this.aheadCount.toString() +
          ' 个提交，远端前进 ' + this.behindCount.toString() + ' 个提交';
      }
      return '远端前进 ' + this.behindCount.toString() + ' 个提交，本地可快进';
    }
    if (this.trackingKnown && this.aheadCount > 0) {
      return '本地领先 ' + this.aheadCount.toString() + ' 个提交待推送，远端无新提交';
    }
    if (this.statusEntryCount > 0) {
      return '本地有 ' + this.statusEntryCount.toString() + ' 处未提交更改';
    }
    return '本地与远端一致，工作区干净';
  }

  /** 丢弃操作行副文（原型 ops[2]：放弃 N 处未提交更改，必要时追加 M 个未推送提交）。 */
  private discardOpSubtitle(): string {
    let text: string = '放弃 ' + this.statusEntryCount.toString() + ' 处未提交更改';
    if (this.trackingKnown && this.aheadCount > 0) {
      text += '与 ' + this.aheadCount.toString() + ' 个未推送提交';
    }
    return text + '，以远端为准';
  }

  /** v2.56：操作成功后把选中操作复位为推送（失败留结果卡，不强制复位）。 */
  private resetSelectedOpToPush(): void {
    this.selectedOp = 'push';
  }

  private async runPullAction(): Promise<void> {
    if (this.busy || !this.canPull() || VaultRegistry.get().currentId() !== this.vaultId) {
      return;
    }
    // v2.56：执行期间把选中操作钉到 pull，页脚忙碌文案随之为「正在拉取…」。
    this.selectedOp = 'pull';
    const token: string = this.effectiveToken();
    if (token.length > 0 && !this.isGitHubRemote() && this.authUsername.trim().length === 0) {
      this.result = 'auth';
      this.resultTitle = '需要用户名';
      this.resultBody = '请填写此 Git 服务对应的用户名后重试。';
      this.retryAction = 'pull';
      this.requiresNewToken = false;
      this.credentialEditorOpen = true;
      return;
    }
    this.pullCancelling = false;
    this.pulling = true;
    this.startBusy();
    this.progressText = '正在拉取 ' + this.trackingBranch + '…';
    try {
      const pullResult: string = await GitNativeService.action(this.makePullOptions(token));
      this.saveCredentialsAfterRemoteSuccess(token);
      if (pullResult === 'fast-forwarded') {
        this.onPulled();
        this.result = 'success';
        this.resultTitle = '已拉取远端更新';
        this.resultBody = '本地已快进合并远端 ' + this.trackingBranch + ' 的新提交。';
        // v2.56：成功结果态把操作选择复位为推送，关闭/完成后再开仍是默认 push。
        this.resetSelectedOpToPush();
      } else if (pullResult === 'merged') {
        // v2.57：分叉且无冲突，native 已生成 merge commit 并前移本地分支。
        this.onPulled();
        this.result = 'success';
        this.resultTitle = '已合并远端更新';
        this.resultBody = '本地与远端 ' + this.trackingBranch + ' 的提交已自动合并，合并提交待推送。';
        this.resetSelectedOpToPush();
      } else {
        // v2.60：up-to-date 升级为正式成功结果卡——旧实现只写 statusMessage 弱提示，
        // 而 refreshLocalStatus() 第 198 行会立即清空它，单屏下用户看到的就是「拉完没反应」。
        this.result = 'success';
        this.resultTitle = '已是最新';
        this.resultBody = '远端 ' + this.trackingBranch + ' 没有新提交，本地内容已是最新。';
        // 与 fast-forwarded / merged 分支一致：成功后操作选择复位推送；无文件变化故不触发 onPulled。
        this.resetSelectedOpToPush();
      }
      this.progressText = '拉取完成';
      await this.refreshLocalStatus();
    } catch (error) {
      this.showPullFailure(error);
      await this.refreshLocalStatus();
    } finally {
      this.pulling = false;
      this.pullCancelling = false;
      this.finishBusy();
    }
  }

  private async cancelPull(): Promise<void> {
    if (!this.busy || !this.pulling || this.pullCancelling) {
      return;
    }
    this.pullCancelling = true;
    this.progressText = '正在取消拉取…';
    try {
      await GitNativeService.cancelPull();
    } catch (_error) {
      // 模块加载失败时拉取仍未中止，允许用户再次尝试，不让按钮永久卡在“正在取消”。
      this.pullCancelling = false;
      this.progressText = '取消失败，拉取仍在继续…';
    }
  }

  private footerSecondaryLabel(): string {
    if (!this.busy) {
      return '关闭';
    }
    return this.pullCancelling ? '正在取消…' : '取消';
  }

  private footerSecondaryEnabled(): boolean {
    if (!this.busy) {
      return true;
    }
    return this.pulling && !this.pullCancelling;
  }

  private onFooterSecondaryAction(): void {
    if (!this.busy) {
      this.dismiss();
      return;
    }
    if (this.pulling) {
      void this.cancelPull();
    }
  }

  private showPullFailure(error: Error | Object): void {
    const message: string = (error as BusinessError).message ?? String(error);
    const lower: string = message.toLowerCase();
    if (lower.includes('pull cancelled by user')) {
      // v2.70：拉取只在 native 网络获取阶段响应取消；本地分支/工作区未进入写入。
      this.result = 'cancelled';
      this.retryAction = 'pull';
      this.requiresNewToken = false;
      this.discardEntryVisible = false;
      this.resultTitle = '已取消拉取';
      this.resultBody = '已取消接收远端数据，本地分支与工作区未被改动。';
      this.progressText = '已取消';
      return;
    }
    if (lower.includes('timed out') || lower.includes('timeout')) {
      // v2.72：native 给连接和远端收发设置了有限超时；超时发生在本地写阶段之前。
      this.result = 'timeout';
      this.retryAction = 'pull';
      this.requiresNewToken = false;
      this.discardEntryVisible = false;
      this.resultTitle = '拉取超时';
      this.resultBody = '连接或接收远端数据超时，拉取未完成；本地分支与工作区未被改动，检查网络后可重试拉取。';
      this.progressText = '超时';
      return;
    }
    this.retryAction = 'pull';
    this.requiresNewToken = false;
    this.discardEntryVisible = false;
    if (message.includes('覆盖')) {
      // v2.58：native 的 SAFE（分叉路径为 DRY_RUN 预检）发现远端要覆盖本地未提交文件，
      // 在任何文件被改写前中止。本地内容与分支引用均未变，给出提交或丢弃两条出路。
      this.result = 'local';
      this.resultTitle = '本地改动会被覆盖';
      this.resultBody = '远端更新与本地未提交改动落在了同一文件，拉取已中止且本地内容未变。' +
        '请先提交并推送本地改动，或丢弃这些改动对齐远端后再拉取。';
      this.discardEntryVisible = true;
    } else if (message.includes('未提交更改')) {
      // 防御性分类：v2.58 起 native 不再因工作区脏整体拒绝，此分支正常不会触发。
      this.result = 'local';
      this.resultTitle = '本地有未提交更改';
      this.resultBody = '拉取未开始。请先提交并推送本地改动，再拉取远端更新。';
      this.discardEntryVisible = true;
    } else if (message.includes('冲突')) {
      // v2.57：native 在内存 index 预检阶段检出冲突即中止，工作区未被改动。
      this.result = 'conflict';
      this.resultTitle = '自动合并遇到冲突';
      this.resultBody = '远端改动与本地未推送提交修改了同一内容，合并已中止且工作区未被改动。' +
        '请先推送本地提交，或在电脑上处理冲突后再拉取。';
      this.discardEntryVisible = true;
    } else if (message.includes('提交者名称和邮箱')) {
      // v2.57：分叉合并需要 merge commit 身份；工作区干净，仅缺署名，补齐后重试即可。
      this.result = 'local';
      this.resultTitle = '需要提交者署名';
      this.resultBody = '自动合并会生成合并提交，请先在下方填写提交者名称和邮箱后重试拉取。';
    } else if (message.includes('未推送提交') || message.includes('拒绝合并')) {
      this.result = 'stale';
      this.resultTitle = '本地有未推送提交';
      this.resultBody = '为避免合并冲突，拉取已取消。请先推送到远端，或在电脑上处理后再拉取。';
      this.discardEntryVisible = true;
    } else if (lower.includes('401') || lower.includes('403') ||
      lower.includes('unauthorized') || lower.includes('forbidden') ||
      lower.includes('authentication')) {
      this.result = 'auth';
      this.requiresNewToken = true;
      this.resultTitle = '拉取远端更新时认证失败';
      this.resultBody = '令牌可能已失效或缺少读取权限；本地库内容未变。输入新令牌后重试拉取。';
      this.credentialEditorOpen = true;
    } else {
      this.result = 'network';
      this.resultTitle = '拉取远端更新失败';
      this.resultBody = '本地库内容未变；检查网络后可重试拉取。';
    }
    this.progressText = '失败';
  }

  // v2.47：丢弃本地改动并对齐远端（discard local）。仅在 pull 的 local/stale 失败卡片露出入口，
  // 与「合并双方改动」严格分开；破坏性操作，必须经过 promptAction 两步确认。
  private makeDiscardOptions(token: string): Git2ActionOptions {
    const options: Git2ActionOptions = {
      operation: 'discardLocal',
      repositoryPath: VaultRegistry.get().vaultDirOf(this.vaultId),
      targetBranch: this.trackingBranch,
      onProgress: (progress: Git2Progress): void => {
        this.progressText = GitNativeService.progressLabel(progress);
      }
    };
    applyRemoteAuth(options, this.remoteLabel, this.authUsername.trim(), token);
    return options;
  }

  private async runDiscardLocal(): Promise<void> {
    if (this.busy || this.trackingBranch.length === 0 ||
      VaultRegistry.get().currentId() !== this.vaultId) {
      return;
    }
    // v2.56：执行期间把选中操作钉到 discard，页脚忙碌文案随之为「正在对齐远端…」。
    this.selectedOp = 'discard';
    const token: string = this.effectiveToken();
    if (token.length > 0 && !this.isGitHubRemote() && this.authUsername.trim().length === 0) {
      this.result = 'auth';
      this.resultTitle = '需要用户名';
      this.resultBody = '请填写此 Git 服务对应的用户名后重试。';
      this.retryAction = 'pull';
      this.requiresNewToken = false;
      this.credentialEditorOpen = true;
      return;
    }
    // 两步确认：N 处未提交更改、M 个未推送提交（不可找回）、K 个未跟踪文件保留。
    const lines: string[] = [
      '· 将丢弃 ' + this.statusEntryCount.toString() + ' 处未提交更改'
    ];
    if (this.aheadCount > 0) {
      lines.push('· ' + this.aheadCount.toString() +
        ' 个未推送提交将被放弃，且无法找回');
    }
    lines.push('· ' + this.untrackedCount.toString() + ' 个未跟踪文件会原样保留');
    const confirmResult = await this.getUIContext().getPromptAction().showDialog({
      title: '丢弃本地改动，对齐远端？',
      message: '此操作不可撤销，本地将与远端 ' + this.trackingBranch + ' 完全一致：\n' +
        lines.join('\n'),
      buttons: [
        { text: '取消', color: $r('app.color.text_secondary') },
        { text: '丢弃并对齐', color: $r('app.color.danger') }
      ]
    });
    if (confirmResult.index !== 1) {
      return;
    }
    this.pulling = true;
    this.startBusy();
    this.progressText = '正在对齐远端…';
    try {
      const discardResult: string = await GitNativeService.action(this.makeDiscardOptions(token));
      this.saveCredentialsAfterRemoteSuccess(token);
      if (discardResult === 'discarded') {
        this.onDiscarded();
        this.result = 'success';
        this.resultTitle = '已对齐远端';
        this.resultBody = '本地未提交更改与未推送提交已丢弃，当前内容与远端 ' +
          this.trackingBranch + ' 完全一致；未跟踪文件已保留。';
      } else {
        this.result = 'none';
        this.statusMessage = '本地已与远端 ' + this.trackingBranch + ' 一致。';
      }
      // v2.56：对齐完成后工作区已无丢弃内容，丢弃行将消失——操作选择复位为推送（原型 runGitDiscard 同规则）。
      this.resetSelectedOpToPush();
      this.progressText = '对齐完成';
      await this.refreshLocalStatus();
    } catch (error) {
      this.showDiscardFailure(error);
      await this.refreshLocalStatus();
    } finally {
      this.pulling = false;
      this.finishBusy();
    }
  }

  private showDiscardFailure(error: Error | Object): void {
    const message: string = (error as BusinessError).message ?? String(error);
    const lower: string = message.toLowerCase();
    this.retryAction = 'pull';
    this.requiresNewToken = false;
    if (message.includes('同名') || message.includes('中止')) {
      // 碰撞保护：未跟踪文件与远端树同名，native 在 reset 前中止，库零改动。
      this.result = 'local';
      this.resultTitle = '存在同名未跟踪文件';
      this.resultBody = '已中止且本地库内容未变。' + message + '。';
    } else if (lower.includes('401') || lower.includes('403') ||
      lower.includes('unauthorized') || lower.includes('forbidden') ||
      lower.includes('authentication')) {
      this.result = 'auth';
      this.requiresNewToken = true;
      this.resultTitle = '对齐远端时认证失败';
      this.resultBody = '令牌可能已失效或缺少读取权限；本地库内容未变。输入新令牌后重试。';
      this.credentialEditorOpen = true;
    } else if (message.includes('远端没有目标分支') || message.includes('当前分支与目标分支不一致')) {
      this.result = 'network';
      this.resultTitle = '无法对齐远端';
      this.resultBody = message + '；本地库内容未变。';
    } else {
      this.result = 'network';
      this.resultTitle = '对齐远端失败';
      this.resultBody = '本地库内容未变；检查网络后可重试。';
    }
    this.progressText = '失败';
  }

  /** v2.10：远端地址校验，返回空串表示可用；错误文案直接进卡片。 */
  private reattachUrlIssue(): string {
    const url: string = this.reattachUrl.trim();
    if (url.length === 0) {
      return '请填写远端仓库地址。';
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return '远端地址必须以 http:// 或 https:// 开头。';
    }
    const schemePos: number = url.indexOf('://');
    const authorityStart: number = schemePos + 3;
    const authorityEnd: number = url.indexOf('/', authorityStart);
    const authority: string = url.substring(authorityStart,
      authorityEnd >= 0 ? authorityEnd : url.length);
    if (authority.length === 0) {
      return '远端地址缺少主机名。';
    }
    if (authority.includes('@')) {
      return '地址中不能内嵌账号或令牌；凭据请在下方单独填写。';
    }
    return '';
  }

  /** v2.10：缺 .git 的库重新关联远端——本地只重建 .git，笔记文件零改动。 */
  private async runReattach(): Promise<void> {
    if (this.busy || !this.missingGit || VaultRegistry.get().currentId() !== this.vaultId) {
      return;
    }
    const issue: string = this.reattachUrlIssue();
    if (issue.length > 0) {
      this.reattachError = issue;
      return;
    }
    const token: string = this.effectiveToken();
    const remote: string = this.reattachUrl.trim();
    if (token.length > 0 && !isGitHubRemote(remote) && this.authUsername.trim().length === 0) {
      this.reattachError = '此 Git 服务需要先填写用户名。';
      this.credentialEditorOpen = true;
      return;
    }
    this.reattachError = '';
    this.startBusy();
    this.progressText = '正在重新关联远端…';
    try {
      const options: Git2ActionOptions = {
        operation: 'reattach',
        repositoryPath: VaultRegistry.get().vaultDirOf(this.vaultId),
        // targetBranch 取库注册的 clone 分支（trackingBranch），缺省回退推送分支。
        targetBranch: this.trackingBranch.length > 0 ? this.trackingBranch : this.pushBranch,
        remoteUrl: remote,
        onProgress: (progress: Git2Progress): void => {
          this.progressText = GitNativeService.progressLabel(progress);
        }
      };
      applyRemoteAuth(options, remote, this.authUsername.trim(), token);
      await GitNativeService.action(options);
      this.saveCredentialsAfterRemoteSuccess(token);
      this.missingGit = false;
      await this.refreshLocalStatus();
      this.statusMessage = '已重新关联远端；本地笔记未改动。';
      this.progressText = '重新关联完成';
    } catch (error) {
      this.showReattachFailure(error);
    } finally {
      this.finishBusy();
    }
  }

  private showReattachFailure(error: Error | Object): void {
    const message: string = (error as BusinessError).message ?? String(error);
    this.reattachError = '重新关联未完成：' + message +
      '。本地笔记未改动；修正地址或凭据后可重试。';
    this.progressText = '失败';
  }

  private async runPrimaryAction(): Promise<void> {
    if (this.busy || !this.canPush()) {
      return;
    }
    // v2.56：推送链路把选中操作钉回 push（页脚忙碌文案回到「正在推送…」）。
    this.selectedOp = 'push';
    if (VaultRegistry.get().currentId() !== this.vaultId || this.findVaultEntry() === null) {
      this.showLocalFailure('当前 Git 库已变化；本次未开始推送。');
      return;
    }
    if (this.shouldCommitChanges() &&
      (this.authorName.trim().length === 0 || this.authorEmail.trim().length === 0)) {
      this.showLocalFailure('请填写提交者名称和邮箱；工作区改动尚未暂存。');
      return;
    }
    const token: string = this.effectiveToken();
    if (token.length > 0 && !this.isGitHubRemote() && this.authUsername.trim().length === 0) {
      this.result = 'auth';
      this.resultTitle = '需要用户名';
      this.resultBody = '请填写此 Git 服务对应的用户名后重试。';
      this.retryAction = 'sync';
      this.requiresNewToken = false;
      this.credentialEditorOpen = true;
      return;
    }

    this.startBusy();
    const hasLocalChanges: boolean = this.syncIncludesCommit;
    this.result = 'none';
    this.statusMessage = '';
    try {
      if (hasLocalChanges) {
        this.setStep(0, '暂存改动…');
        await GitNativeService.action(this.makeActionOptions('stage', token));

        this.setStep(1, '创建本地提交…');
        const commitOptions: Git2ActionOptions = this.makeActionOptions('commit', token);
        const message: string = this.commitMessage.trim();
        commitOptions.message = message.length > 0 ? message : this.defaultCommitMessage();
        commitOptions.authorName = this.authorName.trim();
        commitOptions.authorEmail = this.authorEmail.trim();
        await GitNativeService.action(commitOptions);
        this.localCommitPending = true;
        this.completedStep = 1;
      }

      this.setStep(this.remoteStepIndex(), '检查远端 ' + this.pushBranch + '…');
      await GitNativeService.action(this.makeActionOptions('push', token, true));
      this.saveCredentialsAfterRemoteSuccess(token);
      this.remoteBranchMissing = false;
      this.localCommitPending = false;
      try {
        this.lastPushAt = Date.now();
        VaultRegistry.get().recordGitSync(this.vaultId, this.lastPushAt);
      } catch (_error) {
        this.statusMessage = '推送成功，但上次推送时间未能保存。';
      }
      this.result = 'success';
      this.resultTitle = '已推送到 ' + this.pushBranch;
      this.resultBody = '在电脑上把 ' + this.pushBranch + ' 合并到 ' +
        this.trackingTargetLabel() + '。';
      // v2.56：推送成功后操作选择保持/复位为推送。
      this.resetSelectedOpToPush();
      this.completedStep = this.remoteStepIndex() + 1;
      this.progressText = '推送完成';
      await this.refreshLocalStatus();
    } catch (error) {
      this.showOperationFailure(error, 'Git 同步');
      await this.refreshLocalStatus();
    } finally {
      this.finishBusy();
    }
  }

  private canPush(): boolean {
    if (!this.statusReady) {
      return false;
    }
    if (this.statusEntryCount > 0) {
      return true;
    }
    return this.remoteBranchMissing || this.localCommitPending ||
      (this.trackingKnown && this.aheadCount > 0);
  }

  private startBusy(checkingRemoteOnly: boolean = false): void {
    this.busy = true;
    this.checkingRemoteOnly = checkingRemoteOnly;
    this.syncIncludesCommit = !checkingRemoteOnly && this.shouldCommitChanges();
    this.currentStep = -1;
    this.completedStep = -1;
    this.progressText = '准备中…';
    this.onBusyChange(true);
  }

  private finishBusy(): void {
    this.busy = false;
    this.checkingRemoteOnly = false;
    this.currentStep = -1;
    this.onBusyChange(false);
    if (this.result === 'auth') {
      FocusRequest.safely(this.getUIContext(), 'git-sync-token-input');
    }
    this.scrollResultIntoView();
  }

  /**
   * v2.60：操作终态把结果卡滚入视口。结果卡是内容区最后一个元素，滚到底即可；
   * setTimeout(0) 等本轮 @State 变更触发的重新布局完成后再驱动滚动，单屏/宽屏共用。
   */
  private scrollResultIntoView(): void {
    if (this.result === 'none') {
      return;
    }
    setTimeout((): void => {
      this.contentScroller.scrollTo({ xOffset: 0, yOffset: Number.MAX_SAFE_INTEGER });
    }, 0);
  }

  private setStep(step: number, label: string): void {
    this.completedStep = step - 1;
    this.currentStep = step;
    this.progressText = label;
  }

  private showOperationFailure(error: Error | Object, operation: string): void {
    const message: string = (error as BusinessError).message ?? String(error);
    const lower: string = message.toLowerCase();
    this.result = lower.includes('401') || lower.includes('403') || lower.includes('unauthorized') ||
      lower.includes('forbidden') || lower.includes('authentication') ? 'auth' :
      message.includes('已前进') || lower.includes('non-fast-forward') ? 'stale' :
      this.checkingRemoteOnly || this.currentStep >= this.remoteStepIndex() ? 'network' : 'local';
    this.retryAction = this.checkingRemoteOnly ? 'remoteStatus' : 'sync';
    this.requiresNewToken = this.result === 'auth';
    if (this.result === 'stale') {
      this.resultTitle = '远端已前进';
      this.resultBody = '本次未推送，本地提交已保留。可改推到其他分支，再在电脑上合并。';
    } else if (this.result === 'auth') {
      if (this.retryAction === 'remoteStatus') {
        this.resultTitle = '拉取远端状态时认证失败';
        this.resultBody = '令牌可能已失效或缺少读取权限；未读取到远端新状态，本地库内容未变。输入新令牌后验证并重试检查。';
      } else {
        this.resultTitle = '令牌无效或没有写权限';
        this.resultBody = '本次未推送，本地提交已保留。请更换具有仓库写权限的令牌后重试。';
      }
      this.credentialEditorOpen = true;
    } else if (this.result === 'network') {
      this.resultTitle = '网络连接失败';
        this.resultBody = this.retryAction === 'remoteStatus'
          ? '无法读取远端状态；本地库内容未变，检查网络后可重试检查。'
          : '本次未推送，本地提交已保留；检查网络后可以重试。';
    } else {
      this.resultTitle = operation + '未完成';
      this.resultBody = '当前状态未确认；请刷新 Git 状态后再决定是否重试。';
    }
    this.progressText = '失败';
  }

  private showLocalFailure(message: string): void {
    this.result = 'local';
    this.resultTitle = '同步未开始';
    this.resultBody = message;
    this.progressText = '失败';
  }

  private formatLastPush(): string {
    if (this.lastPushAt <= 0) {
      return '暂无记录';
    }
    const date: Date = new Date(this.lastPushAt);
    const month: string = ('0' + (date.getMonth() + 1).toString()).slice(-2);
    const day: string = ('0' + date.getDate().toString()).slice(-2);
    const hour: string = ('0' + date.getHours().toString()).slice(-2);
    const minute: string = ('0' + date.getMinutes().toString()).slice(-2);
    return month + '-' + day + ' ' + hour + ':' + minute;
  }

  private dismiss(): void {
    if (this.busy) {
      return;
    }
    // v1.76：无 controller，改为回调通知 Index 退出全屏页。
    this.restoreFocus();
  }

  private restoreFocus(): void {
    if (this.hasDismissed) {
      return;
    }
    this.hasDismissed = true;
    this.tokenInput = '';
    this.tokenVisible = false;
    this.onDismiss();
  }

  private cancelCredentialEdit(): void {
    this.tokenInput = '';
    this.tokenVisible = false;
    this.credentialEditorOpen = false;
  }

  /** 令牌「显示」：输入框为空且非「必须换新令牌」态时回填本机已存令牌供查看；「隐藏」只翻可见位。 */
  private toggleTokenVisible(): void {
    if (!this.tokenVisible && this.tokenInput.length === 0 && !this.requiresNewToken) {
      try {
        const stored: string | null = GitCredentialStore.getToken(this.vaultId);
        if (stored !== null && stored.length > 0) {
          this.tokenInput = stored;
        }
      } catch (_error) {
        // 安全存储读取失败时保持输入框为空，「显示」只作用于新输入的内容。
      }
    }
    this.tokenVisible = !this.tokenVisible;
  }

  private retryActionLabel(): string {
    if (this.retryAction === 'remoteStatus') {
      return this.result === 'auth' ? '验证并重试检查' : '重试检查';
    }
    if (this.retryAction === 'pull') {
      return this.result === 'auth' ? '验证并重试拉取' : '重试拉取';
    }
    return this.result === 'auth' ? '验证并重试推送' : '重试';
  }

  private retryActionEnabled(): boolean {
    if (this.busy) {
      return false;
    }
    if (this.result !== 'auth') {
      return true;
    }
    if (this.requiresNewToken && this.tokenInput.trim().length === 0) {
      return false;
    }
    if (!this.hasStoredToken && this.tokenInput.trim().length === 0) {
      return false;
    }
    return this.isGitHubRemote() || this.authUsername.trim().length > 0;
  }

  private retryFailedOperation(): void {
    if (this.busy) {
      return;
    }
    const action: GitSyncRetryAction = this.retryAction;
    this.dismissResult();
    if (action === 'remoteStatus') {
      void this.refreshRemoteStatus();
      return;
    }
    if (action === 'pull') {
      void this.runPullAction();
      return;
    }
    void this.runPrimaryAction();
  }

  private dismissResult(): void {
    if (this.result === 'success') {
      this.dismiss();
      return;
    }
    this.result = 'none';
    this.resultTitle = '';
    this.resultBody = '';
  }

  // ---- v2.56 操作优先：选择器与跟随选中操作的详情卡（设计稿 v2.54 §2C / §5 操作行规格）----

  /**
   * 单个操作行。语言对齐 ChangeRow 选中态：透明左轨 + 选中换色、品牌底/危险底、control 圆角、Size.touch 行高。
   * 颜色在调用点内联计算，不按值实参传给 Icon（Icons.ets L-7/Z2 快照坑）。
   */
  @Builder
  private OperationRow(op: string, icon: string, title: string, subtitle: string, danger: boolean) {
    Row({ space: Space.s3 }) {
      Icon(icon, Space.s6, danger ? $r('app.color.danger') : $r('app.color.brand'))
      Column({ space: Space.s1 }) {
        Text(title)
          .fontSize(FontSize.body3)
          .fontWeight(Weight.semibold)
          .fontColor(danger ? $r('app.color.danger') : $r('app.color.text_primary'))
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(subtitle)
          .fontSize(FontSize.caption)
          .fontColor(danger ? $r('app.color.danger') : $r('app.color.text_tertiary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s2, right: Space.s2 })
    .backgroundColor(this.effectiveOp() === op
      ? (danger ? $r('app.color.danger_bg') : $r('app.color.brand_bg')) : Color.Transparent)
    .borderRadius(Radius.control)
    .border({ width: { left: Space.s1 },
      color: this.effectiveOp() === op
        ? (danger ? $r('app.color.danger') : $r('app.color.brand')) : Color.Transparent })
    .enabled(!this.busy)
    .onClick((): void => { this.selectOp(op); })
    .accessibilityText(title + '，' + subtitle + (danger ? '，破坏性操作，需二次确认' : ''))
  }

  /** 「选择操作」白卡：推送 / 拉取常驻；丢弃行仅在有可丢弃内容时出现。 */
  @Builder
  private OperationSelector() {
    Column({ space: Space.s1 }) {
      Row() {
        Text('选择操作')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('先选操作，下方展示详情')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .constraintSize({ minHeight: Space.s12 })
      .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      Column({ space: Space.s2 }) {
        this.OperationRow('push', 'sync', '推送改动', this.pushOpSubtitle(), false)
        this.OperationRow('pull', 'restore', '拉取远端更新', this.pullOpSubtitle(), false)
        if (this.discardable()) {
          this.OperationRow('discard', 'trash', '丢弃本地改动，对齐远端', this.discardOpSubtitle(), true)
        }
      }
      .width('100%')
      .padding({ left: Space.s3, right: Space.s3, top: Space.s3, bottom: Space.s3 })
    }
    .width('100%')
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /** pull 选中态详情卡：拉取目标 + 当前状态两行事实。 */
  @Builder
  private PullDetailCard() {
    Column({ space: Space.s1 }) {
      Row() {
        Text('拉取远端更新')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('跟踪分支 ' + this.trackingTargetLabel())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .constraintSize({ minHeight: Space.s12 })
      .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      Column() {
        this.StatusRow('拉取目标', '远端 ' + this.trackingTargetLabel(),
          '与推送分支 ' + this.pushBranch + ' 无关')
        Divider().color($r('app.color.line'))
        this.StatusRow('当前状态', this.pullStatusHeadline())
      }
      .width('100%')
      .backgroundColor($r('app.color.bg_navigation'))
      .borderRadius(Radius.control)
      // v2.57：分叉时合并提交需要署名；v2.58 起脏工作区也可能分叉合并，条件放开为仅看分叉。
      if (this.trackingKnown && this.aheadCount > 0 && this.behindCount > 0) {
        Column({ space: Space.s2 }) {
          Column({ space: Space.s1 }) {
            Text('合并提交者名称 · 必填')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            TextInput({ placeholder: '用于自动合并提交的署名', text: this.authorName })
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.bg_secondary'))
              .borderRadius(Radius.control)
              .padding({ left: Space.s3, right: Space.s3 })
              .enabled(!this.busy)
              .onChange((value: string): void => { this.authorName = value; })
              .accessibilityText('合并提交者名称，必填')
          }
          .width('100%')
          Column({ space: Space.s1 }) {
            Text('合并提交者邮箱 · 必填')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            TextInput({ placeholder: '用于自动合并提交的邮箱', text: this.authorEmail })
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.bg_secondary'))
              .borderRadius(Radius.control)
              .padding({ left: Space.s3, right: Space.s3 })
              .enabled(!this.busy)
              .onChange((value: string): void => { this.authorEmail = value; })
              .accessibilityText('合并提交者邮箱，必填')
          }
          .width('100%')
          Text('本地与远端已分叉，拉取合并时需要用以上署名生成合并提交。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s2 })
      }
    }
    .width('100%')
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .padding({ bottom: Space.s2 })
  }

  /** discard 选中态详情卡：事实清单 + 不可撤销警示（文案对齐原型 sync-op-facts / sync-op-note）。 */
  @Builder
  private DiscardDetailCard() {
    Column({ space: Space.s1 }) {
      Row() {
        Text('丢弃本地改动，对齐远端')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('远端 ' + this.trackingTargetLabel())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .constraintSize({ minHeight: Space.s12 })
      .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })
      Column({ space: Space.s2 }) {
        Text('将丢弃 ' + this.statusEntryCount.toString() + ' 处未提交更改')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        if (this.trackingKnown && this.aheadCount > 0) {
          Text(this.aheadCount.toString() + ' 个未推送提交将被放弃，且无法找回')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
        }
        Text(this.untrackedCount.toString() + ' 个未跟踪文件会原样保留')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text('回收站在库外，不受影响')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text('此操作不可撤销：执行前会再次确认，执行后本地与远端 ' +
          this.trackingTargetLabel() + ' 完全一致。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.danger'))
          .width('100%')
      }
      .width('100%')
      .padding({ left: Space.s3, right: Space.s3, top: Space.s3, bottom: Space.s3 })
    }
    .width('100%')
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
    .padding({ bottom: Space.s2 })
  }

  @Builder
  private StatusRow(label: string, value: string, detail: string = '') {
    Row({ space: Space.s3 }) {
      Text(label)
        .width(Space.s16)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_secondary'))
      Column({ space: Space.s1 }) {
        Text(value)
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (detail.length > 0) {
          Text(detail)
            .fontSize(FontSize.caption)
            .fontColor(this.isTrackingBranchTarget() && label === '推送分支'
              ? $r('app.color.danger') : $r('app.color.text_secondary'))
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (label === '推送分支') {
        Text('更改')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.brand'))
          .padding({ left: Space.s2, right: Space.s2 })
          .height(Size.touch)
          .focusable(true)
          .id('git-sync-branch-change')
          .enabled(!this.busy)
          .onClick((): void => {
            this.branchDraft = this.pushBranch;
            this.branchEditing = true;
            this.result = 'none';
          })
      }
    }
    .width('100%')
    // v1.87：状态行对齐原型 .sync-row——行高下限 calc(--s12 + --s1)，行内边距左 --s4 / 右 --s2。
    .constraintSize({ minHeight: Space.s12 + Space.s1 })
    .padding({ left: Space.s4, right: Space.s2, top: Space.s2, bottom: Space.s2 })
  }

  @Builder
  private ChangeRow(change: Git2FileChange) {
    Column() {
      Row({ space: Space.s3 }) {
        Text(change.status)
          .width(Space.s5)
          .height(Space.s5)
          .fontSize(FontSize.caption)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Bold)
          .textAlign(TextAlign.Center)
          .fontColor(change.status === 'A' ? $r('app.color.success')
            : change.status === 'D' ? $r('app.color.danger') : $r('app.color.brand'))
          .backgroundColor(change.status === 'A' ? $r('app.color.success_bg')
            : change.status === 'D' ? $r('app.color.danger_bg') : $r('app.color.brand_bg'))
          .borderRadius(Radius.control)
          .accessibilityText(change.status === 'A' ? '新增' : change.status === 'D' ? '删除' : '修改')
        Text(change.path)
          .layoutWeight(1)
          .fontSize(FontSize.body3)
          .fontWeight(!this.singleScreen && this.expandedDiffPath === change.path
            ? Weight.semibold : FontWeight.Normal)
          .fontColor($r('app.color.text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText((change.status === 'A' ? '新增：' :
            change.status === 'D' ? '删除：' : '修改：') + change.path)
        // 读 diffVersion 触发缓存回填后刷新统计（Map 本身不驱动 V1 @State）。
        Text(this.diffVersion >= 0 ? this.diffStatOf(change.path) : '')
          .fontSize(FontSize.caption)
          .fontFamily('monospace')
          .fontColor(!this.singleScreen && this.expandedDiffPath === change.path
            ? $r('app.color.brand') : $r('app.color.text_secondary'))
          .accessibilityText(this.diffStatOf(change.path))
        // v1.79 单屏简化版：无右栏 diff，不显示展开箭头。
        if (!this.singleScreen) {
          Text(this.expandedDiffPath === change.path ? '▾' : '▸')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
      }
      .width('100%')
      .height(Size.touch)
      .padding({ left: Space.s2, right: Space.s2 })
      .backgroundColor(!this.singleScreen && this.expandedDiffPath === change.path
        ? $r('app.color.brand_bg') : Color.Transparent)
      .borderRadius(Radius.control)
      // v1.87：选中左轨对齐原型 .sync-file-toggle 的 border-left（透明轨 + 选中换品牌色）。
      .border({ width: { left: Space.s1 },
        color: !this.singleScreen && this.expandedDiffPath === change.path
          ? $r('app.color.brand') : Color.Transparent })
      .onClick(() => { if (!this.singleScreen) { void this.toggleDiff(change.path); } })
      .accessibilityText(this.singleScreen
        ? (change.status === 'A' ? '新增：' : change.status === 'D' ? '删除：' : '修改：') + change.path + '，' + this.diffStatOf(change.path)
        : (this.isBinaryDiffPath(change.path)
          ? (this.expandedDiffPath === change.path ? '收起' : '查看') + ' ' + change.path + ' 的二进制文件说明（右侧显示）'
          : (this.expandedDiffPath === change.path ? '收起' : '查看') + ' ' + change.path + ' 的逐行差异（右侧显示）'))
      .accessibilityDescription(this.diffStatOf(change.path))
    }
    .width('100%')
  }

  /** v1.76：右栏当前选中的改动文件（无选中返回 null）。 */
  private selectedChange(): Git2FileChange | null {
    for (const change of this.changes) {
      if (change.path === this.expandedDiffPath) {
        return change;
      }
    }
    return null;
  }

  /** v1.76：右栏逐行差异面板，未选中显示占位引导。 */
  @Builder
  private DiffPane() {
    Column({ space: Space.s2 }) {
      Column() {
        Text('逐行差异')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
        Text('当前工作区 ↔ 上次提交 · 仅本次要提交的改动')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: Space.s1 })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: Space.s5, right: Space.s5, top: Space.s4, bottom: Space.s4 })
      .border({ width: { bottom: 1 }, color: $r('app.color.line') })

      if (this.selectedChange() === null) {
        Column() {
          Icon('menu', Space.s16, $r('app.color.text_secondary'))
          Text(this.changes.length > 0
            ? '在左侧点选一个改动文件，这里会显示它的逐行差异。'
            : '本地没有未提交的改动，暂无逐行差异可看。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
            .margin({ top: Space.s3 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .border({ width: 1, color: $r('app.color.line'), style: BorderStyle.Dashed })
        .borderRadius(Radius.card)
        .padding(Space.s6)
      } else {
        this.DiffPanel()
      }
    }
    .width('100%')
    .height('100%')
    // v1.78 右栏铺满 + v1.87 白底：右栏是 --paper 底的代码查看器（原型 .sync-detail）。
    .padding(0)
    .layoutWeight(this.singleScreen ? 0 : 1)
    .backgroundColor($r('app.color.bg_card'))
  }

  // 修复：删掉按值形参 change——@Builder 按值传参是首帧快照，切换文件时文件名 /
  // 状态徽章 / +N−M 统计全部冻结在上一个文件（api_notes L-7）。文件头改与下方 diff 行
  // 同源直读 @State activeFileDiff，Git2FileDiff 自带 path/status，切换即重渲染。
  @Builder
  private DiffPanel() {
    Column() {
      if (this.diffLoading) {
        Text('正在读取逐行差异…')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .padding(Space.s3)
      } else if (this.activeFileDiff === null) {
        Text('无法读取逐行差异')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .padding(Space.s3)
      } else {
        Column({ space: Space.s1 }) {
          Row({ space: Space.s2 }) {
            Text(this.activeFileDiff.status)
              .width(Space.s5)
              .height(Space.s5)
              .fontSize(FontSize.caption)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
              .fontColor(this.activeFileDiff.status === 'A' ? $r('app.color.success')
                : this.activeFileDiff.status === 'D' ? $r('app.color.danger') : $r('app.color.brand'))
              .backgroundColor(this.activeFileDiff.status === 'A' ? $r('app.color.success_bg')
                : this.activeFileDiff.status === 'D' ? $r('app.color.danger_bg') : $r('app.color.brand_bg'))
              .borderRadius(Radius.control)
            Text(this.activeFileDiff.path)
              .layoutWeight(1)
              .fontSize(FontSize.body3)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.diffStatOf(this.activeFileDiff.path))
              .fontSize(FontSize.caption)
              .fontFamily('monospace')
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          Text(this.activeFileDiff.binary ? '二进制文件：不展示逐行差异'
            : this.activeFileDiff.status === 'A' ? '新文件（本次新增）'
              : this.activeFileDiff.status === 'D' ? '本次删除' : '修改：上次提交 → 当前工作区')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .width('100%')
        // v1.87：diff 卡头对齐原型 .sync-diff-head（padding --s3/--s5 + 底部分隔线）。
        .padding({ left: Space.s5, right: Space.s5, top: Space.s3, bottom: Space.s3 })
        .border({ width: { bottom: 1 }, color: $r('app.color.line') })
        if (this.activeFileDiff.binary) {
          Column({ space: Space.s2 }) {
            Text('非文本文件，不展示逐行差异')
              .fontSize(FontSize.body3)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('图片、附件等非文本文件无法逐行对比，提交时将按完整文件内容同步。')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding(Space.s5)
        } else {
          if (this.activeFileDiff.truncated) {
            Text('此文件差异过大，仅显示前 ' + this.activeFileDiff.lines.length + ' 行')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.warning'))
              .width('100%')
              .padding({ left: Space.s3, bottom: Space.s2 })
          }
          Scroll() {
            Column() {
              ForEach(this.activeFileDiff.lines, (line: Git2DiffLine, index: number): void => {
                this.DiffLineRow(line, index)
                // 键值必须含文件路径：ForEach 对相同键值直接复用旧组件、不重跑 itemGenerator，
                // 只用 index 时切换文件行号 0..N 键全部相同，右栏内容会固化在上一个文件上。
              }, (line: Git2DiffLine, index: number): string =>
                this.activeDiffPath() + ':' + index.toString())
            }
            .width('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    // v1.78 铺满式查看器 + v1.87 --paper 白底（原型 .sync-file-diff 落在 --paper 查看器上）。
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  private DiffLineRow(line: Git2DiffLine, index: number) {
    Row({ space: 0 }) {
      Text(line.oldLine > 0 ? line.oldLine.toString() : '')
        .width(Space.s8)
        .textAlign(TextAlign.End)
        .fontSize(FontSize.caption)
        .fontFamily('monospace')
        .fontColor($r('app.color.text_tertiary'))
        .backgroundColor($r('app.color.bg_secondary'))
        .border({ width: { right: 1 }, color: $r('app.color.line') })
      Text(line.newLine > 0 ? line.newLine.toString() : '')
        .width(Space.s8)
        .textAlign(TextAlign.End)
        .fontSize(FontSize.caption)
        .fontFamily('monospace')
        .fontColor($r('app.color.text_tertiary'))
        .backgroundColor($r('app.color.bg_secondary'))
        .border({ width: { right: 1 }, color: $r('app.color.line') })
      Text(line.origin)
        .width(Space.s5)
        .textAlign(TextAlign.Center)
        .fontSize(FontSize.caption)
        .fontFamily('monospace')
        .fontWeight(FontWeight.Bold)
        .fontColor(line.origin === '+' ? $r('app.color.success')
          : line.origin === '-' ? $r('app.color.danger') : $r('app.color.text_secondary'))
      Text(line.text)
        .layoutWeight(1)
        .fontSize(FontSize.caption)
        .fontFamily('monospace')
        .fontColor(line.origin === '+' ? $r('app.color.success')
          : line.origin === '-' ? $r('app.color.danger') : $r('app.color.text_primary'))
    }
    .width('100%')
    .padding({ left: Space.s2, right: Space.s2 })
    .backgroundColor(line.origin === '+' ? $r('app.color.success_bg')
      : line.origin === '-' ? $r('app.color.danger_bg') : Color.Transparent)
    .accessibilityText((line.origin === '+' ? '新增行 ' : line.origin === '-' ? '删除行 ' : '未改动 ') + line.text)
  }

  @Builder
  private BranchEditor() {
    Column({ space: Space.s2 }) {
      Text('推送到分支')
        .fontSize(FontSize.body3)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      TextInput({ placeholder: 'xt2', text: this.branchDraft })
        .fontSize(FontSize.body3)
        .fontFamily('monospace')
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .padding({ left: Space.s3, right: Space.s3 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .border({ width: 1, color: this.branchError.length > 0
          ? $r('app.color.danger') : $r('app.color.line') })
        .accessibilityText('推送分支')
        .accessibilityDescription(this.branchError.length > 0 ? this.branchError : this.defaultBranchMessage())
        .onChange((value: string): void => {
          this.branchDraft = value;
          const validation: GitBranchNameValidation = validateGitBranchName(value);
          this.branchError = validation.valid ? '' : validation.reason;
        })
        .onSubmit((): void => { this.saveBranch(); })
        .onKeyEvent((event: KeyEvent): boolean => { return this.onBranchKey(event); })
      Text(this.branchError.length > 0 ? this.branchError : this.defaultBranchMessage())
        .fontSize(FontSize.caption)
        .fontColor(this.branchError.length > 0 || this.branchDraft === this.trackingBranch
          ? $r('app.color.danger') : $r('app.color.text_secondary'))
        .width('100%')
        .accessibilityText(this.branchError.length > 0 ? this.branchError : this.defaultBranchMessage())
      Row({ space: Space.s2 }) {
        Text('恢复默认 xt2')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: Space.s2, right: Space.s2 })
          .onClick((): void => { this.restoreDefaultBranch(); })
        Blank()
        Text('取消')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: Space.s2, right: Space.s2 })
          .onClick((): void => { this.cancelBranchEdit(); })
        Text('保存')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.brand'))
          .padding({ left: Space.s2, right: Space.s2 })
          .enabled(validateGitBranchName(this.branchDraft).valid && !this.busy)
          .onClick((): void => { this.saveBranch(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .backgroundColor($r('app.color.bg_secondary'))
  }

  @Builder
  private ProgressSteps() {
    Column({ space: Space.s2 }) {
      ForEach(this.progressStepLabels(),
        (label: string, index: number): void => {
          Row({ space: Space.s3 }) {
            // L-7/Z2：全局 @Builder 按值实参不随状态刷新，步进图标必须走 if 分支，不能写成三元实参
            if (index <= this.completedStep) {
              Icon('check', Space.s4, $r('app.color.success'))
            } else if (index === this.currentStep) {
              Icon('sync', Space.s4, $r('app.color.brand'))
            } else {
              Icon('doc', Space.s4, $r('app.color.text_tertiary'))
            }
            Text(label)
              .fontSize(FontSize.body3)
              .fontColor(index <= this.completedStep || index === this.currentStep
                ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          }
          .width('100%')
          .accessibilityText((index <= this.completedStep ? '已完成：' :
            index === this.currentStep ? '进行中：' : '待处理：') + label)
        }, (label: string): string => label)
    }
    .width('100%')
    .padding(Space.s4)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_secondary'))
    .accessibilityGroup(true)
  }

  @Builder
  private ResultPanel() {
    if (this.result !== 'none') {
      Column({ space: Space.s2 }) {
        Row({ space: Space.s2 }) {
          Icon(this.result === 'success' ? 'check' : 'doc', Space.s5,
            this.result === 'success' ? $r('app.color.success')
              : this.result === 'cancelled' ? $r('app.color.text_secondary') : $r('app.color.danger'))
          Text(this.resultTitle)
            .fontSize(FontSize.body2)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
        }
        Text(this.resultBody)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        if (this.result === 'stale' && this.retryAction === 'sync') {
          Text('改推到其他分支')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.brand'))
            .padding({ top: Space.s1, bottom: Space.s1 })
            .onClick((): void => {
              this.branchDraft = this.pushBranch;
              this.branchEditing = true;
            })
        }
        if (this.result === 'auth' && !this.credentialEditorOpen) {
          Text('更新此仓库令牌')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.brand'))
            .onClick((): void => { this.credentialEditorOpen = true; })
        }
        // v2.56：失败卡片入口不再直开确认，改为切到丢弃操作——先看丢弃详情，再由页脚危险按钮进两步确认。
        // v2.57：冲突卡同样保留该逃生口；身份缺失类 local 卡（discardEntryVisible=false）不露出。
        if (!this.busy && this.retryAction === 'pull' &&
          (this.result === 'local' || this.result === 'stale' || this.result === 'conflict') &&
          this.discardEntryVisible) {
          Text('丢弃本地改动，对齐远端')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.danger'))
            .padding({ top: Space.s1, bottom: Space.s1 })
            .accessibilityText('丢弃本地改动并对齐远端，破坏性操作，需二次确认')
            .onClick((): void => { this.selectDiscardFromResult(); })
        }
      }
      .width('100%')
      .padding(Space.s4)
      .borderRadius(Radius.card)
      .backgroundColor(this.result === 'success' ? $r('app.color.success_bg')
        : this.result === 'cancelled' ? $r('app.color.bg_secondary') : $r('app.color.danger_bg'))
      .accessibilityText(this.resultTitle + '。' + this.resultBody)
    }
  }

  @Builder
  private CredentialEditor() {
    if (this.credentialEditorOpen) {
      Column({ space: Space.s2 }) {
        if (this.result === 'auth') {
          Text(this.hasStoredToken ? '更新此仓库的访问令牌' : '填写此仓库的访问令牌')
            .fontSize(FontSize.body3)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
        }
        if (!this.isGitHubRemote()) {
          TextInput({ placeholder: '用户名（Gitee / GitLab）', text: this.authUsername })
            .fontSize(FontSize.body3)
            .enabled(!this.busy)
            .onChange((value: string): void => { this.authUsername = value; })
            .accessibilityText('Git 用户名')
        }
        Column({ space: Space.s1 }) {
          Text('访问令牌')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
          Row({ space: Space.s1 }) {
            TextInput({ placeholder: this.hasStoredToken ? '输入新令牌以替换' : '访问令牌',
              text: this.tokenInput })
              .type(this.tokenVisible ? InputType.Normal : InputType.Password)
              .enabled(!this.busy)
              .focusable(true)
              .layoutWeight(1)
              .height(Size.buttonH)
              .fontSize(FontSize.body3)
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .padding({ left: Space.s3, right: Space.s2 })
              .backgroundColor(Color.Transparent)
              .id('git-sync-token-input')
              .onChange((value: string): void => { this.tokenInput = value; })
              .accessibilityText('Git 访问令牌')
            Text(this.tokenVisible ? '隐藏' : '显示')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.brand'))
              .height(Size.touch)
              .enabled(!this.busy)
              .padding({ left: Space.s3, right: Space.s3 })
              .textAlign(TextAlign.Center)
              .accessibilityText(this.tokenVisible ? '隐藏访问令牌' : '显示访问令牌')
              .onClick((): void => { this.toggleTokenVisible(); })
          }
          .width('100%')
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.bg_secondary'))
        }
        .width('100%')
        if (this.result === 'auth') {
          Text('仅在远端认证成功后替换本机安全存储中的当前库令牌。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          Text('取消')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
            .padding({ top: Space.s1, bottom: Space.s1 })
            .enabled(!this.busy)
            .onClick((): void => { this.cancelCredentialEdit(); })
        }
      }
      .width('100%')
    } else {
      Text(this.hasStoredToken ? 'HTTPS · 令牌已保存在本机' : 'HTTPS · 需要访问令牌时可在此填写')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
  }

  /** v2.10：缺 .git 时的「重新关联远端」卡片，替代常规同步内容。 */
  @Builder
  private ReattachCard() {
    Column({ space: Space.s2 }) {
      Row() {
        Text('本地 Git 仓库缺失')
          .fontSize(FontSize.body2)
          .fontWeight(Weight.semibold)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      Text('此知识库的笔记完好，但本地没有 .git 目录（应用备份不包含 Git 历史）。' +
        '填写远端地址重新关联后即可继续推送；本地笔记文件不会被修改。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Column({ space: Space.s1 }) {
        Text('远端仓库地址')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        TextInput({ placeholder: 'https://example.com/user/repo.git', text: this.reattachUrl })
          .fontSize(FontSize.body3)
          .enabled(!this.busy)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s3, right: Space.s3 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .accessibilityText('远端仓库地址')
          .onChange((value: string): void => { this.reattachUrl = value; })
          .onSubmit((): void => { void this.runReattach(); })
      }
      .width('100%')
      Column({ space: Space.s2 }) {
        this.CredentialEditor()
      }
      .width('100%')
      if (this.reattachError.length > 0) {
        Text(this.reattachError)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.danger'))
          .width('100%')
          .accessibilityText(this.reattachError)
      }
      if (this.busy) {
        Text(this.progressText)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .accessibilityText('重新关联进度：' + this.progressText)
      }
      Row() {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '重新关联'), 'primary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.busy && this.reattachUrlIssue().length === 0),
          (): void => { void this.runReattach(); })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .padding({ left: Space.s4, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .borderRadius(Radius.card)
    .border({ width: 1, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /** v2.10：内容分流——缺 .git 只展示重新关联卡片，其余场景维持常规同步内容。 */
  @Builder
  private ContentBody() {
    if (this.missingGit) {
      this.ReattachCard()
    } else {
      this.DialogContent()
    }
  }

  /**
   * v2.56：push 选中态详情——原「本地改动」卡整块搬入（文件清单 + 提交字段 + 无改动空态五分支），
   * 供操作选择器 push 分支渲染，行为与 v2.55 完全一致。
   */
  @Builder
  private PushChangesCard() {
    if (this.statusEntryCount > 0) {
      Column({ space: Space.s2 }) {
        Row() {
          Text('本地改动')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.semibold)
            .fontColor($r('app.color.text_primary'))
          Blank()
          Text(this.statusEntryCount.toString() + ' 个文件 · ' +
            (this.shouldCommitChanges() ? '推送时一并提交' : '本次不会提交'))
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        // v1.87：卡头对齐原型 .sync-block-head（min-height --s12 + 底部分隔线 + 标题 600）。
        .constraintSize({ minHeight: Space.s12 })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .border({ width: { bottom: 1 }, color: $r('app.color.line') })
        Scroll() {
          Column({ space: Space.s1 }) {
            ForEach(this.changes, (change: Git2FileChange): void => {
              this.ChangeRow(change)
            }, (change: Git2FileChange): string => change.path)
          }
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3 })
        }
        .width('100%')
        // v1.79 单屏：不展示 diff，清单自然展开、随整页滚动（不限高）。
        // 宽屏 / 双屏：差异在右栏独立显示，清单维持原限高，不因展开而放高。
        .height(this.singleScreen ? undefined
          : Math.min(Size.touch * 4 + Space.s6, Size.touch * this.changes.length))
        .scrollBar(this.singleScreen ? BarState.Off : BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
        // 2026-11-16 键盘避让配套：宽屏内层清单 SELF_FIRST，滑到头把手势传给外层正文。
        // 单屏整页只用一个 Scroll，内层清单不滚动，无需嵌套滚动。
        .nestedScroll({
          scrollForward: this.singleScreen ? NestedScrollMode.PARENT_FIRST : NestedScrollMode.SELF_FIRST,
          scrollBackward: this.singleScreen ? NestedScrollMode.PARENT_FIRST : NestedScrollMode.SELF_FIRST
        })

        if (this.shouldCommitChanges()) {
          Column({ space: Space.s2 }) {
            Column({ space: Space.s1 }) {
              Text('提交说明')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              TextInput({ placeholder: this.defaultCommitMessage(), text: this.commitMessage })
                .fontSize(FontSize.body3)
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.bg_secondary'))
                .borderRadius(Radius.control)
                .padding({ left: Space.s3, right: Space.s3 })
                .onChange((value: string): void => { this.commitMessage = value; })
                .accessibilityText('提交说明')
            }
            .width('100%')
            Column({ space: Space.s1 }) {
              Text('提交者名称 · 必填')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              TextInput({ placeholder: '用于本次提交的署名', text: this.authorName })
                .fontSize(FontSize.body3)
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.bg_secondary'))
                .borderRadius(Radius.control)
                .padding({ left: Space.s3, right: Space.s3 })
                .onChange((value: string): void => { this.authorName = value; })
                .accessibilityText('提交者名称，必填')
            }
            .width('100%')
            Column({ space: Space.s1 }) {
              Text('提交者邮箱 · 必填')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              TextInput({ placeholder: '用于本次提交的署名', text: this.authorEmail })
                .fontSize(FontSize.body3)
                .fontColor($r('app.color.text_primary'))
                .backgroundColor($r('app.color.bg_secondary'))
                .borderRadius(Radius.control)
                .padding({ left: Space.s3, right: Space.s3 })
                .onChange((value: string): void => { this.authorEmail = value; })
                .accessibilityText('提交者邮箱，必填')
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: Space.s3, right: Space.s3, bottom: Space.s4 })
        } else {
          Text('本次只推送已创建的本地提交；这些未提交改动会保留。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .padding({ left: Space.s3, right: Space.s3, bottom: Space.s4 })
        }
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
      .padding({ bottom: Space.s2 })
    } else if (this.remoteBranchMissing) {
      Text('已确认远端尚无该分支；可以首次推送当前提交。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    } else if (this.trackingKnown && this.aheadCount > 0) {
      Text('将推送 ' + this.aheadCount.toString() + ' 个已提交的更新')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    } else if (this.localCommitPending) {
      Text('本地提交仍待远端确认；可重试，或先检查远端状态。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    } else if (!this.trackingKnown) {
      Text('待推送数量未知 · ' + this.statusEntryCount.toString() +
        ' 个未提交改动；联网检查后才能确认远端状态。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    } else {
      Text('本地没有待推送的内容；远端状态以联网检查为准。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
  }

  @Builder
  private DialogContent() {
    // v1.87：卡片间距对齐原型 .sync-block 的 margin-bottom --s4。
    Column({ space: Space.s4 }) {
      // v2.56：「推送概览」更名「仓库状态」（卡体三状态行与令牌区零改动）。
      Column({ space: Space.s1 }) {
        Row() {
          Text('仓库状态')
            .fontSize(FontSize.body2)
            .fontWeight(Weight.semibold)
            .fontColor($r('app.color.text_primary'))
          Blank()
          Text('上次推送：' + this.formatLastPush())
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        // v1.87：卡头对齐原型 .sync-block-head（min-height --s12 + 底部分隔线 + 标题 600）。
        .constraintSize({ minHeight: Space.s12 })
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2, bottom: Space.s2 })
        .border({ width: { bottom: 1 }, color: $r('app.color.line') })
        // v1.87：状态行包进原型 .sync-block-body>.sync-card（--nav 底 + --small-r 圆角内卡）。
        Column() {
          Column() {
            this.StatusRow('远端', this.remoteLabel, this.transportLabel + ' · ' +
              (this.hasStoredToken ? '令牌已保存在本机' : '令牌未保存'))
            Divider().color($r('app.color.line'))
            this.StatusRow('推送分支', this.pushBranch,
              (this.pushBranch === 'xt2' ? '默认分支' : '自定义分支') + '；在电脑上合并到 ' +
              this.trackingTargetLabel())
            Divider().color($r('app.color.line'))
            this.StatusRow('待推送', this.waitingStatusText(),
              this.singleScreen ? '上报的本地改动' : '点文件在右侧核对正文')
          }
          .width('100%')
          .backgroundColor($r('app.color.bg_navigation'))
          .borderRadius(Radius.control)
          Column() {
            this.CredentialEditor()
          }
          .width('100%')
          .padding({ top: Space.s2 })
        }
        .width('100%')
        // v1.87：卡体对齐原型 .sync-block-body（padding --s2/--s3/--s3）。
        .padding({ left: Space.s3, right: Space.s3, top: Space.s2, bottom: Space.s3 })
      }
      .width('100%')
      .borderRadius(Radius.card)
      .border({ width: 1, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))

      if (this.branchEditing) {
        this.BranchEditor()
      }

      // v2.56：操作优先——仓库状态之后先选操作，下方只展示该操作的详情（原型 v2.54 信息架构）。
      this.OperationSelector()
      if (this.effectiveOp() === 'pull') {
        this.PullDetailCard()
      } else if (this.effectiveOp() === 'discard') {
        this.DiscardDetailCard()
      } else {
        this.PushChangesCard()
      }

      if (!this.remoteBranchMissing && this.behindCount > 0) {
        Text('远端 ' + this.pushBranch + ' 已前进 ' + this.behindCount.toString() +
          ' 个提交；推送会被拒绝，请在电脑上处理。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.danger'))
          .width('100%')
      }
      if (this.statusMessage.length > 0) {
        Text(this.statusMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .accessibilityText(this.statusMessage)
      }
      if (this.busy && this.currentStep >= 0) {
        this.ProgressSteps()
      }
      if (this.busy) {
        Text(this.progressText)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .accessibilityText('同步进度：' + this.progressText)
      }
      this.ResultPanel()
      if (!this.busy && this.result === 'none' && !this.trackingKnown && this.statusReady) {
        Text('检查远端状态')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.brand'))
          .padding({ top: Space.s1, bottom: Space.s1 })
          .onClick((): void => { void this.refreshRemoteStatus(); })
      }
    }
    .width('100%')
    .accessibilityGroup(true)
  }

  @Builder
  private DialogFooter() {
    Column({ space: Space.s2 }) {
      // v1.77：主按钮禁用必须给出原因，否则灰色按钮看起来像页面坏了。
      // v2.56：缺提交者原因只属于 push 操作，pull/discard 选中态不误显。
      if (this.effectiveOp() === 'push' && this.shouldCommitChanges() && !this.busy && this.result === 'none' &&
        (this.authorName.trim().length === 0 || this.authorEmail.trim().length === 0)) {
        Text('填写提交者名称与邮箱后可提交并推送')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
      Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => this.footerSecondaryLabel()), 'secondary',
        this.singleScreen, UIUtils.makeBinding<boolean>(() => this.footerSecondaryEnabled()),
        (): void => { this.onFooterSecondaryAction(); })
      if (this.result === 'success') {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '完成'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.dismiss();
        })
      } else if (this.result !== 'none') {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.retryActionLabel()), 'primary', this.singleScreen,
          UIUtils.makeBinding<boolean>(() => this.retryActionEnabled()), (): void => {
            this.retryFailedOperation();
          })
      } else {
        // v2.56：页脚主按钮文案 / 颜色 / 启用 / 点击全部跟随选中操作（push / pull / discard）。
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.primaryActionLabel()),
          this.primaryActionTone(), this.singleScreen,
          UIUtils.makeBinding<boolean>(() => this.primaryActionEnabledForOp()),
          (): void => { this.runPrimaryActionForOp(); })
      }
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
    }
    .width('100%')
  }

  build() {
    // v1.76 全屏页：顶栏返回由 Index Appbar 统一提供（与设置页同范式）；
    // 组件负责副标题 + 主体（左状态/清单 + 右逐行差异）+ 底部操作栏。
    Column() {
      Text(this.vaultId + ' · 推送到 ' + this.pushBranch)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: Space.s4, right: Space.s4, top: Space.s2 })

      // 主体：单屏简化版（v1.79）——只有一个整页滚动的清单 + 提交流程，不展示逐行差异；
      // 宽屏 / 双屏保持左右分栏 + 右栏铺满 diff（v1.78）。
      if (this.singleScreen) {
        Scroll(this.contentScroller) { this.ContentBody() }
          .width('100%')
          .layoutWeight(1)
          // v1.87：单屏对齐原型 phone 下 .sync-side 的 padding --s4 画布内缩。
          .padding(Space.s4)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
      } else {
        Row() {
          Scroll(this.contentScroller) { this.ContentBody() }
            // v1.87：左栏固定宽对齐原型 .sync-side（calc(--nav-width * 1.65) = 396）。
            .width(Size.syncSideW)
            .height('100%')
            .padding(Space.s4)
            .border({ width: { right: 1 }, color: $r('app.color.line') })
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
          this.DiffPane()
        }
        .width('100%')
        .layoutWeight(1)
      }

      Column() {
        this.DialogFooter()
      }
      .width('100%')
      // v1.87：页脚对齐原型 .sync-page-foot（--paper 底 + 上细线 + padding --s3/--s5）。
      .padding({ left: Space.s5, right: Space.s5, top: Space.s3, bottom: Space.s3 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
      .backgroundColor($r('app.color.bg_card'))
    }
    .width('100%')
    .height('100%')
    // v1.87：画布对齐原型 .sync-page 的 --nav（bg_navigation），内容全部落在白卡上。
    .backgroundColor($r('app.color.bg_navigation'))
    .onKeyEvent((event: KeyEvent): void => {
      if (event.keyCode === KeyCode.KEYCODE_ESCAPE && event.type === KeyType.Down) {
        this.dismiss();
      }
    })
  }
}
