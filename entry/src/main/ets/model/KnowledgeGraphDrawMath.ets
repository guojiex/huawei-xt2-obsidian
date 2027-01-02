/**
 * KnowledgeGraphDrawMath.ets —— 知识图谱画布几何 / 颜色纯计算（2027-01-02 治理第一步）。
 *
 * 仅收敛零状态、可独立验证的绘制数学：alpha 色串、二次贝塞尔长度近似、
 * 触摸点距离、边控制点几何。画布状态、离屏位图与逐帧绘制仍在 KnowledgeGraphPage。
 */
import { Graph } from '../common/Tokens';
import { GraphPoint, KnowledgeGraphService } from './KnowledgeGraphService';

/** hex（#RRGGBB）+ alpha → rgba() 字符串；Canvas 无法引用 $r 资源时用。 */
export function hexWithAlpha(hex: string, alpha: number): string {
  const r: number = parseInt(hex.substring(1, 3), 16);
  const g: number = parseInt(hex.substring(3, 5), 16);
  const b: number = parseInt(hex.substring(5, 7), 16);
  return 'rgba(' + r.toString() + ',' + g.toString() + ',' + b.toString() + ','
    + alpha.toString() + ')';
}

/** 二次贝塞尔曲线长度近似（8 段折线）。 */
export function quadLengthOf(pa: GraphPoint, c: number[], pb: GraphPoint): number {
  let len: number = 0;
  const steps: number = 8;
  let prev: number[] = KnowledgeGraphService.quadPointAt(pa.x, pa.y, c[0], c[1],
    pb.x, pb.y, 0);
  for (let s = 1; s <= steps; s++) {
    const q: number[] = KnowledgeGraphService.quadPointAt(pa.x, pa.y, c[0], c[1],
      pb.x, pb.y, s / steps);
    len += Math.hypot(q[0] - prev[0], q[1] - prev[1]);
    prev = q;
  }
  return len;
}

/** 两触摸点窗口坐标的直线距离。 */
export function touchDistance(x1: number, y1: number, x2: number, y2: number): number {
  const dx: number = x1 - x2;
  const dy: number = y1 - y2;
  return Math.sqrt(dx * dx + dy * dy);
}

/** 边中点的垂直偏移控制点（几何与 KnowledgeGraphService.edgeControlPoint 同源，方向由调用方缓存给出）。 */
export function edgeControlPoint(ax: number, ay: number, bx: number, by: number,
  sign: number): number[] {
  const mx: number = (ax + bx) / 2;
  const my: number = (ay + by) / 2;
  const dx: number = bx - ax;
  const dy: number = by - ay;
  const len: number = Math.sqrt(dx * dx + dy * dy);
  if (len <= 0) {
    return [mx, my];
  }
  const offset: number = Math.min(Graph.edgeBend * len, Graph.edgeBendMax) * sign;
  return [mx - (dy / len) * offset, my + (dx / len) * offset];
}
