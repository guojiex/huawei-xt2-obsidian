/**
 * KnowledgeGraphService.ets —— 知识图谱纯逻辑层（v2.13 13.10 原生）
 *
 * 口径真源：
 *  - 数据：节点 = 库内 Markdown 笔记、边 = 已解析双链（WikiLinkService 索引导出，不另建索引）；
 *  - 布局：力导向参数 1:1 取自原型 graphLayout（docs/prototype/v2/index.html；
 *    关系图谱设计.md §2.1：目标边长 90、刚度 0.08、斥力 80000/d²、向心 0.01、阻尼 0.85、
 *    迭代 400 次、碰撞分离 r1+r2+20），节点 id 哈希做初相位 → 同一库同一数据同一布局；
 *  - 子集：本篇 BFS 深度裁剪（13.5）、文件夹隐藏 / 孤立开关（13.6）；
 *  - 配色：顶层文件夹按名排序依次取 callout 色板（13.3，同库不重复直到 6 色用完）。
 *
 * 本文件只做纯计算，不 import ArkUI，可在 Node vm 里做定向测试（见 tools/tests）。
 * 红线（硬约束 16）：图谱数据不埋点、不写日志、不上报。
 */
import { Graph } from '../common/Tokens';
import { noteDisplayNameOfPath } from '../common/NoteDisplayName';

export interface GraphNode {
  path: string;
  title: string;
  /** 库根相对目录（'' = 根目录）。 */
  folder: string;
  /** 第一段目录名，根笔记为「根目录」（配色与图例的分组键）。 */
  topFolder: string;
  /** 去重无向边端点计数。 */
  degree: number;
  /** callout 色板序（0–5），由顶层文件夹排序位置决定。 */
  toneIndex: number;
}

export interface GraphEdge {
  source: string;
  target: string;
}

export interface GraphData {
  nodes: GraphNode[];
  edges: GraphEdge[];
  /** 13.15 生长回放排序依据：笔记路径 → mtime 秒（创建时间取不到，按需求回退修改时间）。 */
  mtimes: Map<string, number>;
}

export interface GraphPoint {
  x: number;
  y: number;
}

/**
 * TaskPool 跨线程布局的纯数据入参（2026-12-13 空图修复）。
 * TaskPool 结构化克隆不接受 ArkUI 响应式 Proxy 与嵌套 Map（实测报
 * "Serialize don't support object type: Proxy"），故布局任务只传无代理的
 * 普通对象数组；字段仅保留 layout 实际用到的几何 / 着色输入。
 */
export interface GraphLayoutNodeInput {
  path: string;
  degree: number;
  toneIndex: number;
}

export interface GraphLayoutEdgeInput {
  source: string;
  target: string;
}

/** 布局结果平行数组：coords[i] 与入参 nodes[i] 一一对应，回主线程再组装 Map。 */
export interface GraphLayoutCoord {
  x: number;
  y: number;
}

interface GraphLayoutPoint extends GraphPoint {
  vx: number;
  vy: number;
}

export interface GraphViewFilter {
  /** 'global' | 'local'（本篇）。 */
  focus: string;
  centerPath: string;
  depth: number;
  showOrphans: boolean;
  hiddenFolders: Set<string>;
}

export interface GraphLinkItem {
  path: string;
  title: string;
  folder: string;
  topFolder: string;
}

export interface GraphLinks {
  out: GraphLinkItem[];
  back: GraphLinkItem[];
}

/** v2.35 35.5：热边方向分类用的邻接路径集合（out = 我链出去，back = 谁链向我）。 */
export interface GraphNeighborSets {
  outPaths: Set<string>;
  backPaths: Set<string>;
}

/**
 * v2.35 35.3 星座标签几何（画布世界坐标，随 zoom/pan 投影）。
 * 每个顶层文件夹群一枚：x = 群内质心横位，y = 最高节点上移 labelGapVp。
 */
export interface GraphClusterLabel {
  /** 分组键（= GraphNode.topFolder；根目录为「根目录」）。 */
  folder: string;
  /** 该群篇数（视图内、过滤后）。 */
  count: number;
  /** 群内质心 x（世界坐标）。 */
  x: number;
  /** 群内最高节点 y 再上移 labelGapVp（世界坐标）。 */
  y: number;
  /** 命中区半宽 / 半高（世界坐标，对应原型 120×24 胶囊）。 */
  halfW: number;
  halfH: number;
}

/** 节点 / 边命中测试与渲染都围绕这两个纯函数，半径口径唯一。 */
export class KnowledgeGraphService {
  /**
   * callout 色板长度（v2.35 35.4：note/tip/warn/purple/青/danger/gray 七色调，
   * 青为 note/tip 50% 混色，toneIndex 模长）。
   */
  static readonly toneCount: number = 7;
  static readonly rootFolderLabel: string = '根目录';

  static topFolderOf(path: string): string {
    const slash: number = path.indexOf('/');
    if (slash <= 0) {
      return KnowledgeGraphService.rootFolderLabel;
    }
    return path.substring(0, slash);
  }

  static folderOf(path: string): string {
    const slash: number = path.lastIndexOf('/');
    return slash >= 0 ? path.substring(0, slash) : '';
  }

  /** int32 哈希（原型同式：h = h*31 + charCode | 0），布局初相位与边弯曲方向共用。 */
  static hashOf(value: string): number {
    let h: number = 0;
    for (let i: number = 0; i < value.length; i++) {
      h = (h * 31 + value.charCodeAt(i)) | 0;
    }
    return h;
  }

  /**
   * 快照 → 图数据：顶层文件夹排序定色序（[...new Set].sort() 同式），
   * 度数 = 端点计数。nodes 顺序沿用 files 顺序（ForEach 稳定键用 path）。
   */
  static buildData(files: string[], edges: GraphEdge[], mtimes?: Map<string, number>): GraphData {
    const folders: string[] = [];
    const seenFolders: Set<string> = new Set<string>();
    for (let i: number = 0; i < files.length; i++) {
      const top: string = KnowledgeGraphService.topFolderOf(files[i]);
      if (!seenFolders.has(top)) {
        seenFolders.add(top);
        folders.push(top);
      }
    }
    folders.sort((left: string, right: string): number => left < right ? -1 : (left > right ? 1 : 0));
    const toneOf: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < folders.length; i++) {
      toneOf.set(folders[i], i % KnowledgeGraphService.toneCount);
    }
    const degrees: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < edges.length; i++) {
      degrees.set(edges[i].source, (degrees.get(edges[i].source) ?? 0) + 1);
      degrees.set(edges[i].target, (degrees.get(edges[i].target) ?? 0) + 1);
    }
    const nodes: GraphNode[] = [];
    for (let i: number = 0; i < files.length; i++) {
      const path: string = files[i];
      const top: string = KnowledgeGraphService.topFolderOf(path);
      const node: GraphNode = {
        path: path,
        title: noteDisplayNameOfPath(path),
        folder: KnowledgeGraphService.folderOf(path),
        topFolder: top,
        degree: degrees.get(path) ?? 0,
        toneIndex: toneOf.get(top) ?? 0
      };
      nodes.push(node);
    }
    return { nodes: nodes, edges: edges,
      mtimes: mtimes ?? new Map<string, number>() };
  }

  /**
   * v2.40：当前 filter 是否携带会剔除节点的「显示筛选」（隐藏文件夹集合非空，或孤立笔记开关
   * 被关闭）。与具体 GraphData 解耦——空态分支本身已保证 fullData 非空且视图节点为 0，
   * 按钮显隐由页面组合两者决定。focus / centerPath / depth 是视角与 BFS 裁剪参数，不参与判定。
   * 纯函数无副作用，输入不被修改，供 Node vm 直接测试。
   */
  static isFilterEmptying(filter: GraphViewFilter): boolean {
    return filter.hiddenFolders.size > 0 || !filter.showOrphans;
  }

  /**
   * 全库展示上限（2026-12-13 用户拍板「要做限制」，711 节点 / 2316 边全画不可读；
   * 验收反馈改随舞台面积动态，见 dynamicGlobalCap）：节点数超过 cap 时按度数降序
   * （同度按路径升序，确定性）保留前 cap 个节点，边取两端都保留的诱导子图；
   * mtimes 共享引用（只读排序依据）。cap ≤ 0 或未超限原样返回同一引用。
   * 纯函数无副作用，输入不被修改，供 Node vm 直接测试。
   */
  static capGlobalData(data: GraphData, cap: number): GraphData {
    if (cap <= 0 || data.nodes.length <= cap) {
      return data;
    }
    const ordered: GraphNode[] = data.nodes.slice().sort((a: GraphNode, b: GraphNode): number => {
      if (a.degree !== b.degree) {
        return b.degree - a.degree;
      }
      return a.path < b.path ? -1 : (a.path > b.path ? 1 : 0);
    });
    const nodes: GraphNode[] = ordered.slice(0, cap);
    const kept: Set<string> = new Set<string>();
    for (let i = 0; i < nodes.length; i++) {
      kept.add(nodes[i].path);
    }
    const edges: GraphEdge[] = [];
    for (let i = 0; i < data.edges.length; i++) {
      const edge: GraphEdge = data.edges[i];
      if (kept.has(edge.source) && kept.has(edge.target)) {
        edges.push({ source: edge.source, target: edge.target });
      }
    }
    return { nodes: nodes, edges: edges, mtimes: data.mtimes };
  }

  /**
   * 全库视角动态展示上限（2026-12-13 验收反馈「还是太多了，你不考虑我是单屏还是
   * 多屏的吗」+ 二次收紧「无论单屏还是三屏都太多了」）：上限随舞台面积走——
   * cap = clamp(面积 / Graph.globalViewNodeArea,
   * Graph.globalViewNodeCapMin, Graph.globalViewNodeCap)。XT2 实测舞台：
   * 单屏 380×689 → 16、全展开 1061×671 → 44。舞台尺寸非法（≤0）回落绝对上限。
   * 纯函数，供 Node vm 直接测试。
   */
  static dynamicGlobalCap(stageW: number, stageH: number): number {
    if (!(stageW > 0) || !(stageH > 0)) {
      return Graph.globalViewNodeCap;
    }
    const byArea: number = Math.floor(stageW * stageH / Graph.globalViewNodeArea);
    return Math.max(Graph.globalViewNodeCapMin, Math.min(Graph.globalViewNodeCap, byArea));
  }

  /**
   * 13.5 / 13.6：本篇 = 以中心做 BFS，只留深度 ≤ depth 的节点与两端都在内的边
   * （真裁剪重新布局，不是镜头拉近）；再叠加文件夹隐藏与孤立开关。
   */
  static subsetOf(data: GraphData, filter: GraphViewFilter): GraphData {
    let keep: Set<string> | null = null;
    if (filter.focus === 'local' && filter.centerPath.length > 0) {
      const adjacency: Map<string, string[]> = new Map<string, string[]>();
      for (let i = 0; i < data.nodes.length; i++) {
        adjacency.set(data.nodes[i].path, []);
      }
      for (let i = 0; i < data.edges.length; i++) {
        const edge: GraphEdge = data.edges[i];
        const forward: string[] | undefined = adjacency.get(edge.source);
        if (forward !== undefined) {
          forward.push(edge.target);
        }
        const backward: string[] | undefined = adjacency.get(edge.target);
        if (backward !== undefined) {
          backward.push(edge.source);
        }
      }
      keep = new Set<string>([filter.centerPath]);
      let frontier: string[] = [filter.centerPath];
      for (let level: number = 0; level < filter.depth; level++) {
        const next: string[] = [];
        for (let i = 0; i < frontier.length; i++) {
          const neighbors: string[] | undefined = adjacency.get(frontier[i]);
          if (neighbors === undefined) {
            continue;
          }
          for (let j = 0; j < neighbors.length; j++) {
            if (!keep.has(neighbors[j])) {
              keep.add(neighbors[j]);
              next.push(neighbors[j]);
            }
          }
        }
        frontier = next;
      }
    }
    const nodes: GraphNode[] = [];
    for (let i = 0; i < data.nodes.length; i++) {
      const node: GraphNode = data.nodes[i];
      if (keep !== null && !keep.has(node.path)) {
        continue;
      }
      if (filter.hiddenFolders.has(node.topFolder)) {
        continue;
      }
      if (!filter.showOrphans && node.degree === 0 && node.path !== filter.centerPath) {
        continue;
      }
      nodes.push(node);
    }
    const kept: Set<string> = new Set<string>();
    for (let i = 0; i < nodes.length; i++) {
      kept.add(nodes[i].path);
    }
    const edges: GraphEdge[] = [];
    for (let i = 0; i < data.edges.length; i++) {
      if (kept.has(data.edges[i].source) && kept.has(data.edges[i].target)) {
        edges.push(data.edges[i]);
      }
    }
    return { nodes: nodes, edges: edges, mtimes: data.mtimes };
  }

  /**
   * 13.3 标题分级阈值：度数降序取第 max(2, floor(N×35%)) 位（末位封顶），
   * 阈值以下且非当前 / 选中 / 悬停 / 邻居的节点不显示标题。
   */
  static labelCutOf(nodes: GraphNode[]): number {
    if (nodes.length === 0) {
      return 0;
    }
    const degrees: number[] = [];
    for (let i = 0; i < nodes.length; i++) {
      degrees.push(nodes[i].degree);
    }
    degrees.sort((left: number, right: number): number => right - left);
    const index: number = Math.min(degrees.length - 1,
      Math.max(2, Math.floor(degrees.length * Graph.labelCutRatio)));
    return degrees[index] > 0 ? degrees[index] : 0;
  }

  /**
   * v2.35 35.2 小库全显标题：视图节点 ≤ labelAllNodeLimit（40）时所有节点显示标题，
   * 其中度数位于前 35%（labelCutRatio，至少 2 个）的为主标题，其余为次标题；
   * 次标题在悬停 / 选中 / 成为邻居时由调用方提亮（等同主标题色）。
   * 超过 40 节点的大库返回 false，沿用 showLabelOf 的旧分级显隐。
   */
  static showAllLabels(nodes: GraphNode[]): boolean {
    return nodes.length > 0 && nodes.length <= Graph.labelAllNodeLimit;
  }

  /**
   * 35.2 主 / 次标题判定：与 labelCutOf 同口径（度数降序前 35%、至少 2 个）。
   * 仅在 showAllLabels 为真时有意义；主标题返回 true。
   */
  static isPrimaryLabel(node: GraphNode, labelCut: number): boolean {
    return node.degree >= labelCut;
  }

  /**
   * v2.35 35.3 星座标签几何：按 topFolder 把当前视图节点分群，
   * x = 群内质心横位（节点坐标平均），y = 群内最高节点 y − labelGapVp；
   * 单节点群同样出标签。点坐标缺失的节点跳过；空群不入结果。
   * 输出顺序按文件夹名（与 legendFolders 同序口径由调用方排序保证）。
   */
  static clusterLabelsOf(nodes: GraphNode[], points: Map<string, GraphPoint>): GraphClusterLabel[] {
    const groups: Map<string, GraphNode[]> = new Map<string, GraphNode[]>();
    for (let i = 0; i < nodes.length; i++) {
      const node: GraphNode = nodes[i];
      const list: GraphNode[] | undefined = groups.get(node.topFolder);
      if (list === undefined) {
        groups.set(node.topFolder, [node]);
      } else {
        list.push(node);
      }
    }
    const labels: GraphClusterLabel[] = [];
    const keys: string[] = Array.from(groups.keys()).sort();
    for (let k = 0; k < keys.length; k++) {
      const folder: string = keys[k];
      const list: GraphNode[] = groups.get(folder) ?? [];
      let sumX: number = 0;
      let minY: number = Number.POSITIVE_INFINITY;
      let counted: number = 0;
      for (let i = 0; i < list.length; i++) {
        const p: GraphPoint | undefined = points.get(list[i].path);
        if (p === undefined) {
          continue;
        }
        sumX += p.x;
        minY = Math.min(minY, p.y);
        counted++;
      }
      if (counted === 0) {
        continue;
      }
      labels.push({
        folder: folder,
        count: list.length,
        x: sumX / counted,
        y: minY - Graph.clusterLabelGapVp,
        halfW: Graph.clusterHitW / 2,
        halfH: Graph.clusterHitH / 2,
      });
    }
    return labels;
  }

  /** 35.3 标签命中：世界坐标点是否落在某星座标签胶囊内，命中返回分组名。 */
  static hitClusterLabel(labels: GraphClusterLabel[], worldX: number, worldY: number): string {
    for (let i = labels.length - 1; i >= 0; i--) {
      const label: GraphClusterLabel = labels[i];
      if (Math.abs(worldX - label.x) <= label.halfW
        && Math.abs(worldY - label.y) <= label.halfH) {
        return label.folder;
      }
    }
    return '';
  }

  /** 半径口径唯一（13.20 星图 8–22；一/二稿简洁外观 5–15 档）。 */
  static nodeRadius(node: GraphNode, cosmos: boolean): number {
    return KnowledgeGraphService.nodeRadiusOf(node.degree, cosmos);
  }

  /** 按度数计算半径（TaskPool 纯数组内核用，无需完整 GraphNode），口径与 nodeRadius 完全一致。 */
  static nodeRadiusOf(degree: number, cosmos: boolean): number {
    if (cosmos) {
      return Math.max(Graph.nodeRMin,
        Math.min(Graph.nodeRMax, Graph.nodeRMin + degree * Graph.nodeRGrowth));
    }
    return Math.max(Graph.plainRMin,
      Math.min(Graph.plainRMax, Graph.plainRMin + degree * Graph.plainRGrowth));
  }

  /** 顶栏查找（13.6）：标题包含匹配（大小写不敏感；空查询恒不匹配）。 */
  static matchesQuery(node: GraphNode, query: string): boolean {
    const needle: string = query.trim().toLowerCase();
    if (needle.length === 0) {
      return false;
    }
    return node.title.toLowerCase().indexOf(needle) >= 0;
  }

  /** 13.4 详情：选中笔记的出链 / 反链列表（边来自双链索引快照，天然去重）。 */
  static linksOf(data: GraphData, path: string): GraphLinks {
    const byPath: Map<string, GraphNode> = new Map<string, GraphNode>();
    for (let i = 0; i < data.nodes.length; i++) {
      byPath.set(data.nodes[i].path, data.nodes[i]);
    }
    const out: GraphLinkItem[] = [];
    const back: GraphLinkItem[] = [];
    for (let i = 0; i < data.edges.length; i++) {
      const edge: GraphEdge = data.edges[i];
      if (edge.source === path) {
        const target: GraphNode | undefined = byPath.get(edge.target);
        if (target !== undefined) {
          out.push(KnowledgeGraphService.toLinkItem(target));
        }
      } else if (edge.target === path) {
        const source: GraphNode | undefined = byPath.get(edge.source);
        if (source !== undefined) {
          back.push(KnowledgeGraphService.toLinkItem(source));
        }
      }
    }
    return { out: out, back: back };
  }

  /**
   * v2.35 35.5：热边方向分类的轻量邻接集合（只存路径，不构 GraphLinkItem）。
   * outPaths = path 写链接指向的对端（edge.source === path）；
   * backPaths = 反向引用 path 的对端（edge.target === path）。
   * 供 Canvas 每帧把热边分成 out / back / both（同时在两个集合）三类，悬停态无需加载详情卡数据。
   */
  static neighborPathSets(data: GraphData, path: string): GraphNeighborSets {
    const outPaths: Set<string> = new Set<string>();
    const backPaths: Set<string> = new Set<string>();
    for (let i = 0; i < data.edges.length; i++) {
      const edge: GraphEdge = data.edges[i];
      if (edge.source === path) {
        outPaths.add(edge.target);
      } else if (edge.target === path) {
        backPaths.add(edge.source);
      }
    }
    return { outPaths: outPaths, backPaths: backPaths };
  }

  private static toLinkItem(node: GraphNode): GraphLinkItem {
    return {
      path: node.path,
      title: node.title,
      folder: node.folder,
      topFolder: node.topFolder
    };
  }

  /**
   * 13.4 摘要：剥 frontmatter 与块级标记，压缩空白后取前约 90 字
   * （原型同式：^块id、# > * ` [ ] _ | ~ = - 与连续空白逐层替换）。
   */
  static excerptOf(text: string): string {
    let body: string = text;
    if (body.startsWith('---')) {
      const close: number = body.indexOf('\n---', 3);
      if (close >= 0) {
        body = body.substring(close + 4);
      }
    }
    let stripped: string = body.replace(/\^[\w-]+/g, '').replace(/[#>*`[\]_|~=-]/g, '');
    stripped = stripped.replace(/\s+/g, ' ').trim();
    if (stripped.length > Graph.excerptLen) {
      return stripped.substring(0, Graph.excerptLen);
    }
    return stripped;
  }

  /** 13.4 字数：去全部空白后的字符数（原型同式）。 */
  static wordCountOf(text: string): number {
    return text.replace(/\s/g, '').length;
  }

  /**
   * 力导向布局（原型 graphLayout 1:1）：id 哈希初相位 → 400 轮
   * 斥力 / 弹簧 / 向心 / 阻尼 / 碰撞分离。确定性：同输入同输出。
   * 返回 path → 坐标（画布坐标系，未经视口拟合）。
   * 实现用平行数组（nodes[i] ↔ points[i]），避免 Map 取值非空断言。
   */
  static layout(data: GraphData, width: number, height: number, cosmos: boolean): Map<string, GraphPoint> {
    const nodeInputs: GraphLayoutNodeInput[] = [];
    for (let i = 0; i < data.nodes.length; i++) {
      const node: GraphNode = data.nodes[i];
      nodeInputs.push({ path: node.path, degree: node.degree, toneIndex: node.toneIndex });
    }
    const edgeInputs: GraphLayoutEdgeInput[] = [];
    for (let i = 0; i < data.edges.length; i++) {
      edgeInputs.push({ source: data.edges[i].source, target: data.edges[i].target });
    }
    const coords: GraphLayoutCoord[] =
      KnowledgeGraphService.layoutCoords(nodeInputs, edgeInputs, width, height, cosmos);
    const result: Map<string, GraphPoint> = new Map<string, GraphPoint>();
    for (let i = 0; i < nodeInputs.length; i++) {
      result.set(nodeInputs[i].path, { x: coords[i].x, y: coords[i].y });
    }
    return result;
  }

  /**
   * 力导向布局的纯数组内核：入参 / 返回都是可结构化克隆的普通对象数组（无 Map、
   * 无 GraphData、无响应式 Proxy），这是唯一允许进 TaskPool 的形态。节点半径只依赖
   * degree / toneIndex / cosmos，故无需完整 GraphNode。
   */
  static layoutCoords(nodes: GraphLayoutNodeInput[], edges: GraphLayoutEdgeInput[],
    width: number, height: number, cosmos: boolean): GraphLayoutCoord[] {
    const count: number = nodes.length;
    const points: GraphLayoutPoint[] = [];
    const radii: number[] = [];
    const indexOf: Map<string, number> = new Map<string, number>();
    // 大库自适应（冻屏修复）：n > bigGraphNodes 时 400 轮 O(n²) 单次可达 7s+，收敛迭代轮数。
    const big: boolean = count > Graph.bigGraphNodes;
    // 大库爆炸修复（2026-12-13，真机 711 节点 / 2316 边实测坐标发散到 1e+37）：
    // 旧 60px 初始圆环在大库下节点间距 <1px，斥力（repulsion/d²，d 钳 8）单轮冲量
    // 上千 × 数百邻居且速度无上限，弹簧力又 ∝ 距离，数值雪崩后 fitToViewport 把全部
    // 节点压回同一点。修复：大库初始位置向日葵螺旋摊开、单轮位移退火封顶、坐标硬
    // 夹紧在舞台中心 ± 2×舞台跨度内；小库（≤ bigGraphNodes）路径保持原样不变。
    const spreadR: number = Math.min(width, height) * Graph.layoutSpreadRatio;
    for (let i = 0; i < count; i++) {
      const node: GraphLayoutNodeInput = nodes[i];
      const hash: number = KnowledgeGraphService.hashOf(node.path);
      const jitter: number = (hash % 7 - 3) * 0.02;
      let x0: number;
      let y0: number;
      if (big) {
        const r: number = spreadR * Math.sqrt((i + 1) / count);
        const angle: number = i * 2.399963 + jitter;
        x0 = width / 2 + Math.cos(angle) * r;
        y0 = height / 2 + Math.sin(angle) * r;
      } else {
        const angle: number = (i / count) * Math.PI * 2 + jitter;
        x0 = width / 2 + Math.cos(angle) * 60;
        y0 = height / 2 + Math.sin(angle) * 60;
      }
      points.push({ x: x0, y: y0, vx: 0, vy: 0 });
      radii.push(KnowledgeGraphService.nodeRadiusOf(node.degree, cosmos));
      indexOf.set(node.path, i);
    }
    const maxIter: number = big ? Graph.bigGraphIterations : Graph.iterations;
    const boundSpan: number = Math.max(width, height) * 2;
    for (let iteration = 0; iteration < maxIter; iteration++) {
      const maxStep: number = Graph.stepMin + (spreadR - Graph.stepMin)
        * (1 - iteration / maxIter);
      for (let i = 0; i < count; i++) {
        for (let j = i + 1; j < count; j++) {
          const a: GraphLayoutPoint = points[i];
          const b: GraphLayoutPoint = points[j];
          let dx: number = a.x - b.x;
          let dy: number = a.y - b.y;
          const dist: number = Math.max(8, Math.sqrt(dx * dx + dy * dy));
          const force: number = Graph.repulsion / (dist * dist);
          dx = dx / dist * force;
          dy = dy / dist * force;
          a.vx += dx;
          a.vy += dy;
          b.vx -= dx;
          b.vy -= dy;
        }
      }
      for (let e = 0; e < edges.length; e++) {
        const ia: number | undefined = indexOf.get(edges[e].source);
        const ib: number | undefined = indexOf.get(edges[e].target);
        if (ia === undefined || ib === undefined) {
          continue;
        }
        const a: GraphLayoutPoint = points[ia];
        const b: GraphLayoutPoint = points[ib];
        const dx: number = b.x - a.x;
        const dy: number = b.y - a.y;
        const dist: number = Math.max(8, Math.sqrt(dx * dx + dy * dy));
        const force: number = (dist - Graph.linkLength) * Graph.springK;
        const fx: number = dx / dist * force;
        const fy: number = dy / dist * force;
        a.vx += fx;
        a.vy += fy;
        b.vx -= fx;
        b.vy -= fy;
      }
      for (let i = 0; i < count; i++) {
        const p: GraphLayoutPoint = points[i];
        p.vx += (width / 2 - p.x) * Graph.gravity;
        p.vy += (height / 2 - p.y) * Graph.gravity;
        if (big) {
          const speed: number = Math.sqrt(p.vx * p.vx + p.vy * p.vy);
          if (speed > maxStep) {
            p.vx = p.vx / speed * maxStep;
            p.vy = p.vy / speed * maxStep;
          }
        }
        p.x += p.vx;
        p.y += p.vy;
        if (big) {
          if (p.x < width / 2 - boundSpan) {
            p.x = width / 2 - boundSpan;
          } else if (p.x > width / 2 + boundSpan) {
            p.x = width / 2 + boundSpan;
          }
          if (p.y < height / 2 - boundSpan) {
            p.y = height / 2 - boundSpan;
          } else if (p.y > height / 2 + boundSpan) {
            p.y = height / 2 + boundSpan;
          }
        }
        p.vx *= Graph.damping;
        p.vy *= Graph.damping;
      }
      for (let i = 0; i < count; i++) {
        for (let j = i + 1; j < count; j++) {
          const a: GraphLayoutPoint = points[i];
          const b: GraphLayoutPoint = points[j];
          let dx: number = a.x - b.x;
          let dy: number = a.y - b.y;
          let dist: number = Math.sqrt(dx * dx + dy * dy);
          const minDist: number = radii[i] + radii[j] + Graph.collidePad;
          if (dist < minDist) {
            if (dist < 0.01) {
              dx = Math.cos(i * 2.4);
              dy = Math.sin(i * 2.4);
              dist = 1;
            }
            const push: number = (minDist - dist) / 2;
            dx = dx / dist * push;
            dy = dy / dist * push;
            a.x += dx;
            a.y += dy;
            b.x -= dx;
            b.y -= dy;
          }
        }
      }
    }
    const coords: GraphLayoutCoord[] = [];
    for (let i = 0; i < count; i++) {
      coords.push({ x: points[i].x, y: points[i].y });
    }
    return coords;
  }

  /**
   * 视口拟合（原型 renderGraph 后半段 1:1）：布局坐标缩放平移进
   * padX×padTop..padBot 可视区，scale 封顶 3。就地改写 points。
   */
  static fitToViewport(points: Map<string, GraphPoint>, nodes: GraphNode[],
    width: number, height: number, cosmos: boolean): void {
    let minX: number = Number.POSITIVE_INFINITY;
    let maxX: number = Number.NEGATIVE_INFINITY;
    let minY: number = Number.POSITIVE_INFINITY;
    let maxY: number = Number.NEGATIVE_INFINITY;
    for (let i = 0; i < nodes.length; i++) {
      const p: GraphPoint | undefined = points.get(nodes[i].path);
      if (p === undefined) {
        continue;
      }
      minX = Math.min(minX, p.x);
      maxX = Math.max(maxX, p.x);
      minY = Math.min(minY, p.y);
      maxY = Math.max(maxY, p.y);
    }
    if (minX === Number.POSITIVE_INFINITY) {
      return;
    }
    const padX: number = Math.min(80, width * 0.1);
    const padTop: number = cosmos ? 104 : 72;
    const padBottom: number = width < 500 ? 60 : 84;
    const spanX: number = Math.max(maxX - minX, 1);
    const spanY: number = Math.max(maxY - minY, 1);
    const availW: number = width - padX * 2;
    const availH: number = height - padTop - padBottom;
    const scale: number = Math.min(availW / spanX, availH / spanY, 3);
    const offX: number = padX + (availW - spanX * scale) / 2;
    const offY: number = padTop + (availH - spanY * scale) / 2;
    points.forEach((p: GraphPoint): void => {
      p.x = offX + (p.x - minX) * scale;
      p.y = offY + (p.y - minY) * scale;
    });
  }

  /**
   * 全库筛选坐标复用（全库 filter 性能修复）：从全量力导向布局的坐标缓存里，
   * 挑出当前视图节点对应的坐标并复制成新 Map（不返回缓存内对象，调用方随后
   * fitToViewport 就地改写时不会污染缓存）。subsetOf 只裁剪不新增节点，命中应
   * 全覆盖；缺坐标（防御）回落到舞台中心，保证不产生 undefined。
   * 纯数据→数据、不依赖 ArkUI，可进 Node vm 定向测试。
   */
  static projectPoints(source: Map<string, GraphPoint>, nodes: GraphNode[],
    fallbackX: number, fallbackY: number): Map<string, GraphPoint> {
    const result: Map<string, GraphPoint> = new Map<string, GraphPoint>();
    for (let i = 0; i < nodes.length; i++) {
      const path: string = nodes[i].path;
      const p: GraphPoint | undefined = source.get(path);
      if (p === undefined) {
        result.set(path, { x: fallbackX, y: fallbackY });
      } else {
        result.set(path, { x: p.x, y: p.y });
      }
    }
    return result;
  }

  /**
   * 边的二次贝塞尔控制点：中点沿垂直方向偏移 min(edgeBend×边长, edgeBendMax)
   * （方向由边键哈希奇偶决定，返回 [cx, cy]）。原型 graphEdgePath 为 ±0.13×边长，
   * 2026-12-05 验收反馈「连线过弯」后收敛为轻微弧线并加 px 封顶。
   */
  static edgeControlPoint(ax: number, ay: number, bx: number, by: number, key: string): number[] {
    const mx: number = (ax + bx) / 2;
    const my: number = (ay + by) / 2;
    const dx: number = bx - ax;
    const dy: number = by - ay;
    const len: number = Math.sqrt(dx * dx + dy * dy);
    if (len <= 0) {
      return [mx, my];
    }
    const hash: number = KnowledgeGraphService.hashOf(key);
    const sign: number = (hash & 1) === 1 ? 1 : -1;
    const offset: number = Math.min(Graph.edgeBend * len, Graph.edgeBendMax) * sign;
    return [mx - (dy / len) * offset, my + (dx / len) * offset];
  }

  /** 拖拽时的局部松弛（原型 graphRelax 1:1，轮数少、钉住拖拽节点）。 */
  static relax(points: Map<string, GraphPoint>, data: GraphData, width: number, height: number,
    cosmos: boolean, rounds: number, pinnedPath: string): void {
    const nodes: GraphNode[] = data.nodes;
    const present: GraphNode[] = [];
    const live: GraphLayoutPoint[] = [];
    const radii: number[] = [];
    const indexOf: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < nodes.length; i++) {
      const p: GraphPoint | undefined = points.get(nodes[i].path);
      if (p === undefined) {
        continue;
      }
      indexOf.set(nodes[i].path, present.length);
      present.push(nodes[i]);
      live.push({ x: p.x, y: p.y, vx: 0, vy: 0 });
      radii.push(KnowledgeGraphService.nodeRadius(nodes[i], cosmos));
    }
    const count: number = present.length;
    for (let round = 0; round < rounds; round++) {
      for (let i = 0; i < count; i++) {
        for (let j = i + 1; j < count; j++) {
          const a: GraphLayoutPoint = live[i];
          const b: GraphLayoutPoint = live[j];
          let dx: number = a.x - b.x;
          let dy: number = a.y - b.y;
          const dist: number = Math.max(8, Math.sqrt(dx * dx + dy * dy));
          const force: number = Graph.repulsion / (dist * dist);
          dx = dx / dist * force;
          dy = dy / dist * force;
          a.vx += dx;
          a.vy += dy;
          b.vx -= dx;
          b.vy -= dy;
        }
      }
      for (let e = 0; e < data.edges.length; e++) {
        const ia: number | undefined = indexOf.get(data.edges[e].source);
        const ib: number | undefined = indexOf.get(data.edges[e].target);
        if (ia === undefined || ib === undefined) {
          continue;
        }
        const a: GraphLayoutPoint = live[ia];
        const b: GraphLayoutPoint = live[ib];
        const dx: number = b.x - a.x;
        const dy: number = b.y - a.y;
        const dist: number = Math.max(8, Math.sqrt(dx * dx + dy * dy));
        const force: number = (dist - Graph.linkLength) * Graph.springK;
        const fx: number = dx / dist * force;
        const fy: number = dy / dist * force;
        a.vx += fx;
        a.vy += fy;
        b.vx -= fx;
        b.vy -= fy;
      }
      for (let i = 0; i < count; i++) {
        const p: GraphLayoutPoint = live[i];
        if (present[i].path === pinnedPath) {
          p.vx = 0;
          p.vy = 0;
          continue;
        }
        p.vx += (width / 2 - p.x) * Graph.gravity;
        p.vy += (height / 2 - p.y) * Graph.gravity;
        p.x += p.vx;
        p.y += p.vy;
        p.vx *= Graph.damping;
        p.vy *= Graph.damping;
      }
      for (let i = 0; i < count; i++) {
        for (let j = i + 1; j < count; j++) {
          const a: GraphLayoutPoint = live[i];
          const b: GraphLayoutPoint = live[j];
          let dx: number = a.x - b.x;
          let dy: number = a.y - b.y;
          let dist: number = Math.sqrt(dx * dx + dy * dy);
          const minDist: number = radii[i] + radii[j] + Graph.collidePad;
          if (dist < minDist) {
            if (dist < 0.01) {
              dx = 1;
              dy = 0;
              dist = 1;
            }
            const push: number = (minDist - dist) / 2;
            dx = dx / dist * push;
            dy = dy / dist * push;
            a.x += dx;
            a.y += dy;
            b.x -= dx;
            b.y -= dy;
          }
        }
      }
    }
    for (let i = 0; i < count; i++) {
      const target: GraphPoint | undefined = points.get(present[i].path);
      if (target !== undefined) {
        target.x = live[i].x;
        target.y = live[i].y;
      }
    }
  }

  /* ---- 13.13 / 13.14 / 13.15 动效纯逻辑（缓动 / 编排延迟；状态机在页面层）---- */

  /**
   * CSS cubic-bezier(x1,y1,x2,y2) 定时函数求值（原型动画曲线 1:1）。
   * Newton-Raphson 求控制参数 t 使 bezierX(t)=k，再取 bezierY(t)；失败回退二分。
   */
  static cubicBezierAt(x1: number, y1: number, x2: number, y2: number, k: number): number {
    const x: number = k < 0 ? 0 : (k > 1 ? 1 : k);
    if (x <= 0) {
      return 0;
    }
    if (x >= 1) {
      return 1;
    }
    const bezX = (t: number): number => 3 * (1 - t) * (1 - t) * t * x1
      + 3 * (1 - t) * t * t * x2 + t * t * t;
    const bezY = (t: number): number => 3 * (1 - t) * (1 - t) * t * y1
      + 3 * (1 - t) * t * t * y2 + t * t * t;
    const dBezX = (t: number): number => 3 * (1 - t) * (1 - t) * x1
      + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2);
    let t: number = x;
    let hit: boolean = false;
    for (let i = 0; i < 8; i++) {
      const err: number = bezX(t) - x;
      if (Math.abs(err) < 1e-6) {
        hit = true;
        break;
      }
      const d: number = dBezX(t);
      if (Math.abs(d) < 1e-6) {
        break;
      }
      t -= err / d;
    }
    if (!hit) {
      let lo: number = 0;
      let hi: number = 1;
      t = x;
      for (let i = 0; i < 24; i++) {
        const mid: number = (lo + hi) / 2;
        if (bezX(mid) < x) {
          lo = mid;
        } else {
          hi = mid;
        }
        t = (lo + hi) / 2;
        if (hi - lo < 1e-6) {
          break;
        }
      }
    }
    return bezY(t);
  }

  /** 13.13 入场弹入曲线：cubic-bezier(.2,1.5,.4,1)（中段过冲 > 1 再回落）。 */
  static popEaseAt(k: number): number {
    return KnowledgeGraphService.cubicBezierAt(0.2, 1.5, 0.4, 1, k);
  }

  /** CSS ease-out 曲线（cubic-bezier(0,0,.58,1)）：连线生长 / 脉冲环用。 */
  static easeOutAt(k: number): number {
    return KnowledgeGraphService.cubicBezierAt(0, 0, 0.58, 1, k);
  }

  /** 13.14 镜头飞行曲线：e = 1-(1-k)³（原型 graphFlyTo 1:1）。 */
  static flyEaseAt(k: number): number {
    const x: number = k < 0 ? 0 : (k > 1 ? 1 : k);
    return 1 - (1 - x) * (1 - x) * (1 - x);
  }

  /** 二次贝塞尔取点（13.13 连线按分数生长绘制；与 edgeControlPoint 同一条曲线）。 */
  static quadPointAt(ax: number, ay: number, cx: number, cy: number,
    bx: number, by: number, k: number): number[] {
    const x: number = k < 0 ? 0 : (k > 1 ? 1 : k);
    const inv: number = 1 - x;
    return [inv * inv * ax + 2 * inv * x * cx + x * x * bx,
      inv * inv * ay + 2 * inv * x * cy + x * x * by];
  }

  /**
   * 13.13 入场编排：节点按距舞台中心距离升序排名，延迟 = 名次 × 34ms
   * （无坐标的节点排最后）；返回 路径 → 延迟毫秒。
   */
  static introDelaysOf(points: Map<string, GraphPoint>, nodes: GraphNode[],
    stageW: number, stageH: number): Map<string, number> {
    const cx: number = stageW / 2;
    const cy: number = stageH / 2;
    const ranked: GraphNode[] = nodes.slice();
    const distOf = (node: GraphNode): number => {
      const p: GraphPoint | undefined = points.get(node.path);
      if (p === undefined) {
        return Number.POSITIVE_INFINITY;
      }
      return Math.sqrt((p.x - cx) * (p.x - cx) + (p.y - cy) * (p.y - cy));
    };
    ranked.sort((left: GraphNode, right: GraphNode): number => {
      const dl: number = distOf(left);
      const dr: number = distOf(right);
      if (dl !== dr) {
        return dl - dr;
      }
      return left.path < right.path ? -1 : (left.path > right.path ? 1 : 0);
    });
    const delays: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < ranked.length; i++) {
      delays.set(ranked[i].path, i * Graph.introStaggerMs);
    }
    return delays;
  }

  /**
   * 13.15 生长回放编排：按笔记创建时间（回退 mtime，GraphData.mtimes）升序排名，
   * 延迟 = 名次 × 170ms；无时间记录排最后（路径字典序保证确定性）。
   */
  static replayDelaysOf(nodes: GraphNode[], mtimes: Map<string, number>): Map<string, number> {
    const timeOf = (node: GraphNode): number => {
      const t: number | undefined = mtimes.get(node.path);
      return t === undefined || !(t > 0) ? Number.POSITIVE_INFINITY : t;
    };
    const ranked: GraphNode[] = nodes.slice();
    ranked.sort((left: GraphNode, right: GraphNode): number => {
      const tl: number = timeOf(left);
      const tr: number = timeOf(right);
      if (tl !== tr) {
        return tl - tr;
      }
      return left.path < right.path ? -1 : (left.path > right.path ? 1 : 0);
    });
    const delays: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < ranked.length; i++) {
      delays.set(ranked[i].path, i * Graph.replayStaggerMs);
    }
    return delays;
  }
}
