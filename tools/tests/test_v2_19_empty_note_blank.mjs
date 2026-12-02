import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.19 空笔记干净空白（用户 2026-12-02 拍板，撤销 v1.83「空笔记」文案统一与
// v1.98 可编辑占位品牌蓝）：主流笔记（Apple 备忘录 / 华为备忘录 / Obsidian /
// OneNote）空笔记即干净空白，Notion / Google Keep 用灰色行动提示，无一家用状态
// 标签；本 App 专业模式（CodeMirror）空笔记本就无占位。可编辑与只读两态均不显示
// 占位文字——两栏开同一篇空笔记显示一致（v1.83 一致性诉求的新实现），开始输入后
// 无需消失逻辑（本就没有占位文字）。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const buildSource = fs.readFileSync(path.join(repoRoot, 'web', 'mdpreview', 'build.mjs'), 'utf8')
const previewSource = fs.readFileSync(path.join(repoRoot, 'web', 'mdpreview', 'src', 'index.ts'), 'utf8')
const rawfile = fs.readFileSync(
  path.join(repoRoot, 'entry', 'src', 'main', 'resources', 'rawfile', 'mdpreview', 'index.html'), 'utf8')

test('v2.19: 空笔记两态均不渲染占位文字（干净空白，撤销 v1.83 文案 + v1.98 品牌蓝）', () => {
  // 占位渲染机制整体移除：无 ::before content 规则、无 data-placeholder 读取。
  assert.doesNotMatch(buildSource, /\.empty[^{]*::before/, '不得再有 .empty 占位 ::before 渲染规则')
  assert.ok(!buildSource.includes('data-placeholder'), '不得再有 data-placeholder 占位机制')
  assert.doesNotMatch(buildSource, /\.empty[^{]*var\(--blue\)/, '可编辑空态不得再引用品牌蓝（v1.98 撤销）')
  // 源码不再写占位文案；历史文案（v1.83 前「在此输入正文」）同样不得回归。
  assert.ok(!previewSource.includes("dataset.placeholder = '空笔记'"))
  assert.ok(!previewSource.includes('data-placeholder="空笔记"'))
  assert.ok(!previewSource.includes('在此输入正文'))
})

test('v2.19: 可编辑空态仍是打字起点（.empty 节点 + contenteditable + 源区间属性不回退）', () => {
  // 2026-11-09 新建笔记光标居中修复语义：占位撤销不回退打字起点机制。
  assert.match(
    previewSource,
    /empty\.className = 'empty'\s*\n\s*\/\/ v2.19[^\n]*\n\s*empty\.dataset\.simpleGenerated = 'true'/,
    '可编辑空态仍须生成 .empty 节点')
  assert.match(
    previewSource,
    /if \(empty && editable\) \{[\s\S]*?empty\.setAttribute\('contenteditable', 'true'\)[\s\S]*?empty\.dataset\.sourceFrom = String\(bodyOffset\)/,
    'setContent 空笔记分支仍须补 contenteditable 与源区间属性')
  assert.match(
    previewSource,
    /'<div class="preview-body"><div class="empty"><\/div><\/div>'/,
    'setContent 空笔记分支保留 .empty 节点（不带占位文案）')
  // min-height 保住光标行与点按热区；实际输入文字仍 --ink。
  assert.match(
    buildSource,
    /#content \.empty\[contenteditable="true"\] \{ color: var\(--ink\); font-size: var\(--body\); line-height: var\(--leading\); min-height: var\(--body\); \}/,
    '可编辑空态元素级规则（正文色 + 一行高热区）必须保留')
})

test('v2.19: rawfile 产物与源同步（无占位规则，可编辑空态规则在）', () => {
  assert.doesNotMatch(rawfile, /:empty::before/, '产物不得再携带占位 ::before 规则')
  assert.ok(!rawfile.includes('data-placeholder'), '产物不得再携带 data-placeholder 机制')
  assert.match(
    rawfile,
    /\.empty\[contenteditable="true"\]\s*\{[^}]*min-height:\s*var\(--body\)[^}]*\}/,
    '产物须保留可编辑空态元素级规则（热区不回退）')
})
