import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const storeSource = readSourceFile(new URL('../../entry/src/main/ets/model/RecentErrorStore.ets', import.meta.url));
const settingsSource = readSourceFile(new URL('../../entry/src/main/ets/components/SettingsView.ets', import.meta.url));
const harnessCode = transformSync(`
${storeSource
  .replace(/^import .*\n/gm, '')
  .replace(/^export /gm, '')}
module.exports = {
  RecentErrorStore,
  filterRecentErrors,
  formatRecentError,
  formatRecentErrorFeedback,
  formatRecentErrorsForCopy,
  parseRecentErrorSnapshot,
  serializeRecentErrorSnapshot
};
`, { loader: 'ts', format: 'cjs' }).code;

const mod = { exports: {} };
new Function('module', 'exports', harnessCode)(mod, mod.exports);
const {
  RecentErrorStore,
  filterRecentErrors,
  formatRecentError,
  formatRecentErrorFeedback,
  formatRecentErrorsForCopy,
  parseRecentErrorSnapshot,
  serializeRecentErrorSnapshot
} = mod.exports;

const settingsMethodStart = settingsSource.indexOf('  private refreshRecentErrors(): void {');
const settingsMethodEnd = settingsSource.indexOf('\n  @Builder\n  AgentTab()', settingsMethodStart);
assert.ok(settingsMethodStart >= 0 && settingsMethodEnd > settingsMethodStart,
  'could not find recent-error settings methods');
const settingsMethodsCode = transformSync(`
class SettingsRecentErrorHarness {
  ${settingsSource.slice(settingsMethodStart, settingsMethodEnd).trim()}
}
module.exports = SettingsRecentErrorHarness;
`, { loader: 'ts', format: 'cjs' }).code;

function makeStore(values) {
  const preferences = {
    getSync(key, defaultValue) {
      return values.has(key) ? values.get(key) : defaultValue;
    },
    putSync(key, value) {
      values.set(key, value);
    },
    flushSync() {}
  };
  return new RecentErrorStore({}, preferences);
}

const DAY_MS = 24 * 60 * 60 * 1000;

function recordAt(timestamp, phase = 'build_commit_copy') {
  return {
    timestamp,
    operation: 'settings',
    phase,
    category: 'clipboard_failure',
    outcome: 'not_completed',
    nextStep: 'retry'
  };
}

test('shows only records inside the rolling seven-day window, inclusive at both ends', () => {
  assert.equal(RecentErrorStore.VISIBLE_DAYS, 7);
  const now = 1800000000000;
  const records = [
    recordAt(now + 1),
    recordAt(now),
    recordAt(now - 3 * DAY_MS),
    recordAt(now - 7 * DAY_MS),
    recordAt(now - 7 * DAY_MS - 1)
  ];
  const filtered = filterRecentErrors(records, now);
  assert.deepEqual(filtered.map((record) => record.timestamp), [
    now,
    now - 3 * DAY_MS,
    now - 7 * DAY_MS
  ]);
  assert.equal(records.length, 5);
  assert.equal(filtered[1], records[2]);
});

test('recent-error filtering keeps order and the existing twenty-record cap', () => {
  const now = 1800000000000;
  const records = [];
  for (let i = 0; i < RecentErrorStore.LIMIT + 5; i++) {
    records.push(recordAt(now - i * 1000));
  }
  const filtered = filterRecentErrors(records, now);
  assert.equal(filtered.length, RecentErrorStore.LIMIT);
  assert.equal(filtered[0], records[0]);
  assert.equal(filtered[filtered.length - 1], records[RecentErrorStore.LIMIT - 1]);
});

test('old errors stay persisted but are hidden while a new error still appears', () => {
  const values = new Map();
  const now = Date.now();
  const oldRecord = recordAt(now - 30 * DAY_MS);
  values.set('latest', JSON.stringify({ schemaVersion: 1, records: [oldRecord] }));
  const store = makeStore(values);
  assert.equal(store.load().length, 1);

  assert.equal(store.recordFailure(
    'settings', 'recent_errors_copy', 'clipboard_failure', 'not_completed', 'retry'
  ), true);
  const records = store.load();
  assert.equal(records.length, 2);
  assert.deepEqual(filterRecentErrors(records, Date.now()).map((record) => record.phase), [
    'recent_errors_copy'
  ]);
  assert.ok(values.get('latest').includes(String(now - 30 * DAY_MS)));
  assert.ok(values.get('latest').includes('build_commit_copy'));
});

test('persists fixed diagnostics across store recreation', () => {
  const values = new Map();
  const first = makeStore(values);
  assert.equal(first.recordFailure(
    'settings', 'build_commit_copy', 'clipboard_failure', 'not_completed', 'retry'
  ), true);

  const reopened = makeStore(values);
  const records = reopened.load();
  assert.equal(records.length, 1);
  assert.match(formatRecentError(records[0]), /复制构建提交号/);
  assert.match(formatRecentErrorsForCopy(records), /下一步：稍后重试/);
});

test('formats an actionable status-unknown failure without inventing a cause', () => {
  const message = formatRecentErrorFeedback(
    'note', 'save', 'unknown', 'status_unknown', 'check_status'
  );
  assert.match(message, /笔记 \/ 保存失败/);
  assert.match(message, /完成状态未确认/);
  assert.match(message, /原因未确定/);
  assert.match(message, /检查当前状态/);
  assert.equal(serializeRecentErrorSnapshot([{
    timestamp: 1,
    operation: 'note',
    phase: 'save',
    category: 'unknown',
    outcome: 'status_unknown',
    nextStep: 'check_status'
  }]).length > 0, true);
});

test('retains the newest twenty records and stays within the serialized size cap', () => {
  const values = new Map();
  const store = makeStore(values);
  for (let i = 0; i < RecentErrorStore.LIMIT + 1; i++) {
    assert.equal(store.recordFailure(
      'settings', 'recent_errors_copy', 'clipboard_failure', 'not_completed', 'retry'
    ), true);
  }

  const records = store.load();
  assert.equal(records.length, RecentErrorStore.LIMIT);
  const raw = values.get('latest');
  assert.ok(raw.length <= RecentErrorStore.MAX_SERIALIZED_LENGTH);
});

test('rejects unsupported snapshots and enum values', () => {
  assert.equal(parseRecentErrorSnapshot('{"schemaVersion":2,"records":[]}'), null);
  assert.equal(parseRecentErrorSnapshot('{"schemaVersion":1,"records":[{}]}'), null);
  assert.equal(parseRecentErrorSnapshot('x'.repeat(RecentErrorStore.MAX_SERIALIZED_LENGTH + 1)), null);
  assert.equal(serializeRecentErrorSnapshot([{
    timestamp: 1,
    operation: 'settings',
    phase: 'build_commit_copy',
    category: 'not-allowlisted',
    outcome: 'not_completed',
    nextStep: 'retry'
  }]), '');
});

test('records the real error code and message in local diagnostics', () => {
  const values = new Map();
  const store = makeStore(values);
  assert.equal(store.recordFailure(
    'file', 'delete', 'unknown', 'status_unknown', 'check_status', 13900002, 'No such file or directory'
  ), true);

  const records = store.load();
  assert.equal(records.length, 1);
  assert.equal(records[0].code, 13900002);
  assert.equal(records[0].message, 'No such file or directory');
  const pageText = formatRecentError(records[0]);
  const clipboardText = formatRecentErrorsForCopy(records);
  const persistedText = values.get('latest');
  for (const text of [pageText, clipboardText]) {
    assert.match(text, /错误码：13900002/);
    assert.match(text, /原因：No such file or directory/);
  }
  assert.match(persistedText, /13900002/);
  assert.match(persistedText, /No such file or directory/);
});

test('loads legacy snapshots without code or message and truncates overlong messages', () => {
  const values = new Map();
  values.set('latest', JSON.stringify({
    schemaVersion: 1,
    records: [{
      timestamp: 1,
      operation: 'settings',
      phase: 'build_commit_copy',
      category: 'clipboard_failure',
      outcome: 'not_completed',
      nextStep: 'retry'
    }]
  }));
  const store = makeStore(values);
  const records = store.load();
  assert.equal(records.length, 1);
  assert.equal(records[0].code, -1);
  assert.equal(records[0].message, '');
  assert.doesNotMatch(formatRecentError(records[0]), /错误码|原因/);

  const longMessage = 'x'.repeat(RecentErrorStore.MAX_MESSAGE_LENGTH + 50);
  assert.equal(store.recordFailure(
    'file', 'delete', 'unknown', 'status_unknown', 'check_status', 13900002, longMessage
  ), true);
  const loaded = store.load();
  assert.equal(loaded[0].message.length, RecentErrorStore.MAX_MESSAGE_LENGTH);
  assert.ok(values.get('latest').length <= RecentErrorStore.MAX_SERIALIZED_LENGTH);
});

test('rejects records with a non-numeric code or non-string message', () => {
  const base = {
    timestamp: 1,
    operation: 'settings',
    phase: 'build_commit_copy',
    category: 'clipboard_failure',
    outcome: 'not_completed',
    nextStep: 'retry'
  };
  assert.equal(parseRecentErrorSnapshot(JSON.stringify({
    schemaVersion: 1,
    records: [Object.assign({}, base, { code: '13900002' })]
  })), null);
  assert.equal(parseRecentErrorSnapshot(JSON.stringify({
    schemaVersion: 1,
    records: [Object.assign({}, base, { message: 42 })]
  })), null);
  assert.equal(parseRecentErrorSnapshot(JSON.stringify({
    schemaVersion: 1,
    records: [Object.assign({}, base, { code: 13900002, message: 'No such file or directory' })]
  })).records[0].code, 13900002);
});

test('keeps persisting records by dropping the oldest messages when the serialized cap is hit', () => {
  const values = new Map();
  const store = makeStore(values);
  const filler = 'm'.repeat(RecentErrorStore.MAX_MESSAGE_LENGTH);
  for (let i = 0; i < RecentErrorStore.LIMIT; i++) {
    assert.equal(store.recordFailure(
      'file', 'delete', 'unknown', 'status_unknown', 'check_status', 13900002, filler
    ), true);
  }
  assert.equal(store.recordFailure(
    'file', 'move', 'unknown', 'status_unknown', 'check_status', 13900002, 'newest failure'
  ), true);

  const records = store.load();
  assert.equal(records.length, RecentErrorStore.LIMIT);
  assert.equal(records[0].phase, 'move');
  assert.equal(records[0].message, 'newest failure');
  assert.ok(values.get('latest').length <= RecentErrorStore.MAX_SERIALIZED_LENGTH);
});

test('drops unknown extra fields and rejects non-allowlisted diagnostics values', () => {
  const secrets = [
    'note-title: Private Title',
    'file-name: secret.md',
    'path: /private/vault/secret.md',
    'body: confidential note text',
    'word-count: 427',
    'tags: personal,finance',
    'token: ghp_private_example',
    'credential: user:password',
    'remote-url: https://user:token@example.com/private.git',
    'exception: request failed with private response'
  ];
  const rejectedValues = new Map();
  assert.equal(makeStore(rejectedValues).recordFailure(
    'settings', 'build_commit_copy', injectedExceptionValue(secrets), 'not_completed', 'retry'
  ), false);
  assert.equal(rejectedValues.has('latest'), false);

  const values = new Map();
  const store = makeStore(values);
  const injectedRecord = {
    timestamp: Date.now(),
    operation: 'settings',
    phase: 'build_commit_copy',
    category: 'clipboard_failure',
    outcome: 'not_completed',
    nextStep: 'retry',
    noteTitle: secrets[0],
    fileName: secrets[1],
    path: secrets[2],
    body: secrets[3],
    wordCount: secrets[4],
    tags: secrets[5],
    token: secrets[6],
    credential: secrets[7],
    remoteUrl: secrets[8],
    errorMessage: secrets[9]
  };
  values.set('latest', JSON.stringify({ schemaVersion: 1, records: [injectedRecord] }));

  const records = store.load();
  assert.equal(records.length, 1);
  const pageText = formatRecentError(records[0]);
  const clipboardText = formatRecentErrorsForCopy(records);
  for (const secret of secrets) {
    assert.ok(!pageText.includes(secret));
    assert.ok(!clipboardText.includes(secret));
  }
  assert.match(pageText, /设置/);
  assert.match(clipboardText, /复制构建提交号/);
  assert.equal(formatRecentError({
    timestamp: secrets[0],
    operation: secrets[6],
    phase: 'build_commit_copy',
    category: 'clipboard_failure',
    outcome: 'not_completed',
    nextStep: 'retry'
  }), '诊断记录无效');

  const diagnosticsStart = settingsSource.indexOf('  private async copyBuildCommit()');
  const diagnosticsEnd = settingsSource.indexOf('  @Builder\n  AgentTab()', diagnosticsStart);
  const diagnosticsHandlers = settingsSource.slice(diagnosticsStart, diagnosticsEnd);
  assert.doesNotMatch(storeSource, /hilog\.|console\.(?:log|error)|error\.(?:message|stack)/);
  assert.doesNotMatch(diagnosticsHandlers, /hilog\.|console\.(?:log|error)|error\.(?:message|stack)|String\(error\)/);
});

function injectedExceptionValue(secrets) {
  return secrets.join('\n');
}

test('settings displays and copies the same formatted recent records', () => {
  assert.match(settingsSource, /Text\(formatRecentError\(record\)\)/);
  assert.match(settingsSource, /formatRecentErrorsForCopy\(this\.recentErrors\)/);
  assert.ok(settingsSource.includes('Text(`最近错误（仅显示最近 ${RecentErrorStore.VISIBLE_DAYS} 天）`)'));
  assert.ok(settingsSource.includes('Text(`暂无最近 ${RecentErrorStore.VISIBLE_DAYS} 天内的错误记录`)'));
  assert.ok(settingsSource.includes('filterRecentErrors(records ?? [], Date.now())'));
  assert.match(settingsSource, /最近错误记录暂不可用/);
  assert.match(settingsSource, /已复制最近错误记录/);
  assert.match(settingsSource, /RecentErrorSection\(\)/);
});

test('settings refresh drops old records from display and copy without clearing the store', async () => {
  assert.equal(typeof filterRecentErrors, 'function');
  const now = Date.now();
  const oldRecord = recordAt(now - 30 * DAY_MS);
  const recentRecord = recordAt(now - 60 * 1000, 'recent_errors_copy');
  const loaded = [recentRecord, oldRecord];
  const settingsModule = { exports: {} };
  let copied = null;
  vm.runInContext(settingsMethodsCode, vm.createContext({
    module: settingsModule,
    exports: settingsModule.exports,
    filterRecentErrors,
    formatRecentErrorsForCopy,
    formatRecentError,
    copyPlainText: async (content) => { copied = content; },
    promptAction: { showToast() {} }
  }));
  const page = new settingsModule.exports();
  page.recentErrorStore = {
    recordFailure() { return true; },
    isAvailable() { return true; },
    load() { return loaded; }
  };

  page.refreshRecentErrors();

  assert.equal(page.recentErrors.length, 1);
  assert.equal(page.recentErrors[0].phase, 'recent_errors_copy');
  assert.equal(loaded.length, 2);
  await page.copyRecentErrors();
  assert.ok(copied.includes('复制错误记录'));
  assert.ok(!copied.includes('复制构建提交号'));
});

test('recent-error clipboard failure stores only a fixed diagnostic and shows safe feedback', async () => {
  const secret = '/private/vault/note.md token=private-token';
  const calls = [];
  const toasts = [];
  const board = {
    async setData() { throw new Error(secret); }
  };
  const settingsModule = { exports: {} };
  // 2026-12-15 起剪贴板样板收口 common/Clipboard.copyPlainText：桩模拟写入失败，
  // 必须触发调用方传入的 onFailure（错误记录埋点）并给出失败 toast，且不吞秘密。
  vm.runInContext(settingsMethodsCode, vm.createContext({
    module: settingsModule,
    exports: settingsModule.exports,
    filterRecentErrors,
    formatRecentErrorsForCopy,
    formatRecentError,
    copyPlainText: async (_content, _successMessage, failureMessage, onFailure) => {
      try {
        await board.setData();
      } catch (_error) {
        if (onFailure !== undefined) {
          onFailure();
        }
        toasts.push(failureMessage);
      }
    },
    promptAction: { showToast(value) { toasts.push(value.message); } }
  }));
  const page = new settingsModule.exports();
  page.recentErrors = [{
    timestamp: Date.now(),
    operation: 'settings',
    phase: 'build_commit_copy',
    category: 'clipboard_failure',
    outcome: 'not_completed',
    nextStep: 'retry'
  }];
  page.recentErrorStore = {
    recordFailure(...args) {
      calls.push(args);
      return true;
    },
    isAvailable() { return true; },
    load() { return page.recentErrors; }
  };

  await page.copyRecentErrors();

  assert.deepEqual(calls, [[
    'settings', 'recent_errors_copy', 'clipboard_failure', 'not_completed', 'retry'
  ]]);
  assert.deepEqual(toasts, ['复制失败，请稍后重试']);
  assert.ok(!JSON.stringify(calls).includes(secret));
  assert.ok(!toasts.join('\n').includes(secret));
});
