import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');

// 切片跳过 import 区；值依赖由 globals 桩提供。类型注解编译时被擦除。
const source = readSourceFile(
  new URL('../../entry/src/main/ets/model/BlockPanelText.ets', import.meta.url));
const start = source.indexOf('export interface ListKindOption');
assert.ok(start >= 0, '找不到 BlockPanelText 定义起点');

const globals = {
  module: { exports: {} },
  MarkdownComplexBlockEdit: {
    calloutTypes: () => ['note', 'warning'],
    calloutLabels: () => ['笔记', '警告']
  },
  WikiLinkParser: { pathToTarget: (path) => path.replace(/\.md$/i, '') },
  NoteShareService: { isRemoteImage: (src) => /^(https?:|data:|blob:|\/\/)/i.test(src) },
  noteDisplayNameOfPath: (path) => {
    const slash = path.lastIndexOf('/');
    const name = slash >= 0 ? path.substring(slash + 1) : path;
    return name.endsWith('.md') ? name.slice(0, -3) : name;
  }
};
const code = transformSync(source.slice(start) +
  '\nmodule.exports = { BlockPanelText };', { loader: 'ts', format: 'cjs' }).code;
vm.runInContext(code, vm.createContext(globals));
const T = globals.module.exports.BlockPanelText;

const plain = (value) => JSON.parse(JSON.stringify(value));

test('codeLanguageLabel：空语言显示纯文本', () => {
  assert.equal(T.codeLanguageLabel(''), '纯文本');
  assert.equal(T.codeLanguageLabel('ts'), 'ts');
});

test('inlineItemLabel：按同类型前序项序号编号', () => {
  const items = [
    { type: 'link', index: 0 },
    { type: 'image', index: 1 },
    { type: 'link', index: 2 }
  ];
  assert.equal(T.inlineItemLabel(items, items[0]), '链接 1');
  assert.equal(T.inlineItemLabel(items, items[2]), '链接 2');
  assert.equal(T.inlineItemLabel(items, items[1]), '图片 1');
});

test('frontmatterKindLabel：特殊键与类型分支', () => {
  assert.equal(T.frontmatterKindLabel({ key: 'tags', kind: 'list' }), '标签');
  assert.equal(T.frontmatterKindLabel({ key: 'aliases', kind: 'list' }), '别名');
  assert.equal(T.frontmatterKindLabel({ key: 'k', kind: 'list' }), '列表');
  assert.equal(T.frontmatterKindLabel({ key: 'k', kind: 'bool' }), '开关');
  assert.equal(T.frontmatterKindLabel({ key: 'k', kind: 'date' }), '日期');
  assert.equal(T.frontmatterKindLabel({ key: 'k', kind: 'complex' }), '嵌套');
  assert.equal(T.frontmatterKindLabel({ key: 'k', kind: 'string' }), '文本');
});

test('frontmatter 日期：可选择性边界、解析与格式化', () => {
  assert.equal(T.frontmatterDateSelectable('1900-01-31'), true);
  assert.equal(T.frontmatterDateSelectable('1900-01-30'), false);
  assert.equal(T.frontmatterDateSelectable('2100-12-31'), true);
  assert.equal(T.frontmatterDateSelectable('2101-01-01'), false);
  assert.equal(T.frontmatterDateSelectable('bad'), false);
  const date = T.frontmatterDateFromValue('2026-12-23');
  assert.equal(date.getFullYear(), 2026);
  assert.equal(date.getMonth(), 11);
  assert.equal(date.getDate(), 23);
  assert.equal(T.frontmatterDateText(date), '2026-12-23');
  // 跨 vm realm 不能用 instanceof Date 判型，检查可调用的 getTime（同 Date 契约）。
  assert.equal(typeof T.frontmatterDateFromValue('bad').getTime(), 'number');
});

test('callout 类型与折叠选项：未知类型保留、索引口径不变', () => {
  assert.deepEqual(plain(T.calloutTypeOptions(null)), [{ value: '笔记' }, { value: '警告' }]);
  assert.deepEqual(plain(T.calloutTypeOptions({ type: 'custom' })),
    [{ value: '保留：custom' }, { value: '笔记' }, { value: '警告' }]);
  assert.equal(T.calloutTypeIndex(null), -1);
  assert.equal(T.calloutTypeIndex({ type: 'note' }), 0);
  assert.equal(T.calloutTypeIndex({ type: 'custom' }), 0);
  assert.equal(T.calloutTypeValue({ type: 'warning' }), '警告');
  assert.equal(T.calloutFoldIndex('+'), 1);
  assert.equal(T.calloutFoldIndex('-'), 2);
  assert.equal(T.calloutFoldIndex(''), 0);
  assert.equal(T.calloutFoldValue('+'), '默认展开');
  assert.deepEqual(plain(T.calloutFoldOptions()),
    [{ value: '不折叠' }, { value: '默认展开' }, { value: '默认收起' }]);
});

test('wiki 提示与选项：missing / 标题锚点 / 无法解析口径不变', () => {
  assert.equal(T.wikiResolutionMessage('a', 'resolved'), '');
  assert.match(T.wikiResolutionMessage('a', 'missing'), /目标笔记还没有创建/);
  assert.match(T.wikiResolutionMessage('a#x', 'ambiguous'), /标题锚点暂不支持跳转/);
  assert.match(T.wikiResolutionMessage('a', 'ambiguous'), /目标不唯一或路径无效/);
  assert.deepEqual(plain(T.wikiSelectOptions(['a.md', 'dir/b.md'])),
    [{ value: 'a' }, { value: 'dir/b' }]);
  assert.equal(T.wikiSelectedIndex('resolved', 'dir/b.md', ['a.md', 'dir/b.md']), 1);
  assert.equal(T.wikiSelectedIndex('missing', 'a.md', ['a.md']), -1);
  assert.equal(T.wikiSelectValue(false, 'resolved', 'a.md', 'a'), '正在读取双链…');
  assert.equal(T.wikiSelectValue(true, 'resolved', 'dir/b.md', 'dir/b'), 'dir/b');
  assert.equal(T.wikiSelectValue(true, 'missing', '', 'a'), 'a（未创建）');
  assert.equal(T.wikiSelectValue(true, 'missing', '', ''), '重新选择目标');
  assert.equal(T.wikiSelectValue(true, 'ambiguous', '', 'a#x'), 'a#x（暂不支持标题锚点）');
  assert.equal(T.wikiSelectValue(true, 'ambiguous', '', 'a'), 'a（无法解析）');
});

test('wiki 显示文字：别名优先，否则剥笔记扩展名', () => {
  assert.equal(T.wikiDisplayText('别名', 'dir/target.md'), '别名');
  assert.equal(T.wikiDisplayText('', 'dir/target.md'), 'target');
});

test('图片宽度选项：原始 / 240 / 360 / 480 与自定义值兜底', () => {
  assert.deepEqual(plain(T.imageWidthOptions()).map((o) => o.value),
    ['原始', '小 · 240 px', '中 · 360 px', '大 · 480 px']);
  assert.equal(T.imageWidthIndex(''), 0);
  assert.equal(T.imageWidthIndex('360'), 2);
  assert.equal(T.imageWidthIndex('999'), -1);
  assert.equal(T.imageWidthValue(''), '原始');
  assert.equal(T.imageWidthValue('480'), '大 · 480 px');
  assert.equal(T.imageWidthValue('999'), '当前 999 px');
  assert.equal(T.imageWidthForIndex(0), '');
  assert.equal(T.imageWidthForIndex(1), '240');
  assert.equal(T.imageWidthForIndex(2), '360');
  assert.equal(T.imageWidthForIndex(3), '480');
  assert.equal(T.imageWidthForIndex(9), '');
});

test('imageRemote 与列表标记长度 / 选项', () => {
  assert.equal(T.imageRemote(null), false);
  assert.equal(T.imageRemote({ destination: 'https://a/x.png' }), true);
  assert.equal(T.imageRemote({ destination: 'attachments/x.png' }), false);
  assert.equal(T.listItemMarkerLength({ kind: 'task', bullet: '-', taskChecked: true,
    orderedMarker: '', indent: '', body: '', ending: '' }), 6);
  assert.equal(T.listItemMarkerLength({ kind: 'ordered', bullet: '-', taskChecked: false,
    orderedMarker: '1.', indent: '', body: '', ending: '' }), 3);
  assert.equal(T.listItemMarkerLength({ kind: 'bullet', bullet: '-', taskChecked: false,
    orderedMarker: '', indent: '', body: '', ending: '' }), 2);
  assert.deepEqual(plain(T.listKindOptions()),
    [{ kind: 'list', label: '无序' }, { kind: 'ordered', label: '有序' }, { kind: 'task', label: '任务' }]);
});

test('列表内联项定位：块内累计偏移命中对应项', () => {
  const anchor = { from: 100, to: 200 };
  const item = { from: 100, to: 110 };
  const model = {
    items: [
      { kind: 'bullet', bullet: '-', taskChecked: false, orderedMarker: '', indent: '', body: 'abc', ending: '' },
      { kind: 'bullet', bullet: '-', taskChecked: false, orderedMarker: '', indent: '', body: 'def', ending: '' }
    ]
  };
  // 第一项行长：indent 0 + marker 2 + body 3 + ending 0 = 5，偏移 0..4；项 2 从 5 开始。
  assert.equal(T.listItemIndexOfInlineItem(anchor, model, { from: 100, to: 101 }), 0);
  assert.equal(T.listItemIndexOfInlineItem(anchor, model, { from: 105, to: 106 }), 1);
  assert.equal(T.listItemIndexOfInlineItem(anchor, model, { from: 150, to: 151 }), -1);
  assert.equal(T.listItemIndexOfInlineItem(null, model, item), -1);
});

test('source 文案与行动标签', () => {
  assert.equal(T.sourceActionLabel(null), '以源码编辑此块');
  assert.equal(T.sourceActionLabel({ type: 'paragraph', inlineIndex: -1 }), '以源码编辑这一段');
  assert.equal(T.sourceActionLabel({ type: 'paragraph', inlineIndex: 0 }), '以源码编辑这一项');
  assert.match(T.sourceDescription(null), /只显示这一块的 Markdown/);
  assert.match(T.sourceDescription({ type: 'paragraph', inlineIndex: 0 }), /只显示这一项/);
  assert.equal(T.actionLabel(null, false, ''), '');
  assert.equal(T.actionLabel({ tapType: 'image' }, false, ''), '查看大图');
  assert.equal(T.actionLabel({ tapType: 'link' }, false, ''), '打开链接');
  assert.equal(T.actionLabel({ tapType: 'wikilink' }, true, 'resolved'), '打开目标笔记');
  assert.equal(T.actionLabel({ tapType: 'wikilink' }, false, 'resolved'), '');
  assert.equal(T.actionLabel({ tapType: 'inlinecode' }, false, ''), '转为纯文本');
});

test('源级：属性面板及图片子面板委托 BlockPanelText，旧实现不再留在组件', () => {
  const panel = readSourceFile(
    new URL('../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url));
  const imagePanel = readSourceFile(
    new URL('../../entry/src/main/ets/components/BlockPanelImagePanel.ets', import.meta.url));
  assert.match(panel, /from '\.\.\/model\/BlockPanelText'/);
  assert.ok(panel.includes('BlockPanelText.codeLanguageLabel('));
  assert.ok(panel.includes('BlockPanelText.calloutTypeOptions('));
  assert.ok(imagePanel.includes('BlockPanelText.imageWidthValue('));
  assert.ok(imagePanel.includes('BlockPanelText.imageWidthIndex('));
  assert.ok(imagePanel.includes('BlockPanelText.imageWidthForIndex('));
  assert.ok(!panel.includes("return language.length > 0 ? language : '纯文本';"));
});
