/**
 * ExternalPickers.ets —— 外部目录「系统 Picker + fileShare」设备适配器的单一真源
 *
 * 代码重构分析 2.1（2026-12-04）合并的产物：原先探针侧（ExternalDirProbeDevice 的
 * DeviceDirPicker / DeviceFileShare）与产品侧（ExternalVaultAuthorizationDevice 的
 * DeviceExternalDirectoryPicker / DeviceExternalFileShare）是两对逐字双胞胎，
 * 现在同一套系统 API 交互只在这一份实现里发生：
 *
 * - `picker.DocumentViewPicker.select(options)` → `DocumentSelectMode.FOLDER`
 *   （@ohos.file.picker，since 9 / FOLDER since 11，syscap FOLDER_SELECTION_SYSCAP）
 * - `persistPermission` / `activatePermission` / `checkPersistentPermission` /
 *   `revokePermission`（@ohos.fileshare，全部要求 FILE_ACCESS_PERSIST），
 *   方法内动态 import，冷启动时不加载（2026-11-15 优化，XT2 trace）。
 *
 * 两个类同时实现探针端口（ExternalDirPickerLike / FileShareLike）与产品端口
 * （ExternalDirectoryPickerPort / ExternalFileSharePort）；端口策略类型已统一到
 * ExternalDirectoryPolicy —— ArkTS 禁结构化类型（api_notes T9），公共形态靠这层
 * 统一而不是字段巧合。
 */
import { common } from '@kit.AbilityKit';
import picker from '@ohos.file.picker';
import {
  ExternalDirectoryPickerPort, ExternalFileSharePort, ExternalDirectoryPolicy
} from '../ExternalVaultAuthorization';
import { ExternalDirPickerLike, FileShareLike } from '../ExternalDirProbe';

/** Picker 侧：真实的目录选择（maxSelectNumber=1，SDK 注释明示目录一次只能选一个）。 */
export class DeviceFolderPicker implements ExternalDirectoryPickerPort, ExternalDirPickerLike {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async selectFolder(): Promise<string[]> {
    const options: picker.DocumentSelectOptions = {
      maxSelectNumber: 1,
      selectMode: picker.DocumentSelectMode.FOLDER
    };
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(this.context);
    return await documentPicker.select(options);
  }
}

/** fileshare 侧：持久授权四件套（权限已声明且 XT2 实测已授予，见 api_notes T2）。 */
export class DeviceSystemFileShare implements ExternalFileSharePort, FileShareLike {
  private async shareModule(): Promise<ESObject> {
    const mod: ESObject = await import('@ohos.fileshare');
    return mod.default;
  }

  async persistPermission(policies: ExternalDirectoryPolicy[]): Promise<void> {
    const fileShare: ESObject = await this.shareModule();
    const fn: (policies: ExternalDirectoryPolicy[]) => Promise<void> = fileShare.persistPermission;
    await fn(policies);
  }

  async activatePermission(policies: ExternalDirectoryPolicy[]): Promise<void> {
    const fileShare: ESObject = await this.shareModule();
    const fn: (policies: ExternalDirectoryPolicy[]) => Promise<void> = fileShare.activatePermission;
    await fn(policies);
  }

  async checkPersistentPermission(policies: ExternalDirectoryPolicy[]): Promise<boolean[]> {
    const fileShare: ESObject = await this.shareModule();
    const fn: (policies: ExternalDirectoryPolicy[]) => Promise<boolean[]> = fileShare.checkPersistentPermission;
    return await fn(policies);
  }

  async revokePermission(policies: ExternalDirectoryPolicy[]): Promise<void> {
    const fileShare: ESObject = await this.shareModule();
    const fn: (policies: ExternalDirectoryPolicy[]) => Promise<void> = fileShare.revokePermission;
    await fn(policies);
  }
}
