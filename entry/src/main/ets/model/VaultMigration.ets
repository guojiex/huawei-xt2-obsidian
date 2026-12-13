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
