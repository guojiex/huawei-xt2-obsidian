/**
 * PopupGeometry.ets —— 弹窗 / 坞条锚点区域度量的纯函数（零组件状态）。
 * ArkUI Area 的宽高与 globalPosition 类型为 Length（number | string），
 * 这里统一归一为 number，字符串 / 缺省按 0 处理，避免组件里散落 typeof 分支。
 */

/** 把 Area 的全局位置与宽高写入 [x, y, width, height]，原地覆盖 target。 */
export function recordArea(target: number[], area: Area): void {
  const x: number = typeof area.globalPosition.x === 'number' ? area.globalPosition.x : 0;
  const y: number = typeof area.globalPosition.y === 'number' ? area.globalPosition.y : 0;
  const width: number = typeof area.width === 'number' ? area.width : 0;
  const height: number = typeof area.height === 'number' ? area.height : 0;
  target[0] = x;
  target[1] = y;
  target[2] = width;
  target[3] = height;
}
