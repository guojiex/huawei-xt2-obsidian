/**
 * PresentationLogic.ets —— v2.86 演示状态纯逻辑（零 @kit / UI / this）。
 *
 * 口径真源：docs/releases/v2.86/需求文档.md D2–D5、86.2 / 86.3 / 86.4。
 * 键盘映射、缩放起止、全局快捷键拦截表与演示期禁用目标清单集中在此，供 Index / 测试复用。
 */

export class PresentationLogic {
  /** 进入演示的字号下限（150%），上限沿用沉浸阅读 200%。 */
  static readonly START_ZOOM_MIN: number = 150;
  static readonly ZOOM_MIN: number = 50;
  static readonly ZOOM_MAX: number = 200;
  static readonly ZOOM_STEP: number = 25;
  /** 无 H2 提示时长（约 3 秒）。 */
  static readonly NO_HEADING_HINT_MS: number = 3000;

  /** SDK KeyCode 常量值（@ohos.multimodalInput.keyCode，逐项对照 d.ts）。 */
  static readonly KEY_SPACE: number = 2050;
  static readonly KEY_PAGE_UP: number = 2068;
  static readonly KEY_PAGE_DOWN: number = 2069;
  static readonly KEY_ESCAPE: number = 2070;
  static readonly KEY_MOVE_HOME: number = 2081;
  static readonly KEY_MOVE_END: number = 2082;
  static readonly KEY_F5: number = 2094;
  static readonly KEY_DPAD_UP: number = 2012;
  static readonly KEY_DPAD_DOWN: number = 2013;
  static readonly KEY_DPAD_LEFT: number = 2014;
  static readonly KEY_DPAD_RIGHT: number = 2015;

  /** 演示期必须拦截的全局快捷键动作（只放行缩放键；翻页键由专用导航表处理）。 */
  static readonly BLOCKED_SHORTCUT_ACTIONS: string[] = [
    'new-note', 'quick-switch', 'toggle-reference', 'toggle-sidebar',
    'focus-left', 'focus-right', 'open-settings', 'toggle-editing', 'immersive', 'shortcuts'
  ];

  /** 演示期必须失效的交互目标（D5 逐条对应；集中清单供源级测试核对）。 */
  static readonly BLOCKED_TARGETS: string[] = [
    'nav-dock-drag', 'split-handle-drag', 'appbar-more-menu', 'pane-more-menu',
    'global-shortcuts', 'wiki-link', 'vault-link', 'external-link',
    'image-viewer', 'task-checkbox', 'props-entry', 'callout-title',
    'math-entry', 'text-selection', 'selection-menu'
  ];

  /** 单键映射（演示中）：返回 next / prev / first / last / exit / zoom-* / enter / none。 */
  static keyAction(keyCode: number, shift: boolean = false, ctrl: boolean = false): string {
    if (keyCode === PresentationLogic.KEY_F5) {
      return 'enter';
    }
    if (keyCode === PresentationLogic.KEY_ESCAPE) {
      return 'exit';
    }
    if (ctrl) {
      if (keyCode === 2056) {
        return 'zoom-in';
      }
      if (keyCode === 2057) {
        return 'zoom-out';
      }
      if (keyCode === 2008 || keyCode === 7) {
        return 'zoom-reset';
      }
      return 'none';
    }
    if (keyCode === PresentationLogic.KEY_PAGE_DOWN || keyCode === PresentationLogic.KEY_DPAD_RIGHT ||
      keyCode === PresentationLogic.KEY_DPAD_DOWN) {
      return 'next';
    }
    if (keyCode === PresentationLogic.KEY_SPACE) {
      return shift ? 'prev' : 'next';
    }
    if (keyCode === PresentationLogic.KEY_PAGE_UP || keyCode === PresentationLogic.KEY_DPAD_LEFT ||
      keyCode === PresentationLogic.KEY_DPAD_UP) {
      return 'prev';
    }
    if (keyCode === PresentationLogic.KEY_MOVE_HOME) {
      return 'first';
    }
    if (keyCode === PresentationLogic.KEY_MOVE_END) {
      return 'last';
    }
    return 'none';
  }

  /** 全局快捷键拦截表：演示期间除缩放键动作外全部拦截（翻页/退出走 onKeyEvent 专用解析）。 */
  static shouldBlockShortcut(action: string, presentationActive: boolean): boolean {
    if (!presentationActive) {
      return false;
    }
    if (action === 'zoom-in' || action === 'zoom-out' || action === 'zoom-reset') {
      return false;
    }
    return PresentationLogic.BLOCKED_SHORTCUT_ACTIONS.indexOf(action) >= 0 || action.length > 0;
  }

  static blocksTarget(target: string): boolean {
    return PresentationLogic.BLOCKED_TARGETS.indexOf(target) >= 0;
  }

  /** 进入演示的起始字号：max(当前栏缩放, 150%)，限定 50%–200%。 */
  static startZoomPercent(currentPercent: number): number {
    const base: number = typeof currentPercent === 'number' && Number.isFinite(currentPercent)
      ? Math.round(currentPercent) : 100;
    return Math.max(PresentationLogic.ZOOM_MIN,
      Math.min(PresentationLogic.ZOOM_MAX, Math.max(base, PresentationLogic.START_ZOOM_MIN)));
  }

  static stepZoom(currentPercent: number, delta: number): number {
    const base: number = typeof currentPercent === 'number' && Number.isFinite(currentPercent)
      ? Math.round(currentPercent) : PresentationLogic.START_ZOOM_MIN;
    return Math.max(PresentationLogic.ZOOM_MIN,
      Math.min(PresentationLogic.ZOOM_MAX, base + delta));
  }

  /** 页码夹取（0-based）；空页保护。 */
  static clampPageIndex(index: number, pageCount: number): number {
    if (pageCount <= 0) {
      return 0;
    }
    if (!Number.isInteger(index) || index < 0) {
      return 0;
    }
    return Math.min(pageCount - 1, index);
  }

  /** PDF / 演示页面选择：只用于展示页码文本（1-based 显示）。 */
  static pageLabel(index: number, pageCount: number): string {
    const safeCount: number = pageCount > 0 ? pageCount : 1;
    const safeIndex: number = PresentationLogic.clampPageIndex(index, safeCount);
    return (safeIndex + 1).toString() + ' / ' + safeCount.toString();
  }
}
