/**
 * VaultMigration.ets —— 库迁移纯逻辑（v2.51 · 51.1）
 *
 * 「把本机库设置成云同步」= 把库根从 filesDir/vaults/<id> 搬到
 * cloudFileDir/vaults/<id> 并把注册表 rootKind 翻成 'cloud'；反向同理
 * （需求文档 D1 / D8）。本文件只放设备无关的判定与计划：
 *   - 阶段状态机（D2 三段提交 + journal）；
 *   - journal 解析 / 序列化 / sweep 决策（损坏按可弃处理，CloudManifest 兜底先例）；
 *   - 终检 diff（D4：文件数 + 字节数，差异只输出计数）；
 *   - 入口门控与目标冲突预检（D5）。
 * 文件复制 / mtime 回填 / manifest 落盘属设备执行层，不在此处。
 *
 * 零 import、零 @kit、零 UI —— Node vm 可测（装载器剥 import 后单文件可跑，
 * 与 CloudManifest.ets 同款约束，勿在本文件引入任何运行时 import 值）。
 *
 * 铁律：
 * - 硬约束 16：journal 只含 schemaVersion / direction / vaultKey / phase /
 *   startedAt 五字段，绝不写笔记内容、标题、文件名；终检差异只含计数。
 * - D2：copying → verifying → committed（注册表已翻，commit 点）→
 *   manifest-written → done（源已删）；阶段只许向前。
 * - D8 迁回顺序红线：注册表翻回 → 删云目录 → manifest tombstone，
 *   禁止 tombstone 先行（本机发现状态机先读到 tombstone 会误判）。
 */

/** journal schema 版本；parse 侧不认即按损坏丢弃。 */
export const MIGRATION_JOURNAL_SCHEMA_VERSION: number = 1;

/* ---------------- 方向 / 阶段 / 步骤常量 ---------------- */

export const MIGRATION_TO_CLOUD: string = 'to-cloud';
export const MIGRATION_TO_LOCAL: string = 'to-local';

export const MIGRATION_PHASE_COPYING: string = 'copying';
export const MIGRATION_PHASE_VERIFYING: string = 'verifying';
export const MIGRATION_PHASE_COMMITTED: string = 'committed';
export const MIGRATION_PHASE_MANIFEST_WRITTEN: string = 'manifest-written';
export const MIGRATION_PHASE_DONE: string = 'done';

/** 设备层执行步骤 id（remainingMigrationSteps 按序输出）。 */
export const MIGRATION_STEP_COPY: string = 'copy';
export const MIGRATION_STEP_VERIFY: string = 'verify';
export const MIGRATION_STEP_COMMIT: string = 'commit';
export const MIGRATION_STEP_WRITE_MANIFEST: string = 'write-manifest';
export const MIGRATION_STEP_TOMBSTONE_MANIFEST: string = 'tombstone-manifest';
export const MIGRATION_STEP_DELETE_SOURCE: string = 'delete-source';
export const MIGRATION_STEP_FINISH: string = 'finish';

/** sweep 分类（D2）：journal 所处的提交段。 */
export const MIGRATION_STAGE_NONE: string = 'none';
export const MIGRATION_STAGE_PRE_COMMIT: string = 'pre-commit';
export const MIGRATION_STAGE_POST_COMMIT: string = 'post-commit';
export const MIGRATION_STAGE_COMPLETED: string = 'completed';

/** 阶段推进顺序（D2）；索引即序，只许向前。 */
const MIGRATION_PHASE_ORDER: string[] = [
  MIGRATION_PHASE_COPYING,
  MIGRATION_PHASE_VERIFYING,
  MIGRATION_PHASE_COMMITTED,
  MIGRATION_PHASE_MANIFEST_WRITTEN,
  MIGRATION_PHASE_DONE
];

/* ---------------- journal ---------------- */

/**
 * 迁移日志（App 私有，filesDir/migrations/<vaultKey>.json，不进云目录）。
 * 硬约束 16：只含以下五字段，绝不写笔记内容 / 标题 / 文件名。
 */
export interface MigrationJournal {
  schemaVersion: number;
  /** 迁移方向：MIGRATION_TO_CLOUD | MIGRATION_TO_LOCAL。 */
  direction: string;
  /** 稳定库身份（回收站 / 版本历史同款键：id 变 key 不变，仍可定位）。 */
  vaultKey: string;
  /** 当前阶段：MIGRATION_PHASE_*。 */
  phase: string;
  /** 迁移开始时间（ms）。 */
  startedAt: number;
}

/** 新建迁移 journal（起点恒为 copying）。 */
export function newMigrationJournal(direction: string, vaultKey: string,
  startedAt: number): MigrationJournal {
  if (!isMigrationDirection(direction)) {
    throw new Error('VaultMigration: 未知迁移方向: ' + direction);
  }
  if (!isSafeMigrationVaultKey(vaultKey)) {
    throw new Error('VaultMigration: 非法 vaultKey');
  }
  if (typeof startedAt !== 'number') {
    throw new Error('VaultMigration: startedAt 必须是数字');
  }
  const journal: MigrationJournal = {
    schemaVersion: MIGRATION_JOURNAL_SCHEMA_VERSION,
    direction: direction,
    vaultKey: vaultKey,
    phase: MIGRATION_PHASE_COPYING,
    startedAt: startedAt
  };
  return journal;
}

/**
 * 解析 journal 文本。损坏 / 非法输入不抛异常，返回 null 由调用方按可弃处理
 * （对齐 CloudManifest.parseCloudManifest 的损坏兜底先例）：journal 只是恢复
 * 提示物，丢弃最坏结果 = 用户重新发起一次迁移，不值得为它崩溃。
 */
export function parseMigrationJournal(text: string): MigrationJournal | null {
  let raw: Object | null = null;
  try {
    raw = JSON.parse(text) as Object;
  } catch (e) {
    return null;
  }
  if (raw === null || typeof raw !== 'object') {
    return null;
  }
  const candidate: MigrationJournal = raw as MigrationJournal;
  if (candidate.schemaVersion !== MIGRATION_JOURNAL_SCHEMA_VERSION ||
    typeof candidate.direction !== 'string' || !isMigrationDirection(candidate.direction) ||
    typeof candidate.vaultKey !== 'string' || !isSafeMigrationVaultKey(candidate.vaultKey) ||
    typeof candidate.phase !== 'string' || !isMigrationPhase(candidate.phase) ||
    typeof candidate.startedAt !== 'number') {
    return null;
  }
  // 只拷贝已知字段，脏数据里的多余键不带入（硬约束 16：字段集封闭）。
  const cleaned: MigrationJournal = {
    schemaVersion: MIGRATION_JOURNAL_SCHEMA_VERSION,
    direction: candidate.direction,
    vaultKey: candidate.vaultKey,
    phase: candidate.phase,
    startedAt: candidate.startedAt
  };
  return cleaned;
}

/** 序列化为落盘文本（固定字段序，紧凑 JSON）。 */
export function stringifyMigrationJournal(journal: MigrationJournal): string {
  const view: MigrationJournal = {
    schemaVersion: journal.schemaVersion,
    direction: journal.direction,
    vaultKey: journal.vaultKey,
    phase: journal.phase,
    startedAt: journal.startedAt
  };
  return JSON.stringify(view);
}

/**
 * 阶段推进（D2）：只许单步向前（同阶段幂等重写允许），返回推进后的新 journal
 * （原对象不动，落盘由调用方负责）。禁跳步：持久化的阶段链必须完整，sweep 才能
 * 从 journal.phase 精确推断哪些步骤已做。
 */
export function withMigrationPhase(journal: MigrationJournal,
  phase: string): MigrationJournal {
  const fromIndex: number = migrationPhaseIndexOf(journal.phase);
  const toIndex: number = migrationPhaseIndexOf(phase);
  if (fromIndex < 0 || toIndex < 0) {
    throw new Error('VaultMigration: 未知迁移阶段: ' + journal.phase + ' -> ' + phase);
  }
  if (toIndex !== fromIndex && toIndex !== fromIndex + 1) {
    throw new Error('VaultMigration: 阶段只许单步向前（禁回退 / 跳步）: ' +
      journal.phase + ' -> ' + phase);
  }
  const next: MigrationJournal = {
    schemaVersion: journal.schemaVersion,
    direction: journal.direction,
    vaultKey: journal.vaultKey,
    phase: phase,
    startedAt: journal.startedAt
  };
  return next;
}

/** 迁移方向合法性。 */
export function isMigrationDirection(direction: string): boolean {
  return direction === MIGRATION_TO_CLOUD || direction === MIGRATION_TO_LOCAL;
}

/** 迁移阶段合法性。 */
export function isMigrationPhase(phase: string): boolean {
  return migrationPhaseIndexOf(phase) >= 0;
}

function migrationPhaseIndexOf(phase: string): number {
  for (let i: number = 0; i < MIGRATION_PHASE_ORDER.length; i++) {
    if (MIGRATION_PHASE_ORDER[i] === phase) {
      return i;
    }
  }
  return -1;
}

/**
 * vaultKey 段名安全性：字符集对齐 VaultRegistry.isSafeVaultKey
 * （字母数字 + '-' + '_'），防 journal 文件名逃逸 filesDir/migrations/。
 */
export function isSafeMigrationVaultKey(value: string): boolean {
  if (typeof value !== 'string' || value.length === 0) {
    return false;
  }
  for (let i: number = 0; i < value.length; i++) {
    const code: number = value.charCodeAt(i);
    const ch: string = value.charAt(i);
    const alphaNumeric: boolean = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122);
    if (!alphaNumeric && ch !== '-' && ch !== '_') {
      return false;
    }
  }
  return true;
}

/* ---------------- 预检（D5） ---------------- */

/** 入口门控结果：direction='none' 时不出迁移按钮。 */
export interface MigrationEntryAvailability {
  /** MIGRATION_TO_CLOUD | MIGRATION_TO_LOCAL | 'none'。 */
  direction: string;
  /** Git 库指引：'git-downgrade-first'（先走 v2.12 转本地）| 'none'。 */
  guide: string;
}

/**
 * 迁移入口门控（D5）：
 * - to-cloud：本机库（rootKind='sandbox' && type='local'）且特性开关开、云状态就绪；
 * - to-local：云库（rootKind='cloud'），同门控；
 * - Git 库不直迁（指引先转本地）；外部目录库不迁；
 * - 特性关 / 云未就绪一律不可见（38.6 探针未过前的零额外暴露面）。
 */
export function migrationEntryAvailability(rootKind: string, vaultType: string,
  featureEnabled: boolean, cloudStateReady: boolean): MigrationEntryAvailability {
  if (!featureEnabled || !cloudStateReady) {
    const hidden: MigrationEntryAvailability = { direction: 'none', guide: 'none' };
    return hidden;
  }
  const kind: string = rootKind.length > 0 ? rootKind : 'sandbox';
  if (kind === 'cloud') {
    const toLocal: MigrationEntryAvailability = { direction: MIGRATION_TO_LOCAL, guide: 'none' };
    return toLocal;
  }
  if (kind === 'external') {
    const notSupported: MigrationEntryAvailability = { direction: 'none', guide: 'none' };
    return notSupported;
  }
  if (vaultType === 'git') {
    const guided: MigrationEntryAvailability = { direction: 'none', guide: 'git-downgrade-first' };
    return guided;
  }
  if (vaultType === 'local') {
    const toCloud: MigrationEntryAvailability = { direction: MIGRATION_TO_CLOUD, guide: 'none' };
    return toCloud;
  }
  const fallback: MigrationEntryAvailability = { direction: 'none', guide: 'none' };
  return fallback;
}

/**
 * 目标冲突预检（D5）：目标目录已存在且非空、又没有本库 journal 时中止
 * （提示先改名）。有 journal 说明是本库未竟迁移的续跑，覆盖式重拷幂等。
 */
export function migrationTargetConflicted(targetExists: boolean, targetNonEmpty: boolean,
  hasJournal: boolean): boolean {
  return targetExists && targetNonEmpty && !hasJournal;
}

/* ---------------- 终检（D4） ---------------- */

/** 一次树扫描的量级统计（measureTree 设备侧先例）。 */
export interface MigrationTreeStats {
  fileCount: number;
  totalBytes: number;
}

/** 终检结果：差异只含计数（硬约束 16），不进日志。 */
export interface MigrationVerifyOutcome {
  pass: boolean;
  fileCountDiff: number;
  bytesDiff: number;
}

/**
 * 提交前终检（D4）：源树与目标树的文件数 + 总字节数一致才允许 commit。
 * 不一致 → 调用方中止并提示「迁移期间库有变化，请重试」。
 */
export function compareMigrationTrees(source: MigrationTreeStats,
  target: MigrationTreeStats): MigrationVerifyOutcome {
  const fileCountDiff: number = target.fileCount - source.fileCount;
  const bytesDiff: number = target.totalBytes - source.totalBytes;
  const outcome: MigrationVerifyOutcome = {
    pass: fileCountDiff === 0 && bytesDiff === 0,
    fileCountDiff: fileCountDiff,
    bytesDiff: bytesDiff
  };
  return outcome;
}

/* ---------------- 续跑 / sweep 计划（D2 / D8） ---------------- */

/**
 * 从当前阶段起还剩哪些执行步骤（设备层按序执行，重试 = 从头覆盖式重跑同列表）。
 * D8 顺序红线体现在 to-local 的 committed 之后：delete-source（删云目录）先于
 * tombstone-manifest；to-cloud 则是 write-manifest 先于 delete-source（源删除放最后，
 * manifest 缺写由启动 sweep 补）。
 */
export function remainingMigrationSteps(direction: string, phase: string): string[] {
  if (!isMigrationDirection(direction) || !isMigrationPhase(phase)) {
    throw new Error('VaultMigration: 非法迁移方向或阶段: ' + direction + '/' + phase);
  }
  if (direction === MIGRATION_TO_CLOUD) {
    if (phase === MIGRATION_PHASE_COPYING) {
      return [MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
        MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH];
    }
    if (phase === MIGRATION_PHASE_VERIFYING) {
      return [MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
        MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH];
    }
    if (phase === MIGRATION_PHASE_COMMITTED) {
      return [MIGRATION_STEP_WRITE_MANIFEST, MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH];
    }
    if (phase === MIGRATION_PHASE_MANIFEST_WRITTEN) {
      return [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_FINISH];
    }
    return [MIGRATION_STEP_FINISH];
  }
  if (phase === MIGRATION_PHASE_COPYING) {
    return [MIGRATION_STEP_COPY, MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
      MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH];
  }
  if (phase === MIGRATION_PHASE_VERIFYING) {
    return [MIGRATION_STEP_VERIFY, MIGRATION_STEP_COMMIT,
      MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH];
  }
  if (phase === MIGRATION_PHASE_COMMITTED) {
    return [MIGRATION_STEP_DELETE_SOURCE, MIGRATION_STEP_TOMBSTONE_MANIFEST, MIGRATION_STEP_FINISH];
  }
  if (phase === MIGRATION_PHASE_MANIFEST_WRITTEN) {
    return [MIGRATION_STEP_FINISH];
  }
  return [MIGRATION_STEP_FINISH];
}

/** 启动 / 进库管理时的 sweep 计划（D2：幂等补完未竟阶段）。 */
export interface MigrationSweepPlan {
  /** MIGRATION_STAGE_*。 */
  stage: string;
  /** post-commit / completed：sweep 自动补完剩余步骤（每步幂等，重复执行无副作用）。 */
  autoComplete: boolean;
  /** autoComplete 时待执行步骤；pre-commit 为空（呈现中断态，重试 / 放弃由用户定，D7）。 */
  steps: string[];
}

/**
 * 把一份 journal 翻成 sweep 计划：
 * - 无 journal / 字段非法 → none；
 * - commit 前（copying / verifying）→ pre-commit：源未动、目标半成品可弃，
 *   不自动动任何东西，交给库管理页呈现「重试 / 放弃」；
 * - commit 后（committed / manifest-written）→ post-commit：按
 *   remainingMigrationSteps 幂等补完（补写 manifest / 删源目录）；
 * - done → completed：只剩清 journal。
 */
export function planMigrationSweep(journal: MigrationJournal | null): MigrationSweepPlan {
  if (journal === null || !isMigrationPhase(journal.phase)) {
    const none: MigrationSweepPlan = { stage: MIGRATION_STAGE_NONE, autoComplete: false, steps: [] };
    return none;
  }
  if (journal.phase === MIGRATION_PHASE_DONE) {
    const completed: MigrationSweepPlan = {
      stage: MIGRATION_STAGE_COMPLETED, autoComplete: true, steps: [MIGRATION_STEP_FINISH]
    };
    return completed;
  }
  const phaseIndex: number = migrationPhaseIndexOf(journal.phase);
  const commitIndex: number = migrationPhaseIndexOf(MIGRATION_PHASE_COMMITTED);
  if (phaseIndex >= commitIndex) {
    const postCommit: MigrationSweepPlan = {
      stage: MIGRATION_STAGE_POST_COMMIT,
      autoComplete: true,
      steps: remainingMigrationSteps(journal.direction, journal.phase)
    };
    return postCommit;
  }
  const preCommit: MigrationSweepPlan = {
    stage: MIGRATION_STAGE_PRE_COMMIT, autoComplete: false, steps: []
  };
  return preCommit;
}

/* ================================================================
 * 复制引擎（fs 端口，Node 假 fs 可测；真机端口在设备层）
 * ================================================================ */

/**
 * 迁移复制引擎的最小文件系统端口。真机由设备层（VaultMigrationService）用
 * @ohos.file.fs 实现；Node 测试注入内存假 fs。接口类型不进系统类型（api_notes T9）。
 */
export interface MigrationFsPort {
  accessSync(absPath: string): boolean;
  mkdirSync(absPath: string, recursive: boolean): void;
  /** 返回子项名（不含路径），与 fileIo.listFileSync 口径一致。 */
  listFileSync(absDir: string): string[];
  statSync(absPath: string): MigrationStatLike;
  copyFileSync(src: string, dest: string): void;
  utimesSync(absPath: string, mtimeMs: number): void;
  unlinkSync(absPath: string): void;
  rmdirSync(absDir: string): void;
}

/** stat 摘要：fileIo.Stat 的 {size, mtime(秒), location(位掩码), isDirectory} 投影。 */
export interface MigrationStatLike {
  isDirectory(): boolean;
  /** 字节数。 */
  size: number;
  /** 源 mtime，秒（fileIo.Stat.mtime；fs.utimes 收毫秒，回填时 ×1000）。 */
  mtimeSec: number;
  /** LocationType 位掩码：1=LOCAL（1<<0），2=CLOUD（1<<1），可叠加。 */
  locationMask: number;
}

/** copying 阶段用户取消（D7）：源未动；目标半成品去留由调用方决定（放弃 = 删半成品 + journal）。 */
export class MigrationCancelledError extends Error {
}

/** 复制引擎钩子（只含计数，硬约束 16：回调绝不携带文件名 / 路径 / 内容）。 */
export interface MigrationCopyHooks {
  /** 每复制完一个文件回调一次（累计口径）。 */
  onFileCopied?: (copiedFiles: number, copiedBytes: number) => void;
  /** copying 阶段取消探针（D7：返回 false 立即中止，抛 MigrationCancelledError）。 */
  shouldContinue?: () => boolean;
}

/** 隐藏项口径与文件树一致：段名以点开头即跳过（.git / .trash 不会出现在沙箱库根——回收站在库外）。 */
export function migrationSegmentHidden(name: string): boolean {
  return name.startsWith('.');
}

/** 递归统计一棵树（文件数 + 总字节数，隐藏项跳过）；根不存在抛错。 */
export function measureMigrationTree(fs: MigrationFsPort, rootDir: string): MigrationTreeStats {
  if (!fs.accessSync(rootDir)) {
    throw new Error('VaultMigration: 待统计目录不存在');
  }
  const stats: MigrationTreeStats = { fileCount: 0, totalBytes: 0 };
  measureMigrationDir(fs, rootDir, stats);
  return stats;
}

function measureMigrationDir(fs: MigrationFsPort, dir: string, stats: MigrationTreeStats): void {
  const names: string[] = sortedMigrationChildNames(fs, dir);
  for (let i: number = 0; i < names.length; i++) {
    const name: string = names[i];
    if (migrationSegmentHidden(name)) {
      continue;
    }
    const path: string = joinMigrationPath(dir, name);
    const stat: MigrationStatLike = fs.statSync(path);
    if (stat.isDirectory()) {
      measureMigrationDir(fs, path, stats);
      continue;
    }
    stats.fileCount += 1;
    stats.totalBytes += stat.size;
  }
}

/**
 * 递归覆盖式复制整棵树（幂等：copyFile 默认覆盖同名目标，重试 = 覆盖重拷）。
 * 逐文件三步（需求 51.1）：copyFile → 源/目标 stat 长度比对（不一致抛错，D4 防线前置）
 * → utimes 回填（源 stat.mtimeSec × 1000，fs.utimes 收毫秒；目录 mtime 不追，D3）。
 * 返回目标树统计（与 measureMigrationTree 同口径，可直接喂终检）。
 */
export function copyMigrationTree(fs: MigrationFsPort, srcRoot: string, destRoot: string,
  hooks?: MigrationCopyHooks): MigrationTreeStats {
  if (!fs.accessSync(srcRoot)) {
    throw new Error('VaultMigration: 迁移源目录不存在');
  }
  const stats: MigrationTreeStats = { fileCount: 0, totalBytes: 0 };
  copyMigrationDir(fs, srcRoot, destRoot, stats, hooks);
  return stats;
}

function copyMigrationDir(fs: MigrationFsPort, srcDir: string, destDir: string,
  stats: MigrationTreeStats, hooks?: MigrationCopyHooks): void {
  fs.mkdirSync(destDir, true);
  const names: string[] = sortedMigrationChildNames(fs, srcDir);
  for (let i: number = 0; i < names.length; i++) {
    const name: string = names[i];
    if (migrationSegmentHidden(name)) {
      continue; // 隐藏项口径与文件树一致
    }
    const srcPath: string = joinMigrationPath(srcDir, name);
    const destPath: string = joinMigrationPath(destDir, name);
    const srcStat: MigrationStatLike = fs.statSync(srcPath);
    if (srcStat.isDirectory()) {
      copyMigrationDir(fs, srcPath, destPath, stats, hooks);
      continue;
    }
    if (hooks !== undefined && hooks.shouldContinue !== undefined && !hooks.shouldContinue()) {
      throw new MigrationCancelledError('VaultMigration: copying 阶段取消');
    }
    fs.copyFileSync(srcPath, destPath);
    const destStat: MigrationStatLike = fs.statSync(destPath);
    if (destStat.size !== srcStat.size) {
      throw new Error('VaultMigration: 复制后目标长度与源不一致');
    }
    // D3 mtime 回填：不回填则热力图 / 连写 / 累计天数全部塌缩到迁移当天
    fs.utimesSync(destPath, srcStat.mtimeSec * 1000);
    stats.fileCount += 1;
    stats.totalBytes += destStat.size;
    if (hooks !== undefined && hooks.onFileCopied !== undefined) {
      hooks.onFileCopied(stats.fileCount, stats.totalBytes);
    }
  }
}

/**
 * 整树删除（放弃半成品 / to-cloud 成功后删源 / to-local 删云目录共用）。
 * 幂等：根不存在即已完成。不跳隐藏项——删除的是整棵目录本身，删就是删干净。
 */
export function removeMigrationTree(fs: MigrationFsPort, rootDir: string): void {
  if (!fs.accessSync(rootDir)) {
    return;
  }
  removeMigrationDir(fs, rootDir);
}

function removeMigrationDir(fs: MigrationFsPort, dir: string): void {
  const names: string[] = fs.listFileSync(dir);
  for (let i: number = 0; i < names.length; i++) {
    const path: string = joinMigrationPath(dir, names[i]);
    const stat: MigrationStatLike = fs.statSync(path);
    if (stat.isDirectory()) {
      removeMigrationDir(fs, path);
    } else {
      fs.unlinkSync(path);
    }
  }
  fs.rmdirSync(dir);
}

/* ---------------- to-local 缓存取回计划（AN2 / AN3） ---------------- */

/** LocationType 位掩码值（与 CloudSyncState.CLOUD_LOCATION_*_BIT 同款；本文件零 import 故本地声明）。 */
export const MIGRATION_LOCATION_LOCAL_BIT: number = 1; // LocationType.LOCAL = 1 << 0
export const MIGRATION_LOCATION_CLOUD_BIT: number = 2; // LocationType.CLOUD = 1 << 1

/** 仅云端（无本地实体）→ 读前必须缓存取回（AN3；口径同 cloudFileNeedsCache：按位与，不线性相等）。 */
export function migrationFileNeedsCache(locationMask: number): boolean {
  return (locationMask & MIGRATION_LOCATION_CLOUD_BIT) !== 0 &&
    (locationMask & MIGRATION_LOCATION_LOCAL_BIT) === 0;
}

/** 扫描云树，收集读前需缓存取回的文件绝对路径（to-local 迁回前置；隐藏项跳过同文件树口径）。 */
export function collectMigrationCacheFiles(fs: MigrationFsPort, rootDir: string): string[] {
  if (!fs.accessSync(rootDir)) {
    return [];
  }
  const files: string[] = [];
  collectMigrationCacheDir(fs, rootDir, files);
  return files;
}

function collectMigrationCacheDir(fs: MigrationFsPort, dir: string, out: string[]): void {
  const names: string[] = sortedMigrationChildNames(fs, dir);
  for (let i: number = 0; i < names.length; i++) {
    const name: string = names[i];
    if (migrationSegmentHidden(name)) {
      continue;
    }
    const path: string = joinMigrationPath(dir, name);
    const stat: MigrationStatLike = fs.statSync(path);
    if (stat.isDirectory()) {
      collectMigrationCacheDir(fs, path, out);
      continue;
    }
    if (migrationFileNeedsCache(stat.locationMask)) {
      out.push(path);
    }
  }
}

/** CloudFileCache.startBatch 单批 URI 上限（AN2：超限抛 22400004）。 */
export const MIGRATION_CACHE_BATCH_MAX: number = 400;

/** 按 ≤maxPerBatch 分批（maxPerBatch 非正抛错；空输入返回空批列表）。 */
export function planCacheBatches(files: string[], maxPerBatch: number): string[][] {
  if (maxPerBatch <= 0) {
    throw new Error('VaultMigration: 单批上限必须为正数');
  }
  const batches: string[][] = [];
  let index: number = 0;
  while (index < files.length) {
    const end: number = index + maxPerBatch < files.length ? index + maxPerBatch : files.length;
    const batch: string[] = [];
    for (let j: number = index; j < end; j++) {
      batch.push(files[j]);
    }
    batches.push(batch);
    index = end;
  }
  return batches;
}

/* ---------------- 步骤完成后的阶段推进（设备层每步一落盘） ---------------- */

/**
 * 步骤完成后的 journal 阶段推进（崩溃点即恢复点）：
 * - COPY 不推进：copying → verifying 要等终检过——D4 重试 = 增量补拷后重新终检，
 *   verify 未过的重试必须能重新覆盖拷贝，故源 / 目标一致性确认前 journal 停在 copying；
 * - VERIFY（过）→ verifying；COMMIT → committed（D2 commit 点）；
 * - WRITE_MANIFEST / TOMBSTONE_MANIFEST → manifest-written；
 * - DELETE_SOURCE：to-cloud → done（源删除是最后一步内容操作）；to-local 不推进
 *   （D8：删云目录在 committed 与 tombstone 之间，tombstone 未写不算 manifest-written）；
 * - FINISH → done（to-cloud 已是 done，同阶段幂等；to-local 从 manifest-written 收尾）。
 */
export function journalAfterStep(journal: MigrationJournal, step: string): MigrationJournal {
  if (step === MIGRATION_STEP_COPY) {
    return journal;
  }
  if (step === MIGRATION_STEP_VERIFY) {
    return withMigrationPhase(journal, MIGRATION_PHASE_VERIFYING);
  }
  if (step === MIGRATION_STEP_COMMIT) {
    return withMigrationPhase(journal, MIGRATION_PHASE_COMMITTED);
  }
  if (step === MIGRATION_STEP_WRITE_MANIFEST || step === MIGRATION_STEP_TOMBSTONE_MANIFEST) {
    return withMigrationPhase(journal, MIGRATION_PHASE_MANIFEST_WRITTEN);
  }
  if (step === MIGRATION_STEP_DELETE_SOURCE && journal.direction === MIGRATION_TO_CLOUD) {
    return withMigrationPhase(journal, MIGRATION_PHASE_DONE);
  }
  if (step === MIGRATION_STEP_FINISH) {
    return withMigrationPhase(journal, MIGRATION_PHASE_DONE);
  }
  return journal; // to-local 的 DELETE_SOURCE：tombstone 未写，停在 committed
}

function sortedMigrationChildNames(fs: MigrationFsPort, dir: string): string[] {
  const names: string[] = fs.listFileSync(dir);
  names.sort();
  return names;
}

function joinMigrationPath(dir: string, name: string): string {
  if (dir.length === 0) {
    return name;
  }
  const last: string = dir.charAt(dir.length - 1);
  return last === '/' ? dir + name : dir + '/' + name;
}
