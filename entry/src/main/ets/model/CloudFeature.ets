/**
 * CloudFeature.ets —— 华为云空间同步特性的**唯一开关收口**（v2.38，需求 38.1）
 *
 * 交付策略（docs/releases/v2.38/需求文档.md §1.1）：
 * 云空间端侧能力全量实现，但默认对用户隐身。
 *
 * 2026-12-10 修订（用户拍板「在菜单里面加一个配置按钮，用配置决定要不要使用」）：
 * 开关由编译期常量改为**运行时配置**——持久化在 CloudFeaturePreferenceStore
 * （preferences），用户在 设置 → 通用 → 华为云空间同步 翻转；装配层（Index）
 * 冷启动读偏好后调 setCloudSyncFeatureEnabled 注入本模块的模块级运行态。
 * 本模块仍保持**纯逻辑、零 @kit import、零 UI import**，可直接进 node vm 单测。
 *
 * 设计约束：
 * - 开关条件只允许出现在**装配 / 路由 / 入口可见性**三类位置，禁止散进
 *   编辑 / 预览 / 文件树等业务上层（硬约束 14：上层不按 rootKind 分叉）。
 * - 不做远程下发：运行态只由本机 preferences 决定，跨启动保留。
 * - 所有判定纯函数支持 override 入参，单测无需改全局态即可验证开 / 关两态。
 * - 关闭态的硬保证（逐条有 test_v2_38_cloud_feature.mjs 守护）：
 *   1. 库管理不渲染「华为云空间」入口卡，cloud 全屏页路由不可达；
 *   2. 新建库对话框不渲染存储位置段选，createCloud 路径不可达；
 *   3. VaultRegistry.accessFor 不实例化 CloudVaultAccess；
 *   4. CloudSyncService 不被 new、不订阅回调。
 *   历史注册表若已带 rootKind='cloud' 条目（理论上只可能来自曾打开开关的包），
 *   关闭态走 cloudFactoryDecision 的 'block' 显式降级，绝不静默读错目录。
 */

/** 库注册表 rootKind 第三态（与 Vault.ets / VaultAccess.ets 的字符串约定保持一致）。 */
export const CLOUD_ROOT_KIND: string = 'cloud';

/** 云库在云空间根下的分组目录：cloudFileDir/vaults/<id>（对照沙箱 filesDir/vaults/<id>）。 */
export const CLOUD_VAULTS_GROUP: string = 'vaults';

/** 云库清单文件名（位于 cloudFileDir/vaults/.cloud-manifest.json，点开头被文件树过滤）。 */
export const CLOUD_MANIFEST_NAME: string = '.cloud-manifest.json';

/**
 * 特性开关出厂默认值：false（默认隐身）。
 * 同时作为模块级运行态的初始值；运行态可由 setCloudSyncFeatureEnabled 翻转，
 * 持久化真源在 CloudFeaturePreferenceStore，本常量只表达「未读到偏好时的安全缺省」。
 */
const CLOUD_SYNC_FEATURE_ENABLED_DEFAULT: boolean = false;

/**
 * 模块级运行态：装配层冷启动注入 preferences 持久值，设置页翻转时同步更新。
 * 用模块级变量而非导出可变常量：所有调用方必须经 cloudSyncFeatureEnabled() 取值，
 * 便于单测用 override 注入而不污染全局态。
 */
let runtimeCloudSyncFeatureEnabled: boolean = CLOUD_SYNC_FEATURE_ENABLED_DEFAULT;

/**
 * 注入运行时开关态（仅装配层调用：Index 冷启动读偏好、设置页 onToggle）。
 * 纯赋值、无 IO、无副作用，保持本模块零 @kit import。
 */
export function setCloudSyncFeatureEnabled(enabled: boolean): void {
  runtimeCloudSyncFeatureEnabled = enabled === true;
}

/**
 * 纯函数判定入口，供装配层与单测共用。
 * @param override 单测注入的开关态；传 undefined（生产调用）时取模块级运行态。
 */
export function cloudSyncFeatureEnabled(override?: boolean): boolean {
  if (override !== undefined) {
    return override;
  }
  return runtimeCloudSyncFeatureEnabled;
}

/** 库管理页「华为云空间」入口卡是否可见：只由特性开关决定。 */
export function cloudEntryVisible(override?: boolean): boolean {
  return cloudSyncFeatureEnabled(override);
}

/** cloud 全屏状态页路由是否可达（Index topView 分流前的总闸）。 */
export function cloudRouteReachable(override?: boolean): boolean {
  return cloudSyncFeatureEnabled(override);
}

/**
 * 新建库对话框的「华为云空间」存储位置段选是否可用。
 * 特性开关关闭时整段不渲染；开关打开后，再由云空间开通态决定该选项是可用还是禁用
 * （未开通时禁用 + title 提示，见 v1.99 设计 §4；开通态由 CloudSyncState 状态机给）。
 */
export function cloudStorageOptionEnabled(override?: boolean): boolean {
  return cloudSyncFeatureEnabled(override);
}

/**
 * 注册表条目是否为云库（三字段判据，与 VaultRegistry.isExternalEntry 同构）。
 * 纯字符串判定，不含 IO；工厂分流与关闭态降级都用它。
 */
export function isCloudRootKind(rootKind?: string): boolean {
  return rootKind === CLOUD_ROOT_KIND;
}

/**
 * 关闭态遇到历史 cloud 条目的安全降级决策。
 *
 * 返回值语义：
 * - 'cloud'  特性打开：正常走 CloudVaultAccess 工厂分支；
 * - 'block'  特性关闭且条目是云库：禁止按沙箱路径静默解析（根目录不同，会读到不存在
 *            的 filesDir/vaults/<id> 或更糟的错位路径），上层应给「当前版本不支持云空间库」
 *            的可识别错误，而不是崩溃或读错位置。
 *
 * @param rootKind 注册表条目的 rootKind 字段（缺省视为沙箱老条目）
 * @param override 单测注入的开关态
 */
export function cloudFactoryDecision(rootKind?: string, override?: boolean): 'cloud' | 'block' | 'other' {
  if (!isCloudRootKind(rootKind)) {
    return 'other';
  }
  return cloudSyncFeatureEnabled(override) ? 'cloud' : 'block';
}
