import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import RemoteConfig, { RemoteConfigOptions } from '@hw-agconnect/remote-config';
import {
  parseRemoteConfigClientConfig,
  RemoteConfigClientConfig,
  REMOTE_CONFIG_CLIENT_CONFIG_FILE
} from './RemoteConfigClientConfig';

const DOMAIN = 0x0000;
const TAG = 'RemoteConfigSdk';

/**
 * v2.69：仅做远程配置 SDK 的启动初始化边界。
 *
 * 本版不调用 fetch / applyDefault / loadLastFetched / getValue / getMergedAll 等任何
 * 配置读取或应用接口；成功初始化不会改变 App 行为。真实 AGC 客户端标识只从本机
 * rawfile 配置读取，缺失或无效时直接跳过，不把凭据写入日志。
 *
 * @returns 是否调用了官方 initialize；false 表示未配置、配置无效或初始化抛错。
 */
export function initializeRemoteConfigSdk(context: common.UIAbilityContext): boolean {
  let raw: string = '';
  try {
    const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(REMOTE_CONFIG_CLIENT_CONFIG_FILE);
    raw = new util.TextDecoder().decodeToString(bytes);
  } catch (error) {
    const err = error as BusinessError;
    hilog.info(DOMAIN, TAG, 'skip remote config: local client config unreadable, code=%{public}d', err.code ?? -1);
    return false;
  }
  const config: RemoteConfigClientConfig | null = parseRemoteConfigClientConfig(raw);
  if (config === null) {
    hilog.warn(DOMAIN, TAG, 'skip remote config: local client config missing required fields');
    return false;
  }
  const options: RemoteConfigOptions = {
    context: context,
    regin: 'CN',
    reginBack: 'CN_back',
    agcgwAllRegin: 'connect-drcn.dbankcloud.cn',
    agcgwAllReginBack: 'connect-drcn.hispace.hicloud.com',
    websocketgwAllRegin: 'connect-ws-drcn.hispace.dbankcloud.cn',
    websocketgwAllReginBack: 'connect-ws-drcn.hispace.dbankcloud.com',
    storageUrlRegin: 'https://agc-storage-drcn.platform.dbankcloud.cn',
    storageUrlReginBack: 'https://agc-storage-drcn.cloud.huawei.com.cn',
    agcgwUrl: 'connect-drcn.dbankcloud.cn',
    productId: config.productId,
    appId: config.appId,
    clientId: config.clientId,
    apiKey: config.apiKey
  };
  try {
    RemoteConfig.initialize(options);
    hilog.info(DOMAIN, TAG, 'remote config SDK initialized; config loading is not enabled in v2.69');
    return true;
  } catch (error) {
    const err = error as BusinessError;
    hilog.warn(DOMAIN, TAG, 'remote config SDK initialize failed, code=%{public}d', err.code ?? -1);
    return false;
  }
}
