import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const shellSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/UtilityDialogShell.ets',
  import.meta.url
));
const tokensSource = readSourceFile(new URL(
  '../../entry/src/main/ets/common/Tokens.ets',
  import.meta.url
));
const noteDialogSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/NoteDialogs.ets',
  import.meta.url
));
const vaultDialogSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/VaultDialogs.ets',
  import.meta.url
));
const quickSwitcherSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/QuickSwitcher.ets',
  import.meta.url
));
const importDialogSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/ImportVaultDialog.ets',
  import.meta.url
));
const shareDialogSource = readSourceFile(new URL(
  '../../entry/src/main/ets/components/ShareNoteDialog.ets',
  import.meta.url
));

test('utility shell matches the wide dialog and single-screen sheet geometry', () => {
  assert.match(shellSource, /preferredWidthVp: number = Size\.utilityDialogW/);
  assert.match(shellSource, /Math\.max\(0, Math\.min\(this\.preferredWidthVp, this\.windowWidthVp - Space\.s8\)\)/);
  // v1.32 32.13：宽屏限高 = 窗口高 - 上下各 s8；单屏 0.86 不变
  // 2026-11-16 键盘避让（v1.73 验收缺陷）：页面级 setKeyboardAvoidMode 对 CustomDialog 不生效
  //（api_notes L-21），弹窗限高必须扣除 keyboardInsetPx，正文 Scroll 才有滚动空间。
  assert.match(shellSource, /@StorageProp\('keyboardInsetPx'\) keyboardInsetPx: number = 0;/);
  assert.match(shellSource, /px2vp\(Math\.max\(0, this\.keyboardInsetPx\)\)/);
  assert.match(shellSource, /this\.windowHeightVp - this\.keyboardInsetVp\(\)/);
  assert.match(shellSource, /return availHeightVp \* 0\.86;/);
  assert.match(shellSource, /return Math\.max\(0, availHeightVp - Space\.s8 \* 2\);/);
  assert.match(shellSource, /Radius\.dialog \* 2/);
  assert.match(shellSource, /height\(Space\.s10\)/);
  // 2026-11-13 起字重不散写数值，走 Weight.semibold（=600）token。
  assert.match(shellSource, /\.fontWeight\(Weight\.semibold\)/);
  assert.match(tokensSource, /static readonly semibold: number = 600;/);
});

test('native note, vault, quick-switch, import, and share dialogs use the shared shell', () => {
  assert.equal((noteDialogSource.match(/UtilityDialogShell\(\{/g) ?? []).length, 6);
  assert.equal((vaultDialogSource.match(/UtilityDialogShell\(\{/g) ?? []).length, 5);
  assert.equal((quickSwitcherSource.match(/UtilityDialogShell\(\{/g) ?? []).length, 1);
  assert.equal((importDialogSource.match(/UtilityDialogShell\(\{/g) ?? []).length, 1);
  assert.equal((shareDialogSource.match(/UtilityDialogShell\(\{/g) ?? []).length, 1);
  assert.match(importDialogSource, /preferredWidthVp: Size\.importDialogW/);
  assert.match(shareDialogSource, /preferredWidthVp: Size\.shareW/);
});

test('utility actions share primary, secondary, danger, and disabled styling', () => {
  assert.match(shellSource, /\.fontSize\(FontSize\.body1\)/);
  assert.match(shellSource, /tone === 'secondary'[\s\S]*?tone === 'danger'/);
  // v1.32 32.12：主 / 危险禁用态中性化（--line 底、--muted 字、不透明）；次要禁用沿用 45%
  // 2026-11-07 EM-B2 回归修复：enabled 改 Binding<boolean>（按回调传递），读 .value
  assert.match(shellSource, /\.opacity\(!enabled\.value && tone === 'secondary' \? 0\.45 : 1\)/);
  assert.match(shellSource, /\.enabled\(enabled\.value\)/);
  assert.match(shellSource, /\.focusable\(keyboardFocusable && enabled\.value\)/);
  assert.match(shellSource, /import \{ Binding \} from '@kit\.ArkUI';/);
  assert.match(shellSource, /enabled: Binding<boolean>/);
  assert.match(shellSource, /\.layoutWeight\(singleScreen \? 1 : 0\)/);
});

// 2026-11-06 真机 JSCrash 修复（官方 FAQ faqs-arkui-229）：成员 @Builder 以
// `this.xxx` 引用方式传给子组件 @BuilderParam 时，builder 体内 this 指向子组件
// （UtilityDialogShell），弹窗自己的成员（selectedDir / confirm 等）全部读成
// undefined —— 新建笔记在重渲染时崩（:239 selectedDir.length）、删除笔记点
// 确认时崩（:369 this.confirm is not callable）。传递处必须用箭头函数包裹，
// 让 this 词法绑定回弹窗实例。
test('shell consumers wrap content and footer builders in arrows to preserve this', () => {
  const shareFilePreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareFilePreviewDialog.ets',
    import.meta.url
  ));
  const consumers = [
    { name: 'NoteDialogs', source: noteDialogSource, shells: 6, footers: 6 },
    { name: 'VaultDialogs', source: vaultDialogSource, shells: 5, footers: 5 },
    { name: 'QuickSwitcher', source: quickSwitcherSource, shells: 1, footers: 0 },
    { name: 'ImportVaultDialog', source: importDialogSource, shells: 1, footers: 1 },
    { name: 'ShareNoteDialog', source: shareDialogSource, shells: 1, footers: 0 },
    { name: 'ShareFilePreviewDialog', source: shareFilePreviewSource, shells: 1, footers: 1 }
  ];
  for (const consumer of consumers) {
    const wrappedContent =
      (consumer.source.match(/content: \(\): void => \{ this\.DialogContent\(\); \}/g) ?? []).length;
    const wrappedFooter =
      (consumer.source.match(/footer: \(\): void => \{ this\.DialogFooter\(\); \}/g) ?? []).length;
    assert.equal(wrappedContent, consumer.shells,
      `${consumer.name}: every shell usage must pass content as an arrow-wrapped builder`);
    assert.equal(wrappedFooter, consumer.footers,
      `${consumer.name}: footer must be arrow-wrapped wherever the shell receives one`);
    assert.doesNotMatch(consumer.source, /content: this\.DialogContent\b/,
      `${consumer.name}: passing DialogContent by reference rebinds this to the shell (JSCrash)`);
    assert.doesNotMatch(consumer.source, /footer: this\.DialogFooter\b/,
      `${consumer.name}: passing DialogFooter by reference rebinds this to the shell (JSCrash)`);
  }
});

// 2026-11-07 EM-B2 回归修复：全局 @Builder 多参按值传参不触发动态渲染（官方 arkts-builder
// 限制 3）。7e40407 把 content/footer lambda 化修 JSCrash 后，footer 里 UtilityDialogAction
// 的 enabled 按值固化 —— 新建笔记输入合法名称后创建按钮永远禁用（EM-B2 实证：hint 消失
// = rawName 已提交，但按钮仍灰、点击无效果）。修复：enabled 参数改 Binding<boolean>，
// 调用点全部用 UIUtils.makeBinding 按回调传递（API 20+，官方文档指定的多参全局 @Builder
// 状态刷新方式）。本测试锁住「每个调用的 enabled 都是 makeBinding 包裹」。
test('every utility action passes enabled as a makeBinding callback', () => {
  const gitSyncSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/GitSyncDialog.ets',
    import.meta.url
  ));
  const shareImagePreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareImagePreviewDialog.ets',
    import.meta.url
  ));
  const shareTextPreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareTextPreviewDialog.ets',
    import.meta.url
  ));
  const shareFilePreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareFilePreviewDialog.ets',
    import.meta.url
  ));
  const shareImageSettingsSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareImageSettingsDialog.ets',
    import.meta.url
  ));
  const consumers = [
    { name: 'NoteDialogs', source: noteDialogSource },
    { name: 'VaultDialogs', source: vaultDialogSource },
    { name: 'GitSyncDialog', source: gitSyncSource },
    { name: 'ImportVaultDialog', source: importDialogSource },
    { name: 'ShareImagePreviewDialog', source: shareImagePreviewSource },
    { name: 'ShareTextPreviewDialog', source: shareTextPreviewSource },
    { name: 'ShareFilePreviewDialog', source: shareFilePreviewSource },
    { name: 'ShareImageSettingsDialog', source: shareImageSettingsSource }
  ];
  for (const consumer of consumers) {
    const calls = consumer.source.match(/UtilityDialogAction\(/g) ?? [];
    const wrapped =
      consumer.source.match(/this\.singleScreen,\s*UIUtils\.makeBinding<boolean>/gs) ?? [];
    assert.equal(wrapped.length, calls.length,
      `${consumer.name}: every UtilityDialogAction enabled arg must be UIUtils.makeBinding (by-value boolean never refreshes)`);
    assert.match(consumer.source, /import \{ (?:\w+, )?UIUtils(?:, \w+)? \} from '@kit\.ArkUI';/,
      `${consumer.name}: must import UIUtils from @kit.ArkUI`);
  }
});

// 2026-11-08 追加修复：label 与 enabled 同为按值参数，会同样固化在首帧值——
// 长图分享主按钮一直显示「正在排版…」（首帧 preparing=true，生成完成后 label 永不
// 刷新；enabled 的 Binding 会更新，按钮实际可点但文案不换）。修复：label 参数也改
// Binding<string>，调用点全部 UIUtils.makeBinding 按回调传递。本测试锁住
// 「每个调用的 label 都是 makeBinding<string> 包裹」，防止再往 footer 里塞按值
// 动态字符串。
test('every utility action passes label as a makeBinding<string> callback', () => {
  assert.match(shellSource, /label: Binding<string>/);
  assert.match(shellSource, /Text\(label\.value\)/);
  const gitSyncSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/GitSyncDialog.ets',
    import.meta.url
  ));
  const shareImagePreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareImagePreviewDialog.ets',
    import.meta.url
  ));
  const shareTextPreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareTextPreviewDialog.ets',
    import.meta.url
  ));
  const shareFilePreviewSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareFilePreviewDialog.ets',
    import.meta.url
  ));
  const shareImageSettingsSource = readSourceFile(new URL(
    '../../entry/src/main/ets/components/ShareImageSettingsDialog.ets',
    import.meta.url
  ));
  const consumers = [
    { name: 'NoteDialogs', source: noteDialogSource, calls: 12 },
    { name: 'VaultDialogs', source: vaultDialogSource, calls: 10 },
    { name: 'GitSyncDialog', source: gitSyncSource, calls: 5 },
    { name: 'ImportVaultDialog', source: importDialogSource, calls: 4 },
    { name: 'ShareImagePreviewDialog', source: shareImagePreviewSource, calls: 2 },
    { name: 'ShareTextPreviewDialog', source: shareTextPreviewSource, calls: 2 },
    { name: 'ShareFilePreviewDialog', source: shareFilePreviewSource, calls: 3 },
    { name: 'ShareImageSettingsDialog', source: shareImageSettingsSource, calls: 2 }
  ];
  for (const consumer of consumers) {
    const calls = consumer.source.match(/UtilityDialogAction\(/g) ?? [];
    assert.equal(calls.length, consumer.calls,
      `${consumer.name}: UtilityDialogAction call count drifted, update the expectation`);
    const wrapped =
      consumer.source.match(/UtilityDialogAction\(\s*UIUtils\.makeBinding<string>/gs) ?? [];
    assert.equal(wrapped.length, calls.length,
      `${consumer.name}: every UtilityDialogAction label arg must be UIUtils.makeBinding<string> (by-value string freezes at first frame)`);
  }
});

// 2026-11-11 回归修复（Z4，三版终案）：shell 的 title/subtitle 曾是未装饰普通成员——
// 父组件（分享面板切范围）状态变化时 shell 自身无观察状态、自身片段永不重跑，标题冻结首帧
//（切「知识库」后内容已换、标题仍「分享笔记」）。改 @Prop 单向同步实测崩：selectScope 的
// animateTo 触发 shell rerender 时 @Prop 推送值为 undefined（shell:83 this.subtitle.length
// 抛 TypeError，证据 .local/uitest/20261111_003710）。改 Binding<string> 仍冻结：`.value`
// 只在片段重跑时求值，shell 无观察状态片段不重跑（证据 .local/uitest/20261111_010143）。
// 终案：标题区改 @BuilderParam headerTexts——@BuilderParam 片段在调用方视图执行、随调用方
// @State 重跑（与 content 同机制，DialogContent 的 description Text 切范围即刷新可证）；
// 需要动态标题的调用方（ShareNoteDialog）传自己的 @Builder，静态调用方走默认
// DefaultHeaderTexts 渲染普通成员。本测试锁住：
// ①shell 有 headerTexts @BuilderParam（默认 DefaultHeaderTexts）且 build 里调用；
// ②title/subtitle 是普通 string 成员，不得回 @Prop（undefined 崩）或 Binding（冻结）；
// ③所有调用点的 title/subtitle 不得 makeBinding 包裹（普通 string 直传）；
// ④ShareNoteDialog 传 headerTexts 且状态读取写在 @Builder 体内。
test('utility shell title stays reactive via the headerTexts builder param', () => {
  assert.match(shellSource, /title: string = '';/);
  assert.match(shellSource, /subtitle: string = '';/);
  assert.match(shellSource, /@BuilderParam headerTexts: \(\) => void = this\.DefaultHeaderTexts;/);
  assert.match(shellSource, /this\.headerTexts\(\)/);
  assert.match(shellSource, /@Builder\s+private DefaultHeaderTexts\(\)/);
  assert.doesNotMatch(shellSource, /@Prop (?:title|subtitle)/);
  assert.doesNotMatch(shellSource, /title\?: Binding<string>;/);
  assert.doesNotMatch(shellSource, /subtitle\?: Binding<string>;/);
  // ShareNoteDialog：headerTexts 箭头包裹传 shell（this 词法绑定回弹窗实例，同 content/footer 锁）
  assert.match(shareDialogSource, /headerTexts: \(\): void => \{ this\.HeaderTexts\(\); \}/);
  assert.match(shareDialogSource, /@Builder\s+HeaderTexts\(\)/);
  assert.match(shareDialogSource, /Text\(this\.currentOption\(\)\.title\)/);
  assert.doesNotMatch(shareDialogSource, /UIUtils/);
  const consumers = [
    { name: 'NoteDialogs', source: noteDialogSource, shells: 6 },
    { name: 'VaultDialogs', source: vaultDialogSource, shells: 5 },
    { name: 'QuickSwitcher', source: quickSwitcherSource, shells: 1 },
    { name: 'ImportVaultDialog', source: importDialogSource, shells: 1 },
    { name: 'ShareNoteDialog', source: shareDialogSource, shells: 1 }
  ];
  for (const consumer of consumers) {
    const shells = consumer.source.match(/UtilityDialogShell\(\{/g) ?? [];
    assert.equal(shells.length, consumer.shells,
      `${consumer.name}: UtilityDialogShell call count drifted, update the expectation`);
    assert.doesNotMatch(consumer.source, /(?<![A-Za-z])(?:title|subtitle): UIUtils\.makeBinding/,
      `${consumer.name}: title/subtitle must be plain strings (headerTexts builder handles reactivity)`);
  }
  const staticConsumers = [
    'GitSyncDialog.ets',
    'ShareFilePreviewDialog.ets',
    'ShareImagePreviewDialog.ets',
    'ShareImageSettingsDialog.ets',
    'ShareTextPreviewDialog.ets'
  ];
  for (const file of staticConsumers) {
    const source = readSourceFile(new URL(
      `../../entry/src/main/ets/components/${file}`,
      import.meta.url
    ));
    assert.doesNotMatch(source, /(?<![A-Za-z])(?:title|subtitle): UIUtils\.makeBinding/,
      `${file}: title/subtitle must be plain strings (headerTexts builder handles reactivity)`);
  }
});
