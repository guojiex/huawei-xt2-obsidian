/**
 * v2.15 Core Vision Kit 类型定义（纯数据，供纯逻辑层与设备层共用）。
 * 字段名与本机 SDK d.ts 一致（docs/harmonyos/api_notes.md AQ 组）。
 */

/** OCR 输入的块/行形状（对应 SDK TextBlock/TextLine，只保留拼接用字段）。 */
export interface OcrLineInput {
  value: string;
}

export interface OcrBlockInput {
  lines: OcrLineInput[];
}

/** 文搜图命中项（设备层归一后）：库内相对路径 + 相似度 + 引用它的笔记（无引用为空串）。 */
export interface VisionImageHit {
  imageRelPath: string;
  similarity: number;
  noteRelPath: string;
}

/** 超分结果：增强 PixelMap 的内存句柄由设备层持有，这里只传给前端的展示数据。 */
export interface SuperResOutcome {
  ok: boolean;
  dataUri: string;
  message: string;
  pixelMapId: number;
}

/** OCR 结果：识别文本（ok 时非空）或失败提示。 */
export interface OcrOutcome {
  ok: boolean;
  text: string;
  message: string;
}
