import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v2.44 原生侧内容关键线（AW-02）：可见内容（图标字形 / 胶囊边框 / 路径文字）
// 全断点落在统一关键线 K=16vp；48vp 隐形触控容器不参与视觉对齐。
const index = readSourceFile(
  new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const tokens = readSourceFile(
  new URL('../../entry/src/main/ets/common/Tokens.ets', import.meta.url));
const openPage = readSourceFile(
  new URL('../../entry/src/main/ets/pages/MarkdownFileOpenPage.ets', import.meta.url));
const paneHeadSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePaneHead.ets', import.meta.url));
const paneTitleSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspacePaneTitle.ets', import.meta.url));
const appbarSource = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceAppbar.ets', import.meta.url));

const tokenNumber = (name) => {
  const m = tokens.match(new RegExp(`static readonly ${name}:\\s*number\\s*=\\s*(\\d+)`));
  assert.ok(m, `token ${name} must exist in Tokens.ets`);
  return Number(m[1]);
};

test('Appbar 水平内距恒 Space.s1，垂直避让表达式零改动', () => {
  const appbar = appbarSource;
  assert.ok(appbar.includes('struct WorkspaceAppbar'));
  assert.match(appbar,
    /\.padding\(\{\s*left:\s*Space\.s1,\s*right:\s*Space\.s1,\s*top:\s*this\.statusBarClearance\s*\}\)/,
    'Appbar 水平内距必须恒为 Space.s1（v2.44），top 仍走沉浸门控避让');
  assert.match(appbar,
    /\.height\(this\.appbarHeight \+ this\.statusBarClearance\)/,
    'Appbar 高度表达式保持 v2.42 门控语义不变');
  assert.doesNotMatch(appbar, /left:\s*this\.workspaceGutter\(\)/,
    'Appbar 不得再消费断点 gutter 做水平内距');
  assert.match(index, /appbarHeight: this\.appbarHeightVp\(\),\s*statusBarClearance: this\.statusBarClearanceVp\(\),/);
});

test('PaneHead 左 s3 让胶囊边框落 K=16vp，右侧保留断点 gutter', () => {
  const paneHead = paneHeadSource;
  assert.ok(paneHead.includes('struct WorkspacePaneHead'));
  assert.match(paneHead,
    /\.padding\(\{\s*left:\s*Space\.s3,\s*right:\s*this\.gutter\s*\}\)/,
    'PaneHead 左内距 Space.s3（+胶囊自身 s1 = 16vp 关键线），右内距保留 gutter');
  assert.match(index, /gutter: this\.workspaceGutter\(\),/, 'Index 适配层仍传断点 gutter');
  // 胶囊自身 Space.s1 内距是关键线推算的一环，必须保留。
  assert.match(paneHead, /\.padding\(Space\.s1\)/);
});

test('PaneTitle 路径文字保持 Space.s4 关键线基准，本版零改动', () => {
  const paneTitle = paneTitleSource;
  assert.ok(paneTitle.includes('struct WorkspacePaneTitle'));
  assert.match(paneTitle, /\.padding\(\{\s*left:\s*Space\.s4,\s*right:\s*Space\.s1\s*\}\)/,
    '路径文字左缘恒 16vp，是统一关键线 K 的锚点');
});

test('workspaceGutter 方法保留：MarkdownFileOpenPage 仍有独立 gutter 表面', () => {
  assert.match(index,
    /private workspaceGutter\(\): number \{[\s\S]*?return Space\.s2;[\s\S]*?return this\.breakpoint === Breakpoint\.MD \? Space\.s3 : Space\.s5;/,
    'Index.workspaceGutter 三断点分支必须保留（PaneHead 右侧与独立页面仍在用）');
  assert.match(openPage, /workspaceGutter\(\)[\s\S]*?Space\.s2[\s\S]*?Space\.s3[\s\S]*?Space\.s5/,
    'MarkdownFileOpenPage 独立 gutter 表面不在 v2.44 范围内，必须原样保留');
});

test('关键线算术：s3+s1 = s4 = 16vp，图标字形与 K 的残差不超过 2vp', () => {
  const s1 = tokenNumber('s1');
  const s3 = tokenNumber('s3');
  const s4 = tokenNumber('s4');
  const s5 = tokenNumber('s5');
  const touch = tokenNumber('touch');
  assert.equal(s1, 4);
  assert.equal(s3, 12);
  assert.equal(s4, 16);
  assert.equal(s5, 20);
  assert.equal(touch, 48);
  // 胶囊边框 = PaneHead 左 s3 + 胶囊自身 s1；路径文字 = s4；二者必须精确相等。
  assert.equal(s3 + s1, s4);
  // 图标字形 = Appbar 左 s1 + 48vp 热区内 20vp 图标的居中余量 (48-20)/2 = 18vp。
  const glyphEdge = s1 + (touch - s5) / 2;
  assert.equal(glyphEdge, 18);
  assert.ok(Math.abs(glyphEdge - s4) <= 2,
    '原生 20vp 图标与原型 24px 图标的既有尺寸差，使字形距 K 残差 ≤2vp（栅格内最优）');
});
