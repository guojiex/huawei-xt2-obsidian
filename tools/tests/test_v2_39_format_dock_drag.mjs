// v2.39 原型契约：设置-格式栏排序从上下箭头改为拖动手柄，
// 设置行序必须与编辑格式栏的真实顺序一致（可见行按偏好序前置、隐藏行沉底）。
// 只读取 docs/prototype/v2/index.html 静态结构与函数字面量，不依赖浏览器。
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const html = fs.readFileSync(
  new URL('../../docs/prototype/v2/index.html', import.meta.url), 'utf8');

const FORMAT_DOCK_IDS = ['bold', 'italic', 'list', 'task', 'table', 'image', 'camera'];

test('v2.39 removes every v2.36 up/down arrow control from the format dock', () => {
  assert.ok(!html.includes('dock-move'), 'dock-move 类必须全部删除');
  assert.ok(!html.includes('data-dock-move'), '上下箭头的 data-dock-move 属性必须删除');
  assert.ok(!/data-dock-target=/.test(html), '箭头按钮的 data-dock-target 属性必须删除');
  assert.ok(!/formatDockVisibleOrder/.test(html), '旧箭头重排逻辑不得残留');
});

test('v2.39 defines a drag handle style and seven static handles, one per dock row', () => {
  assert.match(html, /\.dock-handle\{[^}]*cursor:grab/);
  assert.match(html, /\.dock-handle::before\{/);
  assert.match(html, /\.format-dock-row\.dock-dragging\{opacity:\.5\}/);
  assert.match(html, /\.format-dock-row\.dock-dragover\{/);
  const handles = html.match(/class="dock-handle"/g) ?? [];
  assert.equal(handles.length, 7);
  for (const id of FORMAT_DOCK_IDS) {
    const rowPattern = new RegExp(
      `format-dock-row" data-dock-id="${id}"[\\s\\S]{0,260}?class="dock-handle"`);
    assert.match(html, rowPattern, `行 ${id} 必须以内置拖动手柄开头`);
  }
});

test('each dock row keeps its display toggle with the unchanged data-dock-id wiring', () => {
  for (const id of FORMAT_DOCK_IDS) {
    assert.match(html, new RegExp(`class="format-dock-toggle" data-dock-id="${id}"`));
  }
});

test('format dock state keeps the seven-id catalog and the unchanged localStorage key', () => {
  assert.match(html, /const formatDockAll=\['bold','italic','list','task','table','image','camera'\];/);
  assert.match(html, /const formatDockKey='xt2-format-dock-actions';/);
});

test('renderFormatDockSettings lays visible preference-ordered rows first and sinks hidden rows', () => {
  const fn = html.slice(html.indexOf('function renderFormatDockSettings()'),
    html.indexOf("document.addEventListener('change'"));
  assert.match(fn, /visible:formatDockActions\.includes\(id\)/);
  assert.match(fn, /formatDockActions\.indexOf\(a\.id\)-formatDockActions\.indexOf\(b\.id\)/);
  assert.match(fn, /formatDockAll\.indexOf\(a\.id\)-formatDockAll\.indexOf\(b\.id\)/);
  assert.match(fn, /group\.appendChild\(row\)/);
  assert.match(fn, /row\.classList\.toggle\('is-hidden',!entry\.visible\)/);
  assert.match(fn, /row\.setAttribute\('draggable',entry\.visible\?'true':'false'\)/);
  assert.match(fn, /handle\.setAttribute\('aria-disabled',entry\.visible\?'false':'true'\)/);
});

test('the prototype wires the full HTML5 drag lifecycle on document, scoped to the dock group', () => {
  assert.match(html, /let formatDockDragId=null;/);
  assert.match(html, /document\.addEventListener\('dragstart',event=>\{[\s\S]*?row\.getAttribute\('draggable'\)!=='true'/);
  assert.match(html, /formatDockDragId=row\.getAttribute\('data-dock-id'\);/);
  assert.match(html, /row\.classList\.add\('dock-dragging'\)/);
  assert.match(html, /document\.addEventListener\('dragover',event=>\{[\s\S]*?event\.preventDefault\(\)[\s\S]*?group\.insertBefore\(dragging,row\)/);
  assert.match(html, /document\.addEventListener\('drop',event=>\{/);
  assert.match(html, /const domVisible=Array\.prototype\.slice\.call\(group\.querySelectorAll\('\.format-dock-row'\)\)[\s\S]*?filter\(el=>!el\.classList\.contains\('is-hidden'\)\)/);
  assert.match(html, /formatDockActions=formatDockAll\.filter\(id=>domVisible\.indexOf\(id\)>=0\);/);
  assert.match(html, /saveFormatDockActions\(\);/);
  assert.match(html, /document\.addEventListener\('dragend',/);
  // 所有拖拽守卫都限定在 #formatDockGroup，避免与文件行拖拽（bindFileSwipe）串扰。
  const dragStart = html.slice(html.indexOf("document.addEventListener('dragstart'"),
    html.indexOf("document.addEventListener('dragover'"));
  assert.match(dragStart, /row\.closest\('#formatDockGroup'\)/);
});

test('toggle show/hide and reset behavior still persist through the same functions', () => {
  assert.match(html, /function saveFormatDockActions\(\)\{[\s\S]*?localStorage\.setItem\(formatDockKey,JSON\.stringify\(formatDockActions\)\)/);
  assert.match(html, /function loadFormatDockActions\(\)\{[\s\S]*?localStorage\.getItem\(formatDockKey\)/);
  assert.match(html, /formatDockActions=formatDockActions\.filter\(x=>x!==id\)/);
  assert.match(html, /formatDockActions=formatDockAll\.slice\(\);saveFormatDockActions\(\);/);
});

test('the setting note explains drag ordering instead of arrow buttons', () => {
  assert.match(html, /拖动手柄调整编辑栏按钮顺序，开关控制显示；Aa 菜单始终固定在首位。/);
});

// ── v2.46：排序行补动作按钮图形，逐位复刻编辑格式栏长相 ──

test('v2.46 every dock row carries one action visual between the handle and hs-main', () => {
  for (const id of FORMAT_DOCK_IDS) {
    // 行结构：dock-handle 结束后紧跟 dock-action-visual，再是 hs-main
    const rowPattern = new RegExp(
      `data-dock-id="${id}"><span class="dock-handle"[^>]*></span>` +
      `<span class="dock-action-visual[^"]*">[\\s\\S]*?</span><span class="hs-main">`);
    assert.match(html, rowPattern, `行 ${id} 必须在手柄与标题之间渲染动作图形`);
  }
  // 全组恰好七个图标位，不许多余实例
  const visuals = html.match(/class="dock-action-visual/g) ?? [];
  assert.equal(visuals.length, 7);
});

test('v2.46 glyph rows render B / I / ≡ with the same emphasis as the editor toolbar', () => {
  assert.match(html, /data-dock-id="bold"><span class="dock-handle"[^>]*><\/span><span class="dock-action-visual dock-glyph"><b>B<\/b><\/span>/);
  assert.match(html, /data-dock-id="italic"><span class="dock-handle"[^>]*><\/span><span class="dock-action-visual dock-glyph"><i>I<\/i><\/span>/);
  assert.match(html, /data-dock-id="list"><span class="dock-handle"[^>]*><\/span><span class="dock-action-visual dock-glyph">≡<\/span>/);
});

test('v2.46 icon rows embed inline SVG reused from existing toolbar artwork', () => {
  for (const id of ['task', 'table', 'image', 'camera']) {
    const pattern = new RegExp(
      `data-dock-id="${id}"><span class="dock-handle"[^>]*></span>` +
      `<span class="dock-action-visual"><svg viewBox="0 0 24 24"`);
    assert.match(html, pattern, `行 ${id} 必须用内联 SVG 图标`);
  }
  // 不引外部图片资源
  assert.ok(!/dock-action-visual[^<]*<img/.test(html), '图标位不得使用 img 外部资源');
});

test('v2.46 visual styling uses only root tokens and sinks with hidden rows', () => {
  assert.match(html, /\.dock-action-visual\{[^}]*width:var\(--touch\)[^}]*height:var\(--touch\)/);
  assert.match(html, /\.dock-action-visual svg\{[^}]*width:var\(--s5\)[^}]*height:var\(--s5\)/);
  assert.match(html, /\.dock-action-visual\{[^}]*color:var\(--muted\)/);
  // 隐藏沉底行的图标随 is-hidden 置灰
  assert.match(html, /\.format-dock-row\.is-hidden \.dock-action-visual\{[^}]*opacity:\.65\}/);
  // CSS 内不出现裸十六进制色值（硬约束 17 原型侧口径）
  const visualCss = html.slice(html.indexOf('.dock-action-visual{'),
    html.indexOf('.hs-demo{'));
  assert.ok(!/#[0-9a-fA-F]{3,6}/.test(visualCss), '图标位 CSS 不得写裸色值');
});

test('v2.46 reorder / persistence logic is untouched by the visual insertion', () => {
  // localStorage 键与 HTML5 拖拽生命周期仍在，图标位只是行内静态子元素
  assert.match(html, /const formatDockKey='xt2-format-dock-actions';/);
  assert.match(html, /document\.addEventListener\('dragstart',event=>\{/);
  assert.match(html, /document\.addEventListener\('drop',event=>\{/);
  assert.match(html, /group\.appendChild\(row\)/);
});
