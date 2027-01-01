import assert from 'node:assert/strict'
import fs from 'node:fs'
import vm from 'node:vm'
import { createRequire } from 'node:module'
import { test } from 'node:test'

const repoRoot = new URL('../../', import.meta.url)
const read = (path) => fs.readFileSync(new URL(path, repoRoot), 'utf8')
const require = createRequire(new URL('web/mdeditor/package.json', repoRoot))
const { transformSync } = require('esbuild')

const modelSource = read('entry/src/main/ets/model/KeyboardShortcuts.ets')
const sheetSource = read('entry/src/main/ets/components/KeyboardShortcutsSheet.ets')
const indexSource = read('entry/src/main/ets/pages/Index.ets')
const settingsSource = read('entry/src/main/ets/components/SettingsView.ets')

function loadModel() {
  const code = transformSync(modelSource, { loader: 'ts', format: 'cjs' }).code
  const module = { exports: {} }
  vm.runInContext(code, vm.createContext({ module, exports: module.exports }))
  return module.exports
}

test('v2.68 速查模型按设计保留四组（v2.86 增演示入口与翻页说明后 21 行），只有未实现的朗读不标可试', () => {
  const model = loadModel()
  const groups = model.KEYBOARD_SHORTCUT_GROUPS
  assert.equal(JSON.stringify(groups.map((group) => group.title)),
    JSON.stringify(['文件与导航', '编辑', '阅读与朗读', '通用']))
  assert.equal(groups.reduce((total, group) => total + group.entries.length, 0), 21)
  const entries = groups.flatMap((group) => group.entries)
  assert.equal(JSON.stringify(entries.filter((entry) => !entry.available).map((entry) => entry.combo)),
    JSON.stringify(['Ctrl+Shift+U']))
  assert.equal(model.keyboardShortcutTryLabel(entries.find((entry) => entry.combo === 'Ctrl+Shift+U')), '')
  assert.equal(model.keyboardShortcutTryLabel(entries.find((entry) => entry.combo === 'Ctrl+K')), '可试')
})

test('v2.68 并列组合键与连续键帽正确拆分', () => {
  const { parseKeyboardShortcutCombo } = loadModel()
  assert.equal(JSON.stringify(parseKeyboardShortcutCombo('Ctrl+Shift+Enter')),
    JSON.stringify([['Ctrl', 'Shift', 'Enter']]))
  assert.equal(JSON.stringify(parseKeyboardShortcutCombo('Ctrl+1 / Ctrl+2')),
    JSON.stringify([['Ctrl', '1'], ['Ctrl', '2']]))
  assert.equal(JSON.stringify(parseKeyboardShortcutCombo('Ctrl+= / Ctrl+-')),
    JSON.stringify([['Ctrl', '='], ['Ctrl', '-']]))
})

test('v2.68 面板、设置入口与根键盘接线保持有界且复用保存和缩放路径', () => {
  for (const key of ['/', 'n', 'p', '\\\\', 'l', '1', '2', ',', 'e', '=', '-', '0']) {
    assert.ok(indexSource.includes(`.keyboardShortcut('${key}', [`), `missing root shortcut: ${key}`)
  }
  assert.match(indexSource, /KEYCODE_ENTER && ctrlPressed && shiftPressed/)
  assert.match(indexSource, /event\.getModifierKeyState !== undefined/)
  assert.match(indexSource, /this\.hasKeyboardShortcutBlocker\(!zoomAction\)/)
  assert.match(indexSource, /this\.previewBridgeForPane\(pane\)\.setPreviewZoomPercent\(next\)/)
  assert.equal((indexSource.match(/onSaveShortcut: \(\): void => \{ void this\.flush/g) || []).length, 2)
  assert.match(sheetSource, /\.defaultFocus\(true\)/)
  assert.match(sheetSource, /KeyboardShortcutTokens\.singleMaxHeightRatio/)
  assert.match(sheetSource, /KEYBOARD_SHORTCUT_GROUPS/)
  assert.match(sheetSource, /KEYCODE_ESCAPE/)
  assert.match(settingsSource, /onOpenKeyboardShortcuts/)
  assert.match(settingsSource, /连接外接键盘时可用；任意界面按 Ctrl \+ \/ 查看/)
})
