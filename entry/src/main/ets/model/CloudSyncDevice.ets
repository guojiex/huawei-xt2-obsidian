/*
 * CloudSyncDevice.ets —— CloudSyncService 在**真机上的实现**（v2.38，需求 38.2 / 38.3）
 *
 * 与 VaultAccessDevice / ExternalDirProbeDevice 同一分界线：
 *   - model/CloudSyncService.ets 零系统依赖，只认命名端口（CloudFileSyncPort 等），能在 Node 裸跑；
 *   - 本文件是全仓唯一把 @ohos.file.cloudSync / @ohos.file.fs 接进端口的转译点（api_notes T9：
 *     设备层显式 implements，不靠结构兼容；系统接口类型不漏进纯逻辑层）。
 *
 * 三块实现：
 *   - DeviceFileSync    → CloudFileSyncPort：包 cloudSync.FileSync，progress 回调只透传数字枚举；
 *   - DeviceCloudCache  → CloudFileCachePort：包 cloudSync.CloudFileCache 的按需取回；
 *   - DeviceManifestStore → CloudManifestStorePort：manifest 走 VaultPathResolver 给的云根路径，
 *     读用 fileIo（不存在返 null 不抛），写复用 AtomicWrite.atomicWriteText（AtomicFile 回滚语义，
 *     硬约束 10/15：失败不留半成品）。
 *
 * 隐私（硬约束 16）：这里也只处理库级 manifest 与 URI，绝不打印 / 上抛笔记正文或路径文本。
 */
import cloudSync from '@ohos.file.cloudSync';
import fileIo from '@ohos.file.fs';
import { VaultPathResolver } from './VaultPathResolver';
import { atomicWriteText } from '../common/AtomicWrite';
import {
  CloudFileSyncPort, CloudFileCachePort, CloudManifestStorePort
} from './CloudSyncService';

/* ------------------------------------------------------------------------- */
/* FileSync 端口：端云协同触发与 progress 订阅（AN1/AN3）                       */
/* ------------------------------------------------------------------------- */

/**
 * cloudSync.FileSync → CloudFileSyncPort。
 * on/off 之间必须透传**同一个回调引用**，所以这里把包装置名字段持有；
 * 回调把系统 SyncProgress{state,error} 拆成两个数字交给纯逻辑层，系统接口类型不外泄。
 */
export class DeviceFileSync implements CloudFileSyncPort {
  private readonly fileSync: cloudSync.FileSync;
  private progressCallback: ((syncState: number, errorType: number) => void) | null = null;
  private systemCallback: ((progress: cloudSync.SyncProgress) => void) | null = null;

  constructor() {
    this.fileSync = new cloudSync.FileSync();
  }

  start(): Promise<void> {
    return this.fileSync.start();
  }

  stop(): Promise<void> {
    return this.fileSync.stop();
  }

  getLastSyncTime(): Promise<number> {
    return this.fileSync.getLastSyncTime();
  }

  onProgress(handler: (syncState: number, errorType: number) => void): void {
    this.offProgress(handler); // 防御重复订阅：同一 handler 不重复挂
    this.progressCallback = handler;
    const systemHandler = (progress: cloudSync.SyncProgress): void => {
      handler(progress.state as number, progress.error as number);
    };
    this.systemCallback = systemHandler;
    this.fileSync.on('progress', systemHandler);
  }

  offProgress(handler: (syncState: number, errorType: number) => void): void {
    if (this.systemCallback !== null) {
      this.fileSync.off('progress', this.systemCallback);
      this.systemCallback = null;
      this.progressCallback = null;
    }
  }
}

/* ------------------------------------------------------------------------- */
/* CloudFileCache 端口：Location=2 云端文件按需取回（AN2）                     */
/* ------------------------------------------------------------------------- */

/**
 * cloudSync.CloudFileCache → CloudFileCachePort。
 * 并发 ≤ 10 的闸在纯逻辑层（CloudSyncService），这里只忠实转发系统能力，
 * 不在这里再加一层队列（避免双重限流掩盖 AN2 的真实约束）。
 */
export class DeviceCloudCache implements CloudFileCachePort {
  private readonly cache: cloudSync.CloudFileCache;

  constructor() {
    this.cache = new cloudSync.CloudFileCache();
  }

  start(uri: string): Promise<void> {
    return this.cache.start(uri);
  }

  startBatch(uris: string[]): Promise<number> {
    // 系统签名收 Array<string>；本仓数组即同源 Array，直接透传。
    return this.cache.startBatch(uris);
  }

  stop(uri: string, needClean: boolean): Promise<void> {
    return this.cache.stop(uri, needClean);
  }
}

/* ------------------------------------------------------------------------- */
/* manifest 存储端口：云根目录下的 .cloud-manifest.json（需求 38.3）           */
/* ------------------------------------------------------------------------- */

/**
 * manifest 读写 → CloudManifestStorePort。
 * 绝对路径只由 VaultPathResolver.cloudManifestFile() 拼出（硬约束 14：一层解析器，
 * 点开头文件名走解析器专用方法，不在本层手拼）。
 */
export class DeviceManifestStore implements CloudManifestStorePort {
  private readonly resolver: VaultPathResolver;

  constructor(resolver: VaultPathResolver) {
    this.resolver = resolver;
  }

  async readManifest(): Promise<string | null> {
    const path: string = this.resolver.cloudManifestFile();
    // 云目录 / 清单在首台设备首建时都可能还不存在：access 失败统一返 null（发现链路安全退化），
    // 不把「没有清单」误报成错误。
    let exists: boolean = false;
    try {
      exists = fileIo.accessSync(path);
    } catch (error) {
      exists = false;
    }
    if (!exists) {
      return null;
    }
    return fileIo.readTextSync(path);
  }

  async writeManifest(text: string): Promise<void> {
    const path: string = this.resolver.cloudManifestFile();
    // 原子写：失败 failWrite 回滚，旧清单 / 目标路径不出现半成品（硬约束 10/15）。
    await atomicWriteText(path, text);
  }
}

/* ------------------------------------------------------------------------- */
/* 装配工厂：一处构造三端口（特性打开时由上层服务装配点调用）                    */
/* ------------------------------------------------------------------------- */

/** 一组接好真机能力的云同步端口。 */
export interface DeviceCloudSyncPorts {
  syncPort: CloudFileSyncPort;
  cachePort: CloudFileCachePort;
  manifestPort: CloudManifestStorePort;
}

/**
 * 构造设备端云同步三端口。manifest 与云库共用同一个 VaultPathResolver，
 * 保证 cloudFileDir/vaults 的拼接规则只有一份。
 */
export function createDeviceCloudSyncPorts(resolver: VaultPathResolver): DeviceCloudSyncPorts {
  return {
    syncPort: new DeviceFileSync(),
    cachePort: new DeviceCloudCache(),
    manifestPort: new DeviceManifestStore(resolver)
  };
}
