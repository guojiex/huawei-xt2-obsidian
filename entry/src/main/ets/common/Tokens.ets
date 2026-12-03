/**
 * Tokens.ets —— 设计 token 的**数值部分**（v0.2 §3.5 需求 4.1 / 4.3 / 4.4 / 4.5 / 4.10）
 *
 * 真源：`docs/prototype/v2/index.html` 的 `:root`。
 *   - **颜色**不放这里**：颜色是要跟随系统深色切换的，必须走资源
 *     `entry/src/main/resources/base|dark/element/color.json`，用 `$r('app.color.*')` 引用。
 *     这样深色模式是「另一套 token」而不是浅色反色（需求 4.2）。
 *   - **数值**（间距/圆角/字号/尺寸/动效）放这里：ArkTS 里要做算术（如树缩进 = 层级 × 24），
 *     资源 `$r()` 是 Resource 不能参与运算，所以统一用常量模块。
 *
 * 改值规矩（AGENTS.md 硬约束 17）：改这里必须同步改 v2 原型 `:root`，两边不许漂。
 */
import { curves } from '@kit.ArkUI';

/** 间距：4vp 栅格（4.4）—— 不允许出现 5 / 7 / 9 这类非栅格值 */
export class Space {
  static readonly s1: number = 4;
  static readonly s2: number = 8;
  static readonly s3: number = 12;
  static readonly s4: number = 16;
  static readonly s5: number = 20;
  static readonly s6: number = 24;
  static readonly s8: number = 32;
  static readonly s10: number = 40;
  static readonly s12: number = 48;
  static readonly s16: number = 64;
}

/** 圆角：按场景取值（4.3）—— 同类控件圆角必须一致 */
export class Radius {
  static readonly chip: number = 4;      // 徽标 / 小标签
  static readonly icon: number = 10;     // 图标按钮
  static readonly control: number = 10;  // v2 --small-r
  static readonly card: number = 16;     // 卡片 / 弹窗
  static readonly button: number = 20;   // 按钮 / 菜单
  static readonly menu: number = 16;    // v2 --r
  static readonly dialog: number = 16;
  static readonly snack: number = 18;    // SnackBar
  static readonly full: number = 999;    // 全圆（头像 / 圆形按钮）
}

/** 阴影：映射 v2 `--float-shadow` 的模糊半径。 */
export class Shadow {
  static readonly floatBlur: number = 28;
}

/** 字号阶梯（4.5）—— 三档形态下保持一致，不随断点跳号 */
export class FontSize {
  static readonly caption: number = 12;
  static readonly body3: number = 12;
  static readonly body2: number = 14;
  static readonly body1: number = 16;    // 正文
  static readonly s3: number = 20;       // v2 --large
  static readonly s2: number = 20;       // 顶栏标题
  static readonly s1: number = 24;
  static readonly heading: number = 32;  // v2 --heading（关于 hero 图标字）
}

/** 字重：数字档（ArkUI fontWeight 接受 number），600 = semibold 强调档。 */
export class Weight {
  static readonly semibold: number = 600;
  /** v2 原型 font-weight: 500 档（统计大数字 / 年度标题 / 奖章名）。 */
  static readonly medium: number = 500;
}

/** 尺寸 */
export class Size {
  static readonly appbarH: number = 56;    // 顶栏（4.5）
  static readonly appbarWideH: number = 72;
  static readonly paneHeadH: number = 48;  // v2 --s12
  static readonly itemH: number = 48;      // v2 --touch
  static readonly buttonH: number = 48;    // v2 默认触控高度
  static readonly statusbarH: number = 28;
  static readonly sidebarW: number = 240;  // 侧栏最小宽（宽屏按等分，见 Index）
  /** Git 同步页左栏定宽（v1.87：原型 .sync-side width: calc(var(--nav-width) * 1.65) = 396）。 */
  static readonly syncSideW: number = Size.sidebarW * 1.65;
  static readonly drawerW: number = 300;
  static readonly utilityDialogW: number = 560; // v2 --panel-width
  static readonly mismatchDialogW: number = 720; // v2 --mismatch-width（编辑不一致双栏对照，2026-11-15）
  static readonly importDialogW: number = 480; // v2 --import-width
  static readonly shareW: number = 520;
  static readonly paneMinW: number = 240;
  /** v1.39 39.1：目录栏基准下限（内容栏仍是 paneMinW 240）；对应原型 --pane-min-nav */
  static readonly paneMinNavW: number = 200;
  /** v2.5 闭环（方案 A）：窄侧栏阈值，对应原型 --narrow-nav。树实测宽低于该值时
   *  隐藏行尾跨栏按钮（拖拽笔记到栏内打开为既有替代路径）；XT2 三栏 nav 200-248vp 触发。 */
  static readonly narrowNavW: number = 280;
  static readonly paneClose: number = Space.s10;
  /** v1.28 §6.7：空栏活动目标指示线。 */
  static readonly paneSelectionIndicator: number = Space.s1 / 2;
  static readonly paneEmptyMaxW: number = Space.s16 * 5.5;
  static readonly paneEmptyTopMax: number = Space.s16 * 1.5;
  static readonly paneEmptyTopRatio: number = 0.14;
  static readonly paneEmptyBrandTracking: number = FontSize.caption * 0.12;
  /** v1.28 §6.1.1 空态视觉居中：行尾全角句号悬挂比例。实测 HarmonyOS Sans SC「。」墨迹止于 +0.383em、汉字右侧留白 ≈0.06em，悬挂 0.55em 后墨迹居中（残差 <0.02em） */
  static readonly paneEmptyPunctHangRatio: number = 0.55;
  static readonly paneEmptyRecentRowH: number = Space.s12 + Space.s1;
  static readonly paneEmptyTitleWeight: number = Weight.semibold;
  static readonly paneEmptyTitleWide: number = FontSize.s3 + Space.s2;
  static readonly paneEmptyTitleSingle: number = FontSize.s3 + Space.s1;
  static readonly paneEmptyTitleRight: number = FontSize.s3;
  static readonly formatMenuW: number = 360;  // Aa 浮层宽度（v2 --format-width）
  static readonly blockPanelW: number = 380;
  static readonly blockSourceW: number = 480;
  /** PDF 分页预览缩略图宽度（53.7）：520vp 分享弹窗内每行两列 */
  static readonly pdfThumbW: number = 200;
  /** 触控热区下限：图标按钮视觉 24，热区必须 ≥48（v0.1 遗留缺陷，4.x 修正） */
  static readonly touch: number = 48;
  /** 浮层最大高度：映射 v2 `--window-min`，用于 vault-menu 这类可滚动下拉（超出即内部滚动） */
  static readonly menuMaxH: number = 620;
  /** 目录树每级缩进（1.5）—— 原实现 32/48/64/80 级差 16 太窄 */
  static readonly treeIndent: number = 24;
  /**
   * 目录树视觉缩进封顶层级（v2.5 → 2026-11-23 闭环修订，方案 A）：窄侧栏
   * （XT2 三栏 200-248vp）下行尾固定开销 ~90vp，封 2 级（48vp）才能给深层
   * 笔记名留出 ≥60vp；封 4 级（96vp）时深层名字宽归零（真机验收发现缺陷，
   * 缩进封顶单独不成立）。
   */
  static readonly treeDepthCap: number = 2;
  /** 文件树图标尺寸：映射 v2 `--tree-icon`。 */
  static readonly treeIcon: number = 18;
  /** 文件树目录箭头（chevron）与文件行占位块尺寸：比 treeIcon 小一档的视觉档。 */
  static readonly treeChevron: number = 14;
  /** 单屏态分段控件（segItem）按钮高度。 */
  static readonly segItemH: number = 28;
  /** Agent 设置：系统提示词编辑区高度。 */
  static readonly promptAreaH: number = 180;
  /** Agent 设置：内置 Skill 提示词编辑区高度。 */
  static readonly skillPromptAreaH: number = 128;
  /** 内容页限宽（4.9）：三屏 1061vp 下不把设置项拉成一整行 */
  static readonly contentMaxW: number = 760;
  /** v1.58 写作统计弹窗宽：原型 min(--import-width * 1.25, 窗口宽 - s8*2) 的宽屏基准。 */
  static readonly statsDialogW: number = 600;
  /** v1.58 58.7：热图小方格边长下限 / 上限与间距（原型 --hc clamp(14, …, 26) / gap 5px）。 */
  static readonly statsHeatCellMin: number = 14;
  static readonly statsHeatCellMax: number = 26;
  static readonly statsHeatGap: number = 5;
  /** 星期标签列 + 月份刻度行的占位宽（原型 (100cqw - 28px)/12 中的 28px）。 */
  static readonly statsHeatLabelW: number = Space.s6 + Space.s1;
  /** 今天描边 / 未来日空心边框（原型 outline 1.5px 的整档近似）。 */
  static readonly statsHeatOutline: number = 2;
  /** 侧栏低于此宽度时连写条隐藏本周圆点（原型 @container(max-width:280px)）。 */
  static readonly statsDotsMinSidebarW: number = 280;
  /** 主视觉超大数字（原型 calc(--heading * 1.75)）与本周圆点直径。 */
  static readonly statsHeroNum: number = FontSize.heading * 1.75;
  static readonly statsHeroDot: number = Space.s5;
  /** 成就徽章圆形标记直径（原型 calc(--s12 + --s1)）。 */
  static readonly statsMedalSize: number = Space.s12 + Space.s1;
  /* ---- v1.81 写作统计独立页（原型 :root --stats-*）---- */
  /** 页面内容限宽（--stats-content-width: 1080px）。 */
  static readonly statsPageMaxW: number = 1080;
  /** 主视觉超大数字字号（--stats-number: 76px）。 */
  static readonly statsNumber: number = 76;
  /** 成就奖章圆形标记直径（--stats-medal: 64px）。 */
  static readonly statsMedalMark: number = 64;
  /** 年度月柱轨道高度（--stats-chart: 144px）。 */
  static readonly statsMonthTrackH: number = 144;
  /** 统计卡片大圆角（--stats-radius: 24px）。 */
  static readonly statsRadius: number = 24;
  /** 分栏把手胶囊高度：映射 v2 `--split-height`（宽度用 `Space.s1`，命中区用 `Space.s4` = `--split-hit`） */
  static readonly splitHandleH: number = 40;
  static readonly splitGripW: number = 12;
  static readonly splitGripH: number = 56;
  static readonly splitGripDot: number = 3;
  static readonly splitTouchHitW: number = 36;
  static readonly splitMouseHitW: number = 24;
  static readonly splitRailW: number = 2;
  /**
   * v2.20 左缘停靠把手半胶囊高度（规格 §2.2：16×64，宽度用 `Space.s4` = 16；
   * 命中区从窗口左缘起算，宽度同 `splitTouchHitW`）。
   */
  static readonly navDockH: number = 64;
  /**
   * 设置行（v2 .hs-row）整行最小高度：min-height: calc(var(--s12) + var(--s2)) = 56，
   * 行内上下边距用 Space.s2（对应原型 padding: var(--s2) var(--s4) 的纵向半边）。
   */
  static readonly hsRowMinH: number = Space.s12 + Space.s2;
  /**
   * 左滑三档（1.6）：操作条完全滑出后**再滑这么多**进入删除区（原型 DEL_EXTRA = 36）。
   * 配合 ListItem.swipeAction 的 actionAreaDistance；越过即触发 onAction（文件 → 移入回收站）。
   */
  static readonly swipeDelExtra: number = 36;
  /**
   * 置顶区（v1.62 · 62.1，规格源 v1.54 §54.1 第三稿）：
   * - 行高取粗指针档 48vp（`--touch`），与目录树行同高；目标设备 XT2 为触屏，
   *   原生不做指针类型分支，细指针档 40vp 由原型表达；
   * - 区内滚动上限 5.5 行，行间距 2vp；
   * - 首字色块 24vp，圆角 `calc(--small-r * .7)`；
   * - 分区标签字距 `0.08em`（按 caption 字号折算）。
   */
  static readonly pinRowH: number = Space.s12;
  static readonly pinRowGap: number = 2;
  static readonly pinListMaxRows: number = 5.5;
  static readonly pinMonogram: number = Space.s6;
  static readonly pinMonogramRadius: number = Radius.control * 0.7;
  static readonly pinLabelTracking: number = FontSize.caption * 0.08;
}

/** 动效（4.10）—— 与系统观感一致 */
export class Motion {
  static readonly durFast: number = 120;
  static readonly durBase: number = 180;   // v2 --ease
  static readonly durSlow: number = 300;
  /** 文件列表展开/收起的推动动画时长（v2 --nav-duration）：汉堡按钮触发，比 --ease 慢 */
  static readonly durNav: number = 240;    // v2 --nav-duration
  /** 推动动画曲线（v2 --nav-curve） */
  static readonly navCurve: curves.ICurve = curves.cubicBezierCurve(0.2, 0, 0, 1);
  /** 撤销条（1.7）：滑到底删除后的后悔药显示时长（原型 showToast 5 秒） */
  static readonly snack: number = 5000;
}

/** 正文行高（v2 --leading：1.85） */
export const LINE_HEIGHT_BODY: number = 1.85; // v2 --leading

/**
 * 启动页品牌遮罩 —— 数值真源：v2 原型 `.startup-*`（docs/prototype/v2/index.html 914–969）；
 * 颜色仍走 `$r('app.color.*')`。按设计稿 §4 1:1 还原：氛围层、循环动效、逐字去模糊浮现、
 * 装饰引号、衬线字体子集。
 */
export class Startup {
  // —— 衬线字体（原型 --serif；系统只有 HarmonyOS Sans，故注册静态子集）——
  /** registerFont 的注册名；$rawfile 路径是编译期字面量，必须写在 StartupMask.ets。 */
  static readonly serifFamily: string = 'StartupSerif';
  static readonly serifSemiboldFamily: string = 'StartupSerifSemibold';

  /** 应用图标尺寸：原型 `.startup-emblem` 96px */
  static readonly iconSize: number = 96;
  /** 图标圆角：原型 `calc(var(--r) + var(--s2))` = 16 + 8 */
  static readonly iconRadius: number = Radius.menu + Space.s2;
  /** 光晕外扩：原型 `.startup-halo` `inset: calc(-1 * var(--s10))` */
  static readonly haloPad: number = Space.s10;
  /** 光晕透明度：原型 `--sp-glow` = brand 26% */
  static readonly haloOpacity: number = 0.26;
  /** 品牌名字号：原型 `calc(var(--large) * 1.4)` = 20 × 1.4 */
  static readonly nameSize: number = FontSize.s3 * 1.4;
  /** 品牌名字距（em）：原型 `letter-spacing:.32em`（末字空隙用 offset 半宽补偿居中） */
  static readonly nameTrackingRatio: number = 0.32;
  /** 眉题字距（em）：原型 `.42em` */
  static readonly eyebrowTrackingRatio: number = 0.42;
  /** 名言字号：原型 `clamp(17px, 1.2vw + 9px, 23px)`；按窗口宽自适应，无窗口尺寸时回退 20 */
  static readonly quoteSize: number = FontSize.s3;
  static readonly quoteSizeMin: number = 17;
  static readonly quoteSizeMax: number = 23;
  static readonly quoteSizeVwRatio: number = 0.012;
  static readonly quoteSizeBase: number = 9;
  /** 名言行高：原型 `line-height: 1.9` */
  static readonly quoteLeading: number = 1.9;
  /** 名言字距（em）：原型 `.1em` */
  static readonly quoteTrackingRatio: number = 0.1;
  /** 行尾中文标点悬挂在正文之外，居中时向右补偿半字。 */
  static readonly quotePunctuationOffsetRatio: number = 0.5;
  /** 名言最大宽：原型 `max-width: 32em`（组件内按自适应字号折算） */
  static readonly quoteMaxEm: number = 32;
  static readonly quoteMaxW: number = FontSize.s3 * Startup.quoteMaxEm;
  /** 出处字距（em）：原型 `figcaption{letter-spacing:.12em}` */
  static readonly sourceTrackingRatio: number = 0.12;
  /** 装饰引号（原型 `.startup-quote::before`）：--heading × 2、blue 14%、-.55em / -.42em */
  static readonly quoteMarkSizeRatio: number = 2;
  static readonly quoteMarkLeftRatio: number = 0.55;
  static readonly quoteMarkTopRatio: number = 0.42;
  static readonly quoteMarkOpacity: number = 0.14;
  /** 出处字号：原型 `--small`（14） */
  static readonly sourceSize: number = FontSize.body2;
  /** 发丝线宽：原型 `.startup-rule` `width: var(--s16)` */
  static readonly ruleW: number = Space.s16;
  /** 发丝线描边宽：原型 `--stroke` */
  static readonly ruleStroke: number = 1;
  /** 页脚距底：原型 `.startup-foot` `bottom: var(--s10)` */
  static readonly footBottom: number = Space.s10;
  /** 页脚字距（em）：原型 `.24em` */
  static readonly footTrackingRatio: number = 0.24;
  /** 入场错峰时刻（ms）：图标 → 光晕 → 眉题 / 发丝线 → 名言 → 页脚；品牌名逐字起点见 nameCharStart，出处按名言末字动态计算 */
  static readonly enterIconDelay: number = 0;
  static readonly enterHaloDelay: number = 300;
  static readonly enterEyebrowDelay: number = 1000;
  static readonly enterRuleDelay: number = 1100;
  static readonly enterQuoteDelay: number = 1400;
  static readonly enterFootDelay: number = 2200;
  /** 入场单组时长（ms）：原型 `startup-in` 0.7–0.9s 的轻量档 */
  static readonly enterDur: number = 800;
  /** 最短驻留（ms）：就绪也不提前淡出，等入场编排播完；逐字名言较长时由组件按末字完成时刻顺延 */
  static readonly minHold: number = Startup.enterFootDelay + Startup.enterDur;
  /** 入场上浮行程（vp）：原型图标 14px / 文字 6–8px */
  static readonly iconEnterFromY: number = 14;
  static readonly nameEnterFromY: number = 8;
  static readonly quoteEnterFromY: number = 6;
  /** 入场起始缩放：原型图标 `scale(.9)`；发丝线自中向两侧展开 `scaleX(0)` */
  static readonly iconEnterFromScale: number = 0.9;
  static readonly ruleScaleFrom: number = 0;
  /** 入场去模糊（vp）：原型图标 6px / 品牌名逐字 8px / 名言逐字 6px，`startup-in` 到 `filter:none` */
  static readonly iconEnterFromBlur: number = 6;
  static readonly nameCharBlur: number = 8;
  static readonly quoteCharBlur: number = 6;
  /** 退出淡出时长与放大终值：原型 `--nav-duration`（240ms）+ `scale(1.03)` */
  static readonly exitDur: number = Motion.durNav;
  static readonly exitScaleTo: number = 1.03;

  // —— 氛围层：极光（设计稿 §4 / 原型 `.startup-aura`）——
  static readonly auraBlur: number = 48;
  static readonly auraLargeSizeRatio: number = 0.48;
  static readonly auraSmallSizeRatio: number = 0.30;
  static readonly auraDurA: number = 22000;
  static readonly auraDurB: number = 27000;
  static readonly auraDurC: number = 31000;
  static readonly auraFadeDur: number = 1600;
  static readonly auraOpacityBlue: number = 0.26;
  static readonly auraOpacityPurple: number = 0.16;
  static readonly auraOpacityGreen: number = 0.12;
  static readonly auraDriftXRatio: number = 0.1875;
  static readonly auraDriftYRatio: number = 0.125;
  static readonly auraScaleDelta: number = 0.15;
  /** 第二团原型 `scale(.9)`（1 → 0.9），与第一 / 三团的 1.15 不同。 */
  static readonly auraScaleDeltaB: number = 0.10;
  /** 原型 `.startup-aura{inset:-20%}`：容器外扩 20%，三团按容器百分比定位。 */
  static readonly auraContainerSize: string = '140%';
  static readonly auraContainerInset: string = '-20%';
  static readonly auraFallbackVmax: number = 800;
  static readonly auraPosAX: string = '8%';
  static readonly auraPosAY: string = '4%';
  /** 第二团原型 `right:4%;bottom:2%`：以自身右下角为锚点对齐容器 96% / 98%。 */
  static readonly auraPosBX: string = '96%';
  static readonly auraPosBY: string = '98%';
  static readonly auraPosCX: string = '36%';
  static readonly auraPosCY: string = '42%';

  // —— 氛围层：纸感颗粒（原型 SVG feTurbulence + multiply / screen）——
  /** Canvas ImageData 逐块随机灰度，近似连续噪声；步长 2px 控制首帧开销。 */
  static readonly grainNoiseStep: number = 2;
  static readonly grainLightRGB: number[] = [124, 131, 144];
  static readonly grainDarkRGB: number[] = [255, 255, 255];
  /** 浅色 multiply 7% / 深色 screen 5%；不启用离屏混合模式，用低 alpha 半透明叠加近似。 */
  static readonly grainLightAlpha: number = 0.07;
  static readonly grainDarkAlpha: number = 0.05;

  // —— 氛围层：浮尘（原型 `.startup-dust`）——
  static readonly dustCount: number = 16;
  static readonly dustMinSize: number = 1.5;
  static readonly dustMaxSize: number = 4;
  static readonly dustMinDur: number = 16000;
  static readonly dustMaxDur: number = 30000;
  static readonly dustMinOpacity: number = 0.25;
  static readonly dustMaxOpacity: number = 0.70;
  static readonly dustSway: number = 80;
  static readonly dustGlowRadius: number = 6;
  static readonly dustBottomOffset: number = 12;
  static readonly dustTravelRatio: number = 1.10;
  static readonly dustMidwayRatio: number = 0.50;
  static readonly dustMidTravelRatio: number = 0.50;
  static readonly dustFadeInRatio: number = 0.12;
  static readonly dustFadeOutRatio: number = 0.85;
  /** 原型中程摆动到 `sway` 后终态回 0（X 归位），不留残余位移。 */
  static readonly dustSwayReturnRatio: number = 0;
  static readonly dustFallbackHeight: number = 800;

  // —— 品牌层循环动效（原型 startup-float / breathe / sheen）——
  static readonly floatDur: number = 6000;
  static readonly floatAmplitude: number = 5;
  static readonly haloBreathDur: number = 5000;
  static readonly haloBreathMinOpacity: number = 0.65;
  static readonly haloBreathMinScale: number = 0.92;
  static readonly haloBreathMaxScale: number = 1.08;
  static readonly sheenDur: number = 6000;
  static readonly sheenSweepRatio: number = 0.26;
  static readonly sheenTravelRatio: number = 1.3;
  static readonly sheenAngle: number = 115;
  static readonly sheenColor: string = 'rgba(255, 255, 255, 0.72)';
  /** 入场结束后才启动循环，避免与入场动画争同一属性（循环层与入场层是不同节点）。 */
  static readonly loopIconDelay: number = 1200;
  static readonly loopHaloDelay: number = 1300;
  static readonly loopSheenDelay: number = 1000;

  // —— 逐字浮现（原型 `.startup-name span` / `.startup-quote blockquote span`）——
  static readonly nameCharStart: number = 450;
  static readonly nameCharInterval: number = 120;
  static readonly quoteCharInterval: number = 45;
  static readonly charEnterDur: number = 700;
  static readonly charEnterFromY: number = 8;
  /** 末字后出处淡入间隔（原型 `--q1` = 首字时刻 + 字数 × 45ms + 0.35s）。 */
  static readonly sourceAfterLastChar: number = 350;
}

/**
 * 屏保 / 台历（v1.65）—— 可配置轮换的真源。
 * 冷启动与屏保共用同一套 Startup 视觉；这里只放「屏保专属」的档位、时机与文案。
 */
export class ScreenSaver {
  /** 默认轮换间隔：30 秒（用户反馈 1 分钟太慢，见 v1.65 修订）。 */
  static readonly defaultIntervalMs: number = 30000;
  /** 可选档位（ms），0 = 不轮换；扩档只改这里与下方两个标签数组。 */
  static readonly intervalOptions: number[] = [0, 15000, 30000, 60000, 180000, 300000];
  static readonly intervalLabels: string[] = ['不轮换', '15 秒', '30 秒', '1 分钟', '3 分钟', '5 分钟'];
  static readonly intervalShortLabels: string[] = ['不换', '15 秒', '30 秒', '1 分钟', '3 分钟', '5 分钟'];
  /** 换句淡出 / 淡入时长，复用启动页退出档 240ms。 */
  static readonly rotateFadeDur: number = Startup.exitDur;
  /** 台历感：中文数字日期放大到 --large。 */
  static readonly dateSize: number = FontSize.s3;
  static readonly hintText: string = '轻触任意处返回笔记';
  static readonly hintOpacity: number = 0.7;

  static isValidInterval(ms: number): boolean {
    return ScreenSaver.intervalOptions.indexOf(ms) >= 0;
  }
}
