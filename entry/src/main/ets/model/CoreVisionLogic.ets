/**
 * v2.15 Core Vision Kit 纯逻辑层（node 可测，不依赖设备与 SDK）：
 * scope 映射（vaultId → 纯字母数字）、OCR 文本拼接、尺寸门槛、能力级串行队列。
 * SDK 事实见 docs/harmonyos/api_notes.md AQ 组。
 */
import { OcrBlockInput, OcrLineInput } from './CoreVisionTypes';

export class CoreVisionLogic {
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
