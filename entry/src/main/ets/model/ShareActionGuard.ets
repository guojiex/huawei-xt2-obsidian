/**
 * ShareActionGuard.ets —— 分享弹窗动作状态机收口（重构分析 2.3）。
 *
 * Share* 弹窗的动作都重复同一套「防重入 → 置忙 → 清错误 → 执行 → 失败映射 → 复位」样板。
 * 组件仍持有 @State sharing / preparing 与 errorMessage（ArkUI V1 只有组件内赋值才触发刷新），
 * 本类只收敛共享流程与 shareFailureMessage 映射，不改按钮文案、禁用条件或错误提示语义。
 */
import { ShareFailurePhase, shareFailureMessage } from './UserErrorMessages';

export class ShareActionGuard {
  /** 执行一次带 busy / error 状态机的分享动作；busy 期间再次调用直接返回。 */
  static async run(
    busy: boolean,
    setBusy: (busy: boolean) => void,
    clearError: () => void,
    setError: (message: string) => void,
    phase: ShareFailurePhase,
    action: () => Promise<void>
  ): Promise<void> {
    if (busy) {
      return;
    }
    setBusy(true);
    clearError();
    try {
      await action();
    } catch (error) {
      setError(shareFailureMessage(error, phase));
    } finally {
      setBusy(false);
    }
  }
}
