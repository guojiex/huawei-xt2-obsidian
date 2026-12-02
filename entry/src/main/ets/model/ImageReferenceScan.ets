/**
 * v2.15 图片 Markdown 引用扫描 / 替换 / 反查（纯逻辑，node 可测）。
 * 解析语义与 web/mdpreview 侧 resolveVaultImagePath 一致：decodeURIComponent + 按 '/'
 * 归一（吃掉 '.' 与 '..' 段），保证同一图片的原始 / 编码 / 尖括号引用都归一到库内路径。
 * 逐行扫描并跳过围栏代码块，避免把代码示例里的图片语法当成真实引用。
 */

export interface ImageRefScanHit {
  /** 引用解析出的库内相对路径。 */
  vaultPath: string;
  /** 目标串在整篇内容中的区间 [destinationStart, destinationEnd)。 */
  destinationStart: number;
  destinationEnd: number;
  /** 是否尖括号形式 `![alt](<dest>)`。 */
  angle: boolean;
}

export class ImageReferenceScan {
  /** 库内相对路径 → 库内规范化路径（decode + '.'/'..' 归一）。 */
  static resolveReference(noteDir: string, destination: string): string {
    let decoded: string = destination;
    try {
      decoded = decodeURIComponent(destination);
    } catch {
      // 残缺的百分号转义原样保留，与 web 侧行为一致。
    }
    const base: string = noteDir.length > 0 ? noteDir + '/' + decoded : decoded;
    const segments: string[] = [];
    const parts: string[] = base.split('/');
    for (let i = 0; i < parts.length; i++) {
      const segment: string = parts[i];
      if (segment.length === 0 || segment === '.') {
        continue;
      }
      if (segment === '..') {
        segments.pop();
        continue;
      }
      segments.push(segment);
    }
    return segments.join('/');
  }

  /** 扫描整篇内容中的图片引用；跳过围栏代码块（``` / ~~~ 切换）。 */
  static scan(content: string, noteDir: string): ImageRefScanHit[] {
    const hits: ImageRefScanHit[] = [];
    let inFence: boolean = false;
    let fenceMarker: string = '';
    let offset: number = 0;
    let lineRest: string = content;
    while (lineRest.length > 0 || content.length === 0) {
      let lineBreak: number = lineRest.indexOf('\n');
      let line: string = lineBreak >= 0 ? lineRest.substring(0, lineBreak) : lineRest;
      const trimmed: string = line.replace(/^[ \t]{0,3}/, '');
      if (inFence) {
        if (trimmed.startsWith(fenceMarker)) {
          inFence = false;
        }
      } else if (trimmed.startsWith('```')) {
        inFence = true;
        fenceMarker = '```';
      } else if (trimmed.startsWith('~~~')) {
        inFence = true;
        fenceMarker = '~~~';
      } else {
        ImageReferenceScan.scanLine(line, offset, noteDir, hits);
      }
      if (lineBreak < 0) {
        break;
      }
      offset += lineBreak + 1;
      lineRest = lineRest.substring(lineBreak + 1);
    }
    return hits;
  }

  /** 内容是否引用了指定库内路径的图片（反查；QuickSwitcher 图片命中段用）。 */
  static isReferenced(content: string, noteDir: string, vaultPath: string): boolean {
    const hits: ImageRefScanHit[] = ImageReferenceScan.scan(content, noteDir);
    for (let i = 0; i < hits.length; i++) {
      if (hits[i].vaultPath === vaultPath) {
        return true;
      }
    }
    return false;
  }

  /**
   * 把内容中对 fromVaultPath 的全部引用目标替换为 toVaultPath 的引用
   *（保持各引用原有的尖括号 / 明文风格）；无命中返回原文。
   */
  static updateReferences(content: string, noteDir: string, fromVaultPath: string,
    toVaultPath: string): string {
    const hits: ImageRefScanHit[] = ImageReferenceScan.scan(content, noteDir);
    let result: string = '';
    let cursor: number = 0;
    let replaced: boolean = false;
    for (let i = 0; i < hits.length; i++) {
      const hit: ImageRefScanHit = hits[i];
      if (hit.vaultPath !== fromVaultPath) {
        continue;
      }
      const encoded: string = ImageReferenceScan.encodeDestination(noteDir, toVaultPath);
      // angle 命中的区间为 [destinationStart, destinationEnd) =「<目标」，不含收尾 '>'，
      // 替换串只补前缀 '<'，原 '>' 留在区间后保持配对；明文命中区间即目标本身。
      const replacement: string = hit.angle ? '<' + encoded : encoded;
      result += content.substring(cursor, hit.destinationStart) + replacement;
      cursor = hit.destinationEnd;
      replaced = true;
    }
    if (!replaced) {
      return content;
    }
    return result + content.substring(cursor);
  }

  /** 库内路径 → 相对 noteDir 的编码目标串（不 escaping 括号由调用方按风格处理）。 */
  static encodeDestination(noteDir: string, vaultPath: string): string {
    const prefix: string = noteDir.length > 0 ? noteDir + '/' : '';
    let relative: string = vaultPath;
    if (prefix.length > 0 && vaultPath.startsWith(prefix)) {
      relative = vaultPath.substring(prefix.length);
    } else if (prefix.length > 0) {
      // 不在笔记目录下：用 '..' 段回退到共同祖先（与 resolveReference 的归一互逆）。
      const noteSegments: string[] = noteDir.split('/');
      const pathSegments: string[] = vaultPath.split('/');
      let common: number = 0;
      while (common < noteSegments.length && common < pathSegments.length - 1 &&
        noteSegments[common] === pathSegments[common]) {
        common++;
      }
      const ups: string[] = [];
      for (let i = common; i < noteSegments.length; i++) {
        ups.push('..');
      }
      const downs: string[] = [];
      for (let i = common; i < pathSegments.length; i++) {
        downs.push(pathSegments[i]);
      }
      relative = ups.concat(downs).join('/');
    }
    const encoded: string[] = relative.split('/');
    for (let i = 0; i < encoded.length; i++) {
      encoded[i] = encodeURIComponent(encoded[i]);
    }
    let result: string = encoded.join('/');
    if (!hit_isAngleSafe(result)) {
      result = result.replace(/\(/g, '%28').replace(/\)/g, '%29');
    }
    return result;
  }

  private static scanLine(line: string, lineOffset: number, noteDir: string,
    hits: ImageRefScanHit[]): void {
    const length: number = line.length;
    let i: number = 0;
    while (i < length) {
      if (line[i] !== '!' || i + 1 >= length || line[i + 1] !== '[') {
        i++;
        continue;
      }
      const labelStart: number = i + 2;
      let labelEnd: number = -1;
      let j: number = labelStart;
      while (j < length) {
        if (line[j] === '\\') {
          j += 2;
          continue;
        }
        if (line[j] === '[') {
          break;
        }
        if (line[j] === ']') {
          labelEnd = j;
          break;
        }
        j++;
      }
      if (labelEnd < 0 || labelEnd + 1 >= length || line[labelEnd + 1] !== '(') {
        i++;
        continue;
      }
      const destStartIndex: number = labelEnd + 2;
      if (destStartIndex < length && line[destStartIndex] === '<') {
        let close: number = -1;
        let m: number = destStartIndex + 1;
        while (m < length) {
          if (line[m] === '\\') {
            m += 2;
            continue;
          }
          if (line[m] === '<' || line[m] === '\n') {
            break;
          }
          if (line[m] === '>') {
            close = m;
            break;
          }
          m++;
        }
        if (close > 0 && close + 1 < length && line[close + 1] === ')') {
          const destination: string = line.substring(destStartIndex + 1, close);
          hits.push({
            vaultPath: ImageReferenceScan.resolveReference(noteDir, destination),
            destinationStart: lineOffset + destStartIndex,
            destinationEnd: lineOffset + close,
            angle: true
          });
          i = close + 2;
          continue;
        }
        i++;
        continue;
      }
      let close: number = -1;
      let m: number = destStartIndex;
      while (m < length) {
        if (line[m] === '\\') {
          m += 2;
          continue;
        }
        if (line[m] === '(' || /\s/.test(line[m])) {
          break;
        }
        if (line[m] === ')') {
          close = m;
          break;
        }
        m++;
      }
      if (close > destStartIndex) {
        const destination: string = line.substring(destStartIndex, close);
        hits.push({
          vaultPath: ImageReferenceScan.resolveReference(noteDir, destination),
          destinationStart: lineOffset + destStartIndex,
          destinationEnd: lineOffset + close,
          angle: false
        });
        i = close + 1;
        continue;
      }
      i++;
    }
  }
}

/** 明文目标含未转义括号时按编码处理，避免替换后破坏语法。 */
function hit_isAngleSafe(value: string): boolean {
  return value.indexOf('(') < 0 && value.indexOf(')') < 0;
}
