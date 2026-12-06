/**
 * v1.10 基础无障碍 —— 对比度回归。
 *
 * 锁三件事：
 *  1. 测量函数本身正确（WCAG 相对亮度与对比度公式，用已知值校核）；
 *  2. 判定矩阵里所有 enforce 组合在浅色 / 深色下都达标（--check 退出码 0）；
 *  3. v2.26 起原设计层缺口已改 token 达标转 enforce；waived 只剩纯装饰分隔线 line 且必须带理由；
 *     浅色 token 与唯一设计真源原型 v2 的 :root 变量逐值一致（v2.26 新值），防止改 token 漏同步原型。
 *  4. v2.26 新增 cb_* 徽章（自身 alpha 浅底）与 graph_*（仅浅色、深空底）组合被矩阵锁定。
 *
 * 第 3 条为什么重要：token 的值必须来自设计稿，改它等于改设计。
 * 一旦有人顺手改了 token 却没同步原型，原型比对就会失败，不让两处悄悄漂移。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { parseColor, flatten, contrastRatio, run, MATRIX } from '../generators/check_contrast.mjs';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const proto = readFileSync(join(repoRoot, 'docs/prototype/v2/index.html'), 'utf8');

test('relative luminance and contrast follow the WCAG formula', () => {
  assert.equal(contrastRatio([255, 255, 255], [0, 0, 0]).toFixed(2), '21.00');
  assert.equal(contrastRatio([0, 0, 0], [255, 255, 255]).toFixed(2), '21.00');
  // WCAG 2.1 参考值：#777777 on white ≈ 4.48
  const grey = parseColor('#777777');
  assert.ok(Math.abs(contrastRatio(grey, [255, 255, 255]) - 4.48) < 0.02);
  // 同色对比度恒为 1
  assert.equal(contrastRatio(parseColor('#123456'), parseColor('#123456')).toFixed(2), '1.00');
});

test('alpha foreground is composited over the background, not ignored', () => {
  // #80000000 = alpha 128/255 的黑 → 压在白底上接近中灰（128/255 不是精确的一半，允许 1 的舍入）
  const composited = flatten(parseColor('#80000000'), [255, 255, 255, 1]);
  assert.deepEqual(composited.slice(0, 3), [127, 127, 127]);
  const half = flatten(parseColor('#CC000000'), [255, 255, 255, 1]);
  assert.ok(half[0] < 70, 'alpha 越大越接近前景色本身');
  // 全不透明时不参与合成
  const solid = flatten(parseColor('#101010'), [255, 255, 255, 1]);
  assert.deepEqual(solid.slice(0, 3), [16, 16, 16]);
});

test('every waived combination carries a written reason', () => {
  for (const entry of MATRIX) {
    const [fg, bg, , , status = 'enforce', reason = ''] = entry;
    if (status === 'waived') {
      assert.ok(reason.length > 0, `${fg} on ${bg} 标了 waived 却没写理由`);
    }
  }
});

test('all enforced combinations pass in both light and dark schemes', () => {
  const result = run();
  for (const [scheme, data] of Object.entries(result)) {
    const broken = data.rows.filter((r) => r.status === 'enforce' && !r.pass);
    assert.deepEqual(
      broken.map((r) => `${r.fg} on ${r.bg} = ${r.ratio}`),
      [],
      `${scheme} 仍有未达标且未豁免的组合`
    );
  }
  // 深色危险色已单独补齐：深色底上必须达到正文 4.5
  const darkDanger = result.dark.rows.find((r) => r.fg === 'danger' && r.bg === 'bg_page' && r.kind === 'body');
  assert.ok(darkDanger.ratio >= 4.5, `深色 danger on bg_page = ${darkDanger.ratio}`);
});

test('--check exits 0 and only the decorative divider stays waived', () => {
  const script = join(repoRoot, 'tools/generators/check_contrast.mjs');
  execFileSync(process.execPath, [script, '--check'], { stdio: 'pipe' });
  const result = run();
  const allRows = Object.values(result).flatMap((d) => d.rows);
  const waived = allRows.filter((r) => r.status === 'waived');
  // v2.26 整改后：唯一保留的豁免是纯装饰分隔线 line（WCAG 1.4.11 不适用），深浅各一条
  assert.deepEqual(
    waived.map((r) => `${r.fg} on ${r.bg}`),
    ['line on bg_card', 'line on bg_card'],
    '深浅两套各应只剩 line 一条 waived'
  );
  for (const r of waived) {
    assert.ok(r.reason.length > 0, 'waived 必须写明理由');
  }
  // 原设计层缺口已全部转 enforce 且达标，不再有 line 之外「未达标的豁免」
  const failingWaived = waived.filter((r) => !r.pass && r.fg !== 'line');
  assert.deepEqual(failingWaived, [], '不应再有 line 之外的未达标豁免项');
});

test('light tokens match the v2.26-updated prototype v2 design source', () => {
  // 豁免收敛后，浅色 token 仍必须与设计稿逐值一致——只是设计稿本身已加深到达标值。
  const expectations = [
    ['text_primary', '--ink', '#202530'],
    ['text_secondary', '--muted', '#5b6270'],
    ['brand', '--blue', '#0062cc'],
    ['brand_bg', '--blue-soft', '#eaf3ff'],
    ['danger', '--danger', '#b03038'],
    ['success', '--green', '#267050'],
    ['line', '--line', '#e7e9ed'],
    ['bg_card', '--paper', '#ffffff'],
    ['bg_navigation', '--nav', '#f5f6f8'],
    ['bg_page', '--outer', '#e9edf2']
  ];
  const light = JSON.parse(
    readFileSync(join(repoRoot, 'entry/src/main/resources/base/element/color.json'), 'utf8')
  ).color.reduce((acc, c) => Object.assign(acc, { [c.name]: c.value }), {});
  for (const [token, cssVar, expected] of expectations) {
    assert.equal(light[token].toLowerCase(), expected.toLowerCase(), `${token} 应与原型 ${cssVar} 一致`);
    const protoValue = expected === '#ffffff' ? '#fff' : expected;
    assert.ok(proto.includes(`${cssVar}:${protoValue}`), `原型 v2 应定义 ${cssVar}:${protoValue}`);
  }
});

test('v2.26 callout and graph tokens are covered and enforced by the matrix', () => {
  const result = run();
  const lightRows = result.light.rows;
  // cb_* 徽章：前景 on 自身 alpha 浅底，正文 4.5
  for (const name of ['cb_note', 'cb_tip', 'cb_warn', 'cb_purple', 'cb_gray']) {
    const row = lightRows.find((r) => r.fg === name && r.bg === `${name}_bg`);
    assert.ok(row, `矩阵应包含 ${name} on ${name}_bg`);
    assert.equal(row.status, 'enforce');
    assert.ok(row.ratio >= 4.5, `${name} 对比度 ${row.ratio} 未达 4.5`);
  }
  // graph_* 仅浅色方案定义（宇宙底恒定深色），深色方案不应出现这些行
  for (const name of ['graph_ink', 'graph_muted', 'graph_blue']) {
    const light = lightRows.find((r) => r.fg === name);
    assert.ok(light && light.ratio >= 4.5, `${name} 应在浅色矩阵且达标`);
    assert.ok(!result.dark.rows.some((r) => r.fg === name), 'graph_* 不应出现在深色矩阵');
  }
});

test('dark scheme defines its own danger instead of reusing the light value', () => {
  const dark = JSON.parse(
    readFileSync(join(repoRoot, 'entry/src/main/resources/dark/element/color.json'), 'utf8')
  ).color.reduce((acc, c) => Object.assign(acc, { [c.name]: c.value }), {});
  const light = JSON.parse(
    readFileSync(join(repoRoot, 'entry/src/main/resources/base/element/color.json'), 'utf8')
  ).color.reduce((acc, c) => Object.assign(acc, { [c.name]: c.value }), {});
  assert.notEqual(dark.danger.toLowerCase(), light.danger.toLowerCase(),
    '深色 danger 不能沿用浅色值（原型 [data-theme=dark] 未定义 --danger，需自行补齐）');
});
