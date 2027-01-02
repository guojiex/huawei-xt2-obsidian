import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const userErrorSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/UserErrorMessages.ets', import.meta.url));
const sourceFiles = {
  index: readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url)),
  shareFlow: readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareFlowPanel.ets', import.meta.url)),
  blockPanel: readSourceFile(
    new URL('../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url)),
  sync: readSourceFile(new URL('../../entry/src/main/ets/pages/SyncPage.ets', import.meta.url)),
  settings: readSourceFile(new URL('../../entry/src/main/ets/components/SettingsView.ets', import.meta.url)),
  switcher: readSourceFile(new URL('../../entry/src/main/ets/components/QuickSwitcher.ets', import.meta.url)),
  agent: readSourceFile(new URL('../../entry/src/main/ets/components/AgentWorkspace.ets', import.meta.url)),
  editor: readSourceFile(new URL('../../entry/src/main/ets/components/EditorWebView.ets', import.meta.url)),
  preview: readSourceFile(new URL('../../entry/src/main/ets/components/PreviewWebView.ets', import.meta.url)),
  imageDialog: readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareImagePreviewDialog.ets', import.meta.url)),
  fileDialog: readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareFilePreviewDialog.ets', import.meta.url)),
  textDialog: readSourceFile(
    new URL('../../entry/src/main/ets/components/ShareTextPreviewDialog.ets', import.meta.url)),
  agentRuntime: readSourceFile(
    new URL('../../entry/src/main/ets/model/AgentRuntime.ets', import.meta.url)),
  trash: readSourceFile(
    new URL('../../entry/src/main/ets/components/TrashView.ets', import.meta.url)),
  intent: readSourceFile(
    new URL('../../entry/src/main/ets/entryability/InsightIntentExecutorImpl.ets', import.meta.url))
};

const userErrorCode = transformSync(`
${userErrorSource.replace(/^export /gm, '')}
module.exports = { shareFailureMessage };
`, { loader: 'ts', format: 'cjs' }).code;
const userErrorModule = { exports: {} };
new Function('module', 'exports', userErrorCode)(userErrorModule, userErrorModule.exports);
const { shareFailureMessage } = userErrorModule.exports;
const feedbackStart = sourceFiles.index.indexOf('  private toastRegistryError(');
const feedbackEnd = sourceFiles.index.indexOf('\n  // ===== 1.7 回收站', feedbackStart);
assert.ok(feedbackStart >= 0 && feedbackEnd > feedbackStart, 'could not find Index.toastRegistryError');
const feedbackMethod = sourceFiles.index.slice(feedbackStart, feedbackEnd).trim();
const feedbackCode = transformSync(`
class IndexFailureFeedbackHarness { ${feedbackMethod} }
module.exports = IndexFailureFeedbackHarness;
`, { loader: 'ts', format: 'cjs' }).code;
const feedbackModule = { exports: {} };
vm.runInContext(feedbackCode, vm.createContext({
  module: feedbackModule, exports: feedbackModule.exports, DOMAIN: 0, TAG: 'test',
  hilog: { warn() {} }
}));

test('share exceptions surface their real message instead of replacing it', () => {
  // 2026-11-11 用户拍板：数据是用户自己的，分享失败直出真实错误。
  const secret = 'path=/private/vault/note.md token=secret-token response=private';
  const phases = ['image_prepare', 'text_prepare', 'file_prepare', 'handoff'];
  for (const phase of phases) {
    assert.equal(shareFailureMessage(new Error(secret), phase), secret);
  }
  assert.match(shareFailureMessage(
    new Error('文本超过系统分享 200 KB 限制，请删减内容后重试或改用 Markdown / ZIP。'),
    'text_prepare'
  ), /200 KB/);
  // 直出行为源级锁定；分享域两处 link 失败分支透传真实 message
  assert.doesNotMatch(userErrorSource, /SAFE_SHARE_MESSAGES|startsWith\(/);
  assert.match(sourceFiles.shareFlow, /linkFailureReason\.length > 0 \? linkFailureReason/);
  assert.match(sourceFiles.shareFlow, /'远端链接准备失败：' \+ linkNoticeReason/);
});

test('errors without a message fall back to phase guidance', () => {
  const phases = ['image_prepare', 'text_prepare', 'file_prepare', 'handoff'];
  for (const phase of phases) {
    assert.match(shareFailureMessage({}, phase), /原因未确定/);
  }
});

test('missing-image errors keep their real message including the referenced path', () => {
  const message = shareFailureMessage(
    new Error('缺少本地图片，未生成分享文件：/private/vault/assets/secret.png'),
    'file_prepare'
  );
  assert.equal(message, '缺少本地图片，未生成分享文件：/private/vault/assets/secret.png');
});

test('registry failures identify the operation and pass the real error code and message into diagnostics', () => {
  const Harness = feedbackModule.exports;
  const app = new Harness();
  const calls = [];
  app.showFailureFeedback = (...args) => calls.push(args);

  app.toastRegistryError('保存失败', new Error('/private/vault/note.md'), 'note', 'save');
  app.toastRegistryError('删除失败', new Error('/private/vault'), 'vault', 'delete');
  app.toastRegistryError('新建笔记失败', new Error('/private/vault/new.md'), 'file', 'create');
  app.toastRegistryError('移动失败', new Error('/private/vault/path'), 'file', 'move');
  const enoent = new Error('No such file or directory');
  enoent.code = 13900002;
  app.toastRegistryError('删除失败', enoent, 'file', 'delete');

  assert.deepEqual(calls.slice(0, 4).map((args) => args.slice(0, 5)), [
    ['note', 'save', 'unknown', 'status_unknown', 'retry'],
    ['vault', 'delete', 'unknown', 'status_unknown', 'check_status'],
    ['file', 'create', 'unknown', 'status_unknown', 'check_status'],
    ['file', 'move', 'unknown', 'status_unknown', 'check_status']
  ]);
  assert.match(calls[0][5], /恢复草稿仍保留/);
  assert.match(calls[1][5], /知识库删除结果未确认/);
  assert.match(calls[2][5], /笔记创建结果未确认/);
  assert.match(calls[3][5], /原位置和目标位置/);

  assert.deepEqual(calls.slice(0, 4).map((args) => [args[6], args[7]]), [
    [-1, '/private/vault/note.md'],
    [-1, '/private/vault'],
    [-1, '/private/vault/new.md'],
    [-1, '/private/vault/path']
  ]);
  assert.equal(calls[4][6], 13900002);
  assert.equal(calls[4][7], 'No such file or directory');
});

test('critical failure surfaces keep their guarded error paths', () => {
  assert.doesNotMatch(sourceFiles.index, /showToast\(\{\s*message:\s*(?:err|error)\.message/);
  assert.doesNotMatch(sourceFiles.sync, /appendLog\(\s*(?:err|error)\.message/);
  assert.doesNotMatch(sourceFiles.sync, /appendLog\([^;\n]*\+\s*(?:err|error)\.message/);
  // 46.9（V-01，用户裁定）：同步操作失败文案先经 explainError 分类，再追加「底层错误：<detail>」；
  // detail 由 syncFailureDetail 统一取 err.message 并做令牌脱敏（EM-K3），不直接散写 err.message。
  assert.match(sourceFiles.sync, /appendLog\(label \+[\s\S]*?explainError\(detail\)[\s\S]*?'。底层错误：' \+ detail/);
  assert.doesNotMatch(sourceFiles.sync, /return message;/);
  assert.doesNotMatch(sourceFiles.settings, /this\.(?:resetError|agentMessage)\s*=\s*err\.message/);
  assert.doesNotMatch(sourceFiles.switcher, /fullTextError\s*=\s*\(error as Error\)\.message/);
  assert.doesNotMatch(sourceFiles.agent, /this\.statusText\s*=\s*err\.message/);
  // v2.20 20.5：onErrorReceive 允许 hilog 记录 getErrorInfo()；仍禁止把 error.message 直接外露。
  assert.doesNotMatch(sourceFiles.editor, /error\.message/);
  // v2.20 20.5：PreviewWebView 解码失败允许 hilog 记录 code/message（仅日志，不外露给用户）。
  assert.match(sourceFiles.index, /recordFailure\(operation, phase, category, outcome, nextStep, code, message\)/);
  assert.match(sourceFiles.index, /private toastRegistryError\([\s\S]*RecentErrorOperation[\s\S]*RecentErrorPhase/);
  assert.equal(
    (sourceFiles.index.match(/recordBackgroundFailure\('editor_preview', 'bridge', 'unknown', 'status_unknown', 'retry'\)/g) ?? []).length +
    (sourceFiles.blockPanel.match(/recordBackgroundFailure\('editor_preview', 'bridge', 'unknown', 'status_unknown', 'retry'\)/g) ?? []).length,
    3
  );
  assert.match(sourceFiles.agentRuntime, /event\.result = AgentRuntime\.failureMessage\(event\.errorCode\)/);
  assert.doesNotMatch(sourceFiles.agentRuntime, /event\.result\s*=\s*err\.message/);
  assert.doesNotMatch(sourceFiles.agentRuntime, /setAssistantText\(assistant,\s*'执行未完成：'\s*\+\s*err\.message/);
  assert.match(sourceFiles.agentRuntime, /'AMBIGUOUS_TARGET',\s*'CREATE_CONFLICT'/);
  assert.match(sourceFiles.agentRuntime, /case 'AMBIGUOUS_TARGET':[\s\S]*?case 'CREATE_CONFLICT':/);
  assert.doesNotMatch(sourceFiles.intent, /err\.message|String\(error\)/);
  assert.match(sourceFiles.intent, /操作完成状态未确认/);
  assert.doesNotMatch(sourceFiles.intent, /'不支持的端插件工具：'\s*\+\s*name/);
  assert.match(sourceFiles.trash, /回收站读取失败；内容未从回收站移除/);
  assert.match(sourceFiles.trash, /旧回收站迁移未完成；原目录已保留/);
  // v2.119：文件 / 文本预览的分享动作统一走 ShareActionGuard；图片预览的生成链仍直接映射。
  assert.match(sourceFiles.imageDialog, /shareFailureMessage\(error,/);
  for (const file of [sourceFiles.fileDialog, sourceFiles.textDialog]) {
    assert.match(file, /ShareActionGuard\.run\(/);
  }
});
