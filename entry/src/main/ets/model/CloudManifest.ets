/**
 * CloudManifest.ets —— 云空间库清单（.cloud-manifest.json）的纯逻辑模块（v2.38，需求 38.3）
 *
 * 要解决的隐藏坑：库注册表存在本地 preferences，第二台设备看得到云里的文件却不知道
 * 「这是一个库」。manifest 放在 cloudFileDir/vaults/.cloud-manifest.json，随端云协同
 * 自动同步，只记录**库级元数据**（id / 显示名 / 创建时间 / 库根相对路径），不含笔记正文。
 *
 * 本文件零 @kit import、零 IO：JSON 的读写由设备层服务（CloudSyncService）负责，
 * 这里只做生成 / 解析 / 损坏兜底 / 幂等合并，全部可进 node vm 单测。
 *
 * 合并策略（需求 38.3）：本版先实现单文件 JSON 的 Last-writer-wins + 库 id 用 UUID 避免撞键。
 * 两台设备各自新建云库后，manifest 会各写各的，协同收敛时以 updatedAt 更大的整份为准；
 * 由于条目按稳定 id 键控，mergeCloudManifests 也提供「条目并集 + 同 id 取新」的收敛函数，
 * 供设备层在发现本地与云端版本分叉时做无损合并（双机实测若否定单文件方案，退路是每库
 * 独立 manifest，见需求 38.6）。
 */

/** manifest 里单个云库的库级元数据（不含任何正文 / 文件名级信息）。 */
export interface CloudManifestEntry {
  /** 稳定库 id（UUID，创建即定，跨设备不变；等于目录名与显示名，见 Vault.ets 约定）。 */
  id: string;
  /** 显示名（当前与 id 同源，保留字段是为了 manifest 自描述，不引入 id/名分离）。 */
  displayName: string;
  /** 创建时间戳（ms），由创建设备写入。 */
  createdAt: number;
  /** 该条目的最近变更时间戳（ms）：新建 / 改名 / 删除标记时更新，LWW 判定用。 */
  updatedAt: number;
  /** 库根相对 cloudFileDir 的 POSIX 相对路径，固定形态 vaults/<id>。 */
  relativeRoot: string;
  /** 软删除标记：true 表示该库已在某台设备删除，对端发现后据此摘注册表（文件树由协同删除）。 */
  tombstone: boolean;
}

/** manifest 顶层结构（单文件 JSON）。 */
export interface CloudManifestData {
  /** 结构版本，便于以后改 schema；当前固定 1。 */
  version: number;
  /** 整份清单的最近写入时间（ms），协同 LWW 用。 */
  updatedAt: number;
  /** 云库条目，键为稳定 id。 */
  entries: Record<string, CloudManifestEntry>;
}

/** 当前 manifest schema 版本。 */
export const CLOUD_MANIFEST_VERSION: number = 1;

/** 库根相对路径的固定前缀（cloudFileDir 下的分组目录 + '/'）。 */
export const CLOUD_RELATIVE_ROOT_PREFIX: string = 'vaults/';

/**
 * 生成库根相对路径：vaults/<id>。
 * 设备层只允许把该相对路径交给云根解析器，禁止自行拼字符串（硬约束 14 同构）。
 */
export function cloudRelativeRoot(id: string): string {
  return CLOUD_RELATIVE_ROOT_PREFIX + id;
}

/** 创建一份空 manifest。 */
export function emptyCloudManifest(now: number): CloudManifestData {
  return { version: CLOUD_MANIFEST_VERSION, updatedAt: now, entries: {} };
}

/**
 * 构造一个新云库的 manifest 条目。
 * @param id 稳定库 id（UUID）
 * @param displayName 显示名（当前等于 id）
 * @param now 创建时间戳（ms）
 */
export function newCloudManifestEntry(id: string, displayName: string, now: number): CloudManifestEntry {
  return {
    id,
    displayName,
    createdAt: now,
    updatedAt: now,
    relativeRoot: cloudRelativeRoot(id),
    tombstone: false
  };
}

/**
 * 把一个条目 upsert 进 manifest（同 id 取 updatedAt 更新者），并刷新整份 updatedAt。
 * 返回新对象，不改入参（纯函数）。
 */
export function upsertCloudEntry(manifest: CloudManifestData, entry: CloudManifestEntry,
  now: number): CloudManifestData {
  const existing: CloudManifestEntry | undefined = manifest.entries[entry.id];
  const nextEntries: Record<string, CloudManifestEntry> = {};
  const keys: string[] = Object.keys(manifest.entries);
  for (let i = 0; i < keys.length; i++) {
    nextEntries[keys[i]] = manifest.entries[keys[i]];
  }
  if (existing === undefined || entry.updatedAt >= existing.updatedAt) {
    nextEntries[entry.id] = entry;
  }
  return { version: CLOUD_MANIFEST_VERSION, updatedAt: now, entries: nextEntries };
}

/**
 * 把指定 id 的条目标记为 tombstone（不物理删 key：删除事实要随协同传播到对端）。
 * 条目不存在时返回原 manifest；否则 updatedAt 取 now。
 */
export function markCloudEntryTombstone(manifest: CloudManifestData, id: string,
  now: number): CloudManifestData {
  const existing: CloudManifestEntry | undefined = manifest.entries[id];
  if (existing === undefined) {
    return manifest;
  }
  const nextEntries: Record<string, CloudManifestEntry> = {};
  const keys: string[] = Object.keys(manifest.entries);
  for (let i = 0; i < keys.length; i++) {
    const key: string = keys[i];
    const src: CloudManifestEntry = manifest.entries[key];
    nextEntries[key] = key === id ? {
      id: src.id,
      displayName: src.displayName,
      createdAt: src.createdAt,
      updatedAt: now,
      relativeRoot: src.relativeRoot,
      tombstone: true
    } : src;
  }
  return { version: CLOUD_MANIFEST_VERSION, updatedAt: now, entries: nextEntries };
}

/** 列出当前有效（非 tombstone）的云库 id，排序保证输出稳定（快照 / 测试可复现）。 */
export function activeCloudEntryIds(manifest: CloudManifestData): string[] {
  const ids: string[] = [];
  const keys: string[] = Object.keys(manifest.entries);
  for (let i = 0; i < keys.length; i++) {
    if (!manifest.entries[keys[i]].tombstone) {
      ids.push(keys[i]);
    }
  }
  ids.sort();
  return ids;
}

/**
 * 解析 manifest JSON 文本。损坏 / 非法输入不抛异常，返回 null 由设备层走兜底
 * （空清单 + 后续以本地注册表重写），避免一台设备的坏文件让所有设备的发现链路崩溃。
 */
export function parseCloudManifest(text: string): CloudManifestData | null {
  let raw: Object | null = null;
  try {
    raw = JSON.parse(text) as Object;
  } catch (e) {
    return null;
  }
  if (raw === null || typeof raw !== 'object') {
    return null;
  }
  const candidate: CloudManifestData = raw as CloudManifestData;
  if (typeof candidate.version !== 'number' || typeof candidate.updatedAt !== 'number' ||
    candidate.entries === null || typeof candidate.entries !== 'object') {
    return null;
  }
  const cleaned: Record<string, CloudManifestEntry> = {};
  const keys: string[] = Object.keys(candidate.entries);
  for (let i = 0; i < keys.length; i++) {
    const entry: CloudManifestEntry = candidate.entries[keys[i]] as CloudManifestEntry;
    if (isValidManifestEntry(entry, keys[i])) {
      cleaned[keys[i]] = {
        id: entry.id,
        displayName: entry.displayName,
        createdAt: entry.createdAt,
        updatedAt: entry.updatedAt,
        relativeRoot: entry.relativeRoot,
        tombstone: entry.tombstone === true
      };
    }
  }
  return { version: candidate.version, updatedAt: candidate.updatedAt, entries: cleaned };
}

function isValidManifestEntry(entry: CloudManifestEntry, key: string): boolean {
  if (entry === null || typeof entry !== 'object') {
    return false;
  }
  if (typeof entry.id !== 'string' || entry.id.length === 0 || entry.id !== key) {
    return false; // 只信键控 id，拒绝条目内 id 与 key 不一致的脏数据
  }
  if (typeof entry.displayName !== 'string' || typeof entry.relativeRoot !== 'string' ||
    entry.relativeRoot !== cloudRelativeRoot(entry.id)) {
    return false; // relativeRoot 必须是约定形态，防路径逃逸
  }
  if (typeof entry.createdAt !== 'number' || typeof entry.updatedAt !== 'number') {
    return false;
  }
  return true;
}

/** 序列化为落盘文本（紧凑 JSON，键排序保证同内容字节稳定，减少协同无谓差异）。
 * 手写递归而非 JSON.stringify 的 replacer：ArkTS 对 replacer 回调的结构类型支持不稳，
 * 且「顶层键数组」式 replacer 会把嵌套 entries 整体丢弃。manifest 结构是已知的两层
 * （顶层 + 条目），这里按确定键序直接拼字符串，布尔 / 数字均为 JSON 安全标量。 */
export function stringifyCloudManifest(manifest: CloudManifestData): string {
  const ids: string[] = Object.keys(manifest.entries).sort();
  const parts: string[] = [];
  for (let i = 0; i < ids.length; i++) {
    const entry: CloudManifestEntry = manifest.entries[ids[i]];
    parts.push(
      stableQuote(entry.id) + ':' +
      '{"createdAt":' + String(entry.createdAt) +
      ',"displayName":' + stableQuote(entry.displayName) +
      ',"id":' + stableQuote(entry.id) +
      ',"relativeRoot":' + stableQuote(entry.relativeRoot) +
      ',"tombstone":' + (entry.tombstone ? 'true' : 'false') +
      ',"updatedAt":' + String(entry.updatedAt) + '}'
    );
  }
  return '{"entries":{' + parts.join(',') + '},"updatedAt":' +
    String(manifest.updatedAt) + ',"version":' + String(manifest.version) + '}';
}

/** JSON 字符串字面量转义（manifest 键名只含库名允许字符，仍按标准转义防引号 / 反斜杠）。 */
function stableQuote(value: string): string {
  return JSON.stringify(value);
}

/**
 * 两份 manifest 的无损收敛：条目并集，同 id 取 updatedAt 更大者；
 * tombstone 同样参与比较（新的删除标记会覆盖旧的有效条目）。
 * 整份 updatedAt 取两者最大。供设备层在本地 / 云端版本分叉时合并，
 * 也是单文件 LWW 之外的保险（纯函数，单测覆盖各分叉形态）。
 */
export function mergeCloudManifests(local: CloudManifestData,
  remote: CloudManifestData): CloudManifestData {
  const merged: Record<string, CloudManifestEntry> = {};
  const allKeys: Set<string> = new Set<string>();
  collectKeys(local.entries, allKeys);
  collectKeys(remote.entries, allKeys);
  const ids: string[] = Array.from(allKeys);
  ids.sort();
  for (let i = 0; i < ids.length; i++) {
    const id: string = ids[i];
    const left: CloudManifestEntry | undefined = local.entries[id];
    const right: CloudManifestEntry | undefined = remote.entries[id];
    if (left === undefined) {
      if (right !== undefined) {
        merged[id] = right;
      }
    } else if (right === undefined) {
      merged[id] = left;
    } else {
      merged[id] = right.updatedAt > left.updatedAt ? right : left;
    }
  }
  return {
    version: CLOUD_MANIFEST_VERSION,
    updatedAt: Math.max(local.updatedAt, remote.updatedAt),
    entries: merged
  };
}

function collectKeys(entries: Record<string, CloudManifestEntry>, out: Set<string>): void {
  const keys: string[] = Object.keys(entries);
  for (let i = 0; i < keys.length; i++) {
    out.add(keys[i]);
  }
}

/**
 * 发现状态机唯一作用的本地存储根类型（v2.51 · 51.4）。
 * 值同 CloudFeature.CLOUD_ROOT_KIND；本文件保持零 import（node vm 测试剥掉 import 行），
 * 故按既有 'vaults' 字面量双写先例在此独立定义并交叉引用。
 */
const CLOUD_DISCOVERY_ROOT_KIND: string = 'cloud';

/** 发现状态机可见的本地注册表条目摘要：id + 存储根类型（v2.51 · 51.4）。 */
export interface CloudDiscoveryLocalEntry {
  /** 本地注册表条目 id（与 manifest 条目 id 同一命名空间）。 */
  id: string;
  /** 该条目的存储根类型（'sandbox' | 'external' | 'cloud'，值域同 VaultEntry.rootKind）。 */
  rootKind: string;
}

/**
 * 跨设备发现的幂等登记决策（纯函数，设备层扫到 manifest 后据此改本地 preferences）。
 *
 * v2.51 · 51.4 起 rootKind 感知，修复 v2.38 的 id 盲匹配两缺陷：
 * · 缺陷①（阻断发现）：同 id 本机条目被算作 alreadyRegistered 而吞掉云库发现——
 *   全新安装默认库就叫「我的笔记」，A 机迁云后 B 机永远看不到。现在同 id 但本地为
 *   **非云**条目时输出 conflicted 提示态（不自动登记、不覆盖），UI 引导先把本机
 *   同名库改名（改名 = 换 id 既有链路）再重试发现。
 * · 缺陷②（误摘数据）：tombstone 按 id 盲匹配会摘掉对端毫不相干的同名本机库——
 *   现在摘除只作用于本地 rootKind='cloud' 条目，非云条目一律忽略。
 *
 * @param manifest 从云目录解析出的清单（null = 云端还没有清单）
 * @param localEntries 本地注册表条目摘要（id + rootKind）
 * @returns 四个 id 列表：toRegister / alreadyRegistered / tombstoned / conflicted。
 */
export function planCloudDiscovery(manifest: CloudManifestData | null,
  localEntries: CloudDiscoveryLocalEntry[]): CloudDiscoveryPlan {
  const cloudLocal: Set<string> = new Set<string>();
  const nonCloudLocal: Set<string> = new Set<string>();
  for (let i = 0; i < localEntries.length; i++) {
    const local: CloudDiscoveryLocalEntry = localEntries[i];
    if (local.rootKind === CLOUD_DISCOVERY_ROOT_KIND) {
      cloudLocal.add(local.id);
    } else {
      nonCloudLocal.add(local.id);
    }
  }
  const toRegister: string[] = [];
  const alreadyRegistered: string[] = [];
  const tombstoned: string[] = [];
  const conflicted: string[] = [];
  if (manifest !== null) {
    const keys: string[] = Object.keys(manifest.entries);
    keys.sort();
    for (let i = 0; i < keys.length; i++) {
      const entry: CloudManifestEntry = manifest.entries[keys[i]];
      if (entry.tombstone) {
        // 摘除只作用于本地云条目；同 id 非云条目与本地缺失一律忽略（缺陷②修复）。
        if (cloudLocal.has(entry.id)) {
          tombstoned.push(entry.id);
        }
        continue;
      }
      if (cloudLocal.has(entry.id)) {
        alreadyRegistered.push(entry.id); // 本地云条目：幂等跳过，语义不变
      } else if (nonCloudLocal.has(entry.id)) {
        conflicted.push(entry.id); // 同 id 非云条目：提示态，不自动登记不覆盖（缺陷①修复）
      } else {
        toRegister.push(entry.id);
      }
    }
  }
  return { toRegister, alreadyRegistered, tombstoned, conflicted };
}

/** 云库发现的登记计划（四态列表）。 */
export interface CloudDiscoveryPlan {
  /** 云端有效、本地缺失：需要插入本地注册表（rootKind='cloud'）。 */
  toRegister: string[];
  /** 云端有效、本地已登记为云条目：幂等跳过，不覆盖任何本地态字段。 */
  alreadyRegistered: string[];
  /** 云端已标 tombstone、本地仍登记为云条目：需要摘除本地注册表条目。 */
  tombstoned: string[];
  /** 云端有效、本地同 id 为非云条目（本机 / 外部 / Git 库）：不自动登记不覆盖，
   * 提示「云端有同名库」，引导先改本机库名再重试发现（v2.51 · 51.4）。 */
  conflicted: string[];
}
