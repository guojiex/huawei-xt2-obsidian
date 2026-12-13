/**
 * VaultPathResolver.ets —— 全工程唯一的库路径解析层
 *
 * 硬约束（AGENTS.md #14 + spec.md FR-013）：
 * 1. 路径只能由 `context.filesDir` 等 Context 属性拼出，禁止硬编码沙箱目录字符串；
 * 2. 「filesDir/vaults」的拼接只允许出现在本文件 —— UI、对话框、管理视图、
 *    将来的端侧意图执行器一律经本解析器取路径，不得旁路。
 */
import { common } from '@kit.AbilityKit';
import { CLOUD_MANIFEST_NAME } from './CloudFeature';

export class VaultPathResolver {
  /**
   * 回收站根目录段名（1.7 引入，v1.5 改为沙箱私有根，见下）。段名是本解析器自有的常量，
   * 不是外部输入，故不走 requireSafeSegment —— 走也很安全，只是没必要。
   */
  private static readonly TRASH_SEG: string = 'trash';
  private static readonly DRAFTS_SEG: string = 'drafts';
  private static readonly HISTORY_SEG: string = 'note-history';
  private static readonly SHARE_SEG: string = 'share';
  private static readonly ZIP_IMPORT_SEG: string = 'zip-import';
  private static readonly APP_BACKUP_EXPORT_SEG: string = 'app-backup-export';
  private static readonly APP_BACKUP_RESTORE_SEG: string = 'app-backup-restore';
  private static readonly MIGRATIONS_SEG: string = 'migrations';

  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  /** vaults 根目录绝对路径（全工程唯一拼接点）。 */
  vaultsRoot(): string {
    return this.context.filesDir + '/vaults';
  }

  /**
   * 云空间协同库的 vaults 根（v2.38 · 38.2）：cloudFileDir/vaults。
   * 路径只从 Context 属性 `cloudFileDir`（@since 12，/data/storage/el2/cloud）拼出，
   * 与沙箱 vaultsRoot 同构、同校验，不硬编码云目录字符串（硬约束 14）。
   * 端云协同由 Core File Kit 在文件层自动完成，应用侧只当普通目录读写。
   */
  cloudVaultsRoot(): string {
    return this.context.cloudFileDir + '/vaults';
  }

  /**
   * 单个云空间库目录绝对路径：cloudFileDir/vaults/<vaultId>。
   * vaultId 同样过 requireSafeSegment 消毒（云库 id 与沙箱库共用一套生成/消毒规则）。
   */
  cloudVaultDir(vaultId: string): string {
    const safeId: string = this.requireSafeSegment(vaultId);
    return this.cloudVaultsRoot() + '/' + safeId;
  }

  /**
   * 云空间 manifest 的绝对路径：cloudFileDir/vaults/.cloud-manifest.json。
   * 文件名以点开头，不能走 requireSafeSegment（该方法刻意拒绝点开头段），
   * 但段名是本解析器自有常量 CLOUD_MANIFEST_NAME、不是外部输入，故在此专用方法内直拼。
   */
  cloudManifestFile(): string {
    return this.cloudVaultsRoot() + '/' + CLOUD_MANIFEST_NAME;
  }

  /** 隐藏的 Git 导入恢复标记根，只由 VaultRegistry 管理。 */
  gitImportMarkersRoot(): string {
    return this.vaultsRoot() + '/.git-imports';
  }

  gitImportMarkerDir(finalVaultId: string): string {
    return this.gitImportMarkersRoot() + '/' + this.requireSafeSegment(finalVaultId);
  }

  gitImportTempMarkerDir(finalVaultId: string, importingVaultId: string): string {
    return this.gitImportMarkerDir(finalVaultId) + '/' + this.requireSafeSegment(importingVaultId);
  }

  /**
   * 单个库目录绝对路径：filesDir/vaults/<vaultId>。
   * vaultId 本应经 sanitizeVaultName 消毒，这里仍做防御性校验（纵深防御）。
   */
  vaultDir(vaultId: string): string {
    const safeId: string = this.requireSafeSegment(vaultId);
    return this.vaultsRoot() + '/' + safeId;
  }

  /**
   * 回收站**根**：filesDir/trash（v1.5 15.6）。
   *
   * 为什么不再放 `<vaultDir>/.trash`：外部授权库的库目录是**用户的目录**，往里塞
   * `.trash` 会被 Obsidian / Git / 云盘当成普通内容，还会和 15.5「移除库只解除关联、
   * 不清磁盘」打架 —— 删库时那个目录算 App 的还是用户的，说不清。
   * App 私有数据一律落沙箱。
   */
  trashRoot(): string {
    return this.context.filesDir + '/' + VaultPathResolver.TRASH_SEG;
  }

  /**
   * 回收站目录绝对路径：filesDir/trash/<vaultKey>。
   * 按 vaultKey 而不是 vaultId 分段：库改名 id 变、key 不变，回收站要能在改名后仍定位。
   */
  trashDir(vaultKey: string): string {
    return this.trashRoot() + '/' + this.requireSafeSegment(vaultKey);
  }

  /** 草稿根目录及单库路径也只在此处从 Context 属性拼出。 */
  draftsRoot(): string {
    return this.context.filesDir + '/' + VaultPathResolver.DRAFTS_SEG;
  }

  /** 分享临时产物根目录；缓存文件由系统按 cacheDir 生命周期回收。 */
  shareRoot(): string {
    return this.context.cacheDir + '/' + VaultPathResolver.SHARE_SEG;
  }

  /** 分享临时产物路径也统一走本解析器，禁止调用方自行拼 cacheDir。 */
  resolveShare(relativePath: string): string {
    return this.joinChecked(this.shareRoot(), relativePath);
  }

  /** v1.36 ZIP 导入暂存根目录（cacheDir 下，App 私有；系统可按缓存生命周期回收）。 */
  zipImportStagingRoot(): string {
    return this.context.cacheDir + '/' + VaultPathResolver.ZIP_IMPORT_SEG;
  }

  /** 暂存 ZIP 文件路径；文件名由调用方唯一生成，仍过安全段校验。 */
  resolveZipImportStaging(fileName: string): string {
    return this.zipImportStagingRoot() + '/' + this.requireSafeSegment(fileName);
  }

  /** 非目录草稿根的保留位置；仅用于启动自愈，避免覆盖未知残留内容。 */
  draftsRootRecoveryFile(): string {
    return this.draftsRoot() + '.recovery';
  }

  /** 草稿的根则由 `draftsRoot()` 给出（同样在 filesDir 下，属于 App 私有数据）。 */
  draftsVaultDir(vaultKey: string): string {
    return this.joinChecked(this.draftsRoot(), this.requireSafeSegment(vaultKey));
  }

  /**
   * v2.17 版本历史根：filesDir/note-history（App 私有，同 trash / drafts 先例，
   * 不进库目录 —— 不污染 Git 同步 / 导出 / 外部授权）。
   */
  historyRoot(): string {
    return this.context.filesDir + '/' + VaultPathResolver.HISTORY_SEG;
  }

  /** 单库历史根：按 vaultKey 分段（库改名 id 变、key 不变，历史仍可定位）。 */
  historyVaultDir(vaultKey: string): string {
    return this.historyRoot() + '/' + this.requireSafeSegment(vaultKey);
  }

  /**
   * 单篇笔记的历史目录：note-history/<vaultKey>/<relPath>.h/。
   * relPath 恒以 .md / .markdown 结尾，加 .h 后缀与任何笔记路径互不碰撞（单射）；
   * 目录内由调用方放 index.json 与快照文件。
   */
  historyNoteDir(vaultKey: string, relPath: string): string {
    if (relPath.length === 0) {
      throw new Error('VaultPathResolver: 笔记历史路径不能为空');
    }
    return this.joinChecked(this.historyVaultDir(vaultKey), relPath) + '.h';
  }

  /** 历史目录内快照文件路径；snapshotName 由 NoteHistoryService 唯一生成并逐段校验。 */
  resolveHistorySnapshot(vaultKey: string, relPath: string, snapshotName: string): string {
    return this.historyNoteDir(vaultKey, relPath) + '/' + this.requireSafeSegment(snapshotName);
  }

  /** 目录级历史镜像根（改名 / 移动目录、永久删除目录子树时整棵搬 / 清）。 */
  historySubtreeDir(vaultKey: string, dirRelPath: string): string {
    return this.joinChecked(this.historyVaultDir(vaultKey), dirRelPath);
  }


  /** 同 draftsVaultDir：草稿也在库外，按 vaultKey 分段，改名后仍能找回未恢复的草稿。 */
  draftDirectory(vaultKey: string, relativeDirectory: string): string {
    return this.joinChecked(this.draftsVaultDir(vaultKey), relativeDirectory);
  }

  resolveDraft(vaultKey: string, relativePath: string): string {
    if (relativePath.length === 0) {
      throw new Error('VaultPathResolver: 草稿路径不能为空');
    }
    return this.joinChecked(this.draftsVaultDir(vaultKey), relativePath) + '.draft';
  }

  /**
   * 库内相对路径 → 沙箱绝对路径（v0.2 文件树与 v0.3+ 意图执行器共用入口）。
   * 拒绝绝对路径入参与 `..` 片段，防止逃逸 vaults/。
   */
  resolve(vaultId: string, relativePath: string): string {
    return this.joinChecked(this.vaultDir(vaultId), relativePath);
  }

  /**
   * 回收站内相对路径 → 沙箱绝对路径（1.7，v1.5 改 key 分段）。relPath = 原库内相对
   * 路径（镜像结构），校验规则与 resolve 一致（拒绝绝对路径与 `..`）。
   */
  resolveInTrash(vaultKey: string, relativePath: string): string {
    return this.joinChecked(this.trashDir(vaultKey), relativePath);
  }

  /** App 私有 Agent 数据根；与用户知识库、草稿和分享缓存分开。 */
  agentRoot(): string {
    return this.context.filesDir + '/app/agent';
  }

  /** Whole-app backup workspaces stay outside vault roots and are never included in exports. */
  appBackupExportRoot(): string {
    return this.context.cacheDir + '/' + VaultPathResolver.APP_BACKUP_EXPORT_SEG;
  }

  appBackupExportDir(id: string): string {
    return this.joinChecked(this.appBackupExportRoot(), this.requireSafeSegment(id));
  }

  appBackupRestoreRoot(): string {
    return this.context.filesDir + '/' + VaultPathResolver.APP_BACKUP_RESTORE_SEG;
  }

  appBackupImportCacheRoot(): string {
    return this.context.cacheDir + '/' + VaultPathResolver.APP_BACKUP_RESTORE_SEG;
  }

  appBackupRestoreJournal(): string {
    return this.appBackupRestoreRoot() + '/transaction.json';
  }

  /**
   * v2.51 迁移 journal 根：filesDir/migrations（App 私有，不进云目录——
   * journal 是本机恢复提示物，不属于任何库内容；硬约束 16：只含阶段与键，无笔记数据）。
   */
  migrationsRoot(): string {
    return this.context.filesDir + '/' + VaultPathResolver.MIGRATIONS_SEG;
  }

  /**
   * 单库迁移 journal 路径：filesDir/migrations/<vaultKey>.json。
   * 按 vaultKey（稳定库身份）分段：id 变 key 不变，journal 仍可定位；
   * vaultKey 过 requireSafeSegment 消毒，文件名后缀是本解析器自有约定。
   */
  migrationJournalFile(vaultKey: string): string {
    return this.migrationsRoot() + '/' + this.requireSafeSegment(vaultKey) + '.json';
  }

  /** 稳定库身份目录：filesDir/app/agent/vaults/<vaultKey>。 */
  agentVaultDir(vaultKey: string): string {
    return this.agentRoot() + '/vaults/' + this.requireSafeSegment(vaultKey);
  }

  agentConversationsDir(vaultKey: string): string {
    return this.agentVaultDir(vaultKey) + '/conversations';
  }

  agentConversationDir(vaultKey: string, conversationId: string): string {
    return this.agentConversationsDir(vaultKey) + '/' + this.requireSafeSegment(conversationId);
  }

  agentConversationFile(vaultKey: string, conversationId: string): string {
    return this.agentConversationDir(vaultKey, conversationId) + '/conversation.json';
  }

  agentRunDir(vaultKey: string, conversationId: string, runId: string): string {
    return this.agentConversationDir(vaultKey, conversationId) + '/runs/' + this.requireSafeSegment(runId);
  }

  agentRunsDir(vaultKey: string, conversationId: string): string {
    return this.agentConversationDir(vaultKey, conversationId) + '/runs';
  }

  agentRunStateFile(vaultKey: string, conversationId: string, runId: string): string {
    return this.agentRunDir(vaultKey, conversationId, runId) + '/state.json';
  }

  agentRunOperationsDir(vaultKey: string, conversationId: string, runId: string): string {
    return this.agentRunDir(vaultKey, conversationId, runId) + '/operations';
  }

  agentOperationFile(vaultKey: string, conversationId: string, runId: string, operationId: string): string {
    return this.agentRunOperationsDir(vaultKey, conversationId, runId) + '/' +
      this.requireSafeSegment(operationId) + '.json';
  }

  /**
   * 云库根之下的相对路径拼接（v2.38）：base 已是 cloudVaultDir 给出的云库绝对路径，
   * 这里只复用逐段校验，拒绝绝对路径与 `..`，不在调用方产生新拼接规则。
   */
  joinCheckedForCloud(base: string, relativePath: string): string {
    return this.joinChecked(base, relativePath);
  }

  /** 在 base 之下按段拼接并逐段校验（resolve / resolveInTrash 共用）。 */
  private joinChecked(base: string, relativePath: string): string {
    if (relativePath.length > 0 && relativePath.startsWith('/')) {
      throw new Error('VaultPathResolver: relativePath 不允许是绝对路径: ' + relativePath);
    }
    const segments: string[] = relativePath.split('/');
    const kept: string[] = [];
    for (let i = 0; i < segments.length; i++) {
      const seg: string = segments[i];
      if (seg === '..') {
        throw new Error('VaultPathResolver: relativePath 不允许包含 ".." 片段: ' + relativePath);
      }
      if (seg === '.' || seg === '') {
        continue;
      }
      kept.push(this.requireSafeSegment(seg));
    }
    if (kept.length === 0) {
      return base;
    }
    return base + '/' + kept.join('/');
  }

  /** 校验单段路径成分：非空、无分隔符、不以点开头。 */
  private requireSafeSegment(segment: string): string {
    if (segment.length === 0) {
      throw new Error('VaultPathResolver: 路径段为空');
    }
    if (segment.startsWith('.')) {
      throw new Error('VaultPathResolver: 路径段不允许以点开头: ' + segment);
    }
    if (segment.indexOf('/') >= 0 || segment.indexOf('\\') >= 0) {
      throw new Error('VaultPathResolver: 路径段不允许包含分隔符: ' + segment);
    }
    return segment;
  }
}
