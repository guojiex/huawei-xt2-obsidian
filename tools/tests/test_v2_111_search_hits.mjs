import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const pure = html.match(/\/\* SEARCH_HITS_PURE_BEGIN \*\/([\s\S]*?)\/\* SEARCH_HITS_PURE_END \*\//);
assert.ok(pure, '原型必须保留搜索命中段的纯逻辑段');
const api = new Function(pure[1] + '\nreturn {SEARCH_HIT_LIMIT,searchHits,searchMarkParts};')();

const NOTE = [
  '---', 'title: 运费底线', '---',
  '先说运费。',
  '## 一期',
  '- [ ] 一期**运费**已含，见[[客户/报价|报价]]',
  '## 二期运费',
  '另计，待对方确认。'
].join('\n');

test('111.1 命中带所在小节：开头、小节内、标题本身；属性区不参与', () => {
  const hits = api.searchHits(NOTE, '运费');
  assert.deepEqual(hits.map((h) => [h.section, h.heading, h.sentence]), [
    ['', false, '先说运费。'],
    ['一期', false, '一期运费已含，见报价'],
    ['', true, '二期运费']
  ]);
  assert.match(html, /esc\(h\.heading\?'小节标题':\(h\.section\|\|'开头'\)\)/);
});

test('111.1 长行只取命中词前后一段并加省略号，大小写不敏感', () => {
  const line = 'a'.repeat(40) + 'Freight' + 'b'.repeat(80);
  const [hit] = api.searchHits(line, 'freight');
  assert.equal(hit.sentence, '…' + 'a'.repeat(24) + 'Freight' + 'b'.repeat(48) + '…');
  assert.deepEqual(api.searchMarkParts('运费含运费', '运费'), [
    { text: '运费', hit: true }, { text: '含', hit: false }, { text: '运费', hit: true }
  ]);
  assert.deepEqual(api.searchHits(NOTE, '  '), []);
});

test('111.2 同一篇只占一个结果位，文件名命中也能展开正文命中，最多列 5 处', () => {
  assert.equal(api.SEARCH_HIT_LIMIT, 5);
  assert.match(html, /byName\?'正文 '\+rest\+' 处':'还有 '\+rest\+' 处'/);
  assert.match(html, /const rest=byName\?hits\.length:Math\.max\(0,hits\.length-1\)/);
  assert.match(html, /其余 '\+\(hits\.length-shown\.length\)\+' 处见原文/);
  assert.match(html, /data-search-more="'\+esc\(n\.id\)\+'" aria-expanded="'\+open\+'"/);
});

test('111.2 展开 / 收起保持滚动位置并把焦点留在按钮上', () => {
  assert.match(html, /const id=more\.dataset\.searchMore,top=\$\('quickSearchResults'\)\.scrollTop;/);
  assert.match(html, /renderQuickSearch\(\);\$\('quickSearchResults'\)\.scrollTop=top;/);
  assert.match(html, /if\(again\)again\.focus\(\);return;/);
});

test('111.3 点命中处打开并定位该段', () => {
  assert.match(html, /closeQuickSearch\(\);selectNote\(id\);revealSearchHit\(id,hit\);/);
  assert.match(html, /block\.scrollIntoView\(\{block:'center'\}\);block\.classList\.add\('search-hit-flash'\)/);
});

test('111.4 从结果打开后保留搜索；主动关闭、改词、切库都不恢复', () => {
  assert.match(html, /searchReturn=\{vault:activeVault,query,expanded:Array\.from\(searchExpanded\),scrollTop:\$\('quickSearchResults'\)\.scrollTop,noteId:id,hit:hitIndex\};searchKeep=true;/);
  assert.match(html, /const back=searchReturn&&searchReturn\.vault===activeVault\?searchReturn:null;/);
  assert.match(html, /if\(!searchKeep\)\{searchReturn=null;searchExpanded=new Set\(\);\}searchKeep=false;/);
  assert.match(html, /if\(searchReturn&&searchReturn\.query!==\$\('quickSearchInput'\)\.value\.trim\(\)\)\{searchReturn=null;searchExpanded=new Set\(\);\}/);
  assert.match(html, /if\(query&&searchScope==='current'\)\{searchReturn=/);
  assert.match(html, /\(last\?' aria-current="true" title="上次打开"':''\)/);
});
