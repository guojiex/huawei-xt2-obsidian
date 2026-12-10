/**
 * CloudSystemSettings.ets —— 引导用户跳转「系统云空间设置」的纯逻辑收口（v2.38，需求 38.4 增补）
 *
 * 背景（用户 m07424）：App 内把云空间特性开关打开后，系统侧的应用级云同步开关仍然是关的，
 * 而该开关没有任何应用可调用的开通接口（api_notes AN5：无开通检测 / 代开 API），只能由用户
 * 在「系统设置 → 华为账号 → 云空间」里手动打开。所以开关翻转后必须主动把用户带到那个页面。
 *
 * 本模块只负责**跳转目标的常量、降级顺序与纯函数文案**，保持零 @kit import、零 UI import、
 * 零 IO，可直接进 node vm 单测；真正的 openLink / startAbility 调用在装配层（Index）按
 * nextCloudSystemSettingsTarget 给的顺序逐条尝试，全部失败再 toast 手动路径。
 *
 * 三个目标均来自华为开发者社区 / 论坛的公开资料（端云数据同步指南转载与预置应用跳转清单），
 * 尚未在 XT2 真机验证，api_notes AN6 标 ⚠️，38.6 探针阶段逐条实测后回填：
 * - deeplink：官方指南口径，云空间 App 注册的自定义 scheme，直接落到云空间首页；
 * - cloudApp：want 直连云空间 App 的 MainAbility（deeplink 无处理器时的兜底）；
 * - settings：系统设置应用详情页，parameters.pushParams 带本应用包名直达「应用信息」页。
 *
 * 隐私（硬约束 16）：本模块不接触任何笔记数据；settings 目标携带的只有应用自身包名。
 */

/** 跳转目标类型（装配层据此选 openLink 还是 startAbility）。 */
export type CloudSystemSettingsTargetKind = 'deeplink' | 'cloudApp' | 'settings';

/** 一个跳转目标的完整描述（纯数据，ArkTS 显式 interface，禁止无类型对象字面量）。 */
export interface CloudSystemSettingsTarget {
  kind: CloudSystemSettingsTargetKind;
  /** deeplink 目标的完整 URI；非 deeplink 目标为空串。 */
  uri: string;
  /** startAbility 目标的 bundleName；deeplink 目标为空串。 */
  bundleName: string;
  /** startAbility 目标的 abilityName；deeplink 目标为空串。 */
  abilityName: string;
  /** settings 目标应用详情页 URI；其余目标为空串。 */
  settingsUri: string;
}

/**
 * 云空间 Deeplink（官方端云数据同步指南「体验设计建议」给出的文字链）。
 * openLink 调用时必须 appLinkingOnly:false——true 只走 App Linking（https 验域），
 * 自定义 scheme 的 Deep Linking 不会被触发（OpenLinkOptions.d.ts 注释明确）。
 */
export const CLOUD_SPACE_DEEPLINK: string = 'hicloud://cloudDrive/getInfo?path=MainActivity';

/** 云空间 App 预置包名 / 入口 Ability（多篇预置应用跳转清单同文互证，待真机核实）。 */
export const CLOUD_SPACE_BUNDLE: string = 'com.huawei.hmos.clouddrive';
export const CLOUD_SPACE_ABILITY: string = 'MainAbility';

/** 系统设置 App 预置包名 / 入口 Ability（api_notes:2539 已记录 aa 全名）。 */
export const SETTINGS_BUNDLE: string = 'com.huawei.hmos.settings';
export const SETTINGS_ABILITY: string = 'com.huawei.hmos.settings.MainAbility';

/** 系统设置应用详情页的内部 URI（配合 parameters.pushParams = 本应用包名）。 */
export const SETTINGS_APP_INFO_URI: string = 'application_info_entry';

/**
 * 按「deeplink → 云空间 App → 系统设置应用详情页」给出降级顺序。
 * 纯函数、无副作用；bundleName 由装配层运行时传入（线上包与 dev 双包名不同，
 * 见 AGENTS.md 双包共存），不在本模块硬编码应用包名（硬约束 14 精神）。
 */
export function buildCloudSystemSettingsTargets(selfBundleName: string): CloudSystemSettingsTarget[] {
  const deeplink: CloudSystemSettingsTarget = {
    kind: 'deeplink',
    uri: CLOUD_SPACE_DEEPLINK,
    bundleName: '',
    abilityName: '',
    settingsUri: ''
  };
  const cloudApp: CloudSystemSettingsTarget = {
    kind: 'cloudApp',
    uri: '',
    bundleName: CLOUD_SPACE_BUNDLE,
    abilityName: CLOUD_SPACE_ABILITY,
    settingsUri: ''
  };
  const settings: CloudSystemSettingsTarget = {
    kind: 'settings',
    uri: '',
    bundleName: SETTINGS_BUNDLE,
    abilityName: SETTINGS_ABILITY,
    settingsUri: SETTINGS_APP_INFO_URI
  };
  return [deeplink, cloudApp, settings];
}

/** settings 目标 want 的 parameters 键名（值为本应用包名，独立成常量避免散写字符串）。 */
export const SETTINGS_PUSH_PARAMS_KEY: string = 'pushParams';

/** 取 settings 目标的 parameters（纯函数，装配层直接展开进 want）。 */
export function buildSettingsPushParams(selfBundleName: string): Record<string, string> {
  const params: Record<string, string> = {};
  params[SETTINGS_PUSH_PARAMS_KEY] = selfBundleName;
  return params;
}

/**
 * 全部跳转目标都失败时的兜底手动路径文案（toast 展示）。
 * 与 CLOUD_GUIDE_STEPS 第 2 步口径一致，避免两处文案漂移。
 */
export const CLOUD_SETTINGS_FALLBACK_HINT: string =
  '未能自动打开，请手动进入：系统设置 → 华为账号 → 云空间，找到「曜石笔记」开启同步';

/** 云同步页未开启态「去系统云空间开启」次按钮文案（组件不自行拼字符串）。 */
export const CLOUD_OPEN_SYSTEM_SETTINGS_LABEL: string = '去系统云空间开启';
