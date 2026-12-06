/**
 * KnowledgeGraphLayoutTask.ets —— 力导向布局的 TaskPool 异步封装。
 *
 * 2026-12-06 冻屏修复（THREAD_BLOCK_6S，dfx-report-app_freeze-20261206-102712）：
 * 进入知识图谱页时 Canvas.onAreaChange → applyFilters 在主线程同步执行
 * KnowledgeGraphService.layout（400 轮 O(n²)），单次 >7s 触发冻屏。布局是纯
 * 数据→数据计算，移入 TaskPool 子线程执行，主线程只消费结果绘制。
 *
 * @Concurrent 任务函数必须文件级声明且不捕获闭包，故独立成文件；
 * KnowledgeGraphService 保持「不 import ArkUI、可进 Node vm 定向测试」的口径不变
 * （tools/tests/test_knowledge_graph.mjs 切片加载该文件并剥 import）。
 */
import { taskpool } from '@kit.Arkts';
import { GraphData, GraphPoint, KnowledgeGraphService } from './KnowledgeGraphService';

@Concurrent
function graphLayoutTask(data: GraphData, width: number, height: number,
  cosmos: boolean): Map<string, GraphPoint> {
  return KnowledgeGraphService.layout(data, width, height, cosmos);
}

/** 异步布局入口：入参 / 返回值均为可结构化克隆的纯数据（GraphData / Map<string, GraphPoint>）。 */
export async function computeGraphLayoutAsync(data: GraphData, width: number, height: number,
  cosmos: boolean): Promise<Map<string, GraphPoint>> {
  // execute 首个重载固定返回 Promise<Object>（类型化重载排在其后不可达），
  // 子线程产物即 graphLayoutTask 的返回值，在 SDK 边界做一次显式收窄。
  const result: Object = await taskpool.execute(graphLayoutTask, data, width, height, cosmos);
  return result as Map<string, GraphPoint>;
}
