import { redo } from '@codemirror/commands'
import { Prec } from '@codemirror/state'
import type { Extension } from '@codemirror/state'
import { keymap } from '@codemirror/view'
import type { EditorView, KeyBinding } from '@codemirror/view'

export interface MarkdownShortcutHooks {
  isEditable: () => boolean
  format: (kind: string) => void
  requestSave: () => void
}

/**
 * v2.68 BB-02：只在可编辑源码视图内消费快捷键。格式化/保存复用工具栏与桥接
 * 既有动作；重做显式覆盖各平台（Mod 在鸿蒙桌面宿主上映射 Ctrl）。
 */
export function createMarkdownShortcutBindings(hooks: MarkdownShortcutHooks): KeyBinding[] {
  const format = (kind: string) => (): boolean => {
    if (!hooks.isEditable()) {
      return false
    }
    hooks.format(kind)
    return true
  }
  return [
    { key: 'Mod-b', run: format('bold'), preventDefault: true },
    { key: 'Mod-i', run: format('italic'), preventDefault: true },
    { key: 'Mod-k', run: format('link'), preventDefault: true },
    {
      key: 'Mod-Shift-z',
      preventDefault: true,
      run: (target: EditorView): boolean => {
        if (!hooks.isEditable()) {
          return false
        }
        return redo(target)
      }
    },
    {
      key: 'Mod-s',
      preventDefault: true,
      run: (): boolean => {
        if (!hooks.isEditable()) {
          return false
        }
        hooks.requestSave()
        return true
      }
    }
  ]
}

export function createMarkdownShortcutExtension(hooks: MarkdownShortcutHooks): Extension {
  return Prec.high(keymap.of(createMarkdownShortcutBindings(hooks)))
}
