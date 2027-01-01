/**
 * ShareWatermarkLogic.ets —— v2.84 长图 / PDF 水印纯逻辑（零 @kit / UI / this）。
 *
 * 设计真源：docs/releases/v2.84/需求文档.md D2–D6；原型 ?ui=2&vault=reading&review=watermark。
 * 署名是用户内容：不写日志 / 埋点 / 网络；渲染只走 textContent。
 */

/** 页脚水印估算的高度档（vp，与 mdpreview --s8 / --s3 / --caption / --leading 对齐）。 */
const WATERMARK_TOP_VP: number = 32;
const WATERMARK_PADDING_TOP_VP: number = 12;
const WATERMARK_BORDER_VP: number = 1;
const WATERMARK_LINE_HEIGHT_VP: number = 12 * 1.85;
const WATERMARK_PHONE_MARGIN_VP: number = 24;
const WATERMARK_WIDE_MARGIN_VP: number = 40;
const WATERMARK_WIDE_WIDTH_VP: number = 720;
const WATERMARK_ASCII_CHAR_VP: number = 7;
const WATERMARK_NON_ASCII_CHAR_VP: number = 12;

export class ShareWatermarkLogic {
  static readonly SIGNATURE_MAX_LENGTH: number = 20;
  static readonly BRAND_TEXT: string = '曜石笔记';
  static readonly SEPARATOR: string = ' · ';
  /** 水印基线高度（单行，含上边距 / 分隔线间距 / 边线 / 一行文字）。 */
  static readonly BASE_HEIGHT_VP: number =
    WATERMARK_TOP_VP + WATERMARK_PADDING_TOP_VP + WATERMARK_BORDER_VP + WATERMARK_LINE_HEIGHT_VP;
  static readonly LINE_HEIGHT_VP: number = WATERMARK_LINE_HEIGHT_VP;

  /** 规范化署名：换行 / 制表符换空格、去控制字符、去首尾空白、按码点截断到 20。 */
  static normalizeSignature(raw: string): string {
    const sanitized: string = ShareWatermarkLogic.sanitizeSignature(raw);
    const trimmed: string = sanitized.trim();
    return ShareWatermarkLogic.truncateCodePoints(trimmed, ShareWatermarkLogic.SIGNATURE_MAX_LENGTH);
  }

  /** 输入框实时钳制：同规范化清洗，但不做首尾 trim（避免打字中途吞空格），最多 20 码点。 */
  static clampSignatureInput(raw: string): string {
    const sanitized: string = ShareWatermarkLogic.sanitizeSignature(raw);
    return ShareWatermarkLogic.truncateCodePoints(sanitized, ShareWatermarkLogic.SIGNATURE_MAX_LENGTH);
  }

  /** 输入是否超出 20 码点或含被替换 / 丢弃的字符（用于显示「最多 20 个字」）。 */
  static isSignatureInputLimited(raw: string): boolean {
    const sanitized: string = ShareWatermarkLogic.sanitizeSignature(raw);
    if (sanitized.length !== raw.length) {
      return true;
    }
    return ShareWatermarkLogic.codePointLength(sanitized) > ShareWatermarkLogic.SIGNATURE_MAX_LENGTH;
  }

  /** 偏好里读到的署名是否合法：只接受已是规范化形态的值（非法回默认空）。 */
  static isStoredSignatureValid(raw: string): boolean {
    return raw === ShareWatermarkLogic.normalizeSignature(raw);
  }

  /** 偏好里读到的开关：只认 'false' 为关闭，其余（含非法值）回默认开启。 */
  static parseWatermarkEnabled(raw: string): boolean {
    return raw !== 'false';
  }

  /** 页脚文本：关闭空串；无署名「曜石笔记」；有署名「署名 · 曜石笔记」。 */
  static footerText(enabled: boolean, signature: string): string {
    if (!enabled) {
      return '';
    }
    const normalized: string = ShareWatermarkLogic.normalizeSignature(signature);
    if (normalized.length === 0) {
      return ShareWatermarkLogic.BRAND_TEXT;
    }
    return normalized + ShareWatermarkLogic.SEPARATOR + ShareWatermarkLogic.BRAND_TEXT;
  }

  /** 按水印状态估算长图页脚高度（vp）；关闭时返回 0，换行按实际行数累加。 */
  static estimateWatermarkHeightVp(enabled: boolean, signature: string, captureWidthVp: number): number {
    if (!enabled) {
      return 0;
    }
    const text: string = ShareWatermarkLogic.footerText(true, signature);
    const marginVp: number = captureWidthVp >= WATERMARK_WIDE_WIDTH_VP
      ? WATERMARK_WIDE_MARGIN_VP : WATERMARK_PHONE_MARGIN_VP;
    const availableWidthVp: number = Math.max(1, captureWidthVp - marginVp * 2);
    let textWidthVp: number = 0;
    let i: number = 0;
    while (i < text.length) {
      const code: number = text.charCodeAt(i);
      let step: number = 1;
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
        const next: number = text.charCodeAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          step = 2;
        }
      }
      textWidthVp += step === 1 && code <= 0x7F
        ? WATERMARK_ASCII_CHAR_VP : WATERMARK_NON_ASCII_CHAR_VP;
      i += step;
    }
    const lineCount: number = Math.max(1, Math.ceil(textWidthVp / availableWidthVp));
    return ShareWatermarkLogic.BASE_HEIGHT_VP +
      (lineCount - 1) * ShareWatermarkLogic.LINE_HEIGHT_VP;
  }

  /** 按 Unicode 码点计长度（代理对算 1）。 */
  static codePointLength(text: string): number {
    let count: number = 0;
    let i: number = 0;
    while (i < text.length) {
      const code: number = text.charCodeAt(i);
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
        const next: number = text.charCodeAt(i + 1);
        i += next >= 0xDC00 && next <= 0xDFFF ? 2 : 1;
      } else {
        i += 1;
      }
      count++;
    }
    return count;
  }

  private static sanitizeSignature(raw: string): string {
    let result: string = '';
    let i: number = 0;
    while (i < raw.length) {
      const code: number = raw.charCodeAt(i);
      if (code === 0x0A || code === 0x0D || code === 0x09) {
        result += ' ';
        i += 1;
        continue;
      }
      if (code < 0x20 || code === 0x7F || (code >= 0x80 && code <= 0x9F)) {
        i += 1;
        continue;
      }
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < raw.length) {
        const next: number = raw.charCodeAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          result += raw.substring(i, i + 2);
          i += 2;
          continue;
        }
      }
      result += raw.charAt(i);
      i += 1;
    }
    return result;
  }

  private static truncateCodePoints(text: string, maxLength: number): string {
    let count: number = 0;
    let i: number = 0;
    while (i < text.length && count < maxLength) {
      const code: number = text.charCodeAt(i);
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
        const next: number = text.charCodeAt(i + 1);
        i += next >= 0xDC00 && next <= 0xDFFF ? 2 : 1;
      } else {
        i += 1;
      }
      count++;
    }
    return text.substring(0, i);
  }
}
