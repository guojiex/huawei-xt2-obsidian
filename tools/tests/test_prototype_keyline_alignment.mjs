import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v2.44 内容关键线（AW-01）：可见内容（图标字形 / 胶囊边框 / 路径文字）在全断点
// 落在同一条 K=16px 关键线；48px 触控热区是隐形容器，可向屏缘探出，不参与视觉对齐。
const prototype = readSourceFile(
  new URL('../../docs/prototype/v2/index.html', import.meta.url));

test('topbar keeps a constant s1 gutter so the icon glyph lands on the 16px keyline', () => {
  // 通用规则（line 202 拆分后）：topbar 不再消费断点变量 --workspace-gutter，恒 s1。
  assert.match(prototype,
    /\.window \.workspace>\.topbar\{padding-left:var\(--s1\);padding-right:var\(--s1\)\}/);
  // phone 特化规则（原 padding: s1 s2）水平内距一并收敛为 s1，垂直仍是 s1。
  assert.match(prototype,
    /\.window\.phone \.topbar\{display:flex;flex-wrap:nowrap;gap:var\(--s1\);padding:var\(--s1\);min-width:0\}/);
  // 反向守卫：topbar 选择器不得再挂回断点 gutter 变量。
  const gutterRule = prototype.match(/\.window[^{]*\.topbar[^{]*\{[^}]*--workspace-gutter[^}]*\}/);
  assert.equal(gutterRule, null, 'topbar 不得再用 --workspace-gutter 做内距');
});

test('pane-label shifts to a left s3 gutter so the seg capsule border lands on the 16px keyline', () => {
  assert.match(prototype,
    /\.window \.panes \.pane-label\{padding-left:var\(--s3\);padding-right:var\(--workspace-gutter\)\}/);
  // seg 自带 padding s1（既有规则，本版不动），12 + 4 = 16 落 K；断言该锚点仍在。
  assert.match(prototype, /\.seg\{display:flex;gap:var\(--s1\);background:var\(--nav\);padding:var\(--s1\);/);
});

test('pane note title stays on the s4 text keyline as the alignment anchor', () => {
  // 路径文字本就 padding 0 s4=16px，是 K 的基准锚点，本版零改动。
  assert.match(prototype,
    /\.pane-note-title\{font-size:var\(--caption\);line-height:1\.6;padding:var\(--s1\) var\(--s4\);/);
});

test('keyline arithmetic: glyph, capsule border and text all resolve to 16px', () => {
  // 把 token 值从样式表抽出来做一次真实推算，防止后续改 token 时三条线静默漂移。
  const token = (name) => {
    const m = prototype.match(new RegExp(`${name.replace(/--/, '--')}:([0-9.]+)px`));
    assert.ok(m, `token ${name} must be declared in px`);
    return Number(m[1]);
  };
  const s1 = token('--s1');
  const s3 = token('--s3');
  const s4 = token('--s4');
  const touch = token('--touch');
  // .icon 热区 touch=48，内部 padding s3=12，字形左缘 = topbar 内距 s1 + 图标内距 s3。
  const glyphEdge = s1 + s3;
  // .pane-label 左内距 s3 + .seg 自身 padding s1 = 胶囊边框左缘。
  const capsuleEdge = s3 + s1;
  // 路径文字左缘 = pane-note-title 水平内距 s4。
  const textEdge = s4;
  assert.equal(touch, 48);
  assert.equal(glyphEdge, 16);
  assert.equal(capsuleEdge, 16);
  assert.equal(textEdge, 16);
});
