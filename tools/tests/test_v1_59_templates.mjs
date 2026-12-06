// v1.59 模板与今日笔记：Node 侧回归。
//
// 两层覆盖（范式同 test_full_text_search_index.mjs / test_v2_21_vault_images.mjs）：
//  A. NoteTemplateService 纯逻辑：esbuild transformSync 剥 import 后在 vm 里真跑——
//     内置 4 模板 / 4 变量替换 / 未知变量保留 / 预览前 4 非空行 / 库内模板发现 /
//     重名加「（库内）」/ 单篇读失败跳过 / 今日笔记路径与模板优先级 / 幂等与跨日。
//  B. 生产源码结构断言：Icons / NoteDialogs / VaultSidebar / Index 的接线齐全，
//     且零埋点零日志（硬约束 16）、颜色只走 token（硬约束 17）。
import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { fileURLToPath } from 'node:url'
import { createRequire } from 'node:module'

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url))
const { transformSync } = require('esbuild')
import { readSourceFile } from './lib/source.mjs'

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (...parts) => fs.readFileSync(path.join(repoRoot, ...parts), 'utf8')

// -------------------------------- A. vm 装载 NoteTemplateService --------------------------------

const serviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/NoteTemplateService.ets', import.meta.url))

// 剥掉 VaultRegistry / VaultAccess 的 import：vm 里以 mock registry + 注入的 isVaultNoteName 替代。
const loadService = () => {
  const code = transformSync(
    serviceSource
      .replace(/^import .*;\n/gm, '')
      .replace('export class', 'class') + '\nmodule.exports = NoteTemplateService;',
    { loader: 'ts', format: 'cjs' }).code
  const context = vm.createContext({
    module: { exports: {} },
    exports: {},
    Date,
    Set,
    isVaultNoteName: (name) => {
      const lower = name.toLowerCase()
      return lower.endsWith('.md') || lower.endsWith('.markdown')
    }
  })
  vm.runInContext(code, context)
  return context.module.exports
}

const NoteTemplateService = loadService()

// vm realm 里造出的数组/对象与 Node 主 realm 原型不同，deepStrictEqual 会判「结构同但引用不等」；
// 统一 JSON 往返归一成本地对象再比较（同 test_full_text_search_index.mjs 的 plain()）。
const plain = (value) => JSON.parse(JSON.stringify(value))

// mock VaultAccess：按路径表配置 exists / listDir / readText，便于编排各类失败分支。
// ArkTS 侧真实实现同接口（硬约束 14：上层只依赖 VaultAccess，不按 rootKind 分叉）。
function mockRegistry(opts) {
  const existing = new Set(opts.exists ?? [])
  const dirChildren = opts.children ?? {}
  const fileTexts = opts.texts ?? {}
  const readFailures = new Set(opts.readFailures ?? [])
  const listFailures = new Set(opts.listFailures ?? [])
  const access = {
    exists: (relPath) => existing.has(relPath),
    listDir: (relDir) => {
      if (listFailures.has(relDir)) {
        throw new Error('mock listDir failure: ' + relDir)
      }
      return (dirChildren[relDir] ?? []).map(([name, isDir]) => ({ name, isDir }))
    },
    readText: (relPath) => {
      if (readFailures.has(relPath)) {
        throw new Error('mock readText failure: ' + relPath)
      }
      if (!(relPath in fileTexts)) {
        throw new Error('mock missing file: ' + relPath)
      }
      return fileTexts[relPath]
    }
  }
  return { accessFor: (_vaultId) => access }
}

// 固定时钟：2026-12-06 是星期日（getDay()=0），14:05。
const fixedDate = new Date(2026, 11, 6, 14, 5, 9)
const anotherDate = new Date(2026, 11, 7, 9, 30, 0) // 星期一，跨零点新一天

// ----------------------------- A1. 内置模板与日期/变量纯函数 -----------------------------

test('v1.59 A1: 内置 4 模板，id/名称/顺序固定，空白模板正文为空', () => {
  const list = NoteTemplateService.builtinTemplates()
  assert.equal(list.length, 4)
  assert.deepEqual(plain(list.map((t) => t.id)), ['blank', 'daily', 'meeting', 'reading'])
  assert.deepEqual(plain(list.map((t) => t.name)), ['空白', '日记', '会议记录', '读书笔记'])
  assert.ok(list.every((t) => t.kind === 'builtin'))
  assert.equal(list[0].text, '')
  // 模板不得出现空 '- '（简单模式报错），占位文字代替。
  for (const tpl of list) {
    assert.ok(!tpl.text.split('\n').some((line) => line.trim() === '-'),
      '模板 ' + tpl.id + ' 不得含空 "- " 行')
  }
})

test('v1.59 A1: dateKey/timeLabel/weekdayLabel 本地时区补零，周日映射星期日', () => {
  assert.equal(NoteTemplateService.dateKey(fixedDate), '2026-12-06')
  assert.equal(NoteTemplateService.timeLabel(fixedDate), '14:05')
  assert.equal(NoteTemplateService.weekdayLabel(fixedDate), '星期日')
  const early = new Date(2026, 0, 3, 7, 8) // 2026-01-03 周六 07:08
  assert.equal(NoteTemplateService.dateKey(early), '2026-01-03')
  assert.equal(NoteTemplateService.timeLabel(early), '07:08')
  assert.equal(NoteTemplateService.weekdayLabel(early), '星期六')
  assert.equal(NoteTemplateService.weekdayLabel(anotherDate), '星期一')
})

test('v1.59 A1: fillTemplate 四个已知变量全替换，未知变量原样保留', () => {
  // 注意：不写 {{{title}}} 这类嵌套形态——g 正则会替换其中的 {{title}} 子串，属预期行为。
  const text = '# {{title}}\n日期 {{date}} 时间 {{time}} {{weekday}}\n保留 {{unknown}} 与 {{future_var}}'
  const out = NoteTemplateService.fillTemplate(text, '周会纪要', fixedDate)
  assert.equal(out,
    '# 周会纪要\n日期 2026-12-06 时间 14:05 星期日\n保留 {{unknown}} 与 {{future_var}}')
  // 同变量多处出现全部替换（g 语义）。
  assert.equal(
    NoteTemplateService.fillTemplate('{{date}}/{{date}}', 'x', fixedDate),
    '2026-12-06/2026-12-06')
})

test('v1.59 A1: 内置模板逐字替换结果与变量位置一致', () => {
  const meeting = NoteTemplateService.builtinTemplates().find((t) => t.id === 'meeting')
  const out = NoteTemplateService.fillTemplate(meeting.text, '双周会', fixedDate)
  assert.match(out, /^# 双周会\n/)
  assert.match(out, /- 时间：2026-12-06 14:05\n/)
  const daily = NoteTemplateService.builtinTemplates().find((t) => t.id === 'daily')
  const dailyOut = NoteTemplateService.fillTemplate(daily.text, '2026-12-06', fixedDate)
  assert.match(dailyOut, /^# 2026-12-06 星期日\n/)
})

// ------------------------------------- A2. 预览切片 -------------------------------------

test('v1.59 A2: 空白模板预览为固定提示', () => {
  assert.equal(NoteTemplateService.previewOf('', '任意名称', fixedDate), '不使用模板，从空白开始')
})

test('v1.59 A2: 预览取替换后前 4 个非空行，跳过空行；空标题用「未命名」', () => {
  const tpl = '# {{title}}\n\n\n第二段\n第三段\n第四段\n第五段'
  const out = NoteTemplateService.previewOf(tpl, '我的笔记', fixedDate)
  assert.equal(out, '# 我的笔记\n第二段\n第三段\n第四段')
  const unnamed = NoteTemplateService.previewOf(tpl, '   ', fixedDate)
  assert.match(unnamed, /^# 未命名\n/)
})

test('v1.59 A2: 非空行不足 4 行时全部返回', () => {
  const out = NoteTemplateService.previewOf('只有\n两行', 't', fixedDate)
  assert.equal(out, '只有\n两行')
})

// ----------------------------------- A3. 库内模板发现 -----------------------------------

test('v1.59 A3: 模板目录不存在 → 空数组，不创建不抛错', () => {
  const registry = mockRegistry({ exists: [] })
  assert.deepEqual(plain(NoteTemplateService.customTemplates(registry, 'v1')), [])
  assert.equal(NoteTemplateService.allTemplates(registry, 'v1').length, 4)
})

test('v1.59 A3: listDir 抛错 → 降级空数组不拖崩对话框', () => {
  const registry = mockRegistry({
    exists: ['模板'],
    listFailures: ['模板']
  })
  assert.deepEqual(plain(NoteTemplateService.customTemplates(registry, 'v1')), [])
})

test('v1.59 A3: 仅一级 .md/.markdown 入选；子目录与非笔记文件过滤；按文件名去后缀命名', () => {
  const clean = mockRegistry({
    exists: ['模板'],
    children: {
      模板: [
        ['周报.md', false],
        ['复盘.markdown', false],
        ['子目录', true],
        ['图片.png', false],
        ['无后缀', false]
      ]
    },
    texts: {
      '模板/周报.md': '周报正文',
      '模板/复盘.markdown': '复盘正文'
    }
  })
  const got = plain(NoteTemplateService.customTemplates(clean, 'v1'))
  assert.equal(got.length, 2)
  assert.equal(got[0].id, 'custom:模板/周报.md')
  assert.equal(got[0].name, '周报')
  assert.equal(got[0].text, '周报正文')
  assert.equal(got[0].kind, 'custom')
  assert.equal(got[1].name, '复盘')
})

test('v1.59 A3: 与内置重名时自定义名加「（库内）」后缀，两者在 allTemplates 都保留', () => {
  const registry = mockRegistry({
    exists: ['模板'],
    children: { 模板: [['日记.md', false], ['周报.md', false]] },
    texts: {
      '模板/日记.md': '自定义日记',
      '模板/周报.md': '自定义周报'
    }
  })
  const customs = plain(NoteTemplateService.customTemplates(registry, 'v1'))
  assert.equal(customs.find((t) => t.id === 'custom:模板/日记.md').name, '日记（库内）')
  assert.equal(customs.find((t) => t.id === 'custom:模板/周报.md').name, '周报')
  const all = plain(NoteTemplateService.allTemplates(registry, 'v1'))
  assert.equal(all.length, 6)
  assert.deepEqual(all.slice(0, 4).map((t) => t.kind), ['builtin', 'builtin', 'builtin', 'builtin'])
  assert.ok(all.slice(4).every((t) => t.kind === 'custom'))
  // 内置「日记」与库内「日记（库内）」同时存在。
  const names = all.map((t) => t.name)
  assert.ok(names.includes('日记'))
  assert.ok(names.includes('日记（库内）'))
})

test('v1.59 A3: 单个模板 readText 失败跳过该篇，其余照常', () => {
  const registry = mockRegistry({
    exists: ['模板'],
    children: { 模板: [['坏文件.md', false], ['好文件.md', false]] },
    texts: { '模板/好文件.md': '好正文' },
    readFailures: ['模板/坏文件.md']
  })
  const got = plain(NoteTemplateService.customTemplates(registry, 'v1'))
  assert.equal(got.length, 1)
  assert.equal(got[0].name, '好文件')
})

// ------------------------------------- A4. 今日笔记 -------------------------------------

test('v1.59 A4: 无自定义日记模板时 plan 走内置，路径固定 日记/YYYY-MM-DD.md', () => {
  const registry = mockRegistry({ exists: [] })
  const plan = NoteTemplateService.planDailyNote(registry, 'v1', fixedDate)
  assert.equal(plan.relPath, '日记/2026-12-06.md')
  assert.equal(plan.dateKey, '2026-12-06')
  assert.equal(plan.templateName, '日记')
  const expected = NoteTemplateService.fillTemplate(
    NoteTemplateService.builtinDailyText(), '2026-12-06', fixedDate)
  assert.equal(plan.content, expected)
  assert.match(plan.content, /^# 2026-12-06 星期日\n/)
})

test('v1.59 A4: 库内 模板/日记.md 存在时优先，templateName 标「日记（库内）」', () => {
  const registry = mockRegistry({
    exists: ['模板/日记.md'],
    texts: { '模板/日记.md': '库内模板 {{date}} {{title}}' }
  })
  const plan = NoteTemplateService.planDailyNote(registry, 'v1', fixedDate)
  assert.equal(plan.relPath, '日记/2026-12-06.md')
  assert.equal(plan.templateName, '日记（库内）')
  assert.equal(plan.content, '库内模板 2026-12-06 2026-12-06')
})

test('v1.59 A4: 自定义日记模板读取失败回落内置，按钮不整体失效', () => {
  const registry = mockRegistry({
    exists: ['模板/日记.md'],
    readFailures: ['模板/日记.md']
  })
  const plan = NoteTemplateService.planDailyNote(registry, 'v1', fixedDate)
  assert.equal(plan.templateName, '日记')
  assert.equal(plan.content,
    NoteTemplateService.fillTemplate(NoteTemplateService.builtinDailyText(), '2026-12-06', fixedDate))
})

test('v1.59 A4: 幂等与跨零点——同一天同路径，次日新文件（纯计划层语义）', () => {
  const registry = mockRegistry({ exists: [] })
  const sameDay = new Date(2026, 11, 6, 23, 59, 0)
  const p1 = NoteTemplateService.planDailyNote(registry, 'v1', sameDay)
  const p2 = NoteTemplateService.planDailyNote(registry, 'v1', fixedDate)
  assert.equal(p1.relPath, p2.relPath, '同一天连点只规划同一篇（存在性判定在 Index 层）')
  const next = NoteTemplateService.planDailyNote(registry, 'v1', anotherDate)
  assert.equal(next.relPath, '日记/2026-12-07.md')
  assert.notEqual(next.relPath, p1.relPath)
})

// ----------------------------------- B. 生产源码结构断言 -----------------------------------

const icons = read('entry', 'src', 'main', 'ets', 'common', 'Icons.ets')
const dialogs = read('entry', 'src', 'main', 'ets', 'components', 'NoteDialogs.ets')
const sidebar = read('entry', 'src', 'main', 'ets', 'components', 'VaultSidebar.ets')
const index = read('entry', 'src', 'main', 'ets', 'pages', 'Index.ets')
const serviceText = read('entry', 'src', 'main', 'ets', 'model', 'NoteTemplateService.ets')

test('v1.59 B1: Icons 注册 calendar（sys.symbol 已核本机 SDK）+ 自绘兜底 path', () => {
  assert.match(icons, /'calendar': \$r\('sys\.symbol\.calendar'\)/, 'SYMBOLS 注册 calendar')
  assert.match(icons, /const P_CALENDAR: string = /, '自绘兜底常量')
  assert.match(icons, /if \(name === 'calendar'\) \{\s*return P_CALENDAR;\s*\}/, 'pathOf 分支')
})

test('v1.59 B2: 新建对话框模板芯片 + 预览，文件夹类型隐藏，默认空白', () => {
  assert.match(dialogs, /@State templates: NoteTemplate\[\] = \[\];/)
  assert.match(dialogs, /@State selectedTemplateId: string = 'blank';/)
  assert.match(dialogs, /NoteTemplateService\.allTemplates\(VaultRegistry\.get\(\), this\.vaultId\)/)
  assert.match(dialogs, /TemplateChip\(tpl: NoteTemplate\)/, '芯片 @Builder')
  assert.match(dialogs, /if \(this\.createType === 'note'\)/, '文件夹类型整块隐藏')
  assert.match(dialogs, /Text\(this\.templatePreview\(\)\)/, '预览绑定')
  assert.match(dialogs, /\.fontFamily\('monospace'\)/, '预览等宽')
  // onConfirm 扩三参，folder 恒传空串。
  assert.match(dialogs,
    /onConfirm: \(relPath: string, createType: string, templateText: string\) => void/)
})

test('v1.59 B3: VaultSidebar 日历按钮位于 + 左侧，hover 提示与读屏文案齐全', () => {
  const dailyPos = sidebar.indexOf("id('vault-sidebar-daily-note')")
  const plusPos = sidebar.indexOf("id('vault-sidebar-new-note')")
  assert.ok(dailyPos > 0 && plusPos > 0 && dailyPos < plusPos, '日历按钮必须在 + 按钮之前（左侧）')
  assert.match(sidebar, /onOpenDailyNote: \(\) => void = \(\) => \{\};/, '回调属性')
  assert.match(sidebar, /@State dailyHintOpen: boolean = false;/)
  assert.match(sidebar, /DailyHint\(\)/, 'hover 提示 @Builder')
  assert.match(sidebar, /今日笔记 · ' \+ NoteTemplateService\.dateKey\(new Date\(\)\)/)
  // accessibilityText 在源码里跨行拼接，用 [\s\S] 容忍换行与缩进。
  assert.match(sidebar,
    /打开今日笔记（' \+ NoteTemplateService\.dateKey\(new Date\(\)\)[\s\S]*?不存在时用日记模板创建/)
})

test('v1.59 B4: Index 接线——带模板创建、今日笔记幂等打开/创建、回调透传', () => {
  assert.match(index, /import \{ DailyNotePlan, NoteTemplateService \} from '\.\.\/model\/NoteTemplateService';/)
  assert.match(index, /private doOpenDailyNote\(\): void/, '今日笔记入口')
  assert.match(index, /private async createDailyNote\(reg: VaultRegistry, plan: DailyNotePlan\): Promise<void>/)
  assert.match(index, /NoteService\.createNoteWithContent\(reg, this\.currentVaultId, plan\.relPath, plan\.content\)/,
    '今日笔记走原子写入')
  assert.match(index, /已打开今日笔记：' \+ plan\.dateKey/)
  assert.match(index, /已创建今日笔记：' \+ plan\.relPath \+ '（' \+ plan\.templateName \+ '模板）'/)
  // 带模板创建链路：fillTemplate → createNoteWithContent；空白仍走原 createNote。
  assert.match(index, /NoteTemplateService\.fillTemplate\(templateText, title\)/)
  assert.match(index, /doCreateBlankNote\(rawName, targetPane\)/)
  // 回调透传到侧栏。
  assert.match(index, /onOpenDailyNote: \(\): void => \{[\s\S]{0,120}?this\.doOpenDailyNote\(\);[\s\S]*?\},/)
})

test('v1.59 B5: 零埋点零日志——模板/今日笔记链路不出现 hiAppEvent 与日志 API（硬约束 16）', () => {
  for (const [name, src] of [['NoteTemplateService', serviceText], ['NoteDialogs', dialogs]]) {
    assert.ok(!/hiAppEvent/.test(src), name + ' 不得引入 hiAppEvent')
    assert.ok(!/console\.(log|info|debug|warn|error)/.test(src), name + ' 不得打 console 日志')
    assert.ok(!/hilog/.test(src), name + ' 不得打 hilog')
  }
})

test('v1.59 B6: token 化——新增 UI 不散写十六进制色值（硬约束 17）', () => {
  // 仅检查本次改动的两个 UI 文件；色值只能来自 $r('app.color.*')。
  for (const [name, src] of [['NoteDialogs', dialogs], ['VaultSidebar', sidebar]]) {
    const offenders = src.match(/#[0-9a-fA-F]{3,8}\b/g)
    assert.equal(offenders, null, name + ' 出现散写色值: ' + (offenders ?? []).join(', '))
  }
})
