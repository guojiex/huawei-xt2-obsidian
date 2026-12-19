/**
 * v2.69 AGC 远程配置 SDK 的客户端接入配置校验。
 *
 * 本模块是纯逻辑：只解析调用方已读到的文本，不读文件、不调用 SDK、不读取任何配置项。
 * 四项 AGC 客户端标识必须都是非空字符串，否则不调用 initialize，避免半套凭据启动 SDK。
 */

export interface RemoteConfigClientConfig {
  productId: string;
  appId: string;
  clientId: string;
  apiKey: string;
}

interface RemoteConfigClientConfigRaw {
  productId?: string;
  appId?: string;
  clientId?: string;
  apiKey?: string;
}

/** 应用私有原始资源中的实际配置文件；文件内容含客户端标识，不提交到 Git。 */
export const REMOTE_CONFIG_CLIENT_CONFIG_FILE: string = 'agc_remote_config.json';

function usableRemoteConfigValue(value: string | undefined): string {
  if (typeof value !== 'string') {
    return '';
  }
  return value.trim();
}

/** 解析失败或四项不全返回 null；成功返回去首尾空白后的新对象。 */
export function parseRemoteConfigClientConfig(raw: string): RemoteConfigClientConfig | null {
  if (raw.trim().length === 0) {
    return null;
  }
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(raw) as Object;
  } catch (error) {
    return null;
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return null;
  }
  const candidate: RemoteConfigClientConfigRaw = parsed as RemoteConfigClientConfigRaw;
  const productId: string = usableRemoteConfigValue(candidate.productId);
  const appId: string = usableRemoteConfigValue(candidate.appId);
  const clientId: string = usableRemoteConfigValue(candidate.clientId);
  const apiKey: string = usableRemoteConfigValue(candidate.apiKey);
  if (productId.length === 0 || appId.length === 0 || clientId.length === 0 || apiKey.length === 0) {
    return null;
  }
  const config: RemoteConfigClientConfig = {
    productId: productId,
    appId: appId,
    clientId: clientId,
    apiKey: apiKey
  };
  return config;
}
