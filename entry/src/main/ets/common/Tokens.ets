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
  /** v2.92 92.4：原型云入口 `<strong>` 的浏览器粗体（700）。 */
  static readonly bold: number = 700;
  static readonly semibold: number = 600;
  /** v2 原型 font-weight: 500 档（统计大数字 / 年度标题 / 奖章名）。 */
  static readonly medium: number = 500;
}

/** 交互态透明度（原型 `button:disabled{opacity:.45}`）。 */
export class Interaction {
  static readonly disabledOpacity: number = 0.45;
}

/** v2.68 66.2 键盘快捷键速查面板：映射原型 :root 的 --kbd-*。 */
export class KeyboardShortcutTokens {
  static readonly width: number = 760;           // --kbd-width
  static readonly column: number = 300;          // --kbd-col
  static readonly cap: number = 26;              // --kbd-cap
  static readonly singleMaxHeightRatio: number = 0.85;
  static readonly singleRadius: number = Radius.dialog * 2; // 单屏半模态顶部圆角
  static readonly capBorderBottom: number = 2;   // 原型 border-bottom-width: calc(var(--stroke) * 2)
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
  /**
   * 新建/移动对话框内联目录选择器框体高度上限（v2.62）：替代 NoteDialogs 两处历史裸 160。
   * 值保持 160 不变（backlog 行 52「maxHeight 上限不变」）；项少时由显式 content 高度收缩，
   * 项多超过该值时内部滚动。原型无对应内联组件，无 `:root` 映射变量。
   */
  static readonly dialogPickerMaxH: number = 160;
  /** 目录选择器内联 Column 行间距（v2.62）：替代 NoteDialogs `Column({ space: 2 })` 的裸 2。 */
  static readonly dialogPickerRowGap: number = 2;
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
  /** v2.92 92.1：库管理内容区对齐原型 `--reading-width`（660vp）。 */
  static readonly vaultManagerContentW: number = 660;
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
   * 关于页 hero 图标边长（v2 .hs-hero .about-icon）：原型 width: calc(var(--s16) + var(--s2)) = 72
   * （HTML width=64 属性被 CSS 覆盖），圆角 --r（Radius.menu）。
   */
  static readonly aboutHeroIcon: number = Space.s16 + Space.s2;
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
  /**
   * 弹簧曲线（v2.26，华为《通用应用 UX 体验标准》转场要求「曲线优先弹簧」）。
   * springMotion 默认 response=0.55s、dampingFraction=0.825、overlapDuration=0；
   * 时长由物理参数与初速度决定，配它时 .animation/animateTo/TransitionEffect 的 duration 不生效
   * （见 docs/harmonyos/api_notes.md AU1）。用于抽屉归位、顶层视图淡入淡出等组件级运动。
   */
  static readonly springStandard: curves.ICurve = curves.springMotion();
  /**
   * 跟手弹簧：更短响应（response 0.3）、保持默认阻尼，用于需要更快起手的组件运动；
   * 同样忽略 duration。拖拽跟手段不套弹簧（duration 0 直跟），仅松手归位用弹簧。
   */
  static readonly springSnappy: curves.ICurve = curves.springMotion(0.3, 0.825, 0);
  /**
   * 页面级转场：纯淡入淡出 + 弹簧（v2.26，需求池 AL-06/AL-07）。
   * 只用 opacity，不含平移/位移，符合华为《通用应用 UX 体验标准》「页面转场采用淡入淡出，
   * 不应单帧直接切换、左右平移或上下位移」。弹簧忽略 duration（api_notes AU1）。
   * 出现与消失共用同一效果，避免分支切换时半透明叠帧观感不一致。
   * 用静态 getter 延迟求值：node vm 单测只 stub 了 @kit.ArkUI 的 curves、无全局 TransitionEffect，
   * 字段初始化会在类加载期即求值而 ReferenceError；getter 在真机访问时才求值，行为不变。
   */
  static get fadeTransition(): TransitionEffect {
    return TransitionEffect.OPACITY.animation({ curve: curves.springMotion() });
  }
  /** 撤销条（1.7）：滑到底删除后的后悔药显示时长（原型 showToast 5 秒） */
  static readonly snack: number = 5000;
}

/**
 * v2.34 沉浸阅读（34.2–34.5）：时长 / 缩放 / 阅读速率常量。
 * 数值真源：docs/prototype/v2/沉浸阅读设计.md §3.2/§3.3 与原型 index.html enterImmersive。
 */
export class ImmersiveReading {
  /** 进入提示「轻点屏幕显示工具 · Esc 退出」显示时长（ms，设计 §3.2 约 2.4 秒）。 */
  static readonly hintDurationMs: number = 2400;
  /** 浮动工具无操作自动隐藏时长（ms，设计 §3.3 3.5 秒）。 */
  static readonly chromeAutoHideMs: number = 3500;
  /** 阅读缩放上下限（与 PreviewWebView PREVIEW_ZOOM_MIN/MAX 同源，50%–200%）。 */
  static readonly zoomMin: number = 50;
  static readonly zoomMax: number = 200;
  /** A−/A+ 步进档位（%）：与原型 setPreviewZoomPercent 预设对齐。 */
  static readonly zoomStep: number = 25;
  /** 预计阅读时长速率（字 / 分钟，设计 §3.3）。 */
  static readonly wordsPerMinute: number = 400;
  /** 正文限行宽（vp，原型 --reading-width 760，对齐 Size.contentMaxW）。 */
  static readonly readingMaxWidth: number = 760;
  /** 浮层图标 / 字号按钮方形点击区（vp，≥ Size.touch 视觉 40 档，原型 ic-btn 40px）。 */
  static readonly chromeButton: number = 40;
  /** 浮层图标视觉尺寸（vp，Icon name 24 viewBox）。 */
  static readonly chromeIcon: number = 20;
  /** 底部胶囊阅读进度轨道宽（vp，原型 ic-bar 120px 档）。 */
  static readonly progressTrack: number = 120;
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
  /**
   * v2.43：冷启动跳过等待态的页脚加载提示。点击跳过后遮罩不再立即揭开，
   * 等激活栏 surface 就绪期间显示该文案，给用户即时反馈；仅静态文案，不做进度指示。
   */
  static readonly skipWaitingText: string = '正在打开笔记…';
  static readonly skipWaitingOpacity: number = 0.7;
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
  /** 可选档位（ms），0 = 不轮换；扩档只改这里与下方标签数组。 */
  static readonly intervalOptions: number[] = [0, 15000, 30000, 60000, 180000, 300000];
  /** 下拉选项文案（2026-12-05 起档位控件为行 + 右侧下拉，不再需要分段按钮的短标签）。 */
  static readonly intervalLabels: string[] = ['不轮换', '15 秒', '30 秒', '1 分钟', '3 分钟', '5 分钟'];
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

/**
 * 知识图谱（v2.13）—— 数值真源：docs/prototype/v2/index.html graphLayout / graphRadii /
 * .graph-* 与三稿需求 13.19–13.22。颜色走 `$r('app.color.graph_*')`（固定深色，只在 base）。
 */
export class Graph {
  /** 节点半径下限 / 上限与增长斜率（13.20：r = max(8, min(22, 8 + degree × 1.8))）。 */
  static readonly nodeRMin: number = 8;
  static readonly nodeRMax: number = 22;
  static readonly nodeRGrowth: number = 1.8;
  /** 简洁外观（非星图）半径档（一 / 二稿 5–15 档保留给「星图」关闭时）。 */
  static readonly plainRMin: number = 5;
  static readonly plainRMax: number = 15;
  static readonly plainRGrowth: number = 1.6;
  /** 力导向参数（v2.4 §2.1 / 关系图谱设计.md，本版不改）。 */
  static readonly linkLength: number = 90;
  static readonly springK: number = 0.08;
  static readonly repulsion: number = 80000;
  static readonly gravity: number = 0.01;
  static readonly damping: number = 0.85;
  static readonly iterations: number = 400;
  /** 大库自适应（2026-12-06 冻屏修复）：节点数超过 bigGraphNodes 时迭代收敛到 bigGraphIterations。 */
  static readonly bigGraphNodes: number = 150;
  static readonly bigGraphIterations: number = 60;
  /**
   * 大库布局爆炸修复（2026-12-13，真机 711 节点 / 2316 边实测坐标发散到 1e+37，
   * fitToViewport 反把全库压回同点）：旧 60px 初始圆环在大库下节点间距 <1px，
   * 斥力单轮冲量巨大且速度无上限。大库初始位置改为向日葵螺旋摊开，半径如下。
   */
  /** 大库初始向日葵螺旋半径 = min(舞台宽, 高) × 该值。 */
  static readonly layoutSpreadRatio: number = 0.4;
  /** 大库退火位移下限（px）：单轮单节点位移上限从螺旋半径线性退火到该值。 */
  static readonly stepMin: number = 4;
  /**
   * 全库视角展示上限（2026-12-13 用户拍板「要做限制」+ 验收反馈改随屏幕动态
   * 「还是太多了，你不考虑我是单屏还是多屏的吗」+ 二次验收再收紧「无论单屏
   * 还是三屏都太多了」）：上限不是定数，
   * cap = clamp(舞台面积 / globalViewNodeArea, globalViewNodeCapMin, globalViewNodeCap)。
   * XT2 实测舞台：单屏 380×689 → 16、全展开 1061×671 → 44。
   */
  /** 动态上限的绝对天花板（超大窗口也不超过）。 */
  static readonly globalViewNodeCap: number = 64;
  /** 动态上限的地板（极小窗口保底展示数）。 */
  static readonly globalViewNodeCapMin: number = 12;
  /** 每个节点预留的舞台面积预算（vp²），决定全库视角密度：越大图越稀疏。 */
  static readonly globalViewNodeArea: number = 16000;
  /** 碰撞分离：两节点圆心距 ≥ r1 + r2 + 20。 */
  static readonly collidePad: number = 20;
  /** 弧线边弯曲系数（原型 0.13 实测过弯，2026-12-05 验收反馈降为轻微弧线）。 */
  static readonly edgeBend: number = 0.05;
  /** 弧线弯曲封顶：控制点垂直偏移 ≤ 该值（px），长边不甩大弯。 */
  static readonly edgeBendMax: number = 30;
  /** 标题分级：按度数取前 ~35% 的阈值（13.3）。 */
  static readonly labelCutRatio: number = 0.35;
  /**
   * v2.35 35.2 小库全显标题：视图节点 ≤40 时全部节点带标题，
   * 前 35%（labelCutRatio）为主标题、其余为次标题；>40 沿用旧的分级显隐。
   */
  static readonly labelAllNodeLimit: number = 40;
  /** 35.2 主标题 13px/600；次标题 12px/muted（星图），简洁外观次标题 11px。 */
  static readonly labelPrimaryFont: number = 13;
  static readonly labelPrimaryWeight: number = 600;
  static readonly labelSecondaryFontCosmos: number = 12;
  static readonly labelSecondaryFontPlain: number = 11;
  static readonly labelSecondaryWeight: number = 500;
  /** 次标题颜色（星图 = graph_muted #9AA7C2；简洁外观 = 现有 plainMuted #7C8390）。 */
  static readonly labelSecondaryInkCosmos: string = '#9AA7C2';
  /**
   * v2.35 35.3 星座标签：每顶层文件夹群一枚，位于最高节点上方 30vp；
   * 12px/600、字距 .08em；命中胶囊 120×24（原型 .gc-hit rx12）。
   */
  static readonly clusterLabelGapVp: number = 30;
  static readonly clusterLabelFont: number = 12;
  static readonly clusterLabelWeight: number = 600;
  static readonly clusterHitW: number = 120;
  static readonly clusterHitH: number = 24;
  /** 聚焦时他组节点 / 边 / 标签降透明（原型 .focus-dim / .folder-dim = 14%）。 */
  static readonly clusterFocusDimAlpha: number = 0.14;
  /** 已选中节点时，非聚焦的星座标签降到 35%（原型 .has-sel .graph-cluster:not(.on)）。 */
  static readonly clusterLabelSelAlpha: number = 0.35;
  /** 聚焦胶囊底 / 边：tone 16% 填充、tone 55% 描边（Canvas 用预算 rgba 由页面层混色）。 */
  static readonly clusterCapsuleFillAlpha: number = 0.16;
  static readonly clusterCapsuleStrokeAlpha: number = 0.55;
  /** 详情卡宽（13.17：约 300vp，宽屏右上浮动）。 */
  static readonly detailW: number = 300;
  /** 单屏底部详情卡最高占 44%（v2.35 35.6：13.2 的 42% → 原型 v4 .window.phone 44%）。 */
  static readonly detailMaxHRatio: number = 0.44;
  /* ---- v2.35 35.6 详情卡分段页签（原型 .gi-tabs / .gi-swatch，v4 段）---- */
  /** 页签条容器内边距 s1=4（原型 .gi-tabs padding:var(--s1)）。 */
  /** 页签按钮最小高 s8=32（原型 min-height:var(--s8)）。 */
  static readonly detailTabMinH: number = 32;
  /** 页签内实线 / 点线小样例宽 18vp（原型 .gi-swatch width:18px）。 */
  static readonly detailSwatchW: number = 18;
  /** 出链小样例实线粗 2vp；反链点线粗 3vp（原型 border-top 2px / .back 3px dotted）。 */
  static readonly detailSwatchOutWidth: number = 2;
  static readonly detailSwatchBackWidth: number = 3;
  /** 反链点状样例三圆点的间距（18vp 宽内 SpaceBetween 两端对齐，2vp 间隙）。 */
  static readonly detailSwatchDotGap: number = 2;
  /** 缩放范围（13.7：0.4–3）；按缩放显示全部标题阈值（13.16：≥1.6）。 */
  static readonly zoomMin: number = 0.4;
  static readonly zoomMax: number = 3;
  static readonly zoomLabelAll: number = 1.6;
  /** 按钮单次缩放系数（原型 graphZoomIn 1.25 / graphZoomOut 0.8）。 */
  static readonly zoomStepIn: number = 1.25;
  static readonly zoomStepOut: number = 0.8;
  /** 镜头目标缩放（13.22：选中 1.15–1.45）。 */
  static readonly flyMin: number = 1.15;
  static readonly flyMax: number = 1.45;
  /** 悬停放大（13.20：1.2）。 */
  static readonly hoverScale: number = 1.2;
  /** 选中时其余节点淡出（13.14：约 15%）。 */
  static readonly dimAlpha: number = 0.15;
  /** 摘要长度（13.4：正文前约 90 字）。 */
  static readonly excerptLen: number = 90;
  /* ---- Canvas 绘制常量（fillStyle/strokeStyle 需具体色值，Resource 进不去；
     真源 = 原型三稿样式 L445–475 与 color.json graph_*；ArkUI 面板仍走 $r 资源 ---- */
  /** 三稿深空径向渐变三停（.graph-stage：70%×60% @ 50% 46%）。 */
  static readonly spaceGradient: string[] = ['#1D2A5A', '#0D1431', '#05070F'];
  /** 标题文字 / 描边（cosmos：12px 500 #eef3ff + #05070fcc 4px）。 */
  static readonly labelInk: string = '#EEF3FF';
  static readonly labelStroke: string = '#05070FCC';
  static readonly labelStrokeWidth: number = 4;
  static readonly labelOffsetCosmos: number = 18;
  static readonly labelOffsetPlain: number = 15;
  /** 连线基色（cosmos #a9c4ff · 透明度 0.2 · 宽 1.1；选中加粗 2.2）。 */
  static readonly edgeInk: string = '#A9C4FF';
  static readonly edgeAlpha: number = 0.2;
  static readonly edgeHoverAlpha: number = 0.08;
  static readonly edgeHotAlpha: number = 1;
  static readonly edgeWidth: number = 1.1;
  static readonly edgeHotWidth: number = 2.2;
  /** 暗角（.graph-stage::after #00000080）。 */
  static readonly vignette: string = '#00000080';
  /** Canvas 渐变全透明停（ARGB 0%；Canvas fillStyle 只收 hex 字符串，不能走 $r 资源）。 */
  static readonly transparent: string = '#00000000';
  /** 星点（.graph-stage::before #fff 系；明暗闪烁动效延后）。 */
  static readonly starInk: string = '#FFFFFF';
  static readonly starCount: number = 90;
  /**
   * 星图节点色板（v2.35 35.4 第四稿「星座」7 色序）：
   * note/tip/warn/purple/青/danger/gray，红色只在第 6 个文件夹出现。
   * 青 = cb_note 与 cb_tip 各 50% sRGB 混合（dark：#5AA4FF+#75C7A0 → #68B6D0），不新增色值。
   */
  static readonly toneCosmos: string[] = ['#5AA4FF', '#75C7A0', '#E2A54C', '#A991F0', '#68B6D0', '#EF7A80', '#9AA1AD'];
  /** 简洁外观节点色板（:root cb 同序；青 = #0062CC+#267050 50% 混合 → #13698E）。 */
  static readonly tonePlain: string[] = ['#007DFF', '#35916D', '#C77A12', '#7A5CD6', '#13698E', '#CF4048', '#7C8390'];
  /**
   * v2.35 35.1 扁平星核偏亮描边色板（原型 .graph-core：
   * stroke = color-mix(in srgb, tone 45%, var(--graph-ink) 55%)，#E8EEFB 混合实算值）。
   * 与 toneCosmos 同序，仅星图外观使用；简洁外观画法不变。
   */
  static readonly toneEdgeCosmos: string[] =
    ['#A8CDFD', '#B4DCD2', '#E5CDAC', '#CCC4F6', '#AED5E8', '#EBBAC4', '#C5CBD8'];
  /** 35.1 扁平星核：实心核心 2vp 偏亮描边；选中 3vp 白描边；当前笔记 4vp 色调环。 */
  static readonly coreEdgeWidth: number = 2;
  static readonly coreSelectedWidth: number = 3;
  static readonly coreCurrentRingWidth: number = 4;
  /** 35.1 柔光：drop-shadow 等价的径向晕光，tone 70% 混合感，孤立节点降亮。 */
  static readonly coreGlowAlpha: number = 0.32;
  static readonly coreGlowAlphaOrphan: number = 0.14;
  static readonly coreGlowExtend: number = 7;
  /** 简洁外观：底 / 点阵 / 连线（muted 35%）/ 标题 / 标题描边（= bg_page/line/text_primary 同值）。 */
  static readonly plainBg: string = '#E9EDF2';
  static readonly plainGrid: string = '#E7E9ED';
  static readonly plainGridStep: number = 24;
  static readonly plainEdge: string = '#7C839059';
  static readonly plainEdgeWidth: number = 1.2;
  static readonly plainEdgeHotWidth: number = 2;
  static readonly plainLabel: string = '#202530';
  static readonly plainLabelStroke: string = '#FCFCFD';
  /** 查找命中描边（cb-warn dark / light）。 */
  static readonly matchStrokeCosmos: string = '#E2A54C';
  static readonly matchStrokePlain: string = '#C77A12';
  /** 选中 / 当前笔记描边（cosmos ink 2px；简洁外观 ink 2.5px）。 */
  static readonly focusStroke: string = '#E8EEFB';
  /** 简洁外观：孤儿描边（muted）/ 热边全彩 / 纸面底色。 */
  static readonly plainMuted: string = '#7C8390';
  static readonly plainEdgeHot: string = '#7C8390';
  static readonly plainPaper: string = '#FFFFFF';
  /** 画布标题字号（cosmos 12 / 简洁 11）与截断长度。 */
  static readonly labelFontCosmos: number = 12;
  static readonly labelFontPlain: number = 11;
  static readonly labelMaxChars: number = 14;
  /** 详情卡顶部让位（cosmos 宽屏 top:84px）；宽屏卡宽 34% 让位与最高占比。 */
  static readonly detailTop: number = 84;
  static readonly detailWRatio: number = 0.34;
  /**
   * v2.35 35.6 宽屏详情卡限高公式：画布高 − 顶栏 84vp − s16(64)×3.4
   * （原型 v4 .graph-inspector max-height:calc(100% - 84px - var(--s16) * 3.4)），
   * 保证卡片底边在缩放轨道之上、零重叠；v2.13 的 0.62 比例限高已停用删除。
   */
  static readonly detailWideBottomGap: number = Space.s16 * 3.4;
  /** 缩略图（.graph-minimap：150×100，右下角，单屏隐藏）；显示选项面板宽。 */
  static readonly minimapW: number = 150;
  static readonly minimapH: number = 100;
  static readonly optionW: number = 220;
  /** 查找框宽（宽屏顶栏内嵌 180；单屏整行）。 */
  static readonly searchW: number = 180;
  /** 浮动控件：圆形按钮 40 / 胶囊与输入高 36。 */
  static readonly floatBtn: number = 40;
  static readonly controlH: number = 36;
  /**
   * v2.35 35.7 左下「显示选项」胶囊：图标 20vp（原型 v4 svg 20×20），
   * 内距 padding: 0 s3 0 s2、图标与文字间距 s1；胶囊高仍 = floatBtn 40，面板几何让位公式不动。
   */
  static readonly toolsBtnIcon: number = 20;
  /** 星点半径与亮度范围（三稿 .graph-stage::before 星点观感）。 */
  static readonly starMinR: number = 0.3;
  static readonly starMaxR: number = 0.9;
  static readonly starMinA: number = 0.25;
  static readonly starMaxA: number = 0.9;
  /** 手势阈值：拖拽判定 8 / 双击间隔 300ms 与距离 24 / 命中放宽 6。 */
  static readonly dragSlop: number = 8;
  static readonly doubleTapMs: number = 300;
  static readonly doubleTapDist: number = 24;
  static readonly tapSlop: number = 6;
  /* ---- 13.13 入场 / 13.14 选中动效 / 13.15 生长回放（原型 graph-* keyframes 1:1）---- */
  /** 入场：节点弹入 0.75s cubic-bezier(.2,1.5,.4,1)，距中心每名次错开 34ms。 */
  static readonly introNodeDurMs: number = 750;
  static readonly introStaggerMs: number = 34;
  /** 入场：连线生长 0.9s ease-out，起始延迟 = max(两端节点延迟) + 120ms。 */
  static readonly introEdgeDurMs: number = 900;
  static readonly introEdgeExtraMs: number = 120;
  /** 入场：标题淡入 0.5s，延迟 = 节点延迟 + 300ms。 */
  static readonly introLabelDelayMs: number = 300;
  static readonly introLabelDurMs: number = 500;
  /** 选中：镜头飞行 0.56s（ease = 1-(1-k)³），目标缩放沿用 flyMin/flyMax（13.22）。 */
  static readonly flyDurMs: number = 560;
  /** 选中：热边流动虚线（dasharray = 路径长 × .03/.022，1.4s 线性循环位移 -.052）。 */
  static readonly flowPeriodMs: number = 1400;
  static readonly flowDashOn: number = 0.03;
  static readonly flowDashOff: number = 0.022;
  static readonly flowOffset: number = 0.052;
  static readonly flowWidthPlain: number = 2;
  static readonly flowWidthCosmos: number = 2.2;
  /** 简洁外观热边颜色（原型 --blue = #007DFF；Canvas 不能引用 $r 资源）。 */
  static readonly flowInkPlain: string = '#007DFF';
  /* ---- v2.35 35.5 链接方向（原型 .graph-edge.hot.out/.back/.both，v4 段）---- */
  /** 热边分类流统一周期 1.2s（原型 animation: graph-flow(-dot) 1.2s linear infinite）。 */
  static readonly dirFlowPeriodMs: number = 1200;
  /** 出链 / 双向（链接到）：实线流 2.4px，dasharray 路径长 × .05/.012，单循环位移 -.062。 */
  static readonly dirOutWidth: number = 2.4;
  static readonly dirOutDashOn: number = 0.05;
  static readonly dirOutDashOff: number = 0.012;
  static readonly dirOutOffset: number = 0.062;
  /** 反链（被引用）：点线流 2.6px、80% 不透明、圆头，dasharray 路径长 × .001/.03，位移 -.031。 */
  static readonly dirBackWidth: number = 2.6;
  static readonly dirBackDashOn: number = 0.001;
  static readonly dirBackDashOff: number = 0.03;
  static readonly dirBackOffset: number = 0.031;
  static readonly dirBackAlpha: number = 0.8;
  /**
   * 当前笔记脉冲环（graph-pulse：scale .85→1.7、opacity .8→0、2.4s ease-out）。
   * 2026-12-13 卡顿修复：由无限循环改为入场后限次播放 pulseLoopCount 轮，
   * 播完帧驱动自停，不再让全库视角 16ms 全量重绘永久占用主线程。
   */
  static readonly pulsePeriodMs: number = 2400;
  static readonly pulseScaleFrom: number = 0.85;
  static readonly pulseScaleTo: number = 1.7;
  static readonly pulseAlphaFrom: number = 0.8;
  /** 每次视图落地后当前笔记脉冲环播放轮数（3 轮 = 7.2s），结束后只保留静态白芯 + 色调环。 */
  static readonly pulseLoopCount: number = 3;
  /** 生长回放：每篇 170ms、边延迟加 60ms、完成角标 1800ms 后隐藏。 */
  static readonly replayStaggerMs: number = 170;
  static readonly replayEdgeExtraMs: number = 60;
  static readonly replayEndHoldMs: number = 1800;
  /** 帧驱动间隔（原型 requestAnimationFrame ~16ms 对齐）。 */
  static readonly animFrameMs: number = 16;
  /** 13.7 滚轮缩放：单次事件档数上限（防高分辨率滚轮一次跳太多档）。 */
  static readonly wheelStepMax: number = 3;
}
