/**
 * v2.15 Core Vision Kit 纯逻辑层（node 可测，不依赖设备与 SDK）：
 * scope 映射（vaultId → 纯字母数字）、OCR 文本拼接、尺寸门槛、能力级串行队列。
 * SDK 事实见 docs/harmonyos/api_notes.md AQ 组。
 */
import { OcrBlockInput, OcrLineInput } from './CoreVisionTypes';

/**
 * 视觉输入在进入系统 Kit 前被本地门槛拒绝时抛出的可分类错误。
 * kind 为稳定机器码（UI 据此映射文案，不靠 message 字符串匹配）；
 * 不携带文件名 / 路径 / 图片内容，符合硬约束 16 隐私红线。
 */
export class VisionInputError extends Error {
  readonly kind: string;

  constructor(kind: string, message: string) {
    super(message);
    this.name = 'VisionInputError';
    this.kind = kind;
  }
}

/** 本地门槛拒绝类错误的稳定 kind 值（超分：宽或高 ≥ 2048px / ≤ 16px，AQ3）。 */
export const VISION_INPUT_KIND_SR_SIZE: string = 'sr_size_out_of_range';

export class CoreVisionLogic {
  /**
   * 超分失败 → 用户可见文案映射。
   * 尺寸门槛拒绝是确定性失败（重试无意义），给明确原因；其余系统失败保留可重试提示。
   */
  static superResFailureMessage(error: Object): string {
    if (error instanceof VisionInputError && error.kind === VISION_INPUT_KIND_SR_SIZE) {
      return '图片尺寸过大，增强仅支持边长 2048px 以内的图片';
    }
    return '增强失败，请重试';
  }

  /**
   * textSearchImage 的 scope 约束：1-32 位、仅字母数字（AQ2）。
   * vaultId 形如 `vault-<ts>-<n>`，剥离非字母数字后 ≈ 20 位，格式固定可逆。
   */
  static visionScopeForVault(vaultId: string): string {
    let scope: string = '';
    for (let i = 0; i < vaultId.length; i++) {
      const code: number = vaultId.charCodeAt(i);
      if ((code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122)) {
        scope += vaultId[i];
      }
    }
    if (scope.length === 0 || scope.length > 32) {
      throw new Error('INVALID_VISION_SCOPE');
    }
    return scope;
  }

  /** OCR 结果按 TextBlock → TextLine 两级拼接，行内取 TextLine.value，行间换行（15.2）。 */
  static assembleOcrText(blocks: OcrBlockInput[]): string {
    const lines: string[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const blockLines: OcrLineInput[] = blocks[i].lines;
      for (let j = 0; j < blockLines.length; j++) {
        const value: string = blockLines[j].value;
        if (value.length > 0) {
          lines.push(value);
        }
      }
    }
    return lines.join('\n');
  }

  /** textRecognition 输入门槛（AQ1）：100px < 高 < 15210、100px < 宽 < 10000、高宽比 ≤ 10:1。 */
  static isOcrEligible(width: number, height: number): boolean {
    if (width <= 100 || width >= 10000 || height <= 100 || height >= 15210) {
      return false;
    }
    const ratio: number = height >= width ? height / width : width / height;
    return ratio <= 10;
  }

  /** imageSuperResolution 输入门槛（AQ3）：16px < 高/宽 < 2048px。 */
  static isSuperResEligible(width: number, height: number): boolean {
    return width > 16 && width < 2048 && height > 16 && height < 2048;
  }
}

/**
 * 能力级串行队列：Kit 不支持同进程并发调用同一特性（AQ4），同一特性一次一张图。
 * 链式 Promise 实现先入先出；任务异常不破坏后续排队。
 */
export class SerialTaskQueue {
  private tail: Promise<void> = Promise.resolve();

  run<T>(task: () => Promise<T>): Promise<T> {
    const result: Promise<T> = this.tail.then(task);
    this.tail = result.then((): void => {}, (): void => {});
    return result;
  }
}
