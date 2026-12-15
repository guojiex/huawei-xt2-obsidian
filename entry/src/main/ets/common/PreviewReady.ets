/**
 * PreviewReady.ets —— 等待预览 bridge 就绪的带超时 Promise（纯工具，不依赖组件）。
 * 页面刚起来 / 后台回前台时，同步动作前先给预览一个就绪机会；就绪与超时谁先到都
 * resolve，绝不 reject——调用方语义是「最多等这么久」，不是强制就绪。
 */
import { PreviewBridge } from '../components/PreviewWebView';

/** 等预览页就绪（默认上限 1.5s），超时也正常返回。 */
export function waitForPreviewReady(preview: PreviewBridge, timeoutMs: number = 1500): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    let settled: boolean = false;
    const finish = (): void => {
      if (settled) {
        return;
      }
      settled = true;
      resolve();
    };
    const timerId: number = setTimeout(finish, timeoutMs);
    preview.waitUntilReady().then((): void => {
      clearTimeout(timerId);
      finish();
    });
  });
}
