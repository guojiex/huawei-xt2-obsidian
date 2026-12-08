// v2.34 系统栏控制器纯逻辑单测（34.1/34.4/34.6）：esbuild + vm，fake port 记录 IPC，
// 不依赖 @kit.ArkUI。覆盖：显隐档映射、引用计数成对调用、嵌套退出顺序、重复 exit no-op、
// 外观去重、port 失败降级不抛且账本不变、restoreAll 兜底、无 port 安全空转。
import assert from 'node:assert/strict'
import fs from 'node:fs'
import test from 'node:test'
import { createRequire } from 'node:module'
import vm from 'node:vm'
import { readSourceFile } from './lib/source.mjs'

const root = new URL('../../', import.meta.url)
const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url))
const { transformSync } = require('esbuild')

const source = readSourceFile(new URL('entry/src/main/ets/model/SystemBarController.ets', root))
assert.ok(!/^\s*import\s+.*@kit\./m.test(source), 'SystemBarController 必须零 kit import 才能进 vm 单测')
const code = transformSync(
  `${source}\nmodule.exports = { SystemBarController, SystemBarColors };`,
  { loader: 'ts', format: 'cjs' }
).code
const context = vm.createContext({ module: { exports: {} } })
vm.runInContext(code, context)
const { SystemBarController, SystemBarColors } = context.module.exports

function fakePort() {
  const calls = []
  const failures = { enable: false, props: false }
  const port = {
    calls,
    failures,
    setBarEnable(names) {
      calls.push(['enable', names.slice()])
      return failures.enable ? Promise.reject(new Error('multiwindow')) : Promise.resolve()
    },
    setBarProperties(appearance) {
      calls.push(['props', appearance.contentStyle, appearance.statusBarColor])
      return failures.props ? Promise.reject(new Error('multiwindow')) : Promise.resolve()
    }
  }
  return port
}

const defaultAppearance = { contentStyle: 'default', statusBarColor: SystemBarColors.transparent }
const lightAppearance = { contentStyle: 'light', statusBarColor: SystemBarColors.transparent }

function freshController() {
  SystemBarController.resetForTest()
  const controller = SystemBarController.get()
  controller.initialize(fakePort())
  return controller
}

// 控制器内部用 Promise.then 落账 applied* 去重标记，测试需排空微任务队列。
async function flush() {
  await Promise.resolve()
  await Promise.resolve()
  await Promise.resolve()
}

// vm 跨 realm：vm 内数组/对象的原型与主上下文不同，deepStrictEqual 会判「同构但引用不等」，
// 统一 JSON 归一化后做结构比较。
function jsonEqual(actual, expected) {
  assert.equal(JSON.stringify(actual), JSON.stringify(expected))
}

test('visibilityToNames 映射 setWindowSystemBarEnable 入参（保留语义）', () => {
  jsonEqual(SystemBarController.visibilityToNames('full'), ['status', 'navigation'])
  jsonEqual(SystemBarController.visibilityToNames('statusOnly'), ['status'])
  jsonEqual(SystemBarController.visibilityToNames('hidden'), [])
})

test('无票默认全显 + 默认外观；无 port 时 enter/exit 安全空转不抛', () => {
  SystemBarController.resetForTest()
  const bare = SystemBarController.get()
  assert.equal(bare.isImmersive(), false)
  assert.equal(bare.currentVisibility(), 'full')
  jsonEqual(bare.currentAppearance(), defaultAppearance)
  const ticket = bare.enter('hidden', lightAppearance)
  assert.equal(bare.isImmersive(), true)
  bare.exit(ticket)
  assert.equal(bare.isImmersive(), false)
})

test('enter 下发隐藏 + 外观，exit 恢复全显（成对调用，34.6 护栏）', async () => {
  const controller = freshController()
  const port = controller.port
  const ticket = controller.enter('hidden', lightAppearance)
  assert.equal(controller.currentVisibility(), 'hidden')
  jsonEqual(controller.currentAppearance(), lightAppearance)
  controller.exit(ticket)
  assert.equal(controller.currentVisibility(), 'full')
  assert.equal(controller.isImmersive(), false)
  await flush()
  const enableCalls = port.calls.filter((c) => c[0] === 'enable')
  jsonEqual(enableCalls[0], ['enable', []])
  jsonEqual(enableCalls[1], ['enable', ['status', 'navigation']])
  assert.equal(controller.isDegraded(), false)
})

test('嵌套票：栈顶诉求生效，按 id 精确回收后回到前一张（非简单 pop）', async () => {
  const controller = freshController()
  const graph = controller.enter('hidden', lightAppearance)
  const reader = controller.enter('statusOnly', defaultAppearance)
  assert.equal(controller.currentVisibility(), 'statusOnly')
  // 先退底层票（乱序退出），栈顶仍是 reader
  controller.exit(graph)
  assert.equal(controller.currentVisibility(), 'statusOnly')
  assert.equal(controller.isImmersive(), true)
  controller.exit(reader)
  assert.equal(controller.currentVisibility(), 'full')
  assert.equal(controller.isImmersive(), false)
})

test('同一张票重复 exit 是 no-op；伪造 id 不影响账本', () => {
  const controller = freshController()
  const ticket = controller.enter('hidden', lightAppearance)
  controller.exit(ticket)
  controller.exit(ticket)
  controller.exit({ id: 99999, visibility: 'hidden', appearance: lightAppearance })
  assert.equal(controller.isImmersive(), false)
  assert.equal(controller.currentVisibility(), 'full')
})

test('相同显隐档 / 外观去重：不重复下发 IPC', async () => {
  const controller = freshController()
  const port = controller.port
  controller.enter('hidden', lightAppearance)
  controller.enter('hidden', lightAppearance)
  await flush()
  const enableCalls = port.calls.filter((c) => c[0] === 'enable')
  const propCalls = port.calls.filter((c) => c[0] === 'props')
  assert.equal(enableCalls.length, 1, '同档位只下发一次 enable')
  assert.equal(propCalls.length, 1, '同外观只下发一次 properties')
})

test('port reject：置 degraded 但不抛、本地账本不变，下次诉求仍重试', async () => {
  SystemBarController.resetForTest()
  const port = fakePort()
  const controller = SystemBarController.get()
  controller.initialize(port)
  port.failures.enable = true
  port.failures.props = true
  assert.doesNotThrow(() => controller.enter('hidden', lightAppearance))
  assert.equal(controller.currentVisibility(), 'hidden', '失败不改本地账本')
  await flush()
  assert.equal(controller.isDegraded(), true)
  // 恢复 port 后新诉求重新下发（多窗拖回全屏可自愈）
  port.failures.enable = false
  port.failures.props = false
  controller.restoreAll()
  await flush()
  const lastEnable = port.calls.filter((c) => c[0] === 'enable').pop()
  jsonEqual(lastEnable, ['enable', ['status', 'navigation']])
  assert.equal(controller.isImmersive(), false)
})

test('restoreAll 清票并恢复全显默认外观（生命周期兜底）', async () => {
  const controller = freshController()
  controller.enter('hidden', lightAppearance)
  controller.enter('statusOnly', defaultAppearance)
  controller.restoreAll()
  assert.equal(controller.isImmersive(), false)
  assert.equal(controller.currentVisibility(), 'full')
  jsonEqual(controller.currentAppearance(), defaultAppearance)
})

test('reassert 清派发标记并按账本重发（回前台断言），账本不动', async () => {
  const controller = freshController()
  const port = controller.port
  controller.enter('hidden', lightAppearance)
  await flush()
  const beforeCount = port.calls.length
  controller.reassert()
  await flush()
  assert.equal(controller.isImmersive(), true, 'reassert 不清票')
  assert.equal(controller.currentVisibility(), 'hidden')
  const reasserted = port.calls.slice(beforeCount)
  jsonEqual(reasserted.find((c) => c[0] === 'enable'), ['enable', []])
})

test('SystemBarColors 内容色按风格切换且为 hex', () => {
  assert.equal(SystemBarColors.contentHex('light'), SystemBarColors.contentLight)
  assert.equal(SystemBarColors.contentHex('default'), SystemBarColors.contentDefault)
  assert.match(SystemBarColors.contentLight, /^#[0-9A-Fa-f]{8}$/)
  assert.match(SystemBarColors.contentDefault, /^#[0-9A-Fa-f]{8}$/)
  assert.equal(SystemBarColors.transparent, '#00000000')
})
