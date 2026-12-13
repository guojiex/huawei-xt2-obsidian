/**
 * KnowledgeGraphLayoutTask.ets —— 力导向布局的 TaskPool 异步封装。
 *
 * 2026-12-06 冻屏修复（THREAD_BLOCK_6S，dfx-report-app_freeze-20261206-102712）：
 * 进入知识图谱页时 Canvas.onAreaChange → applyFilters 在主线程同步执行
 * KnowledgeGraphService.layout（400 轮 O(n²)），单次 >7s 触发冻屏。布局是纯
 * 数据→数据计算，移入 TaskPool 子线程执行，主线程只消费结果绘制。
 *
 * 2026-12-13 空图修复（真机 + 模拟器复现，hilog GraphDiag 取证）：
 * TaskPool 结构化克隆**不接受 ArkUI 响应式 Proxy 与嵌套 Map**——此前直接把
 * @State fullData（GraphData，含 mtimes: Map，整棵对象树被 ArkUI 代理化）传进
 * taskpool.execute，入参序列化阶段即抛
 * "An exception occurred during serialization … Serialize don't support
 * object type: Proxy"，布局任务从未执行，applyFilters 中断、viewNoteCount 恒为
 * 0，页面只剩「没有符合筛选的笔记」。修法：任务边界只传无代理的普通对象数组
 * （GraphLayoutNodeInput / GraphLayoutEdgeInput），返回 GraphLayoutCoord 平行
 * 数组，回主线程再组装 Map；与官方「先转纯 DTO 再传 TaskPool」指引一致。
 *
 * @Concurrent 任务函数必须文件级声明且不捕获闭包，故独立成文件；
 * KnowledgeGraphService 保持「不 import ArkUI、可进 Node vm 定向测试」的口径不变
 * （tools/tests/test_knowledge_graph.mjs 切片加载该文件并剥 import）。
 */
import { taskpool } from '@kit.Arkts';
import {
  GraphLayoutCoord,
  GraphLayoutEdgeInput,
  GraphLayoutNodeInput,
  GraphPoint,
  KnowledgeGraphService
} from './KnowledgeGraphService';

@Concurrent
function graphLayoutTask(nodes: GraphLayoutNodeInput[], edges: GraphLayoutEdgeInput[],
  width: number, height: number, cosmos: boolean): GraphLayoutCoord[] {
  return KnowledgeGraphService.layoutCoords(nodes, edges, width, height, cosmos);
}

/**
 * 异步布局入口：入参 / 返回值均为可结构化克隆的纯数据（普通对象 + 数组，无 Map、
 * 无响应式 Proxy）。调用方传入的视图节点 / 边在此逐字段浅拷贝成 DTO，
 * 确保 @State 代理对象不越过线程边界。
 */
export async function computeGraphLayoutAsync(nodesInput: GraphLayoutNodeInput[],
  edgesInput: GraphLayoutEdgeInput[], width: number, height: number,
  cosmos: boolean): Promise<Map<string, GraphPoint>> {
  const nodes: GraphLayoutNodeInput[] = [];
  for (let i = 0; i < nodesInput.length; i++) {
    const src: GraphLayoutNodeInput = nodesInput[i];
    nodes.push({ path: src.path, degree: src.degree, toneIndex: src.toneIndex });
  }
  const edges: GraphLayoutEdgeInput[] = [];
  for (let i = 0; i < edgesInput.length; i++) {
    const src: GraphLayoutEdgeInput = edgesInput[i];
    edges.push({ source: src.source, target: src.target });
  }
  // execute 首个重载固定返回 Promise<Object>（类型化重载排在其后不可达），
  // 子线程产物即 graphLayoutTask 的返回值，在 SDK 边界做一次显式收窄。
  const result: Object = await taskpool.execute(graphLayoutTask, nodes, edges, width, height, cosmos);
  const coords: GraphLayoutCoord[] = result as GraphLayoutCoord[];
  const points: Map<string, GraphPoint> = new Map<string, GraphPoint>();
  for (let i = 0; i < nodes.length && i < coords.length; i++) {
    points.set(nodes[i].path, { x: coords[i].x, y: coords[i].y });
  }
  return points;
}
