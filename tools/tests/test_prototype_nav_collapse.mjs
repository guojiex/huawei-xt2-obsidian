import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

// v2.20 目录栏单手收起：v2 原型（?ui=2）行为锚点回归。
// 规格：docs/prototype/v2/目录栏单手收起设计.md；原生侧对应 test_nav_dock_handle.mjs。
const prototype = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

test('prototype defines the arm and dock-pull thresholds from the spec (48 / 8)', () => {
  assert.match(prototype, /const NAV_COLLAPSE_PULL=48,NAV_PULL_SLOP=8;/);
});

test('prototype arms collapse past the nav minimum and announces it to screen readers', () => {
  assert.match(prototype, /function armNavCollapse\(raw\)\{/);
  assert.match(prototype, /raw<splitMetrics\(\)\.minNav-NAV_COLLAPSE_PULL/);
  assert.match(prototype, /splitDrag\.handle\.classList\.toggle\('collapse-armed',armed\)/);
  assert.match(prototype, /if\(armed\)splitDrag\.handle\.setAttribute\('aria-valuetext','松手收起目录'\)/);
});

test('prototype collapse and expand keep the same nav-hidden state as the hamburger', () => {
  assert.match(prototype, /function collapseNav\(handle,fromKeyboard\)\{\$\('window'\)\.classList\.add\('nav-hidden'\)/);
  assert.match(prototype, /function expandNav\(handle,fromKeyboard\)\{\$\('window'\)\.classList\.remove\('nav-hidden'\)/);
  assert.match(prototype, /function navDocked\(\)\{return !phone&&!focused&&!settingsOpen&&\$\('window'\)\.classList\.contains\('nav-hidden'\);\}/);
});

test('prototype docked handle repaints the nav splitter and pulls out from the left edge', () => {
  assert.match(prototype, /function paintNavDock\(handle,docked\)\{/);
  assert.match(prototype, /function pullNavOut\(handle,e\)\{/);
  assert.match(prototype, /widths\.nav=Math\.max\(m0\.minNav,e\.clientX-left\)\/m0\.w/);
});

test('prototype commits collapse on release and restores the pre-drag width', () => {
  assert.match(prototype, /if\(kind==='nav'&&collapse\)\{widths\.nav=initial;saveWidths\(\);collapseNav\(handle,false\);return;\}/);
});

test('prototype keyboard collapses at the nav minimum via ArrowLeft or Home', () => {
  assert.match(prototype,
    /if\(kind==='nav'&&\(e\.key==='ArrowLeft'\|\|e\.key==='Home'\)&&current<=range\.min\+1\)\{e\.preventDefault\(\);collapseNav\(handle,true\);return;\}/);
});

test('prototype closes the single-screen drawer on blank-area taps inside the file list (20.6)', () => {
  // 三个侧栏面板都挂委托 click：文件 / 标签 / 章节。
  assert.match(prototype,
    /\['filesPanel','tagsPanel','chaptersPanel'\]\.forEach\(id=>\{\$\(id\)\.addEventListener\('click',/);
  // 仅 phone + nav-open 态生效（镜像遮罩的门控，写成提前 return）。
  assert.match(prototype,
    /if\(!\$\('window'\)\.classList\.contains\('phone'\)\|\|!\$\('window'\)\.classList\.contains\('nav-open'\)\)return;/);
  // 命中交互元素（行 / 区头 / 链接 / 输入）不收起。
  assert.match(prototype,
    /if\(e\.target\.closest\('button,summary,a,input,select,textarea'\)\)return;/);
  // 空白点按走遮罩同一条收起链：汉堡 onclick + 焦点回汉堡 + URL 同步。
  assert.match(prototype,
    /\$\(id\)\.addEventListener\('click',e=>\{.*e\.stopPropagation\(\);\$\('menu'\)\.onclick\(\);\$\('menu'\)\.focus\(\{preventScroll:true\}\);syncUrl\('replace'\);\}/);
});
