/**
 * VaultMigrationService.ets —— 库迁移设备执行层（v2.51 · 51.1）
 *
 * 分工（与 CloudSyncDevice / ApplicationBackupService 同一条分界线）：
 *   - model/VaultMigration.ets：零 import 纯逻辑（阶段状态机 / journal / 终检 / 复制引擎
 *     的 fs 端口协议），Node vm 用假 fs 可测；
 *   - 本文件：全仓唯一把 @ohos.file.fs / @ohos.file.fileuri 接进 MigrationFsPort 的
 *     转译点（api_notes T9：设备层显式 implements），外加迁移服务的编排——
 *     journal 落盘（AtomicFile，硬约束 15）、步骤执行（每步一落盘，崩溃点即恢复点）、
 *     注册表 commit（VaultRegistry.flipVaultRootKind）、manifest 落盘（复用 CloudSyncService）、
 *     to-local 缓存取回（collect + prepareCloudReadBatch，AN2/AN3）与启动 sweep。
 *
 * 铁律：
 * - 硬约束 14：源 / 目标路径只从 VaultPathResolver 取（vaultDir / cloudVaultDir），
 *   journal 路径只从 resolver.migrationJournalFile 取，本层不拼沙箱路径。
 * - 硬约束 16：hilog 与进度回调只携带计数 / 阶段，绝不携带文件名 / 路径 / 内容；
 *   journal 字段集封闭在 VaultMigration（五字段）。
 * - D7：copying 取消抛 MigrationCancelledError 上抛，源未动；
 *   放弃（abandon）只对 pre-commit 合法——删目标半成品 + journal，源零损失。
 * - D8：to-local 的删云目录在 committed 之后、tombstone 之前，顺序由纯逻辑
 *   remainingMigrationSteps 给出，本层只按序执行、不重排。
 */
import { common } from '@kit.AbilityKit';
import fileIo from '@ohos.file.fs';
import fileUri from '@ohos.file.fileuri';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { atomicWriteText } from '../common/AtomicWrite';
import { VaultEntry } from './Vault';
import { VaultRegistry } from './VaultRegistry';
import { VaultPathResolver } from './VaultPathResolver';
import { CloudSyncService } from './CloudSyncService';
import { CLOUD_ROOT_KIND } from './CloudFeature';
import {
  MigrationJournal, MigrationTreeStats, MigrationSweepPlan, MigrationFsPort, MigrationStatLike,
  MigrationCopyHooks, MigrationCancelledError,
  newMigrationJournal, parseMigrationJournal, stringifyMigrationJournal, planMigrationSweep,
  journalAfterStep, remainingMigrationSteps, measureMigrationTree, copyMigrationTree,
  removeMigrationTree, collectMigrationCacheFiles, migrationTargetConflicted, compareMigrationTrees,
  isMigrationDirection,
  MIGRATION_TO_CLOUD, MIGRATION_TO_LOCAL, MIGRATION_PHASE_COPYING,
  MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
  MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_TOMBSTONE_MANIFEST,
  MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH, MIGRATION_STAGE_PRE_COMMIT
} from './VaultMigration';

const MIG_DOMAIN: number = 0x0001;
const MIG_TAG: string = 'VaultMigration';

/* ------------------------------------------------------------------------- */
/* 设备 fs 端口（全仓唯一把 fileIo 接进 MigrationFsPort 的转译点）               */
/* ------------------------------------------------------------------------- */

/** fileIo.Stat → MigrationStatLike（mtime 秒原样透传，location 位掩码原样透传）。 */
class DeviceMigrationStat implements MigrationStatLike {
  private readonly raw: fileIo.Stat;

  constructor(raw: fileIo.Stat) {
    this.raw = raw;
  }

  isDirectory(): boolean {
    return this.raw.isDirectory();
  }

  get size(): number {
    return this.raw.size;
  }

  get mtimeSec(): number {
    return this.raw.mtime;
  }

  get locationMask(): number {
    return this.raw.location;
  }
}

/** @ohos.file.fs → MigrationFsPort（api_notes T9：显式 implements，不靠结构兼容）。 */
export class DeviceMigrationFs implements MigrationFsPort {
  accessSync(absPath: string): boolean {
    try {
      return fileIo.accessSync(absPath);
    } catch (error) {
      return false;
    }
  }

  mkdirSync(absPath: string, recursive: boolean): void {
    fileIo.mkdirSync(absPath, recursive);
  }

  listFileSync(absDir: string): string[] {
    return fileIo.listFileSync(absDir);
  }

  statSync(absPath: string): MigrationStatLike {
    return new DeviceMigrationStat(fileIo.statSync(absPath));
  }

  copyFileSync(src: string, dest: string): void {
    // copyFile 默认覆盖同名目标（mode 0）：重试 = 覆盖重拷，幂等由纯逻辑层保证。
    fileIo.copyFileSync(src, dest);
  }

  utimesSync(absPath: string, mtimeMs: number): void {
    fileIo.utimes(absPath, mtimeMs);
  }

  unlinkSync(absPath: string): void {
    fileIo.unlinkSync(absPath);
  }

  rmdirSync(absDir: string): void {
    fileIo.rmdirSync(absDir);
  }
}

/* ------------------------------------------------------------------------- */
/* 运行钩子与结果（只含计数 / 阶段，硬约束 16）                                 */
/* ------------------------------------------------------------------------- */

/** 迁移运行钩子：进度只携带阶段与计数，绝不携带文件名 / 路径 / 内容。 */
export interface MigrationRunHooks {
  /** copying 进度（已复制文件数 / 源树文件总数 / 已复制字节）。 */
  onProgress?: (phase: string, copiedFiles: number, totalFiles: number, copiedBytes: number) => void;
  /** to-local 缓存取回批次进度（已完成批数 / 总批数，AN2）。 */
  onFetchProgress?: (doneBatches: number, totalBatches: number) => void;
  /** copying 阶段取消探针（D7：返回 false 立即中止，源未动）。 */
  shouldContinue?: () => boolean;
}

/** 一次 migrate 的结果；verifyFailed 时 journal 停在 copying，重试 = 覆盖补拷后重新终检。 */
export interface MigrationRunResult {
  completed: boolean;
  cancelled: boolean;
  verifyFailed: boolean;
  /** 运行结束时的 journal 阶段（MIGRATION_PHASE_*）。 */
  finalPhase: string;
}

/* ------------------------------------------------------------------------- */
/* 迁移服务（设备编排层；journal / 步骤 / 推进规则全部来自纯逻辑层）             */
/* ------------------------------------------------------------------------- */

export class VaultMigrationService {
  private readonly resolver: VaultPathResolver;
  private readonly registry: VaultRegistry;
  private readonly cloud: CloudSyncService;
  private readonly fs: MigrationFsPort;

  constructor(context: common.UIAbilityContext, registry: VaultRegistry, cloud: CloudSyncService) {
    this.resolver = new VaultPathResolver(context);
    this.registry = registry;
    this.cloud = cloud;
    this.fs = new DeviceMigrationFs();
  }

  /* ---------------- journal 读写（AtomicFile，硬约束 15） ---------------- */

  /** 读某库的迁移 journal；无文件 / 损坏都返回 null（journal 按可弃处理，D2 兜底先例）。 */
  journalOf(id: string): MigrationJournal | null {
    const vaultKey: string = this.registry.vaultKeyOf(id);
    const path: string = this.resolver.migrationJournalFile(vaultKey);
    if (!this.fs.accessSync(path)) {
      return null;
    }
    try {
      return parseMigrationJournal(fileIo.readTextSync(path));
    } catch (error) {
      return null;
    }
  }

  /** 某 journal 文件是否存在（损坏判定用：文件在 + parse null = 损坏按可弃）。 */
  hasJournalFile(id: string): boolean {
    const vaultKey: string = this.registry.vaultKeyOf(id);
    return this.fs.accessSync(this.resolver.migrationJournalFile(vaultKey));
  }

  /** 某 journal 文件是否存在，按 vaultKey 直查（不查注册表；孤儿清理场景）。 */
  hasJournalFileByKey(vaultKey: string): boolean {
    return this.fs.accessSync(this.resolver.migrationJournalFile(vaultKey));
  }

  private async persistJournal(journal: MigrationJournal): Promise<void> {
    const root: string = this.resolver.migrationsRoot();
    if (!this.fs.accessSync(root)) {
      this.fs.mkdirSync(root, true);
    }
    await atomicWriteText(this.resolver.migrationJournalFile(journal.vaultKey),
      stringifyMigrationJournal(journal), { timeoutMessage: '迁移记录写入超时' });
  }

  private deleteJournalFile(vaultKey: string): void {
    const path: string = this.resolver.migrationJournalFile(vaultKey);
    if (this.fs.accessSync(path)) {
      this.fs.unlinkSync(path);
    }
  }

  /* ---------------- 预检输入（D5 / D6 弹窗量级来自这里） ---------------- */

  /** 源树量级（确认弹窗展示篇数 / 体积；隐藏项跳过口径与复制一致）。 */
  sourceStats(id: string, direction: string): MigrationTreeStats {
    return measureMigrationTree(this.fs, this.sourceRootOf(id, direction));
  }

  /** 目标目录是否已存在且非空（fresh 迁移的冲突预检输入）。 */
  targetOccupied(id: string, direction: string): boolean {
    const targetRoot: string = this.targetRootOf(id, direction);
    if (!this.fs.accessSync(targetRoot)) {
      return false;
    }
    return this.fs.listFileSync(targetRoot).length > 0;
  }

  /** 某库的 sweep 计划（库管理页呈现「继续迁移 / 重试 / 放弃」的判定输入）。 */
  planFor(id: string): MigrationSweepPlan {
    return planMigrationSweep(this.journalOf(id));
  }

  /* ---------------- 主入口 ---------------- */

  /**
   * 迁移一个库（fresh：冲突预检 + 新 journal；同向 journal 存在：续跑，跳过冲突预检）。
   * 方向与库形态的一致性只在 fresh 分支校验——续跑时 rootKind 可能已被 commit 合法翻转。
   */
  async migrate(id: string, direction: string, hooks?: MigrationRunHooks): Promise<MigrationRunResult> {
    if (!isMigrationDirection(direction)) {
      throw new Error('未知的迁移方向');
    }
    const vaultKey: string = this.registry.vaultKeyOf(id);
    const existing: MigrationJournal | null = this.journalOf(id);
    let journal: MigrationJournal;
    if (existing !== null) {
      if (existing.direction !== direction) {
        throw new Error('该库存在另一方向的未完成迁移，请先继续或放弃后再试');
      }
      journal = existing; // 续跑：D4 重试 = 覆盖式补拷后重新终检
    } else {
      this.validateFreshMigration(id, direction);
      if (migrationTargetConflicted(this.fs.accessSync(this.targetRootOf(id, direction)),
        this.targetOccupied(id, direction), false)) {
        throw new Error('目标位置已有同名内容，请先重命名后再迁移');
      }
      journal = newMigrationJournal(direction, vaultKey, Date.now());
      await this.persistJournal(journal);
    }
    return this.runSteps(id, journal, hooks);
  }

  /**
   * 放弃未提交的迁移（D7）：只对 pre-commit 合法（源未动，删目标半成品 + journal 即零损失）；
   * commit 后注册表已翻，放弃 = 破坏既成事实，必须继续完成（post-commit 步骤全部幂等）。
   */
  async abandon(id: string): Promise<void> {
    const vaultKey: string = this.registry.vaultKeyOf(id);
    const journal: MigrationJournal | null = this.journalOf(id);
    if (journal === null) {
      return;
    }
    const plan: MigrationSweepPlan = planMigrationSweep(journal);
    if (plan.stage !== MIGRATION_STAGE_PRE_COMMIT) {
      throw new Error('迁移已提交，不能放弃；请继续完成迁移');
    }
    removeMigrationTree(this.fs, this.targetRootOf(id, journal.direction));
    this.deleteJournalFile(vaultKey);
  }

  /**
   * 启动 / 进库管理时的 sweep（D2）：遍历注册表各库的 journal——
   * 损坏按可弃删文件（journal 只是恢复提示物）；post-commit / completed 自动幂等补完；
   * pre-commit 不自动动任何东西（呈现中断态，重试 / 放弃由用户定，D7）。
   * 返回自动补完的库数（只含 runSteps 成功的；失败留待下次启动重试）。
   */
  async sweepCommitted(): Promise<number> {
    const entries: VaultEntry[] = this.registry.list();
    let completed: number = 0;
    for (let i: number = 0; i < entries.length; i++) {
      const entry: VaultEntry = entries[i];
      const path: string = this.resolver.migrationJournalFile(entry.vaultKey);
      if (!this.fs.accessSync(path)) {
        continue;
      }
      const journal: MigrationJournal | null = this.journalOf(entry.id);
      if (journal === null || journal.vaultKey !== entry.vaultKey) {
        // 损坏 / 与文件名归属不一致：按可弃删文件，不动任何目录
        this.deleteJournalFile(entry.vaultKey);
        continue;
      }
      const plan: MigrationSweepPlan = planMigrationSweep(journal);
      if (!plan.autoComplete) {
        continue;
      }
      try {
        await this.runSteps(entry.id, journal);
        completed += 1;
      } catch (error) {
        // 隐私红线：不携带错误详情（可能含路径）；幂等步骤，下次启动重试
        hilog.warn(MIG_DOMAIN, MIG_TAG, 'migration sweep step failed, will retry on next launch');
      }
    }
    return completed;
  }

  /* ---------------- 内部：路径 / 校验 / 步骤执行 ---------------- */

  /** 源根只从解析器取（硬约束 14）；方向决定 vaultDir 还是 cloudVaultDir。 */
  private sourceRootOf(id: string, direction: string): string {
    return direction === MIGRATION_TO_CLOUD ? this.resolver.vaultDir(id) : this.resolver.cloudVaultDir(id);
  }

  /** 目标根同理；两棵树的拼接规则只有 VaultPathResolver 一份。 */
  private targetRootOf(id: string, direction: string): string {
    return direction === MIGRATION_TO_CLOUD ? this.resolver.cloudVaultDir(id) : this.resolver.vaultDir(id);
  }

  /** fresh 迁移的方向 / 形态一致性校验（D5 门控的设备层兜底；续跑不查——commit 已翻 rootKind）。 */
  private validateFreshMigration(id: string, direction: string): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在，无法迁移');
    }
    const rootKind: string = entry.rootKind !== undefined ? entry.rootKind : 'sandbox';
    if (direction === MIGRATION_TO_CLOUD) {
      if (entry.type !== 'local' || rootKind === 'cloud' || rootKind === 'external') {
        throw new Error('仅本机普通库可迁入云空间');
      }
      return;
    }
    if (rootKind !== CLOUD_ROOT_KIND) {
      throw new Error('仅云空间库可迁回本机');
    }
  }

  private findEntry(id: string): VaultEntry | null {
    const entries: VaultEntry[] = this.registry.list();
    for (let i: number = 0; i < entries.length; i++) {
      if (entries[i].id === id) {
        return entries[i];
      }
    }
    return null;
  }

  /**
   * 按序执行剩余步骤（顺序由 remainingMigrationSteps 给出，本层不重排，D8）。
   * 每步完成即 journalAfterStep 推进 + 落盘（崩溃点即恢复点）；FINISH 例外——
   * 它删的就是 journal 文件本身，删除后不再落盘。
   */
  private async runSteps(id: string, journal: MigrationJournal,
    hooks?: MigrationRunHooks): Promise<MigrationRunResult> {
    const direction: string = journal.direction;
    let current: MigrationJournal = journal;
    const steps: string[] = remainingMigrationSteps(direction, current.phase);
    for (let i: number = 0; i < steps.length; i++) {
      const step: string = steps[i];
      try {
        await this.runStep(id, current, step, hooks);
      } catch (error) {
        if (error instanceof MigrationCancelledError) {
          const cancelledResult: MigrationRunResult = {
            completed: false, cancelled: true, verifyFailed: false, finalPhase: current.phase
          };
          return cancelledResult;
        }
        const err = error as BusinessError;
        throw new Error(err.message);
      }
      current = journalAfterStep(current, step);
      if (step !== MIGRATION_STEP_FINISH) {
        await this.persistJournal(current);
      }
    }
    const doneResult: MigrationRunResult = {
      completed: true, cancelled: false, verifyFailed: false, finalPhase: current.phase
    };
    return doneResult;
  }

  private async runStep(id: string, journal: MigrationJournal, step: string,
    hooks?: MigrationRunHooks): Promise<void> {
    if (step === MIGRATION_STEP_COPY) {
      await this.runCopyStep(id, journal.direction, hooks);
      return;
    }
    if (step === MIGRATION_STEP_VERIFY) {
      this.runVerifyStep(id, journal.direction);
      return;
    }
    if (step === MIGRATION_STEP_COMMIT) {
      // D2 commit 点：注册表翻转持久化（flipVaultRootKind 内含 forgetAccess + persist）
      const targetRootKind: string = journal.direction === MIGRATION_TO_CLOUD ? CLOUD_ROOT_KIND : 'sandbox';
      this.registry.flipVaultRootKind(id, targetRootKind);
      return;
    }
    if (step === MIGRATION_STEP_WRITE_MANIFEST) {
      // 迁移是 recordCloudVault 的首个调用方；显示名 = 库 id（本应用 id 即显示名，FR-010）
      await this.cloud.recordCloudVault(id, id);
      return;
    }
    if (step === MIGRATION_STEP_TOMBSTONE_MANIFEST) {
      await this.cloud.markCloudVaultRemoved(id);
      return;
    }
    if (step === MIGRATION_STEP_DELETE_SOURCE) {
      removeMigrationTree(this.fs, this.sourceRootOf(id, journal.direction));
      return;
    }
    if (step === MIGRATION_STEP_FINISH) {
      this.deleteJournalFile(journal.vaultKey);
      return;
    }
    throw new Error('未知迁移步骤');
  }

  /** copying：to-local 先缓存取回（AN2/AN3），再覆盖式整树复制（进度只含计数）。 */
  private async runCopyStep(id: string, direction: string, hooks?: MigrationRunHooks): Promise<void> {
    const sourceRoot: string = this.sourceRootOf(id, direction);
    const targetRoot: string = this.targetRootOf(id, direction);
    if (direction === MIGRATION_TO_LOCAL) {
      await this.fetchCloudFilesForCopy(id, hooks);
    }
    const sourceStats: MigrationTreeStats = measureMigrationTree(this.fs, sourceRoot);
    const copyHooks: MigrationCopyHooks = {
      onFileCopied: (copiedFiles: number, copiedBytes: number): void => {
        if (hooks !== undefined && hooks.onProgress !== undefined) {
          hooks.onProgress(MIGRATION_PHASE_COPYING, copiedFiles, sourceStats.fileCount, copiedBytes);
        }
      },
      shouldContinue: (): boolean => {
        return hooks === undefined || hooks.shouldContinue === undefined || hooks.shouldContinue();
      }
    };
    copyMigrationTree(this.fs, sourceRoot, targetRoot, copyHooks);
  }

  /** verifying（D4 终检）：两棵树快照对比，不过即抛错——journal 停在 copying，重试重新终检。 */
  private runVerifyStep(id: string, direction: string): void {
    const sourceStats: MigrationTreeStats = measureMigrationTree(this.fs, this.sourceRootOf(id, direction));
    const targetStats: MigrationTreeStats = measureMigrationTree(this.fs, this.targetRootOf(id, direction));
    const outcome = compareMigrationTrees(sourceStats, targetStats);
    if (!outcome.pass) {
      throw new Error('迁移期间库内容有变化，终检未通过');
    }
  }

  /**
   * to-local 复制前置：扫云树收集 Location=仅云端 的文件（隐藏项跳过同文件树口径），
   * 路径经 fileUri.getUriFromPath 转成 file:// URI 后分批缓存取回（AN2：≤400/批在
   * prepareCloudReadBatch 内分批；AN3：Location=2 不缓存读不到内容）。
   * 已缓存文件重试幂等（Location 已含本地位，不再进收集列表）。
   */
  private async fetchCloudFilesForCopy(id: string, hooks?: MigrationRunHooks): Promise<void> {
    const cloudRoot: string = this.resolver.cloudVaultDir(id);
    const paths: string[] = collectMigrationCacheFiles(this.fs, cloudRoot);
    if (paths.length === 0) {
      return;
    }
    const uris: string[] = [];
    for (let i: number = 0; i < paths.length; i++) {
      uris.push(fileUri.getUriFromPath(paths[i]));
    }
    await this.cloud.prepareCloudReadBatch(uris, (doneBatches: number, totalBatches: number): void => {
      if (hooks !== undefined && hooks.onFetchProgress !== undefined) {
        hooks.onFetchProgress(doneBatches, totalBatches);
      }
    });
  }
}
