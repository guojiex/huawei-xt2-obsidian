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
