/** Copy a user-selected Gallery image into the note's vault and create its Markdown reference. */
import { common } from '@kit.AbilityKit';
import { dataSharePredicates } from '@kit.ArkData';
import fileIo from '@ohos.file.fs';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { VaultRegistry } from './VaultRegistry';
import { VaultBinaryImportSource, VaultAccess } from './VaultAccess';

export interface NoteImageImportResult {
  markdownReference: string;
  assetPath: string;
}

interface NoteImageSelectedAsset {
  uri: string;
  displayName: string;
}

class SelectedImageBinarySource implements VaultBinaryImportSource {
  byteLength: number;
  private sourceFd: number;
  private uri: string;

  constructor(uri: string, sourceFd: number, byteLength: number) {
    this.uri = uri;
    this.sourceFd = sourceFd;
    this.byteLength = byteLength;
  }

  async copyToPath(destinationPath: string): Promise<void> {
    await fileIo.copyFile(this.sourceFd, destinationPath);
  }

  readBytes(): Uint8Array {
    const file: fileIo.File = fileIo.openSync(this.uri, fileIo.OpenMode.READ_ONLY);
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(this.byteLength);
      const read: number = fileIo.readSync(file.fd, buffer);
      if (read !== this.byteLength) {
        throw new Error('所选图片读取不完整');
      }
      return new Uint8Array(buffer);
    } finally {
      fileIo.closeSync(file);
    }
  }
}

/** v2.15 15.3：超分增强结果的内存字节源（写入校验由 writeNewBinary 统一执行）。 */
class InMemoryImageBinarySource implements VaultBinaryImportSource {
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

export class NoteImageService {
  private static readonly IMAGE_EXTENSIONS: string[] = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg'];
  private static filenameSequence: number = 0;

  /** Picker URIs are resolved through PhotoAccessHelper's temporary authorization. */
  private static async selectedAsset(context: common.UIAbilityContext, uri: string):
    Promise<NoteImageSelectedAsset> {
    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const predicates: dataSharePredicates.DataSharePredicates =
      new dataSharePredicates.DataSharePredicates().equalTo(photoAccessHelper.PhotoKeys.URI, uri);
    const result: photoAccessHelper.FetchResult<photoAccessHelper.PhotoAsset> = await helper.getAssets({
      fetchColumns: [],
      predicates: predicates
    });
    try {
      if (result.getCount() === 0) {
        throw new Error('系统未授权读取所选图片');
      }
      const asset: photoAccessHelper.PhotoAsset = await result.getFirstObject();
      return { uri: asset.uri, displayName: asset.displayName };
    } finally {
      result.close();
    }
  }

  /** Returns the first Picker result URI, or an empty string when the user cancelled. */
  static selectedUri(photoUris: string[]): string {
    return photoUris.length > 0 ? photoUris[0] : '';
  }

  /**
   * Import one Picker-selected image next to the current note in an `attachments` folder.
   * The relative path stays inside the note directory so it remains valid through vault moves.
   */
  static async importPickedImage(registry: VaultRegistry, context: common.UIAbilityContext,
    vaultId: string, notePath: string, uri: string): Promise<NoteImageImportResult> {
    if (uri.length === 0 || notePath.length === 0) {
      throw new Error('请先选择一篇笔记和一张图片');
    }

    let phase: string = '读取所选图片信息';
    let selectedFile: fileIo.File | undefined = undefined;
    try {
      const asset: NoteImageSelectedAsset = await NoteImageService.selectedAsset(context, uri);
      const extension: string = NoteImageService.imageExtension(asset.displayName);
      const noteDir: string = NoteImageService.parentDirectory(notePath);
      const attachmentDir: string = noteDir.length > 0 ? noteDir + '/attachments' : 'attachments';
      const access: VaultAccess = registry.accessFor(vaultId);
      phase = '创建附件目录';
      if (!access.exists(attachmentDir)) {
        access.ensureDir(attachmentDir);
      } else if (access.stat(attachmentDir)?.isDir !== true) {
        throw new Error('附件目录位置已被文件占用');
      }

      const filename: string = NoteImageService.uniqueFilename(registry, vaultId, attachmentDir,
        asset.displayName, extension);
      const assetPath: string = attachmentDir + '/' + filename;
      const markdownReference: string = NoteImageService.markdownReference(notePath, assetPath);
      phase = '打开所选图片';
      const sourceFile: fileIo.File = fileIo.openSync(asset.uri, fileIo.OpenMode.READ_ONLY);
      selectedFile = sourceFile;
      phase = '读取图片大小';
      const size: number = fileIo.statSync(sourceFile.fd).size;
      if (size <= 0) {
        throw new Error('所选图片内容为空');
      }
      const binarySource: VaultBinaryImportSource = new SelectedImageBinarySource(asset.uri, sourceFile.fd, size);
      phase = '复制图片';
      await access.writeNewBinary(assetPath, binarySource);
      return {
        markdownReference: markdownReference,
        assetPath: assetPath
      };
    } catch (error) {
      const err = error as Error;
      throw new Error(phase + '失败：' + err.message);
    } finally {
      if (selectedFile !== undefined) {
        fileIo.closeSync(selectedFile);
      }
    }
  }

  /** Remove only the exact attachment created by this import when the note changed meanwhile. */
  static removeImportedImage(registry: VaultRegistry, vaultId: string, assetPath: string): void {
    try {
      registry.accessFor(vaultId).remove(assetPath);
    } catch (error) {
      // Best effort; callers report that the note changed and do not insert a stale reference.
    }
  }

  /**
   * v2.15 15.3：把超分增强结果（内存字节）按 v1.3 附件管线语义落库 ——
   * 同目录 `attachments/`、`image-<毫秒时间戳>-<进程内序号>` 唯一命名、
   * writeNewBinary 写入校验、失败清理半成品（原文件不动，由调用方保证）。
   * v2.14 起委托 importInMemoryImage（内存字节导入统一入口）。
   */
  static async importEnhancedImage(registry: VaultRegistry, vaultId: string, notePath: string,
    bytes: Uint8Array, extension: string): Promise<NoteImageImportResult> {
    return await NoteImageService.importInMemoryImage(registry, vaultId, notePath, bytes, extension,
      '增强图.' + extension);
  }

  /**
   * v2.23 23.4：无笔记上下文保存增强图 —— 原图同目录、`原名_增强` 唯一命名
   * （重名追加 -2/-3 序号）、writeNewBinary 写入校验、失败清理半成品；原文件不动。
   * 返回新图库内相对路径（调用方落文搜图索引 + toast）。
   */
  static async saveEnhancedImageNextToOriginal(registry: VaultRegistry, vaultId: string,
    imageRelPath: string, bytes: Uint8Array, extension: string): Promise<string> {
    if (imageRelPath.length === 0 || bytes.length === 0) {
      throw new Error('图片数据为空，未保存');
    }
    const dir: string = NoteImageService.parentDirectory(imageRelPath);
    const prefix: string = dir.length > 0 ? dir + '/' : '';
    const fileName: string = imageRelPath.substring(prefix.length);
    const dot: number = fileName.lastIndexOf('.');
    const stem: string = dot > 0 ? fileName.substring(0, dot) : fileName;
    const access: VaultAccess = registry.accessFor(vaultId);
    let candidate: string = stem + '_增强.' + extension;
    let sequence: number = 2;
    while (NoteImageService.pathExists(registry, vaultId, prefix + candidate)) {
      candidate = stem + '_增强-' + sequence.toString() + '.' + extension;
      sequence++;
    }
    const assetPath: string = prefix + candidate;
    await access.writeNewBinary(assetPath, new InMemoryImageBinarySource(bytes));
    return assetPath;
  }

  /**
   * v2.14 14.2/14.6：内存图片字节按 v1.3 附件管线语义落库（粘贴图片 / 拍照 / 超分共用）——
   * 同目录 `attachments/`、`image-<毫秒时间戳>-<进程内序号>` 唯一命名（有源文件名时沿用
   * 「生成名 + 原名」规则，displayName 空串退化为纯生成名）、writeNewBinary 写入校验。
   */
  static async importInMemoryImage(registry: VaultRegistry, vaultId: string, notePath: string,
    bytes: Uint8Array, extension: string, displayName: string): Promise<NoteImageImportResult> {
    if (notePath.length === 0 || bytes.length === 0) {
      throw new Error('图片数据为空，未保存');
    }
    const noteDir: string = NoteImageService.parentDirectory(notePath);
    const attachmentDir: string = noteDir.length > 0 ? noteDir + '/attachments' : 'attachments';
    const access: VaultAccess = registry.accessFor(vaultId);
    if (!access.exists(attachmentDir)) {
      access.ensureDir(attachmentDir);
    } else if (access.stat(attachmentDir)?.isDir !== true) {
      throw new Error('附件目录位置已被文件占用');
    }
    const filename: string = NoteImageService.uniqueFilename(registry, vaultId, attachmentDir,
      displayName, extension);
    const assetPath: string = attachmentDir + '/' + filename;
    const markdownReference: string = NoteImageService.markdownReference(notePath, assetPath);
    await access.writeNewBinary(assetPath, new InMemoryImageBinarySource(bytes));
    return {
      markdownReference: markdownReference,
      assetPath: assetPath
    };
  }

  /**
   * v2.14 14.3：粘贴图片 MIME / 源文件名 → 附件扩展名（限 v1.3 支持集）；
   * MIME 优先、文件名兜底，不支持返回空串（调用方 toast「暂不支持此图片格式」）。
   */
  static extensionForPastedImage(mime: string, fileName: string): string {
    const mimeExtensions: Record<string, string> = {
      'image/png': 'png',
      'image/jpeg': 'jpg',
      'image/webp': 'webp',
      'image/gif': 'gif',
      'image/svg+xml': 'svg'
    };
    const byMime: string = mimeExtensions[mime] ?? '';
    if (byMime.length > 0) {
      return byMime;
    }
    const dot: number = fileName.lastIndexOf('.');
    const byName: string = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : '';
    return NoteImageService.IMAGE_EXTENSIONS.indexOf(byName) >= 0 ? byName : '';
  }

  /** Reject an empty or truncated copy before its Markdown reference is inserted. */
  static validateCopiedSize(sourceSize: number, copiedSize: number): void {
    if (sourceSize <= 0 || copiedSize !== sourceSize) {
      throw new Error('图片副本不完整');
    }
  }

  /** Create an encoded Markdown destination, including Unicode and punctuation in file names. */
  static markdownReference(notePath: string, assetPath: string): string {
    const noteDir: string = NoteImageService.parentDirectory(notePath);
    const prefix: string = noteDir.length > 0 ? noteDir + '/' : '';
    if (!assetPath.startsWith(prefix)) {
      throw new Error('图片引用必须位于当前笔记目录内');
    }
    const relativePath: string = assetPath.substring(prefix.length);
    const encoded: string[] = relativePath.split('/');
    for (let i = 0; i < encoded.length; i++) {
      encoded[i] = encodeURIComponent(encoded[i]);
    }
    return '![图片](<' + encoded.join('/') + '>)';
  }

  private static parentDirectory(notePath: string): string {
    const slash: number = notePath.lastIndexOf('/');
    return slash >= 0 ? notePath.substring(0, slash) : '';
  }

  private static imageExtension(displayName: string): string {
    const dot: number = displayName.lastIndexOf('.');
    const extension: string = dot >= 0 ? displayName.substring(dot + 1).toLowerCase() : '';
    if (NoteImageService.IMAGE_EXTENSIONS.indexOf(extension) < 0) {
      throw new Error('暂不支持此图片格式');
    }
    return extension;
  }

  private static uniqueFilename(registry: VaultRegistry, vaultId: string, attachmentDir: string,
    displayName: string, extension: string): string {
    const dot: number = displayName.lastIndexOf('.');
    let stem: string = dot > 0 ? displayName.substring(0, dot) : 'image';
    stem = stem.replace(/[\\/]/g, '_').replace(/[\u0000-\u001f\u007f]/g, '').replace(/^\.+/, '').trim();
    if (stem.length === 0) {
      stem = 'image';
    }
    if (stem.length > 120) {
      stem = stem.substring(0, 120);
    }

    NoteImageService.filenameSequence++;
    const base: string = 'image-' + Date.now().toString() + '-' +
      NoteImageService.filenameSequence.toString() + '-' + stem;
    let suffix: number = 1;
    let candidate: string = base + '.' + extension;
    while (NoteImageService.pathExists(registry, vaultId, attachmentDir + '/' + candidate)) {
      suffix++;
      candidate = base + '-' + suffix.toString() + '.' + extension;
    }
    return candidate;
  }

  private static pathExists(registry: VaultRegistry, vaultId: string, relativePath: string): boolean {
    try {
      return registry.accessFor(vaultId).exists(relativePath);
    } catch (error) {
      return false;
    }
  }
}
