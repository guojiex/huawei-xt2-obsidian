/**
 * SystemBarDevice.ets —— SystemBarController 的真机 window 适配端口
 *
 * v2.34（需求 34.1 / 34.4 / 34.6）。把 window.Window 的两个 Promise 接口收敛成
 * SystemBarPort，控制器保持纯逻辑可 vm 单测。所有鸿蒙调用只在本文件出现，
 * 接口名以 SDK 26.0.0.105 的 @ohos.window.d.ts 为准（api_notes.md AV1/AV2），
 * 不凭记忆写名（AGENTS.md 硬约束 18）。
 *
 * 多窗降级（34.7）：setWindowSystemBarProperties 仅全屏主窗口生效，分屏 / 悬浮窗 /
 * 自由多窗下会 reject 或不立即生效 —— 这里不吞状态码做特殊分支，reject 一律上抛给
 * 控制器，由控制器置 degraded 且不阻断业务；窗口回到全屏后的下一次诉求会自然重试。
 */
import { window } from '@kit.ArkUI';
import { SystemBarAppearance, SystemBarColors, SystemBarPort } from './SystemBarController';

export class DeviceSystemBarPort implements SystemBarPort {
  private readonly win: window.Window;
  /**
   * v2.42：沉浸态变化桥接到 AppStorage('systemBarsImmersive') 的回调，由 EntryAbility 注入。
   * 控制器保持纯逻辑零 @kit，AppStorage 调用只出现在装配层与本端口之间。
   */
  private readonly immersiveChange?: (immersive: boolean) => void;

  constructor(win: window.Window, onImmersiveChange?: (immersive: boolean) => void) {
    this.win = win;
    this.immersiveChange = onImmersiveChange;
  }

  onImmersiveChange(immersive: boolean): void {
    if (this.immersiveChange !== undefined) {
      this.immersiveChange(immersive);
    }
  }

  setBarEnable(names: Array<'status' | 'navigation'>): Promise<void> {
    // AV1：names 是要「保留」的栏；[] 全隐，['status','navigation'] 全显恢复。
    return this.win.setWindowSystemBarEnable(names);
  }

  setBarProperties(appearance: SystemBarAppearance): Promise<void> {
    // AV2：statusBarContentColor（hex）设置后 isStatusBarLightIcon 失效，故只给内容色 + 背景。
    const props: window.SystemBarProperties = {
      statusBarColor: appearance.statusBarColor,
      statusBarContentColor: SystemBarColors.contentHex(appearance.contentStyle)
    };
    return this.win.setWindowSystemBarProperties(props);
  }
}
