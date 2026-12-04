/**
 * ExternalDirProbeDevice.ets —— 最小样例在**真机上的实现**（model/ExternalDirProbe 的 IO 端）
 *
 * 这一层只做「把注入契约接到真实系统 API 上」，不掺任何产品逻辑。
 * Picker 与 fileShare 的真实适配自 2026-12-04 起复用 model/external/ExternalPickers.ets
 * 的单一实现（代码重构分析 2.1：与产品侧逐字双胞胎合并）；本文件保留 fs 侧适配与组装。
 * 每个 API 都对着本机 API 26 SDK 的 .d.ts 核实过，不是凭记忆：
 *
 * | 用途 | API | 声明位置 | 版本 |
 * | --- | --- | --- | --- |
 * | 递归列出 | `fileIo.listFileSync(path, options)` | @ohos.file.fs | since 9（recursion since 11） |
 * | 读文本 | `fileIo.readText(filePath, options?)` → `Promise<string>` | 同上 | since 9 |
 * | 原子写 | `fileIo.AtomicFile` + `startWrite()` / `finishWrite()` / `failWrite()` | 同上 | since 15 |
 *
 * fileIo 直连子模块（2026-11-15 冷启动优化，不再拉起整个 CoreFileKit barrel）。
 * 选目录 / 持久授权 / 目录 fd 开关的 API 依据见 ExternalPickers.ets 与 VaultDirNative 的注释。
 */
import fileIo from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { atomicWriteText } from '../common/AtomicWrite';
import nativeVaultDir, {
  VaultDirListResult, VaultDirIoResult, VaultDirReadResult
} from 'libvaultdir_napi.so';
import {
  ProbeFsLike, ProbeListOptions, ProbeWriteError, ExternalDirProbeRunner
} from './ExternalDirProbe';
import { FOLDER_SELECTION_SYSCAP } from './ExternalVaultAuthorization';
import {
  VaultDirFsLike, VaultDirNativeLike, VaultDirectoryScanner, VaultDirFileStore
} from './VaultDirNative';
import { DeviceFolderPicker, DeviceSystemFileShare } from './external/ExternalPickers';

/** 设备是否支持目录选择 —— 不支持时样例直接给出结论，不去猜。 */
export function supportsFolderSelection(): boolean {
  return canIUse(FOLDER_SELECTION_SYSCAP);
}

/** fs 侧：递归列出 / 读文本 / 原子写。 */
export class DeviceProbeFs implements ProbeFsLike {
  listFileSync(uri: string, options: ProbeListOptions): string[] {
    return fileIo.listFileSync(uri, options);
  }

  async readText(uri: string): Promise<string> {
    return await fileIo.readText(uri);
  }

  /** 核实诊断：目录 URI 能否被 openSync 打开。失败时 BusinessError 原样抛出（code 会带上）。 */
  openDir(uri: string): number {
    const dirFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    return dirFile.fd;
  }

  closeDir(fd: number): void {
    fileIo.closeSync(fd);
  }

  /**
   * 更新外部目录里的已有文件。沿用仓库硬约束 10 / 15 的 AtomicFile 语义：
   * 写失败调 `failWrite()` 回滚，不自己拼 tmp + rename。
   * 写入本体走公共 atomicWriteText（单一真源，含 3s 超时兜底与空内容特判）；
   * ⚠️ 绝不在 finishWrite 前调 `stream.close()`（2026-10-18 真机 cppcrash 实证，
   * close+finishWrite 双重释放 native 引用，见 api_notes C1）。
   */
  writeAtomic(uri: string, content: string): Promise<void> {
    return atomicWriteText(uri, content, {
      timeoutMessage: '探测写入回调超时',
      wrapError: (stage: string, error: Error): Error =>
        new ProbeWriteError((error as BusinessError).code ?? -1, stage + ' 失败')
    });
  }
}

/** 组装一个跑在真机上的样例 runner（Picker / fileShare 复用 ExternalPickers 单一实现）。 */
export function createDeviceProbeRunner(context: common.UIAbilityContext): ExternalDirProbeRunner {
  return new ExternalDirProbeRunner(
    new DeviceFolderPicker(context),
    new DeviceSystemFileShare(),
    new DeviceProbeFs()
  );
}

/* --------------------------------------------------------------------------
 * vaultdir_napi 的 IO 端：把「开目录 fd」和「Native 遍历」接到真实实现上。
 *
 * 注意 OpenMode：官方答复示例里写的 `fs.OpenMode.READ_DIR` **不存在**，
 * 本机 SDK namespace OpenMode 里是 `DIR = 0o200000`（见 @ohos.file.fs.d.ts L136-240）。
 * 开目录要 `READ_ONLY | DIR`。这是「官方答复必须交叉验证」的又一例。
 * -------------------------------------------------------------------------- */

/** 只负责目录 fd 的开关，遍历整个链条里最薄的一层。 */
export class DeviceVaultDirFs implements VaultDirFsLike {
  openDirFd(uri: string): number {
    const dirFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY | fileIo.OpenMode.DIR);
    return dirFile.fd;
  }

  closeFd(fd: number): void {
    fileIo.closeSync(fd);
  }
}

/** native 桥接本身就是同签名导出，这里只做适配器教养。 */
export class DeviceVaultDirNative implements VaultDirNativeLike {
  listDirByFd(fd: number): VaultDirListResult {
    return nativeVaultDir.listDirByFd(fd);
  }

  listDirRecursiveByFd(fd: number): VaultDirListResult {
    return nativeVaultDir.listDirRecursiveByFd(fd);
  }

  readFileByFd(fd: number, name: string): VaultDirReadResult {
    return nativeVaultDir.readFileByFd(fd, name);
  }

  writeFileByFd(fd: number, name: string, content: string): VaultDirIoResult {
    return nativeVaultDir.writeFileByFd(fd, name, content);
  }

  deleteByFd(fd: number, name: string): VaultDirIoResult {
    return nativeVaultDir.deleteByFd(fd, name);
  }

  renameByFd(fd: number, oldName: string, newName: string): VaultDirIoResult {
    return nativeVaultDir.renameByFd(fd, oldName, newName);
  }
}

/** 组装一个跑在真机上的目录遍历器。 */
export function createVaultDirScanner(): VaultDirectoryScanner {
  return new VaultDirectoryScanner(new DeviceVaultDirNative(), new DeviceVaultDirFs());
}

/** 组装一个跑在真机上的文件读写删改入口。 */
export function createVaultDirFileStore(): VaultDirFileStore {
  return new VaultDirFileStore(new DeviceVaultDirNative(), new DeviceVaultDirFs());
}
