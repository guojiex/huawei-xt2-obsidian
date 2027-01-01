/**
 * v2.68 BB-02 外接键盘快捷键速查的纯数据模型。
 *
 * 文案 / 组合键顺序取 v2.66 原型 KBD_GROUPS（docs/prototype/v2/index.html）。
 * `available` 是本机原生是否已接入该动作；原型标「可试」的行不等同于原生已实现
 * （朗读仍归 BB-05），面板只给真正可用的行显示「可试」胶囊。
 */
export interface KeyboardShortcutEntry {
  action: string;
  combo: string;
  available: boolean;
}

export interface KeyboardShortcutGroup {
  title: string;
  entries: KeyboardShortcutEntry[];
}

export interface KeyboardShortcutCap {
  label: string;
}

/** 四组共 19 行；顺序与设计稿 KBD_GROUPS 一致。 */
export const KEYBOARD_SHORTCUT_GROUPS: KeyboardShortcutGroup[] = [
  {
    title: '文件与导航',
    entries: [
      { action: '新建笔记', combo: 'Ctrl+N', available: true },
      { action: '快切与搜索', combo: 'Ctrl+P', available: true },
      { action: '开关双栏', combo: 'Ctrl+\\', available: true },
      { action: '收起 / 展开目录栏', combo: 'Ctrl+Shift+L', available: true },
      { action: '在左右栏之间切换', combo: 'Ctrl+1 / Ctrl+2', available: true },
      { action: '打开设置', combo: 'Ctrl+,', available: true }
    ]
  },
  {
    title: '编辑',
    entries: [
      { action: '编辑 / 预览切换', combo: 'Ctrl+E', available: true },
      { action: '加粗', combo: 'Ctrl+B', available: true },
      { action: '斜体', combo: 'Ctrl+I', available: true },
      { action: '插入链接', combo: 'Ctrl+K', available: true },
      { action: '撤销', combo: 'Ctrl+Z', available: true },
      { action: '重做', combo: 'Ctrl+Shift+Z', available: true },
      { action: '立即保存（另有自动保存）', combo: 'Ctrl+S', available: true }
    ]
  },
  {
    title: '阅读与朗读',
    entries: [
      { action: '沉浸阅读', combo: 'Ctrl+Shift+Enter', available: true },
      // v2.86：演示入口与翻页键说明（XT2 外接键盘 F5 / 翻页笔实测待用户验收）。
      { action: '演示', combo: 'F5', available: true },
      { action: '演示中翻页 / 结束', combo: 'PageUp / PageDown / Esc', available: true },
      { action: '朗读 / 暂停', combo: 'Ctrl+Shift+U', available: false },
      { action: '正文放大 / 缩小', combo: 'Ctrl+= / Ctrl+-', available: true },
      { action: '正文恢复 100%', combo: 'Ctrl+0', available: true }
    ]
  },
  {
    title: '通用',
    entries: [
      { action: '查看快捷键', combo: 'Ctrl+/', available: true },
      { action: '关闭弹窗、退出沉浸或专注', combo: 'Esc', available: true }
    ]
  }
];

/** 把 `Ctrl+1 / Ctrl+2` 这类组合拆成多套并列键帽；每套是一串按序显示的键帽。 */
export function parseKeyboardShortcutCombo(combo: string): string[][] {
  let combos: string[][] = [];
  const alternatives: string[] = combo.split(' / ');
  for (let i: number = 0; i < alternatives.length; i++) {
    combos.push(alternatives[i].split('+'));
  }
  return combos;
}

/** 单条可试胶囊的显示文案；不可用动作不出胶囊（不伪装能力）。 */
export function keyboardShortcutTryLabel(entry: KeyboardShortcutEntry): string {
  return entry.available ? '可试' : '';
}
