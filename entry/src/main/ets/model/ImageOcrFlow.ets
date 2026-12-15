/**
 * ImageOcrFlow.ets —— 查看器图片「提取文字」请求的设备侧流程
 * （Index.ets 服务编排层抽取，重构分析 6.5 延伸，范式对齐 VaultImageSearchFlow）。
 *
 * 流程：当前笔记可用性门控 → 库内相对路径解析沙箱绝对路径（外部库自然失败）→
 * CoreVisionService 识别 → 结果经 PreviewBridge 回推。识别失败正文零改动，
 * 失败细节不跨桥（隐私红线，硬约束 16），只给通用文案。
 */
import { VaultRegistry } from './VaultRegistry';
import { CoreVisionService } from './CoreVisionService';
import { BridgeCodec } from '../common/BridgeCodec';
import { vaultAbsolutePathFor } from '../common/VaultPaths';
import { PreviewBridge } from '../components/PreviewWebView';

/**
 * 处理一次 OCR 请求；任何失败都经 bridge 回推 ok=false，绝不向上抛出。
 * @param bridge 来源预览栏的桥接句柄（由调用方按 pane 解析后注入）
 * @param vaultId 当前库 id；notePath 当前笔记路径，任一为空即拒绝
 */
export async function handleImageOcrRequest(registry: VaultRegistry, bridge: PreviewBridge,
  requestId: number, vaultId: string, notePath: string, relPath: string): Promise<void> {
  if (vaultId.length === 0 || notePath.length === 0) {
    bridge.deliverImageOcrResult(requestId, false, '', BridgeCodec.encode('当前笔记不可用'));
    return;
  }
  const absPath: string | null = vaultAbsolutePathFor(registry, vaultId, relPath);
  if (absPath === null || absPath.length === 0) {
    bridge.deliverImageOcrResult(requestId, false, '', BridgeCodec.encode('图片不可用，无法识别'));
    return;
  }
  try {
    const text: string = await CoreVisionService.recognizeImageText(absPath);
    bridge.deliverImageOcrResult(requestId, true, BridgeCodec.encode(text), '');
  } catch (_error) {
    // 识别失败正文零改动；失败细节不跨桥（隐私红线，硬约束 16）。
    bridge.deliverImageOcrResult(requestId, false, '', BridgeCodec.encode('识别失败，请重试'));
  }
}
