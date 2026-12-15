/**
 * ImageAnchor.ets —— 预览图片锚点的源码区间解析（纯函数 + 一次失效提示）。
 * 从 pages/Index.ets 外移，供图片工具条 / 删除 / 替换链路共用；
 * 锚点类型定义仍在 PreviewWebView，本模块只做区间判定。
 */
import { promptAction } from '@kit.ArkUI';
import { PreviewImageActionAnchor } from '../components/PreviewWebView';

/**
 * 解析图片在笔记源码中的精确区间：优先行内区间，无标注时退回块区间。
 * 两者都非法时提示并返回 [-1, -1]，由调用方中止后续动作。
 */
export function resolveImageSourceRange(pane: string, anchor: PreviewImageActionAnchor): number[] {
  const blockFrom: number = anchor.from;
  const blockTo: number = anchor.to;
  if (anchor.inlineIndex >= 0 && anchor.itemFrom >= 0 && anchor.itemTo > anchor.itemFrom &&
    anchor.itemFrom >= blockFrom && anchor.itemTo <= blockTo) {
    return [anchor.itemFrom, anchor.itemTo];
  }
  if (blockFrom >= 0 && blockTo > blockFrom) {
    return [blockFrom, blockTo];
  }
  promptAction.showToast({ message: '图片定位信息已失效，请重新点按图片' });
  return [-1, -1];
}
