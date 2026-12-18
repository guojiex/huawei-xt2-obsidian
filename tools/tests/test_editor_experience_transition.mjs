import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { test } from 'node:test';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const source = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));

function extract(startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  assert.ok(start >= 0 && end > start, `could not find source block ${startMarker}`);
  return source.slice(start, end).trim();
}

const methods = [
  extract('  private async selectEditorExperience(', '\n  private isCurrentSimplePreviewTarget('),
  extract('  private isCurrentSimplePreviewTarget(', '\n  private async commitSimplePreviewContent('),
  extract('  private async commitSimplePreviewContent(', '\n  private setSimplePreviewDirty('),
  extract('  private setSimplePreviewDirty(', '\n  private simplePreviewDirty('),
  extract('  private simplePreviewDirty(', '\n  /**\n   * 把预览里最后一次'),
  extract('  private async flushSimplePreviewPane(', '\n  private async flushSimplePreviewChanges('),
  extract('  private async flushSimplePreviewChanges(', '\n  private handleSimplePreviewEdit('),
  extract('  private handleSimplePreviewEdit(', '\n  private async refreshPreviewsForExperienceMode('),
  extract('  private async refreshPreviewsForExperienceMode(', '\n  private setShowLineNumbers('),
  extract('  private async refreshSharedEditability(): Promise<void> {', '\n  private toggleActivePane()'),
  extract('  private previewBridgeForPane(pane: string): PreviewBridge {', '\n  private synchronizePreviewFollowContext('),
  extract('  private isCurrentLeftOpenTarget(', '\n  private isCurrentRightOpenTarget('),
  extract('  private isCurrentRightOpenTarget(', '\n  /**\n   * 读取笔记全文'),
  extract('  private simplePreviewEditable(', '\n  @Builder\n  PaneModeButton('),
  extract('  private simpleWorkspacePane(): string {', '\n  @Builder\n  PaneModeButton('),
  extract('  private activeNotePane(): string {', '\n  private activeFilePath(): string {'),
  extract('  private activeFilePath(): string {', '\n  private activeEditorBridge(): EditorBridge {')
];
const code = transformSync(`class IndexHarness {
  ${methods.join('\n\n  ')}
  paneFilePath(pane) { return pane === 'right' ? this.rightFilePath : this.currentFilePath; }
  ensureEditorExperienceStore() {}
}; module.exports = IndexHarness;`, { loader: 'ts', format: 'cjs' }).code;

function makeSession(vaultId, path, baseline, revision) {
  return {
    vaultId,
    path,
    baseline,
    revision,
    isFor(otherVaultId, otherPath) {
      return this.vaultId === otherVaultId && this.path === otherPath;
    }
  };
}

function createHarness() {
  const calls = [];
  const context = vm.createContext({
    module: { exports: {} },
    promptAction: { showToast: ({ message }) => calls.push('toast:' + message) },
    hilog: { warn: () => {}, error: () => {}, info: () => {} },
    WorkspaceEditGuard: { mark: () => {} },
    DOMAIN: 0,
    TAG: 'IndexHarness',
    setTimeout: (fn, ms) => setTimeout(fn, ms),
    clearTimeout: (id) => clearTimeout(id),
    // 2026-12-15 起 waitForPreviewReady 外移 common/PreviewReady，harness 注入同语义桩：
    // 就绪与超时谁先到都 resolve，绝不 reject。
    waitForPreviewReady: (preview, timeoutMs = 1500) => new Promise((resolve) => {
      let settled = false;
      const finish = () => { if (!settled) { settled = true; resolve(); } };
      const timerId = setTimeout(finish, timeoutMs);
      Promise.resolve(preview.waitUntilReady()).then(() => { clearTimeout(timerId); finish(); });
    })
  });
  vm.runInContext(code, context);
  const app = new context.module.exports();
  Object.assign(app, {
    calls,
    experienceMode: 'simple',
    leftComposing: false,
    rightComposing: false,
    workspaceOpenRequests: 0,
    leftSimplePreviewDirty: false,
    rightSimplePreviewDirty: false,
    leftOpenRequestId: 0,
    rightOpenRequestId: 0,
    sharedEditabilityGeneration: 0,
    currentVaultId: 'local',
    currentFilePath: 'left.md',
    rightFilePath: 'right.md',
    leftSession: makeSession('local', 'left.md', 'left source', 1),
    rightSession: makeSession('local', 'right.md', 'right source', 1),
    activePane: 'left',
    smMode: 'edit',
    rightEditing: false,
    editorExperienceStore: { save: (mode) => { calls.push('save:' + mode); return true; } },
    flushWorkspaceSaves: async () => { calls.push('flush'); return true; },
    refreshSharedEditability: async () => { calls.push('refresh'); },
    // v2.65 实时格式检查：提交预览正文后会刷新状态栏计数；本用例不关心 lint，给无副作用桩。
    applyNoteLintContent: () => {},
    resetSaveFeedback: () => {},
    scheduleSave: () => {},
    scheduleRightSave: () => {},
    syncLeftContentToRight: async () => {},
    syncRightContentToLeft: async () => {},
    notePaneWidth: () => 500,
    editorBridge: {
      ready: true,
      getContent: async () => 'left source',
      getContentSnapshot: async () => ({ text: 'left source', revision: 1 }),
      replaceContentFromPreview: async () => {},
      setEditable: async () => {},
      blur() {}
    },
    rightEditorBridge: {
      ready: true,
      getContent: async () => 'right source',
      getContentSnapshot: async () => ({ text: 'right source', revision: 1 }),
      replaceContentFromPreview: async () => {},
      setEditable: async () => {},
      blur() {}
    },
    previewBridge: { ready: true, requestEditableContent: async () => 'left source' },
    rightPreviewBridge: { ready: true, requestEditableContent: async () => 'right source' },
    pushPreview() {},
    pushRightPreview() {},
    leftSimplePreviewCommit: Promise.resolve(),
    rightSimplePreviewCommit: Promise.resolve()
  });
  return app;
}

test('a failed workspace flush keeps mode and preference unchanged', async () => {
  const app = createHarness();
  app.flushWorkspaceSaves = async () => { app.calls.push('flush'); return false; };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'simple');
  assert.deepEqual(app.calls, ['flush', 'toast:笔记状态尚未就绪，编辑模式未更改']);
});

test('a pending note open prevents a mode switch from flushing an uncommitted target', async () => {
  const app = createHarness();
  app.workspaceOpenRequests = 1;

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'simple');
  assert.deepEqual(app.calls, ['toast:笔记正在切换，请稍后再切换编辑模式']);
});

test('a delayed preview response cannot be written to a newly opened note during mode switch', async () => {
  const app = createHarness();
  app.rightFilePath = '';
  const written = [];
  let resolvePreviewContent;
  app.previewBridge = {
    ready: true,
    requestEditableContent: () => new Promise((resolve) => { resolvePreviewContent = resolve; })
  };
  app.editorBridge.getContent = async () => 'new note source';
  app.editorBridge.replaceContentFromPreview = async (content) => { written.push(content); };

  const switching = app.selectEditorExperience('professional');
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.equal(typeof resolvePreviewContent, 'function');

  app.currentFilePath = 'new-note.md';
  app.leftOpenRequestId++;
  app.workspaceOpenRequests = 1;
  resolvePreviewContent('stale preview content');
  await switching;

  assert.deepEqual(written, []);
  assert.equal(app.experienceMode, 'simple');
});

test('a delayed preview mode refresh cannot publish old text after a new note opens', async () => {
  const app = createHarness();
  app.rightFilePath = '';
  const previews = [];
  let resolveEditorContent;
  app.editorBridge.getContent = () => new Promise((resolve) => { resolveEditorContent = resolve; });
  app.pushPreview = (content) => { previews.push(content); };

  const refreshing = app.refreshPreviewsForExperienceMode();
  await new Promise((resolve) => setTimeout(resolve, 0));
  assert.equal(typeof resolveEditorContent, 'function');

  app.currentFilePath = 'new-note.md';
  app.leftOpenRequestId++;
  resolveEditorContent('stale editor content');
  await refreshing;

  assert.deepEqual(previews, []);
});

test('a delayed preview edit is ignored while a new note is loading', async () => {
  const app = createHarness();
  app.workspaceOpenRequests = 1;
  const written = [];
  app.editorBridge.replaceContentFromPreview = async (content) => { written.push(content); };

  app.handleSimplePreviewEdit('left', 'stale preview content');
  await app.leftSimplePreviewCommit;

  assert.deepEqual(written, []);
  assert.equal(app.leftSimplePreviewDirty, false);
});

test('composition that starts while flushing keeps the current mode and reports the block', async () => {
  const app = createHarness();
  app.flushWorkspaceSaves = async () => {
    app.calls.push('flush');
    app.leftComposing = true;
    return true;
  };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'simple');
  assert.deepEqual(app.calls, ['flush', 'toast:请先完成当前输入，再切换编辑模式']);
});

test('a preview that never becomes ready cannot block a mode switch', async () => {
  const app = createHarness();
  app.previewBridge = { ready: false, waitUntilReady: async () => {} };
  app.rightPreviewBridge = { ready: false, waitUntilReady: async () => {} };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'professional');
  assert.deepEqual(app.calls, ['flush', 'refresh', 'save:professional']);
});

test('a preview that does not answer without pending edits cannot block a mode switch', async () => {
  const app = createHarness();
  app.previewBridge = { ready: true, requestEditableContent: async () => { throw new Error('timeout'); } };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'professional');
  assert.deepEqual(app.calls, ['flush', 'refresh', 'save:professional']);
});

test('pending preview edits that cannot be flushed still block the switch and name the pane', async () => {
  const app = createHarness();
  app.leftSimplePreviewDirty = true;
  app.previewBridge = { ready: true, requestEditableContent: async () => { throw new Error('timeout'); } };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'simple');
  assert.deepEqual(app.calls, ['toast:简单模式的正文尚未同步：左栏预览未回传正文（页面可能不可见），编辑模式未更改']);
});

test('failing to read the editor text is no reason to refuse a mode switch', async () => {
  const app = createHarness();
  const written = [];
  app.editorBridge = {
    ready: true,
    getContent: async () => { throw new Error('getContent 超时'); },
    replaceContentFromPreview: async (content) => { written.push(content); }
  };
  app.previewBridge = { ready: true, requestEditableContent: async () => 'left edited' };

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'professional');
  assert.deepEqual(written, ['left edited']);
  assert.deepEqual(app.calls, ['flush', 'refresh', 'save:professional']);
});

test('switching mode retains the active note and leaves its text and scroll state untouched', async () => {
  const app = createHarness();
  app.activePane = 'right';
  app.leftEditorScrollTop = 120;
  app.rightEditorScrollTop = 280;
  app.lastSavedText = 'left source';
  app.rightLastSavedText = 'right source';
  const activePath = app.activeFilePath();

  await app.selectEditorExperience('professional');

  assert.equal(app.experienceMode, 'professional');
  assert.equal(app.activeFilePath(), activePath);
  assert.equal(app.leftEditorScrollTop, 120);
  assert.equal(app.rightEditorScrollTop, 280);
  assert.equal(app.lastSavedText, 'left source');
  assert.equal(app.rightLastSavedText, 'right source');
  assert.equal(app.leftOpenRequestId, 1);
  assert.equal(app.rightOpenRequestId, 1);
  assert.deepEqual(app.calls, ['flush', 'refresh', 'save:professional']);
});

test('a slow stale editability refresh cannot re-enable a pane after a newer mode state', async () => {
  const app = createHarness();
  app.refreshSharedEditability = Object.getPrototypeOf(app).refreshSharedEditability;
  let resolveOldRightDisable;
  const leftCalls = [];
  const rightCalls = [];
  let leftBlurCount = 0;
  let rightBlurCount = 0;
  app.experienceMode = 'professional';
  app.smMode = 'edit';
  app.rightEditing = false;
  app.editorBridge = {
    ready: true,
    setEditable: async (editable) => { leftCalls.push(editable); },
    blur: () => { leftBlurCount++; }
  };
  app.rightEditorBridge = {
    ready: true,
    setEditable: (editable) => {
      rightCalls.push(editable);
      if (editable === false && resolveOldRightDisable === undefined) {
        return new Promise((resolve) => { resolveOldRightDisable = resolve; });
      }
      return Promise.resolve();
    },
    blur: () => { rightBlurCount++; }
  };

  const oldRefresh = app.refreshSharedEditability();
  assert.deepEqual(rightCalls, [false]);
  app.smMode = 'preview';
  app.rightEditing = true;
  app.activePane = 'right';
  await app.refreshSharedEditability();
  resolveOldRightDisable();
  await oldRefresh;

  assert.deepEqual(leftCalls, [false]);
  assert.deepEqual(rightCalls, [false, true]);
  assert.equal(leftBlurCount, 1);
  assert.equal(rightBlurCount, 0);
});
