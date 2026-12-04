/**
 * ZipImportFlow.ets —— ZIP 备份导入的流程编排（Index.ets 服务编排层抽取，重构分析 1.4 第一步）。
 *
 * 从 pages/Index.ets 原样迁出 36.1–36.7 的选择 / 暂存 / 解析 / 隔离解压 / 原子登记链：
 * - chooseZipBackup：选 ZIP → 暂存复制 → 解析预览；取消 / 失败 / 成功三态回填弹窗。
 * - importZipBackup：空间预检 → 隔离解压 → 原子登记；失败清理不留半成品。
 * - pending 解析结果与暂存路径是流程内部状态，弹窗关闭 / 换 ZIP 时由 cleanupZipImportState 清理。
 * UI 副作用（成功 toast 与切库）留在 Index 侧按返回的 outcome 处理，本类不碰 UI。
 */
import fileIo from '@ohos.file.fs';
import { BusinessError } from '@kit.BasicServicesKit';
import { sanitizeVaultName, VaultEntry } from './Vault';
import { GIT_IMPORTING_SUFFIX, VaultRegistry } from './VaultRegistry';
import { VaultPathResolver } from './VaultPathResolver';
import {
  ZipChooseOutcome,
  ZipImportError,
  ZipImportErrorKind,
  ZipImportOutcome,
  ZipImportResult,
  ZipImportService,
  ZipParsed,
  ZipPickResult
} from './ZipImportService';
import {
  copyPickerZipToStaging,
  DeviceZipPicker,
  freeBytesUnder,
  removeStagingFile,
  StagingZipReader,
  TempVaultZipWriter,
  ZlibRawInflate
} from './ZipImportDevice';

export class ZipImportFlow {
  private pendingZipParse: ZipParsed | null = null;
  private pendingZipStagingPath: string = '';
  private readonly registry: VaultRegistry;

  constructor(registry: VaultRegistry) {
    this.registry = registry;
  }

  /** 36.6：启动时清理上次进程退出可能残留的 ZIP 暂存目录（cacheDir 下，App 私有）。 */
  cleanupZipImportStaging(): void {
    try {
      const resolver: VaultPathResolver = new VaultPathResolver(this.registry.abilityContext());
      this.removePathTreeForImport(resolver.zipImportStagingRoot());
    } catch (_error) {
      // 残留只占 cacheDir 空间；下次启动重试，不阻塞启动
    }
  }

  private removePathTreeForImport(path: string): void {
    if (!fileIo.accessSync(path)) {
      return;
    }
    if (!fileIo.statSync(path).isDirectory()) {
      fileIo.unlinkSync(path);
      return;
    }
    const names: string[] = fileIo.listFileSync(path);
    for (let index: number = 0; index < names.length; index++) {
      this.removePathTreeForImport(path + '/' + names[index]);
    }
    fileIo.rmdirSync(path);
  }

  /** 换 ZIP / 关闭弹窗时清理暂存文件与解析结果（36.6）；失败静默，重选会重建。 */
  cleanupZipImportState(): void {
    if (this.pendingZipStagingPath.length > 0) {
      removeStagingFile(this.pendingZipStagingPath);
    }
    this.pendingZipStagingPath = '';
    this.pendingZipParse = null;
  }

  /** 36.1/36.2：选 ZIP → 暂存复制 → 解析预览；取消 / 失败 / 成功三态回填弹窗。 */
  async chooseZipBackup(): Promise<ZipChooseOutcome> {
    const resolver: VaultPathResolver = new VaultPathResolver(this.registry.abilityContext());
    const picker: DeviceZipPicker = new DeviceZipPicker(this.registry.abilityContext());
    let picked: ZipPickResult | null = null;
    try {
      picked = await picker.pick();
    } catch (_error) {
      // 选择器异常按取消处理（36.1：取消回到原状态）
      picked = null;
    }
    if (picked === null) {
      const cancelled: ZipChooseOutcome = {
        status: 'cancelled', kind: 'corrupt', detail: '', fileName: '', summary: '', defaultVaultName: ''
      };
      return cancelled;
    }
    this.cleanupZipImportState();
    const fileName: string = picked.fileName.length > 0 ? picked.fileName : '备份.zip';
    const stagingRoot: string = resolver.zipImportStagingRoot();
    const stagingPath: string = resolver.resolveZipImportStaging('import-' + Date.now().toString() + '.zip');
    try {
      if (!fileIo.accessSync(stagingRoot)) {
        fileIo.mkdirSync(stagingRoot, true);
      }
      await copyPickerZipToStaging(picked.uri, stagingPath);
      const reader: StagingZipReader = new StagingZipReader(stagingPath);
      let parsed: ZipParsed;
      try {
        parsed = await ZipImportService.parse(reader, ZipImportService.DEFAULT_LIMITS);
      } finally {
        reader.close();
      }
      const fileStem: string = fileName.toLowerCase().endsWith('.zip') ? fileName.slice(0, fileName.length - 4) : fileName;
      const baseName: string = parsed.topFolder.length > 0 ? parsed.topFolder : fileStem;
      const summary: string = parsed.noteCount.toString() + ' 篇笔记 · ' + parsed.imageCount.toString() +
        ' 张图片 · 跳过 ' + parsed.skippedCount.toString() + ' 个其他文件';
      const selected: ZipChooseOutcome = {
        status: 'selected', kind: 'corrupt', detail: '', fileName: fileName, summary: summary,
        defaultVaultName: this.registry.uniqueVaultId(sanitizeVaultName(baseName), '')
      };
      this.pendingZipParse = parsed;
      this.pendingZipStagingPath = stagingPath;
      return selected;
    } catch (error) {
      removeStagingFile(stagingPath);
      this.pendingZipParse = null;
      this.pendingZipStagingPath = '';
      const err = error as BusinessError;
      const kind: ZipImportErrorKind = error instanceof ZipImportError ? error.kind : 'io';
      const failed: ZipChooseOutcome = {
        status: 'failed', kind: kind,
        detail: err.message ?? String(error), fileName: fileName, summary: '', defaultVaultName: ''
      };
      return failed;
    }
  }

  /** 36.3–36.7：确认导入 —— 空间预检 → 隔离解压 → 原子登记；失败清理不留半成品。 */
  async importZipBackup(name: string,
    onProgress: (done: number, total: number) => void): Promise<ZipImportOutcome> {
    const parsed: ZipParsed | null = this.pendingZipParse;
    const stagingPath: string = this.pendingZipStagingPath;
    if (parsed === null || stagingPath.length === 0) {
      const stale: ZipImportOutcome = {
        status: 'failed', kind: 'io', detail: '暂存的解析结果已失效，请重新选择 ZIP 文件', result: null
      };
      return stale;
    }
    const resolver: VaultPathResolver = new VaultPathResolver(this.registry.abilityContext());
    const finalId: string = this.registry.uniqueVaultId(sanitizeVaultName(name), '');
    const tempId: string = this.registry.uniqueVaultId(finalId + GIT_IMPORTING_SUFFIX, '');
    const tempDir: string = this.registry.vaultDirOf(tempId);
    const finalDir: string = this.registry.vaultDirOf(finalId);
    let marked: boolean = false;
    let tempDirCreated: boolean = false;
    try {
      this.registry.beginGitImport(finalId, tempId);
      marked = true;
      // 空间预检（36.7 不报告虚假成功）：解压总量超过剩余空间按 no_space 失败。
      if (freeBytesUnder(resolver.vaultsRoot()) < parsed.totalUncompressed) {
        throw new ZipImportError('no_space', '设备存储空间不足');
      }
      fileIo.mkdirSync(tempDir, true);
      tempDirCreated = true;
      const reader: StagingZipReader = new StagingZipReader(stagingPath);
      try {
        // v1.72 72.2：开启 preserveMtime，解压写盘后优先按 yaoshi-mtime.json 时间表回填，
        // 表缺失 / 损坏逐条回落 central directory DOS 时间，
        // 保住统计热力图 / 连写 / mtime 排序的写作历史（TempVaultZipWriter.setModifiedTime）。
        const written: number = await ZipImportService.extract(reader,
          new TempVaultZipWriter(tempDir), new ZlibRawInflate(), parsed,
          { preserveMtime: true, onProgress: onProgress });
        if (written !== parsed.entries.length) {
          throw new ZipImportError('corrupt', 'ZIP 数据损坏');
        }
      } finally {
        reader.close();
      }
      if (fileIo.accessSync(finalDir)) {
        throw new ZipImportError('io', '目标库目录已存在，拒绝覆盖');
      }
      // 发布仅 rename 本次新目录，不覆盖既有文件（36.3 只新建、不覆盖）。
      fileIo.renameSync(tempDir, finalDir);
      tempDirCreated = false;
      const entry: VaultEntry = this.registry.registerImportedLocal(finalId);
      this.registry.finishGitImport(finalId, tempId);
      marked = false;
      const result: ZipImportResult = {
        vaultId: entry.id,
        vaultName: entry.id,
        noteCount: parsed.noteCount,
        imageCount: parsed.imageCount,
        skippedCount: parsed.skippedCount
      };
      this.cleanupZipImportState();
      const ok: ZipImportOutcome = { status: 'ok', kind: 'corrupt', detail: '', result: result };
      return ok;
    } catch (error) {
      if (tempDirCreated) {
        this.removePathTreeForImport(tempDir);
      }
      if (marked) {
        try {
          this.registry.cleanupGitImport(finalId, tempId);
        } catch (_cleanupError) {
          // 标记清理失败留给启动恢复（recoverGitImportResidues）
        }
      }
      const err = error as BusinessError;
      const kind: ZipImportErrorKind = error instanceof ZipImportError ? error.kind : 'io';
      const failed: ZipImportOutcome = {
        status: 'failed', kind: kind, detail: err.message ?? String(error), result: null
      };
      return failed;
    }
  }
}
