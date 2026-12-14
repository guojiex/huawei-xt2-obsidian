/**
 * CloudSyncService.ets —— 华为云空间同步的设备无关编排层（v2.38，需求 38.2 / 38.3 / 38.4）。
 *
 * 本文件零 @kit import、零 UI import：所有系统能力（FileSync / CloudFileCache / manifest
 * 文件读写）都收敛成下面的命名「端口」接口，由 CloudSyncDevice.ets 的设备实现注入。
 * 这样四态回灌、节流、并发闸、发现决策、读前缓存编排都能在 node vm 里用假端口回放单测，
 * 真机专属行为（端云协同 / Location 三态 / 错误码）才隔离在设备层（需求 38.6 验收）。
 *
 * ArkTS 红线（api_notes T9）：端口全部是**命名接口**，设备实现显式 implements，
 * 不靠「字段相同就能互传」的结构化类型；服务形参只收它真正用到的最小端口。
 *
 * 隐私（硬约束 16）：本层只处理库级元数据 / 状态 / URI，不接触笔记正文、文件名展示、
 * 路径文本与字数；任何 hilog / 埋点都不得由本层携带内容字段。
 */
import { CloudSyncSnapshot, CloudSyncEvent, initialCloudSyncSnapshot, reduceCloudSyncEvent, cloudSyncStartedEvent, cloudSyncSucceededEvent, cloudSyncFailedEvent, cloudFileNeedsCache, canTriggerFileSync, canStartCloudCache, CLOUD_SYNC_MIN_INTERVAL_MS, CLOUD_CACHE_MAX_CONCURRENT, CLOUD_ERR_CLOUD_NOT_READY, CLOUD_ERR_NETWORK_UNAVAILABLE, CLOUD_ERR_LOW_BATTERY } from './CloudSyncState';
import { CloudManifestData, CloudDiscoveryPlan, CloudDiscoveryLocalEntry, emptyCloudManifest, newCloudManifestEntry, parseCloudManifest, stringifyCloudManifest, upsertCloudEntry, markCloudEntryTombstone, planCloudDiscovery } from './CloudManifest';
import { planCacheBatches, MIGRATION_CACHE_BATCH_MAX } from './VaultMigration';

/* ------------------------------------------------------------------------- */
/* 依赖注入端口（命名接口；设备层 CloudSyncDevice.ets 显式 implements）        */
/* ------------------------------------------------------------------------- */

/**
 * FileSync 端口：封装 @ohos.file.cloudSync 的 FileSync 实例（AN1/AN3）。
 * 回调只回传**数字枚举**（SyncState / ErrorType），不把系统接口类型漏进纯逻辑层。
 */
export interface CloudFileSyncPort {
  /** 触发一次端云协同；拒绝时 reject 一个带数字 code 的错误（22400001/2/3）。 */
  start(): Promise<void>;
  stop(): Promise<void>;
  getLastSyncTime(): Promise<number>;
  /** 订阅 progress；handler 收到 (syncState, errorType) 两个数字。 */
  onProgress(handler: (syncState: number, errorType: number) => void): void;
  offProgress(handler: (syncState: number, errorType: number) => void): void;
}

/** CloudFileCache 端口：封装按需缓存（AN2，start 并发 ≤ 10、startBatch 单批 ≤ 400）。 */
export interface CloudFileCachePort {
  /** 缓存单个云端文件到本地；拒绝表示取回失败，调用方据此给可重试态而非空内容。 */
  start(uri: string): Promise<void>;
  startBatch(uris: string[]): Promise<number>;
  stop(uri: string, needClean: boolean): Promise<void>;
}

/** manifest 文件读写端口：路径由设备层经 VaultPathResolver.cloudManifestFile() 决定。 */
export interface CloudManifestStorePort {
  /** 读 manifest 文本；云端 / 本地都还没有清单时返回 null（不是抛错）。 */
  readManifest(): Promise<string | null>;
  /** 原子写 manifest 文本（设备层走 fileIo，写失败 reject 不留半成品）。 */
  writeManifest(text: string): Promise<void>;
}

/** 注入用的时钟，便于单测把「现在」钉死做节流断言；默认 Date.now。 */
export type CloudNowProvider = () => number;

/* ------------------------------------------------------------------------- */
/* 系统枚举 → 本仓错误码的纯翻译（progress 回调的 ErrorType 与 start 拒绝码不同源） */
/* ------------------------------------------------------------------------- */

/**
 * cloudSync.SyncState 枚举（@since 12）：
 * UPLOADING=0 / UPLOAD_FAILED=1 / DOWNLOADING=2 / DOWNLOAD_FAILED=3 / COMPLETED=4 / STOPPED=5。
 */
export const CLOUD_SYNC_STATE_UPLOADING: number = 0;
export const CLOUD_SYNC_STATE_UPLOAD_FAILED: number = 1;
export const CLOUD_SYNC_STATE_DOWNLOADING: number = 2;
export const CLOUD_SYNC_STATE_DOWNLOAD_FAILED: number = 3;
export const CLOUD_SYNC_STATE_COMPLETED: number = 4;
export const CLOUD_SYNC_STATE_STOPPED: number = 5;

/**
 * cloudSync.ErrorType 枚举（@since 12）：NO_ERROR=0 / NETWORK_UNAVAILABLE=1 /
 * WIFI_UNAVAILABLE=2 / BATTERY_LEVEL_LOW=3 / BATTERY_LEVEL_WARNING=4 /
 * CLOUD_STORAGE_FULL=5 / LOCAL_STORAGE_FULL=6 / DEVICE_TEMPERATURE_TOO_HIGH=7 /
 * REMOTE_SERVER_ABNORMAL=8。
 *
 * 它与 FileSync.start 拒绝时的 BusinessError.code（2240000x）是**两套编号**，
 * 这里统一翻译成 CloudSyncState 认识的 2240000x 码再进状态机。
 */
export function cloudErrorCodeFromProgressError(errorType: number): number {
  if (errorType === 1 || errorType === 2) {
    return CLOUD_ERR_NETWORK_UNAVAILABLE; // 移动网络 / Wi-Fi 不可用
  }
  if (errorType === 3 || errorType === 4) {
    return CLOUD_ERR_LOW_BATTERY; // 低电量停同步（warning 级也按低电量文案保守处理）
  }
  // 云空间满 / 本地空间满 / 过温 / 远端异常 / 未知：保守归云端未就绪，引导检查账号与空间
  return CLOUD_ERR_CLOUD_NOT_READY;
}

/* ------------------------------------------------------------------------- */
/* 读前缓存的可识别结果（绝不返回空内容冒充成功，需求 38.4）                     */
/* ------------------------------------------------------------------------- */

export type CloudReadOutcomeKind = 'ready' | 'failed';

/** Location=2 文件读前准备的结果：ready 才能让上层读实体；failed 带码供 UI 重试。 */
export interface CloudReadPreparation {
  kind: CloudReadOutcomeKind;
  uri: string;
  /** ready 时为 0；failed 时为端口 reject 出来的数字错误码。 */
  errorCode: number;
}

/* ------------------------------------------------------------------------- */
/* 主服务                                                                     */
/* ------------------------------------------------------------------------- */

export class CloudSyncService {
  private readonly syncPort: CloudFileSyncPort;
  private readonly cachePort: CloudFileCachePort;
  private readonly manifestPort: CloudManifestStorePort;
  private readonly now: CloudNowProvider;

  private snapshot: CloudSyncSnapshot = initialCloudSyncSnapshot();
  private lastStartAt: number = 0;

  /** 缓存并发闸：在途计数 + 满额时的等待队列（AN2：CloudFileCache.start 并发 ≤ 10）。 */
  private cacheInFlight: number = 0;
  private readonly cacheWaiters: (() => void)[] = [];

  /** 缓存同一 URI 的在途 Promise，去重并发读，避免同一文件重复占闸。 */
  private readonly pendingCache: Map<string, Promise<void>> = new Map<string, Promise<void>>();

  /** 绑定后的 progress 处理器，供 offProgress 精确退订（引用必须同一个）。 */
  private readonly progressHandler: (syncState: number, errorType: number) => void;

  constructor(syncPort: CloudFileSyncPort, cachePort: CloudFileCachePort,
    manifestPort: CloudManifestStorePort, nowProvider?: CloudNowProvider) {
    this.syncPort = syncPort;
    this.cachePort = cachePort;
    this.manifestPort = manifestPort;
    this.now = nowProvider !== undefined ? nowProvider : (): number => Date.now();
    this.progressHandler = (syncState: number, errorType: number): void => {
      this.handleProgress(syncState, errorType);
    };
  }

  /** 当前四态快照（UI 只读消费，不自行推断）。 */
  currentSnapshot(): CloudSyncSnapshot {
    return this.snapshot;
  }

  /** 订阅系统 progress 并翻译成状态机事件（特性打开、服务装配时调一次）。 */
  attach(): void {
    this.syncPort.onProgress(this.progressHandler);
  }

  /** 退订 progress（服务销毁 / 特性关闭时调，避免回调悬挂）。 */
  detach(): void {
    this.syncPort.offProgress(this.progressHandler);
  }

  /**
   * 「立即同步 / 重试 / 重新检测」入口（需求 38.4）。
   * 节流：距上次触发不足 CLOUD_SYNC_MIN_INTERVAL_MS 直接拒绝（AN3：start 过频致整机异常）。
   * 无论成败都回灌状态机；返回 false 表示被节流拦下（本次未发起 start）。
   */
  async triggerSync(): Promise<boolean> {
    const at: number = this.now();
    if (!canTriggerFileSync(at, this.lastStartAt, CLOUD_SYNC_MIN_INTERVAL_MS)) {
      return false;
    }
    this.lastStartAt = at;
    this.applyEvent(cloudSyncStartedEvent());
    try {
      await this.syncPort.start();
      this.applyEvent(cloudSyncSucceededEvent(this.now()));
      return true;
    } catch (error) {
      const code: number = cloudErrorCodeOf(error);
      this.applyEvent(cloudSyncFailedEvent(code, this.now()));
      return true; // 已发起、只是失败；与「被节流拦下」区分开
    }
  }

  /** 最近一次系统协同时间（ms），透传端口；无记录时端口返回 0。 */
  async lastSyncTime(): Promise<number> {
    return this.syncPort.getLastSyncTime();
  }

  /**
   * progress 回调 → 状态机事件的纯翻译入口（内部）。
   * COMPLETED 计成功；两类 FAILED 按 ErrorType 翻译后计失败；上传 / 下载进行中维持同步中；
   * STOPPED 不改状态（系统主动停止不等于失败，避免把可用态打成红卡）。
   */
  private handleProgress(syncState: number, errorType: number): void {
    if (syncState === CLOUD_SYNC_STATE_COMPLETED) {
      this.applyEvent(cloudSyncSucceededEvent(this.now()));
      return;
    }
    if (syncState === CLOUD_SYNC_STATE_UPLOAD_FAILED ||
      syncState === CLOUD_SYNC_STATE_DOWNLOAD_FAILED) {
      const code: number = cloudErrorCodeFromProgressError(errorType);
      this.applyEvent(cloudSyncFailedEvent(code, this.now()));
      return;
    }
    if (syncState === CLOUD_SYNC_STATE_UPLOADING ||
      syncState === CLOUD_SYNC_STATE_DOWNLOADING) {
      this.applyEvent(cloudSyncStartedEvent());
    }
    // STOPPED： intentionally no state change
  }

  private applyEvent(event: CloudSyncEvent): void {
    this.snapshot = reduceCloudSyncEvent(this.snapshot, event);
  }

  /**
   * Location=2（仅云端）文件的读前准备（需求 38.2 / 38.4）。
   *
   * 决策与执行分离：是否需要缓存由纯函数 cloudFileNeedsCache 按位掩码判定；
   * 需要时经并发闸（≤ CLOUD_CACHE_MAX_CONCURRENT）调 CloudFileCache.start 等待取回，
   * 成功才返 ready，失败返 failed（带码），上层据此显示「正在从云空间取回… / 取回失败重试」，
   * 绝不返回空内容冒充成功。同一 URI 的并发读复用同一个在途 Promise，不重复占闸。
   */
  async prepareCloudRead(uri: string, location: number): Promise<CloudReadPreparation> {
    if (!cloudFileNeedsCache(location)) {
      return { kind: 'ready', uri, errorCode: 0 }; // 仅本地 / 双端：本地已有实体，直接读
    }
    try {
      await this.ensureCached(uri);
      return { kind: 'ready', uri, errorCode: 0 };
    } catch (error) {
      return { kind: 'failed', uri, errorCode: cloudErrorCodeOf(error) };
    }
  }

  /**
   * 并发闸 + 去重的缓存取回。满额时排队等待，被放行且当前无同 URI 在途才真正调端口，
   * 完成（成败都）成对释放闸位并唤醒一个等待者。
   */
  private ensureCached(uri: string): Promise<void> {
    const existing: Promise<void> | undefined = this.pendingCache.get(uri);
    if (existing !== undefined) {
      return existing;
    }
    const job: Promise<void> = this.runCacheWithGate(uri);
    this.pendingCache.set(uri, job);
    job.then((): void => {
      this.pendingCache.delete(uri);
    }).catch((): void => {
      this.pendingCache.delete(uri);
    });
    return job;
  }

  private async runCacheWithGate(uri: string): Promise<void> {
    if (!canStartCloudCache(this.cacheInFlight, CLOUD_CACHE_MAX_CONCURRENT)) {
      await new Promise<void>((resolve): void => {
        this.cacheWaiters.push(resolve);
      });
    }
    this.cacheInFlight += 1;
    try {
      await this.cachePort.start(uri);
    } finally {
      this.cacheInFlight -= 1;
      const next: (() => void) | undefined = this.cacheWaiters.shift();
      if (next !== undefined) {
        next();
      }
    }
  }

  /** 仅供单测 / 诊断：当前缓存闸在途数。 */
  cacheInFlightCount(): number {
    return this.cacheInFlight;
  }

  /**
   * v2.51 · 51.1：批量读前缓存取回（迁移 to-local 整树拷贝的前置）。
   * 按单批 ≤ MIGRATION_CACHE_BATCH_MAX 分批调 CloudFileCache.startBatch（AN2：
   * 单批超限抛 22400004，分批上限下沉在纯函数 planCacheBatches）。任一批失败即
   * 中止并抛出：已取回的文件缓存保留，重试对已完成批幂等（Location 已含本地位）。
   * onBatchCompleted 每批完成后回调（已完成批数, 总批数）——只含计数（硬约束 16）。
   */
  async prepareCloudReadBatch(uris: string[],
    onBatchCompleted?: (doneBatches: number, totalBatches: number) => void): Promise<void> {
    if (uris.length === 0) {
      return;
    }
    const batches: string[][] = planCacheBatches(uris, MIGRATION_CACHE_BATCH_MAX);
    for (let i: number = 0; i < batches.length; i++) {
      await this.cachePort.startBatch(batches[i]);
      if (onBatchCompleted !== undefined) {
        onBatchCompleted(i + 1, batches.length);
      }
    }
  }

  /* --------------------------------------------------------------------- */
  /* 云库发现与 manifest 编排（需求 38.3，纯决策在 CloudManifest，本层只接线） */
  /* --------------------------------------------------------------------- */

  /**
   * 扫描云目录 manifest 并产出跨设备发现的登记计划（不直接改注册表）。
   * 云端无清单（null）或清单损坏（parse 返 null）都安全退化为空计划，
   * 由调用方决定是否插入 / 摘除本地注册表条目。
   * v2.51 · 51.4：输入为本地条目摘要（id + rootKind），发现状态机只作用于
   * 本地云条目；同 id 非云条目进 conflicted 提示态，tombstone 不误摘非云条目。
   */
  async discoverCloudVaults(localEntries: CloudDiscoveryLocalEntry[]): Promise<CloudDiscoveryPlan> {
    const text: string | null = await this.manifestPort.readManifest();
    const manifest: CloudManifestData | null = text === null ? null : parseCloudManifest(text);
    return planCloudDiscovery(manifest, localEntries);
  }

  /**
   * 新建云库后把库级元数据写进 manifest（随协同同步给对端；不含正文）。
   * 读-改-写：无现成清单则从空清单起，upsert 后确定性序列化落盘。
   */
  async recordCloudVault(id: string, displayName: string): Promise<void> {
    const manifest: CloudManifestData = await this.loadManifestOrEmpty();
    const entry = newCloudManifestEntry(id, displayName, this.now());
    const next: CloudManifestData = upsertCloudEntry(manifest, entry, this.now());
    await this.manifestPort.writeManifest(stringifyCloudManifest(next));
  }

  /**
   * 删除云库：先把条目标 tombstone（删除事实要随协同传播），再由调用方物理删库树。
   * 条目不存在时 markCloudEntryTombstone 原样返回，仍回写一次以保证对端收敛。
   */
  async markCloudVaultRemoved(id: string): Promise<void> {
    const manifest: CloudManifestData = await this.loadManifestOrEmpty();
    const next: CloudManifestData = markCloudEntryTombstone(manifest, id, this.now());
    await this.manifestPort.writeManifest(stringifyCloudManifest(next));
  }

  /** 读 manifest；不存在 / 损坏都退化为当前时刻的空清单（损坏不拖垮发现链路）。 */
  private async loadManifestOrEmpty(): Promise<CloudManifestData> {
    const text: string | null = await this.manifestPort.readManifest();
    if (text === null) {
      return emptyCloudManifest(this.now());
    }
    const parsed: CloudManifestData | null = parseCloudManifest(text);
    return parsed === null ? emptyCloudManifest(this.now()) : parsed;
  }
}

/**
 * 从 unknown 错误里取数字 code；非 BusinessError 形态保守归云端未就绪。
 * 刻意不复用 common/ErrorCode.ets 的 errorCodeOf（-1 回退）：本函数结果直接进
 * cloudSyncFailedEvent / CloudReadPreparation，消费方是 CLOUD_ERR_* 错误码域的云状态机。
 * 重构分析 4.5 已核对：两处回退值语义不同，改名区分、禁止合并。
 */
function cloudErrorCodeOf(error: Object): number {
  const candidate: Record<string, Object> = error as Record<string, Object>;
  const raw: Object | undefined = candidate['code'];
  if (typeof raw === 'number') {
    return raw;
  }
  return CLOUD_ERR_CLOUD_NOT_READY;
}
