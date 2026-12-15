/**
 * CloudSettingsFlow.ets —— 跳转系统云空间设置的设备侧流程（Index.ets 服务编排层抽取，
 * 重构分析 1.4 延伸：零 this 自包含流程，范式对齐 ZipImportFlow / VaultStatsFlow）。
 *
 * 降级链目标构造仍在零依赖的 CloudSystemSettings（可 Node 裸跑）；本模块是唯一把
 * @kit 跳转能力（openLink / startAbility / bundleManager）接进该降级链的转译点，
 * 与 CloudSyncDevice 同分界线。运行时读取自身包名（线上包 / dev 包名不同，不硬编码），
 * 三档全部失败时走 promptAction 兜底提示。
 */
import { bundleManager, common, OpenLinkOptions, Want } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { VaultRegistry } from './VaultRegistry';
import {
  buildCloudSystemSettingsTargets,
  buildSettingsPushParams,
  CloudSystemSettingsTarget,
  CLOUD_SETTINGS_FALLBACK_HINT
} from './CloudSystemSettings';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudSettingsFlow';

/**
 * 按 CloudSystemSettings 的固定降级链逐条尝试：hicloud deeplink → 云空间 App →
 * 系统设置应用详情页。任一档成功即返回；全部失败弹兜底手动路径提示。绝不抛出。
 */
export async function openSystemCloudSettings(registry: VaultRegistry): Promise<void> {
  const context: common.UIAbilityContext = registry.abilityContext();
  // 运行时取本应用包名（线上包 / dev 调试包包名不同，不硬编码，硬约束 14 精神）
  let selfBundleName: string = '';
  try {
    const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
    selfBundleName = info.name;
  } catch (error) {
    const err = error as BusinessError;
    hilog.warn(DOMAIN, TAG, '读取自身包名失败 code=%{public}d message=%{public}s',
      err.code, err.message);
  }
  const targets: CloudSystemSettingsTarget[] = buildCloudSystemSettingsTargets(selfBundleName);
  for (const target of targets) {
    try {
      if (target.kind === 'deeplink') {
        // 自定义 scheme 必须关闭 appLinkingOnly，否则只走 https App Linking，深链不触发
        const options: OpenLinkOptions = { appLinkingOnly: false };
        await context.openLink(target.uri, options);
        return;
      }
      if (target.kind === 'cloudApp') {
        const want: Want = {
          bundleName: target.bundleName,
          abilityName: target.abilityName
        };
        await context.startAbility(want);
        return;
      }
      // settings：系统设置应用详情页，pushParams 带本应用包名直达「应用信息」
      const want: Want = {
        bundleName: target.bundleName,
        abilityName: target.abilityName,
        uri: target.settingsUri,
        parameters: buildSettingsPushParams(selfBundleName)
      };
      await context.startAbility(want);
      return;
    } catch (error) {
      const err = error as BusinessError;
      // 16000019 无匹配 ability / 无 deeplink 处理器属预期降级场景，记 warn 后尝试下一档
      hilog.warn(DOMAIN, TAG,
        '云空间设置跳转失败 kind=%{public}s code=%{public}d message=%{public}s',
        target.kind, err.code, err.message);
    }
  }
  promptAction.showToast({ message: CLOUD_SETTINGS_FALLBACK_HINT });
}
