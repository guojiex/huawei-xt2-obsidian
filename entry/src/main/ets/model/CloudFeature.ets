/**
 * CloudFeature.ets —— 华为云空间同步特性的**唯一开关收口**（v2.38，需求 38.1）
 *
 * 交付策略（docs/releases/v2.38/需求文档.md §1.1，2026-12-09 用户拍板）：
 * 云空间端侧能力全量实现，但默认对用户隐身。本模块是编译期特性开关，
 * 默认 false；真机探针（需求 38.6）全部通过后，单独一次提交把默认值翻为 true。
 *
 * 设计约束：
 * - **纯逻辑、零 @kit import、零 UI import**：可直接进 node vm 单测
 *   （同 SystemBarController.ets / FormatDockPolicy.ets 惯例）。
 * - 开关条件只允许出现在**装配 / 路由 / 入口可见性**三类位置，禁止散进
 *   编辑 / 预览 / 文件树等业务上层（硬约束 14：上层不按 rootKind 分叉）。
 * - 不做远程下发、不做运行时翻转：本版是编译期常量，便于 tree-shaking 与
 *   「关闭态零暴露面」的源码断言。要灰度另立项。
 * - 关闭态的硬保证（逐条有 test_v2_38_cloud_feature.mjs 守护）：
 *   1. 库管理不渲染「华为云空间」入口卡，cloud 全屏页路由不可达；
 *   2. 新建库对话框不渲染存储位置段选，createCloud 路径不可达；
 *   3. VaultRegistry.accessFor 不实例化 CloudVaultAccess；
 *   4. CloudSyncService 不被 new、不订阅回调。
 *   历史注册表若已带 rootKind='cloud' 条目（理论上只可能来自曾打开开关的内测包），
 *   关闭态走 safeCloudEntryWhenDisabled 显式降级，绝不静默读错目录。
 */

/** 库注册表 rootKind 第三态（与 Vault.ets / VaultAccess.ets 的字符串约定保持一致）。 */
export const CLOUD_ROOT_KIND: string = 'cloud';

/** 云库在云空间根下的分组目录：cloudFileDir/vaults/<id>（对照沙箱 filesDir/vaults/<id>）。 */
export const CLOUD_VAULTS_GROUP: string = 'vaults';

/** 云库清单文件名（位于 cloudFileDir/vaults/.cloud-manifest.json，点开头被文件树过滤）。 */
export const CLOUD_MANIFEST_NAME: string = '.cloud-manifest.json';

/**
 * 特性总开关默认值。
 * false = 默认隐身（当前发布口径）；38.6 真机探针通过后改为 true，单独提交。
 */
const CLOUD_SYNC_FEATURE_ENABLED_DEFAULT: boolean = false;

/**
 * 纯函数判定入口，供装配层与单测共用。
 * 不直接 export 可变常量：所有调用方经函数取值，单测可注入 override 验证两态。
 */
export function cloudSyncFeatureEnabled(override?: boolean): boolean {
  if (override !== undefined) {
    return override;
  }
  return CLOUD_SYNC_FEATURE_ENABLED_DEFAULT;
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
