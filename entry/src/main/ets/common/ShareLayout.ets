/**
 * ShareLayout.ets —— 分享捕获宽度选择的纯计算（pages/Index.ets 与 ShareFlowPanel
 * 经回调 prop 共用同一份映射，外移后单一真源）。
 * 宽度档位对齐原型：phone=360、wide=720，pane 档跟随当前栏实测宽度。
 */

/** 按宽度档位返回捕获 vp；未知档位（pane 等）原样返回栏宽。 */
export function shareLayoutWidthVp(widthId: string, paneWidthVp: number): number {
  if (widthId === 'wide') {
    return 720;
  }
  if (widthId === 'phone') {
    return 360;
  }
  return paneWidthVp;
}
