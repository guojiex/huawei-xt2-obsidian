import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const pure = html.match(/\/\* SHARE_PICK_PURE_BEGIN \*\/([\s\S]*?)\/\* SHARE_PICK_PURE_END \*\//);
assert.ok(pure, '原型必须保留只发所选的纯逻辑段');
const api = new Function(pure[1] + '\nreturn {shareBodyBlocks,shareBlockText,sharePickedText,shareDraftKey};')();

const SAMPLE = [
  '---', 'title: 内部底线', '---',
  '## 给客户',
  '展柜原定 6 月 28 日到货，验收时间待确认。',
  '请看[[销售/内部底价|产品资料]]',
  '![[附件/内部测算.png]]',
  '',
  '> 引用一句 ^blk-1',
  '',
  '---',
  '',
  '![[附件/只有图.png]]',
  '',
  '## 内部',
  '最多追加 3600 元。',
  '- [ ] 抄送 @李经理',
  '  - [x] 子项 [[客户/报价]]'
].join('\n');

test('110.2 段落列表不含属性区与分隔线，标题单独成行，仅图片段落无可选文字', () => {
  const blocks = api.shareBodyBlocks(SAMPLE);
  assert.deepEqual(blocks.map((b) => b.text.split('\n')[0]), ['给客户', '展柜原定 6 月 28 日到货，验收时间待确认。', '引用一句', '', '内部', '最多追加 3600 元。']);
  assert.equal(blocks[0].heading, true);
  assert.deepEqual(blocks[3].notes, ['图片不进入文字稿']);
  assert.ok(!blocks.some((b) => b.text.includes('内部底线')));
});

test('110.3 所选稿不带双链路径、图片文件名、块 ID 与引用标记', () => {
  const blocks = api.shareBodyBlocks(SAMPLE);
  const text = api.sharePickedText(blocks, new Set([0, 1, 2]));
  assert.equal(text, '给客户\n\n展柜原定 6 月 28 日到货，验收时间待确认。\n请看产品资料\n\n引用一句');
  for (const word of ['销售/', '内部测算', '3600', '^blk', '内部底线']) assert.ok(!text.includes(word), word);
  assert.deepEqual(blocks[1].notes, ['图片不进入文字稿', '双链只保留显示名']);
});

test('110.3 列表保留层级，无显示名的双链改为笔记名并提示核对，像路径的显示名提示', () => {
  const blocks = api.shareBodyBlocks(SAMPLE);
  assert.equal(blocks[5].text, '最多追加 3600 元。\n☐ 抄送 @李经理\n  ☑ 子项 报价');
  assert.ok(blocks[5].notes.includes('双链改为纯文字，请核对'));
  assert.deepEqual(api.shareBlockText('见[[a|销售/底价]]与[说明](https://x.test/a)').notes, ['显示名像内部路径，请核对', '链接只保留文字']);
  assert.equal(api.shareBlockText('见[[a|销售/底价]]与[说明](https://x.test/a)').text, '见销售/底价与说明');
});

test('110.2 空选不回退整篇，仅图片段落勾了也不产出文字', () => {
  const blocks = api.shareBodyBlocks(SAMPLE);
  assert.equal(api.sharePickedText(blocks, new Set()), '');
  assert.equal(api.sharePickedText(blocks, new Set([3])), '');
  assert.match(html, /<button class="primary" id="sharePickNext" type="button"'\+\(count\?'':' disabled'\)\+'>核对文字稿<\/button>/);
  assert.match(html, /\$\('shareContinue'\)\.classList\.toggle\('hidden',!canShare\)/);
});

test('110.4 草稿键区分范围、选段与来源；关闭分享即清空本次会话', () => {
  const a = api.shareDraftKey('n1', 'abc', 'pick', new Set([2, 0]));
  assert.equal(a, api.shareDraftKey('n1', 'abc', 'pick', new Set([0, 2])));
  assert.notEqual(a, api.shareDraftKey('n1', 'abc', 'pick', new Set([0])));
  assert.notEqual(a, api.shareDraftKey('n1', 'abc', 'full', new Set([0, 2])));
  assert.notEqual(a, api.shareDraftKey('n1', 'abd', 'pick', new Set([0, 2])));
  assert.notEqual(a, api.shareDraftKey('n2', 'abc', 'pick', new Set([0, 2])));
  assert.match(html, /\$\('shareDialog'\)\.addEventListener\('close',resetShareTextSession\)/);
  assert.match(html, /ta\.oninput=\(\)=>\{shareDrafts\.set\(draftKey,ta\.value\);\$\('shareContinue'\)\.disabled=!ta\.value\.trim\(\);\}/);
});

test('110.1 文本预览提供「整篇 / 只发所选」分段，整篇仍走既有全文转换', () => {
  assert.match(html, /if\(text\)\{renderShareTextStage\(\);return\}/);
  assert.match(html, /data-share-text-mode="full" role="radio" type="button">整篇<\/button>/);
  assert.match(html, /data-share-text-mode="pick" role="radio" type="button">只发所选<\/button>/);
  assert.match(html, /pick\?sharePickedText\(blocks,sharePicked\):plainShareText\(s\.title,row\.text\)/);
});
