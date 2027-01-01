import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const preview = readSourceFile(new URL('../../entry/src/main/ets/components/PreviewWebView.ets', import.meta.url));
const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const paneMenu = readSourceFile(new URL('../../entry/src/main/ets/components/PaneMoreMenu.ets', import.meta.url));
const workspaceMenu = readSourceFile(new URL('../../entry/src/main/ets/components/WorkspaceMoreMenu.ets', import.meta.url));
const icons = readSourceFile(new URL('../../entry/src/main/ets/common/Icons.ets', import.meta.url));
const build = readSourceFile(new URL('../../web/mdpreview/build.mjs', import.meta.url));
const rawHtml = readSourceFile(new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url));
const webTs = readSourceFile(new URL('../../web/mdpreview/src/index.ts', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

function method(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `找不到源码片段：${signature}`);
  return source.slice(start, source.indexOf('\n  }', start) + 4);
}

test('114.1 原生桥：Web→ArkTS 遮挡上报与 ArkTS→Web 下发均已注册', () => {
  assert.match(webTs, /onReadingCoverToggle\?: \(index: number\) => void/);
  assert.match(preview, /readingCoverToggleHandler: \(index: number\) => void/);
  assert.match(preview, /this\.proxy\.readingCoverToggleHandler = \(index: number\): void => \{\s*this\.bridge\.handleReadingCoverToggle\(index\);/);
  assert.match(preview, /'onReadingCoverToggle'\]\)/);
  assert.match(preview, /setReadingCover\(enabled: boolean, revealedIndices: number\[\]\): void \{\s*this\.enqueue\(`window\.__mdpreview\.setReadingCover/);
  assert.match(icons, /const P_READING_COVER: string =/);
  assert.match(icons, /name === 'readingCover'/);
});

test('114.1 菜单入口：栏菜单与顶栏更多菜单均在「复制为新笔记」之后', () => {
  assert.match(paneMenu, /@Prop readingCoverAvailable: boolean = false/);
  assert.match(paneMenu, /@Prop readingCoverOn: boolean = false/);
  const paneCopy = paneMenu.indexOf("this.PaneMoreMenuItem('copyNote'");
  const paneCover = paneMenu.indexOf("this.PaneMoreMenuItem('readingCover'");
  assert.ok(paneCopy >= 0 && paneCover > paneCopy, '栏菜单遮挡项在复制之后');
  assert.match(paneMenu, /this\.readingCoverOn \? '显示全部（取消遮挡）' : '遮住加粗与高亮'/);
  const wsCopy = workspaceMenu.indexOf("this.MobileMoreMenuItem('copyNote'");
  const wsCover = workspaceMenu.indexOf("this.MobileMoreMenuItem('readingCover'");
  assert.ok(wsCopy >= 0 && wsCover > wsCopy, '顶栏菜单遮挡项在复制之后');
  assert.match(workspaceMenu, /this\.readingCoverOn \? '显示全部（取消遮挡）' : '遮住加粗与高亮'/);
});

test('114.2 状态按库 + 栏 + 笔记隔离，切笔记 / 切库 / 重开默认关闭且全揭开', () => {
  const setNote = method(preview, '  setReadingCoverNote(vaultId: string, pane: string, notePath: string): void {');
  const clear = method(preview, '  clearReadingCover(): void {');
  const toggle = method(preview, '  handleReadingCoverToggle(index: number): void {');
  const enable = method(preview, '  setReadingCoverEnabled(enabled: boolean): void {');
  assert.match(setNote, /readingCoverKey\(vaultId, pane, notePath\)/);
  assert.match(clear, /this\.readingCoverEnabled\.clear\(\);/);
  assert.match(clear, /this\.readingCoverRevealed\.clear\(\);/);
  assert.match(toggle, /toggleReadingCoverRevealed\(current, index\)/);
  assert.match(enable, /if \(!enabled\) \{\s*this\.readingCoverRevealed\.delete\(this\.readingCoverNoteKey\);/);
  assert.match(index, /this\.previewBridge\.setReadingCoverNote\(this\.currentVaultId, 'left', this\.currentFilePath\)/);
  assert.match(index, /this\.rightPreviewBridge\.setReadingCoverNote\(this\.currentVaultId, 'right', this\.rightFilePath\)/);
  assert.equal((index.match(/clearReadingCover\(\);/g) ?? []).length, 2, '左右栏加载新笔记各清空一次');
});

test('114.1/114.2 编辑态 / 分享 / 导出不生效；复制过滤与读屏规则', () => {
  const available = method(index, '  private readingCoverAvailable(pane: string): boolean {');
  assert.match(available, /this\.copyNoteBlockedReason\(this\.paneFilePath\(pane\)\)\.length > 0/);
  assert.match(available, /!this\.isPaneEditable\(pane\)/);
  assert.match(available, /this\.smMode !== 'edit'/);
  assert.match(webTs, /if \(!readingCoverOn \|\| editable\) return/);
  assert.match(webTs, /el\.setAttribute\('aria-label', readingCoverAria\(hidden\)\)/);
  assert.match(webTs, /contentElement\.addEventListener\('copy', \(event: ClipboardEvent\)/);
  assert.match(webTs, /event\.clipboardData\.setData\('text\/plain', filtered\)/);
  assert.match(webTs, /applyReadingCover\(\)\s*\},/, 'setEditable 切换时重放遮挡态');
});

test('114.1 色块 CSS token-only、深浅色适配与导出不遮挡；rawfile 已重打包', () => {
  assert.match(build, /#content \.cover-hidden-el \{[\s\S]*?color-mix\(in srgb, var\(--muted\) 24%, var\(--paper\)\)/);
  assert.match(build, /#content \.cover-hidden-el:focus-visible \{/);
  assert.match(build, /#content \.cover-hidden-el, #content \.cover-hidden-el \* \{\s*color: inherit !important/);
  assert.ok(rawHtml.includes('cover-hidden-el'), 'rawfile 应含本版遮挡样式');
  assert.ok(rawHtml.includes('setReadingCover'), 'rawfile 应含本版桥接 API');
});

test('114.2 零文件写入 / 权限 / 依赖 / 埋点', () => {
  assert.match(moduleJson, /"ohos\.permission\.INTERNET"/);
  assert.match(moduleJson, /"ohos\.permission\.FILE_ACCESS_PERSIST"/);
  assert.equal((moduleJson.match(/ohos\.permission\./g) ?? []).length, 2, '权限仍只有两项');
  assert.ok(!/hiAppEvent|analytics/i.test(preview), '遮挡状态不进埋点');
  assert.ok(!/writeAtomic|saveNote|createNote/i.test(preview), '遮挡不写文件');
});
