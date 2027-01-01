/**
 * Icons.ets —— 统一图标（v2.6 起整包渲染官方 HarmonyOS Symbol）
 *
 * ✅ v2.6（2026-11-23）：`Icon()` 默认渲染 `SymbolGlyph`（官方 sys.symbol 资源），
 * 45 个图标名 → 官方 id 的映射逐一核自本机 SDK `sysResource.js` symbol 段
 * （[api_notes J-2](../../../docs/harmonyos/api_notes.md)，4042 个 symbol）。
 * ⚠️ id 禁止凭记忆新增（AGENTS 硬约束 18）：新图标必须先在名单内核实再进 `SYMBOLS`。
 * ⚠️ 真机渲染风险（api_notes J-2）：名单内 ≠ 设备能渲染，XT2 逐图标目检归用户；
 * 渲染缺失的图标从 `SYMBOLS` 摘除即回落自绘兜底分支。
 *
 * 自绘 `P_*` / `pathOf` / `scalePath` 保留：① `SYMBOLS` 未覆盖的名字的兜底渲染；
 * ② 桌面快捷方式 SVG 等字形真源（test_launch_shortcut 源级锁定）；③ XT2 回退通道。
 *
 * ⚠️ 为什么不用 `Shape().viewPort()` 缩放（实测踩坑）：
 * 模拟器实测 viewPort 不缩放子 Path，图标被渲染成几个像素的点（2026-10-18）。
 *
 * ⚠️ 为什么缩放系数要乘 `vp2px(1)`：`Path.commands` 的坐标单位是 **px**，
 * 而 `.width(size)` 的 size 是 **vp**。直接按 24→size 缩放的话，图标只会占容器的一小部分
 * （实测在 460dpi 屏上只有 35% 大小，看起来像个点）。所以系数 = `vp2px(size) / 24`。
 *
 * 路径不用椭圆弧命令（a/A）：其中包含 0/1 flag，整体缩放会破坏语义；直线命令与三次贝塞尔
 * （C）的数字全是坐标，可由 `scalePath` 安全缩放。新增圆角图标用 C 控制点逼近，勿直接用弧命令。
 */

/**
 * 图标路径（24 viewBox，只用直线命令）。
 * 坐标来源：历史设计稿 `4b1fa3d^:docs/prototype/index.html` 的内联 SVG（弧线图标已改写为折线）；当前视觉基线见 `docs/prototype/v2/index.html`。
 */
const P_MENU: string = 'M4 7h16M4 12h16M4 17h16';
const P_CLOSE: string = 'M6 6L18 18M18 6L6 18';
const P_BACK: string = 'M15 5l-7 7 7 7';
const P_CHEVRON_DOWN: string = 'M6 9.5l6 6 6-6';
const P_CHEVRON_UP: string = 'M6 14.5l6-6 6 6';
const P_CHEVRON_RIGHT: string = 'M9 5l7 7-7 7';
// 搜索（放大镜）：圆环用折线近似，遵守本文件不使用弧线的约定
const P_SEARCH: string = 'M10.8 4.3L13.29 4.79L15.39 6.21L16.81 8.31L17.3 10.8L16.81 13.29L15.39 15.39L13.29 16.81L10.8 17.3L8.31 16.81L6.21 15.39L4.79 13.29L4.3 10.8L4.79 8.31L6.21 6.21L8.31 4.79Z M16 16L20.5 20.5';
const P_COLLAPSE: string = 'M11 5l-5 7 5 7M18 5l-5 7 5 7';
const P_FOLDER: string = 'M3 6h6l2 2h10v11H3z';
// 对勾（v2 vault-menu 选中库的尾部标记：`m5 12 4 4 10-10`）
const P_CHECK: string = 'M5 12L9 16L19 6';
const P_DOC: string = 'M7 3h6l4 4v14H7zM13 3v7h4';
// 文件树笔记（按 v2 icons.note 绘制；圆角用三次贝塞尔代替椭圆弧，缩放参数无 flag 歧义）。
const P_NOTE: string = 'M14 3H6C4.9 3 4 3.9 4 5V19C4 20.1 4.9 21 6 21H18C19.1 21 20 20.1 20 19V9ZM14 3V9H20M8 13H16M8 17H13';
// 复制为新笔记（v2.115）：两层错位方框（原型 24 viewBox 双矩形改为同构直线路径）；未在 SYMBOLS 核实，走自绘兜底。
const P_COPY_NOTE: string = 'M8 8h12v12H8zM4 16V4h12';
/** v2.114 遮住加粗与高亮：自绘「闭眼」路径，不凭记忆新增 sys.symbol id。 */
const P_READING_COVER: string = 'M3 3L21 21M9.5 5.3C10.3 5.1 11.1 5 12 5C17 5 21 12 21 12C21 12 20 13.8 18.4 15.5M6.2 6.8C4.3 8.1 3 12 3 12C3 12 7 19 12 19C13 19 14 18.7 15 18.2M10.4 10.4A2.2 2.2 0 0 0 13.6 13.6';
/** v2.79 随手记：笔 + 底线（原型 #captureEntry / #mobileCapture 同形），不凭记忆新增 sys.symbol id。 */
const P_CAPTURE: string = 'M4 20h4L19 9l-4-4L4 16zM14 20h6';
/** v2.86 演示：屏幕 + 播放三角（自绘兜底，不凭记忆新增 sys.symbol id）。 */
const P_PRESENTATION: string = 'M4 5h16v11H4zM10 19h4M9 21h6M10 8l5 3l-5 3z';
/** v2.76 继续写入口：笔 + 内部斜线（原型 #continueEntry 同形），自绘兜底不编造 sys.symbol id。 */
const P_CONTINUE_WRITE: string = 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4';
/** v2.76 稍后再看菜单项：书签（原型 #mobileLater 同形），自绘兜底不编造 sys.symbol id。 */
const P_LATER: string = 'M6 4h12v17l-6-4-6 4z';
const P_PLUS: string = 'M12 5v14M5 12h14';
// 缩小（v2.13 知识图谱缩放按钮）：与 P_PLUS 同字重的一条横线
const P_MINUS: string = 'M5 12h14';
const P_RENAME: string = 'M4 20h4L19 9l-4-4L4 16zM14 6l4 4';
const P_MOVE: string = 'M4 12h16M9 7l-5 5 5 5M15 7l5 5-5 5';
const P_TRASH: string = 'M4 7h16M10 4h4M6 7l1 14h10l1-14M10 11v6M14 11v6';
const P_RESTORE: string = 'M9 5L4 10L9 15M4 10H13L17 12L20 16V19';
const P_ARCHIVE: string = 'M3 5h18v4H3zM5 9v10h14V9M9 13h6';
const P_UNDO: string = 'M9 7L4 12L9 17M4 12H14C17.314 12 20 14.686 20 18C20 20.209 18.209 22 16 22H12';
const P_REDO: string = 'M15 7L20 12L15 17M20 12H10C6.686 12 4 14.686 4 18C4 20.209 5.791 22 8 22H12';
// 同步（sync，2026-11-15 用户拍板改用业界标准图标）：Google Material Design 经典 24dp `sync`
// （material-design-icons @material-icons/svg，Apache 2.0）双弧 + 实心三角箭头，是 fills 型图标。
// 原版两处 A 圆弧已按 scalePath 约束改写为三次贝塞尔；小数一律带前导 0，避免 "-.25" 被拆坏。
// 设计稿 v2 三处 svg 与此处为同一路径（加 icon-filled 类按填充渲染）。
const P_SYNC: string =
  'M12 4V1L8 5l4 4V6c3.31 0 6 2.69 6 6c0 1.01-0.25 1.97-0.7 2.8l1.46 1.46C19.57 14.99 20 13.51 20 12c0-4.42-3.58-8-8-8zm0 14c-3.31 0-6-2.69-6-6c0-1.01 0.25-1.97 0.7-2.8L5.24 7.74C4.43 9.01 4 10.49 4 12c0 4.42 3.58 8 8 8v3l4-4l-4-4v3z';
// 设置（sliders）：三条等长横线 + 三个圆形滑钮（对齐 v2 settingsBtn：knob 用三段三次贝塞尔画圆，避免 A 命令 flag 被 scalePath 缩放）
const P_SETTINGS: string = 'M4 6h3M11 6h9M9 4C10.1 4 11 4.9 11 6C11 7.1 10.1 8 9 8C7.9 8 7 7.1 7 6C7 4.9 7.9 4 9 4'
  + 'M4 12h9M17 12h3M15 10C16.1 10 17 10.9 17 12C17 13.1 16.1 14 15 14C13.9 14 13 13.1 13 12C13 10.9 13.9 10 15 10'
  + 'M4 18h3M11 18h9M9 16C10.1 16 11 16.9 11 18C11 19.1 10.1 20 9 20C7.9 20 7 19.1 7 18C7 16.9 7.9 16 9 16';
const P_MESSAGE: string = 'M4 4h16v12H9l-5 4zM8 8h8M8 12h5';
const P_SHARE: string = 'M14 4L22 12L14 20L14 15L11 15L8 16L5 18L2 21L3 15L5 12L8 10L11 9L14 9Z';
const P_IMAGE: string = 'M3 4h18v16H3zM4 17l5-5 4 4 3-3 4 4';
const P_TASK: string = 'M3 5h6v6H3zM4.5 8l1.5 1.5L10 5.5M13 8h8M13 16h8M3 16h6';
const P_MORE: string = 'M12 5v.01M12 12v.01M12 19v.01';
// 拖拽手柄（v2.39）：2 列 × 3 行六点栅格，零长线段 + Round 线帽画圆点（同 P_MORE 画法）
const P_DRAG_HANDLE: string = 'M9 6v.01M15 6v.01M9 12v.01M15 12v.01M9 18v.01M15 18v.01';
// 排序（v1.49）：三条递减横线 + 右侧下箭头（纯直线命令，无弧线）
const P_SORT: string = 'M4 6h11M4 12h8M4 18h5M18 4v13M14 13l4 4 4-4';
// 置顶图钉（v1.50）：斜 45° 图钉——菱形钉头 + 针（纯直线命令，无弧线）
const P_PIN: string = 'M16 3l5 5-5 5-5-5 5-5M14 11l-9 9';
// 取消置顶（v2.3）：同款斜 45° 图钉 + 贯穿钉头的斜杠（纯直线命令，无弧线）
const P_PIN_OFF: string = 'M16 3l5 5-5 5-5-5 5-5M14 11l-9 9M9 3L21 15';
// 星标（v1.97 收藏）：Google Material Design 24dp 五角星（material-design-icons
// @material-icons/svg，Apache 2.0），纯直线命令可整表缩放。
// 'star' 描边（未收藏）/ 'starFilled' 填充（已收藏，进 FILLED_ICONS）。
// ⚠️ 小数必须带前导 0（-0.61，不能写 -.61）：scalePath 正则要求小数点前有数字，
// 缺前导零时只缩放尾数，路径被拆坏 → 星标整颗不渲染（2026-11-21 用户真机反馈菜单无图标）。
const P_STAR: string = 'M12 17.27L18.18 21l-1.64-7.03L22 9.24l-7.19-0.61L12 2 9.19 8.63 2 9.24l5.46 4.73L5.82 21z';
const P_SWAP: string = 'M4 8h15M15 4l4 4-4 4M20 16H5M9 12l-4 4 4 4';
const P_LINK: string = 'M10 14C11.55 15.55 14.05 15.55 15.6 14L18.7 10.9C20.25 9.35 20.25 6.85 18.7 5.3C17.15 3.75 14.65 3.75 13.1 5.3L12.1 6.3'
  + 'M14 10C12.45 8.45 9.95 8.45 8.4 10L5.3 13.1C3.75 14.65 3.75 17.15 5.3 18.7C6.85 20.25 9.35 20.25 10.9 18.7L11.9 17.7';
const P_FOLLOW: string = 'M7 4v16M17 4v16M4 9l3-3 3 3M14 15l3 3 3-3';
// 双栏（对齐 v2 showRef）：圆角外框（rx=3，四角用三次贝塞尔逼近）+ 中央分隔线，避免 A 命令 flag 被 scalePath 缩放
const P_COLUMNS: string = 'M6 4H18C19.66 4 21 5.34 21 7V17C21 18.66 19.66 20 18 20H6C4.34 20 3 18.66 3 17V7C3 5.34 4.34 4 6 4M12 4v16';
// 文件行尾「在另一栏打开」（v2 icons.columns）：外框相同，分隔线按原型落在 x=11
const P_FILE_REFERENCE: string = 'M6 4H18C19.66 4 21 5.34 21 7V17C21 18.66 19.66 20 18 20H6C4.34 20 3 18.66 3 17V7C3 5.34 4.34 4 6 4M11 4v16';
const P_FOCUS: string = 'M8 3H3v5M16 3h5v5M3 16v5h5M21 16v5h-5';
const P_EXIT_FOCUS: string = 'M3 8H8V3M16 3v5h5M3 16h5v5M16 21v-5h5';
const P_SIMPLE_MODE: string = 'M4 6h16M4 12h11M4 18h16';
const P_PROFESSIONAL_MODE: string = 'M4 4h16v16H4zM8 9l3 3-3 3M13 15h3';
// 完成编辑（v1.30 30.4，原型 simpleDone）：键盘形外框（rx=2 用贝塞尔逼近）+ 三个按键点 + 空格键 + 收起箭头
const P_KEYBOARD_DONE: string = 'M5 4H19C20.1 4 21 4.9 21 6V13C21 14.1 20.1 15 19 15H5C3.9 15 3 14.1 3 13V6C3 4.9 3.9 4 5 4' +
  'M7 8h.01M11 8h.01M15 8h.01M7 11h10M9 19L12 21L15 19';

/** 徽章（奖牌）：圆用四段三次贝塞尔近似 + 两条缎带直线（无弧线 flag，可整表缩放）。 */
const P_MEDAL: string = 'M17 10C17 12.76 14.76 15 12 15C9.24 15 7 12.76 7 10C7 7.24 9.24 5 12 5C14.76 5 17 7.24 17 10' +
  'M9.5 14.6L7.5 21L12 18.6L16.5 21L14.5 14.6';

/**
 * 火焰（v1.58 写作统计）：设计稿 .streak-flame / .stats-badge-head 的实心轮廓改写为
 * 绝对三次贝塞尔（C），坐标全部带前导数字，避免 scalePath 把 "-.3" 这类小数拆坏；
 * 不含椭圆弧 flag，可整表缩放。Icon 统一按线稿描边渲染。
 */
const P_FLAME: string = 'M12 21C8.1 21 5 18.2 5 14.4C5 11.4 7 9.3 8.6 7.6C9 9.1 9.9 10.2 11 10.8'
  + 'C11 7 12.8 4.6 15 3C14.7 5.6 15.8 7.4 17.2 9C18.3 10.3 19 11.9 19 13.8'
  + 'C19 18 15.9 21 12 21Z';

/** 屏保 / 台历（v1.65）：显示器外框 + 星芒 + 底座，纯直线命令可整表缩放。 */
const P_SCREEN_SAVER: string = 'M3 4h18v14H3zM9 21h6M12 18v3M12 7v6M9 10h6';

/**
 * 相机（v2.14 拍照插入）：机身取景框 + 菱形镜头，纯直线命令可整表缩放。
 */
const P_CAMERA: string = 'M2 7h3l2-3h10l2 3h3v12H2zM12 9l3 3-3 3-3-3z';

/**
 * 播放三角（v2.13 生长回放）：实心三角指向右，Symbol 摘除即回落。
 */
const P_REPLAY: string = 'M8 5v14l11-7z';

/**
 * 文字识别（v2.23 图片工具箱）：取景框四角 + 两行文字，
 * 兜底对应 sys.symbol.character_viewfinder（取景框 +「字」）。
 */
const P_OCR: string = 'M8 3H3v5M16 3h5v5M3 16v5h5M21 16v5h-5M9 11h6M9 15h4';

/**
 * 画质增强（v2.23 图片工具箱）：斜置魔法棒 + 两个十字星芒 + 菱形星，
 * 兜底对应 sys.symbol.wand_and_stars（魔法棒 + 星）。
 */
const P_ENHANCE: string =
  'M4 20L13 11M16.5 3.5v4M14.5 5.5h4M20 11.5v3M18.5 13h3M9 2l0.9 2.1L12 5l-2.1 0.9L9 8l-0.9-2.1L6 5l2.1-0.9Z';

/**
 * 沉浸阅读主题切换（v2.34 34.4）：月牙（Feather moon 同款 24 viewBox 路径），
 * 自绘兜底，未在 SYMBOLS 登记 sys.symbol（硬约束 18：未核实不编造资源 id）。
 */
const P_THEME: string = 'M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z';

/**
 * v2.92 92.4：库管理云入口的云朵（原型 24 viewBox 路径，弧线已等价换算为三次曲线；
 * scalePath 会缩放数字但不识别弧线 flag，故自绘兜底不使用 A 命令）。
 */
const P_CLOUD: string =
  'M6.5 18 C 4.10 17.99 2.13 16.10 2.03 13.70 C 1.92 11.30 3.71 9.25 6.10 9.02 ' +
  'C 7.21 6.01 10.24 4.14 13.43 4.49 C 16.62 4.84 19.16 7.32 19.60 10.50 ' +
  'C 21.13 11.20 22.07 12.78 21.93 14.46 C 21.80 16.14 20.63 17.56 19.00 18.00 Z';

/** 名字 → 路径；未知名字返回空串（画不出东西，但不会崩） */
function pathOf(name: string): string {
  if (name === 'menu') {
    return P_MENU;
  } else if (name === 'close') {
    return P_CLOSE;
  } else if (name === 'back') {
    return P_BACK;
  } else if (name === 'chevronDown') {
    return P_CHEVRON_DOWN;
  } else if (name === 'chevronUp') {
    return P_CHEVRON_UP;
  } else if (name === 'chevronRight') {
    return P_CHEVRON_RIGHT;
  } else if (name === 'search') {
    return P_SEARCH;
  } else if (name === 'collapse') {
    return P_COLLAPSE;
  } else if (name === 'folder') {
    return P_FOLDER;
  } else if (name === 'check') {
    return P_CHECK;
  } else if (name === 'doc') {
    return P_DOC;
  } else if (name === 'note') {
    return P_NOTE;
  } else if (name === 'copyNote') {
    return P_COPY_NOTE;
  } else if (name === 'readingCover') {
    return P_READING_COVER;
  } else if (name === 'capture') {
    return P_CAPTURE;
  } else if (name === 'presentation') {
    return P_PRESENTATION;
  } else if (name === 'continueWrite') {
    return P_CONTINUE_WRITE;
  } else if (name === 'later') {
    return P_LATER;
  } else if (name === 'plus') {
    return P_PLUS;
  } else if (name === 'minus') {
    return P_MINUS;
  } else if (name === 'rename') {
    return P_RENAME;
  } else if (name === 'move') {
    return P_MOVE;
  } else if (name === 'trash') {
    return P_TRASH;
  } else if (name === 'restore') {
    return P_RESTORE;
  } else if (name === 'archive') {
    return P_ARCHIVE;
  } else if (name === 'undo') {
    return P_UNDO;
  } else if (name === 'redo') {
    return P_REDO;
  } else if (name === 'sync') {
    return P_SYNC;
  } else if (name === 'settings') {
    return P_SETTINGS;
  } else if (name === 'message') {
    return P_MESSAGE;
  } else if (name === 'share') {
    return P_SHARE;
  } else if (name === 'image') {
    return P_IMAGE;
  } else if (name === 'task') {
    return P_TASK;
  } else if (name === 'more') {
    return P_MORE;
  } else if (name === 'sort') {
    return P_SORT;
  } else if (name === 'pin') {
    return P_PIN;
  } else if (name === 'pinOff') {
    return P_PIN_OFF;
  } else if (name === 'star') {
    return P_STAR;
  } else if (name === 'starFilled') {
    return P_STAR;
  } else if (name === 'swap') {
    return P_SWAP;
  } else if (name === 'link') {
    return P_LINK;
  } else if (name === 'follow') {
    return P_FOLLOW;
  } else if (name === 'columns') {
    return P_COLUMNS;
  } else if (name === 'fileReference') {
    return P_FILE_REFERENCE;
  } else if (name === 'focus') {
    return P_FOCUS;
  } else if (name === 'exitFocus') {
    return P_EXIT_FOCUS;
  } else if (name === 'simpleMode') {
    return P_SIMPLE_MODE;
  } else if (name === 'professionalMode') {
    return P_PROFESSIONAL_MODE;
  } else if (name === 'keyboardDone') {
    return P_KEYBOARD_DONE;
  } else if (name === 'medal') {
    return P_MEDAL;
  } else if (name === 'flame') {
    return P_FLAME;
  } else if (name === 'screenSaver') {
    return P_SCREEN_SAVER;
  } else if (name === 'camera') {
    return P_CAMERA;
  } else if (name === 'replay') {
    return P_REPLAY;
  } else if (name === 'ocr') {
    return P_OCR;
  } else if (name === 'enhance') {
    return P_ENHANCE;
  } else if (name === 'theme') {
    return P_THEME;
  } else if (name === 'cloud') {
    return P_CLOUD;
  } else if (name === 'dragHandle') {
    return P_DRAG_HANDLE;
  }
  return '';
}

/**
 * 把 24 viewBox 的路径按目标尺寸等比缩放（每个数字 × k）。
 * 仅对「纯直线命令」路径成立 —— 弧线命令的 flag 位（0/1）不能被缩放。
 */
function scalePath(cmd: string, k: number): string {
  const re: RegExp = new RegExp('-?[0-9]+(?:\\.[0-9]+)?', 'g');
  const replaced: string = cmd.replace(re, (m: string): string => {
    const v: number = parseFloat(m) * k;
    return (Math.round(v * 100) / 100).toString();
  });
  return replaced;
}

/**
 * 取缩放后的图标 Path commands（内联渲染用）。
 * ⚠️ 全局 @Builder 按值实参会首帧固化（api_notes L-7 / Z2）：随状态变化的颜色
 * 不能作为 Icon(color) 实参传递，调用方必须内联 Path 并把 .stroke() 直接绑到状态变量，
 * 才能走局部更新（FileTreeView 树行图标，2026-11-15）。
 * v2.6 起树行图标内联渲染已换 SymbolGlyph（symbolGlyphOf），本函数保留给自绘兜底。
 */
export function iconCommands(name: string, size: number): string {
  return scalePath(pathOf(name), vp2px(size) / 24);
}

/**
 * 官方 Symbol id 映射（v2.6 · 2.6.1 需求文档 §3 映射表）。
 * 45 个 id 逐一核自本机 SDK `sysResource.js` symbol 段（api_notes J-2，2026-11-22）。
 * ⚠️ 禁止凭记忆新增 id（硬约束 18）；△ 置信项以 XT2 目检为准，形态不符换备选或摘除回落自绘。
 */
const SYMBOLS: Record<string, Resource> = {
  'menu': $r('sys.symbol.line_3_horizontal'),
  'close': $r('sys.symbol.xmark'),
  'back': $r('sys.symbol.chevron_left'),
  'chevronDown': $r('sys.symbol.chevron_down'),
  'chevronUp': $r('sys.symbol.chevron_up'),
  'chevronRight': $r('sys.symbol.chevron_forward'),
  'search': $r('sys.symbol.magnifyingglass'),
  'collapse': $r('sys.symbol.chevron_left_2'),
  'folder': $r('sys.symbol.folder'),
  'check': $r('sys.symbol.checkmark'),
  'doc': $r('sys.symbol.doc'),
  'note': $r('sys.symbol.doc_text'),
  'plus': $r('sys.symbol.plus'),
  // 2026-12-09 修复：SYMBOLS 表历史遗漏 minus（v2.13 起 ZoomOutBtn 直连 SymbolGlyph 渲染空白）。
  // id 125831484 已核自本机 SDK sysResource.js symbol 段（J-2 流程），与 plus(125831481) 相邻。
  'minus': $r('sys.symbol.minus'),
  'rename': $r('sys.symbol.square_and_pencil'),
  'move': $r('sys.symbol.move'),
  'trash': $r('sys.symbol.trash'),
  'restore': $r('sys.symbol.restore_all_items'),
  'archive': $r('sys.symbol.archivebox'),
  'undo': $r('sys.symbol.arrow_counterclockwise'),
  'redo': $r('sys.symbol.arrow_clockwise'),
  'sync': $r('sys.symbol.arrow_2_circlepath'),
  'settings': $r('sys.symbol.slider_horizontal_2'),
  'message': $r('sys.symbol.message'),
  'share': $r('sys.symbol.share'),
  'image': $r('sys.symbol.picture'),
  'task': $r('sys.symbol.checkmark_square'),
  'more': $r('sys.symbol.ellipsis_circle'),
  'sort': $r('sys.symbol.sort'),
  'pin': $r('sys.symbol.pin'),
  'pinOff': $r('sys.symbol.pin_slash'),
  'star': $r('sys.symbol.star'),
  'starFilled': $r('sys.symbol.star_fill'),
  'swap': $r('sys.symbol.swap'),
  'link': $r('sys.symbol.link'),
  'follow': $r('sys.symbol.text_arrow_up_and_down'),
  'columns': $r('sys.symbol.rectangle_split_2x1'),
  // 2026-11-24 用户目检：原 uiwindow_split_1x2 是「窗口 + 横线 + 竖线」三格，
  // 20vp 树行行尾挤成一团；换成只有一条竖线的 rectangle_split_2x1（与 columns 同字形，
  // 但两个名字各自表达动作/状态，便于日后单边调整）。
  'fileReference': $r('sys.symbol.rectangle_split_2x1'),
  // 2026-11-25 用户目检：四角外箭头（arrow_up_left_and_arrow_down_right）仍被读怪，
  // 用户从已核实候选名单选定标准全屏四角框 full_screen（形态待 XT2 目检）。
  'focus': $r('sys.symbol.full_screen'),
  'exitFocus': $r('sys.symbol.fullscreen'),
  'simpleMode': $r('sys.symbol.text_alignleft'),
  'professionalMode': $r('sys.symbol.code'),
  'keyboardDone': $r('sys.symbol.keyboard_chevron_compact_up'),
  'medal': $r('sys.symbol.medal'),
  'flame': $r('sys.symbol.flame'),
  'screenSaver': $r('sys.symbol.display'),
  // v2.14 14.6「拍照」：id 125832421 已核自本机 SDK sysResource.js symbol 段（J-2 流程）。
  'camera': $r('sys.symbol.camera'),
  // v2.13 13.15「生长回放」：id 125831825 已核自本机 SDK sysResource.js symbol 段（J-2 流程）。
  'replay': $r('sys.symbol.play'),
  // v2.23 图片工具箱（2026-12-06 验收反馈轮）：id 125831630 已核自本机 SDK sysResource.js
  // symbol 段（J-2 流程）；取景框 +「字」= 提取文字（文字识别），形态待 XT2 目检。
  'ocr': $r('sys.symbol.character_viewfinder'),
  // v2.23 图片工具箱（2026-12-06 验收反馈轮）：id 125831700 已核自本机 SDK sysResource.js
  // symbol 段（J-2 流程）；魔法棒 + 星 = 增强清晰度（AI 画质增强），形态待 XT2 目检。
  'enhance': $r('sys.symbol.wand_and_stars')
};

/** 名字是否已映射官方 Symbol（未映射走自绘兜底）。 */
function symbolMapped(name: string): boolean {
  return SYMBOLS[name] !== undefined;
}

/**
 * 名字 → 官方 Symbol 资源（内联渲染用）。
 * ⚠️ 仅与「字面量图标名」搭配：未映射的名字返回 undefined 的 Resource，
 * SymbolGlyph 渲染行为未定义——动态名先过 symbolMapped()。
 * 颜色由调用方 `.fontColor([状态表达式])` 直接绑状态（api_notes L-7 / Z2）。
 */
export function symbolGlyphOf(name: string): Resource {
  return SYMBOLS[name];
}

/**
 * 图标渲染（v2.6：默认官方 SymbolGlyph；未映射名字回落自绘 Path）。
 * @param name 图标名（见 SYMBOLS / P_* 常量）
 * @param size 边长（vp）。**触控热区由外层容器负责 ≥48**（Size.touch）
 * @param color 颜色，传 `$r('app.color.text_secondary')` 等 token
 * @param strokeWidth 自绘兜底的线宽（官方 Symbol 无描边粗细概念，忽略）
 */
const FILLED_ICONS: string[] = ['sync', 'starFilled'];

@Builder
export function Icon(name: string, size: number, color: ResourceColor, strokeWidth: number = 2) {
  if (symbolMapped(name)) {
    SymbolGlyph(symbolGlyphOf(name))
      .fontSize(size)
      .fontColor([color])
  } else if (FILLED_ICONS.indexOf(name) >= 0) {
    Path({ commands: scalePath(pathOf(name), vp2px(size) / 24) })
      .width(size)
      .height(size)
      .fill(color)
      .strokeWidth(0)
  } else {
    Path({ commands: scalePath(pathOf(name), vp2px(size) / 24) })
      .width(size)
      .height(size)
      .fillOpacity(0)
      .stroke(color)
      .strokeWidth(strokeWidth)
      .strokeLineCap(LineCapStyle.Round)
      .strokeLineJoin(LineJoinStyle.Round)
  }
}
