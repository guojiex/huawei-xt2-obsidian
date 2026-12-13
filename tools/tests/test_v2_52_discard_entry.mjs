/*
 * v2.52「同步页直接露出丢弃本地改动，对齐远端入口」——源码契约测试。
 *
 * 锁四件事：
 * 1. GitSyncDialog.ets DialogContent 内、拉取链接之后存在直接危险入口，门控含
 *    非忙碌 / result==='none' / 跟踪分支非空 / 有可丢弃内容（未提交更改或未推送提交）四条件；
 * 2. 形态契约：danger 色、破坏性 accessibilityText、onClick 走 v2.47 既有 runDiscardLocal；
 * 3. 与 v2.47 ResultPanel 失败卡片入口互斥（result 门控互补），同屏至多一个丢弃入口；
 *    页脚（DialogFooter）仍不出现破坏性入口；
 * 4. v2.47 执行链路零改动：runDiscardLocal 体内两步确认、onDiscarded、失败分类锚点仍在。
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const dialog = readSourceFile(new URL(
  '../../entry/src/main/ets/components/GitSyncDialog.ets', import.meta.url));

test('v2.52 dialog: direct discard entry exists right after the pull link', () => {
  const pullIndex = dialog.indexOf("Text('拉取远端更新')");
  assert.ok(pullIndex > 0, '拉取链接必须存在');
  const directIndex = dialog.indexOf("Text('丢弃本地改动，对齐远端')", pullIndex);
  assert.ok(directIndex > pullIndex, '直接入口必须位于拉取链接之后');
  // 直接入口在 DialogContent 构建器体内（DialogFooter 之前；ResultPanel 定义在文件更靠前处，不能用作上界）。
  const contentStart = dialog.indexOf('private DialogContent() {');
  const footerStart = dialog.indexOf('private DialogFooter() {');
  assert.ok(contentStart > 0 && footerStart > contentStart);
  assert.ok(directIndex > contentStart && directIndex < footerStart,
    '直接入口必须落在 DialogContent 构建器体内');
});

test('v2.52 dialog: direct entry gated by busy/result/tracking/discardable four conditions', () => {
  // 精确门控：非忙碌 + result==='none' + 跟踪分支非空 + 有可丢弃内容。
  assert.match(dialog, new RegExp(
    "if \\(!this\\.busy && this\\.result === 'none' && this\\.trackingBranch\\.length > 0 &&\\s*\\n" +
    "\\s*\\(this\\.statusEntryCount > 0 \\|\\| \\(this\\.trackingKnown && this\\.aheadCount > 0\\)\\)\\) \\{\\s*\\n" +
    "\\s*Text\\('丢弃本地改动，对齐远端'\\)"));
});

test('v2.52 dialog: direct entry reuses danger styling, a11y wording and runDiscardLocal wiring', () => {
  const contentStart = dialog.indexOf('private DialogContent() {');
  const footerStart = dialog.indexOf('private DialogFooter() {');
  const content = dialog.slice(contentStart, footerStart);
  const entryIndex = content.indexOf("Text('丢弃本地改动，对齐远端')");
  // 切到 if 块收尾（6 空格缩进的 '}'），覆盖完整 onClick 链。
  const entry = content.slice(entryIndex, content.indexOf('\n      }', entryIndex));
  assert.match(entry, /\.fontColor\(\$r\('app\.color\.danger'\)\)/);
  assert.match(entry, /\.accessibilityText\('丢弃本地改动并对齐远端，破坏性操作，需二次确认'\)/);
  assert.match(entry, /onClick\(\(\): void => \{ void this\.runDiscardLocal\(\); \}\)/);
  // token only：入口不散写字号/间距数值（FontSize/Space token 引用即合规形态）。
  assert.match(entry, /FontSize\.body3/);
  assert.match(entry, /Space\.s1/);
});

test('v2.52 dialog: direct entry and v2.47 failure-card entry are mutually exclusive on result', () => {
  // 直接入口只在 result==='none' 态；失败卡片入口只在 result='local'/'stale' 态——两门控互补，同屏至多一个。
  const directGate = dialog.slice(
    dialog.indexOf("if (!this.busy && this.result === 'none' && this.trackingBranch.length > 0"),
    dialog.indexOf("Text('丢弃本地改动，对齐远端')",
      dialog.indexOf("if (!this.busy && this.result === 'none' && this.trackingBranch.length > 0")));
  assert.match(directGate, /this\.result === 'none'/);
  assert.match(directGate, /this\.busy/);
  // v2.47 卡片入口门控原样保留（test_v2_47 同款精确断言的正则宽松版，防本版误删）。
  assert.match(dialog, new RegExp(
    "if \\(!this\\.busy && this\\.retryAction === 'pull' &&\\s*\\n" +
    "\\s*\\(this\\.result === 'local' \\|\\| this\\.result === 'stale'\\)\\) \\{\\s*\\n" +
    "\\s*Text\\('丢弃本地改动，对齐远端'\\)"));
});

test('v2.52 dialog: footer still free of destructive discard entry', () => {
  const footer = dialog.slice(dialog.indexOf('private DialogFooter() {'), dialog.indexOf('build() {'));
  assert.ok(!footer.includes('丢弃'), '页脚不得出现破坏性丢弃入口');
});

test('v2.52 dialog: v2.47 execution chain unchanged (confirm flow, onDiscarded, failure classes)', () => {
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
