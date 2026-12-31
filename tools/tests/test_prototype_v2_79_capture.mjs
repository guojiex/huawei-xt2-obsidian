import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const html = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));
const pure = html.match(/\/\* CAPTURE_PURE_BEGIN \*\/([\s\S]*?)\/\* CAPTURE_PURE_END \*\//);
assert.ok(pure, '原型必须保留随手记的纯逻辑段');
const api = new Function(pure[1] + '\nreturn {CAPTURE_FOLDER,captureFileTitle,captureCanSave,captureBody};')();

test('79.2 标题只用来起文件名：清掉路径与非法字符，留空用保存时间', () => {
  assert.equal(api.CAPTURE_FOLDER, '随手记');
  assert.equal(api.captureFileTitle(' 给/李:经理* ', new Date()), '给 李 经理');
  assert.equal(api.captureFileTitle('..', new Date(2026, 11, 31, 9, 5, 7)), '2026-12-31 090507');
  assert.equal(api.captureFileTitle('', new Date(2026, 0, 2, 23, 59, 0)), '2026-01-02 235900');
});

test('79.2 正文原样保存，只统一换行并补末尾一个换行；只有空白不能保存', () => {
  assert.equal(api.captureBody('  第一行\r\n\r\n# 不是标题也不改'), '  第一行\n\n# 不是标题也不改\n');
  assert.equal(api.captureBody('已有换行\n'), '已有换行\n');
  assert.equal(api.captureCanSave(' \n\t\u3000'), false);
  assert.equal(api.captureCanSave(' 字 '), true);
});

test('79.1 入口在侧栏新建旁与「更多」菜单；面板复用通用弹窗动作行与单屏半模态', () => {
  assert.match(html, /<button aria-haspopup="dialog" aria-label="随手记" class="nav-icon" id="captureEntry" title="随手记">/);
  assert.match(html, /<button aria-haspopup="dialog" id="mobileCapture" type="button">/);
  assert.match(html, /dialog\.className='utility-dialog capture-dialog'/);
  assert.match(html, /<div class="utility-actions"><button id="captureCancel" type="button">取消<\/button><button class="primary" id="captureSave" type="button">保存<\/button><\/div>/);
  assert.match(html, /positionSheetDialog\(dialog\);/);
});

test('79.1 / 79.3 有输入时关闭先确认；保存后不跳走并给出实际路径与三个去向', () => {
  assert.match(html, /function requestClose\(\)\{if\(stage==='edit'&&dirty\(\)\)\{stage='confirm';show\(\);return;\}dialog\.close\(\);\}/);
  assert.match(html, /dialog\.addEventListener\('cancel',event=>\{if\(stage==='edit'&&dirty\(\)\)\{event\.preventDefault\(\);/);
  assert.match(html, /<strong>放弃这次输入？<\/strong>/);
  assert.match(html, /saved=\{id,path:CAPTURE_FOLDER\+'\/'\+title\+'\.md'\};stage='saved';\n\s*render\(\);show\(\);/);
  assert.match(html, /id="captureDone" type="button">完成<\/button><button id="captureAgain" type="button">再记一条<\/button><button class="primary" id="captureOpen" type="button">打开<\/button>/);
  assert.match(html, /if\(vault!==activeVault\)\{toast\('知识库已切换，这条没有保存',false\);return;\}/);
  assert.match(html, /uniqueNoteTitle\(CAPTURE_FOLDER,captureFileTitle\(d\.title,new Date\(\)\)\)/);
});
