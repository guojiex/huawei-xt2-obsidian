/**
 * TrashService.ets —— 回收站（v0.2 需求 1.7 / 1.8）
 *
 * 位置与结构（**v1.5 15.6 已搬家**）：沙箱 `filesDir/trash/<vaultKey>/` 下**镜像原库内
 * 相对路径**（删 `工程/a.md` → `trash/<vaultKey>/工程/a.md`）。
 *
 * 早先是 `<vaultDir>/.trash/`，v1.5 挪到库外的理由：
 *  - 外部授权库的「库目录」是**用户的目录**，在里面建 `.trash` 会被 Obsidian / Git /
 *    云盘当成普通内容，也和 15.5「移除库只解除关联、不清磁盘」打架（那个目录算谁的？）；
 *  - 按 `<vaultKey>` 而不是 `<vaultId>` 分段，库改名后回收站仍能定位；
 *  - 顺带不用再给 Git 同步写 `.gitignore` —— 它已经不在仓库里了。
 * 仍在的约定：恢复目标 = 它在回收站里的相对路径本身（不需要第二份「原路径」元数据）。
 * 代价：删库时要**显式**清掉 `trash/<vaultKey>`（VaultRegistry.remove 已做）；
 *       以前这活是递归删库根顺带完成的。
 *
 * 与 NoteService 的分工：那边管「库里的笔记」，这边管「已删出库但还能救回的笔记」。
 * 删除语义（原型 deleteWithUndo）：文件 → 移入回收站 + 5 秒撤销条；
 * 目录 → 永久删除（确认框），不进回收站 —— 误删一棵子树的代价不该被「撤销」轻描淡写。
 *
 * 路径铁律（硬约束 #14）：绝对路径一律经 `VaultRegistry.absoluteInTrash()`，
 * `trash/<vaultKey>` 段的拼接收口在 VaultPathResolver（本文件不拼沙箱路径）。
 */
import fileIo from '@ohos.file.fs';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { atomicWriteText } from '../common/AtomicWrite';
import { VaultRegistry } from './VaultRegistry';
import { VaultAccess, VaultBinaryImportSource, VaultDirChild, isVaultNoteName } from './VaultAccess';
import { FullTextSearchService } from './FullTextSearchService';
import { WikiLinkService } from './WikiLinkService';
import { VisionIndexSync } from './VisionIndexSync';
import { ImageReferenceCounter, NoteImageContent } from './ImageReferenceCounter';
import { FileTree } from './FileTree';

const TRASH_DOMAIN: number = 0x0005;
const TRASH_TAG: string = 'TrashService';

/**
 * v2.49：库内字节源（附件入回收站 / 还原时的 VaultBinaryImportSource 实现）。
 * 与 NoteImageService.InMemoryImageBinarySource 同构：字节先读进内存，writeNewBinary
 * 统一负责唯一命名校验与读回比对；回收站在库外，沙箱实现的 copyToPath 直接走 fileIo。
 */
class InVaultMemoryBinarySource implements VaultBinaryImportSource {
  byteLength: number;
  private bytes: Uint8Array;

  constructor(bytes: Uint8Array) {
    this.bytes = bytes;
    this.byteLength = bytes.length;
  }

  async copyToPath(destinationPath: string): Promise<void> {
    const file: fileIo.File = fileIo.openSync(destinationPath, fileIo.OpenMode.READ_WRITE |
      fileIo.OpenMode.CREATE);
    try {
      fileIo.writeSync(file.fd, this.bytes.buffer);
    } finally {
      fileIo.closeSync(file);
    }
  }

  readBytes(): Uint8Array {
    return this.bytes;
  }
}

/** 回收站条目（回收站视图一行） */
export interface TrashItem {
  /** 原库内相对路径 = 恢复目标路径（回收站内的镜像路径，含重名后缀时的实际名） */
  relPath: string;
  /** 显示名（最后一段） */
  name: string;
  /** 删除时间（文件 mtime 秒，排序用 —— 进回收站时 renameSync 会刷新它） */
  deletedAt: number;
}

/** purgeAll 的结果（55.3/55.4）：成功 / 失败清单，调用方据此分流 toast 文案 */
export interface PurgeAllOutcome {
  /** 已成功永久删除的回收站内相对路径 */
  succeeded: string[];
  /** 未能删除、仍保留在回收站的相对路径（可稍后重试） */
  failed: string[];
}

/** 撤销条快照（1.7）：移入回收站那一刻的现场，5 秒内「撤销」用（Index 持有） */
export interface UndoSnap {
  /** 删除时所在的库（撤销时可能已切库，恢复要指回原库） */
  vaultId: string;
  /** 回收站内的相对路径（= 恢复目标，含重名后缀时的实际名） */
  relPath: string;
  /** 删的是否是当时正在编辑的文件（撤销后重新加载它，原型 snap.wasCurrent） */
  wasCurrent: boolean;
  /** 文件是否也在右栏打开；右栏独有笔记撤销后恢复到原栏。 */
  wasRight: boolean;
  /**
   * v2.49：是否为二进制附件（图片）。true 时撤销走 restoreBinary（字节写回），
   * 缺省 false 走文本 restore；旧调用点不传该字段，语义完全不变。
   */
  isBinary?: boolean;
  /**
   * v2.49 49.4：图片附件删除时，被移除的 Markdown 引用原文（含 ![](...) 整段）。
   * 仅 isBinary 的图片 snap 携带；撤销在 5 秒窗口内把引用插回原笔记原位置。
   */
  imageRaw?: string;
  /** 引用所在笔记的库内相对路径（撤销时校验仍是当前打开目标，结构变化则放弃插回）。 */
  imageNotePath?: string;
  /** 引用被移除前在笔记源码中的起止区间（插入位置；区间内容应与 imageRaw 一致）。 */
  imageFrom?: number;
  imageTo?: number;
  /** 引用所在栏（left/right），撤销定位编辑桥用。 */
  imagePane?: string;
  /** 移除时的打开会话 requestId 与文档 revision，撤销前做结构变化校验。 */
  imageRequestId?: number;
  imageRevision?: number;
  /**
   * v2.50：快照是否来自「替换图片」的旧附件自动清理（区别于 v2.49 的删除快照）。
   * true 时撤销走引用换回语义（新引用 → 旧引用），缺省 false 走删除快照的空插入点插回。
   */
  imageReplace?: boolean;
  /**
   * v2.50：替换后的新引用原文（含 ![](...) 整段，新文件名唯一故全文唯一），
   * 撤销时据此在当前源码中定位并换回旧引用 imageRaw。
   */
  imageReplacementRaw?: string;
  /** v2.50：替换引入的新图库内相对路径，撤销换回引用后对称移入回收站。 */
  imageNewAssetPath?: string;
}

/** readBackWithRetry 的读回校验结果 */
interface TrashReadBackResult {
  /** 读到与期望一致的内容 */
  matched: boolean;
  /** 最后一次尝试是读取抛错（而非内容不一致） */
  readFailed: boolean;
  /** 最后一次读取错误码；未抛错时 -1 */
  code: number;
  /** 最后一次读取错误消息；未抛错时空串 */
  message: string;
  /** 最后一次读到的内容；抛错时空串 */
  content: string;
}

export class TrashService {
  private static mutationChain: Promise<void> = Promise.resolve();
  private static legacyMigrationCompleted: Set<string> = new Set<string>();
  /**
   * 读回退避重试间隔（ms）。x86_64 模拟器（API26）2026-11-07 实测：AtomicFile
   * end+finishWrite 完成后，落盘数据 ≤800ms 内到达，但立即读回仍可能**间歇性**
   * 拿到过期内容或瞬时读取错误。累计约 1.6s 仍读不一致才判定失败（副本/原件保留）。
   */
  private static readonly READ_BACK_RETRY_DELAYS_MS: number[] = [20, 50, 100, 200, 400, 800];

  /**
   * 把文件移入回收站（1.7 主路径：左滑滑到底 / 删除确认框的「确认删除」）。
   * - 逐级补建回收站里的父目录（镜像结构）；
   * - 回收站里已有同路径文件（同一路径删两次且未恢复）→ 扩展名前加 -2/-3（不覆盖，
   *   与 NoteService.uniqueRelPath 同策略：覆盖等于静默丢掉一次已删内容）；
   * - renameSync 原子移动（同分区），中途失败不留半状态（最多留下空目录）。
   * 只收文件；目录删除走 NoteService.deletePath（永久，配确认框）。
   * 返回**回收站内的实际相对路径**（同路径二次删除会被加 -2 后缀，
   * 调用方拿它做恢复快照 —— 撤销/恢复都以它为准，不能拿入参当恢复目标）。
   */
  static moveToTrash(registry: VaultRegistry, vaultId: string, relPath: string): Promise<string> {
    return TrashService.enqueue<string>(async (): Promise<string> => {
      const access = registry.accessFor(vaultId);
      const content: string = access.readText(relPath);
      return TrashService.moveTextToPrivateTrash(registry, vaultId, relPath, content, access);
    });
  }

  /**
   * v2.49 49.4：把二进制附件（图片）移入回收站。
   * 与文本 moveToTrash 同语义、不同通道：
   *  - 经 VaultAccess.readBytes 读字节（沙箱 / 外部两实现统一，禁止按 rootKind 分叉，硬约束 14）；
   *  - 回收站在库外，副本写 fileIo 绝对路径，唯一命名（重名 -2/-3），不用 tmp+rename 模拟原子
   *    替换（硬约束 10：新建唯一命名文件，写完读回字节校验）；
   *  - 副本校验通过 + 源文件二次确认未变后才 access.remove 删源，失败保留回收站副本、源不动；
   *  - 成功后文搜图去索引（deleteImagesSilently 静默失败，不阻塞主链路）。
   * 返回回收站内实际相对路径（重名加后缀后的真实名），撤销 / 恢复以它为准。
   */
  static moveBinaryToTrash(registry: VaultRegistry, vaultId: string, relPath: string): Promise<string> {
    return TrashService.enqueue<string>(async (): Promise<string> => {
      const access = registry.accessFor(vaultId);
      const bytes: Uint8Array = access.readBytes(relPath);
      if (bytes.length === 0) {
        throw new Error('附件读取为空，已保留原文件');
      }
      // 回收站重名（同一路径删两次且未恢复）：扩展名前加 -2/-3，不覆盖既有恢复副本。
      let target: string = relPath;
      if (TrashService.existsInTrash(registry, vaultId, relPath)) {
        const dot: number = relPath.lastIndexOf('.');
        const stem: string = dot > 0 ? relPath.substring(0, dot) : relPath;
        const ext: string = dot > 0 ? relPath.substring(dot) : '';
        let n: number = 2;
        target = stem + '-' + n + ext;
        while (TrashService.existsInTrash(registry, vaultId, target)) {
          n++;
          target = stem + '-' + n + ext;
        }
      }
      const trashRoot: string = registry.trashDirOf(vaultId);
      if (!fileIo.accessSync(trashRoot)) {
        fileIo.mkdirSync(trashRoot, true);
      }
      TrashService.ensureTrashParents(registry, vaultId, target);
      const dst: string = registry.absoluteInTrash(vaultId, target);
      const memorySource: VaultBinaryImportSource = new InVaultMemoryBinarySource(bytes);
      await memorySource.copyToPath(dst);
      // 读回字节校验（长度 + 逐字节），失败清理半成品副本并保留源文件。
      let copied: Uint8Array;
      try {
        copied = TrashService.readPrivateBinary(dst);
      } catch (error) {
        const err = error as BusinessError;
        TrashService.removePrivateCopy(dst);
        throw new Error('回收站副本读取失败，原附件未删除：' + (err.message ?? '原因未确定'));
      }
      if (!TrashService.sameBinary(bytes, copied)) {
        TrashService.removePrivateCopy(dst);
        throw new Error('回收站副本字节校验失败，原附件未删除；期望 ' + bytes.length +
          ' 字节，读回 ' + copied.length + ' 字节');
      }
      // 删源前二次确认源文件未被改动（字节长度口径：内容变了长度大概率变化；
      // 外部库 stat 走 VaultAccess 统一接口）。
      const sourceStat = access.stat(relPath);
      if (sourceStat === null || sourceStat.isDir || sourceStat.size !== bytes.length) {
        TrashService.removePrivateCopy(dst);
        throw new Error('附件在删除过程中已变化，已保留原文件');
      }
      try {
        access.remove(relPath);
      } catch (error) {
        // 源仍在且未变则丢弃冗余副本；无法确认源状态时保留副本作为恢复路径。
        try {
          const still = access.stat(relPath);
          if (still !== null && still.size === bytes.length) {
            TrashService.removePrivateCopy(dst);
          }
        } catch (readError) {
          // Keep the verified private copy when source state cannot be established.
        }
        const err = error as Error;
        throw new Error(err.message);
      }
      VisionIndexSync.deleteImagesSilently(registry, vaultId, [relPath]);
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '附件已移入回收站');
      return target;
    });
  }

  /**
   * v2.49 49.4：从回收站还原二进制附件到原位置（撤销条 / 回收站「恢复」共用）。
   * 原位置已有同名文件 → 抛错不覆盖（与文本 restore 同口径）；字节经 VaultAccess
   * 唯一命名写回 + 读回校验，通过后删回收站副本，再重新入文搜图索引。
   * 成功返回恢复后的库内相对路径（= trashRel 本身）。
   */
  static restoreBinary(registry: VaultRegistry, vaultId: string, trashRel: string): Promise<string> {
    return TrashService.enqueue<string>(async (): Promise<string> => {
      if (TrashService.existsAtOrigin(registry, vaultId, trashRel)) {
        throw new Error('原位置已有同名文件，请先处理重名');
      }
      const trashAbs: string = registry.absoluteInTrash(vaultId, trashRel);
      const bytes: Uint8Array = TrashService.readPrivateBinary(trashAbs);
      if (bytes.length === 0) {
        throw new Error('回收站附件读取为空，回收站原件已保留');
      }
      const access = registry.accessFor(vaultId);
      // 写回前再查一次重名（写窗口内的并发保护）。
      if (TrashService.existsAtOrigin(registry, vaultId, trashRel)) {
        throw new Error('原位置已有同名文件，请先处理重名');
      }
      const memorySource: VaultBinaryImportSource = new InVaultMemoryBinarySource(bytes);
      await access.writeNewBinary(trashRel, memorySource);
      // writeNewBinary 内部已做 size + sameBytes 读回校验；再显式确认一次落盘可读。
      const restored: Uint8Array = access.readBytes(trashRel);
      if (!TrashService.sameBinary(bytes, restored)) {
        throw new Error('附件恢复读回校验失败，回收站原件仍保留');
      }
      fileIo.unlinkSync(trashAbs);
      VisionIndexSync.indexImageSilently(registry, vaultId, trashRel);
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '回收站附件已恢复');
      return trashRel;
    });
  }

  /**
   * v2.49 49.4：枚举全库笔记，统计目标附件被引用的总次数（IO 薄封装）。
   * 纯聚合逻辑在 ImageReferenceCounter（node 可测）；本方法只负责 FileTree 枚举 +
   * 逐篇读文本，读取失败的笔记跳过（不计入，偏保守地可能高估引用 → 更不易误删）。
   */
  static countImageReferences(registry: VaultRegistry, vaultId: string, imageVaultPath: string): number {
    const access = registry.accessFor(vaultId);
    const notePaths: string[] = FileTree.allNotesOf(access);
    const notes: NoteImageContent[] = [];
    for (let i = 0; i < notePaths.length; i++) {
      try {
        const content: string = access.readText(notePaths[i]);
        notes.push({ notePath: notePaths[i], content: content });
      } catch (error) {
        // 读不到的笔记不参与计数（保守：可能漏计，绝不因此放行删文件）。
      }
    }
    return ImageReferenceCounter.countReferences(notes, imageVaultPath);
  }

  /**
   * v2.49：读取回收站（库外绝对路径）上的二进制副本。
   * API ≤26 的 fileIo 没有 readFileSync：先 statSync 定长分配 buffer，再 openSync(READ_ONLY)
   * + readSync 一次读满（图片体量与内存字节源一致，单 buffer 安全），finally 关闭 fd。
   */
  private static readPrivateBinary(absPath: string): Uint8Array {
    const stat: fileIo.Stat = fileIo.statSync(absPath);
    const file: fileIo.File = fileIo.openSync(absPath, fileIo.OpenMode.READ_ONLY);
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const read: number = fileIo.readSync(file.fd, buffer);
      if (read !== stat.size) {
        throw new Error('回收站附件读取不完整：期望 ' + stat.size + ' 字节，实读 ' + read + ' 字节');
      }
      return new Uint8Array(buffer);
    } finally {
      fileIo.closeSync(file);
    }
  }

  /** 字节数组逐字节相等（长度先判，短路）。 */
  private static sameBinary(expected: Uint8Array, actual: Uint8Array): boolean {
    if (expected.length !== actual.length) {
      return false;
    }
    for (let i = 0; i < expected.length; i++) {
      if (expected[i] !== actual[i]) {
        return false;
      }
    }
    return true;
  }

  private static async moveTextToPrivateTrash(registry: VaultRegistry, vaultId: string,
    relPath: string, content: string, access: VaultAccess): Promise<string> {
    let target: string = relPath;
    if (TrashService.existsInTrash(registry, vaultId, relPath)) {
      const dot: number = relPath.lastIndexOf('.');
      const stem: string = dot > 0 ? relPath.substring(0, dot) : relPath;
      const ext: string = dot > 0 ? relPath.substring(dot) : '';
      let n: number = 2;
      target = stem + '-' + n + ext;
      while (TrashService.existsInTrash(registry, vaultId, target)) {
        n++;
        target = stem + '-' + n + ext;
      }
    }
    // 回收站根必须先建：顶层文件没有父段可补建（ensureTrashParents 循环不跑）；
    // recursion=true 同时补建缺失的 filesDir/trash 父目录（mkdirSync 单级版会 ENOENT，
    // 2026-11-07 模拟器实测删除全败的根因）。
    const trashRoot: string = registry.trashDirOf(vaultId);
    if (!fileIo.accessSync(trashRoot)) {
      fileIo.mkdirSync(trashRoot, true);
    }
    TrashService.ensureTrashParents(registry, vaultId, target);
    const dst: string = registry.absoluteInTrash(vaultId, target);
    await TrashService.writePrivateAtomic(dst, content);
    const readBack: TrashReadBackResult = await TrashService.readBackWithRetry(
      (): string => fileIo.readTextSync(dst), content);
    if (!readBack.matched) {
      TrashService.removePrivateCopy(dst);
      if (readBack.readFailed) {
        throw new Error('回收站副本读取失败(code=' + readBack.code + ')，原笔记未删除：' +
          readBack.message + '；副本路径 ' + dst);
      }
      const index: number = TrashService.firstMismatchIndex(content, readBack.content);
      const detail: string = TrashService.describeTextMismatch(content, readBack.content);
      hilog.warn(TRASH_DOMAIN, TRASH_TAG,
        '副本校验失败 %{public}s；副本 %{public}s；期望窗口 %{public}s 读回窗口 %{public}s',
        detail, dst, TrashService.escapeAround(content, index, 16),
        TrashService.escapeAround(readBack.content, index, 16));
      throw new Error('回收站副本校验失败，原笔记未删除：' + detail + '；副本路径 ' + dst);
    }
    const currentSource: string = access.readText(relPath);
    if (currentSource !== content) {
      TrashService.removePrivateCopy(dst);
      throw new Error('笔记在删除过程中已变化，已保留原文件：删除前 ' + content.length +
        ' 字符，当前 ' + currentSource.length + ' 字符');
    }
    try {
      access.remove(relPath);
    } catch (error) {
      // If the source is still readable and unchanged, discard the redundant backup.
      // If access was lost or the source changed, retain the private copy as a recovery path.
      try {
        if (access.readText(relPath) === content) {
          TrashService.removePrivateCopy(dst);
        }
      } catch (readError) {
        // Keep the verified private copy when source state cannot be established.
      }
      const err = error as Error;
      throw new Error(err.message);
    }
    FullTextSearchService.noteRemoved(vaultId, relPath, false);
    WikiLinkService.pathRemoved(vaultId);
    // v2.15 15.4：笔记已出文件树，把它独占引用的图片移出文搜图索引
    //（图片文件保留在库内；还原时对称重建）。
    VisionIndexSync.deindexExclusiveImagesOfTrashedNote(registry, vaultId, relPath, content);
    hilog.info(TRASH_DOMAIN, TRASH_TAG, '项目已移入回收站');
    return target;
  }

  /**
   * Import legacy in-vault `.trash` notes into the private trash on first access.
   * The original directory is intentionally retained. Copy is atomic and read-back
   * verified; identical destination content makes retries idempotent, while collisions
   * receive a numbered name instead of overwriting an existing recovery copy.
   */
  static migrateLegacyTrash(registry: VaultRegistry, vaultId: string): Promise<void> {
    return TrashService.enqueue<void>(async (): Promise<void> => {
      if (TrashService.legacyMigrationCompleted.has(vaultId)) {
        return;
      }
      const access: VaultAccess = registry.accessFor(vaultId);
      const legacyRoot = access.stat('.trash');
      if (legacyRoot === null) {
        TrashService.legacyMigrationCompleted.add(vaultId);
        return;
      }
      if (!legacyRoot.isDir || legacyRoot.isSymbolicLink) {
        throw new Error('旧回收站不是安全目录，原目录已保留');
      }

      let visited: number = 0;
      const copyDirectory = async (sourceDir: string, targetDir: string, depth: number): Promise<void> => {
        if (depth > 64) {
          throw new Error('旧回收站目录层级超限，已保留原目录；可稍后重试');
        }
        const children: VaultDirChild[] = access.listAll(sourceDir, true);
        for (let i = 0; i < children.length; i++) {
          visited++;
          if (visited > 20000) {
            throw new Error('旧回收站条目超限，已保留原目录；可稍后重试');
          }
          const child: VaultDirChild = children[i];
          const sourcePath: string = sourceDir + '/' + child.name;
          const targetPath: string = targetDir.length === 0 ? child.name : targetDir + '/' + child.name;
          const sourceStat = access.stat(sourcePath);
          if (sourceStat === null || sourceStat.isSymbolicLink) {
            throw new Error('旧回收站条目无法安全读取，已保留原目录');
          }
          if (child.isDir) {
            if (!sourceStat.isDir) {
              throw new Error('旧回收站目录状态发生变化，已保留原目录');
            }
            await copyDirectory(sourcePath, targetPath, depth + 1);
            continue;
          }
          // The legacy trash only accepted Markdown notes. Leave any foreign files in place.
          if (!isVaultNoteName(child.name)) {
            continue;
          }
          if (sourceStat.isDir) {
            throw new Error('旧回收站文件状态发生变化，已保留原目录');
          }
          const content: string = access.readText(sourcePath);
          let destination: string = TrashService.findLegacyTrashDestination(registry, vaultId, targetPath,
            content);
          if (destination.length === 0) {
            continue;
          }
          const trashRoot: string = registry.trashDirOf(vaultId);
          if (!fileIo.accessSync(trashRoot)) {
            fileIo.mkdirSync(trashRoot, true);
          }
          TrashService.ensureTrashParents(registry, vaultId, destination);
          const destinationAbs: string = registry.absoluteInTrash(vaultId, destination);
          await TrashService.writePrivateAtomic(destinationAbs, content);
          const migratedBack: TrashReadBackResult = await TrashService.readBackWithRetry(
            (): string => fileIo.readTextSync(destinationAbs), content);
          if (!migratedBack.matched) {
            TrashService.removePrivateCopy(destinationAbs);
            if (migratedBack.readFailed) {
              throw new Error('旧回收站副本读取失败(code=' + migratedBack.code +
                ')，原目录已保留：' + migratedBack.message);
            }
            throw new Error('旧回收站副本校验失败，原目录已保留：' +
              TrashService.describeTextMismatch(content, migratedBack.content));
          }
        }
      };

      await copyDirectory('.trash', '', 0);
      TrashService.legacyMigrationCompleted.add(vaultId);
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '旧回收站已复制并校验，源目录保留');
    });
  }

  private static findLegacyTrashDestination(registry: VaultRegistry, vaultId: string,
    relPath: string, content: string): string {
    const slash: number = relPath.lastIndexOf('/');
    const parent: string = slash >= 0 ? relPath.substring(0, slash + 1) : '';
    const name: string = slash >= 0 ? relPath.substring(slash + 1) : relPath;
    const dot: number = name.lastIndexOf('.');
    const stem: string = dot > 0 ? name.substring(0, dot) : name;
    const extension: string = dot > 0 ? name.substring(dot) : '';
    let candidate: string = relPath;
    let suffix: number = 2;
    while (true) {
      const abs: string = registry.absoluteInTrash(vaultId, candidate);
      let existing: fileIo.Stat;
      try {
        existing = fileIo.lstatSync(abs);
      } catch (error) {
        const err = error as BusinessError;
        const code: number = typeof err.code === 'number' ? err.code : -1;
        if (code === 2 || code === 13900002) {
          return candidate;
        }
        throw new Error(err.message);
      }
      try {
        if (!existing.isDirectory() && !existing.isSymbolicLink() && fileIo.readTextSync(abs) === content) {
          return '';
        }
      } catch (error) {
        // A directory or unreadable existing path is a collision; keep searching.
      }
      candidate = parent + stem + '-' + suffix.toString() + extension;
      suffix++;
    }
  }

  /**
   * 列出回收站全部文件（1.8 回收站视图）。递归镜像结构收文件，按删除时间倒序
   * （最近删的排最前，与原型 TRASH.unshift 一致）。目录本身不列 —— 恢复按文件逐个来。
   */
  static list(registry: VaultRegistry, vaultId: string): TrashItem[] {
    const out: TrashItem[] = [];
    const root: string = registry.trashDirOf(vaultId);
    if (!fileIo.accessSync(root)) {
      return out;
    }
    TrashService.walk(registry, vaultId, '', out);
    out.sort((a: TrashItem, b: TrashItem): number => b.deletedAt - a.deletedAt);
    return out;
  }

  /**
   * 只读读取回收站内单条笔记内容（74.1，回收站预览弹窗用）。
   * 纯读不进变更串行：与 restore / purge 的写序互不干扰；条目在预览期间被
   * 并发处理属正常竞态，后续操作各自校验并给出可读错误。
   * 条目不存在 / 读取失败抛中文错误（文案即 toast 内容），不吞错。
   */
  static readTrashText(registry: VaultRegistry, vaultId: string, trashRel: string): string {
    if (!TrashService.existsInTrash(registry, vaultId, trashRel)) {
      throw new Error('回收站条目不存在，可能已被处理');
    }
    try {
      return fileIo.readTextSync(registry.absoluteInTrash(vaultId, trashRel));
    } catch (error) {
      const err = error as BusinessError;
      throw new Error('回收站条目读取失败：' + (err.message ?? '原因未确定'));
    }
  }

  /**
   * 永久删除回收站内单条笔记（47.3）。与 restore 对称的出口，语义完全不同：
   * 直接 unlink 沙箱回收站内的文件，**不可恢复、不进撤销**——确认弹窗即唯一保护。
   * 条目不存在 / unlink 失败都抛错（文案即 toast 内容），回收站其余内容保持原样。
   * unlink 是单文件操作，天然原子，不存在半删状态。
   */
  static purge(registry: VaultRegistry, vaultId: string, trashRel: string): Promise<void> {
    return TrashService.enqueue<void>(async (): Promise<void> => {
      if (!TrashService.existsInTrash(registry, vaultId, trashRel)) {
        throw new Error('回收站条目不存在，可能已被处理');
      }
      try {
        fileIo.unlinkSync(registry.absoluteInTrash(vaultId, trashRel));
      } catch (error) {
        const err = error as BusinessError;
        throw new Error('永久删除失败，条目已保留：' + (err.message ?? '原因未确定'));
      }
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '回收站条目已永久删除');
    });
  }

  /**
   * 清空回收站（v1.55 55.3/55.4/55.5）：对**弹窗打开时快照**的条目逐条调用 purge，
   * 任一条失败不回滚已成功的（55.4），失败条目保留在回收站可稍后重试。
   * 入参是调用方（弹窗打开时）列好的清单：执行期间新进入回收站的笔记不在本次范围（55.5）。
   * 空列表直接返回空结果；本方法本身不抛错 —— 逐条错误都收进 failed，调用方按计数分流 toast。
   */
  static async purgeAll(registry: VaultRegistry, vaultId: string,
    trashRels: string[]): Promise<PurgeAllOutcome> {
    const outcome: PurgeAllOutcome = { succeeded: [], failed: [] };
    for (let i = 0; i < trashRels.length; i++) {
      try {
        await TrashService.purge(registry, vaultId, trashRels[i]);
        outcome.succeeded.push(trashRels[i]);
      } catch (error) {
        outcome.failed.push(trashRels[i]);
      }
    }
    if (outcome.succeeded.length > 0) {
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '清空回收站：已永久删除 %{public}d 篇', outcome.succeeded.length);
    }
    return outcome;
  }

  /**
   * 恢复到原位置（1.8「恢复」按钮 / 1.7 撤销条共用）。
   * 原位置已有同名文件 → 抛错（文案即 toast 内容），**不自动改名也不覆盖**：
   * 原型语义（restoreTrashItem 的「原位置已有同名文件，请先处理重名」）。
   * 成功返回恢复后的库内相对路径（= trashRel 本身）。
   */
  static restore(registry: VaultRegistry, vaultId: string, trashRel: string): Promise<string> {
    return TrashService.enqueue<string>(async (): Promise<string> => {
      if (TrashService.existsAtOrigin(registry, vaultId, trashRel)) {
        throw new Error('原位置已有同名文件，请先处理重名');
      }
      const content: string = fileIo.readTextSync(registry.absoluteInTrash(vaultId, trashRel));
      const access = registry.accessFor(vaultId);
      access.ensureDir(TrashService.parentDirectory(trashRel));
      // Recheck just before the write; the private recovery source remains untouched until
      // the formal target has been written and read back exactly.
      if (TrashService.existsAtOrigin(registry, vaultId, trashRel)) {
        throw new Error('原位置已有同名文件，请先处理重名');
      }
      await access.writeAtomic(trashRel, content);
      const readBack: TrashReadBackResult = await TrashService.readBackWithRetry(
        (): string => access.readText(trashRel), content);
      if (!readBack.matched) {
        if (readBack.readFailed) {
          throw new Error('恢复副本读取失败(code=' + readBack.code + ')，回收站原件仍保留：' +
            readBack.message);
        }
        const detail: string = TrashService.describeTextMismatch(content, readBack.content);
        hilog.warn(TRASH_DOMAIN, TRASH_TAG, '恢复读回校验失败 %{public}s；回收站原件保留', detail);
        throw new Error('恢复副本校验失败，回收站原件仍保留：' + detail);
      }
      fileIo.unlinkSync(registry.absoluteInTrash(vaultId, trashRel));
      FullTextSearchService.noteRestored(vaultId, trashRel);
      WikiLinkService.pathAdded(vaultId);
      // v2.15 15.4：笔记已回文件树，把它独占引用的图片重建文搜图索引（移入时的对称回程）。
      VisionIndexSync.reindexExclusiveImagesOfRestoredNote(registry, vaultId, trashRel, content);
      hilog.info(TRASH_DOMAIN, TRASH_TAG, '回收站项目已恢复');
      return trashRel;
    });
  }

  private static existsInTrash(registry: VaultRegistry, vaultId: string, relPath: string): boolean {
    try {
      return fileIo.accessSync(registry.absoluteInTrash(vaultId, relPath));
    } catch (error) {
      return false;
    }
  }

  /** 原位置（库内，不在回收站）是否已有同名文件（restore 拒绝覆盖的判定） */
  private static existsAtOrigin(registry: VaultRegistry, vaultId: string, relPath: string): boolean {
    try {
      return registry.accessFor(vaultId).exists(relPath);
    } catch (error) {
      return false;
    }
  }

  /** 补建回收站内 target 的所有父目录（镜像结构逐级 mkdir） */
  private static ensureTrashParents(registry: VaultRegistry, vaultId: string, target: string): void {
    const segs: string[] = target.split('/');
    for (let i = 1; i < segs.length; i++) {
      const dirRel: string = segs.slice(0, i).join('/');
      const dirAbs: string = registry.absoluteInTrash(vaultId, dirRel);
      if (!fileIo.accessSync(dirAbs)) {
        fileIo.mkdirSync(dirAbs);
      }
    }
  }

  private static parentDirectory(relPath: string): string {
    const slash: number = relPath.lastIndexOf('/');
    return slash > 0 ? relPath.substring(0, slash) : '';
  }

  private static removePrivateCopy(path: string): void {
    try {
      fileIo.unlinkSync(path);
    } catch (error) {
      // Best effort: a verified recovery copy is safer to retain than to lose.
    }
  }

  /** 两段文本首个不同字符的位置；一方是另一方前缀时返回较短一方的长度。 */
  private static firstMismatchIndex(expected: string, actual: string): number {
    const limit: number = Math.min(expected.length, actual.length);
    let index: number = 0;
    while (index < limit && expected.charCodeAt(index) === actual.charCodeAt(index)) {
      index++;
    }
    return index;
  }

  /** 校验失败的具体差异描述：长度、首个差异位置与两侧码点。 */
  private static describeTextMismatch(expected: string, actual: string): string {
    const index: number = TrashService.firstMismatchIndex(expected, actual);
    if (index === expected.length && index === actual.length) {
      return '内容一致';
    }
    if (index === expected.length || index === actual.length) {
      return '期望 ' + expected.length + ' 字符，读回 ' + actual.length + ' 字符（一方是另一方的前缀）';
    }
    return '期望 ' + expected.length + ' 字符，读回 ' + actual.length + ' 字符，首个差异在第 ' + index +
      ' 位（期望 U+' + expected.charCodeAt(index).toString(16) +
      '，读回 U+' + actual.charCodeAt(index).toString(16) + '）';
  }

  /** 差异位置附近的内容窗口；不可打印字符转成 \\uXXXX，便于日志定位真实差异。 */
  private static escapeAround(text: string, index: number, radius: number): string {
    const start: number = Math.max(0, index - radius);
    const end: number = Math.min(text.length, index + radius + 1);
    let out: string = '';
    for (let i: number = start; i < end; i++) {
      const code: number = text.charCodeAt(i);
      out += code >= 0x20 && code <= 0x7e ? text.charAt(i) : '\\u' + code.toString(16);
    }
    return out;
  }

  private static enqueue<T>(action: () => Promise<T>): Promise<T> {
    const job: Promise<T> = TrashService.mutationChain.then(action);
    TrashService.mutationChain = job.then((): void => {
    }, (): void => {
    });
    return job;
  }

  /** Write a private copy with AtomicFile; the source note remains untouched until verification. */
  private static writePrivateAtomic(path: string, content: string): Promise<void> {
    return atomicWriteText(path, content, { timeoutMessage: '回收站写入回调 3s 未触发' });
  }

  /**
   * 带退避重试的读回校验（2026-11-07 撤销失败引入）。
   * x86_64 模拟器（API26）实测：AtomicFile end+finishWrite 全部完成后立即读回，
   * 仍可能**间歇性**读到过期内容或瞬时读取错误（数据确实在盘上，≤800ms 后读一致；
   * 12:53 撤销失败即此形态：恢复目标最终完整落盘，读回却判不一致）。
   * 首读一致零延迟返回；否则按 READ_BACK_RETRY_DELAYS_MS 退避重读，
   * 全部失败才交给调用方按既有格式报错 —— 私有副本 / 回收站原件保持不动。
   */
  private static async readBackWithRetry(read: () => string,
    expected: string): Promise<TrashReadBackResult> {
    const delays: number[] = TrashService.READ_BACK_RETRY_DELAYS_MS;
    let attempt: number = 0;
    let last: TrashReadBackResult = { matched: false, readFailed: false, code: -1, message: '', content: '' };
    while (true) {
      try {
        const content: string = read();
        if (content === expected) {
          return { matched: true, readFailed: false, code: -1, message: '', content: content };
        }
        last = { matched: false, readFailed: false, code: -1, message: '', content: content };
      } catch (error) {
        const err = error as BusinessError;
        last = { matched: false, readFailed: true,
          code: typeof err.code === 'number' ? err.code : -1, message: err.message ?? '', content: '' };
      }
      if (attempt >= delays.length) {
        return last;
      }
      await new Promise<void>((resolve: (value: void) => void): void => {
        setTimeout(resolve, delays[attempt]);
      });
      attempt++;
    }
  }

  /** 递归收集回收站文件；relDir 为镜像的库内相对目录（'' = 回收站根） */
  private static walk(registry: VaultRegistry, vaultId: string, relDir: string, out: TrashItem[]): void {
    const absDir: string = relDir.length === 0
      ? registry.trashDirOf(vaultId)
      : registry.absoluteInTrash(vaultId, relDir);
    let names: string[] = [];
    try {
      names = fileIo.listFileSync(absDir);
    } catch (_error) {
      hilog.warn(TRASH_DOMAIN, TRASH_TAG, '列回收站目录失败');
      return;
    }
    for (let i = 0; i < names.length; i++) {
      const nm: string = names[i];
      const rel: string = relDir.length === 0 ? nm : relDir + '/' + nm;
      const abs: string = registry.absoluteInTrash(vaultId, rel);
      let stat: fileIo.Stat;
      try {
        stat = fileIo.statSync(abs);
      } catch (error) {
        continue;
      }
      if (stat.isDirectory()) {
        TrashService.walk(registry, vaultId, rel, out);
      } else {
        out.push({ relPath: rel, name: nm, deletedAt: stat.mtime });
      }
    }
  }
}
