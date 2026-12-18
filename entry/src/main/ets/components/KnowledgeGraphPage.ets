/**
 * KnowledgeGraphPage.ets —— 知识图谱页面（v2.13 13.1–13.18 原生）
 *
 * 口径真源：docs/releases/v2.13/需求文档.md（三稿 13.19–13.22）+
 * docs/prototype/v2/index.html renderGraph / graphLayout / .graph-*。
 * 纯逻辑层 KnowledgeGraphService（布局 / 子集 / 详情数据）不动，本文件只画页面。
 *
 * 形态（13.1）：单屏 / 双 / 三屏同构——顶栏（返回 + 标题副标题 + 全库/本篇 + 查找）
 * + 全屏画布 + 浮动控件（显示选项 / 图例 / 缩略图 / 缩放 / 详情卡）。
 * 外观（13.19）：默认星图（深空 + 星点 + 暗角），可切简洁外观（浅底点阵）。
 *
 * 已知有意偏离（验收记录 §6.2 详述）：选中不重布局（世界坐标在筛选时固定，
 * 拖拽经 relax 局部松弛）。
 *
 * 动效（13.13 / 13.14 / 13.15，2026-12-05 补齐）：16ms 帧驱动 —— 入场（节点弹入 +
 * 连线生长 + 标题淡入）、选中（流动虚线热边 + 0.56s 镜头飞行 + 当前笔记脉冲环）、
 * 生长回放（创建时间回退 mtime 排序 + 顶部角标）。reduceMotion 时入场直接呈现终态、
 * 镜头即时定位（系统「减少动态效果」读取口未核实，见 api_notes U1，默认 false）。
 * 滚轮 / 触控板（13.7，2026-12-05 补齐）：.onAxisEvent 通用事件（API 17+，旧
 * 「Canvas 无滚轮事件」结论已由 SDK 核实推翻）—— 滚轮按光标锚点缩放（步长钳 3 档，
 * 方向取轴值符号），触控板双指平移；方向语义待真机核对（api_notes AP 组延伸）。
 *
 * 红线（硬约束 16）：图谱不埋点、不写日志、不上报。
 */
import { GraphClusterLabel, GraphData, GraphEdge, GraphLayoutEdgeInput, GraphLayoutNodeInput,
  GraphLinkItem, GraphLinks, GraphNeighborSets,
  GraphNode, GraphPoint, GraphViewFilter, KnowledgeGraphService } from '../model/KnowledgeGraphService';
import { computeGraphLayoutAsync } from '../model/KnowledgeGraphLayoutTask';
import { FontSize, Graph, Radius, Size, Space, Weight } from '../common/Tokens';
import { symbolGlyphOf } from '../common/Icons';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { promptAction } from '@kit.ArkUI';

/** 装饰星点（占屏比例坐标，加载时一次生成，不持久化）。 */
interface GraphStar {
  fx: number;
  fy: number;
  r: number;
  a: number;
}

/** v2.35 35.3：hitTest 对星座标签命中的返回前缀（与真实笔记路径区分；笔记路径不含该字符）。 */
const CLUSTER_HIT_PREFIX: string = '\u0001cluster:';

@Component
export struct KnowledgeGraphPage {
  @Prop vaultName: string = '';
  /** 单屏：查找占第二行、详情卡落底部、图例与缩略图隐藏。 */
  @Prop singleScreen: boolean = false;
  /** 入口笔记（笔记菜单进入时即为中心 / 选中 / 当前笔记虚线环）。 */
  @Prop currentNotePath: string = '';

  /** v2.13 13.10：入口指定的中心笔记（'' = 全库视角）；与 currentNotePath（当前笔记环）分离。 */
  @Prop entryCenterPath: string = '';
  /** 13.13：系统「减少动态效果」（宿主传入；读取口未核实 api_notes U1，默认关）。 */
  @Prop reduceMotion: boolean = false;

  /** v2.34 34.1：顶部状态栏避让高度（px，TYPE_SYSTEM 动态发布，三形态高度未记载禁硬编码）。 */
  @StorageProp('statusBarHeightPx') statusBarHeightPx: number = 0;
  /**
   * v2.42：系统栏沉浸态门控。图谱页挂载即 enter('hidden')，正常恒为 true；
   * 同门控用于防御取票晚于首帧布局的时序窗口，并与 Index / VaultSidebar 语义统一。
   */
  @StorageProp('systemBarsImmersive') systemBarsImmersive: boolean = false;
  loadGraphData: () => Promise<GraphData | null> = (): Promise<GraphData | null> => {
    return Promise.resolve(null);
  };
  readNoteText: (path: string) => string = (_path: string) => '';
  onOpenNote: (path: string) => void = (_path: string) => {};
  onBack: () => void = () => {};

  @State private loading: boolean = true;
  @State private loadFailed: boolean = false;
  @State private fullData: GraphData | null = null;
  @State private viewFocus: string = 'global';
  @State private centerPath: string = '';
  @State private depth: number = 2;
  /** v2.29：默认显示孤立笔记，对齐 v2.13 需求 13.6 与原型（graphShowOrphans=true）；此前默认 false 会让双链稀疏的库在全库视角默认空图。 */
  @State private showOrphans: boolean = true;
  @State private allLabels: boolean = false;
  /** v2.13 验收反馈（2026-12-05）：默认外观跟随系统主题——深色→星图，浅色→简洁；「星图」开关仍可手动切换。 */
  @State private cosmos: boolean = AppStorage.get<string>('appTheme') === 'dark';
  /** v2.67：系统明暗或用户显示主题变化时，已挂载的图谱即时重算配色。 */
  @StorageProp('appTheme') @Watch('onAppThemeChanged') private appTheme: string = 'light';
  @State private hiddenFolders: string[] = [];
  @State private searchQuery: string = '';
  @State private selectedPath: string = '';
  @State private toolsOpen: boolean = false;
  @State private hoverPath: string = '';
  @State private viewNoteCount: number = 0;
  /** 全库展示上限（2026-12-13）是否生效：超限被 capGlobalData 裁剪时副标题明示核心子集。 */
  @State private globalCapped: boolean = false;
  /** 全库笔记总数（未裁剪），供副标题「核心 N / 共 M 篇」。 */
  @State private globalTotal: number = 0;
  /**
   * 2026-12-13 空态误显修复：TaskPool 布局在途门控。布局（含全库投影 / 本篇异步布局）
   * 未落地前 viewNoteCount 仍是上一视图（首进为 0），此时不允许出现「没有符合筛选的笔记」，
   * 统一显示「正在读取知识库…」；视角分段也按本标记保留，避免先隐藏再刷出。
   */
  @State private layoutPending: boolean = false;
  @State private detailLinks: GraphLinks = { out: [], back: [] };
  @State private detailWordCount: number = 0;
  /**
   * v2.35 35.6：详情卡链接方向分段页签（'out' 链接到 / 'back' 被引用），默认 out。
   * 页面临时状态不持久化；每次选中新节点在 loadDetail 复位为 out。
   */
  @State private graphInspectorTab: string = 'out';
  @State private legendFolders: string[] = [];
  /** v2.35 35.3：星座标签聚焦的文件夹（'' = 未聚焦）；聚焦时他组降透明，再点 / 空白 / Esc 取消。 */
  @State private graphFolderFocus: string = '';
  /** v2.24 缩放百分比读数：与私有 zoom 同源，applyZoom 统一刷新，点按回 100%。 */
  @State private zoomLabel: string = '100%';

  private renderSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.renderSettings);
  private minimapCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.renderSettings);
  private viewData: GraphData | null = null;
  private points: Map<string, GraphPoint> = new Map<string, GraphPoint>();
  /** 异步布局任务序号：applyFilters 连续触发时只采纳最新一次的布局结果（旧任务完成即丢弃）。 */
  private layoutSeq: number = 0;
  /**
   * 全库视角的全量力导向布局缓存（未做 fitToViewport 的原始坐标）。
   * 全库 filter（文件夹隐藏 / 孤立开关 / 星图外观）只改显隐、不改图结构，
   * 复用这一份坐标做 projectPoints 投影即可，不再每次重跑 O(n²) 布局（2026-12-07 性能修复）。
   * 切到本篇（local，真裁剪）再回到全库时仍命中；aboutToDisappear 随组件回收。
   */
  private globalLayout: Map<string, GraphPoint> | null = null;
  /** globalLayout 对应的动态展示上限（缓存键）：折叠 / 展开使 cap 变化时缓存失效，防 projectPoints miss。 */
  private globalLayoutCap: number = -1;
  /** 在途的全量布局任务：连续触发 filter 时复用同一个 Promise，避免 TaskPool 任务堆积。 */
  private globalLayoutInFlight: Promise<Map<string, GraphPoint>> | null = null;
  /** 在途任务对应的 cap：不同 cap 的任务互不复用，旧 cap 任务完成不得污染新缓存。 */
  private globalLayoutInFlightCap: number = -1;
  /** 页面销毁标记：aboutToDisappear 后异步布局续体不得再落结果 / 重启帧驱动，否则孤儿 16ms 定时器会把全图重绘挂在别的页面上。 */
  private disposed: boolean = false;
  private pathToNode: Map<string, GraphNode> = new Map<string, GraphNode>();
  private labelCut: number = 0;
  /** v2.35 35.2：当前视图节点 ≤40 时全显标题（主/次分级），大库沿用旧显隐。 */
  private smallLibrary: boolean = false;
  /** v2.35 35.3：星座标签几何（世界坐标，随 zoom/pan 投影；每次 rebuildView 重算）。 */
  private clusterLabels: GraphClusterLabel[] = [];
  /** 35.3：星座标签的屏幕投影（供 ArkUI 隐形读屏按钮定位；drawGraph 末尾刷新）。 */
  @State private clusterLabelScreens: GraphClusterLabel[] = [];
  private zoom: number = 1;
  private panX: number = 0;
  private panY: number = 0;
  private stageW: number = 0;
  private stageH: number = 0;
  private stageGlobalX: number = 0;
  private stageGlobalY: number = 0;
  private canvasReady: boolean = false;
  private minimapReady: boolean = false;
  private stars: GraphStar[] = [];
  private mmScale: number = 1;
  private mmOffX: number = 0;
  private mmOffY: number = 0;
  // 触摸手势（onTouch 手动双指捏合；PinchEvent 字段未核实，不用 PinchGesture）
  private gMode: number = 0;
  private gStartX: number = 0;
  private gStartY: number = 0;
  private gMoved: number = 0;
  private gDragPath: string = '';
  private gDragOrigX: number = 0;
  private gDragOrigY: number = 0;
  private gPanOrigX: number = 0;
  private gPanOrigY: number = 0;
  private gStartZoom: number = 1;
  private gPinchDist: number = 0;
  private gAnchorX: number = 0;
  private gAnchorY: number = 0;
  private lastTapTime: number = 0;
  private lastTapPath: string = '';
  private lastTapX: number = 0;
  private lastTapY: number = 0;
  // 鼠标（2in1 / 平板键鼠：悬停高亮 + 按下拖拽平移）
  private mMode: number = 0;
  private mStartX: number = 0;
  private mStartY: number = 0;
  private mMoved: number = 0;
  private mDragPath: string = '';
  private mDragOrigX: number = 0;
  private mDragOrigY: number = 0;
  private mPanOrigX: number = 0;
  private mPanOrigY: number = 0;
  // 13.13 / 13.14 / 13.15 动效：16ms 帧驱动 + 入场 / 飞行 / 回放三组状态
  private animTimer: number = -1;
  private animT0: number = 0;
  /**
   * 当前笔记脉冲环截止时间戳（2026-12-13 卡顿修复）：每次视图落地后开放
   * Graph.pulseLoopCount 个脉冲周期；超过后脉冲环停画、帧驱动对该节点不再保活。
   * 0 = 无脉冲窗口。全库视角下 currentNotePath 恒在视图内，旧实现的无限脉冲会让
   * 16ms 全量重绘永不自停，是全库视角进入即卡死的直接原因。
   */
  private pulseUntilTs: number = 0;
  private introActive: boolean = false;
  private introPlayed: boolean = false;
  private introNodeDelay: Map<string, number> = new Map<string, number>();
  private introEdgeDelay: Map<string, number> = new Map<string, number>();
  private introTotalMs: number = 0;
  private flyActive: boolean = false;
  private flyT0: number = 0;
  private flyFromZoom: number = 1;
  private flyFromX: number = 0;
  private flyFromY: number = 0;
  private flyToZoom: number = 1;
  private flyToX: number = 0;
  private flyToY: number = 0;
  private replayActive: boolean = false;
  private replayShownCount: number = 0;
  private replayOrder: string[] = [];
  @State private replayCaption: string = '';
  @State private replayCaptionVisible: boolean = false;
  // 2026-12-10 卡顿修复（profiler：Frame_LAP-AL10 …T215539，主线程 51% CPU、
  // 一帧内触摸 120Hz 与 16ms 定时器叠加全量重绘 2–3 次）——重绘合并 + 帧内缓存。
  /** 主图置脏：手势 / 查找 / 选项等多点触发合并为 animTick 内一帧一次全量重绘。 */
  private drawDirty: boolean = false;
  /** 缩略图置脏：仅镜头变化（拖拽 / 缩放 / 平移 / 视图切换）需要，选中态不重画缩略图。 */
  private minimapDirty: boolean = false;
  /** 背景离屏位图（星图渐变 + 90 星点 + 暗角 / 简洁底 + 点阵），尺寸或外观变化才重渲。 */
  private bgBitmap: ImageBitmap | null = null;
  /** 背景位图失效标记：canvas onReady / 舞台尺寸变化 / 星图开关翻转时置位。 */
  private bgDirty: boolean = true;
  /** 边弯曲方向符号缓存（边键 → hashOf 奇偶 ±1）：符号只随边集变化，不再每帧每边全串哈希。 */
  private edgeBendSign: Map<string, number> = new Map<string, number>();
  /** 星核柔光 sprite 缓存（色调 × 半径 → 离屏位图）：替代每节点每帧 createRadialGradient。 */
  private glowSprites: Map<string, ImageBitmap> = new Map<string, ImageBitmap>();

  aboutToAppear(): void {
    // 13.5：从笔记入口进来 → 本篇视角 + 预选中；从「⋯」应用组进来 → 全库视角不预选。
    if (this.entryCenterPath.length > 0) {
      this.viewFocus = 'local';
      this.centerPath = this.entryCenterPath;
      this.selectedPath = this.entryCenterPath;
    }
    for (let i: number = 0; i < Graph.starCount; i++) {
      const star: GraphStar = {
        fx: Math.random(),
        fy: Math.random(),
        r: Graph.starMinR + Math.random() * (Graph.starMaxR - Graph.starMinR),
        a: Graph.starMinA + Math.random() * (Graph.starMaxA - Graph.starMinA)
      };
      this.stars.push(star);
    }
    this.loadGraphData().then((data: GraphData | null): void => {
      this.loading = false;
      if (data === null) {
        this.loadFailed = true;
        return;
      }
      this.fullData = data;
      const byPath: Map<string, GraphNode> = new Map<string, GraphNode>();
      const folders: string[] = [];
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < data.nodes.length; i++) {
        byPath.set(data.nodes[i].path, data.nodes[i]);
        const top: string = data.nodes[i].topFolder;
        if (!seen.has(top)) {
          seen.add(top);
          folders.push(top);
        }
      }
      folders.sort((left: string, right: string): number => left < right ? -1 : (left > right ? 1 : 0));
      this.pathToNode = byPath;
      this.legendFolders = folders;
      // 数据先于 Canvas 首帧就绪时也先挂在途态（stage 未就绪 applyFilters 会直接 return），
      // 由随后 onStageArea 的首次 applyFilters 复位，杜绝该时序窗口的筛选空态误显。
      this.layoutPending = true;
      if (this.stageW > 0 && this.stageH > 0) {
        this.applyFilters(true);
      }
      if (this.selectedPath.length > 0) {
        this.loadDetail(this.selectedPath);
      }
    }).catch((): void => {
      this.loading = false;
      this.loadFailed = true;
    });
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.stopTicker();
    // 2026-12-10 卡顿修复：释放离屏缓存（背景位图为屏级 RGBA；柔光 sprite 与边符号随组件回收）。
    this.bgBitmap = null;
    this.bgDirty = true;
    this.glowSprites.clear();
    this.edgeBendSign.clear();
  }

  /* ---- 取值 ---- */

  /**
   * v2.34 34.1：状态栏避让（vp），顶栏 padding.top 叠加此值，控件不被状态栏图标压住。
   * v2.42：门控为仅沉浸态生效；图谱页正常恒沉浸，非沉浸（首帧取票前等时序窗口）回落 0，
   * 交由 ArkUI 默认安全区，避免与默认避让双重叠加。
   */
  private statusBarClearanceVp(): number {
    if (!this.systemBarsImmersive) {
      return 0;
    }
    return px2vp(Math.max(0, this.statusBarHeightPx));
  }

  private detailNode(): GraphNode | null {
    const node: GraphNode | undefined = this.pathToNode.get(this.selectedPath);
    return node === undefined ? null : node;
  }

  /** v2.35 35.6：当前方向页签下的链接列表（一次只渲染一个列表，原型 gi-tabpanel 同口径）。 */
  private detailTabItems(): GraphLinkItem[] {
    return this.graphInspectorTab === 'back' ? this.detailLinks.back : this.detailLinks.out;
  }

  /** v2.35 35.6：宽屏详情卡限高 = 画布高 − 顶栏 84vp − s16×3.4（原型 v4 calc 公式，vp 直算）。 */
  private detailWideMaxHeight(): number {
    return Math.max(0, this.stageH - Graph.detailTop - Graph.detailWideBottomGap);
  }

  private toneColor(index: number): string {
    const palette: string[] = this.cosmos ? Graph.toneCosmos : Graph.tonePlain;
    return palette[index % palette.length];
  }

  private folderToneOf(folder: string): number {
    const index: number = this.legendFolders.indexOf(folder);
    return index < 0 ? 0 : index % KnowledgeGraphService.toneCount;
  }

  private subtitle(): string {
    const full: GraphData | null = this.fullData;
    if (this.viewFocus === 'local') {
      const node: GraphNode | undefined = this.pathToNode.get(this.centerPath);
      const title: string = node === undefined ? this.centerPath : node.title;
      return this.vaultName + ' · 以「' + title + '」为中心 · '
        + this.viewNoteCount.toString() + ' 篇';
    }
    const noteCount: number = full === null ? 0 : full.nodes.length;
    const edgeCount: number = full === null ? 0 : full.edges.length;
    let text: string = this.vaultName + ' · ' + noteCount.toString() + ' 篇笔记 · '
      + edgeCount.toString() + ' 条链接';
    if (this.globalCapped) {
      // 全库展示上限（2026-12-13）：明示核心子集，避免误以为全库只有这些笔记。
      text += ' · 已按连接度显示核心 ' + this.viewNoteCount.toString()
        + ' / ' + this.globalTotal.toString() + ' 篇';
    }
    return text;
  }

  /** 图谱固定深色面板（星图 / 简洁外观的浮层统一色）。 */
  private uiInk(): ResourceColor {
    return this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary');
  }

  private uiMuted(): ResourceColor {
    return this.cosmos ? $r('app.color.graph_muted') : $r('app.color.text_tertiary');
  }

  private uiLine(): ResourceColor {
    return this.cosmos ? $r('app.color.graph_line') : $r('app.color.line');
  }

  private uiFloat(): ResourceColor {
    return this.cosmos ? $r('app.color.graph_float') : $r('app.color.bg_card');
  }

  private uiAccent(): ResourceColor {
    return this.cosmos ? $r('app.color.graph_blue') : $r('app.color.brand');
  }

  private uiChipBg(active: boolean): ResourceColor {
    if (!active) {
      return Color.Transparent;
    }
    return this.cosmos ? $r('app.color.graph_line') : $r('app.color.bg_secondary');
  }

  /* ---- 数据与视图 ---- */

  /** intro = 13.13 入场动效播不播：打开 / 切视角 / 切深度传 true；筛选与外观开关传 false。
   * 布局走 TaskPool 子线程（2026-12-06 冻屏修复）：主线程 vSyncTask 曾被同步布局占满 7s+。 */
  private async applyFilters(intro: boolean): Promise<void> {
    const full: GraphData | null = this.fullData;
    if (full === null || this.stageW <= 0 || this.stageH <= 0) {
      return;
    }
    // 2026-12-13 空态误显修复：布局在途期间显式挂起，覆盖层只显加载文案、不误显筛选空态。
    this.layoutPending = true;
    this.cancelReplay();
    this.flyActive = false;
    const filter: GraphViewFilter = {
      focus: this.viewFocus,
      centerPath: this.centerPath,
      depth: this.depth,
      showOrphans: this.showOrphans,
      hiddenFolders: new Set<string>(this.hiddenFolders)
    };
    // 全库展示上限（2026-12-13 用户拍板「要做限制」+ 验收反馈改随屏幕动态「还是
    // 太多了，你不考虑我是单屏还是多屏的吗」+ 二次收紧「无论单屏还是三屏都太多
    // 了」）：上限 = clamp(舞台面积 / 每节点面积预算, 12, 64)——XT2 单屏
    // 380×689 → 16、全展开 1061×671 → 44；超限时按连接度保留前 N 个核心节点；
    // 先裁再筛——布局与视图同源，显隐筛选只投影缓存坐标不重排。本篇视角 BFS
    // 深度天然裁剪、不受限。
    const globalCap: number = KnowledgeGraphService.dynamicGlobalCap(this.stageW, this.stageH);
    const layoutSource: GraphData = this.viewFocus === 'global'
      ? KnowledgeGraphService.capGlobalData(full, globalCap)
      : full;
    this.globalCapped = layoutSource.nodes.length < full.nodes.length;
    this.globalTotal = full.nodes.length;
    const view: GraphData = KnowledgeGraphService.subsetOf(layoutSource, filter);
    const seq: number = ++this.layoutSeq;
    let points: Map<string, GraphPoint>;
    try {
      if (this.viewFocus === 'global') {
        // 全库视角：全量力导向布局只算一次并缓存；纯显隐筛选只投影缓存坐标（O(n)），
        // 不再每次重跑 O(n²) 布局，也不再向 TaskPool 堆积重复任务（2026-12-07 性能修复）。
        const cachedLayout: Map<string, GraphPoint> =
          await this.resolveGlobalLayout(layoutSource, globalCap);
        points = KnowledgeGraphService.projectPoints(cachedLayout,
          view.nodes, this.stageW / 2, this.stageH / 2);
      } else {
        // 本篇视角是真 BFS 裁剪（图结构变化），仍按子集异步布局。
        // TaskPool 只收无代理的纯数组 DTO（2026-12-13 空图修复），在此逐字段浅拷贝。
        const nodeInputs: GraphLayoutNodeInput[] = [];
        for (let i = 0; i < view.nodes.length; i++) {
          const node: GraphNode = view.nodes[i];
          nodeInputs.push({ path: node.path, degree: node.degree, toneIndex: node.toneIndex });
        }
        const edgeInputs: GraphLayoutEdgeInput[] = [];
        for (let i = 0; i < view.edges.length; i++) {
          const edge: GraphEdge = view.edges[i];
          edgeInputs.push({ source: edge.source, target: edge.target });
        }
        points = await computeGraphLayoutAsync(nodeInputs, edgeInputs,
          this.stageW, this.stageH, this.cosmos);
      }
      if (seq !== this.layoutSeq || this.disposed) {
        // 被更新的一次调用取代 / 页面已销毁：挂起态由最新调用或 aboutToDisappear 收尾，这里直接丢弃。
        return;
      }
      this.viewData = view;
      this.points = points;
      // 2026-12-10 卡顿修复：边集随视图变化，方向符号缓存整表失效（key 稳定可重算）。
      this.edgeBendSign.clear();
      KnowledgeGraphService.fitToViewport(this.points, view.nodes, this.stageW, this.stageH, this.cosmos);
      this.applyZoom(1);
      this.panX = 0;
      this.panY = 0;
      this.labelCut = KnowledgeGraphService.labelCutOf(view.nodes);
      this.smallLibrary = KnowledgeGraphService.showAllLabels(view.nodes);
      this.viewNoteCount = view.nodes.length;
      // 35.3：星座标签按新视图重算；视图变化后旧聚焦若已不在分组内则清空。
      this.clusterLabels = KnowledgeGraphService.clusterLabelsOf(view.nodes, this.points);
      if (this.graphFolderFocus.length > 0
        && this.clusterLabels.find((label: GraphClusterLabel): boolean =>
          label.folder === this.graphFolderFocus) === undefined) {
        this.graphFolderFocus = '';
      }
      // 2026-12-13 卡顿修复：脉冲环随每次视图落地重新开窗，限播 Graph.pulseLoopCount 轮后自停。
      this.pulseUntilTs = Date.now() + Graph.pulsePeriodMs * Graph.pulseLoopCount;
      this.layoutPending = false;
      if (intro && !this.reduceMotion && view.nodes.length > 0) {
        this.startIntro();
      } else {
        if (intro) {
          this.introPlayed = true;
        }
        this.requestDraw(true);
      }
    } catch {
      // TaskPool 异常（派发失败 / 序列化拒绝等）：复位挂起态，避免加载文案永久停留；
      // 旧视图（若有）保持可见，不写日志不埋点（硬约束 16）。
      if (seq === this.layoutSeq && !this.disposed) {
        this.layoutPending = false;
      }
    }
  }

  /**
    * 全库视角的全量力导向布局（缓存 + 在途去重，均按动态展示上限 cap 做键）：
    *  - 同 cap 已有缓存直接返回，filter 连点零重算；
    *  - 折叠 / 展开使 cap 变化（2026-12-13 验收反馈动态上限）：旧缓存只覆盖旧节点
    *    子集，直接复用会让新节点 projectPoints miss——cap 变了必须重排；
    *  - 同一时刻只允许一个 TaskPool 布局任务，连续触发复用同一 Promise，避免任务排队堆积；
    *  - 不同 cap 的在途任务互不复用，旧 cap 任务完成不得把旧坐标写进新缓存；
    *  - 入参用 layoutSource（capGlobalData 裁剪后的节点 / 边），与视图同源——坐标确定、稳定。
    * 存的是未视口拟合的原始坐标；调用方 projectPoints 出副本后再 fitToViewport。
    */
  private async resolveGlobalLayout(source: GraphData, cap: number): Promise<Map<string, GraphPoint>> {
    const cached: Map<string, GraphPoint> | null = this.globalLayout;
    if (cached !== null && this.globalLayoutCap === cap) {
      return cached;
    }
    const inFlight: Promise<Map<string, GraphPoint>> | null = this.globalLayoutInFlight;
    if (inFlight !== null && this.globalLayoutInFlightCap === cap) {
      return inFlight;
    }
    // TaskPool 只收无代理的纯数组 DTO（2026-12-13 空图修复），在此逐字段浅拷贝节点 / 边。
    const nodeInputs: GraphLayoutNodeInput[] = [];
    for (let i = 0; i < source.nodes.length; i++) {
      const node: GraphNode = source.nodes[i];
      nodeInputs.push({ path: node.path, degree: node.degree, toneIndex: node.toneIndex });
    }
    const edgeInputs: GraphLayoutEdgeInput[] = [];
    for (let i = 0; i < source.edges.length; i++) {
      const edge: GraphEdge = source.edges[i];
      edgeInputs.push({ source: edge.source, target: edge.target });
    }
    const task: Promise<Map<string, GraphPoint>> =
      computeGraphLayoutAsync(nodeInputs, edgeInputs, this.stageW, this.stageH, this.cosmos);
    this.globalLayoutInFlight = task;
    this.globalLayoutInFlightCap = cap;
    try {
      const layout: Map<string, GraphPoint> = await task;
      if (!this.disposed && this.globalLayoutInFlightCap === cap) {
        this.globalLayout = layout;
        this.globalLayoutCap = cap;
      }
      return layout;
    } finally {
      if (this.globalLayoutInFlightCap === cap) {
        this.globalLayoutInFlight = null;
        this.globalLayoutInFlightCap = -1;
      }
    }
  }

  /* ---- 13.13 / 13.14 / 13.15 动效驱动 ---- */

  /** 13.13 入场编排：节点按距中心距离弹入（34ms 错峰）、连线生长、标题淡入。 */
  private startIntro(): void {
    const view: GraphData | null = this.viewData;
    if (view === null || view.nodes.length === 0) {
      this.introPlayed = true;
      return;
    }
    this.cancelReplay();
    this.introNodeDelay = KnowledgeGraphService.introDelaysOf(this.points, view.nodes,
      this.stageW, this.stageH);
    this.stageEdgeDelays(Graph.introEdgeExtraMs);
    this.animT0 = Date.now();
    this.introActive = true;
    this.introPlayed = true;
    this.requestDraw(true);
  }

  /** 13.15 生长回放：清空选中，按创建时间（回退 mtime）逐篇点亮 + 顶部角标。 */
  private startReplay(): void {
    const view: GraphData | null = this.viewData;
    if (view === null || view.nodes.length === 0) {
      return;
    }
    this.deselect();
    const mtimes: Map<string, number> = this.fullData === null
      ? new Map<string, number>() : this.fullData.mtimes;
    this.introNodeDelay = KnowledgeGraphService.replayDelaysOf(view.nodes, mtimes);
    this.stageEdgeDelays(Graph.replayEdgeExtraMs);
    const order: string[] = [];
    for (let i = 0; i < view.nodes.length; i++) {
      order.push(view.nodes[i].path);
    }
    order.sort((left: string, right: string): number =>
      (this.introNodeDelay.get(left) ?? 0) - (this.introNodeDelay.get(right) ?? 0));
    this.replayOrder = order;
    this.replayShownCount = 0;
    this.replayCaption = '';
    this.replayCaptionVisible = true;
    this.replayActive = true;
    this.animT0 = Date.now();
    this.introActive = true;
    this.requestDraw(true);
  }

  /** 中断回放（筛选 / 入场重播 / 手动停止）；画布终态由调用方重绘。 */
  private cancelReplay(): void {
    if (!this.replayActive && !this.replayCaptionVisible) {
      return;
    }
    this.replayActive = false;
    this.replayCaptionVisible = false;
    this.replayCaption = '';
    this.introActive = false;
  }

  /** 依据节点延迟表生成 边键 → 延迟（max 两端 + extra），并累计动画总时长。 */
  private stageEdgeDelays(extraMs: number): void {
    const view: GraphData | null = this.viewData;
    const edgeDelay: Map<string, number> = new Map<string, number>();
    let total: number = 0;
    if (view !== null) {
      for (let i = 0; i < view.nodes.length; i++) {
        const d: number = this.introNodeDelay.get(view.nodes[i].path) ?? 0;
        total = Math.max(total, d + Graph.introNodeDurMs,
          d + Graph.introLabelDelayMs + Graph.introLabelDurMs);
      }
      for (let i = 0; i < view.edges.length; i++) {
        const edge: GraphEdge = view.edges[i];
        const d: number = Math.max(this.introNodeDelay.get(edge.source) ?? 0,
          this.introNodeDelay.get(edge.target) ?? 0) + extraMs;
        edgeDelay.set(edge.source + '|' + edge.target, d);
        total = Math.max(total, d + Graph.introEdgeDurMs);
      }
    }
    this.introEdgeDelay = edgeDelay;
    this.introTotalMs = total;
  }

  /** 13.15 回放角标：每 170ms 点亮一篇（「第 k / N 篇 · 标题」），完成 1800ms 后隐藏。 */
  private replayTick(now: number): void {
    const elapsed: number = now - this.animT0;
    const count: number = this.replayOrder.length;
    const lit: number = Math.min(count, Math.floor(elapsed / Graph.replayStaggerMs));
    if (lit !== this.replayShownCount) {
      this.replayShownCount = lit;
      if (lit >= count) {
        this.replayCaption = '回放完成 · ' + count.toString() + ' 篇笔记';
      } else {
        const node: GraphNode | undefined = this.pathToNode.get(this.replayOrder[lit]);
        this.replayCaption = '第 ' + (lit + 1).toString() + ' / ' + count.toString()
          + ' 篇 · ' + (node === undefined ? '' : node.title);
      }
    }
    if (lit >= count && elapsed >= count * Graph.replayStaggerMs + Graph.replayEndHoldMs) {
      this.replayCaptionVisible = false;
      this.replayActive = false;
    }
  }

  private ensureTicker(): void {
    if (this.disposed || this.animTimer >= 0) {
      return;
    }
    this.animTimer = setInterval((): void => { this.animTick(); }, Graph.animFrameMs);
  }

  private stopTicker(): void {
    if (this.animTimer >= 0) {
      clearInterval(this.animTimer);
      this.animTimer = -1;
    }
  }

  /**
   * 统一重绘调度（2026-12-10 卡顿修复）：只置脏并保活帧驱动，
   * 由 animTick 在 16ms 节拍内消费——同一帧内 120Hz 触摸 Move 与定时器动画
   * 不再各自全量重绘（此前一个 vsync 最多画 2–3 次全图）。
   * @param needMinimap true 时缩略图一并置脏（镜头变化才需要；纯选中 / 悬停不重画缩略图）。
   */
  private requestDraw(needMinimap: boolean): void {
    if (this.disposed) {
      return;
    }
    this.drawDirty = true;
    if (needMinimap) {
      this.minimapDirty = true;
    }
    this.ensureTicker();
  }

  /** 帧驱动（~16ms）：入场 / 飞行 / 回放一次性推进；选中流动虚线持续重绘；
   * 当前笔记脉冲环只在 pulseUntilTs 窗口内保活（2026-12-13 限次修复，播完即停）；
   * 手势 / 查找 / 选项的置脏请求在帧内合并消费（一帧最多一次全量重绘），空闲即停。 */
  private animTick(): void {
    if (this.disposed) {
      this.stopTicker();
      return;
    }
    const now: number = Date.now();
    const animating: boolean = this.introActive || this.flyActive || this.replayActive;
    // 全库视角下 currentNotePath 恒在视图内：无限脉冲会让该分支恒真、16ms 全量重绘永不自停，
    // 表现为进入全库视角即卡死（2026-12-13）。脉冲限窗后窗口外不再驱动帧循环。
    const currentPulsing: boolean = this.currentNotePath.length > 0
      && this.points.has(this.currentNotePath)
      && (this.pulseUntilTs > 0 && now < this.pulseUntilTs);
    const looping: boolean = (this.selectedPath.length > 0 && this.points.has(this.selectedPath))
      || currentPulsing;
    if (!animating && !looping && !this.drawDirty) {
      this.stopTicker();
      return;
    }
    if (this.introActive && now - this.animT0 >= this.introTotalMs) {
      this.introActive = false;
    }
    if (this.flyActive) {
      const k: number = Math.min(1, (now - this.flyT0) / Graph.flyDurMs);
      const e: number = KnowledgeGraphService.flyEaseAt(k);
      this.applyZoom(this.flyFromZoom + (this.flyToZoom - this.flyFromZoom) * e);
      this.panX = this.flyFromX + (this.flyToX - this.flyFromX) * e;
      this.panY = this.flyFromY + (this.flyToY - this.flyFromY) * e;
      if (k >= 1) {
        this.flyActive = false;
        this.minimapDirty = true;
      }
    }
    if (this.replayActive) {
      this.replayTick(now);
    }
    if (this.drawDirty || animating || looping) {
      this.drawDirty = false;
      this.drawGraph();
    }
    if (this.minimapDirty) {
      this.minimapDirty = false;
      this.drawMinimap();
    }
  }

  /** 边弯曲方向符号（边键哈希奇偶 ±1）缓存：符号只随边集变化，
   * 每帧重绘不再对每条边做全串 hashOf（profiler：hashOf 多调用点合计 ~0.65s/19.3s）。
   * 视图重建（applyFilters）时整表清空；miss 即回源计算并记忆。 */
  private edgeBendSignOf(edgeKey: string): number {
    const cached: number | undefined = this.edgeBendSign.get(edgeKey);
    if (cached !== undefined) {
      return cached;
    }
    const sign: number = (KnowledgeGraphService.hashOf(edgeKey) & 1) === 1 ? 1 : -1;
    this.edgeBendSign.set(edgeKey, sign);
    return sign;
  }

  /** edgeControlPoint 的页面版：几何（中点垂直偏移，min(edgeBend*len, edgeBendMax)）逐位同源，
   * 仅把方向符号换成缓存查询——端点会随拖拽 / 松弛移动，坐标每帧照算，方向不重算。 */
  private controlPointOf(ax: number, ay: number, bx: number, by: number, edgeKey: string): number[] {
    const mx: number = (ax + bx) / 2;
    const my: number = (ay + by) / 2;
    const dx: number = bx - ax;
    const dy: number = by - ay;
    const len: number = Math.sqrt(dx * dx + dy * dy);
    if (len <= 0) {
      return [mx, my];
    }
    const offset: number = Math.min(Graph.edgeBend * len, Graph.edgeBendMax)
      * this.edgeBendSignOf(edgeKey);
    return [mx - (dy / len) * offset, my + (dx / len) * offset];
  }

  /**
   * 背景离屏位图（星图渐变 + 星点 + 暗角 / 简洁底 + 点阵），整层只随尺寸 / 外观变化重渲，
   * 每帧一次 drawImage 替代逐笔重画（profiler：背景渐变 + 90 星点每帧重画占主线程显著份额）。
   * OffscreenCanvas → getContext('2d') → transferToImageBitmap → drawImage 链路已按
   * SDK d.ts 核实（全部 @since 8，api_notes AP3）；getContext 拿不到时返回 null，
   * 调用方回落原直接绘制路径，视觉不变。
   */
  private renderBackgroundBitmap(unit: number): ImageBitmap | null {
    const off: OffscreenCanvas = new OffscreenCanvas(this.canvasCtx.width, this.canvasCtx.height);
    const octx: OffscreenCanvasRenderingContext2D | undefined = off.getContext('2d');
    if (octx === undefined) {
      return null;
    }
    const w: number = off.width;
    const h: number = off.height;
    if (this.cosmos) {
      const cx: number = w * 0.5;
      const cy: number = h * 0.46;
      const bg: CanvasGradient = octx.createRadialGradient(cx, cy, 0, cx, cy,
        Math.max(w, h) * 0.85);
      bg.addColorStop(0, Graph.spaceGradient[0]);
      bg.addColorStop(0.52, Graph.spaceGradient[1]);
      bg.addColorStop(1, Graph.spaceGradient[2]);
      octx.fillStyle = bg;
      octx.fillRect(0, 0, w, h);
      octx.fillStyle = Graph.starInk;
      for (let i = 0; i < this.stars.length; i++) {
        const star: GraphStar = this.stars[i];
        octx.globalAlpha = star.a;
        octx.beginPath();
        octx.arc(star.fx * w, star.fy * h, star.r * unit, 0, Math.PI * 2);
        octx.fill();
      }
      octx.globalAlpha = 1;
      const vg: CanvasGradient = octx.createRadialGradient(cx, h * 0.5,
        Math.min(w, h) * 0.35, cx, h * 0.5, Math.max(w, h) * 0.72);
      vg.addColorStop(0, Graph.transparent);
      vg.addColorStop(1, Graph.vignette);
      octx.fillStyle = vg;
      octx.fillRect(0, 0, w, h);
    } else {
      octx.fillStyle = Graph.plainBg;
      octx.fillRect(0, 0, w, h);
      octx.fillStyle = Graph.plainGrid;
      const step: number = Graph.plainGridStep * unit;
      const dot: number = Math.max(1, unit * 0.5);
      for (let gx = step; gx < w; gx += step) {
        for (let gy = step; gy < h; gy += step) {
          octx.fillRect(gx, gy, dot, dot);
        }
      }
    }
    return off.transferToImageBitmap();
  }

  /**
   * 星核柔光 sprite（色调 × 半径 → 离屏位图）：替代每节点每帧 createRadialGradient。
   * 常态半径按 nodeRadius 量化（度数 ≤9 档），缓存键命中率高；入场缩放 / 悬停留中的
   * 非常态半径不查缓存（避免一次性 key 堆积），调用方回落原渐变画法。上限 64 张兜底。
   */
  private glowSpriteOf(tone: string, r: number): ImageBitmap | null {
    if (r <= 0) {
      return null;
    }
    const key: string = tone + '@' + r.toFixed(1);
    const cached: ImageBitmap | undefined = this.glowSprites.get(key);
    if (cached !== undefined) {
      return cached;
    }
    const glowR: number = r + Graph.coreGlowExtend;
    const supersample: number = 2;
    const size: number = Math.ceil(glowR * 2) * supersample;
    const off: OffscreenCanvas = new OffscreenCanvas(size, size);
    const octx: OffscreenCanvasRenderingContext2D | undefined = off.getContext('2d');
    if (octx === undefined) {
      return null;
    }
    const center: number = size / 2;
    const glow: CanvasGradient = octx.createRadialGradient(center, center,
      r * 0.5 * supersample, center, center, glowR * supersample);
    glow.addColorStop(0, tone);
    glow.addColorStop(1, Graph.transparent);
    octx.fillStyle = glow;
    octx.beginPath();
    octx.arc(center, center, glowR * supersample, 0, Math.PI * 2);
    octx.fill();
    const sprite: ImageBitmap = off.transferToImageBitmap();
    if (this.glowSprites.size >= 64) {
      this.glowSprites.clear();
    }
    this.glowSprites.set(key, sprite);
    return sprite;
  }

  private loadDetail(path: string): void {
    const full: GraphData | null = this.fullData;
    // v2.35 35.6：每次选中新节点，方向页签复位到「链接到」（原型 graphInspectorTab 不跨节点记忆）。
    this.graphInspectorTab = 'out';
    if (full === null || !this.pathToNode.has(path)) {
      this.detailLinks = { out: [], back: [] };
      this.detailWordCount = 0;
      return;
    }
    this.detailLinks = KnowledgeGraphService.linksOf(full, path);
    const text: string = this.readNoteText(path);
    this.detailWordCount = KnowledgeGraphService.wordCountOf(text);
  }

  private selectNode(path: string): void {
    this.selectedPath = path;
    this.loadDetail(path);
    this.flyTo(path);
    this.requestDraw(false);
  }

  private deselect(): void {
    if (this.selectedPath.length === 0) {
      return;
    }
    this.selectedPath = '';
    this.detailLinks = { out: [], back: [] };
    this.detailWordCount = 0;
    this.graphInspectorTab = 'out';
    this.requestDraw(false);
  }

  /**
   * v2.35 35.3 星座标签聚焦：点同一标签取消，点不同标签切换；
   * 聚焦只改显隐强调（他组降透明），不改视图数据 / 布局 / 镜头。
   */
  private toggleFolderFocus(folder: string): void {
    this.graphFolderFocus = this.graphFolderFocus === folder ? '' : folder;
    this.requestDraw(false);
  }

  /** 35.3：空白处点按同时取消节点选中与文件夹聚焦。 */
  private clearFolderFocus(): void {
    if (this.graphFolderFocus.length > 0) {
      this.graphFolderFocus = '';
      this.requestDraw(false);
    }
  }

  /** 35.3：键盘 Esc 退出文件夹聚焦（Enter / 空格触发走读屏按钮自身 onClick）。 */
  private onStageKey(event: KeyEvent): void {
    if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE
      && this.graphFolderFocus.length > 0) {
      this.clearFolderFocus();
    }
  }

  /** 13.14/13.22 镜头飞行：0.56s 平滑飞到目标（ease 1-(1-k)³，缩放 1.15–1.45）；
   * reduceMotion 时即时定位。宽屏让位详情卡，单屏纵向偏上。 */
  private flyTo(path: string): void {
    const p: GraphPoint | undefined = this.points.get(path);
    if (p === undefined || this.stageW <= 0) {
      return;
    }
    const target: number = Math.min(Graph.flyMax, Math.max(Graph.flyMin, this.zoom));
    const room: number = this.singleScreen ? 0
      : Math.min(Graph.detailW, this.stageW * Graph.detailWRatio) + Space.s6;
    const toZoom: number = target;
    const toX: number = (this.stageW - room) / 2 - p.x * target;
    const toY: number = (this.singleScreen ? this.stageH * 0.32 : this.stageH / 2) - p.y * target;
    if (this.reduceMotion) {
      this.applyZoom(toZoom);
      this.panX = toX;
      this.panY = toY;
      this.flyActive = false;
      this.requestDraw(true);
      return;
    }
    this.flyFromZoom = this.zoom;
    this.flyFromX = this.panX;
    this.flyFromY = this.panY;
    this.flyToZoom = toZoom;
    this.flyToX = toX;
    this.flyToY = toY;
    this.flyT0 = Date.now();
    this.flyActive = true;
    this.ensureTicker();
  }

  /** v2.24 统一缩放写入口：刷新 Canvas 用的私有 zoom 与响应式百分比读数（AK-01）。 */
  private applyZoom(value: number): void {
    this.zoom = value;
    this.zoomLabel = Math.round(value * 100) + '%';
  }

  /** 光标锚点缩放：缩放前后 (x,y) 指向同一世界坐标（13.7 滚轮 / 缩放按钮共用）。 */
  private zoomAt(x: number, y: number, factor: number): void {
    const target: number = Math.min(Graph.zoomMax, Math.max(Graph.zoomMin, this.zoom * factor));
    const wx: number = (x - this.panX) / this.zoom;
    const wy: number = (y - this.panY) / this.zoom;
    this.applyZoom(target);
    this.panX = x - wx * target;
    this.panY = y - wy * target;
    this.requestDraw(true);
  }

  private zoomStep(factor: number): void {
    if (this.stageW <= 0) {
      return;
    }
    this.flyActive = false;
    this.zoomAt(this.stageW / 2, this.stageH / 2, factor);
  }

  /**
   * 13.7 滚轮 / 触控板：scrollStep ≠ 0 = 鼠标滚轮 → 光标锚点缩放
   * （档数钳 wheelStepMax，方向取轴值符号，向下滚 = 缩小）；
   * 否则按轴值平移（触控板双指）。方向语义未做真机实测，验收时核对。
   */
  private onStageAxis(event: AxisEvent): void {
    if (this.stageW <= 0 || this.stageH <= 0) {
      return;
    }
    if (event.action === AxisAction.CANCEL) {
      return;
    }
    const step: number = event.scrollStep ?? 0;
    const vert: number = event.getVerticalAxisValue();
    const horiz: number = event.getHorizontalAxisValue();
    if (step !== 0) {
      this.flyActive = false;
      const magnitude: number = Math.min(Math.abs(step), Graph.wheelStepMax);
      const downward: boolean = vert !== 0 ? vert > 0 : step > 0;
      this.zoomAt(event.x, event.y,
        Math.pow(downward ? Graph.zoomStepOut : Graph.zoomStepIn, magnitude));
      return;
    }
    if (vert === 0 && horiz === 0) {
      return;
    }
    this.flyActive = false;
    this.panX += horiz;
    this.panY += vert;
    this.requestDraw(true);
  }

  private resetView(): void {
    this.flyActive = false;
    this.applyZoom(1);
    this.panX = 0;
    this.panY = 0;
    this.requestDraw(true);
  }

  private searchEnter(): void {
    const full: GraphData | null = this.fullData;
    if (full === null) {
      return;
    }
    for (let i = 0; i < full.nodes.length; i++) {
      if (KnowledgeGraphService.matchesQuery(full.nodes[i], this.searchQuery)) {
        this.selectNode(full.nodes[i].path);
        return;
      }
    }
  }

  /**
   * v2.41：视角 chip 统一点击入口。禁用态（仅「本篇」且无中心笔记）不再静默无响应，
   * 给静态引导 toast——toast 文案不含任何笔记信息 / 文件名 / 路径（硬约束 16）。
   * switchFocus 保持纯切换、不弹 toast，供详情卡「以此为中心」等复用路径直接调用。
   */
  private onFocusChipClick(key: string, enabled: boolean): void {
    if (!enabled) {
      promptAction.showToast({ message: '请先打开一篇笔记，再查看以该笔记为中心的图谱' });
      return;
    }
    this.switchFocus(key);
  }

  private switchFocus(key: string): void {
    if (key === 'local') {
      const center: string = this.currentNotePath.length > 0
        ? this.currentNotePath : this.selectedPath;
      if (center.length === 0) {
        return;
      }
      this.viewFocus = 'local';
      this.centerPath = center;
    } else {
      this.viewFocus = 'global';
    }
    this.applyFilters(true);
  }

  private flipOption(key: string): void {
    if (key === 'orphans') {
      this.showOrphans = !this.showOrphans;
      this.applyFilters(false);
    } else if (key === 'labels') {
      this.allLabels = !this.allLabels;
      this.requestDraw(false);
    } else if (key === 'cosmos') {
      this.cosmos = !this.cosmos;
      this.bgDirty = true;
      this.applyFilters(false);
    }
  }

  private onAppThemeChanged(): void {
    const nextCosmos: boolean = this.appTheme === 'dark';
    if (nextCosmos === this.cosmos) {
      return;
    }
    this.cosmos = nextCosmos;
    this.bgDirty = true;
    this.applyFilters(false);
  }

  private toggleFolder(folder: string): void {
    const next: string[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.hiddenFolders.length; i++) {
      if (this.hiddenFolders[i] === folder) {
        removed = true;
      } else {
        next.push(this.hiddenFolders[i]);
      }
    }
    if (!removed) {
      next.push(folder);
    }
    this.hiddenFolders = next;
    this.applyFilters(false);
  }

  /**
   * v2.40：当前是否携带会剔除节点的显示筛选（与 KnowledgeGraphService.isFilterEmptying
   * 同口径）。UI 层直读 @State、不构造 Set；@Builder 体内调用，状态变化随 ArkUI 刷新重算，
   * 不引入按值布尔参数（v2.30 L-7 教训）。
   */
  private displayFilterActive(): boolean {
    return this.hiddenFolders.length > 0 || !this.showOrphans;
  }

  /**
   * v2.40：空态一键恢复——清空文件夹隐藏、孤立开关复位为开（v2.29 默认值），重跑筛选。
   * 视角 / 深度 / 搜索 / 全部标题 / 星图外观 / 星座聚焦不属于显示筛选，一律不动。
   */
  private resetGraphFilters(): void {
    this.hiddenFolders = [];
    this.showOrphans = true;
    this.applyFilters(false);
  }

  /* ---- 画布：主图 ---- */

  private showLabelOf(node: GraphNode, neighbors: Set<string>): boolean {
    // v2.35 35.2：小库（≤40 节点）全显标题，主次分级只影响字号 / 颜色，不影响显隐。
    if (this.smallLibrary) {
      return true;
    }
    if (this.allLabels || this.zoom >= Graph.zoomLabelAll) {
      return true;
    }
    if (node.path === this.selectedPath || node.path === this.hoverPath
      || node.path === this.currentNotePath) {
      return true;
    }
    if (neighbors.has(node.path)) {
      return true;
    }
    return node.degree >= this.labelCut;
  }

  private drawGraph(): void {
    const ctx: CanvasRenderingContext2D = this.canvasCtx;
    if (!this.canvasReady || this.stageW <= 0 || this.stageH <= 0) {
      return;
    }
    const unit: number = ctx.width / this.stageW;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    // 2026-12-10 卡顿修复：背景整层离屏缓存——尺寸 / 外观变化才重渲，
    // 每帧一次 drawImage 替代逐笔重画（渐变 + 90 星点 + 暗角 / 点阵）；
    // OffscreenCanvas 拿不到 2d 上下文时回落原直接绘制，视觉不变（api_notes AP3）。
    if (this.bgDirty || this.bgBitmap === null) {
      this.bgBitmap = this.renderBackgroundBitmap(unit);
      this.bgDirty = false;
    }
    if (this.bgBitmap !== null) {
      ctx.drawImage(this.bgBitmap, 0, 0);
    } else if (this.cosmos) {
      const cx: number = ctx.width * 0.5;
      const cy: number = ctx.height * 0.46;
      const bg: CanvasGradient = ctx.createRadialGradient(cx, cy, 0, cx, cy,
        Math.max(ctx.width, ctx.height) * 0.85);
      bg.addColorStop(0, Graph.spaceGradient[0]);
      bg.addColorStop(0.52, Graph.spaceGradient[1]);
      bg.addColorStop(1, Graph.spaceGradient[2]);
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, ctx.width, ctx.height);
      ctx.fillStyle = Graph.starInk;
      for (let i = 0; i < this.stars.length; i++) {
        const star: GraphStar = this.stars[i];
        ctx.globalAlpha = star.a;
        ctx.beginPath();
        ctx.arc(star.fx * ctx.width, star.fy * ctx.height, star.r * unit, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.globalAlpha = 1;
      const vg: CanvasGradient = ctx.createRadialGradient(cx, ctx.height * 0.5,
        Math.min(ctx.width, ctx.height) * 0.35, cx, ctx.height * 0.5,
        Math.max(ctx.width, ctx.height) * 0.72);
      vg.addColorStop(0, Graph.transparent);
      vg.addColorStop(1, Graph.vignette);
      ctx.fillStyle = vg;
      ctx.fillRect(0, 0, ctx.width, ctx.height);
    } else {
      ctx.fillStyle = Graph.plainBg;
      ctx.fillRect(0, 0, ctx.width, ctx.height);
      ctx.fillStyle = Graph.plainGrid;
      const step: number = Graph.plainGridStep * unit;
      const dot: number = Math.max(1, unit * 0.5);
      for (let gx = step; gx < ctx.width; gx += step) {
        for (let gy = step; gy < ctx.height; gy += step) {
          ctx.fillRect(gx, gy, dot, dot);
        }
      }
    }
    const view: GraphData | null = this.viewData;
    if (view === null) {
      return;
    }
    ctx.setTransform(this.zoom * unit, 0, 0, this.zoom * unit, this.panX * unit, this.panY * unit);
    const sel: string = this.selectedPath;
    const selVisible: boolean = sel.length > 0 && this.points.has(sel);
    const neighbors: Set<string> = new Set<string>();
    if (selVisible) {
      for (let i = 0; i < view.edges.length; i++) {
        if (view.edges[i].source === sel) {
          neighbors.add(view.edges[i].target);
        } else if (view.edges[i].target === sel) {
          neighbors.add(view.edges[i].source);
        }
      }
    }
    const hov: string = this.hoverPath;
    const query: string = this.searchQuery.trim();
    const now: number = Date.now();
    const introOn: boolean = this.introActive;
    let selTone: string = '';
    if (selVisible) {
      const selNode: GraphNode | undefined = this.pathToNode.get(sel);
      selTone = selNode === undefined ? '' : this.toneColor(selNode.toneIndex);
    }
    // v2.35 35.5：热边方向锚点——选中优先，无选中时用悬停节点；出 / 反链集合按锚点一次算好。
    const hotAnchor: string = selVisible ? sel : hov;
    let dirSets: GraphNeighborSets | null = null;
    if (hotAnchor.length > 0) {
      dirSets = KnowledgeGraphService.neighborPathSets(view, hotAnchor);
    }
    for (let i = 0; i < view.edges.length; i++) {
      const edge = view.edges[i];
      const pa: GraphPoint | undefined = this.points.get(edge.source);
      const pb: GraphPoint | undefined = this.points.get(edge.target);
      if (pa === undefined || pb === undefined) {
        continue;
      }
      const edgeKey: string = edge.source + '|' + edge.target;
      const hot: boolean = (selVisible && (edge.source === sel || edge.target === sel))
        || (hov.length > 0 && (edge.source === hov || edge.target === hov));
      // v2.35 35.3：文件夹聚焦时，跨组 / 他组边降到 14%；两端同属聚焦组的边保持。
      let focusDimmed: boolean = false;
      if (this.graphFolderFocus.length > 0) {
        const srcNode: GraphNode | undefined = this.pathToNode.get(edge.source);
        const dstNode: GraphNode | undefined = this.pathToNode.get(edge.target);
        focusDimmed = srcNode === undefined || dstNode === undefined
          || srcNode.topFolder !== this.graphFolderFocus
          || dstNode.topFolder !== this.graphFolderFocus;
      }
      // 2026-12-10 卡顿修复：控制点几何照旧逐帧算（端点随拖拽 / 松弛移动），
      // 弯曲方向符号走边键缓存，不再每边每帧全串 hashOf。
      const c: number[] = this.controlPointOf(pa.x, pa.y, pb.x, pb.y, edgeKey);
      // v2.35 35.5：热边按出链 / 反链分三类（原型 .graph-edge.hot.out/.back/.both）。
      // 锚点 = 选中节点（无选中时悬停节点）；双向边同时在出 / 反两个邻接集合里。
      if (!introOn && dirSets !== null && (edge.source === hotAnchor || edge.target === hotAnchor)) {
        const other: string = edge.source === hotAnchor ? edge.target : edge.source;
        const isOut: boolean = dirSets.outPaths.has(other);
        const isBack: boolean = dirSets.backPaths.has(other);
        // 反链单边把绘制端点对调：让路径起点恒为写链接的一方（锚点），
        // dashoffset 负向流动方向就恒沿「写链接方 → 被链接方」（原型 data-rev 同口径）。
        const drawFromAnchor: boolean = isBack && !isOut;
        const p0: GraphPoint = drawFromAnchor ? pb : pa;
        const p1: GraphPoint = drawFromAnchor ? pa : pb;
        const revKey: string = drawFromAnchor ? (edge.target + '|' + edge.source) : edgeKey;
        const cRev: number[] = this.controlPointOf(p0.x, p0.y, p1.x, p1.y, revKey);
        const len: number = this.quadLengthOf(p0, cRev, p1);
        const otherNode: GraphNode | undefined = this.pathToNode.get(other);
        const otherTone: string = otherNode === undefined ? selTone : this.toneColor(otherNode.toneIndex);
        ctx.strokeStyle = this.cosmos ? otherTone : Graph.flowInkPlain;
        ctx.lineCap = 'butt';
        if (isBack && !isOut) {
          // 反链（被引用）：点线流 2.6px、80% 不透明、圆头、dash .001/.03、周期 1.2s。
          ctx.globalAlpha = Graph.dirBackAlpha;
          ctx.lineWidth = Graph.dirBackWidth;
          ctx.lineCap = 'round';
          ctx.setLineDash([len * Graph.dirBackDashOn, len * Graph.dirBackDashOff]);
          ctx.lineDashOffset = this.reduceMotion ? 0
            : -len * Graph.dirBackOffset * ((now % Graph.dirFlowPeriodMs) / Graph.dirFlowPeriodMs);
        } else {
          // 出链（链接到）/ 双向：实线流 2.4px、dash .05/.012、周期 1.2s。
          ctx.globalAlpha = 1;
          ctx.lineWidth = Graph.dirOutWidth;
          ctx.setLineDash([len * Graph.dirOutDashOn, len * Graph.dirOutDashOff]);
          ctx.lineDashOffset = this.reduceMotion ? 0
            : -len * Graph.dirOutOffset * ((now % Graph.dirFlowPeriodMs) / Graph.dirFlowPeriodMs);
        }
        ctx.beginPath();
        ctx.moveTo(p0.x, p0.y);
        ctx.quadraticCurveTo(cRev[0], cRev[1], p1.x, p1.y);
        ctx.stroke();
        ctx.setLineDash([]);
        ctx.lineDashOffset = 0;
        ctx.lineCap = 'butt';
        continue;
      }
      // 13.13 / 13.15：入场 / 回放期间连线按分数生长（dashoffset 1→0 的 Canvas 等价）。
      let fraction: number = 1;
      if (introOn) {
        const delay: number = this.introEdgeDelay.get(edgeKey) ?? 0;
        const k: number = (now - this.animT0 - delay) / Graph.introEdgeDurMs;
        if (k <= 0) {
          continue;
        }
        fraction = k >= 1 ? 1 : KnowledgeGraphService.easeOutAt(k);
      }
      if (this.cosmos) {
        ctx.globalAlpha = hot ? Graph.edgeHotAlpha : (selVisible ? Graph.edgeHoverAlpha : Graph.edgeAlpha);
        if (focusDimmed) {
          ctx.globalAlpha *= Graph.clusterFocusDimAlpha;
        }
        ctx.strokeStyle = Graph.edgeInk;
        ctx.lineWidth = hot ? Graph.edgeHotWidth : Graph.edgeWidth;
      } else {
        ctx.globalAlpha = focusDimmed ? Graph.clusterFocusDimAlpha : 1;
        ctx.strokeStyle = hot ? Graph.plainEdgeHot : Graph.plainEdge;
        ctx.lineWidth = hot ? Graph.plainEdgeHotWidth : Graph.plainEdgeWidth;
      }
      ctx.beginPath();
      ctx.moveTo(pa.x, pa.y);
      if (fraction >= 1) {
        ctx.quadraticCurveTo(c[0], c[1], pb.x, pb.y);
      } else {
        const steps: number = 14;
        for (let s = 1; s <= steps; s++) {
          const q: number[] = KnowledgeGraphService.quadPointAt(pa.x, pa.y, c[0], c[1],
            pb.x, pb.y, fraction * s / steps);
          ctx.lineTo(q[0], q[1]);
        }
      }
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
    for (let i = 0; i < view.nodes.length; i++) {
      const node: GraphNode = view.nodes[i];
      const p: GraphPoint | undefined = this.points.get(node.path);
      if (p === undefined) {
        continue;
      }
      // 13.13：入场弹出（cubic-bezier(.2,1.5,.4,1)，含过冲）；未到出场时间的节点整段跳过。
      const introDelay: number = this.introNodeDelay.get(node.path) ?? 0;
      let introScale: number = 1;
      let introAlpha: number = 1;
      let labelAlpha: number = 1;
      if (introOn) {
        const k: number = (now - this.animT0 - introDelay) / Graph.introNodeDurMs;
        if (k <= 0) {
          continue;
        }
        const eased: number = KnowledgeGraphService.popEaseAt(Math.min(1, k));
        introScale = k >= 1 ? 1 : eased;
        introAlpha = k >= 1 ? 1 : Math.min(1, eased);
        const kl: number = (now - this.animT0 - introDelay - Graph.introLabelDelayMs)
          / Graph.introLabelDurMs;
        if (kl <= 0) {
          labelAlpha = 0;
        } else {
          labelAlpha = kl >= 1 ? 1 : KnowledgeGraphService.easeOutAt(kl);
        }
      }
      let r: number = KnowledgeGraphService.nodeRadius(node, this.cosmos) * introScale;
      if (node.path === hov) {
        r *= Graph.hoverScale;
      }
      let alpha: number = introAlpha;
      if (query.length > 0) {
        alpha *= KnowledgeGraphService.matchesQuery(node, query) ? 1 : 0.18;
      } else if (selVisible) {
        alpha *= (node.path === sel || neighbors.has(node.path)) ? 1 : Graph.dimAlpha;
      }
      // v2.35 35.3：文件夹聚焦时，他组节点降到 14%（与查询 / 选中降透明叠乘）。
      if (this.graphFolderFocus.length > 0 && node.topFolder !== this.graphFolderFocus) {
        alpha *= Graph.clusterFocusDimAlpha;
      }
      const tone: string = this.toneColor(node.toneIndex);
      ctx.globalAlpha = alpha;
      if (this.cosmos) {
        // v2.35 35.1 扁平星核：柔光（drop-shadow(0 0 7px tone70%) 的径向近似）+ 实心核心 +
        // 2vp 偏亮描边；去掉旧的白色高光径向渐变（玻璃弹珠质感）。
        const glowR: number = r + Graph.coreGlowExtend;
        // 2026-12-10 卡顿修复：常态半径（非入场缩放 / 非悬停留）的柔光走
        // tone×r 离屏 sprite 缓存，每帧 drawImage 替代每节点 createRadialGradient；
        // 未命中（非常态半径 / 缓存异常）回落原渐变画法，视觉不变。
        const glowSprite: ImageBitmap | null =
          (introScale === 1 && node.path !== hov) ? this.glowSpriteOf(tone, r) : null;
        ctx.globalAlpha = alpha
          * (node.degree === 0 ? Graph.coreGlowAlphaOrphan : Graph.coreGlowAlpha);
        if (glowSprite !== null) {
          ctx.drawImage(glowSprite, p.x - glowR, p.y - glowR, glowR * 2, glowR * 2);
        } else {
          const glow: CanvasGradient = ctx.createRadialGradient(p.x, p.y, r * 0.5, p.x, p.y, glowR);
          glow.addColorStop(0, tone);
          glow.addColorStop(1, Graph.transparent);
          ctx.fillStyle = glow;
          ctx.beginPath();
          ctx.arc(p.x, p.y, glowR, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.globalAlpha = alpha;
        const isCurrent: boolean = node.path === this.currentNotePath;
        // 当前笔记反相：白芯 + 4vp 色调环（白芯仍保留脉冲环提示，见下方 current 分支）。
        ctx.fillStyle = isCurrent ? Graph.labelInk : tone;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.fill();
        ctx.strokeStyle = isCurrent ? tone : Graph.toneEdgeCosmos[node.toneIndex
          % Graph.toneEdgeCosmos.length];
        ctx.lineWidth = isCurrent ? Graph.coreCurrentRingWidth : Graph.coreEdgeWidth;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.stroke();
      } else {
        ctx.fillStyle = Graph.plainPaper;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.fill();
        ctx.globalAlpha = alpha * 0.22;
        ctx.fillStyle = tone;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.fill();
        ctx.globalAlpha = alpha;
        ctx.strokeStyle = node.degree === 0 ? Graph.plainMuted : tone;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.stroke();
      }
      if (node.path === sel) {
        // v2.35 35.1：选中 = 3vp 白描边（星图），简洁外观沿用 2.5vp。
        ctx.strokeStyle = Graph.focusStroke;
        ctx.lineWidth = this.cosmos ? Graph.coreSelectedWidth : 2.5;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r + 3, 0, Math.PI * 2);
        ctx.stroke();
      } else if (node.path === this.currentNotePath
        && this.pulseUntilTs > 0 && now < this.pulseUntilTs) {
        // 13.14：当前笔记脉冲环（2.4s ease-out，scale .85→1.7，alpha .8→0）。
        // 2026-12-13 卡顿修复：限播 Graph.pulseLoopCount 轮，窗口外只保留白芯 + 色调环静态态。
        const phase: number = (now % Graph.pulsePeriodMs) / Graph.pulsePeriodMs;
        const pe: number = KnowledgeGraphService.easeOutAt(phase);
        ctx.globalAlpha = alpha * Graph.pulseAlphaFrom * (1 - pe);
        ctx.strokeStyle = Graph.focusStroke;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.arc(p.x, p.y, (r + 3)
          * (Graph.pulseScaleFrom + (Graph.pulseScaleTo - Graph.pulseScaleFrom) * pe),
          0, Math.PI * 2);
        ctx.stroke();
        ctx.globalAlpha = alpha;
      }
      if (query.length > 0 && KnowledgeGraphService.matchesQuery(node, query)) {
        ctx.strokeStyle = this.cosmos ? Graph.matchStrokeCosmos : Graph.matchStrokePlain;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r + 5, 0, Math.PI * 2);
        ctx.stroke();
      }
      if (this.showLabelOf(node, neighbors)) {
        let label: string = node.title;
        if (label.length > Graph.labelMaxChars) {
          label = label.substring(0, Graph.labelMaxChars) + '…';
        }
        // v2.35 35.2：小库全显时按 35% 分级 —— 主标题 13px/600/graph-ink，
        // 次标题 12px/500/muted；次标题在悬停 / 选中 / 当前笔记 / 邻居时提亮到主标题色。
        const highlighted: boolean = node.path === this.selectedPath
          || node.path === this.hoverPath || node.path === this.currentNotePath
          || neighbors.has(node.path);
        const primary: boolean = !this.smallLibrary
          || KnowledgeGraphService.isPrimaryLabel(node, this.labelCut)
          || highlighted;
        const fontPx: number = primary
          ? (this.cosmos ? Graph.labelPrimaryFont : Graph.labelFontPlain)
          : (this.cosmos ? Graph.labelSecondaryFontCosmos : Graph.labelSecondaryFontPlain);
        const fontWeight: number = primary ? Graph.labelPrimaryWeight
          : Graph.labelSecondaryWeight;
        ctx.globalAlpha = alpha * labelAlpha;
        ctx.font = fontWeight.toString() + ' ' + fontPx.toString() + 'px sans-serif';
        ctx.textAlign = 'center';
        ctx.lineWidth = Graph.labelStrokeWidth;
        ctx.lineJoin = 'round';
        ctx.strokeStyle = this.cosmos ? Graph.labelStroke : Graph.plainLabelStroke;
        const ly: number = p.y + r + (this.cosmos ? Graph.labelOffsetCosmos : Graph.labelOffsetPlain);
        ctx.strokeText(label, p.x, ly);
        if (this.cosmos) {
          ctx.fillStyle = primary ? Graph.labelInk : Graph.labelSecondaryInkCosmos;
        } else {
          ctx.fillStyle = primary ? Graph.plainLabel : Graph.plainMuted;
        }
        ctx.fillText(label, p.x, ly);
        ctx.globalAlpha = alpha;
      }
    }
    ctx.globalAlpha = 1;
    // v2.35 35.3：星座标签画在节点之上、屏幕变换复位前（仍在世界坐标 transform 内）。
    this.drawClusterLabels(ctx);
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    // 2026-12-10 卡顿修复：帧驱动保活移交 requestDraw（调用方置脏时 ensureTicker）；
    // 本方法只在 animTick 帧内消费，不再自持帧循环。
  }

  /** hex（#RRGGBB）+ alpha → rgba() 字符串；35.3 聚焦胶囊 / Canvas 无法引用 $r 资源时用。 */
  private hexWithAlpha(hex: string, alpha: number): string {
    const r: number = parseInt(hex.substring(1, 3), 16);
    const g: number = parseInt(hex.substring(3, 5), 16);
    const b: number = parseInt(hex.substring(5, 7), 16);
    return 'rgba(' + r.toString() + ',' + g.toString() + ',' + b.toString() + ','
      + alpha.toString() + ')';
  }

  /**
   * v2.35 35.3 星座标签绘制：每顶层文件夹群一枚「名称 · 篇数」，
   * 质心横位、最高节点上 30vp；聚焦组出 tone 16% 胶囊底 + tone 55% 描边，
   * 已选中节点时非聚焦标签降到 35%，未聚焦常态 92% 透明。
   * 同时把世界坐标投影成屏幕坐标写入 clusterLabelScreens，供 ArkUI 读屏按钮定位。
   */
  private drawClusterLabels(ctx: CanvasRenderingContext2D): void {
    const screens: GraphClusterLabel[] = [];
    const focusOn: boolean = this.graphFolderFocus.length > 0;
    for (let i = 0; i < this.clusterLabels.length; i++) {
      const label: GraphClusterLabel = this.clusterLabels[i];
      const toneIndex: number = this.folderToneOf(label.folder);
      const tone: string = this.toneColor(toneIndex);
      const isFocus: boolean = focusOn && label.folder === this.graphFolderFocus;
      let alpha: number = 0.92;
      if (focusOn && !isFocus) {
        alpha = Graph.clusterFocusDimAlpha;
      } else if (!focusOn && this.selectedPath.length > 0) {
        alpha = Graph.clusterLabelSelAlpha;
      }
      ctx.globalAlpha = alpha;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = Graph.clusterLabelWeight.toString() + ' '
        + Graph.clusterLabelFont.toString() + 'px sans-serif';
      const text: string = label.folder + ' · ' + label.count.toString() + ' 篇';
      if (isFocus) {
        // 聚焦胶囊：tone 16% 填充 + tone 55% 描边（原型 .gc-hit 120×24 rx12）。
        // 不用 ctx.roundRect（Canvas 圆角矩形接口可用性未在 api_notes 核实，硬约束 18）；
        // 用 arcTo 四段等价实现。
        ctx.fillStyle = this.hexWithAlpha(tone, Graph.clusterCapsuleFillAlpha);
        ctx.strokeStyle = this.hexWithAlpha(tone, Graph.clusterCapsuleStrokeAlpha);
        ctx.lineWidth = 1;
        const left: number = label.x - label.halfW;
        const top: number = label.y - label.halfH;
        const width: number = label.halfW * 2;
        const height: number = label.halfH * 2;
        const radius: number = label.halfH;
        ctx.beginPath();
        ctx.moveTo(left + radius, top);
        ctx.arcTo(left + width, top, left + width, top + height, radius);
        ctx.arcTo(left + width, top + height, left, top + height, radius);
        ctx.arcTo(left, top + height, left, top, radius);
        ctx.arcTo(left, top, left + width, top, radius);
        ctx.closePath();
        ctx.fill();
        ctx.stroke();
      }
      // 文字描深空底保证星图可读性（原型 paint-order: stroke, stroke-width 4）。
      ctx.lineWidth = Graph.labelStrokeWidth;
      ctx.lineJoin = 'round';
      ctx.strokeStyle = Graph.labelStroke;
      ctx.strokeText(text, label.x, label.y);
      ctx.fillStyle = tone;
      ctx.fillText(text, label.x, label.y);
      // 屏幕投影（复位 transform 前的世界坐标 → 画布像素，再 /unit 得 vp）。
      screens.push({
        folder: label.folder,
        count: label.count,
        x: (label.x * this.zoom + this.panX),
        y: (label.y * this.zoom + this.panY),
        halfW: label.halfW * this.zoom,
        halfH: label.halfH * this.zoom,
      });
    }
    ctx.globalAlpha = 1;
    ctx.textBaseline = 'alphabetic';
    this.clusterLabelScreens = screens;
  }

  /** 二次贝塞尔曲线长度（8 段折线近似），供流动虚线按曲线长度排 dash。 */
  private quadLengthOf(pa: GraphPoint, c: number[], pb: GraphPoint): number {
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

  /* ---- 画布：缩略图 ---- */

  private drawMinimap(): void {
    const ctx: CanvasRenderingContext2D = this.minimapCtx;
    if (!this.minimapReady || this.viewData === null || this.stageW <= 0) {
      return;
    }
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    const view: GraphData = this.viewData;
    if (view.nodes.length === 0) {
      return;
    }
    let minX: number = Number.POSITIVE_INFINITY;
    let maxX: number = Number.NEGATIVE_INFINITY;
    let minY: number = Number.POSITIVE_INFINITY;
    let maxY: number = Number.NEGATIVE_INFINITY;
    for (let i = 0; i < view.nodes.length; i++) {
      const p: GraphPoint | undefined = this.points.get(view.nodes[i].path);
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
    const pad: number = Space.s2;
    const spanX: number = Math.max(maxX - minX, 1);
    const spanY: number = Math.max(maxY - minY, 1);
    const scale: number = Math.min((ctx.width - pad * 2) / spanX, (ctx.height - pad * 2) / spanY);
    this.mmScale = scale;
    this.mmOffX = pad + (ctx.width - pad * 2 - spanX * scale) / 2 - minX * scale;
    this.mmOffY = pad + (ctx.height - pad * 2 - spanY * scale) / 2 - minY * scale;
    ctx.strokeStyle = this.cosmos ? Graph.edgeInk : Graph.plainEdge;
    ctx.globalAlpha = 0.5;
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (let i = 0; i < view.edges.length; i++) {
      const pa: GraphPoint | undefined = this.points.get(view.edges[i].source);
      const pb: GraphPoint | undefined = this.points.get(view.edges[i].target);
      if (pa === undefined || pb === undefined) {
        continue;
      }
      ctx.moveTo(pa.x * scale + this.mmOffX, pa.y * scale + this.mmOffY);
      ctx.lineTo(pb.x * scale + this.mmOffX, pb.y * scale + this.mmOffY);
    }
    ctx.stroke();
    ctx.globalAlpha = 1;
    for (let i = 0; i < view.nodes.length; i++) {
      const node: GraphNode = view.nodes[i];
      const p: GraphPoint | undefined = this.points.get(node.path);
      if (p === undefined) {
        continue;
      }
      ctx.fillStyle = this.toneColor(node.toneIndex);
      ctx.beginPath();
      ctx.arc(p.x * scale + this.mmOffX, p.y * scale + this.mmOffY,
        node.path === this.centerPath ? 3 : 2, 0, Math.PI * 2);
      ctx.fill();
    }
    const wx0: number = (0 - this.panX) / this.zoom;
    const wy0: number = (0 - this.panY) / this.zoom;
    const ww: number = this.stageW / this.zoom;
    const wh: number = this.stageH / this.zoom;
    ctx.strokeStyle = this.cosmos ? Graph.focusStroke : Graph.plainLabel;
    ctx.lineWidth = 1;
    ctx.strokeRect(wx0 * scale + this.mmOffX, wy0 * scale + this.mmOffY, ww * scale, wh * scale);
  }

  private onMinimapClick(event: ClickEvent): void {
    if (this.viewData === null || this.mmScale <= 0) {
      return;
    }
    this.flyActive = false;
    const px: number = event.x * this.minimapCtx.width / Graph.minimapW;
    const py: number = event.y * this.minimapCtx.height / Graph.minimapH;
    const wx: number = (px - this.mmOffX) / this.mmScale;
    const wy: number = (py - this.mmOffY) / this.mmScale;
    this.panX = this.stageW / 2 - wx * this.zoom;
    this.panY = this.stageH / 2 - wy * this.zoom;
    this.requestDraw(true);
  }

  /* ---- 命中与手势 ---- */

  private hitTest(x: number, y: number): string {
    const view: GraphData | null = this.viewData;
    if (view === null || this.zoom <= 0) {
      return '';
    }
    const wx: number = (x - this.panX) / this.zoom;
    const wy: number = (y - this.panY) / this.zoom;
    // v2.35 35.3：星座标签命中区优先于节点（标签浮在群上方，先判标签胶囊）。
    const clusterHit: string =
      KnowledgeGraphService.hitClusterLabel(this.clusterLabels, wx, wy);
    if (clusterHit.length > 0) {
      return CLUSTER_HIT_PREFIX + clusterHit;
    }
    for (let i = view.nodes.length - 1; i >= 0; i--) {
      const node: GraphNode = view.nodes[i];
      const p: GraphPoint | undefined = this.points.get(node.path);
      if (p === undefined) {
        continue;
      }
      let r: number = KnowledgeGraphService.nodeRadius(node, this.cosmos) + Graph.tapSlop / this.zoom;
      if (node.path === this.hoverPath) {
        r *= Graph.hoverScale;
      }
      const dx: number = wx - p.x;
      const dy: number = wy - p.y;
      if (dx * dx + dy * dy <= r * r) {
        return node.path;
      }
    }
    return '';
  }

  private handleTap(x: number, y: number, path: string): void {
    // v2.35 35.3：星座标签点按 = 聚焦 / 再点取消（不进节点选中链路、不参与双击开笔记）。
    if (path.startsWith(CLUSTER_HIT_PREFIX)) {
      const folder: string = path.substring(CLUSTER_HIT_PREFIX.length);
      this.toggleFolderFocus(folder);
      this.lastTapTime = Date.now();
      this.lastTapPath = path;
      this.lastTapX = x;
      this.lastTapY = y;
      return;
    }
    const now: number = Date.now();
    const isDouble: boolean = now - this.lastTapTime < Graph.doubleTapMs
      && Math.abs(x - this.lastTapX) + Math.abs(y - this.lastTapY) < Graph.doubleTapDist;
    if (path.length > 0) {
      if (isDouble && this.lastTapPath === path) {
        this.lastTapTime = 0;
        this.onOpenNote(path);
        return;
      }
      if (this.selectedPath !== path) {
        this.selectNode(path);
      } else {
        this.flyTo(path);
        this.requestDraw(false);
      }
    } else {
      if (isDouble && this.lastTapPath.length === 0) {
        this.lastTapTime = 0;
        this.resetView();
        return;
      }
      if (this.selectedPath.length > 0) {
        this.deselect();
      }
      // 35.3：空白点按同时退出文件夹聚焦。
      this.clearFolderFocus();
    }
    this.lastTapTime = now;
    this.lastTapPath = path;
    this.lastTapX = x;
    this.lastTapY = y;
  }

  private touchDist(t1: TouchObject, t2: TouchObject): number {
    const dx: number = t1.windowX - t2.windowX;
    const dy: number = t1.windowY - t2.windowY;
    return Math.sqrt(dx * dx + dy * dy);
  }

  private beginTouch(t: TouchObject): void {
    this.flyActive = false;
    this.gMode = 1;
    this.gStartX = t.windowX - this.stageGlobalX;
    this.gStartY = t.windowY - this.stageGlobalY;
    this.gMoved = 0;
    this.gDragPath = this.hitTest(this.gStartX, this.gStartY);
    const p: GraphPoint | undefined = this.gDragPath.length > 0
      ? this.points.get(this.gDragPath) : undefined;
    this.gDragOrigX = p === undefined ? 0 : p.x;
    this.gDragOrigY = p === undefined ? 0 : p.y;
    this.gPanOrigX = this.panX;
    this.gPanOrigY = this.panY;
  }

  private beginPinch(t1: TouchObject, t2: TouchObject): void {
    this.flyActive = false;
    this.gMode = 2;
    this.gDragPath = '';
    this.gStartZoom = this.zoom;
    this.gPinchDist = this.touchDist(t1, t2);
    const mx: number = (t1.windowX + t2.windowX) / 2 - this.stageGlobalX;
    const my: number = (t1.windowY + t2.windowY) / 2 - this.stageGlobalY;
    this.gAnchorX = (mx - this.panX) / this.zoom;
    this.gAnchorY = (my - this.panY) / this.zoom;
  }

  private moveTouch(t: TouchObject): void {
    const x: number = t.windowX - this.stageGlobalX;
    const y: number = t.windowY - this.stageGlobalY;
    const dx: number = x - this.gStartX;
    const dy: number = y - this.gStartY;
    this.gMoved = Math.max(this.gMoved, Math.abs(dx) + Math.abs(dy));
    if (this.gDragPath.length > 0) {
      const p: GraphPoint | undefined = this.points.get(this.gDragPath);
      if (p !== undefined) {
        p.x = this.gDragOrigX + dx / this.zoom;
        p.y = this.gDragOrigY + dy / this.zoom;
        const view: GraphData | null = this.viewData;
        if (view !== null) {
          KnowledgeGraphService.relax(this.points, view, this.stageW, this.stageH,
            this.cosmos, 2, this.gDragPath);
        }
      }
    } else {
      this.panX = this.gPanOrigX + dx;
      this.panY = this.gPanOrigY + dy;
    }
    this.requestDraw(true);
  }

  private movePinch(t1: TouchObject, t2: TouchObject): void {
    if (this.gPinchDist <= 0) {
      return;
    }
    const dist: number = this.touchDist(t1, t2);
    const target: number = Math.min(Graph.zoomMax,
      Math.max(Graph.zoomMin, this.gStartZoom * dist / this.gPinchDist));
    const mx: number = (t1.windowX + t2.windowX) / 2 - this.stageGlobalX;
    const my: number = (t1.windowY + t2.windowY) / 2 - this.stageGlobalY;
    this.applyZoom(target);
    this.panX = mx - this.gAnchorX * target;
    this.panY = my - this.gAnchorY * target;
    this.requestDraw(true);
  }

  private onStageTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (event.touches.length >= 2) {
        this.beginPinch(event.touches[0], event.touches[1]);
      } else if (event.touches.length === 1) {
        this.beginTouch(event.touches[0]);
      }
    } else if (event.type === TouchType.Move) {
      if (this.gMode === 2 && event.touches.length >= 2) {
        this.movePinch(event.touches[0], event.touches[1]);
      } else if (this.gMode === 1 && event.touches.length >= 1) {
        this.moveTouch(event.touches[0]);
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (event.type === TouchType.Cancel) {
        this.gMode = 0;
        return;
      }
      if (this.gMode === 2) {
        if (event.touches.length === 0) {
          this.gMode = 0;
        }
        return;
      }
      if (this.gMode === 1) {
        this.gMode = 0;
        if (this.gMoved < Graph.dragSlop) {
          this.handleTap(this.gStartX, this.gStartY, this.gDragPath);
        }
      }
    }
  }

  private onStageMouse(event: MouseEvent): void {
    if (event.action === MouseAction.Hover) {
      const hitRaw: string = this.hitTest(event.x, event.y);
      // 星座标签命中不进节点 hover（标签有自己的聚焦态；前缀路径也匹配不到任何节点）。
      const hit: string = hitRaw.startsWith(CLUSTER_HIT_PREFIX) ? '' : hitRaw;
      if (hit !== this.hoverPath) {
        this.hoverPath = hit;
        this.requestDraw(false);
      }
    } else if (event.action === MouseAction.Press) {
      this.flyActive = false;
      this.mMode = 1;
      this.mStartX = event.x;
      this.mStartY = event.y;
      this.mMoved = 0;
      this.mDragPath = this.hitTest(event.x, event.y);
      const p: GraphPoint | undefined = this.mDragPath.length > 0
        ? this.points.get(this.mDragPath) : undefined;
      this.mDragOrigX = p === undefined ? 0 : p.x;
      this.mDragOrigY = p === undefined ? 0 : p.y;
      this.mPanOrigX = this.panX;
      this.mPanOrigY = this.panY;
    } else if (event.action === MouseAction.Move && this.mMode === 1) {
      const dx: number = event.x - this.mStartX;
      const dy: number = event.y - this.mStartY;
      this.mMoved = Math.max(this.mMoved, Math.abs(dx) + Math.abs(dy));
      if (this.mDragPath.length > 0) {
        const p: GraphPoint | undefined = this.points.get(this.mDragPath);
        if (p !== undefined) {
          p.x = this.mDragOrigX + dx / this.zoom;
          p.y = this.mDragOrigY + dy / this.zoom;
          const view: GraphData | null = this.viewData;
          if (view !== null) {
            KnowledgeGraphService.relax(this.points, view, this.stageW, this.stageH,
              this.cosmos, 2, this.mDragPath);
          }
        }
      } else {
        this.panX = this.mPanOrigX + dx;
        this.panY = this.mPanOrigY + dy;
      }
      this.requestDraw(true);
    } else if (event.action === MouseAction.Release) {
      if (this.mMode === 1 && this.mMoved < Graph.dragSlop) {
        this.handleTap(this.mStartX, this.mStartY, this.mDragPath);
      }
      this.mMode = 0;
    }
  }

  /** 鼠标移出画布：清悬停高亮（MouseAction 无 Exit，退出走 onHover(false)）。 */
  private onStageHover(isHover: boolean): void {
    if (!isHover && this.hoverPath.length > 0) {
      this.hoverPath = '';
      this.requestDraw(false);
    }
  }

  private onStageArea(_oldArea: Area, newArea: Area): void {
    const w: number = Number(newArea.width);
    const h: number = Number(newArea.height);
    const gx: number = Number(newArea.globalPosition.x ?? 0);
    const gy: number = Number(newArea.globalPosition.y ?? 0);
    const changed: boolean = Math.abs(w - this.stageW) > 0.5 || Math.abs(h - this.stageH) > 0.5;
    if (changed) {
      // 舞台尺寸变化 → 背景位图（按画布物理尺寸渲染）整层失效，下一帧重渲。
      this.bgDirty = true;
    }
    this.stageW = w;
    this.stageH = h;
    this.stageGlobalX = gx;
    this.stageGlobalY = gy;
    if (this.fullData !== null && changed && w > 0 && h > 0) {
      this.applyFilters(!this.introPlayed);
    } else {
      this.requestDraw(true);
    }
  }

  /* ---- 顶栏 ---- */

  @Builder
  BackButton() {
    Row() {
      SymbolGlyph(symbolGlyphOf('back'))
        .fontSize(Space.s5)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .onClick((): void => { this.onBack(); })
    .accessibilityText('返回')
  }

  @Builder
  FocusChip(label: string, key: string, enabled: boolean) {
    Text(label)
      .fontSize(FontSize.body2)
      .fontColor(this.viewFocus === key ? this.uiAccent() : this.uiInk())
      .height(Graph.controlH - Space.s2)
      .padding({ left: Space.s3, right: Space.s3 })
      .borderRadius(Radius.full)
      .backgroundColor(this.uiChipBg(this.viewFocus === key))
      .opacity(enabled ? 1 : 0.4)
      // v2.41 41.1：不能用 .enabled(false)——禁用态组件不派发 onClick，点击就彻底无反馈；
      // 保留点击能力，在 onFocusChipClick 里拦截并 toast 引导。视觉禁用靠 opacity，语义靠无障碍文案。
      .accessibilityText(label + (this.viewFocus === key ? '，已选中' : '')
        + (enabled ? '' : '，请先打开一篇笔记'))
      .onClick((): void => { this.onFocusChipClick(key, enabled); })
  }

  @Builder
  FocusChips() {
    Row({ space: Space.s1 }) {
      this.FocusChip('全库', 'global', true)
      this.FocusChip('本篇', 'local', this.currentNotePath.length > 0 || this.selectedPath.length > 0)
    }
    .padding({ left: Space.s1, right: Space.s1, top: Space.s1, bottom: Space.s1 })
    .borderRadius(Radius.full)
    .backgroundColor(this.cosmos ? Color.Transparent : $r('app.color.bg_secondary'))
  }

  @Builder
  SearchField(full: boolean) {
    Row({ space: Space.s2 }) {
      SymbolGlyph(symbolGlyphOf('search'))
        .fontSize(Space.s4)
        .fontColor([this.cosmos ? $r('app.color.graph_muted') : $r('app.color.text_tertiary')])
      TextInput({ placeholder: '查找笔记', text: this.searchQuery })
        .onChange((value: string): void => {
          this.searchQuery = value;
          this.requestDraw(false);
        })
        .onSubmit((): void => { this.searchEnter(); })
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0 })
        .height(Graph.controlH)
        .fontSize(FontSize.body2)
        .fontColor(this.uiInk())
        .placeholderColor(this.uiMuted())
        .caretColor(this.uiInk())
        .layoutWeight(1)
        .accessibilityText('在图谱中查找笔记')
      if (this.searchQuery.length > 0) {
        Row() {
          SymbolGlyph(symbolGlyphOf('close'))
            .fontSize(Space.s4)
            .fontColor([this.cosmos ? $r('app.color.graph_muted') : $r('app.color.text_tertiary')])
        }
        .width(Space.s6)
        .height(Space.s6)
        .justifyContent(FlexAlign.Center)
        .borderRadius(Radius.full)
        .onClick((): void => {
          this.searchQuery = '';
          this.requestDraw(false);
        })
        .accessibilityText('清除查找')
      }
    }
    .width(full ? '100%' : Graph.searchW)
    .height(Graph.controlH + Space.s2)
    .padding({ left: Space.s3, right: Space.s2 })
    .borderRadius(Radius.full)
    .backgroundColor(this.cosmos ? $r('app.color.graph_line') : $r('app.color.bg_secondary'))
    .border({ width: this.cosmos ? 0 : 1, color: $r('app.color.line') })
  }

  @Builder
  BarRow() {
    Row({ space: Space.s2 }) {
      this.BackButton()
      Column({ space: Space.s1 }) {
        Text('知识图谱')
          .fontSize(FontSize.s2)
          .fontWeight(Weight.medium)
          .fontColor(this.uiInk())
          .maxLines(1)
        if (!this.singleScreen) {
          Text(this.subtitle())
            .fontSize(FontSize.caption)
            .fontColor(this.uiMuted())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      // v2.45：当前视图一篇可见笔记都没有时（库本身为空、显示筛选筛空、加载 / 失败未出数据），
      // 「全库 / 本篇」分段零可操作差异，整体退场；有可见节点即恢复。
      // 与空态分支同用视图节点数 viewNoteCount（每次重算同步，初值 0 覆盖未加载态）。
      // 2026-12-13 空态误显修复：TaskPool 布局在途（layoutPending）也保留分段，
      // 避免进页先退场、布局落地后再刷出的闪烁。
      // 恢复路径不受影响：空态文案区的「重置显示筛选」与文件夹图例仍可把节点筛回来。
      if (this.viewNoteCount > 0 || this.layoutPending) {
        this.FocusChips()
      }
      if (!this.singleScreen) {
        this.SearchField(false)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  /** 星图顶栏：悬浮渐变（#070a18 → 透明），不占画布高度。 */
  @Builder
  CosmosTopBar() {
    Column() {
      this.BarRow()
      if (this.singleScreen) {
        Column() {
          this.SearchField(true)
        }
        .width('100%')
        .margin({ top: Space.s2 })
      }
    }
    .width('100%')
    // v2.13 缺陷修复（2026-12-06）：本栏是 Stack 的浮层子组件，缺定位时被 Stack 默认居中，
    // 导致标题栏与单屏搜索栏跑到画布正中央。原型 .cosmos-page .graph-bar 为
    // position:absolute; inset:0 0 auto（顶部通栏），这里显式贴顶对齐。
    .position({ x: 0, y: 0 })
    .markAnchor({ x: 0, y: 0 })
    // v2.34 34.1：top 叠加状态栏让位；渐变背景延伸进状态栏后方（根 Column TOP 铺色）。
    .padding({
      left: Space.s3,
      right: Space.s4,
      top: Space.s3 + this.statusBarClearanceVp(),
      bottom: Space.s6
    })
    .linearGradient({
      angle: 180,
      colors: [[$r('app.color.graph_space_3'), 0], [Color.Transparent, 1]]
    })
  }

  /** 简洁外观顶栏：实底占行（13.19 非星图顶栏不悬浮）。 */
  @Builder
  PlainTopBar() {
    Column() {
      this.BarRow()
      if (this.singleScreen) {
        Column() {
          this.SearchField(true)
        }
        .width('100%')
        .margin({ top: Space.s2 })
      }
    }
    .width('100%')
    // v2.34 34.1：top 叠加状态栏让位，实底表面延伸进状态栏后方。
    .padding({
      left: Space.s3,
      right: Space.s4,
      top: Space.s3 + this.statusBarClearanceVp(),
      bottom: Space.s3
    })
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /* ---- 画布覆盖层 ---- */

  @Builder
  StageMessage() {
    Column() {
      // 2026-12-13 空态误显修复：loading（等快照）与 layoutPending（等 TaskPool 布局）
      // 同显加载文案；此前布局在途时 viewNoteCount=0 会先闪一帧「没有符合筛选的笔记」。
      if (this.loading || this.layoutPending) {
        Text('正在读取知识库…')
          .fontSize(FontSize.body3)
          .fontColor(this.uiMuted())
      } else if (this.loadFailed) {
        Text('读取知识库失败，请返回重试')
          .fontSize(FontSize.body3)
          .fontColor(this.uiMuted())
      } else if (this.fullData === null || this.fullData.nodes.length === 0) {
        Text('当前知识库还没有笔记')
          .fontSize(FontSize.body3)
          .fontColor(this.uiMuted())
      } else if (this.viewNoteCount === 0) {
        // v2.40：筛选致空（fullData 非空但视图为 0）时，文案下方给一键恢复入口；
        // 库本身无笔记走上面的分支，不显示按钮。
        Column({ space: Space.s3 }) {
          Text('没有符合筛选的笔记')
            .fontSize(FontSize.body3)
            .fontColor(this.uiMuted())
          if (this.displayFilterActive()) {
            Button('重置显示筛选')
              .id('graph-filter-reset')
              .type(ButtonType.Normal)
              .height(Graph.floatBtn)
              .padding({ left: Space.s4, right: Space.s4, top: 0, bottom: 0 })
              .fontSize(FontSize.body2)
              .fontColor(this.uiInk())
              .backgroundColor(this.uiFloat())
              .borderRadius(Radius.full)
              .border({ width: 1, color: this.uiLine() })
              .onClick((): void => { this.resetGraphFilters(); })
              .accessibilityText('重置显示筛选，恢复被隐藏的文件夹与孤立笔记')
          }
        }
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  /* ---- 显示选项 / 图例 ---- */

  @Builder
  DepthChip(label: string, value: number) {
    Text(label)
      .fontSize(FontSize.body2)
      .fontColor(this.depth === value ? this.uiAccent() : this.uiInk())
      .width(Space.s8)
      .height(Graph.controlH - Space.s2)
      .textAlign(TextAlign.Center)
      .borderRadius(Radius.full)
      .backgroundColor(this.uiChipBg(this.depth === value))
      .accessibilityText('深度 ' + label + (this.depth === value ? '，已选中' : ''))
      .onClick((): void => {
        if (this.depth !== value) {
          this.depth = value;
          this.applyFilters(true);
        }
      })
  }

  // v2.30（AP-01）：不接收按值布尔参数——@Builder 按值实参是调用时快照（api_notes L-7），
  // 状态翻转后开关不刷新。改为 builder 体内按 key 直读 @State，与 DepthChip/LegendChip 同机制。
  @Builder
  OptionRow(label: string, key: string) {
    Row() {
      Text(label)
        .fontSize(FontSize.body2)
        .fontColor(this.uiInk())
        .layoutWeight(1)
      // v2.30：「开/关」文字整改为系统 Switch，isOn 直读 @State 随状态重渲染；
      // 点击统一走 Toggle.onChange，Row 不再挂 onClick，避免一次点击双重翻转。
      Toggle({ type: ToggleType.Switch, isOn: this.optionStateOf(key) })
        .accessibilityText(label)
        .onChange((): void => { this.flipOption(key); })
    }
    .width('100%')
    .height(Graph.controlH)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.chip)
    .accessibilityText(label + '，当前' + (this.optionStateOf(key) ? '开' : '关'))
  }

  /** v2.30：按 key 读取显示选项开关的当前 @State，供 OptionRow 直读避免按值快照。 */
  private optionStateOf(key: string): boolean {
    if (key === 'orphans') {
      return this.showOrphans;
    }
    if (key === 'labels') {
      return this.allLabels;
    }
    return this.cosmos;
  }

  /** 13.15 生长回放入口（显示选项面板内）：清空选中并按时间序逐篇重放入场。 */
  @Builder
  ReplayRow() {
    Row() {
      Text('生长回放')
        .fontSize(FontSize.body2)
        .fontColor(this.uiInk())
        .layoutWeight(1)
      Text('播放')
        .fontSize(FontSize.caption)
        .fontColor(this.uiAccent())
    }
    .width('100%')
    .height(Graph.controlH)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.chip)
    .backgroundColor(this.uiChipBg(false))
    .onClick((): void => { this.startReplay(); })
    .accessibilityText('生长回放，按笔记时间逐篇重放图谱生长动画')
  }

  /** 13.15 回放角标：舞台顶部居中胶囊（「第 k / N 篇 · 标题」→「回放完成」）。 */
  @Builder
  ReplayCaption() {
    if (this.replayCaptionVisible && this.replayCaption.length > 0) {
      Text(this.replayCaption)
        .fontSize(FontSize.body3)
        .fontColor(this.uiInk())
        .maxLines(1)
        .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor(this.uiFloat())
        .border({ width: 1, color: this.uiLine() })
        .position({ x: '50%', y: Space.s3 })
        .markAnchor({ x: '50%', y: 0 })
    }
  }

  @Builder
  LegendChip(folder: string) {
    Row({ space: Space.s2 }) {
      Circle({ width: Space.s2, height: Space.s2 })
        .fill(this.toneColor(this.folderToneOf(folder)))
      Text(folder)
        .fontSize(FontSize.caption)
        .fontColor(this.uiInk())
        .maxLines(1)
    }
    .height(Graph.controlH - Space.s2)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.full)
    .backgroundColor(this.uiChipBg(this.hiddenFolders.indexOf(folder) < 0))
    .opacity(this.hiddenFolders.indexOf(folder) >= 0 ? 0.5 : 1)
    .onClick((): void => { this.toggleFolder(folder); })
    .accessibilityText(folder + (this.hiddenFolders.indexOf(folder) >= 0 ? '，已隐藏' : '，显示中'))
  }

  @Builder
  OptionsAndLegend() {
    if (this.toolsOpen) {
      // v2.41：单屏补齐文件夹图例后内容可能超高，外层限高 60% 并可滚动（Spring 回弹），
      // 底部 Edges 定位不变，几何上仍与左下「显示选项」按钮、右下缩放轨道零重叠。
      Scroll() {
        Column({ space: Space.s2 }) {
          Column({ space: Space.s1 }) {
            if (this.viewFocus === 'local') {
              Row({ space: Space.s2 }) {
                Text('深度')
                  .fontSize(FontSize.caption)
                  .fontColor(this.uiMuted())
                this.DepthChip('1', 1)
                this.DepthChip('2', 2)
              }
              .width('100%')
              .height(Graph.controlH)
              .alignItems(VerticalAlign.Center)
            }
            this.OptionRow('孤立笔记', 'orphans')
            this.OptionRow('全部标题', 'labels')
            this.OptionRow('星图外观', 'cosmos')
            this.ReplayRow()
          }
          .width('100%')
          .padding(Space.s3)
          .borderRadius(Radius.card)
          .backgroundColor(this.uiFloat())
          .border({ width: 1, color: this.uiLine() })
          // v2.41：文件夹图例单屏同样渲染（原 !this.singleScreen 守卫视单屏用户无法按文件夹筛选，
          // 用户反馈「全库 filter 不能动」的根因之一）；空文件夹守卫保留，单屏/宽屏共用同一套
          // LegendChip / toggleFolder / hiddenFolders。
          if (this.legendFolders.length > 0) {
            Column({ space: Space.s2 }) {
              Text('文件夹')
                .fontSize(FontSize.caption)
                .fontColor(this.uiMuted())
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.legendFolders, (folder: string) => {
                  this.LegendChip(folder)
                }, (folder: string): string => 'legend-' + folder)
              }
              .width('100%')
            }
            .width('100%')
            .padding(Space.s3)
            .borderRadius(Radius.card)
            .backgroundColor(this.uiFloat())
            .border({ width: 1, color: this.uiLine() })
          }
        }
        .width(Graph.optionW)
      }
      .width(Graph.optionW)
      .constraintSize({ maxHeight: '60%' })
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      // v2.28：position 与 offset 同用时 offset 被忽略（api_notes L 组），改用 Edges 按底边距定位，
      // 底边距 = 按钮区(s4+floatBtn) + s2 间隙，几何上保证面板与齿轮按钮永不重叠
      .position({ left: Space.s4, bottom: Space.s4 + Graph.floatBtn + Space.s2 })
    }
  }

  @Builder
  ToolsButton() {
    // v2.35 35.7：圆形纯图标 → 胶囊（图标 +「显示选项」文字），原型 .graph-body.v4 .graph-tools-btn。
    Row({ space: Space.s1 }) {
      SymbolGlyph(symbolGlyphOf('settings'))
        .fontSize(Graph.toolsBtnIcon)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
      Text('显示选项')
        .fontSize(FontSize.caption)
        .fontColor(this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary'))
        .maxLines(1)
    }
    .height(Graph.floatBtn)
    .padding({ left: Space.s2, right: Space.s3, top: 0, bottom: 0 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .backgroundColor(this.uiFloat())
    .border({ width: 1, color: this.uiLine() })
    // v2.28：Edges 定位（left/bottom 边距），不再用被 position 压制的 offset
    .position({ left: Space.s4, bottom: Space.s4 })
    .onClick((): void => { this.toolsOpen = !this.toolsOpen; })
    .accessibilityText('图谱显示选项')
  }

  /* ---- 缩略图与缩放 ---- */

  /** v2.31：轨道容器独占底色 / 边框 / 全圆角；四个控件统一 40vp 方形、透明底（对齐设计稿 §2.2）。 */
  @Builder
  ZoomInBtn() {
    Row() {
      SymbolGlyph(symbolGlyphOf('plus'))
        .fontSize(Space.s5)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
    }
    .width(Graph.floatBtn)
    .height(Graph.floatBtn)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .onClick((): void => { this.zoomStep(Graph.zoomStepIn); })
    .accessibilityText('放大')
  }

  @Builder
  ZoomOutBtn() {
    Row() {
      SymbolGlyph(symbolGlyphOf('minus'))
        .fontSize(Space.s5)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
    }
    .width(Graph.floatBtn)
    .height(Graph.floatBtn)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .onClick((): void => { this.zoomStep(Graph.zoomStepOut); })
    .accessibilityText('缩小')
  }

  @Builder
  ZoomFitBtn() {
    Row() {
      SymbolGlyph(symbolGlyphOf('focus'))
        .fontSize(Space.s5)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
    }
    .width(Graph.floatBtn)
    .height(Graph.floatBtn)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .onClick((): void => { this.resetView(); })
    .accessibilityText('重置视图')
  }

  /** v2.24 缩放百分比读数（AK-01 / AK-02）：40vp 热区内的等宽小字，点按经中心锚点归 100%。v2.31 去嵌套胶囊，轨道即容器。 */
  @Builder
  ZoomLabel() {
    Text(this.zoomLabel)
      .fontSize(FontSize.caption)
      .fontFamily('monospace')
      .fontColor($r('app.color.text_secondary'))
      .textAlign(TextAlign.Center)
      .width(Graph.floatBtn)
      .height(Graph.floatBtn)
      .maxLines(1)
      .onClick((): void => { this.zoomStep(1 / this.zoom); })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText('缩放 ' + this.zoomLabel + '，点按回到 100%')
  }

  @Builder
  MinimapAndZoom() {
    Row({ space: Space.s3 }) {
      if (this.toolsOpen && !this.singleScreen) {
        Canvas(this.minimapCtx)
          .width(Graph.minimapW)
          .height(Graph.minimapH)
          .backgroundColor(this.uiFloat())
          .borderRadius(Radius.chip)
          .border({ width: 1, color: this.uiLine() })
          .onReady((): void => {
            this.minimapReady = true;
            this.drawMinimap();
          })
          .onClick((event: ClickEvent): void => { this.onMinimapClick(event); })
          .accessibilityText('图谱缩略图')
      }
      // v2.31 缩放轨道：uiFloat 底 + uiLine 边 + Radius.full 收口到容器，
      // 内部 s1 间距、四控件同轴同尺寸（AQ-01 / AQ-02，对齐设计稿 §2.2）。
      Column({ space: Space.s1 }) {
        this.ZoomInBtn()
        this.ZoomOutBtn()
        this.ZoomLabel()
        this.ZoomFitBtn()
      }
      .padding(Space.s1)
      .borderRadius(Radius.full)
      .backgroundColor(this.uiFloat())
      .border({ width: 1, color: this.uiLine() })
    }
    // v2.28：Edges 定位，恢复右下 s4 边距
    .position({ right: Space.s4, bottom: Space.s4 })
  }

  /* ---- 详情卡（13.4 / 13.17：宽屏右上浮动；v2.35 35.6 分段页签 + 单屏最高 44%） ---- */

  /**
   * v2.35 35.6：链接方向分段页签（原型 .gi-tabs button[role=tab]）。
   * 出链 = 18vp 实线小样例；反链 = 18vp 点状小样例（3 个圆点，对应 3px dotted）。
   */
  @Builder
  DirectionTab(kind: string, label: string, count: number) {
    Row({ space: Space.s2 }) {
      if (kind === 'back') {
        Row({ space: Graph.detailSwatchDotGap }) {
          Circle({ width: Graph.detailSwatchBackWidth, height: Graph.detailSwatchBackWidth })
            .fill(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
          Circle({ width: Graph.detailSwatchBackWidth, height: Graph.detailSwatchBackWidth })
            .fill(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
          Circle({ width: Graph.detailSwatchBackWidth, height: Graph.detailSwatchBackWidth })
            .fill(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
        }
        .width(Graph.detailSwatchW)
        .justifyContent(FlexAlign.SpaceBetween)
      } else {
        Divider()
          .color(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
          .strokeWidth(Graph.detailSwatchOutWidth)
          .width(Graph.detailSwatchW)
      }
      Text(label)
        .fontSize(FontSize.caption)
        .fontColor(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
        .maxLines(1)
      Text(count.toString())
        .fontSize(FontSize.caption)
        .fontWeight(Weight.medium)
        .fontColor(this.graphInspectorTab === kind ? this.uiInk() : this.uiMuted())
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(Graph.detailTabMinH)
    .padding({ left: Space.s2, right: Space.s2 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .backgroundColor(this.uiChipBg(this.graphInspectorTab === kind))
    .onClick((): void => { this.graphInspectorTab = kind; })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    // SDK 通用属性无 accessibilityState（硬约束 18 已核实），选中态并入朗读文案。
    .accessibilityText(label + ' ' + count.toString() + ' 条'
      + (this.graphInspectorTab === kind ? '，当前选中' : ''))
  }

  @Builder
  DetailLinkRow(item: GraphLinkItem, kind: string) {
    Row({ space: Space.s2 }) {
      Circle({ width: Space.s2, height: Space.s2 })
        .fill(this.toneColor(this.folderToneOf(item.topFolder)))
      Text(item.title)
        .fontSize(FontSize.body2)
        .fontColor(this.uiInk())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .height(Graph.controlH)
    .borderRadius(Radius.chip)
    .onClick((): void => { this.selectNode(item.path); })
    .accessibilityText((kind === 'out' ? '链接到 ' : '被引用 ') + item.title)
  }

  @Builder
  DetailCard() {
    if (this.selectedPath.length > 0 && this.detailNode() !== null) {
      Scroll() {
        Column({ space: Space.s3 }) {
          Row() {
            Text('选中笔记')
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
            Blank()
            Row() {
              SymbolGlyph(symbolGlyphOf('close'))
                .fontSize(Space.s4)
                .fontColor([this.uiInk()])
            }
            .width(Space.s6)
            .height(Space.s6)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Radius.full)
            .onClick((): void => { this.deselect(); })
            .accessibilityText('取消选中')
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.detailNode()?.title ?? '')
            .fontSize(FontSize.body1)
            .fontWeight(Weight.semibold)
            .fontColor(this.uiInk())
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          // v2.35 35.6：删除三格统计，字数并入文件夹徽标同一行（「文件夹 · N 字」）。
          Row({ space: Space.s2 }) {
            Circle({ width: Space.s2, height: Space.s2 })
              .fill(this.toneColor(this.folderToneOf(this.detailNode()?.topFolder ?? '')))
            Text(this.detailNode()?.topFolder ?? '根目录')
              .fontSize(FontSize.caption)
              .fontColor(this.uiInk())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(this.detailWordCount.toString() + ' 字')
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: Space.s2 }) {
            Text('打开笔记')
              .fontSize(FontSize.body2)
              .fontWeight(Weight.medium)
              .fontColor($r('app.color.graph_space_3'))
              .height(Graph.controlH)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .borderRadius(Radius.full)
              .backgroundColor($r('app.color.graph_blue'))
              .onClick((): void => { this.onOpenNote(this.selectedPath); })
              .accessibilityText('打开笔记 ' + (this.detailNode()?.title ?? ''))
            if (this.viewFocus === 'local') {
              Text('回到全库')
                .fontSize(FontSize.body2)
                .fontColor(this.uiInk())
                .height(Graph.controlH)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .borderRadius(Radius.full)
                .border({ width: 1, color: this.uiLine() })
                .onClick((): void => { this.switchFocus('global'); })
                .accessibilityText('回到全库视图')
            } else {
              Text('以此为中心')
                .fontSize(FontSize.body2)
                .fontColor(this.uiInk())
                .height(Graph.controlH)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .borderRadius(Radius.full)
                .border({ width: 1, color: this.uiLine() })
                .onClick((): void => { this.switchFocus('local'); })
                .accessibilityText('以此为中心查看')
            }
          }
          .width('100%')

          // v2.35 35.6：分段页签替代两组列表标题（原型 .gi-tabs role=tablist）。
          Row({ space: Space.s1 }) {
            this.DirectionTab('out', '链接到', this.detailLinks.out.length)
            this.DirectionTab('back', '被引用', this.detailLinks.back.length)
          }
          .width('100%')
          .padding(Space.s1)
          .borderRadius(Radius.full)
          .backgroundColor(this.cosmos ? $r('app.color.graph_line') : $r('app.color.bg_navigation'))

          // v2.35 35.6：一次只渲染当前页签的列表；空列表给「暂无」。
          if (this.detailTabItems().length > 0) {
            ForEach(this.detailTabItems(), (item: GraphLinkItem) => {
              this.DetailLinkRow(item, this.graphInspectorTab)
            }, (item: GraphLinkItem): string => this.graphInspectorTab + '-' + item.path)
          } else {
            Text('暂无')
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(Space.s4)
      }
      .width(Graph.detailW)
      .constraintSize({
        // v2.35 35.6：单屏维持比例 44%（detailMaxHRatio）；宽屏改绝对值公式
        // 画布高 − 顶栏 84vp − s16×3.4（detailWideMaxHeight），保证与右下缩放轨道零重叠。
        maxHeight: this.singleScreen
          ? (Math.round(Graph.detailMaxHRatio * 100)).toString() + '%'
          : this.detailWideMaxHeight()
      })
      .backgroundColor(this.uiFloat())
      .borderRadius(Radius.card)
      .border({ width: 1, color: this.uiLine() })
      .edgeEffect(EdgeEffect.None)
      // v2.28：Edges 定位——宽屏右上（top=detailTop），单屏右下；right 恒为 s4
      .position(this.singleScreen
        ? { right: Space.s4, bottom: Space.s4 }
        : { right: Space.s4, top: Graph.detailTop })
    }
  }

  build() {
    Column() {
      if (!this.cosmos) {
        this.PlainTopBar()
      }
      Stack() {
        Canvas(this.canvasCtx)
          .width('100%')
          .height('100%')
          .onReady((): void => {
            this.canvasReady = true;
            this.bgDirty = true;
            this.requestDraw(false);
          })
          .onAreaChange((oldArea: Area, newArea: Area): void => { this.onStageArea(oldArea, newArea); })
          .onTouch((event: TouchEvent): void => { this.onStageTouch(event); })
          .onMouse((event: MouseEvent): void => { this.onStageMouse(event); })
          .onHover((isHover: boolean): void => { this.onStageHover(isHover); })
          .onAxisEvent((event: AxisEvent): void => { this.onStageAxis(event); })
          .focusable(true)
          .onKeyEvent((event: KeyEvent): void => { this.onStageKey(event); })
          .accessibilityText('知识图谱画布，' + this.viewNoteCount.toString()
            + ' 个节点，可拖动、双指缩放，双击节点打开笔记')
        this.StageMessage()
        this.ReplayCaption()
        // v2.35 35.3：星座标签的读屏层 —— Canvas 文本进不了无障碍树，
        // 用随帧投影定位的透明按钮承载焦点 / 读屏 / Enter / 空格触发。
        ForEach(this.clusterLabelScreens, (label: GraphClusterLabel): void => {
          Button(label.folder + '，' + label.count.toString() + ' 篇，点按'
            + (this.graphFolderFocus === label.folder ? '取消' : '') + '聚焦')
            .type(ButtonType.Normal)
            .fontSize(Graph.clusterLabelFont)
            .fontColor(Color.Transparent)
            .backgroundColor(Color.Transparent)
            .height(label.halfH * 2)
            .width(label.halfW * 2)
            .position({ x: label.x - label.halfW, y: label.y - label.halfH })
            .onClick((): void => { this.toggleFolderFocus(label.folder); })
            .accessibilityText('文件夹 ' + label.folder + '，' + label.count.toString()
              + ' 篇，点按' + (this.graphFolderFocus === label.folder ? '取消' : '') + '聚焦')
            .accessibilityRole(AccessibilityRoleType.BUTTON)
        }, (label: GraphClusterLabel): string => label.folder)
        if (this.cosmos) {
          this.CosmosTopBar()
        }
        this.OptionsAndLegend()
        this.ToolsButton()
        this.MinimapAndZoom()
        this.DetailCard()
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.cosmos ? $r('app.color.graph_space_3') : $r('app.color.bg_page'))
    .id('graph-page')
    // v2.34 34.1：图谱表面（深空 / 纸面）顶部延伸进状态栏后方铺底色，控件由顶栏 padding 避让。
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
