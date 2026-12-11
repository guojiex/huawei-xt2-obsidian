/**
 * v2.15 Core Vision Kit 设备层（OCR / 图像超分 / 文搜图）。
 * - 三能力各自独立串行队列（Kit 不支持同进程并发同一特性，AQ4）。
 * - 生命周期：OCR 每次识别 init → recognizeText → release；超分每次 create → process →
 *   destroy（结果 PixelMap 由调用方在确认保存或取消时 release）；文搜图 init 一次复用，
 *   1013100003（能力更新）时 clearData 后重试一次。
 * - 红线：图片内容、识别文本、路径、相似度不进 hilog（硬约束 16），错误只带阶段与错误码。
 * - 效果与耗时验收为 XT2 真机项（Core Vision Kit 不支持模拟器，AQ4）。
 */
import { textRecognition, imageSuperResolution, textSearchImage, visionBase } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { CoreVisionLogic, SerialTaskQueue, VisionInputError, VISION_INPUT_KIND_SR_SIZE } from './CoreVisionLogic';
import { OcrBlockInput, OcrLineInput } from './CoreVisionTypes';

export interface SuperResPreview {
  /** 增强结果的展示 data URI（JPEG/PNG 编码）。 */
  dataUri: string;
  /** 持有增强 PixelMap 的内存句柄，确认保存 / 取消时归还。 */
  pixelMapId: number;
  width: number;
  height: number;
}

export class CoreVisionService {
  private static readonly OCR_QUEUE: SerialTaskQueue = new SerialTaskQueue();
  private static readonly SR_QUEUE: SerialTaskQueue = new SerialTaskQueue();
  private static readonly TSI_QUEUE: SerialTaskQueue = new SerialTaskQueue();
  private static nextPixelMapId: number = 1;
  private static pendingPixelMaps: Map<number, image.PixelMap> = new Map();
  private static textSearchReady: Promise<void> | null = null;
  private static base64: util.Base64Helper = new util.Base64Helper();

  /** OCR（15.2）：沙箱绝对路径 → 识别文本（TextLine 拼接、保留换行）。失败抛 Error。 */
  static async recognizeImageText(absolutePath: string): Promise<string> {
    return await CoreVisionService.OCR_QUEUE.run(async (): Promise<string> => {
      const source: image.ImageSource = image.createImageSource(absolutePath);
      try {
        return await CoreVisionService.recognizeTextFromSource(source);
      } finally {
        await source.release();
      }
    });
  }

  /**
   * OCR 字节入口（v2.23 23.1）：readBytes 字节 → 识别文本。
   * 外部授权库无绝对路径，统一 VaultAccess.readBytes 后走本入口（硬约束 14，不按 rootKind 分叉）。
   * 与路径版共用 OCR_QUEUE（Kit 不支持同进程并发同一特性，AQ4）。失败抛 Error。
   */
  static async recognizeImageTextFromBytes(buffer: ArrayBuffer): Promise<string> {
    return await CoreVisionService.OCR_QUEUE.run(async (): Promise<string> => {
      const source: image.ImageSource = image.createImageSource(buffer);
      try {
        return await CoreVisionService.recognizeTextFromSource(source);
      } finally {
        await source.release();
      }
    });
  }

  /** OCR 共用管线：尺寸门槛 → RGBA 解码 → init/recognize/release → 文本拼装。失败抛 Error。 */
  private static async recognizeTextFromSource(source: image.ImageSource): Promise<string> {
    const info: image.ImageInfo = await source.getImageInfo();
    if (!CoreVisionLogic.isOcrEligible(info.size.width, info.size.height)) {
      throw new Error('图片尺寸不适合文字识别');
    }
    const decodingOptions: image.DecodingOptions = {
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    };
    const pixelMap: image.PixelMap = await source.createPixelMap(decodingOptions);
    try {
      await textRecognition.init();
      let result: textRecognition.TextRecognitionResult;
      try {
        const visionInfo: textRecognition.VisionInfo = { pixelMap: pixelMap };
        result = await textRecognition.recognizeText(visionInfo);
      } finally {
        await textRecognition.release();
      }
      return CoreVisionLogic.assembleOcrText(CoreVisionService.toOcrBlockInputs(result.blocks));
    } finally {
      await pixelMap.release();
    }
  }

  /** 图像超分（15.3）：沙箱绝对路径 → 增强结果预览（data URI + 内存句柄），原文件不动。失败抛 Error。 */
  static async enhanceImage(absolutePath: string, preferPng: boolean): Promise<SuperResPreview> {
    return await CoreVisionService.SR_QUEUE.run(async (): Promise<SuperResPreview> => {
      const source: image.ImageSource = image.createImageSource(absolutePath);
      try {
        return await CoreVisionService.enhanceFromSource(source, preferPng);
      } finally {
        await source.release();
      }
    });
  }

  /**
   * 图像超分字节入口（v2.23 23.4）：readBytes 字节 → 增强结果预览，原文件不动。
   * 外部授权库无绝对路径，统一 VaultAccess.readBytes 后走本入口（硬约束 14，不按 rootKind 分叉）。
   * 与路径版共用 SR_QUEUE（Kit 不支持同进程并发同一特性，AQ4）。失败抛 Error。
   */
  static async enhanceImageFromBytes(buffer: ArrayBuffer,
    preferPng: boolean): Promise<SuperResPreview> {
    return await CoreVisionService.SR_QUEUE.run(async (): Promise<SuperResPreview> => {
      const source: image.ImageSource = image.createImageSource(buffer);
      try {
        return await CoreVisionService.enhanceFromSource(source, preferPng);
      } finally {
        await source.release();
      }
    });
  }

  /** 超分共用管线：尺寸门槛 → RGBA 解码 → create/process/destroy → data URI + 内存句柄登记。 */
  private static async enhanceFromSource(source: image.ImageSource,
    preferPng: boolean): Promise<SuperResPreview> {
    let inputPixelMap: image.PixelMap | null = null;
    let enhanced: image.PixelMap | null = null;
    try {
      const info: image.ImageInfo = await source.getImageInfo();
      if (!CoreVisionLogic.isSuperResEligible(info.size.width, info.size.height)) {
        // 可分类的本地门槛拒绝（AQ3：16px < 宽/高 < 2048px），UI 据此给确定性提示而非「请重试」。
        throw new VisionInputError(VISION_INPUT_KIND_SR_SIZE, '图片尺寸超出增强范围');
      }
      const decodingOptions: image.DecodingOptions = {
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      inputPixelMap = await source.createPixelMap(decodingOptions);
      const analyzer: imageSuperResolution.ImageSRAnalyzer =
        await imageSuperResolution.ImageSRAnalyzer.create();
      let response: imageSuperResolution.ISPResponse;
      try {
        const inputData: visionBase.InputData = { pixelMap: inputPixelMap };
        const request: visionBase.Request = { inputData: inputData };
        response = await analyzer.process(request);
      } finally {
        await analyzer.destroy();
      }
      enhanced = response.pixelMap;
      const enhancedInfo: image.ImageInfo = await enhanced.getImageInfo();
      const dataUri: string = await CoreVisionService.encodePixelMapToDataUri(enhanced, preferPng);
      const pixelMapId: number = CoreVisionService.nextPixelMapId;
      CoreVisionService.nextPixelMapId++;
      CoreVisionService.pendingPixelMaps.set(pixelMapId, enhanced);
      const preview: SuperResPreview = {
        dataUri: dataUri,
        pixelMapId: pixelMapId,
        width: enhancedInfo.size.width,
        height: enhancedInfo.size.height
      };
      enhanced = null;
      return preview;
    } finally {
      if (enhanced !== null) {
        await enhanced.release();
      }
      if (inputPixelMap !== null) {
        await inputPixelMap.release();
      }
    }
  }

  /** 取走增强结果用于保存（保存失败必须归还，见 discardEnhancedPixelMap）。 */
  static takeEnhancedPixelMap(pixelMapId: number): image.PixelMap | null {
    const pixelMap: image.PixelMap | undefined = CoreVisionService.pendingPixelMaps.get(pixelMapId);
    if (pixelMap === undefined) {
      return null;
    }
    CoreVisionService.pendingPixelMaps.delete(pixelMapId);
    return pixelMap;
  }

  /** 归还（取消保存 / 保存失败）时释放增强结果，防泄漏。 */
  static async discardEnhancedPixelMap(pixelMapId: number): Promise<void> {
    const pixelMap: image.PixelMap | null = CoreVisionService.takeEnhancedPixelMap(pixelMapId);
    if (pixelMap !== null) {
      await pixelMap.release();
    }
  }

  /**
   * v2.15 15.3：取走增强结果编码为字节并释放 PixelMap（句柄无论成败都不再持有）。
   * 增强结果缺失（已失效 / 已被取消）时返回空数组，调用方按失败处理。
   */
  static async takeEnhancedBytes(pixelMapId: number, preferPng: boolean): Promise<Uint8Array> {
    const pixelMap: image.PixelMap | null = CoreVisionService.takeEnhancedPixelMap(pixelMapId);
    if (pixelMap === null) {
      return new Uint8Array(0);
    }
    try {
      return await CoreVisionService.encodePixelMapToBytes(pixelMap, preferPng);
    } finally {
      await pixelMap.release();
    }
  }

  /** 增强结果 → 图片字节（保存附件用）。 */
  static async encodePixelMapToBytes(pixelMap: image.PixelMap, preferPng: boolean): Promise<Uint8Array> {
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      let packingOption: image.PackingOption = { format: 'image/jpeg', quality: 95 };
      if (preferPng) {
        packingOption = { format: 'image/png', quality: 100 };
      }
      const buffer: ArrayBuffer = await packer.packToData(pixelMap, packingOption);
      return new Uint8Array(buffer);
    } finally {
      await packer.release();
    }
  }

  /** 文搜图：附件入索引（15.4）。索引失败不阻塞调用方 —— 异常由调用方捕获记 RecentError。 */
  static async insertImageToIndex(absolutePath: string, vaultId: string): Promise<void> {
    return await CoreVisionService.TSI_QUEUE.run(async (): Promise<void> => {
      const scope: string = CoreVisionLogic.visionScopeForVault(vaultId);
      await CoreVisionService.ensureTextSearchReady();
      await CoreVisionService.retryOnCapabilityUpdated<void>(async (): Promise<void> => {
        await textSearchImage.insertImage(absolutePath, scope);
      });
    });
  }

  /** 文搜图：从索引移除（图片删除 / 移动 / 库删除时同步）。 */
  static async deleteImageFromIndex(absolutePath: string, vaultId: string): Promise<void> {
    return await CoreVisionService.TSI_QUEUE.run(async (): Promise<void> => {
      const scope: string = CoreVisionLogic.visionScopeForVault(vaultId);
      await CoreVisionService.ensureTextSearchReady();
      await CoreVisionService.retryOnCapabilityUpdated<void>(async (): Promise<void> => {
        await textSearchImage.deleteImage(absolutePath, scope);
      });
    });
  }

  /**
   * 文搜图：按查询词检索当前库（15.4），返回按相似度降序的命中列表。
   * 失败（服务异常等）抛 Error，调用方降级为「图片搜索不可用」提示。
   */
  static async searchImagesByText(query: string,
    vaultId: string): Promise<textSearchImage.ImageObject[]> {
    return await CoreVisionService.TSI_QUEUE.run(async (): Promise<textSearchImage.ImageObject[]> => {
      const scope: string = CoreVisionLogic.visionScopeForVault(vaultId);
      await CoreVisionService.ensureTextSearchReady();
      return await CoreVisionService.retryOnCapabilityUpdated<textSearchImage.ImageObject[]>(
        async (): Promise<textSearchImage.ImageObject[]> => {
          const results: textSearchImage.ImageObject[] = await textSearchImage.search(query, scope);
          const sorted: textSearchImage.ImageObject[] = results.slice();
          sorted.sort((a: textSearchImage.ImageObject, b: textSearchImage.ImageObject): number =>
            b.similarity - a.similarity);
          return sorted;
        });
    });
  }

  private static toOcrBlockInputs(blocks: textRecognition.TextBlock[]): OcrBlockInput[] {
    const inputs: OcrBlockInput[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const lines: textRecognition.TextLine[] = blocks[i].lines;
      const lineInputs: OcrLineInput[] = [];
      for (let j = 0; j < lines.length; j++) {
        const lineInput: OcrLineInput = { value: lines[j].value };
        lineInputs.push(lineInput);
      }
      const blockInput: OcrBlockInput = { lines: lineInputs };
      inputs.push(blockInput);
    }
    return inputs;
  }

  private static async ensureTextSearchReady(): Promise<void> {
    if (CoreVisionService.textSearchReady === null) {
      CoreVisionService.textSearchReady = textSearchImage.init().then((): void => {});
    }
    await CoreVisionService.textSearchReady;
  }

  /** 1013100003（能力更新，AQ2）：clearData 后重试一次；仍失败按普通失败抛出。 */
  private static async retryOnCapabilityUpdated<T>(action: () => Promise<T>): Promise<T> {
    try {
      return await action();
    } catch (error) {
      const err = error as BusinessError;
      if (typeof err.code !== 'number' || err.code !== 1013100003) {
        throw new Error(err.message);
      }
      await textSearchImage.clearData();
      return await action();
    }
  }

  private static async encodePixelMapToDataUri(pixelMap: image.PixelMap,
    preferPng: boolean): Promise<string> {
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      let packingOption: image.PackingOption = { format: 'image/jpeg', quality: 90 };
      if (preferPng) {
        packingOption = { format: 'image/png', quality: 100 };
      }
      const buffer: ArrayBuffer = await packer.packToData(pixelMap, packingOption);
      const prefix: string = preferPng ? 'data:image/png;base64,' : 'data:image/jpeg;base64,';
      return prefix + CoreVisionService.base64.encodeToStringSync(new Uint8Array(buffer));
    } finally {
      await packer.release();
    }
  }
}
