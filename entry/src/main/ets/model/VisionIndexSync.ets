/**
 * v2.15 15.4 文搜图索引同步（textSearchImage）：
 * - 纯逻辑部分（扩展名判定、快照过滤、路径重定向）不依赖设备，node 可测；
 * - 设备粘合部分（insertImage / deleteImage）全部静默失败：索引失败不阻塞附件落库
 *   与删除主链路（需求文档 15.4），错误只经失败监听器上报（RecentError）与 hilog
 *   阶段/错误码（硬约束 16：图片路径不进日志）；
 * - scope 映射与串行化在 CoreVisionService；这里只做挂点收口，避免散落多处；
 * - 索引覆盖范围：附件落库管线（importPickedImage / 超分保存）+ 删除 / 改名 / 移动 /
 *   回收站移入（独占引用去索引）/ 还原（独占引用重建）/ 整库删除；
 *   zip 导入与备份还原的附件不入索引（验收记录注明）。
 * - AQ2 未核实项容忍设计：索引持久性未定，重复 insert 幂等性未定 —— 检索侧按
 *   relPath 去重（保留最高相似度），两种持久模型下 UI 均不出现重复行。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { VaultDirChild } from './VaultAccess';
import { VaultRegistry } from './VaultRegistry';
import { FileTree } from './FileTree';
import { CoreVisionService } from './CoreVisionService';
import { ImageReferenceScan, ImageRefScanHit } from './ImageReferenceScan';

const SYNC_DOMAIN: number = 0x0000;
const SYNC_TAG: string = 'VisionIndexSync';

/** 索引同步失败监听：kind 为 'insert' / 'delete'，code 为 Kit 错误码（路径不出本模块）。 */
export type VisionIndexFailureListener = (kind: string, code: number) => void;

export class VisionIndexSync {
  private static readonly IMAGE_EXTENSIONS: string[] = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'bmp'];
  private static failureListener: VisionIndexFailureListener | null = null;

  /** 注册索引失败监听（Index 侧转 RecentError）；传 null 注销。 */
  static setFailureListener(listener: VisionIndexFailureListener | null): void {
    VisionIndexSync.failureListener = listener;
  }

  /** 库内相对路径是否图片附件（按扩展名，大小写不敏感）。 */
  static isImagePath(relPath: string): boolean {
    const slash: number = relPath.lastIndexOf('/');
    const dot: number = relPath.lastIndexOf('.');
    if (dot < 0 || dot < slash) {
      return false;
    }
    const extension: string = relPath.substring(dot + 1).toLowerCase();
    return VisionIndexSync.IMAGE_EXTENSIONS.indexOf(extension) >= 0;
  }

  /**
   * 从全树快照里过滤出位于 root 下（isDir 时含整棵子树）的图片相对路径。
   * root 为文件时仅命中自身；纯逻辑，node 可测。
   */
  static imageRelPathsUnder(children: VaultDirChild[], root: string, isDir: boolean): string[] {
    const hits: string[] = [];
    const prefix: string = root.length > 0 ? root + '/' : '';
    for (let i = 0; i < children.length; i++) {
      const child: VaultDirChild = children[i];
      if (child.isDir) {
        continue;
      }
      const name: string = child.name;
      const under: boolean = isDir
        ? (prefix.length > 0 ? name.startsWith(prefix) : true)
        : (name === root);
      if (under && VisionIndexSync.isImagePath(name)) {
        hits.push(name);
      }
    }
    return hits;
  }

  /**
   * 路径重定向：from（原文件 / 目录）→ to 后，子路径的新位置。
   * from 为目录时把每个子路径的 from 前缀换成 to；from 为文件时仅当完全相等返回 to。
   * 纯逻辑，node 可测。
   */
  static retargetRelPath(from: string, to: string, path: string, isDir: boolean): string {
    if (!isDir) {
      return path === from ? to : path;
    }
    const prefix: string = from + '/';
    if (path === from) {
      return to;
    }
    if (path.startsWith(prefix)) {
      return to + '/' + path.substring(prefix.length);
    }
    return path;
  }

  /** 附件落库成功后入索引（静默失败：失败只记日志，不阻塞主链路）。 */
  static indexImageSilently(registry: VaultRegistry, vaultId: string, relPath: string): void {
    if (vaultId.length === 0 || relPath.length === 0 || !VisionIndexSync.isImagePath(relPath)) {
      return;
    }
    const absPath: string | null = VisionIndexSync.absolutePathOrNull(registry, vaultId, relPath);
    if (absPath === null) {
      return;
    }
    CoreVisionService.insertImageToIndex(absPath, vaultId).then((): void => {
      hilog.info(SYNC_DOMAIN, SYNC_TAG, '附件已入文搜图索引');
    }).catch((error: BusinessError): void => {
      hilog.warn(SYNC_DOMAIN, SYNC_TAG, `附件入文搜图索引失败 code:${error.code}`);
      VisionIndexSync.notifyFailure('insert', error.code);
    });
  }

  /** 图片删除 / 改名 / 移动 / 整库删除后同步清索引（静默失败）。 */
  static deleteImagesSilently(registry: VaultRegistry, vaultId: string, relPaths: string[]): void {
    if (vaultId.length === 0 || relPaths.length === 0) {
      return;
    }
    for (let i = 0; i < relPaths.length; i++) {
      const relPath: string = relPaths[i];
      if (!VisionIndexSync.isImagePath(relPath)) {
        continue;
      }
      const absPath: string | null = VisionIndexSync.absolutePathOrNull(registry, vaultId, relPath);
      if (absPath === null) {
        continue;
      }
      CoreVisionService.deleteImageFromIndex(absPath, vaultId).then((): void => {
        hilog.info(SYNC_DOMAIN, SYNC_TAG, '附件已从文搜图索引移除');
      }).catch((error: BusinessError): void => {
        hilog.warn(SYNC_DOMAIN, SYNC_TAG, `附件出文搜图索引失败 code:${error.code}`);
        VisionIndexSync.notifyFailure('delete', error.code);
      });
    }
  }

  /** 改名 / 移动后重建索引：旧路径清、新路径入（textSearchImage 无 update 姿势，AQ2）。 */
  static retargetImagesSilently(registry: VaultRegistry, vaultId: string, fromRelPaths: string[],
    toRelPaths: string[]): void {
    VisionIndexSync.deleteImagesSilently(registry, vaultId, fromRelPaths);
    for (let i = 0; i < toRelPaths.length; i++) {
      VisionIndexSync.indexImageSilently(registry, vaultId, toRelPaths[i]);
    }
  }

  /**
   * v2.15 15.4：笔记移入回收站后，把它**独占引用**的图片移出索引
   *（仍被库内其他笔记引用的保留索引；磁盘文件一律不动 —— 孤儿清理不在本版）。
   * 必须在笔记从文件树移除**之后**调用（剩余笔记清单以此为准）。
   */
  static deindexExclusiveImagesOfTrashedNote(registry: VaultRegistry, vaultId: string,
    trashedNotePath: string, trashedNoteContent: string): void {
    if (vaultId.length === 0 || trashedNoteContent.length === 0) {
      return;
    }
    const imagePaths: string[] = VisionIndexSync.referencedImagePaths(trashedNotePath, trashedNoteContent);
    if (imagePaths.length === 0) {
      return;
    }
    const access = registry.accessFor(vaultId);
    const remainingNotes: string[] = FileTree.allNotesOf(access);
    const orphaned: string[] = [];
    for (let i = 0; i < imagePaths.length; i++) {
      if (!VisionIndexSync.isReferencedByAnyNote(registry, vaultId, remainingNotes, imagePaths[i], '')) {
        orphaned.push(imagePaths[i]);
      }
    }
    VisionIndexSync.deleteImagesSilently(registry, vaultId, orphaned);
  }

  /**
   * v2.15 15.4：从回收站还原笔记后，把它**独占引用**的图片重建索引
   *（移入回收站时去过索引、还原后重新可命中的对称回程；其他笔记仍引用的
   * 视为未离索引，不重复 insert —— AQ2 幂等性未核实的保守姿势）。
   * 必须在笔记回到文件树**之后**调用。
   */
  static reindexExclusiveImagesOfRestoredNote(registry: VaultRegistry, vaultId: string,
    restoredNotePath: string, restoredNoteContent: string): void {
    if (vaultId.length === 0 || restoredNoteContent.length === 0) {
      return;
    }
    const imagePaths: string[] = VisionIndexSync.referencedImagePaths(restoredNotePath, restoredNoteContent);
    if (imagePaths.length === 0) {
      return;
    }
    const access = registry.accessFor(vaultId);
    const notes: string[] = FileTree.allNotesOf(access);
    const toIndex: string[] = [];
    for (let i = 0; i < imagePaths.length; i++) {
      if (!VisionIndexSync.isReferencedByAnyNote(registry, vaultId, notes, imagePaths[i],
        restoredNotePath)) {
        toIndex.push(imagePaths[i]);
      }
    }
    for (let i = 0; i < toIndex.length; i++) {
      VisionIndexSync.indexImageSilently(registry, vaultId, toIndex[i]);
    }
  }

  /** 笔记内容引用的图片库内路径（去重、只留图片扩展名）。 */
  private static referencedImagePaths(notePath: string, content: string): string[] {
    const noteDir: string = VisionIndexSync.parentDirectoryOf(notePath);
    const hits: ImageRefScanHit[] = ImageReferenceScan.scan(content, noteDir);
    const paths: string[] = [];
    for (let i = 0; i < hits.length; i++) {
      const path: string = hits[i].vaultPath;
      if (VisionIndexSync.isImagePath(path) && paths.indexOf(path) < 0) {
        paths.push(path);
      }
    }
    return paths;
  }

  /** 指定图片是否被候选笔记列表中（excludePath 除外）任意一篇引用；读取失败按未引用处理。 */
  private static isReferencedByAnyNote(registry: VaultRegistry, vaultId: string, notePaths: string[],
    imagePath: string, excludePath: string): boolean {
    for (let i = 0; i < notePaths.length; i++) {
      const notePath: string = notePaths[i];
      if (notePath === excludePath) {
        continue;
      }
      const content: string | null = VisionIndexSync.tryReadVaultText(registry, vaultId, notePath);
      if (content !== null &&
        ImageReferenceScan.isReferenced(content, VisionIndexSync.parentDirectoryOf(notePath), imagePath)) {
        return true;
      }
    }
    return false;
  }

  private static tryReadVaultText(registry: VaultRegistry, vaultId: string, relPath: string): string | null {
    try {
      return registry.accessFor(vaultId).readText(relPath);
    } catch (_error) {
      return null;
    }
  }

  private static absolutePathOrNull(registry: VaultRegistry, vaultId: string,
    relPath: string): string | null {
    try {
      return registry.accessFor(vaultId).absolutePathFor(relPath);
    } catch (_error) {
      return null;
    }
  }

  private static parentDirectoryOf(path: string): string {
    const slash: number = path.lastIndexOf('/');
    return slash >= 0 ? path.substring(0, slash) : '';
  }

  private static notifyFailure(kind: string, code: number): void {
    const listener: VisionIndexFailureListener | null = VisionIndexSync.failureListener;
    if (listener === null) {
      return;
    }
    try {
      listener(kind, code);
    } catch (_error) {
      // 监听器异常不影响主链路。
    }
  }
}
