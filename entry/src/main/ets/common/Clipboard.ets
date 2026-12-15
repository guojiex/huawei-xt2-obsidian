/**
 * Clipboard.ets —— 纯文本复制的统一出口（重构分析 2.4 相邻去重：Index / BlockPropertyPanel /
 * VaultImagePaneView / SettingsView 四处逐字重复的 pasteboard 样板）。
 *
 * 收口三件事：取系统剪贴板 → 写入 text/plain → 成功 / 失败 toast。调用方只提供
 * 成功与失败文案，不再各自直连 @kit.BasicServicesKit 的 pasteboard。绝不向上抛出。
 */
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';

/**
 * 复制纯文本到系统剪贴板。
 * @param content 待写入文本（允许空串，语义由调用方在进入前自行门控）
 * @param successMessage 成功提示全文
 * @param failureMessage 失败提示全文
 * @param onFailure 可选失败回调（如错误记录埋点），在失败 toast 同一次 catch 内触发
 */
export async function copyPlainText(content: string,
  successMessage: string, failureMessage: string,
  onFailure?: () => void): Promise<void> {
  try {
    const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
    await board.setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content));
    promptAction.showToast({ message: successMessage });
  } catch (_error) {
    if (onFailure !== undefined) {
      onFailure();
    }
    promptAction.showToast({ message: failureMessage });
  }
}
