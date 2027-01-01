import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const preview = readSourceFile(new URL('../../entry/src/main/ets/components/PreviewWebView.ets', import.meta.url));
const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const build = readSourceFile(new URL('../../web/mdpreview/build.mjs', import.meta.url));
const rawHtml = readSourceFile(new URL('../../entry/src/main/resources/rawfile/mdpreview/index.html', import.meta.url));
const webTs = readSourceFile(new URL('../../web/mdpreview/src/index.ts', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

function method(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `找不到源码片段：${signature}`);
  return source.slice(start, source.indexOf('\n  }', start) + 4);
}

test('113.1/113.2 原生桥：Web→ArkTS 上报与 ArkTS→Web 下发均已注册', () => {
  assert.match(webTs, /onHeadingFoldToggle\?: \(index: number\) => void/);
  assert.match(preview, /headingFoldToggleHandler: \(index: number\) => void/);
  assert.match(preview, /this\.proxy\.headingFoldToggleHandler = \(index: number\): void => \{\s*this\.bridge\.handleHeadingFoldToggle\(index\);/);
  assert.match(preview, /'onHeadingFoldToggle'(?:, 'onReadingCoverToggle')?\]\)/);
  assert.match(preview, /setHeadingFolds\(indices: number\[\]\): void \{\s*this\.enqueue\(`window\.__mdpreview\.setHeadingFolds\(\$\{JSON\.stringify\(indices\)\}\)`\);/);
});

test('113.2 折叠态按库 + 栏 + 笔记内存隔离，切笔记 / 切库清空', () => {
  const setNote = method(preview, '  setHeadingFoldNote(vaultId: string, pane: string, notePath: string): void {');
  const clear = method(preview, '  clearHeadingFolds(): void {');
  const toggle = method(preview, '  handleHeadingFoldToggle(index: number): void {');
  assert.match(setNote, /headingFoldKey\(vaultId, pane, notePath\)/);
  assert.match(clear, /this\.headingFoldSets\.clear\(\)/);
  assert.match(toggle, /toggleHeadingFoldIndex\(current, index\)/);
  assert.match(toggle, /this\.impl\?\.setHeadingFolds\(next\)/);
  assert.match(index, /this\.previewBridge\.setHeadingFoldNote\(this\.currentVaultId, 'left', this\.currentFilePath\)/);
  assert.match(index, /this\.rightPreviewBridge\.setHeadingFoldNote\(this\.currentVaultId, 'right', this\.rightFilePath\)/);
  assert.equal((index.match(/clearHeadingFolds\(\);/g) ?? []).length, 2, '左右栏加载新笔记时各清空一次');
});

test('113.1 Web 渲染：标题控件、折叠隐藏、序列化排除、不落盘', () => {
  assert.match(webTs, /import \{ foldedUnitIndices, headingFoldAria \} from '\.\/headingFold\.mjs'/);
  assert.match(webTs, /btn\.contentEditable = 'false'/);
  assert.match(webTs, /btn\.setAttribute\('aria-label', aria\.label\)/);
  assert.match(webTs, /const hidden = foldedUnitIndices\(units, Array\.from\(headingFoldedIndices\)\)/);
  assert.match(webTs, /children\[unitIndex\]\.classList\.add\('fold-hidden'\)/);
  assert.match(webTs, /if \(node\.classList\?\.contains\('fold-toggle'\)\) return ''/);
  assert.match(webTs, /!child\.classList\.contains\('fold-toggle'\)/);
  assert.match(webTs, /arkts\.onHeadingFoldToggle\(idx\)/);
  assert.match(webTs, /if \(toggle === null && !editable\) \{/, '可编辑态不拦截标题点按，保住编辑焦点');
  assert.match(webTs, /setHeadingFolds\(indices: number\[\]\): void \{/);
});

test('113.1 CSS token-only、深浅色与导出不折叠；rawfile 已重打包', () => {
  assert.match(build, /#content \.fold-heading \.fold-toggle \{[\s\S]*?background: var\(--nav\); color: var\(--muted\)/);
  assert.match(build, /#content \.fold-hidden \{ display: none !important; \}/);
  assert.match(build, /#content \.fold-hidden \{ display: block !important; \}/);
  assert.match(build, /#preview-zoom-controls, #image-viewer, #content \.fold-toggle \{ display: none !important; \}/);
  assert.ok(rawHtml.includes('fold-toggle'), 'rawfile 应含本版折叠样式 / 脚本');
  assert.ok(rawHtml.includes('setHeadingFolds'), 'rawfile 应含本版桥接 API');
});

test('113.2 章节 / 搜索 / 待办 / 跟随跳转命中折叠段自动展开', () => {
  const selectChapter = method(index, '  private selectChapter(index: number): void {');
  const selectQuick = method(index, '  private async selectQuickSwitchFile(vaultId: string, relPath: string): Promise<void> {');
  assert.ok((selectChapter.match(/expandAllHeadingFolds\(\);/g) ?? []).length >= 3,
    '章节跳转各预览分支均展开');
  assert.match(selectQuick, /this\.previewBridgeForPane\(this\.quickSwitchTargetPane\)\.expandAllHeadingFolds\(\)/);
  assert.match(index, /preview\.expandHeadingFoldsForLine\(anchorLine\)/);
  assert.match(index, /this\.previewBridgeForPane\(pair\.previewPane\)\.expandHeadingFoldsForLine\(anchor\.line\)/);
});

test('113.2 跳转展开按纯逻辑范围计算；零新增权限 / 依赖 / 埋点', () => {
  const expandLine = method(preview, '  expandHeadingFoldsForLine(line: number): void {');
  assert.match(expandLine, /parseHeadingFoldRanges\(this\.sourceContent\)/);
  assert.match(expandLine, /headingIndicesCoveringLine\(ranges, line\)/);
  assert.match(moduleJson, /"ohos\.permission\.INTERNET"/);
  assert.match(moduleJson, /"ohos\.permission\.FILE_ACCESS_PERSIST"/);
  assert.equal((moduleJson.match(/ohos\.permission\./g) ?? []).length, 2, '权限仍只有两项');
  assert.ok(!/hiAppEvent|analytics/i.test(preview), '折叠态不进埋点');
});
