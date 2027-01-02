import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { insertedImageDestination } from '../../web/mdpreview/src/renderer.mjs'

// v2.20 20.4/20.5：拍照/相册插入显示「图片不存在」与吞错 catch 的修复防线。
//
// 缺陷④（显示）：mdpreview insertText 的手搓 DOM 图片分支把 CommonMark 尖括号目标
// `![图片](<attachments/…>)` 连 <> 一起塞进 img.src——浏览器拿 `<attachments/…jpg>`
// 请求 rawfile 必然 404；localizeImages 拿 `…jpg>` 查库又匹配不上 readAsset 扩展名
// 白名单 → 空串 → alt 变「图片不存在」（XT2 实测 2026-12-03 22:59:32，
// hilog: ResourceURLLoader … <attachments/image-1796309972639-1-image.jpg> GetEntry err）。
//
// 缺陷⑤（吞错 + 误杀）：图片读取链路 catch 全部吞错；onErrorReceive 把子资源 404
// 当致命错误，一张缺失图片就把整个预览面打成「预览 Web 失败」（同日 22:59:32.808）。

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8')
const indexTs = read('web/mdpreview/src/index.ts')
const rendererMjs = read('web/mdpreview/src/renderer.mjs')
const previewWeb = read('entry/src/main/ets/components/PreviewWebView.ets')
const editorWeb = read('entry/src/main/ets/components/EditorWebView.ets')
const indexEts = read('entry/src/main/ets/pages/Index.ets')
const noteService = read('entry/src/main/ets/model/NoteService.ets')

test('20.4 insertedImageDestination 剥掉一层 CommonMark 尖括号目标（真实单测）', () => {
  assert.equal(insertedImageDestination('<attachments/image-1.jpg>'), 'attachments/image-1.jpg')
  assert.equal(insertedImageDestination('attachments/image-1.jpg'), 'attachments/image-1.jpg')
  assert.equal(insertedImageDestination('<a b/中文 目录/图 名.jpg>'), 'a b/中文 目录/图 名.jpg')
  // 边界：不成对的尖括号原样返回，不做激进剥离
  assert.equal(insertedImageDestination('<attachments/a.jpg'), '<attachments/a.jpg')
  assert.equal(insertedImageDestination(''), '')
  assert.equal(insertedImageDestination('<>'), '')
})

test('20.4 insertText 图片分支经 insertedImageDestination 归一化 src', () => {
  assert.match(indexTs, /image\.src = insertedImageDestination\(imageMatch\[2\]\)/,
    'img.src 必须经过尖括号剥离，不得直接塞捕获组')
  assert.match(indexTs, /import \{[^}]*insertedImageDestination[^}]*\} from '\.\/renderer\.mjs'/,
    'insertedImageDestination 必须从 renderer.mjs 导入')
  assert.match(rendererMjs, /export function insertedImageDestination/,
    'renderer.mjs 必须导出 insertedImageDestination')
})

test('20.5 onErrorReceive 只对主文档致命，子资源降级为日志（PreviewWebView / EditorWebView）', () => {
  for (const [name, source] of [['PreviewWebView', previewWeb], ['EditorWebView', editorWeb]]) {
    assert.ok(!/onErrorReceive\(\(event\) => \{\s*this\.loadFailed = true;/.test(source),
      `${name}: onErrorReceive 不得无条件当致命错误`)
    assert.match(source, /if \(!event\.request\.isMainFrame\(\)\)/,
      `${name}: 必须按 isMainFrame 分级`)
    assert.match(source, /event\.error\.getErrorCode\(\), event\.error\.getErrorInfo\(\)/,
      `${name}: 错误码/描述必须进 hilog（不再「原因未确定」）`)
  }
})

test('20.5 图片读取链路吞错 catch 补 code + message 日志', () => {
  // Index.readVaultAssetFor：读取已委托 NoteService.readAssetDataUri（日志统一在服务层，见下一条）。
  assert.match(indexEts, /NoteService\.readAssetDataUri\(VaultRegistry\.get\(\), vaultId, relPath\)/,
    'Index.readVaultAssetFor 必须委托 NoteService.readAssetDataUri')
  // NoteService.readAssetDataUri：原来只打「读取附件失败」
  assert.match(noteService, /读取附件失败 code=%\{public\}d message=%\{public\}s/,
    'NoteService.readAssetDataUri catch 必须记 code/message')
  // 现状（v1.34 34.6 收口）：onError 只记固定摘要 + 记录后台失败，不把 Web msg 原文落日志。
  assert.match(indexEts, /hilog\.error\(DOMAIN, TAG, '预览 Web 失败'\);/,
    '左栏 onError 必须记录固定失败摘要')
  assert.match(indexEts, /hilog\.error\(DOMAIN, TAG, '右栏预览 Web 失败'\);/,
    '右栏 onError 必须记录固定失败摘要')
  // 桥接解码 catch
  assert.match(previewWeb, /readAsset 参数解码失败 code=%\{public\}d message=%\{public\}s/,
    'PreviewWebView readAsset 解码 catch 必须记 code/message')
  assert.match(editorWeb, /readAsset 请求解析失败 code=%\{public\}d message=%\{public\}s/,
    'EditorWebView readAsset 解析 catch 必须记 code/message')
})

test('20.5 红线：新日志不打路径 / 请求内容（硬约束 16）', () => {
  // 归一化日志里只允许 code/message 占位符，不允许把 relPath / URL 拼进 hilog 格串。
  assert.ok(!/readVaultAsset 读取失败[^']*relPath/.test(indexEts))
  assert.ok(!/子资源加载失败[^;]*getRequestUrl/.test(previewWeb.replace(/\n/g, ' ')),
    '子资源日志不得打 URL（可能含附件名）')
})
