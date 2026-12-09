/**
 * CloudSyncState.ets —— 华为云空间同步的纯逻辑状态机（v2.38，需求 38.4）
 *
 * 把设备侧回调（FileSync progress / 错误码 / 缓存事件）归约成 v1.99 设计的四态：
 * 未开启 / 已连接 / 同步中 / 同步失败（网络 / 云端 / 低电量）。本文件零 @kit import，
 * 错误码数字与 AN 组（api_notes.md AN1/AN3）对齐，真机语义只链接不复制。
 *
 * 设备侧 CloudSyncService 只负责把系统回调翻译成这里的输入事件，UI 只消费这里的状态，
 * 三者都可在 node vm 里用事件序列回放做单测。
 */

/** v1.99 设计 §3 的四态（失败按原因细分，UI 文案不同但同属失败卡形）。 */
export type CloudSyncStatus =
  | 'disabled' // 未开启华为云空间同步
  | 'connected' // 已连接（最近一次同步成功）
  | 'syncing' // 同步中
  | 'failedNetwork' // 失败·网络不可用（22400002）
  | 'failedCloud' // 失败·云端未就绪（22400001）
  | 'failedLowBattery'; // 失败·低电量（22400003）

/** Core File Kit 端云协同错误码（AN 组：22400001/2/3，22400004 批量超限本版在缓存层处理）。 */
export const CLOUD_ERR_CLOUD_NOT_READY: number = 22400001;
export const CLOUD_ERR_NETWORK_UNAVAILABLE: number = 22400002;
export const CLOUD_ERR_LOW_BATTERY: number = 22400003;

/**
 * fileIo.Stat.location 的 LocationType 位掩码（@ohos.file.fs，@since 11，AN3）：
 * 它是**位标志**不是线性枚举 —— LOCAL=1<<0=1、CLOUD=1<<1=2，两端都在则按位或 =3：
 * - 1（LOCAL 位）：仅本地（还没上云）；
 * - 2（CLOUD 位、无 LOCAL 位）：仅云端（本地只有元数据，读内容前必须先按需缓存）；
 * - 3（LOCAL|CLOUD）：本地 + 云端（已缓存 / 已协同）。
 * 判定「仅云端」必须按位与，不能用线性相等，否则将来 SDK 叠加别的位标志会误判。
 */
export const CLOUD_LOCATION_LOCAL_BIT: number = 1; // LocationType.LOCAL  = 1 << 0
export const CLOUD_LOCATION_CLOUD_BIT: number = 2; // LocationType.CLOUD  = 1 << 1
/** 兼容旧命名的语义别名：取值与位掩码一致（1=仅本地 / 2=仅云端 / 3=双端）。 */
export const CLOUD_LOCATION_LOCAL_ONLY: number = CLOUD_LOCATION_LOCAL_BIT;
export const CLOUD_LOCATION_CLOUD_ONLY: number = CLOUD_LOCATION_CLOUD_BIT;
export const CLOUD_LOCATION_BOTH: number = CLOUD_LOCATION_LOCAL_BIT | CLOUD_LOCATION_CLOUD_BIT;

/** 按需缓存的归约态：未开始 / 取回中 / 已就绪 / 失败。 */
export type CloudCacheState = 'idle' | 'fetching' | 'ready' | 'failed';

/** 状态页渲染所需的完整快照（纯数据，UI 不自己推断）。 */
export interface CloudSyncSnapshot {
  status: CloudSyncStatus;
  /** 最近一次成功同步时间（ms），从无成功记录为 0。 */
  lastSuccessAt: number;
  /** 最近一次失败的错误码，无失败为 0。 */
  lastErrorCode: number;
  /** 累计成功同步次数（供「已连接」摘要与调试，不进埋点）。 */
  successCount: number;
}

/**
 * 设备侧回灌的事件（ArkTS 禁匿名对象字面量类型 arkts-no-obj-literals-as-types，
 * 判别联合的每个成员都必须是命名接口）。
 */
export interface CloudSyncStartedEvent {
  kind: 'syncStarted';
}
export interface CloudSyncSucceededEvent {
  kind: 'syncSucceeded';
  at: number;
}
export interface CloudSyncFailedEvent {
  kind: 'syncFailed';
  code: number;
  at: number;
}
export interface CloudSyncRecheckEvent {
  /** 「我已开启，重新检测」/「重试」按钮：回到同步中由设备侧发起 start。 */
  kind: 'recheck';
}
export type CloudSyncEvent =
  | CloudSyncStartedEvent
  | CloudSyncSucceededEvent
  | CloudSyncFailedEvent
  | CloudSyncRecheckEvent;

/** 事件工厂：给服务侧返回显式命名类型，避免无类型对象字面量（arkts-no-untyped-obj-literals）。 */
export function cloudSyncStartedEvent(): CloudSyncStartedEvent {
  return { kind: 'syncStarted' };
}
export function cloudSyncSucceededEvent(at: number): CloudSyncSucceededEvent {
  return { kind: 'syncSucceeded', at };
}
export function cloudSyncFailedEvent(code: number, at: number): CloudSyncFailedEvent {
  return { kind: 'syncFailed', code, at };
}
export function cloudSyncRecheckEvent(): CloudSyncRecheckEvent {
  return { kind: 'recheck' };
}

/** 初始快照：未开启、从无成功。 */
export function initialCloudSyncSnapshot(): CloudSyncSnapshot {
  return { status: 'disabled', lastSuccessAt: 0, lastErrorCode: 0, successCount: 0 };
}

/** 错误码 → 失败态映射；未知错误码保守归为云端未就绪（引导用户检查账号 / 开关）。 */
export function cloudStatusFromErrorCode(code: number): CloudSyncStatus {
  if (code === CLOUD_ERR_NETWORK_UNAVAILABLE) {
    return 'failedNetwork';
  }
  if (code === CLOUD_ERR_LOW_BATTERY) {
    return 'failedLowBattery';
  }
  return 'failedCloud';
}

/**
 * 状态机归约函数（纯函数，不改入参）。
 *
 * 未开启态的启发式判定（需求 38.4，AN5-③ 真机标定前的临时口径）：
 * 应用侧无主动探测接口，只能从无成功记录、且最近一次 start 撞 22400001 推断「未开启」。
 * 因此 failedCloud 且 successCount===0 时呈现 disabled（三步引导卡），一旦有过成功记录，
 * 同样的错误就呈现 failedCloud（重试卡）——避免把老用户的临时云端故障误判成从未开通。
 */
export function reduceCloudSyncEvent(snapshot: CloudSyncSnapshot,
  event: CloudSyncEvent): CloudSyncSnapshot {
  if (event.kind === 'syncStarted' || event.kind === 'recheck') {
    return {
      status: 'syncing',
      lastSuccessAt: snapshot.lastSuccessAt,
      lastErrorCode: 0,
      successCount: snapshot.successCount
    };
  }
  if (event.kind === 'syncSucceeded') {
    return {
      status: 'connected',
      lastSuccessAt: event.at,
      lastErrorCode: 0,
      successCount: snapshot.successCount + 1
    };
  }
  const failed: CloudSyncStatus = cloudStatusFromErrorCode(event.code);
  const status: CloudSyncStatus =
    failed === 'failedCloud' && snapshot.successCount === 0 ? 'disabled' : failed;
  return {
    status,
    lastSuccessAt: snapshot.lastSuccessAt,
    lastErrorCode: event.code,
    successCount: snapshot.successCount
  };
}

/**
 * Location=仅云端（置了 CLOUD 位、没置 LOCAL 位）的文件读前是否必须先走按需缓存。
 * 按位掩码判定：(location & CLOUD) !== 0 且 (location & LOCAL) === 0。
 * 仅本地（1）与双端（3）都不需要缓存——双端意味着本地已有实体可直接读。
 */
export function cloudFileNeedsCache(location: number): boolean {
  return (location & CLOUD_LOCATION_CLOUD_BIT) !== 0 &&
    (location & CLOUD_LOCATION_LOCAL_BIT) === 0;
}

/**
 * FileSync.start 节流纯函数（AN3：start 不可高频，过频会致整机异常；真机阈值 38.6 标定）。
 * 本版保守固定窗口：距上次触发不足 minIntervalMs 则拒绝。设备侧服务持有 lastStartAt 调它。
 */
export function canTriggerFileSync(now: number, lastStartAt: number,
  minIntervalMs: number): boolean {
  if (lastStartAt <= 0) {
    return true;
  }
  return now - lastStartAt >= minIntervalMs;
}

/** 本版保守节流窗口（ms）：真机阈值未标定前，手动同步至少间隔 10s。 */
export const CLOUD_SYNC_MIN_INTERVAL_MS: number = 10000;

/**
 * 缓存网关的并发闸（AN2：CloudFileCache.start 并发 ≤ 10）。
 * 纯计数判定：当前在途数小于上限才放行；设备侧服务在 start 完成 / 失败时成对减计数。
 */
export function canStartCloudCache(inFlight: number, maxConcurrent: number): boolean {
  return inFlight < maxConcurrent;
}

/** CloudFileCache 并发上限（AN2 官方值 10）。 */
export const CLOUD_CACHE_MAX_CONCURRENT: number = 10;
