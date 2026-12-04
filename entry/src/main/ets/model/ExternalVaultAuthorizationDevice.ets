/** ExternalVaultAuthorizationDevice.ets —— v1.5 15.1 系统 API 适配层。
 *  2026-11-15 冷启动优化（XT2 trace）：fileShare（@ohos.fileshare）改方法内动态 import，
 *  只在真正走外部目录授权时才加载；picker 改直连子模块，不再拉起 CoreFileKit 全 barrel。
 *  2026-12-04 起 Picker / fileShare 的真实实现由 model/external/ExternalPickers.ets
 *  单一真源提供（代码重构分析 2.1：与探针侧逐字双胞胎合并），本文件只保留组装工厂。 */
import { common } from '@kit.AbilityKit';
import {
  ExternalVaultAuthorizationService, FOLDER_SELECTION_SYSCAP
} from './ExternalVaultAuthorization';
import { DeviceFolderPicker, DeviceSystemFileShare } from './external/ExternalPickers';

export function createExternalVaultAuthorization(context: common.UIAbilityContext): ExternalVaultAuthorizationService {
  return new ExternalVaultAuthorizationService(
    new DeviceFolderPicker(context),
    new DeviceSystemFileShare(),
    (): boolean => canIUse(FOLDER_SELECTION_SYSCAP)
  );
}
