#!/usr/bin/env node
/**
 * v1.10 基础无障碍 —— 对比度测量。
 *
 * 为什么是单独的生成器而不是写在测试里：它要同时被「人工看报告」和「CI 断言」复用，
 * 且产物是给人读的表格（阈值、实际值、是否达标），不是断言。
 *
 * 测量口径（实施前确定，见 docs/releases/历史版本归档.md#v110-需求文档 §4）：
 *  - 标准：WCAG 2.1 AA。正文文本 >= 4.5:1；UI 组件 / 图形 / 大号文本 >= 3:1。
 *  - 禁用态（text_disabled）按 WCAG 1.4.3 的 Inactive 例外不参与判定，但仍列出实测值。
 *  - 颜色带 alpha（#AARRGGBB）时按 alpha 与指定背景做源覆盖合成后再计算，
 *    不做「忽略透明度」的乐观处理。
 *  - 相对亮度用 WCAG 2.1 公式：线性化 sRGB 后 0.2126R + 0.7152G + 0.0722B。
 *  - 只测当前配色 token 的组合，不解析 ArkTS；某色实际用在哪种背景上由 MATRIX 显式声明。
 *
 * 用法：
 *   node tools/generators/check_contrast.mjs          打印报告
 *   node tools/generators/check_contrast.mjs --check  有不达标项时退出码 1
 *   node tools/generators/check_contrast.mjs --json   输出 JSON（供测试断言）
 */
import { readFileSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');

function readScheme(dir) {
  const raw = readFileSync(join(repoRoot, 'entry/src/main/resources', dir, 'element/color.json'), 'utf8');
  const out = {};
  for (const item of JSON.parse(raw).color) {
    out[item.name] = item.value;
  }
  return out;
}

/** '#RRGGBB' 或 '#AARRGGBB' → [r,g,b,a]（0-255，a 为 0-1） */
export function parseColor(value) {
  const hex = value.trim().replace(/^#/, '');
  if (hex.length === 6) {
    return [
      parseInt(hex.slice(0, 2), 16),
      parseInt(hex.slice(2, 4), 16),
      parseInt(hex.slice(4, 6), 16),
      1
    ];
  }
  if (hex.length === 8) {
    return [
      parseInt(hex.slice(2, 4), 16),
      parseInt(hex.slice(4, 6), 16),
      parseInt(hex.slice(6, 8), 16),
      parseInt(hex.slice(0, 2), 16) / 255
    ];
  }
  throw new Error(`无法解析颜色：${value}`);
}

/** 带 alpha 的前景与不透明背景做源覆盖合成（背景仍可带 alpha，取其 rgb 参与合成） */
export function flatten(fg, bg) {
  const [fr, fg_, fb, fa] = fg;
  const [br, bg_, bb] = bg;
  if (fa >= 1) return [fr, fg_, fb, 1];
  return [
    Math.round(fr * fa + br * (1 - fa)),
    Math.round(fg_ * fa + bg_ * (1 - fa)),
    Math.round(fb * fa + bb * (1 - fa)),
    1
  ];
}

export function relativeLuminance([r, g, b]) {
  const lin = (c) => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
}

export function contrastRatio(a, b) {
  const la = relativeLuminance(a);
  const lb = relativeLuminance(b);
  const hi = Math.max(la, lb);
  const lo = Math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/**
 * 判定组合：[前景 token, 背景 token, 阈值, 类别, 处置, 备注, 适用方案]。
 * 阈值 4.5 = 正文；3 = UI 组件 / 图形 / 大号文本。
 * 处置省略 = enforce（不达标即 --check 失败）；waived = 已记录待决，不阻断。
 * 第 7 项 schemes 省略 = 深浅两套都测；传 ['light'] / ['dark'] = 仅该方案（用于
 * 只在一套 color.json 里定义的 token，如 graph_* 仅 base 有、宇宙底恒定深色与主题无关）。
 *
 * v2.26 起（华为《通用应用 UX 体验标准》对比度整改，需求池 AL 节）：原 v1.10 挂起的
 * 浅色设计层缺口已由用户拍板改 token 达标，全部转 enforce；唯一保留的 waived 是
 * 纯装饰分隔线 line（WCAG 1.4.11 不适用）。cb_* 徽章色在自身带 alpha 的 cb_*_bg 上
 * 测量，alpha 底色先源覆盖到 bg_card 再算（见 measure 的 baseBg 处理）。
 */
export const MATRIX = [
  // —— 正文 4.5：中性文字四底全覆盖 ——
  ['text_primary', 'bg_card', 4.5, 'body'],
  ['text_primary', 'bg_page', 4.5, 'body'],
  ['text_primary', 'bg_navigation', 4.5, 'body'],
  ['text_primary', 'brand_bg', 4.5, 'body'],
  ['text_secondary', 'bg_card', 4.5, 'body'],
  ['text_secondary', 'bg_page', 4.5, 'body'],
  ['text_secondary', 'bg_navigation', 4.5, 'body'],
  ['text_secondary', 'brand_bg', 4.5, 'body'],
  ['text_tertiary', 'bg_card', 4.5, 'body'],
  ['text_tertiary', 'bg_page', 4.5, 'body'],
  ['text_tertiary', 'bg_navigation', 4.5, 'body'],

  // —— 正文 4.5：品牌 / 语义色四底 ——
  ['brand', 'bg_card', 4.5, 'body'],
  ['brand', 'bg_page', 4.5, 'body'],
  ['brand', 'bg_navigation', 4.5, 'body'],
  ['brand', 'brand_bg', 4.5, 'body'],
  ['on_brand', 'brand', 4.5, 'body'],
  ['success', 'bg_card', 4.5, 'body'],
  ['success', 'bg_page', 4.5, 'body'],
  ['success', 'bg_navigation', 4.5, 'body'],
  ['warning', 'bg_card', 4.5, 'body'],
  ['warning', 'bg_page', 4.5, 'body'],
  ['danger', 'bg_card', 4.5, 'body'],
  ['danger', 'bg_page', 4.5, 'body'],
  ['danger', 'bg_navigation', 4.5, 'body'],
  ['hl_code', 'bg_card', 4.5, 'body'],
  ['hl_code', 'bg_page', 4.5, 'body'],

  // —— 正文 4.5：置顶区首字徽章 cb_*，前景落在自身带 alpha 的 cb_*_bg 上 ——
  ['cb_note', 'cb_note_bg', 4.5, 'body', 'enforce', 'alpha 底色先叠 bg_card', undefined, 'bg_card'],
  ['cb_tip', 'cb_tip_bg', 4.5, 'body', 'enforce', 'alpha 底色先叠 bg_card', undefined, 'bg_card'],
  ['cb_warn', 'cb_warn_bg', 4.5, 'body', 'enforce', 'alpha 底色先叠 bg_card', undefined, 'bg_card'],
  ['cb_purple', 'cb_purple_bg', 4.5, 'body', 'enforce', 'alpha 底色先叠 bg_card', undefined, 'bg_card'],
  ['cb_gray', 'cb_gray_bg', 4.5, 'body', 'enforce', 'alpha 底色先叠 bg_card', undefined, 'bg_card'],

  // —— 正文 4.5：知识图谱 Canvas，深空底恒定深色，仅 base 定义 ——
  ['graph_ink', 'graph_space_1', 4.5, 'body', 'enforce', '最浅宇宙底，过则更深底必过', ['light']],
  ['graph_muted', 'graph_space_1', 4.5, 'body', 'enforce', '最浅宇宙底', ['light']],
  ['graph_blue', 'graph_space_1', 4.5, 'body', 'enforce', '最浅宇宙底', ['light']],

  ['snack_text', 'snack_bg', 4.5, 'body'],
  ['snack_action', 'snack_bg', 4.5, 'body'],

  // —— UI 组件 / 图形 3:1 ——
  ['line', 'bg_card', 3, 'ui', 'waived', '纯装饰性分组分隔线，不是识别控件所必需，WCAG 1.4.11 不适用；值为原型 --line'],
  ['line_strong', 'bg_card', 3, 'ui'],
  ['text_secondary', 'bg_card', 3, 'ui'],
  ['text_tertiary', 'bg_card', 3, 'ui'],
  ['brand', 'bg_card', 3, 'ui'],
  ['danger', 'bg_card', 3, 'ui']
];

/** 只列不判定（WCAG Inactive 例外） */
export const INFORMATIONAL = [
  ['text_disabled', 'bg_card'],
  ['text_disabled', 'bg_page']
];

export function measure(scheme, schemeName = 'light') {
  const rows = MATRIX
    .filter((entry) => {
      const schemes = entry[6];
      return !Array.isArray(schemes) || schemes.includes(schemeName);
    })
    .map(([fgName, bgName, threshold, kind, status = 'enforce', reason = '', , baseBgName]) => {
    if (status === 'waived' && reason.length === 0) {
      throw new Error(`waived 组合必须写明理由：${fgName} on ${bgName}`);
    }
    const fgRaw = scheme[fgName];
    const bgRaw = scheme[bgName];
    if (!fgRaw || !bgRaw) {
      throw new Error(`缺少 token：${fgName} / ${bgName}`);
    }
    // baseBgName：背景 token 自身带 alpha（如 cb_*_bg），先源覆盖到不透明基底色再参与合成。
    const baseBg = baseBgName ? parseColor(scheme[baseBgName]) : null;
    const bg = baseBg ? flatten(parseColor(bgRaw), baseBg) : parseColor(bgRaw);
    const fg = flatten(parseColor(fgRaw), bg);
    const ratio = contrastRatio(fg, bg);
    return {
      fg: fgName,
      bg: bgName,
      threshold,
      kind,
      status,
      reason,
      ratio: Math.round(ratio * 100) / 100,
      pass: ratio >= threshold
    };
  });
  const info = INFORMATIONAL.map(([fgName, bgName]) => {
    const bg = parseColor(scheme[bgName]);
    const fg = flatten(parseColor(scheme[fgName]), bg);
    return { fg: fgName, bg: bgName, ratio: Math.round(contrastRatio(fg, bg) * 100) / 100, pass: true, informational: true };
  });
  return { rows, info };
}

export function run() {
  const schemes = { light: readScheme('base'), dark: readScheme('dark') };
  const out = {};
  for (const [name, scheme] of Object.entries(schemes)) {
    out[name] = measure(scheme, name);
  }
  return out;
}

function main() {
  const args = process.argv.slice(2);
  const result = run();
  if (args.includes('--json')) {
    process.stdout.write(JSON.stringify(result, null, 2) + '\n');
  } else {
    for (const [schemeName, data] of Object.entries(result)) {
      process.stdout.write(`\n== ${schemeName} ==\n`);
      for (const r of data.rows) {
        const tag = r.pass ? 'PASS' : (r.status === 'waived' ? 'WAIVED' : 'FAIL');
        process.stdout.write(
          `${tag.padEnd(6)} ${r.ratio.toFixed(2).padStart(6)} : 1  (需 >= ${r.threshold})  ${r.fg} on ${r.bg}  [${r.kind}]\n`
        );
        if (!r.pass && r.reason) {
          process.stdout.write(`         理由：${r.reason}\n`);
        }
      }
      for (const r of data.info) {
        process.stdout.write(`INFO    ${r.ratio.toFixed(2).padStart(6)} : 1  (不判定)  ${r.fg} on ${r.bg}\n`);
      }
    }
  }
  if (args.includes('--check')) {
    let failed = false;
    for (const [schemeName, data] of Object.entries(result)) {
      for (const r of data.rows) {
        if (!r.pass && r.status === 'enforce') {
          failed = true;
          process.stderr.write(`对比度不达标（${schemeName}）：${r.fg} on ${r.bg} = ${r.ratio} : 1（需 >= ${r.threshold}）\n`);
        }
      }
    }
    process.exit(failed ? 1 : 0);
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  main();
}
