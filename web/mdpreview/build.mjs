/**
 * mdpreview/build.mjs —— 把 src 打包成单个 IIFE 并内联进 index.html。
 * 与 web/mdeditor/build.mjs 同款链路：rawfile 相对路径引用在 Web 组件里不可靠，
 * 单文件内联避免加载不到 bundle.js。
 *
 * 改了 src/ 之后必须重跑，否则真机/模拟器跑旧产物（AGENTS.md §Web 打包约定）。
 * CSS token 与 docs/prototype/v2/index.html 的 :root / [data-theme="dark"] 保持一致；改值时两边同步。
 */
import { build } from 'esbuild'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { PREVIEW_ZOOM_PRESETS } from './src/previewZoom.mjs'

const here = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(here, '../..')
const outDir = path.join(repoRoot, 'entry/src/main/resources/rawfile/mdpreview')
const tmpFile = path.join(here, '.bundle.tmp.js')
const katexDist = path.join(here, 'node_modules/katex/dist')
const prototypeHtml = fs.readFileSync(path.join(repoRoot, 'docs/prototype/v2/index.html'), 'utf8')
const sharedTokens = prototypeHtml.match(/:root\{[^\r\n]*\}\s*\[data-theme=dark\]\{[^\r\n]*\}/)?.[0]
if (!sharedTokens) {
  throw new Error('Unable to read shared v2 tokens from docs/prototype/v2/index.html')
}
const previewZoomOptions = PREVIEW_ZOOM_PRESETS.map((percent) =>
  `    <option value="${percent}"${percent === 100 ? ' selected' : ''}>${percent}%</option>`
).join('\n')

await build({
  entryPoints: [path.join(here, 'src/index.ts')],
  bundle: true,
  minify: true,
  format: 'iife',
  target: ['es2019'],
  platform: 'browser',
  outfile: tmpFile,
  legalComments: 'none',
  define: {
    'process.env.NODE_ENV': '"production"',
    global: 'window'
  },
  logLevel: 'info'
})

const code = fs.readFileSync(tmpFile, 'utf8')
fs.unlinkSync(tmpFile)

// 内联脚本里出现 </script 会提前闭合标签
// Keep generated rawfile clean when bundled Mermaid templates contain trailing spaces.
const safe = code.replace(/[ \t]+$/gm, '').replace(/<\/script/gi, '<\\/script')
const katexCss = fs.readFileSync(path.join(katexDist, 'katex.min.css'), 'utf8')

const html = `<!doctype html>
<html data-theme="light">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>mdpreview</title>
<style>
  /* v2 共享 token 从 prototype 源码注入；渲染器专属值留在此处。 */
  ${sharedTokens}
  :root {
    --preview-image-max-ratio: .6;
    --image-viewer-bg: rgba(0, 0, 0, .8);
    /* callout 渲染器专属色板（v1.4）：accent 尽量引用 v2 token；
       amber 组与各浅底为渲染器专属值，未入 v2 token，深色在下方覆盖。 */
    --callout-green-bg: rgba(53, 145, 109, .10);
    /* v2.26 AL-03：原琥珀 accent 在 amber-bg 浅底上仅 3.93:1，换与原生 warning 同值的
       #9c5000（amber-bg 5.13 / 白卡 5.90 / 页面底 5.02，满足正文 4.5:1）。 */
    --callout-amber-accent: #9c5000;
    --callout-amber-bg: rgba(176, 116, 21, .12);
    --callout-red-bg: rgba(207, 64, 72, .10);
  }
  [data-theme="dark"] {
    --callout-green-bg: rgba(117, 199, 160, .12);
    --callout-amber-accent: #e2b25c;
    --callout-amber-bg: rgba(226, 178, 92, .14);
    --callout-red-bg: rgba(207, 64, 72, .18);
  }
  html, body { margin: 0; padding: 0; height: 100%; background: var(--paper); }
  body { display: flex; flex-direction: column; overflow: hidden; }
  #content {
    flex: 1 1 auto; min-height: 0; overflow-y: auto; -webkit-overflow-scrolling: touch;
    box-sizing: border-box; padding: var(--s6) var(--s10) var(--s16);
    font-size: var(--body); line-height: var(--leading); color: var(--ink);
    font-family: var(--font);
    word-break: break-word;
  }
  #content:focus { outline: none; }
  /* v2.16 16.2 候选 B：可编辑块聚焦（键盘弹起）时给滚动容器底部留白，文档末行也能
     滚进阅读区（JS 把光标滚到 25% 线，消化 OFFSET_WITH_CARET 整页上移，api_notes AL2）；
     失焦即撤（refreshSimpleTextFocus 摘类），阅读 / 分享态布局零影响。 */
  #content.caret-reading-zone { padding-bottom: calc(var(--s16) + 70vh); }
  /* ArkWeb 点按聚焦 contenteditable 宿主时引擎会画默认焦点框（黑边），
     与 #content 同源（api_notes L-16），按 11-04 修法统一抑制 */
  #content [contenteditable="true"]:focus { outline: none; }
  #content .preview-body { zoom: var(--preview-scale, 1); }
  #content .share-watermark {
    margin-top: var(--s8); padding-top: var(--s3); border-top: var(--stroke) solid var(--line);
    color: var(--muted); font-size: var(--caption); line-height: var(--leading); text-align: right;
    overflow-wrap: anywhere;
  }
  .preview-source-block { display: contents; }
  /* display:contents 的元素无法被聚焦（无盒模型可命中），可编辑宿主必须恢复盒子；
     宿主无 padding/border，子元素 margin 穿透折叠，与 contents 布局一致 */
  .preview-source-block[contenteditable="true"] { display: block; }
  #content [data-simple-mode-hint]::after {
    display: block; margin-top: var(--s1); color: var(--muted);
    font-size: var(--caption); line-height: var(--leading);
  }
  #content [data-simple-mode-hint="inline-items"]::after { content: '含链接、代码或公式 · 点按逐项编辑'; }
  #content [data-simple-mode-hint="unsupported"]::after { content: '此块暂未开放编辑，点按可用源码编辑此块'; }
  .preview-zoom {
    position: static; align-self: flex-end; flex: none; margin: 0 var(--s4) var(--s2);
    display: flex; align-items: center; gap: var(--s1); padding: var(--s1);
    background: var(--float); border: var(--stroke) solid var(--line);
    border-radius: var(--pill); box-shadow: var(--float-shadow);
    transition: opacity var(--ease, 180ms ease);
  }
  .preview-zoom[hidden] { display: none; }
  .preview-zoom.is-scrolling { opacity: 0; pointer-events: none; }
  .preview-zoom select {
    min-height: var(--s8); border: 0; border-radius: var(--pill);
    background: transparent; padding: var(--s1) var(--s2);
    font-size: var(--small); color: var(--ink); cursor: pointer;
  }
  .preview-zoom button {
    display: grid; place-items: center; width: var(--s8); height: var(--s8);
    min-height: var(--s8); padding: var(--s2); border: 0;
    border-radius: var(--pill); background: transparent; color: var(--ink);
  }
  .preview-zoom button[hidden] { display: none; }
  .preview-zoom button:focus-visible, .preview-zoom select:focus-visible {
    outline: var(--focus) solid var(--blue); outline-offset: var(--s1);
  }
  .preview-zoom button svg {
    width: var(--s4); height: var(--s4);
    fill: none; stroke: currentColor; stroke-width: 1.7;
    stroke-linecap: round; stroke-linejoin: round;
  }
  #content h1 { font-size: var(--heading); margin: var(--s3) 0 var(--s4); font-weight: 650; letter-spacing: -.035em; line-height: 1.35; }
  #content .note-tags { display: flex; align-items: center; flex-wrap: wrap; gap: var(--s2); margin-bottom: var(--s4); font-size: var(--caption); }
  #content .note-tag {
    display: inline-block; padding: 0 var(--s2); border: 0; border-radius: var(--pill);
    background: var(--blue-soft); color: var(--blue); font: inherit; font-size: var(--small);
    overflow-wrap: anywhere; cursor: pointer;
  }
  #content .note-tag:hover, #content .note-tag:focus-visible { text-decoration: underline; }
  #content .note-tag:focus-visible { outline: var(--focus) solid var(--blue); outline-offset: var(--s1); }
  #content .md-props-entry {
    display: inline-flex; align-items: center; gap: var(--s1); min-height: 28px;
    margin: 0 var(--s1) var(--s1) 0; padding: 0 var(--s3); border: var(--stroke) solid var(--line);
    border-radius: var(--pill); background: var(--paper); color: var(--muted);
    font: inherit; font-size: var(--caption); cursor: pointer;
  }
  #content .md-props-entry svg {
    width: 14px; height: 14px; fill: none; stroke: currentColor; stroke-width: 2;
    stroke-linecap: round;
  }
  #content .md-props-entry:hover, #content .md-props-entry:focus-visible {
    border-color: var(--blue); color: var(--blue);
  }
  #content .md-props-entry:focus-visible {
    outline: var(--focus) solid var(--blue); outline-offset: var(--s1);
  }
  #content h2 { font-size: var(--large); margin: var(--s8) 0 var(--s3); font-weight: 600; line-height: 1.35; }
  #content h3, #content h4, #content h5, #content h6 { font-size: var(--body); margin: var(--s5) 0 var(--s2); font-weight: 600; }
  #content p { margin: 0 0 var(--s5); }
  #content ul, #content ol { margin: 0 0 var(--s5); padding-left: var(--s6); }
  #content li { padding-left: var(--s1); margin-bottom: var(--s2); }
  #content li::marker { color: var(--muted); }
  #content li:has(> input[type="checkbox"]) { list-style: none; margin-left: calc(-1 * var(--s6)); }
  #content .callout {
    margin: var(--s6) 0; padding: var(--s3) var(--s4);
    border-left: 3px solid var(--callout-accent, var(--blue));
    border-radius: var(--small-r); background: var(--callout-bg, var(--blue-soft));
  }
  #content [data-callout-group="blue"] { --callout-accent: var(--blue); --callout-bg: var(--blue-soft); }
  #content [data-callout-group="green"] { --callout-accent: var(--green); --callout-bg: var(--callout-green-bg); }
  #content [data-callout-group="amber"] { --callout-accent: var(--callout-amber-accent); --callout-bg: var(--callout-amber-bg); }
  #content [data-callout-group="red"] { --callout-accent: var(--danger); --callout-bg: var(--callout-red-bg); }
  #content [data-callout-group="gray"] { --callout-accent: var(--muted); --callout-bg: var(--nav); }
  #content .callout-title {
    display: flex; align-items: center; gap: var(--s2);
    font-weight: 600; color: var(--callout-accent); font-size: var(--small);
  }
  #content .callout-title svg { width: var(--body); height: var(--body); flex: none; }
  #content details.callout > summary.callout-title { cursor: pointer; list-style: none; }
  #content details.callout > summary.callout-title::-webkit-details-marker { display: none; }
  #content details.callout > summary.callout-title::after {
    content: ''; margin-left: auto; width: 7px; height: 7px;
    border: solid currentColor; border-width: 0 1.7px 1.7px 0;
    transform: rotate(-45deg); transition: transform var(--ease, 180ms);
  }
  #content details.callout[open] > summary.callout-title::after { transform: rotate(45deg); }
  #content details.callout > summary.callout-title { margin-bottom: 0; }
  #content details.callout[open] > .callout-content { margin-top: var(--s2); }
  #content .callout-content > :last-child { margin-bottom: 0; }
  #content blockquote {
    margin: var(--s6) 0; padding: var(--s4) var(--s5);
    border-left: var(--focus) solid var(--blue); border-radius: 0 var(--small-r) var(--small-r) 0;
    background: var(--blue-soft); color: var(--ink); font-size: var(--small);
  }
  #content code {
    background: var(--nav); padding: var(--s1); border-radius: var(--s1);
    font-size: var(--small); font-family: var(--mono);
  }
  #content pre {
    background: var(--nav); padding: var(--s4); border-radius: var(--small-r);
    overflow: auto; margin: 0 0 var(--s5);
  }
  #content pre code { background: none; padding: 0; }
  #content .md-code { position: relative; margin: var(--s4) 0; }
  #content .md-code>pre { margin: 0; padding-top: calc(var(--s4) + var(--s6)); }
  #content .md-code-bar {
    position: absolute; z-index: 1; top: var(--s2); right: var(--s2); left: var(--s3);
    display: flex; align-items: center; justify-content: flex-end; gap: var(--s1);
    pointer-events: none;
  }
  #content .md-code-bar button {
    pointer-events: auto; display: inline-flex; align-items: center; min-height: 28px;
    padding: 0 var(--s2); border: 0; border-radius: var(--pill);
    background: transparent; color: var(--muted); font: inherit; font-size: var(--caption);
  }
  #content .md-code-bar button:focus-visible {
    outline: var(--focus) solid var(--blue); outline-offset: var(--s1);
  }
  #content .md-code-bar .md-code-language {
    margin-right: auto; padding-left: var(--s1); font-family: var(--mono);
  }
  #content .md-code-bar .md-code-copy { cursor: pointer; }
  #content pre [data-simple-code-editable="true"] {
    outline: none; caret-color: var(--blue); user-select: text;
  }
  #content .katex-display { overflow-x: auto; overflow-y: hidden; padding: var(--s1) 0; }
  #content .math-error, #content .mermaid-error {
    color: var(--muted); border-left: var(--focus) solid var(--blue);
    background: var(--blue-soft); padding: var(--s2) var(--s3); border-radius: var(--small-r);
  }
  #content .mermaid-block { overflow-x: auto; margin: 0 0 var(--s5); }
  #content .mermaid-block .mermaid-source { display: none; }
  #content .mermaid-block.md-code .mermaid-source { display: block; }
  #content .mermaid-block.md-code .mermaid-rendered,
  #content .mermaid-block.md-code .mermaid-error { display: none; }
  #content .mermaid-block .mermaid-rendered svg { max-width: 100%; height: auto; }
  #content table {
    border-collapse: separate; border-spacing: 0; margin: 0 0 var(--s5);
    font-size: var(--caption); border: var(--stroke) solid var(--line);
    border-radius: var(--small-r); overflow: hidden; width: 100%;
  }
  #content th, #content td {
    border-bottom: var(--stroke) solid var(--line); border-right: var(--stroke) solid var(--line);
    padding: var(--s2) var(--s3); text-align: left;
  }
  #content th:last-child, #content td:last-child { border-right: none; }
  #content tbody tr:last-child td { border-bottom: none; }
  #content th { background: var(--nav); font-weight: 600; color: var(--ink); }
  #content [data-simple-table-editable="true"] { outline: none; cursor: text; }
  #content [data-simple-table-editable="true"]:focus { outline: none; background: var(--blue-soft); }
  #content .preview-edit-hint {
    display: block; margin: 0 0 var(--s4); color: var(--muted);
    font-size: var(--caption); line-height: var(--leading);
  }
  /* v2.113 标题折叠：颜色 / 尺寸 / 圆角只用 v2 共享 token（与原型 .fold-heading 同源）。 */
  #content .fold-heading.is-folded { color: var(--muted); }
  #content .fold-heading .fold-toggle {
    display: inline-grid; place-items: center; vertical-align: middle;
    width: calc(var(--touch) - var(--s3)); height: calc(var(--touch) - var(--s3));
    min-height: 0; margin-inline-end: var(--s1); padding: 0;
    border: 0; border-radius: var(--pill);
    background: var(--nav); color: var(--muted); cursor: pointer;
    user-select: none; -webkit-user-select: none;
  }
  #content .fold-heading .fold-toggle:hover,
  #content .fold-heading .fold-toggle:focus-visible { background: var(--blue-soft); color: var(--blue); }
  #content .fold-heading .fold-toggle:focus-visible {
    outline: var(--focus) solid var(--blue); outline-offset: var(--s1);
  }
  #content .fold-heading .fold-toggle svg {
    width: var(--s4); height: var(--s4); fill: none; stroke: currentColor;
    stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round;
    transition: transform var(--ease, 180ms ease);
  }
  #content .fold-heading .fold-toggle[aria-expanded="false"] svg { transform: rotate(-90deg); }
  #content .fold-hidden { display: none !important; }
  /* v2.114 遮住再加：等宽色块只用 v2 共享 token 派生，深浅色自动适配（与原型同源）。 */
  #content .cover-target { cursor: pointer; }
  #content .cover-hidden-el {
    color: transparent !important;
    background: color-mix(in srgb, var(--muted) 24%, var(--paper));
    border-radius: var(--s1);
    box-shadow: 0 0 0 var(--s1) color-mix(in srgb, var(--muted) 24%, var(--paper));
    user-select: none; -webkit-user-select: none; text-shadow: none;
  }
  #content .cover-hidden-el * {
    color: transparent !important; text-decoration-color: transparent !important;
  }
  #content .cover-hidden-el:focus-visible {
    outline: var(--focus) solid var(--blue); outline-offset: var(--s1);
  }
  @media (prefers-reduced-motion: reduce) {
    #content .fold-heading .fold-toggle svg { transition: none; }
  }
  #content hr { border: none; border-top: var(--stroke) solid var(--line); margin: var(--s8) 0; }
  #content img { max-width: 100%; border-radius: var(--small-r); }
  #content img.preview-local-image {
    display: block; max-height: var(--preview-image-max-height, none);
    width: auto; height: auto; object-fit: contain; cursor: zoom-in;
  }
  #content img.preview-local-image:focus-visible { outline: var(--focus) solid var(--blue); outline-offset: var(--s1); }
  /* v2.49 49.1：编辑态点按选中描边（本地图与外链图统一），颜色/圆角只走 token（硬约束 17）。 */
  #content img.preview-image-selected {
    outline: var(--focus) solid var(--blue);
    outline-offset: var(--s1);
    border-radius: var(--small-r);
  }
  .image-viewer {
    position: fixed; inset: 0; z-index: 10; display: flex; flex-direction: column;
    gap: var(--s3); padding: var(--s4); box-sizing: border-box;
    background: var(--image-viewer-bg);
  }
  .image-viewer.hidden { display: none; }
  .image-viewer-toolbar { display: flex; justify-content: flex-end; gap: var(--s2); flex: none; }
  .image-viewer-toolbar button {
    min-height: var(--touch); padding: 0 var(--s3); border: var(--stroke) solid var(--line);
    border-radius: var(--small-r); background: var(--paper); color: var(--ink);
    font: inherit;
  }
  .image-viewer-toolbar button:disabled { opacity: .45; }
  .image-viewer-toolbar button[hidden] { display: none; }
  .image-viewer-scroll { flex: 1; min-height: 0; overflow: auto; overscroll-behavior: contain; }
  #image-viewer-full { display: block; max-width: 100%; width: auto; height: auto; margin: 0 auto; }
  /* v2.15 图片 AI 工具箱：OCR 结果面板与超分保存条（浮层，不与滚动区抢空间）。 */
  .image-viewer-panel {
    flex: none; max-height: 40%; overflow: auto; overscroll-behavior: contain;
    display: flex; flex-direction: column; gap: var(--s2);
    padding: var(--s3); border: var(--stroke) solid var(--line);
    border-radius: var(--small-r); background: var(--paper); color: var(--ink);
  }
  .image-viewer-panel.hidden { display: none; }
  .image-viewer-panel-bar { display: flex; align-items: center; gap: var(--s2); flex: none; }
  .image-viewer-panel-bar span { font-size: var(--small); color: var(--muted); flex: 1; }
  .image-viewer-panel-bar button {
    min-height: var(--touch); padding: 0 var(--s3); border: var(--stroke) solid var(--line);
    border-radius: var(--small-r); background: var(--paper); color: var(--ink);
    font: inherit; font-size: var(--small);
  }
  .image-viewer-panel-bar button:disabled { opacity: .45; }
  .image-viewer-panel-bar button[hidden] { display: none; }
  #image-viewer-ocr-text {
    margin: 0; white-space: pre-wrap; word-break: break-word;
    font: inherit; font-size: var(--body); line-height: var(--leading);
  }
  #image-viewer-ocr-text.hidden { display: none; }
  #content a { color: var(--blue); text-decoration: none; }
  #content input[type="checkbox"] { accent-color: var(--blue); width: 15px; height: 15px; vertical-align: -2px; margin-right: var(--s1); }
  /* 空笔记干净空白（v2.19，用户 2026-12-02 拍板）：两态均不显示占位文字——
     主流笔记（Apple 备忘录 / Obsidian / OneNote）空笔记即干净空白，本 App 专业模式亦然；
     v1.83「空笔记」状态标签文案与 v1.98 品牌蓝占位一并撤销。
     可编辑空态仍是打字起点：贴顶左对齐（2026-11-09 修复语义保留），
     min-height 保住光标行与点按热区；只读空态渲染为空白。 */
  #content .empty[contenteditable="true"] { color: var(--ink); font-size: var(--body); line-height: var(--leading); min-height: var(--body); }
  #content .preview-source-block.simple-block-active > * {
    outline: var(--stroke) solid var(--blue); outline-offset: var(--stroke);
  }

  /* v2.34 34.5 沉浸阅读只读态：不进入编辑、不放光标、隐藏编辑高亮与简单模式提示。
     长按选字是系统 selection 行为，不受 user:none 影响（只关掉 contenteditable 的编辑手势）。 */
  #content.immersive-reading [contenteditable] {
    caret-color: transparent;
  }
  #content.immersive-reading [contenteditable]:focus {
    outline: none;
  }
  #content.immersive-reading .preview-source-block.simple-block-active > * {
    outline: none;
  }
  #content.immersive-reading [data-simple-mode-hint]::after {
    display: none;
  }
  /* v2.86 演示状态：只显示当前页；正文居中限行宽；页内可滚动时底部渐隐；禁选区 / 长按选字；
     标签、属性入口与 frontmatter 不在演示中显示，也不响应任何交互。 */
  #content.presentation-mode {
    user-select: none; -webkit-user-select: none; -webkit-touch-callout: none;
    overscroll-behavior: none;
  }
  #content.presentation-mode .preview-body {
    max-width: var(--reading-width, 760px); margin-left: auto; margin-right: auto;
  }
  #content.presentation-mode .presentation-hidden { display: none !important; }
  #content.presentation-mode .note-tags,
  #content.presentation-mode .md-props-entry { display: none !important; }
  #content.presentation-mode [contenteditable] { caret-color: transparent; }
  #content.presentation-mode [contenteditable]:focus { outline: none; }
  #content.presentation-mode .preview-source-block.simple-block-active > * { outline: none; }
  #content.presentation-mode [data-simple-mode-hint]::after { display: none; }
  #content.presentation-mode .note-tag,
  #content.presentation-mode .md-props-entry,
  #content.presentation-mode .callout-title,
  #content.presentation-mode .katex,
  #content.presentation-mode .math-error { cursor: default; }
  #content.presentation-mode.presentation-scrollable:not(.presentation-at-bottom) {
    -webkit-mask-image: linear-gradient(to bottom, #000 calc(100% - var(--s12)), transparent 100%);
    mask-image: linear-gradient(to bottom, #000 calc(100% - var(--s12)), transparent 100%);
  }

  /* 屏蔽元素（标签 chip / 属性入口 / 提示块标题 / 公式）沉浸中不响应，给出默认光标。 */
  #content.immersive-reading .note-tag,
  #content.immersive-reading .md-props-entry,
  #content.immersive-reading .callout-title,
  #content.immersive-reading .katex,
  #content.immersive-reading .math-error {
    cursor: default;
  }

  /* v1.94 94.2：打印媒体适配（ArkWeb 官方 createPdf 引擎）。
     Chromium print 管线按纸宽（A4 = 8.27in = 793.92 CSS px）重新布局整篇文档，
     因此必须解除视口应用布局的约束：body 锁 height:100% + overflow:hidden，
     #content 内部滚动——否则 print 认为可视高度只有一屏，内容会被截断成第一页。
     分页控制用 CSS Fragmentation：行级断页 + orphans/widows + break-inside/after。 */
  @media print {
    html, body {
      height: auto; overflow: visible; background: var(--paper);
    }
    body { display: block; }
    #content {
      flex: none; height: auto; min-height: 0; overflow: visible;
      /* 纸宽 793.92 CSS px 下重新取内边距：视口口径的 24/40/64 在纸面上过窄且不对称 */
      padding: 0 48px;
    }
    /* 正文缩放（zoom）在 print 下会破坏 Chromium 的分页计算，强制 1 */
    #content .preview-body { zoom: 1; }
    /* 视口专属的浮层与控件在纸面无意义；折叠只是本次会话显示态，导出不折叠 */
    #preview-zoom-controls, #image-viewer, #content .fold-toggle { display: none !important; }
    #content .fold-hidden { display: block !important; }
    #content .cover-hidden-el, #content .cover-hidden-el * {
      color: inherit !important; background: none !important;
      box-shadow: none !important; text-decoration-color: inherit !important;
      user-select: auto; -webkit-user-select: auto;
    }
    /* 标题不与后文分离（53.7 的诉求交给原生分页实现） */
    #content h1, #content h2, #content h3,
    #content h4, #content h5, #content h6 { break-after: avoid; page-break-after: avoid; }
    /* 图 / 表 / 代码块 / 提示块整体不切 */
    #content pre, #content table, #content img,
    #content figure, #content .callout, #content .mermaid {
      break-inside: avoid; page-break-inside: avoid;
    }
    #content tr { break-inside: avoid; page-break-inside: avoid; }
    /* 段落首尾不留孤行（CSS Fragmentation 标准属性） */
    #content p, #content li, #content blockquote { orphans: 2; widows: 2; }
    /* 水印：视口态是 fixed 末页徽标（53.13），print 下 fixed 会每页重复，
       改为整篇末尾一次的静态页脚，与长图链路一致 */
    #content .share-watermark {
      position: static !important; display: block !important;
      right: auto; bottom: auto; margin: var(--s8) 0 0; padding: var(--s3) 0 0;
      border-top: var(--stroke) solid var(--line);
      background: transparent; border-radius: 0; text-align: right; overflow-wrap: anywhere;
      break-inside: avoid; page-break-inside: avoid;
    }
  }
</style>
<style>
${katexCss}
</style>
</head>
<body>
<div id="content"></div>
<div id="preview-zoom-controls" class="preview-zoom" role="group" aria-label="预览正文缩放" hidden>
  <select id="preview-zoom-select" aria-label="正文缩放比例">
${previewZoomOptions}
  </select>
  <button id="preview-zoom-reset" type="button" title="恢复 100%" aria-label="恢复正文至 100%" hidden>
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d="M4 10a8 8 0 1 1 1 8M4 4v6h6"/>
    </svg>
  </button>
</div>
<div id="image-viewer" class="image-viewer hidden" role="dialog" aria-modal="true" aria-label="完整图片">
  <div class="image-viewer-toolbar">
    <button id="image-viewer-ocr" type="button" title="识别图片中的文字" hidden>提取文字</button>
    <button id="image-viewer-superres" type="button" title="增强图片清晰度" hidden>增强清晰度</button>
    <button id="image-viewer-close" type="button">关闭图片</button>
  </div>
  <div id="image-viewer-scroll" class="image-viewer-scroll" tabindex="0" aria-label="完整图片，可滚动查看">
    <img id="image-viewer-full" alt="">
  </div>
  <div id="image-viewer-ocr-panel" class="image-viewer-panel hidden" role="region" aria-label="文字识别结果">
    <div class="image-viewer-panel-bar">
      <span id="image-viewer-ocr-status">识别中…</span>
      <button id="image-viewer-ocr-copy" type="button" disabled>复制</button>
      <button id="image-viewer-ocr-insert" type="button" disabled>插入笔记</button>
      <button id="image-viewer-ocr-close" type="button">收起</button>
    </div>
    <pre id="image-viewer-ocr-text" class="hidden"></pre>
  </div>
  <div id="image-viewer-superres-bar" class="image-viewer-panel hidden" role="region" aria-label="增强结果">
    <div class="image-viewer-panel-bar">
      <span id="image-viewer-superres-status">增强中…</span>
      <button id="image-viewer-superres-save" type="button" hidden>保存增强版</button>
      <button id="image-viewer-superres-cancel" type="button">取消</button>
    </div>
  </div>
</div>
<script>
${safe}
</script>
</body>
</html>
`

fs.mkdirSync(outDir, { recursive: true })
fs.cpSync(path.join(katexDist, 'fonts'), path.join(outDir, 'fonts'), { recursive: true })
const outFile = path.join(outDir, 'index.html')
fs.writeFileSync(outFile, html, 'utf8')
console.log(`written ${outFile} (${(Buffer.byteLength(html, 'utf8') / 1024).toFixed(0)} KB)`)
