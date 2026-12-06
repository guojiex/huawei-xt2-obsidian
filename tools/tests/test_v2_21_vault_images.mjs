import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.21 文件列表与正文栏支持图片文件：
// 21.1 文件树显示图片行（只读入口：无菜单/左滑/拖拽/跨栏按钮，Agent 引用树不列）。
// 21.2 点按图片行在当前活动栏顶层打开原生图片视图（等比 contain、捏合 1x-5x、
//      双击 1x/2.5x、顶栏关闭），打开笔记 / 切库即关，不持久化不进会话恢复。
// 图片后缀单一真源 VaultAccess.VAULT_IMAGE_SUFFIXES（与 VisionIndexSync 文搜图同集）；
// 笔记语义（allNotes / 置顶 / 收藏 / 搜索）零变化。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (...parts) => fs.readFileSync(path.join(repoRoot, ...parts), 'utf8')
const vaultAccess = read('entry', 'src', 'main', 'ets', 'model', 'VaultAccess.ets')
const fileTree = read('entry', 'src', 'main', 'ets', 'model', 'FileTree.ets')
const fileTreeView = read('entry', 'src', 'main', 'ets', 'components', 'FileTreeView.ets')
const vaultSidebar = read('entry', 'src', 'main', 'ets', 'components', 'VaultSidebar.ets')
const paneView = read('entry', 'src', 'main', 'ets', 'components', 'VaultImagePaneView.ets')
const index = read('entry', 'src', 'main', 'ets', 'pages', 'Index.ets')
const prototype = read('docs', 'prototype', 'v2', 'index.html')

test('v2.21: 图片后缀单一真源 + 两处 listDir 纳入图片（沙箱与外部同口径）', () => {
  assert.match(
    vaultAccess,
    /export const VAULT_IMAGE_SUFFIXES: string\[\] =\s*\n\s*\['\.png', '\.jpg', '\.jpeg', '\.gif', '\.webp', '\.svg', '\.bmp'\];/,
    'VAULT_IMAGE_SUFFIXES 必须导出且七后缀与文搜图索引同集')
  assert.match(
    vaultAccess,
    /export function isVaultImageName\(name: string\): boolean \{/,
    'isVaultImageName 必须导出供树与快照共用')
  const listDirHits = [...vaultAccess.matchAll(/isVaultNoteName\(all\[i\]\.name\) \|\| isVaultImageName\(all\[i\]\.name\)/g)]
  assert.equal(listDirHits.length, 2, '沙箱与外部两处 listDir 都必须纳入图片文件')
})

test('v2.21: 笔记语义零变化（notesOfEntries 只认笔记，图片不进置顶/收藏/搜索）', () => {
  assert.match(
    fileTree,
    /notesOfEntries[\s\S]{0,200}isVaultNoteName/,
    'FileTree.notesOfEntries 只能用 isVaultNoteName 过滤')
  assert.ok(!fileTree.includes('isVaultImageName'), 'FileTree 不引图片判定（快照在 VaultAccess 层已含图片）')
})

test('v2.21: 树行渲染与门控（图片行只读入口；Agent 引用树不列图片）', () => {
  assert.match(fileTreeView, /onOpenImage: \(relPath: string\) => void = /, 'FileTreeView 声明 onOpenImage 回调')
  assert.match(fileTreeView, /private isImageNode\(node: TreeNode\): boolean \{/, 'isImageNode 助手')
  // rescan：referenceOnly 过滤图片行（引用树内容与 v2.20 前零变化）。
  assert.match(
    fileTreeView,
    /if \(this\.referenceOnly\) \{[\s\S]*?if \(!nodes\[i\]\.isDir && isVaultImageName\(nodes\[i\]\.relPath\)\) \{\s*continue;/,
    'Agent 引用树必须过滤图片行')
  // openPathMenu：图片行直接 return（MENU/F10 也不弹）。
  assert.match(
    fileTreeView,
    /if \(this\.isImageNode\(node\)\) \{\s*return;\s*\}/,
    '图片行不弹路径菜单')
  // 图标三分支 folder/note/image。
  assert.match(
    fileTreeView,
    /\} else if \(this\.isImageNode\(n\)\) \{[\s\S]{0,120}'image'/,
    '树行图标必须有 image 字面量分支')
  // onClick：图片行走 onOpenImage，且 referenceOnly 下 no-op。
  assert.match(
    fileTreeView,
    /\} else if \(this\.isImageNode\(n\)\) \{[\s\S]{0,200}this\.onOpenImage\(n\.relPath\);/,
    '点按图片行必须回调 onOpenImage')
  // 跨栏按钮 / 拖拽 / 左滑 全部对图片行关门。
  assert.match(
    fileTreeView,
    /!n\.isDir && !this\.isImageNode\(n\) && !this\.referenceOnly && !this\.hideOtherPane/,
    '行尾跨栏按钮必须排除图片行')
  assert.match(
    fileTreeView,
    /\.draggable\(!this\.isImageNode\(n\) && \(!this\.referenceOnly \|\| !n\.isDir\)\)/,
    '图片行禁止拖拽（不产出引用负载）')
  assert.match(
    fileTreeView,
    /actionAreaDistance: this\.referenceOnly \|\| this\.isImageNode\(n\) \? 0 : Size\.swipeDelExtra/,
    '图片行左滑热区归零')
})

test('v2.21: VaultSidebar 透传 onOpenImage', () => {
  assert.match(vaultSidebar, /onOpenImage: \(relPath: string\) => void = /, 'VaultSidebar 声明 onOpenImage')
  assert.match(
    vaultSidebar,
    /onOpenImage: \(relPath: string\): void => \{ this\.onOpenImage\(relPath\); \}/,
    'VaultSidebar 向 FileTreeView 透传 onOpenImage')
})

test('v2.21: VaultImagePaneView 图片视图（读源 → 解码 → 等比缩放 → 释放）', () => {
  assert.match(paneView, /@Prop vaultId: string/, '@Prop vaultId')
  // v2.23 补 @Watch（换图重解码修复）：@Prop 叠 @Watch 后正则同步收紧。
  assert.match(paneView, /@Prop @Watch\('onRelPathChange'\) relPath: string/, '@Prop relPath（v2.23 起带 @Watch 换图重载）')
  assert.match(paneView, /onClose: \(\) => void/, 'onClose 回调')
  assert.match(paneView, /readBytes\(/, '统一走 VaultAccess.readBytes（沙箱/外部不分叉）')
  assert.match(paneView, /createImageSource\(/, 'image.createImageSource 解码')
  assert.match(paneView, /createPixelMap\(/, 'createPixelMap 产出位图')
  assert.match(paneView, /PinchGesture\(/, '捏合缩放手势')
  assert.match(paneView, /aboutToDisappear[\s\S]{0,300}release\(\)/, '生命周期释放 PixelMap')
  assert.match(paneView, /LoadingProgress\(/, '解码加载态')
})

test('v2.21: Index 接线（按活动栏分流 + 打开笔记/切库清图片态 + 两栏顶层叠层）', () => {
  assert.match(index, /@State leftImageRelPath: string = '';/)
  assert.match(index, /@State rightImageRelPath: string = '';/)
  assert.match(
    index,
    /private openVaultImage\(relPath: string\): void \{[\s\S]{0,220}this\.rightImageRelPath = relPath;[\s\S]{0,80}this\.leftImageRelPath = relPath;/,
    'openVaultImage 按 activePane 分流')
  // loadFile / loadRightFile 入口清对应栏图片态（打开笔记即关图片视图）。
  // 2026-12-06：签名加 pushNav 参数（v2.9 返回历史收敛到打开成功路径），正则同步放宽。
  assert.match(
    index,
    /private async loadRightFile\(relPath: string, pushNav: boolean = true\): Promise<void> \{\s*\n\s*\/\/ v2\.21[\s\S]{0,120}\n\s*this\.rightImageRelPath = '';/,
    'loadRightFile 入口清右栏图片态（含同路径早退前）')
  assert.match(
    index,
    /private async loadFile\(relPath: string, pushNav: boolean = true\): Promise<void> \{\s*\n\s*\/\/ v2\.21[\s\S]{0,120}\n\s*this\.leftImageRelPath = '';/,
    'loadFile 入口清左栏图片态')
  // closePaneNote：栏清空时清图片态。
  assert.match(
    index,
    /this\.rightImageRelPath = '';[\s\S]{0,200}this\.leftImageRelPath = '';/,
    'closePaneNote 清空栏时清图片态')
  // switchVault 双栏清。
  assert.match(
    index,
    /\/\/ v2\.21 21\.2：切库即关两栏图片视图[\s\S]{0,80}this\.leftImageRelPath = '';\s*\n\s*this\.rightImageRelPath = '';/,
    'switchVault 清两栏图片态')
  assert.match(
    index,
    /onOpenImage: \(relPath: string\): void => \{ this\.openVaultImage\(relPath\); \}/,
    'NoteNavigation 侧栏回调接线')
  // 两栏顶层叠层。
  assert.match(
    index,
    /if \(this\.leftImageRelPath\.length > 0\) \{[\s\S]{0,120}VaultImagePaneView\(/,
    '左栏顶层图片视图叠层')
  assert.match(
    index,
    /if \(this\.rightImageRelPath\.length > 0\) \{[\s\S]{0,120}VaultImagePaneView\(/,
    '右栏顶层图片视图叠层')
  // 图片态不持久化：WorkspaceSessionStore 的会话模型不携带图片态。
  const sessionStore = read('entry', 'src', 'main', 'ets', 'model', 'WorkspaceSessionStore.ets')
  assert.ok(!sessionStore.includes('ImageRelPath'), '会话持久化模型不得携带图片态')
  assert.ok(!sessionStore.includes('imageRelPath'), '会话持久化模型不得携带图片态（小写字段名）')
})

test('v2.21: 原型最小同步（树内图片行 + 栏内图片视图，生成区未动）', () => {
  assert.match(prototype, /\.pane-image\{position:absolute;inset:0/, '原型栏内图片视图容器规则')
  assert.match(prototype, /\.image-row\{color:var\(--muted\)\}/, '树内图片行弱化配色')
  assert.match(prototype, /icons\.image='<rect x="3" y="4" width="18" height="16" rx="3"/, '树内图片行图标')
  assert.match(prototype, /const demoImages=\[/, '原型静态演示数据')
  assert.match(prototype, /function imageRowsFor\(folder\)\{/, '图片行过滤助手')
  assert.match(prototype, /function imageRowHtml\(img,depth\)\{/, '图片行渲染')
  assert.match(prototype, /function mountPaneImages\(\)\{/, '栏内图片视图挂载')
  assert.match(
    prototype,
    /for\(const img of demoImages\)if\(img\.vault===activeVault\)ensureFolderNode\(root,img\.folder\);/,
    'buildTree 为演示图片补目录节点')
  assert.match(
    prototype,
    /for\(const img of imageRowsFor\(parentPath\)\) html\+=imageRowHtml\(img,depth\);/,
    'treeHtml files 循环后追加图片行')
  assert.match(
    prototype,
    /querySelectorAll\('\[data-image-file\]'\)\.forEach\(b=>\{b\.onclick=\(\)=>\{paneImage\[activePane\]=b\.dataset\.imageFile;render\(\);\};\}\);/,
    '树内图片行点击绑定到当前活动栏')
  assert.match(prototype, /mountPaneImages\(\);\}/, 'render() 尾部挂载栏内图片视图')
  assert.match(prototype, /paneImage\[activePane\]=null;[\s\S]{0,200}recordRecent\(id\);rememberVault\(\);undoState=null;/, 'selectNote 清当前栏图片态')
  assert.match(prototype, /paneImage\[pane\]=null;if\(pane==='right'\)reference=id;/, 'openInPane 清目标栏图片态')
  assert.match(prototype, /paneImage\.left=null;paneImage\.right=null;[\s\S]{0,80}const saved=vaultState\[id\]/, 'switchVault 清两栏图片态')
  // 生成标记区原样保留（样例真源由 build_sample_vault.py 管理，不许手改）。
  assert.match(prototype, /\/\* SAMPLE_VAULT_V2_BEGIN: generated by tools\/generators\/build_sample_vault\.py \*\//)
  assert.match(prototype, /\/\* SAMPLE_VAULT_V2_END \*\//)
})
