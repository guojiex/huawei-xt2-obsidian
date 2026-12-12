/**
 * LayoutPredicate.ets —— 分享面板布局形态判定（全应用统一口径）。
 *
 * 背景：ShareFlowPanel 内 6 处逐字重复同一谓词
 * `isSingleScreenLayout() || (windowHeightVp > 0 && windowHeightVp < 480)`，
 * 480vp 高度阈值同时以 `AgentWorkspace.isCompact()` 的私有形态存在。收口为纯函数，
 * 阈值只在此处定义一次，组件不再散写魔数。
 *
 * 语义（与收口前内联表达式逐分支等价，勿改判定顺序 / 边界）：
 * - 高度子句要求「已测到有效高度（>0）且小于阈值」；高度未知（0 / 负值）不算紧凑，
 *   避免启动度量未就绪时误判成底部弹层。
 * - 分享面板在「父组件判定单屏布局」或「窗口高度紧凑」任一成立时走 shareSheet 形态。
 */

/** 紧凑窗口高度阈值（vp）：实测高度（>0）低于此值视为紧凑高度。 */
export const COMPACT_WINDOW_HEIGHT_VP: number = 480;

/** 高度子句：已测到有效高度且低于紧凑阈值；高度未知（<=0）返回 false。 */
export function isCompactWindowHeight(windowHeightVp: number): boolean {
  return windowHeightVp > 0 && windowHeightVp < COMPACT_WINDOW_HEIGHT_VP;
}

/**
 * 分享面板是否走 shareSheet（底部弹层）形态。
 * @param singleScreen 父组件下传的单屏布局判定结果（ShareFlowPanel.isSingleScreenLayout()）
 * @param windowHeightVp 当前窗口高度（vp），未知时传 0
 */
export function isShareSheetLayout(singleScreen: boolean, windowHeightVp: number): boolean {
  return singleScreen || isCompactWindowHeight(windowHeightVp);
}
