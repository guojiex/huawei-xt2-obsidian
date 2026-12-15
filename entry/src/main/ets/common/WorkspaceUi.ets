/**
 * WorkspaceUi.ets —— 工作区视觉几何的纯计算函数（零组件状态，只消费设计 token）。
 * 从 pages/Index.ets 外移，供 @Builder 与布局更新方法复用；数值全部来自 Tokens，
 * 不在组件里散写（硬约束 17）。
 */
import { FontSize, Size, Space } from './Tokens';

/**
 * 文字胶囊按钮自然宽度（vp）：对齐原型 `.block-bar button`
 * （min-width 48、padding 0 8、caption 12px）。汉字按字号等宽估算，至少满足 48 触控区。
 */
export function imageToolbarItemWidth(label: string): number {
  return Math.max(Size.touch, label.length * FontSize.caption + Space.s2 * 2);
}

/** 行尾全角句号悬挂：负字距抵消「。」字身框右侧空档，使墨迹（而非文本框）视觉居中。 */
export function paneEmptyPunctHang(fontSize: number): number {
  return -fontSize * Size.paneEmptyPunctHangRatio;
}
