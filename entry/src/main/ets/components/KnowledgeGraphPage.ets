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
 * 已知有意偏离（验收记录 §6.2 详述）：无飞行动画（镜头即时定位）、选中不重布局
 * （世界坐标在筛选时固定，拖拽经 relax 局部松弛）、无滚轮缩放（ArkUI Canvas 无滚轮事件）、
 * 生长回放不在首版。
 *
 * 红线（硬约束 16）：图谱不埋点、不写日志、不上报。
 */
import { GraphData, GraphLinkItem, GraphLinks, GraphNode, GraphPoint,
  GraphViewFilter, KnowledgeGraphService } from '../model/KnowledgeGraphService';
import { FontSize, Graph, Radius, Size, Space, Weight } from '../common/Tokens';
import { symbolGlyphOf } from '../common/Icons';

/** 装饰星点（占屏比例坐标，加载时一次生成，不持久化）。 */
interface GraphStar {
  fx: number;
  fy: number;
  r: number;
  a: number;
}

@Component
export struct KnowledgeGraphPage {
  @Prop vaultName: string = '';
  /** 单屏：查找占第二行、详情卡落底部、图例与缩略图隐藏。 */
  @Prop singleScreen: boolean = false;
  /** 入口笔记（笔记菜单进入时即为中心 / 选中 / 当前笔记虚线环）。 */
  @Prop currentNotePath: string = '';

  /** v2.13 13.10：入口指定的中心笔记（'' = 全库视角）；与 currentNotePath（当前笔记环）分离。 */
  @Prop entryCenterPath: string = '';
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
  @State private showOrphans: boolean = false;
  @State private allLabels: boolean = false;
  /** v2.13 验收反馈（2026-12-05）：默认外观跟随系统主题——深色→星图，浅色→简洁；「星图」开关仍可手动切换。 */
  @State private cosmos: boolean = AppStorage.get<string>('appTheme') === 'dark';
  @State private hiddenFolders: string[] = [];
  @State private searchQuery: string = '';
  @State private selectedPath: string = '';
  @State private toolsOpen: boolean = false;
  @State private hoverPath: string = '';
  @State private viewNoteCount: number = 0;
  @State private detailLinks: GraphLinks = { out: [], back: [] };
  @State private detailWordCount: number = 0;
  @State private detailExcerpt: string = '';
  @State private legendFolders: string[] = [];

  private renderSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.renderSettings);
  private minimapCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.renderSettings);
  private viewData: GraphData | null = null;
  private points: Map<string, GraphPoint> = new Map<string, GraphPoint>();
  private pathToNode: Map<string, GraphNode> = new Map<string, GraphNode>();
  private labelCut: number = 0;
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
      if (this.stageW > 0 && this.stageH > 0) {
        this.applyFilters();
      }
      if (this.selectedPath.length > 0) {
        this.loadDetail(this.selectedPath);
      }
    }).catch((): void => {
      this.loading = false;
      this.loadFailed = true;
    });
  }

  /* ---- 取值 ---- */

  private detailNode(): GraphNode | null {
    const node: GraphNode | undefined = this.pathToNode.get(this.selectedPath);
    return node === undefined ? null : node;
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
    return this.vaultName + ' · ' + noteCount.toString() + ' 篇笔记 · '
      + edgeCount.toString() + ' 条链接';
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

  private applyFilters(): void {
    const full: GraphData | null = this.fullData;
    if (full === null || this.stageW <= 0 || this.stageH <= 0) {
      return;
    }
    const filter: GraphViewFilter = {
      focus: this.viewFocus,
      centerPath: this.centerPath,
      depth: this.depth,
      showOrphans: this.showOrphans,
      hiddenFolders: new Set<string>(this.hiddenFolders)
    };
    const view: GraphData = KnowledgeGraphService.subsetOf(full, filter);
    this.viewData = view;
    this.points = KnowledgeGraphService.layout(view, this.stageW, this.stageH, this.cosmos);
    KnowledgeGraphService.fitToViewport(this.points, view.nodes, this.stageW, this.stageH, this.cosmos);
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.labelCut = KnowledgeGraphService.labelCutOf(view.nodes);
    this.viewNoteCount = view.nodes.length;
    this.drawGraph();
    this.drawMinimap();
  }

  private loadDetail(path: string): void {
    const full: GraphData | null = this.fullData;
    if (full === null || !this.pathToNode.has(path)) {
      this.detailLinks = { out: [], back: [] };
      this.detailWordCount = 0;
      this.detailExcerpt = '';
      return;
    }
    this.detailLinks = KnowledgeGraphService.linksOf(full, path);
    const text: string = this.readNoteText(path);
    this.detailWordCount = KnowledgeGraphService.wordCountOf(text);
    this.detailExcerpt = KnowledgeGraphService.excerptOf(text);
  }

  private selectNode(path: string): void {
    this.selectedPath = path;
    this.loadDetail(path);
    this.flyTo(path);
    this.drawGraph();
  }

  private deselect(): void {
    if (this.selectedPath.length === 0) {
      return;
    }
    this.selectedPath = '';
    this.detailLinks = { out: [], back: [] };
    this.detailWordCount = 0;
    this.detailExcerpt = '';
    this.drawGraph();
  }

  /** 镜头即时定位（13.22：目标缩放 1.15–1.45，宽屏让位详情卡，单屏纵向偏上）。 */
  private flyTo(path: string): void {
    const p: GraphPoint | undefined = this.points.get(path);
    if (p === undefined || this.stageW <= 0) {
      return;
    }
    const target: number = Math.min(Graph.flyMax, Math.max(Graph.flyMin, this.zoom));
    const room: number = this.singleScreen ? 0
      : Math.min(Graph.detailW, this.stageW * Graph.detailWRatio) + Space.s6;
    this.zoom = target;
    this.panX = (this.stageW - room) / 2 - p.x * target;
    this.panY = (this.singleScreen ? this.stageH * 0.32 : this.stageH / 2) - p.y * target;
    this.drawMinimap();
  }

  private zoomStep(factor: number): void {
    if (this.stageW <= 0) {
      return;
    }
    const target: number = Math.min(Graph.zoomMax, Math.max(Graph.zoomMin, this.zoom * factor));
    const cx: number = this.stageW / 2;
    const cy: number = this.stageH / 2;
    const wx: number = (cx - this.panX) / this.zoom;
    const wy: number = (cy - this.panY) / this.zoom;
    this.zoom = target;
    this.panX = cx - wx * target;
    this.panY = cy - wy * target;
    this.drawGraph();
    this.drawMinimap();
  }

  private resetView(): void {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.drawGraph();
    this.drawMinimap();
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
    this.applyFilters();
  }

  private flipOption(key: string): void {
    if (key === 'orphans') {
      this.showOrphans = !this.showOrphans;
      this.applyFilters();
    } else if (key === 'labels') {
      this.allLabels = !this.allLabels;
      this.drawGraph();
    } else if (key === 'cosmos') {
      this.cosmos = !this.cosmos;
      this.applyFilters();
    }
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
    this.applyFilters();
  }

  /* ---- 画布：主图 ---- */

  private showLabelOf(node: GraphNode, neighbors: Set<string>): boolean {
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
    if (this.cosmos) {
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
      vg.addColorStop(0, '#00000000');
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
    for (let i = 0; i < view.edges.length; i++) {
      const edge = view.edges[i];
      const pa: GraphPoint | undefined = this.points.get(edge.source);
      const pb: GraphPoint | undefined = this.points.get(edge.target);
      if (pa === undefined || pb === undefined) {
        continue;
      }
      const hot: boolean = (selVisible && (edge.source === sel || edge.target === sel))
        || (hov.length > 0 && (edge.source === hov || edge.target === hov));
      if (this.cosmos) {
        ctx.globalAlpha = hot ? Graph.edgeHotAlpha : (selVisible ? Graph.edgeHoverAlpha : Graph.edgeAlpha);
        ctx.strokeStyle = Graph.edgeInk;
        ctx.lineWidth = hot ? Graph.edgeHotWidth : Graph.edgeWidth;
      } else {
        ctx.globalAlpha = 1;
        ctx.strokeStyle = hot ? Graph.plainEdgeHot : Graph.plainEdge;
        ctx.lineWidth = hot ? Graph.plainEdgeHotWidth : Graph.plainEdgeWidth;
      }
      const c: number[] = KnowledgeGraphService.edgeControlPoint(pa.x, pa.y, pb.x, pb.y,
        edge.source + '|' + edge.target);
      ctx.beginPath();
      ctx.moveTo(pa.x, pa.y);
      ctx.quadraticCurveTo(c[0], c[1], pb.x, pb.y);
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
    for (let i = 0; i < view.nodes.length; i++) {
      const node: GraphNode = view.nodes[i];
      const p: GraphPoint | undefined = this.points.get(node.path);
      if (p === undefined) {
        continue;
      }
      let r: number = KnowledgeGraphService.nodeRadius(node, this.cosmos);
      if (node.path === hov) {
        r *= Graph.hoverScale;
      }
      let alpha: number = 1;
      if (query.length > 0) {
        alpha = KnowledgeGraphService.matchesQuery(node, query) ? 1 : 0.18;
      } else if (selVisible) {
        alpha = (node.path === sel || neighbors.has(node.path)) ? 1 : Graph.dimAlpha;
      }
      const tone: string = this.toneColor(node.toneIndex);
      ctx.globalAlpha = alpha;
      if (this.cosmos) {
        const glowR: number = r + 10;
        const glow: CanvasGradient = ctx.createRadialGradient(p.x, p.y, r * 0.3, p.x, p.y, glowR);
        glow.addColorStop(0, tone);
        glow.addColorStop(1, '#00000000');
        ctx.globalAlpha = alpha * (node.degree === 0 ? 0.25 : 0.55);
        ctx.fillStyle = glow;
        ctx.beginPath();
        ctx.arc(p.x, p.y, glowR, 0, Math.PI * 2);
        ctx.fill();
        ctx.globalAlpha = alpha;
        const core: CanvasGradient = ctx.createRadialGradient(p.x - r * 0.3, p.y - r * 0.35,
          r * 0.1, p.x, p.y, r);
        core.addColorStop(0, '#FFFFFFF2');
        core.addColorStop(0.42, tone);
        core.addColorStop(1, tone);
        ctx.fillStyle = core;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r, 0, Math.PI * 2);
        ctx.fill();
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
        ctx.strokeStyle = Graph.focusStroke;
        ctx.lineWidth = this.cosmos ? 2 : 2.5;
        ctx.beginPath();
        ctx.arc(p.x, p.y, r + 3, 0, Math.PI * 2);
        ctx.stroke();
      } else if (node.path === this.currentNotePath) {
        ctx.strokeStyle = Graph.focusStroke;
        ctx.lineWidth = 1.5;
        ctx.setLineDash([4, 3]);
        ctx.beginPath();
        ctx.arc(p.x, p.y, r + 3, 0, Math.PI * 2);
        ctx.stroke();
        ctx.setLineDash([]);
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
        ctx.font = '500 '
          + (this.cosmos ? Graph.labelFontCosmos : Graph.labelFontPlain).toString() + 'px sans-serif';
        ctx.textAlign = 'center';
        ctx.lineWidth = Graph.labelStrokeWidth;
        ctx.lineJoin = 'round';
        ctx.strokeStyle = this.cosmos ? Graph.labelStroke : Graph.plainLabelStroke;
        const ly: number = p.y + r + (this.cosmos ? Graph.labelOffsetCosmos : Graph.labelOffsetPlain);
        ctx.strokeText(label, p.x, ly);
        ctx.fillStyle = this.cosmos ? Graph.labelInk : Graph.plainLabel;
        ctx.fillText(label, p.x, ly);
      }
    }
    ctx.globalAlpha = 1;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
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
    const px: number = event.x * this.minimapCtx.width / Graph.minimapW;
    const py: number = event.y * this.minimapCtx.height / Graph.minimapH;
    const wx: number = (px - this.mmOffX) / this.mmScale;
    const wy: number = (py - this.mmOffY) / this.mmScale;
    this.panX = this.stageW / 2 - wx * this.zoom;
    this.panY = this.stageH / 2 - wy * this.zoom;
    this.drawGraph();
    this.drawMinimap();
  }

  /* ---- 命中与手势 ---- */

  private hitTest(x: number, y: number): string {
    const view: GraphData | null = this.viewData;
    if (view === null || this.zoom <= 0) {
      return '';
    }
    const wx: number = (x - this.panX) / this.zoom;
    const wy: number = (y - this.panY) / this.zoom;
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
        this.drawGraph();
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
    this.drawGraph();
    this.drawMinimap();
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
    this.zoom = target;
    this.panX = mx - this.gAnchorX * target;
    this.panY = my - this.gAnchorY * target;
    this.drawGraph();
    this.drawMinimap();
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
      const hit: string = this.hitTest(event.x, event.y);
      if (hit !== this.hoverPath) {
        this.hoverPath = hit;
        this.drawGraph();
      }
    } else if (event.action === MouseAction.Press) {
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
      this.drawGraph();
      this.drawMinimap();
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
      this.drawGraph();
    }
  }

  private onStageArea(_oldArea: Area, newArea: Area): void {
    const w: number = Number(newArea.width);
    const h: number = Number(newArea.height);
    const gx: number = Number(newArea.globalPosition.x ?? 0);
    const gy: number = Number(newArea.globalPosition.y ?? 0);
    const changed: boolean = Math.abs(w - this.stageW) > 0.5 || Math.abs(h - this.stageH) > 0.5;
    this.stageW = w;
    this.stageH = h;
    this.stageGlobalX = gx;
    this.stageGlobalY = gy;
    if (this.fullData !== null && changed && w > 0 && h > 0) {
      this.applyFilters();
    } else {
      this.drawGraph();
      this.drawMinimap();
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
      .enabled(enabled)
      .accessibilityText(label + (this.viewFocus === key ? '，已选中' : ''))
      .onClick((): void => { this.switchFocus(key); })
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
          this.drawGraph();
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
          this.drawGraph();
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
      this.FocusChips()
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
    .padding({ left: Space.s3, right: Space.s4, top: Space.s3, bottom: Space.s6 })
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
    .padding({ left: Space.s3, right: Space.s4, top: Space.s3, bottom: Space.s3 })
    .border({ width: { bottom: 1 }, color: $r('app.color.line') })
    .backgroundColor($r('app.color.bg_card'))
  }

  /* ---- 画布覆盖层 ---- */

  @Builder
  StageMessage() {
    Column() {
      if (this.loading) {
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
        Text('没有符合筛选的笔记')
          .fontSize(FontSize.body3)
          .fontColor(this.uiMuted())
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
          this.applyFilters();
        }
      })
  }

  @Builder
  OptionRow(label: string, key: string, on: boolean) {
    Row() {
      Text(label)
        .fontSize(FontSize.body2)
        .fontColor(this.uiInk())
        .layoutWeight(1)
      Text(on ? '开' : '关')
        .fontSize(FontSize.caption)
        .fontColor(on ? this.uiAccent() : this.uiMuted())
    }
    .width('100%')
    .height(Graph.controlH)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.chip)
    .backgroundColor(this.uiChipBg(on))
    .onClick((): void => { this.flipOption(key); })
    .accessibilityText(label + '，当前' + (on ? '开' : '关'))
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
          this.OptionRow('孤立笔记', 'orphans', this.showOrphans)
          this.OptionRow('全部标题', 'labels', this.allLabels)
          this.OptionRow('星图外观', 'cosmos', this.cosmos)
        }
        .width('100%')
        .padding(Space.s3)
        .borderRadius(Radius.card)
        .backgroundColor(this.uiFloat())
        .border({ width: 1, color: this.uiLine() })
        if (!this.singleScreen && this.legendFolders.length > 0) {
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
      .position({ x: Space.s4, y: '100%' })
      .markAnchor({ x: 0, y: '100%' })
      .offset({ y: -(Space.s4 + Graph.floatBtn + Space.s2) })
    }
  }

  @Builder
  ToolsButton() {
    Row() {
      SymbolGlyph(symbolGlyphOf('settings'))
        .fontSize(Space.s5)
        .fontColor([this.cosmos ? $r('app.color.graph_ink') : $r('app.color.text_primary')])
    }
    .width(Graph.floatBtn)
    .height(Graph.floatBtn)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.full)
    .backgroundColor(this.uiFloat())
    .border({ width: 1, color: this.uiLine() })
    .position({ x: Space.s4, y: '100%' })
    .markAnchor({ x: 0, y: '100%' })
    .offset({ y: -Space.s4 })
    .onClick((): void => { this.toolsOpen = !this.toolsOpen; })
    .accessibilityText('图谱显示选项')
  }

  /* ---- 缩略图与缩放 ---- */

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
    .backgroundColor(this.uiFloat())
    .border({ width: 1, color: this.uiLine() })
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
    .backgroundColor(this.uiFloat())
    .border({ width: 1, color: this.uiLine() })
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
    .backgroundColor(this.uiFloat())
    .border({ width: 1, color: this.uiLine() })
    .onClick((): void => { this.resetView(); })
    .accessibilityText('重置视图')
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
      Column({ space: Space.s2 }) {
        this.ZoomInBtn()
        this.ZoomOutBtn()
        this.ZoomFitBtn()
      }
    }
    .position({ x: '100%', y: '100%' })
    .markAnchor({ x: '100%', y: '100%' })
    .offset({ x: -Space.s4, y: -Space.s4 })
  }

  /* ---- 详情卡（13.4 / 13.17：宽屏右上浮动，单屏底部最高 42%） ---- */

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

          Row({ space: Space.s3 }) {
            Column({ space: Space.s1 }) {
              Text(this.detailLinks.out.length.toString())
                .fontSize(FontSize.body1)
                .fontWeight(Weight.medium)
                .fontColor(this.uiInk())
                .maxLines(1)
              Text('链接到')
                .fontSize(FontSize.caption)
                .fontColor(this.uiMuted())
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column({ space: Space.s1 }) {
              Text(this.detailLinks.back.length.toString())
                .fontSize(FontSize.body1)
                .fontWeight(Weight.medium)
                .fontColor(this.uiInk())
                .maxLines(1)
              Text('被引用')
                .fontSize(FontSize.caption)
                .fontColor(this.uiMuted())
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column({ space: Space.s1 }) {
              Text(this.detailWordCount.toString())
                .fontSize(FontSize.body1)
                .fontWeight(Weight.medium)
                .fontColor(this.uiInk())
                .maxLines(1)
              Text('字数')
                .fontSize(FontSize.caption)
                .fontColor(this.uiMuted())
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')

          if (this.detailExcerpt.length > 0) {
            Text(this.detailExcerpt)
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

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

          if (this.detailLinks.out.length > 0) {
            Text('链接到 · ' + this.detailLinks.out.length.toString())
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
              .width('100%')
            ForEach(this.detailLinks.out, (item: GraphLinkItem) => {
              this.DetailLinkRow(item, 'out')
            }, (item: GraphLinkItem): string => 'out-' + item.path)
          }
          if (this.detailLinks.back.length > 0) {
            Text('被引用 · ' + this.detailLinks.back.length.toString())
              .fontSize(FontSize.caption)
              .fontColor(this.uiMuted())
              .width('100%')
            ForEach(this.detailLinks.back, (item: GraphLinkItem) => {
              this.DetailLinkRow(item, 'back')
            }, (item: GraphLinkItem): string => 'back-' + item.path)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(Space.s4)
      }
      .width(Graph.detailW)
      .constraintSize({
        maxHeight: (Math.round((this.singleScreen ? Graph.detailMaxHRatio
          : Graph.detailMaxWideHRatio) * 100)).toString() + '%'
      })
      .backgroundColor(this.uiFloat())
      .borderRadius(Radius.card)
      .border({ width: 1, color: this.uiLine() })
      .edgeEffect(EdgeEffect.None)
      .position({ x: '100%', y: this.singleScreen ? '100%' : Graph.detailTop })
      .markAnchor({ x: '100%', y: this.singleScreen ? '100%' : 0 })
      .offset({ x: -Space.s4, y: this.singleScreen ? -Space.s4 : 0 })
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
            this.drawGraph();
          })
          .onAreaChange((oldArea: Area, newArea: Area): void => { this.onStageArea(oldArea, newArea); })
          .onTouch((event: TouchEvent): void => { this.onStageTouch(event); })
          .onMouse((event: MouseEvent): void => { this.onStageMouse(event); })
          .onHover((isHover: boolean): void => { this.onStageHover(isHover); })
          .accessibilityText('知识图谱画布，' + this.viewNoteCount.toString()
            + ' 个节点，可拖动、双指缩放，双击节点打开笔记')
        this.StageMessage()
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
  }
}
