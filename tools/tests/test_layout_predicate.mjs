import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

const predicateUrl = new URL('../../entry/src/main/ets/common/LayoutPredicate.ets', import.meta.url);
const source = fs.readFileSync(predicateUrl, 'utf8');
const code = transformSync(source, { loader: 'ts', format: 'cjs' }).code;
const module = { exports: {} };
vm.runInContext(code, vm.createContext({ module, exports: module.exports }));
const { COMPACT_WINDOW_HEIGHT_VP, isCompactWindowHeight, isShareSheetLayout } = module.exports;

test('compact threshold stays at the shared 480vp contract', () => {
  assert.equal(COMPACT_WINDOW_HEIGHT_VP, 480);
});

test('isCompactWindowHeight only true for a measured positive height below 480', () => {
  assert.equal(isCompactWindowHeight(0), false, 'unknown height (0) is not compact');
  assert.equal(isCompactWindowHeight(-1), false, 'negative height is not compact');
  assert.equal(isCompactWindowHeight(1), true);
  assert.equal(isCompactWindowHeight(479), true);
  assert.equal(isCompactWindowHeight(480), false, 'threshold itself is not compact (exclusive upper bound)');
  assert.equal(isCompactWindowHeight(481), false);
  assert.equal(isCompactWindowHeight(900), false);
});

test('isShareSheetLayout mirrors the original inline OR predicate', () => {
  // single-screen dominates regardless of height
  assert.equal(isShareSheetLayout(true, 0), true);
  assert.equal(isShareSheetLayout(true, 900), true);
  // compact height triggers sheet even when parent says not single-screen
  assert.equal(isShareSheetLayout(false, 479), true);
  assert.equal(isShareSheetLayout(false, 1), true);
  // neither condition: regular layout
  assert.equal(isShareSheetLayout(false, 0), false, 'unknown height must not be misread as compact');
  assert.equal(isShareSheetLayout(false, 480), false);
  assert.equal(isShareSheetLayout(false, 900), false);
});

test('ShareFlowPanel routes every shareSheet decision through the shared predicate', () => {
  const panel = fs.readFileSync(
    new URL('../../entry/src/main/ets/components/ShareFlowPanel.ets', import.meta.url), 'utf8');
  const callSites = panel.match(/const shareSheet: boolean = isShareSheetLayout\(/g) ?? [];
  assert.equal(callSites.length, 6, 'all six shareSheet call sites must use the shared predicate');
  assert.doesNotMatch(panel, /windowHeightVp < 480/, 'no inline 480 threshold may remain in the panel');
  assert.doesNotMatch(panel, /const shareSheet: boolean = this\.isSingleScreenLayout\(\) \|\|/,
    'the old inline OR predicate must be fully removed');
  assert.match(panel, /import \{ isShareSheetLayout \} from '\.\.\/common\/LayoutPredicate';/);
});

test('AgentWorkspace reuses the shared compact-height predicate with no inline 480', () => {
  const workspace = fs.readFileSync(
    new URL('../../entry/src/main/ets/components/AgentWorkspace.ets', import.meta.url), 'utf8');
  assert.match(workspace, /import \{ isCompactWindowHeight \} from '\.\.\/common\/LayoutPredicate';/);
  assert.match(workspace, /isCompactWindowHeight\(this\.windowHeightVp\)/);
  assert.doesNotMatch(workspace, /windowHeightVp < 480/, 'no inline 480 threshold may remain in the workspace');
});
