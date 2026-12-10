/**
 * CloudUiText.ets —— 华为云空间同步 UI 的纯文案 / 视觉映射（v2.38，需求 38.4）
 *
 * 与 CloudSyncState.ets 同一分界线：本文件零 @kit import、零 UI import、零 IO，
 * 把 CloudSyncStatus / VaultEntry 映射成 v1.99 设计（docs/prototype/v2/云空间同步设计.md）
 * 需要的标题、正文、按钮、pill 视觉键。组件只渲染这里给的字符串与语义键，
 * 不在组件里写状态判断，保证四态文案可在 node vm 里用事件序列回放单测。
 *
 * 视觉键（CloudPillTone / CloudCardIcon）只描述语义，颜色由组件映射到
 * $r('app.color.*')（硬约束 17：颜色走资源、数值走 Tokens，组件不散写 hex）。
 *
 * 隐私（硬约束 16）：本层只处理库级元数据（数量、时间），不接触笔记正文 / 文件名内容。
 */
import { CloudSyncSnapshot, CloudSyncStatus } from './CloudSyncState';
import { VaultEntry } from './Vault';
import { CLOUD_ROOT_KIND } from './CloudFeature';

/** 入口卡 / 状态卡 pill 的视觉语义（组件据此选 token 颜色，不在本层引用资源）。 */
export type CloudPillTone = 'neutral' | 'brand' | 'danger';

/** 状态卡图标的视觉语义（组件映射到自绘 / Icon，禁止凭记忆写 sys.symbol，硬约束 18）。 */
export type CloudCardIcon = 'idle' | 'connected' | 'syncing' | 'failed';

/** 一次状态卡渲染所需的全部文案与视觉键（纯数据，组件零状态推断）。 */
export interface CloudStateCardContent {
  pillText: string;
  pillTone: CloudPillTone;
  icon: CloudCardIcon;
  title: string;
  body: string;
  primaryLabel: string;
  /** syncing 态按钮禁用占位；其余态可点。 */
  primaryDisabled: boolean;
  /** 未开启态才显示三步引导。 */
  showGuide: boolean;
}

/** 未开启三步引导文案（设计 §3，序号由组件用品牌蓝圆形数字渲染）。 */
export const CLOUD_GUIDE_STEPS: string[] = [
  '在这台设备上登录华为账号',
  '打开系统设置 → 华为账号 → 云空间，找到「曜石笔记」并开启同步',
  '回到这里新建云空间库'
];

/**
 * 同步范围卡（2026-12-10 用户 m07708：文案没说清到底同步什么）。
 * 显式讲清「上云的内容」与「永远只留本机的内容」，边界与需求文档 §5 数据隔离一致：
 * 只有云空间库（cloudFileDir 子树）的文件受系统协同，preferences / 令牌 / 历史 /
 * 搜索索引 / 回收站等 App 私有数据不进云目录。两组均只描述数据类别，不含任何笔记内容
 * （硬约束 16）。
 */
export const CLOUD_SCOPE_TITLE: string = '同步范围';
export const CLOUD_SCOPE_SYNC_HEAD: string = '会同步到华为云空间';
export const CLOUD_SCOPE_SYNC_LINES: string[] = [
  '你标记为「华为云空间」的笔记库：其中的全部 Markdown 笔记正文',
  '笔记里引用的图片、附件等库内文件',
  '笔记的新建、修改、删除、重命名等目录变更'
];
export const CLOUD_SCOPE_LOCAL_HEAD: string = '只保留在本机，不会上云';
export const CLOUD_SCOPE_LOCAL_LINES: string[] = [
  '本机库、外部目录库、Git 库的全部内容',
  '应用设置与库注册表、Git 账号令牌',
  '本地笔记历史、搜索索引、回收站'
];
export const CLOUD_SCOPE_FOOTNOTE: string =
  '只有新建时选择「华为云空间」的库才会同步；已有本机库不会被自动迁移或上传。';

/** 使用注意卡四条（设计 §2，恒定不变）。 */
export const CLOUD_NOTICE_LINES: string[] = [
  '避免在多台设备上同时编辑同一篇笔记，减少多端冲突。',
  '云空间库不参与 Git 同步；Git 与云空间是两套互斥的存储位置。',
  '省电、无网络或云端繁忙时，系统可能延迟同步，恢复后自动继续。',
  '在另一台设备新建的笔记，首次打开需要联网取回内容。'
];

/** 状态 → pill 文案（设计 §2 入口卡四态摘要）。 */
export function cloudPillText(status: CloudSyncStatus): string {
  if (status === 'connected') {
    return '已连接';
  }
  if (status === 'syncing') {
    return '同步中';
  }
  if (status === 'disabled') {
    return '未开启';
  }
  return '同步失败'; // failedNetwork / failedCloud / failedLowBattery 同 pill 文案
}

/** 状态 → pill 视觉键（设计 §6：未开启灰 / 已连接·同步中蓝 / 失败红）。 */
export function cloudPillTone(status: CloudSyncStatus): CloudPillTone {
  if (status === 'connected' || status === 'syncing') {
    return 'brand';
  }
  if (status === 'disabled') {
    return 'neutral';
  }
  return 'danger';
}

/** 状态 → 状态卡图标语义。 */
export function cloudCardIcon(status: CloudSyncStatus): CloudCardIcon {
  if (status === 'connected') {
    return 'connected';
  }
  if (status === 'syncing') {
    return 'syncing';
  }
  if (status === 'disabled') {
    return 'idle';
  }
  return 'failed';
}

/** 状态卡标题（设计 §3 表）。 */
export function cloudStateTitle(status: CloudSyncStatus): string {
  if (status === 'disabled') {
    return '未开启华为云空间同步';
  }
  if (status === 'connected') {
    return '已连接华为云空间';
  }
  if (status === 'syncing') {
    return '正在同步…';
  }
  if (status === 'failedNetwork') {
    return '上次同步失败：网络不可用';
  }
  if (status === 'failedLowBattery') {
    return '上次同步失败：电量不足';
  }
  return '上次同步失败：云端暂未就绪';
}

/** 状态卡主按钮文案（设计 §3 表；syncing 给禁用占位文案）。 */
export function cloudPrimaryLabel(status: CloudSyncStatus): string {
  if (status === 'disabled') {
    return '我已开启，重新检测';
  }
  if (status === 'connected') {
    return '立即同步';
  }
  if (status === 'syncing') {
    return '同步中…';
  }
  return '重试';
}

/**
 * 时间戳（ms）→ 设计要求的 HH:MM 摘要；0（从无成功记录）返回空串，
 * 由调用方决定兜底文案。纯函数、本地时区（设备展示即本地时间）。
 */
export function formatCloudSyncTime(at: number): string {
  if (at <= 0) {
    return '';
  }
  const date: Date = new Date(at);
  const hour: string = CloudUiTextPad.pad2(date.getHours());
  const minute: string = CloudUiTextPad.pad2(date.getMinutes());
  return hour + ':' + minute;
}

/** 内部小工具独立成类，避免模块级散落函数在 ArkTS 单测 realm 里的提升差异。 */
class CloudUiTextPad {
  static pad2(value: number): string {
    return value < 10 ? '0' + value.toString() : value.toString();
  }
}

/**
 * 已连接态摘要行：「上次同步 HH:MM · N 个云空间库」。
 * 从无成功记录（lastSuccessAt=0）时省略时间，只保留库数量。
 */
export function cloudConnectedSummary(snapshot: CloudSyncSnapshot, cloudVaultCount: number): string {
  const time: string = formatCloudSyncTime(snapshot.lastSuccessAt);
  const countPart: string = cloudVaultCount.toString() + ' 个云空间库';
  if (time.length === 0) {
    return countPart;
  }
  return '上次同步 ' + time + ' · ' + countPart;
}

/**
 * 状态卡正文（设计 §3 表）。已连接态需要库数量拼摘要，故收整份快照；
 * 失败 / 同步中 / 未开启的正文与库数量无关。
 */
export function cloudStateBody(status: CloudSyncStatus, snapshot: CloudSyncSnapshot,
  cloudVaultCount: number): string {
  if (status === 'disabled') {
    return '开启并新建云空间库后，库里的笔记正文、图片附件与改动会同步到华为云空间，同账号设备自动一致（详见下方「同步范围」）。';
  }
  if (status === 'connected') {
    return cloudConnectedSummary(snapshot, cloudVaultCount);
  }
  if (status === 'syncing') {
    return '正在与华为云空间交换变更，请保持网络畅通。';
  }
  if (status === 'failedNetwork') {
    return '系统会在网络恢复后自动重试；也可以稍后手动同步。';
  }
  if (status === 'failedLowBattery') {
    return '低电量下系统会暂停同步；接入电源后会自动恢复，也可以稍后手动同步。';
  }
  return '请确认已登录华为账号，并在系统设置的云空间中打开「曜石笔记」的同步开关。';
}

/** 组装状态卡的完整渲染内容（组件只消费这一个结构）。 */
export function buildCloudStateCard(snapshot: CloudSyncSnapshot,
  cloudVaultCount: number): CloudStateCardContent {
  const status: CloudSyncStatus = snapshot.status;
  return {
    pillText: cloudPillText(status),
    pillTone: cloudPillTone(status),
    icon: cloudCardIcon(status),
    title: cloudStateTitle(status),
    body: cloudStateBody(status, snapshot, cloudVaultCount),
    primaryLabel: cloudPrimaryLabel(status),
    primaryDisabled: status === 'syncing',
    showGuide: status === 'disabled'
  };
}

/** 注册表条目是否为云空间库（与 CloudFeature.isCloudRootKind 同判据，UI 侧只读判定）。 */
export function isCloudVault(entry: VaultEntry): boolean {
  return entry.rootKind === CLOUD_ROOT_KIND;
}

/** 库管理卡片的类型标签（设计 §4：云库显示「华为云空间」，其余沿用原三态）。 */
export function cloudVaultTag(entry: VaultEntry): string {
  if (isCloudVault(entry)) {
    return '华为云空间';
  }
  if (entry.rootKind === 'external') {
    return '本地目录';
  }
  return entry.type === 'git' ? 'Git' : '本地';
}

/**
 * 库管理卡片副文案（设计 §4 与既有三态）：
 * 云库 `cloud/<id> · 已同步`；外部库沿用原授权说明；沙箱库沿用 vaults/ 前缀。
 */
export function cloudVaultSubtitle(entry: VaultEntry): string {
  if (isCloudVault(entry)) {
    return 'cloud/' + entry.id + ' · 已同步';
  }
  if (entry.rootKind === 'external') {
    return '已关联原目录 · 直接读写，不复制文件';
  }
  return 'vaults/' + entry.id + (entry.type === 'git' ? ' · Git 仓库' : ' · 不参与同步');
}

/** 云空间库列表行的路径片段（设计 §3：`cloud/<id>`）。 */
export function cloudVaultPathLabel(entry: VaultEntry): string {
  return 'cloud/' + entry.id;
}

/** 新建库对话框存储位置段选的两个位置键（默认本机）。 */
export type CloudStorageChoice = 'local' | 'cloud';

export const CLOUD_STORAGE_LOCAL: CloudStorageChoice = 'local';
export const CLOUD_STORAGE_CLOUD: CloudStorageChoice = 'cloud';

/** 段选选项文案。 */
export function cloudStorageLabel(choice: CloudStorageChoice): string {
  return choice === CLOUD_STORAGE_CLOUD ? '华为云空间' : '本机';
}

/** 对话框标题随存储位置切换（设计 §4）。 */
export function cloudCreateDialogTitle(choice: CloudStorageChoice): string {
  return choice === CLOUD_STORAGE_CLOUD ? '新建云空间笔记库' : '新建本地笔记库';
}

/** 对话框说明随存储位置切换（设计 §4）。 */
export function cloudCreateDialogDescription(choice: CloudStorageChoice): string {
  if (choice === CLOUD_STORAGE_CLOUD) {
    return '这个库的笔记正文、图片附件与所有改动都会存入华为云空间，登录同一华为账号的设备自动出现并保持同步；应用设置、令牌与本地历史等不上云。';
  }
  return '在 vaults/ 下新建一个目录，不参与同步，与现有库互不影响。';
}

/** 目录预览前缀（设计 §4：vaults/<id> vs cloud/<id>；重名后缀由调用方拼）。 */
export function cloudCreateDirPrefix(choice: CloudStorageChoice): string {
  return choice === CLOUD_STORAGE_CLOUD ? 'cloud/' : 'vaults/';
}

/** 未开通时云空间段选项的禁用提示（设计 §4 title）。 */
export const CLOUD_OPTION_DISABLED_HINT: string = '需先在系统设置中开启华为云空间同步';
