/*
 * v2.56「Git 同步页操作优先重构」——操作选择器 / 丢弃操作行契约测试（由 v2.52 直接入口测试改写）。
 *
 * 锁五件事：
 * 1. DialogContent 内存在「选择操作」白卡，push/pull 两个操作行常驻、discard 行仅在
 *    discardable() 门控成立时渲染（与 v2.52 直接入口同口径四条件）；
 * 2. 形态契约：操作行行高 Size.touch、选中态 brand_bg/danger_bg 底 + 左 Space.s1 色轨、
 *    危险行 danger 图标/文案 + 破坏性 accessibilityText；
 * 3. 三操作图标只引用 Icons.ets 已核实名（sync/restore/trash，不新增 sys.symbol id）；
 * 4. v2.47 失败卡片入口保留但 onClick 改为 selectDiscardFromResult（切 op 而非直开确认），
 *    与就绪态操作行互斥；页脚仍无内联丢弃入口（丢弃走主按钮 danger tone）；
 * 5. v2.47 执行链路零改动：runDiscardLocal 两步确认、onDiscarded、失败分类锚点仍在。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const dialog = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

function builderBody(name) {
  const start = dialog.indexOf('private ' + name + '(');
  assert.ok(start > 0, 'builder ' + name + ' must exist');
  const next = dialog.indexOf('@Builder', start + 1);
  return dialog.slice(start, next > start ? next : dialog.length);
}

test('v2.56 dialog: OperationSelector card holds push/pull rows and a gated discard row', () => {
  const selector = builderBody('OperationSelector');
  assert.match(selector, /Text\('选择操作'\)/);
  assert.match(selector, /Text\('先选操作，下方展示详情'\)/);
  // push / pull 常驻，文案与图标用已核实名。
  assert.match(selector,
    /this\.OperationRow\('push', 'sync', '推送改动', this\.pushOpSubtitle\(\), false\)/);
  assert.match(selector,
    /this\.OperationRow\('pull', 'restore', '拉取远端更新', this\.pullOpSubtitle\(\), false\)/);
  // discard 行整体包在 discardable() 门控里，危险标记为 true。
  assert.match(selector, new RegExp(
    "if \\(this\\.discardable\\(\\)\\) \\{\\s*\\n" +
    "\\s*this\\.OperationRow\\('discard', 'trash', '丢弃本地改动，对齐远端', " +
    "this\\.discardOpSubtitle\\(\\), true\\)"));
});

test('v2.56 dialog: discardable keeps the v2.52 four-condition gate semantics', () => {
  const fn = dialog.slice(dialog.indexOf('private discardable()'),
    dialog.indexOf('private effectiveOp()'));
  // 跟踪分支非空 + （未提交更改或（跟踪已知且有未推送提交））。
  assert.match(fn, /this\.trackingBranch\.length > 0/);
  assert.match(fn, /this\.statusEntryCount > 0 \|\| \(this\.trackingKnown && this\.aheadCount > 0\)/);
});

test('v2.56 dialog: OperationRow uses touch height, selected color rail and danger a11y wording', () => {
  const row = builderBody('OperationRow');
  assert.match(row, /\.height\(Size\.touch\)/);
  // 选中态：普通行 brand_bg、危险行 danger_bg；左色轨同色，未选中透明。
  assert.match(row, /\(danger \? \$r\('app\.color\.danger_bg'\) : \$r\('app\.color\.brand_bg'\)\)/);
  assert.match(row, /danger \? \$r\('app\.color\.danger'\) : \$r\('app\.color\.brand'\)/);
  assert.match(row, /\.border\(\{ width: \{ left: Space\.s1 \},/);
  // 点击只做 selectOp（不再直开 native 确认）；busy 禁点。
  assert.match(row, /\.enabled\(!this\.busy\)/);
  assert.match(row, /\.onClick\(\(\): void => \{ this\.selectOp\(op\); \}\)/);
  // 危险行追加破坏性读屏文案，普通行不追加。
  assert.match(row, /danger \? '，破坏性操作，需二次确认' : ''/);
});

test('v2.56 dialog: effectiveOp self-heals discard back to push and is undefined-safe', () => {
  const fn = dialog.slice(dialog.indexOf('private effectiveOp()'),
    dialog.indexOf('private selectOp('));
  // discard 选中但已不可丢弃时回落 push（原型 renderGitSync 同款自愈）。
  assert.match(fn, /this\.selectedOp === 'discard'/);
  assert.match(fn, /this\.discardable\(\) \? 'discard' : 'push'/);
  // 不访问 .length：VM harness 无 selectedOp 字段（undefined）时等值判断失败，默认回落 push。
  assert.ok(!/selectedOp\.length/.test(fn), 'effectiveOp 不得依赖 .length，保证 undefined 安全');
});

test('v2.56 dialog: selectOp guards busy/non-discardable and resets credential editor and result', () => {
  const fn = dialog.slice(dialog.indexOf('private selectOp('),
    dialog.indexOf('private selectDiscardFromResult()'));
  assert.match(fn, /if \(this\.busy\) \{\s*\n\s*return;\s*\n\s*\}/);
  assert.match(fn, /if \(op === 'discard' && !this\.discardable\(\)\) \{\s*\n\s*return;\s*\n\s*\}/);
  assert.match(fn, /this\.selectedOp = op;/);
  assert.match(fn, /this\.credentialEditorOpen = false;/);
  assert.match(fn, /this\.result = 'none';/);
});

test('v2.56 dialog: failure-card discard entry switches op instead of opening the confirm dialog', () => {
  const panel = builderBody('ResultPanel');
  // v2.57 门控（非忙碌 + retryAction=pull + local/stale/conflict + discardEntryVisible）与 danger 文案/读屏全部保留。
  assert.match(panel, new RegExp(
    "if \\(!this\\.busy && this\\.retryAction === 'pull' &&\\s*\\n" +
    "\\s*\\(this\\.result === 'local' \\|\\| this\\.result === 'stale' \\|\\| this\\.result === 'conflict'\\) &&\\s*\\n" +
    "\\s*this\\.discardEntryVisible\\) \\{\\s*\\n" +
    "\\s*Text\\('丢弃本地改动，对齐远端'\\)"));
  assert.match(panel, /\.fontColor\(\$r\('app\.color\.danger'\)\)/);
  assert.match(panel, /\.accessibilityText\('丢弃本地改动并对齐远端，破坏性操作，需二次确认'\)/);
  // 行为改写：切到丢弃操作（回就绪 + 选中），不再直调 runDiscardLocal。
  assert.match(panel, /\.onClick\(\(\): void => \{ this\.selectDiscardFromResult\(\); \}\)/);
  const switcher = dialog.slice(dialog.indexOf('private selectDiscardFromResult()'),
    dialog.indexOf('private pushOpSubtitle()'));
  assert.match(switcher, /this\.result = 'none';/);
  assert.match(switcher, /this\.selectedOp = 'discard';/);
  assert.ok(!/runDiscardLocal/.test(panel), '结果卡入口不得再直开两步确认');
});

test('v2.56 dialog: footer has no inline discard entry (discard runs through the danger primary button)', () => {
  const footer = dialog.slice(dialog.indexOf('private DialogFooter() {'), dialog.indexOf('build() {'));
  // 页脚不出现独立的丢弃 Text 入口；主按钮走 primaryActionTone 的 danger 分流（另由页脚跟随测试覆盖）。
  assert.ok(!footer.includes("Text('丢弃"), '页脚不得出现内联丢弃入口');
  assert.equal(footer.split('UtilityDialogAction(').length - 1, 4,
    '页脚保持 4 个调用点：取消/关闭 + 完成/重试/主按钮三选一');
});

test('v2.56 dialog: v2.47 execution chain unchanged (confirm flow, onDiscarded, failure classes)', () => {
  const run = dialog.slice(
    dialog.indexOf('private async runDiscardLocal'),
    dialog.indexOf('private showDiscardFailure'));
  assert.match(run, /title: '丢弃本地改动，对齐远端？'/);
  assert.match(run, /if \(confirmResult\.index !== 1\) \{\s*\n\s*return;\s*\n\s*\}/);
  assert.match(run, /this\.onDiscarded\(\);/);
  assert.match(run, /operation: 'discardLocal'|makeDiscardOptions\(token\)/);
  const fail = dialog.slice(
    dialog.indexOf('private showDiscardFailure'),
    dialog.indexOf('/** v2.10：远端地址校验'));
  assert.match(fail, /存在同名未跟踪文件/);
  assert.match(fail, /本地库内容未变/);
});
