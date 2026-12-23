/*
 * v2.74 全库待办视图 —— 库内扫描与流程编排契约测试（需求 §74.2）。
 *
 * 被测：
 *   - entry/src/main/ets/model/TodoScanService.ets（scanAccess：聚合 / 计数 / 单篇失败 / 整体失败 / 分块让出）
 *   - entry/src/main/ets/model/TodoScanFlow.ets（scanTodoFor：注册表取 access → 委托 → 异常收敛）
 *
 * 装载方式：
 *   - TodoScanService 只依赖 VaultAccess 与 TodoTasks，直接 esbuild bundle 成 CJS 后在当前 realm 执行；
 *     VaultAccess 在 Node 侧会拉起 ErrorCode，均为纯逻辑，无 @kit 依赖。
 *   - TodoScanFlow 依赖 VaultRegistry（会拉 @kit），照 test_vault_stats.mjs 的办法切片 vm 装载，
 *     TodoScanService 用桩注入；另用真实 TodoScanService 跑端到端。
 *
 * 说明：过期回包按 vaultId / 代次丢弃、Index 接线、失败态文案属页面与 Index 的测试范围，不在本文件。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile, resolveSourcePath } from './lib/source.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { buildSync, transformSync } = require('esbuild');

const serviceSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/TodoScanService.ets', import.meta.url));
const flowSource = readSourceFile(
  new URL('../../entry/src/main/ets/model/TodoScanFlow.ets', import.meta.url));

// 直接 bundle TodoScanService（连带解出 TodoTasks / VaultAccess 的纯逻辑依赖）。
const bundle = buildSync({
  entryPoints: [resolveSourcePath(
    new URL('../../entry/src/main/ets/model/TodoScanService.ets', import.meta.url))],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  write: false,
  resolveExtensions: ['.ets', '.ts', '.js'],
  loader: { '.ets': 'ts' }
}).outputFiles[0].text;

const serviceModule = { exports: {} };
new Function('module', 'exports', 'require', bundle)(
  serviceModule, serviceModule.exports, (name) => {
    throw new Error('unexpected runtime require: ' + name);
  });
const { TodoScanService } = serviceModule.exports;

/** 跨 realm 的数组 / 对象过 JSON 化再 deepEqual（原型不同会被 strict 拒绝）。 */
const plain = (value) => JSON.parse(JSON.stringify(value));

/**
 * 只暴露 VaultAccess 本任务允许的三个只读方法的 fake access：
 *   - allNotes() 默认按 entries 顺序返回路径（可用 options.notePaths 覆盖）；
 *   - readText() 默认查 entries 映射，可抛错 / 返回非字符串（options.readText 覆盖）；
 *   - snapshotReport() 默认失败=false，可抛错或 failed=true。
 * calls 记录调用情况，用来验证读取顺序、先取 report 与不碰其他方法。
 */
function fakeAccess(entries, options = {}) {
  const contents = new Map(entries);
  const calls = { allNotes: 0, snapshotReport: 0, readText: [] };
  return {
    calls,
    allNotes() {
      calls.allNotes++;
      if (options.allNotesThrows) {
        throw new Error('allNotes unavailable');
      }
      if (options.notePaths !== undefined) {
        return options.notePaths;
      }
      return entries.map(([relPath]) => relPath);
    },
    snapshotReport() {
      calls.snapshotReport++;
      if (options.reportThrows) {
        throw new Error('snapshot unavailable');
      }
      return { entries: [], truncated: false, failed: options.reportFailed === true };
    },
    readText(relPath) {
      calls.readText.push(relPath);
      if (options.readText !== undefined) {
        return options.readText(relPath);
      }
      if (!contents.has(relPath)) {
        throw new Error('missing note: ' + relPath);
      }
      return contents.get(relPath);
    }
  };
}

/** 期望的失败 outcome 全量形状。 */
function failedOutcome(vaultId) {
  return {
    vaultId,
    tasks: [],
    totalNotes: 0,
    readNotes: 0,
    failedCount: 0,
    failed: true
  };
}

/* =========================== 1. 正常聚合与计数 =========================== */

test('多笔记聚合：未完成任务按 allNotes 顺序合并，path/title/line/text 与计数正确', async () => {
  const access = fakeAccess([
    ['工作/周报.md', '# 周报\n\n- [ ] 写周报\n- [ ] 复盘\n- [ ] 发需求清单 @李经理 📅 2026-12-24\n'],
    ['生活.md', '# 生活\n\n- [ ] 买菜\n'],
    ['空.md', '# 空\n\n没有待办\n']
  ]);
  const outcome = await TodoScanService.scanAccess(access, 'vault-alpha');

  assert.equal(outcome.vaultId, 'vault-alpha');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 3);
  assert.equal(outcome.readNotes, 3);
  assert.equal(outcome.failedCount, 0);
  assert.equal(outcome.tasks.length, 4);

  assert.deepEqual(outcome.tasks.map((t) => t.path),
    ['工作/周报.md', '工作/周报.md', '工作/周报.md', '生活.md']);
  assert.deepEqual(outcome.tasks.map((t) => t.title), ['周报', '周报', '周报', '生活']);
  assert.deepEqual(outcome.tasks.map((t) => t.line), [3, 4, 5, 3]);
  assert.deepEqual(outcome.tasks.map((t) => t.text),
    ['写周报', '复盘', '发需求清单 @李经理 📅 2026-12-24', '买菜']);

  assert.equal(outcome.tasks[0].dueDate, '');
  assert.deepEqual(outcome.tasks[0].assignees, []);
  assert.equal(outcome.tasks[2].dueDate, '2026-12-24');
  assert.deepEqual(outcome.tasks[2].assignees, ['李经理']);
  assert.equal(typeof outcome.tasks[0].id, 'string');
  assert.ok(outcome.tasks[0].id.length > 0);
  assert.equal(typeof outcome.tasks[0].markerOffset, 'number');

  // 逐篇读取的路径 / 顺序与 allNotes 完全一致（不碰枚举外的笔记）。
  assert.deepEqual(access.calls.readText, ['工作/周报.md', '生活.md', '空.md']);
  assert.equal(access.calls.allNotes, 1);
  assert.equal(access.calls.snapshotReport, 1);
});

test('顺序：保留 allNotes 枚举顺序（不排序），同篇保留解析顺序且不筛选已完成', async () => {
  const access = fakeAccess([
    ['z.md', '- [ ] z-one\n- [x] z-done\n- [ ] z-two\n'],
    ['a.md', '- [ ] a-one\n'],
    ['m.md', '- [ ] m-one\n']
  ]);
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false);
  assert.deepEqual(outcome.tasks.map((t) => t.path + ':' + t.line),
    ['z.md:1', 'z.md:3', 'a.md:1', 'm.md:1']);
  assert.deepEqual(outcome.tasks.map((t) => t.text), ['z-one', 'z-two', 'a-one', 'm-one']);
});

test('空库（allNotes 为空且 report.failed=false）：totalNotes=0、failed=false、tasks 空', async () => {
  const access = fakeAccess([]);
  const outcome = await TodoScanService.scanAccess(access, 'vault-empty');
  assert.deepEqual(plain(outcome), {
    vaultId: 'vault-empty',
    tasks: [],
    totalNotes: 0,
    readNotes: 0,
    failedCount: 0,
    failed: false
  });
  assert.deepEqual(access.calls.readText, []);
  assert.equal(access.calls.allNotes, 1);
  assert.equal(access.calls.snapshotReport, 1);
});

test('有笔记但无任务：totalNotes>0、tasks 空、failed=false（与空库区分，计数照常）', async () => {
  const access = fakeAccess([
    ['a.md', '# 只有正文\n\n- [x] 已完成的事项\n普通段落\n'],
    ['b.md', '']
  ]);
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 2);
  assert.equal(outcome.readNotes, 2);
  assert.equal(outcome.failedCount, 0);
  assert.deepEqual(outcome.tasks, []);
  assert.deepEqual(access.calls.readText, ['a.md', 'b.md']);
});

/* =========================== 2. 部分失败语义 =========================== */

test('单篇 readText 抛错：failedCount=1、其余任务仍在、readNotes/totalNotes 正确、failed=false', async () => {
  const access = fakeAccess(
    [['a.md', '- [ ] 任务 A\n'], ['bad.md', '- [ ] 不该出现\n'], ['c.md', '- [ ] 任务 C\n']],
    {
      readText: (relPath) => {
        if (relPath === 'bad.md') {
          throw new Error('read boom');
        }
        return relPath === 'a.md' ? '- [ ] 任务 A\n' : '- [ ] 任务 C\n';
      }
    });
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 3);
  assert.equal(outcome.failedCount, 1);
  assert.equal(outcome.readNotes, 2);
  assert.equal(outcome.totalNotes, outcome.readNotes + outcome.failedCount);
  assert.deepEqual(outcome.tasks.map((t) => t.path), ['a.md', 'c.md']);
  assert.deepEqual(outcome.tasks.map((t) => t.text), ['任务 A', '任务 C']);
  // 单篇失败后继续读后面的笔记，不提前终止。
  assert.deepEqual(access.calls.readText, ['a.md', 'bad.md', 'c.md']);
});

test('全部笔记读取失败：仍是部分失败（failed=false），tasks 空、readNotes=0、failedCount=totalNotes', async () => {
  const access = fakeAccess([['a.md', ''], ['b.md', '']], {
    readText: () => {
      throw new Error('every read fails');
    }
  });
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false, '单篇失败不能升级为整体失败');
  assert.equal(outcome.totalNotes, 2);
  assert.equal(outcome.readNotes, 0);
  assert.equal(outcome.failedCount, 2);
  assert.equal(outcome.readNotes + outcome.failedCount, outcome.totalNotes);
  assert.deepEqual(outcome.tasks, []);
});

test('单篇 readText 返回 undefined：只计该篇失败，其余任务保留，不崩', async () => {
  const access = fakeAccess(
    [['a.md', ''], ['b.md', ''], ['c.md', '']],
    {
      readText: (relPath) => {
        if (relPath === 'b.md') {
          return undefined;
        }
        return relPath === 'a.md' ? '- [ ] 甲\n' : '- [ ] 丙\n';
      }
    });
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 3);
  assert.equal(outcome.readNotes, 2);
  assert.equal(outcome.failedCount, 1);
  assert.deepEqual(outcome.tasks.map((t) => t.path), ['a.md', 'c.md']);
  assert.deepEqual(outcome.tasks.map((t) => t.text), ['甲', '丙']);
});

test('单篇 readText 返回数字 / null / 对象：均按非字符串失败计数，不崩、不中断', async () => {
  const access = fakeAccess(
    [['a.md', ''], ['b.md', ''], ['c.md', ''], ['d.md', '']],
    {
      readText: (relPath) => {
        if (relPath === 'a.md') {
          return 42;
        }
        if (relPath === 'b.md') {
          return null;
        }
        if (relPath === 'c.md') {
          return { text: '- [ ] 假任务' };
        }
        return '- [ ] 丁\n';
      }
    });
  const outcome = await TodoScanService.scanAccess(access, 'v');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 4);
  assert.equal(outcome.readNotes, 1);
  assert.equal(outcome.failedCount, 3);
  assert.deepEqual(outcome.tasks.map((t) => t.path), ['d.md']);
  assert.deepEqual(outcome.tasks.map((t) => t.text), ['丁']);
  assert.deepEqual(access.calls.readText, ['a.md', 'b.md', 'c.md', 'd.md']);
});

/* =========================== 3. 整体失败语义 =========================== */

test('整体失败：allNotes() 抛错 → failed=true 且不抛出，计数归零、report 先被取过', async () => {
  const access = fakeAccess([['a.md', '- [ ] 任务\n']], { allNotesThrows: true });
  const outcome = await TodoScanService.scanAccess(access, 'vault-x');
  assert.deepEqual(plain(outcome), failedOutcome('vault-x'));
  assert.equal(access.calls.snapshotReport, 1);
  assert.equal(access.calls.allNotes, 1);
  assert.deepEqual(access.calls.readText, [], '无法枚举时不得读任何笔记');
});

test('整体失败：snapshotReport().failed=true → failed=true，且先取 report，不调用 allNotes', async () => {
  const access = fakeAccess([['a.md', '- [ ] 任务\n']], { reportFailed: true });
  const outcome = await TodoScanService.scanAccess(access, 'vault-y');
  assert.deepEqual(plain(outcome), failedOutcome('vault-y'));
  assert.equal(access.calls.snapshotReport, 1);
  assert.equal(access.calls.allNotes, 0, '快照已失败时不得把 allNotes 的空结果当空库');
  assert.deepEqual(access.calls.readText, []);
});

test('整体失败：snapshotReport() 抛错 → failed=true 且不抛出', async () => {
  const access = fakeAccess([['a.md', '- [ ] 任务\n']], { reportThrows: true });
  const outcome = await TodoScanService.scanAccess(access, 'vault-z');
  assert.deepEqual(plain(outcome), failedOutcome('vault-z'));
  assert.equal(access.calls.allNotes, 0);
  assert.deepEqual(access.calls.readText, []);
});

test('整体失败：access 为 undefined / null → failed=true，不抛出', async () => {
  for (const missing of [undefined, null]) {
    const outcome = await TodoScanService.scanAccess(missing, 'vault-missing');
    assert.deepEqual(plain(outcome), failedOutcome('vault-missing'));
  }
});

test('整体失败：allNotes() 返回非数组（无法枚举）→ failed=true，不抛出', async () => {
  for (const broken of ['not-an-array', null, { 0: 'a.md' }]) {
    const access = fakeAccess([['a.md', '- [ ] 任务\n']], { notePaths: broken });
    const outcome = await TodoScanService.scanAccess(access, 'vault-broken');
    assert.deepEqual(plain(outcome), failedOutcome('vault-broken'));
    assert.deepEqual(access.calls.readText, []);
  }
});

/* =========================== 4. 分块让出事件循环 =========================== */

/**
 * 在本次扫描期间替换 setTimeout，记录被调度的延时（并照常触发回调）。
 * 只用于验证分块让出次数：19 / 20 / 41 篇分别应为 0 / 1 / 2 次。
 */
async function measureYields(run) {
  const original = globalThis.setTimeout;
  const delays = [];
  globalThis.setTimeout = (callback, delay) => {
    delays.push(delay);
    return original(callback, 0);
  };
  try {
    await run();
  } finally {
    globalThis.setTimeout = original;
  }
  return delays;
}

/** 生成 count 篇各带一条未完成任务的笔记。 */
function plainNotes(count) {
  const out = [];
  for (let i = 0; i < count; i++) {
    out.push(['note-' + i + '.md', '- [ ] 任务 ' + i + '\n']);
  }
  return out;
}

test('行为：每 20 篇 await 让出一次事件循环（空库 / 19 篇 0 次，20 篇 1 次，41 篇 2 次）', async () => {
  const emptyYields = await measureYields(async () => {
    const outcome = await TodoScanService.scanAccess(fakeAccess([]), 'v');
    assert.equal(outcome.totalNotes, 0);
  });
  assert.deepEqual(emptyYields, [], '空库不做任何让出');

  const yields19 = await measureYields(() => TodoScanService.scanAccess(fakeAccess(plainNotes(19)), 'v'));
  assert.deepEqual(yields19, [], '不足一块不额外让出');

  const yields20 = await measureYields(() => TodoScanService.scanAccess(fakeAccess(plainNotes(20)), 'v'));
  assert.deepEqual(yields20, [0]);

  const yields41 = await measureYields(() => TodoScanService.scanAccess(fakeAccess(plainNotes(41)), 'v'));
  assert.deepEqual(yields41, [0, 0]);
});

test('行为：读取失败的篇目仍占分块节奏（25 篇全失败 → 仍让出 1 次），且结果计数正确', async () => {
  const access = fakeAccess(plainNotes(25), {
    readText: () => {
      throw new Error('fail');
    }
  });
  let outcome = null;
  const yields = await measureYields(async () => {
    outcome = await TodoScanService.scanAccess(access, 'v');
  });
  assert.deepEqual(yields, [0]);
  assert.equal(outcome.failed, false);
  assert.equal(outcome.totalNotes, 25);
  assert.equal(outcome.failedCount, 25);
  assert.equal(outcome.readNotes, 0);
});

/* =========================== 5. 源级红线 =========================== */

test('源级：TODO_SCAN_CHUNK=20，每 N 篇判断 + await new Promise + setTimeout(resolve, 0)', () => {
  assert.match(serviceSource, /const TODO_SCAN_CHUNK: number = 20;/);
  assert.match(serviceSource, /if \(\(i \+ 1\) % TODO_SCAN_CHUNK === 0\) \{/);
  assert.match(serviceSource, /await new Promise<void>\(\(resolve: \(\) => void\) => \{/);
  assert.match(serviceSource, /setTimeout\(resolve, 0\);/);
  // 让出写在逐篇循环内（处理完第 N 篇之后）。
  const loopAt = serviceSource.indexOf('for (let i: number = 0; i < notePaths.length; i++)');
  const yieldAt = serviceSource.indexOf('await new Promise<void>');
  assert.ok(loopAt >= 0 && yieldAt > loopAt, '让出必须在逐篇循环内');
});

test('源级红线：服务只 import VaultAccess 与 TodoTasks，且只用 allNotes/readText/snapshotReport 三个方法', () => {
  const imports = [...serviceSource.matchAll(/^import .* from '([^']+)';$/gm)].map((m) => m[1]);
  assert.deepEqual(imports, ['./VaultAccess', './TodoTasks']);
  assert.match(serviceSource,
    /import \{ TodoTask, parseTodoTasksForPath \} from '\.\/TodoTasks';/);
  assert.doesNotMatch(serviceSource, /VaultRegistry|@kit|@ohos|'[^']*Index[^']*'/);

  const accessMethods = [...serviceSource.matchAll(/access\.([A-Za-z]+)\(/g)].map((m) => m[1]);
  assert.deepEqual([...new Set(accessMethods)].sort(), ['allNotes', 'readText', 'snapshotReport']);
  assert.doesNotMatch(serviceSource, /access\.(stat|listDir|listAll|allDirs|exists|readBytes|write|remove|rename|ensureDir|createEmptyNote|absolutePathFor|relPathForAbsolute)\b/);
});

test('源级红线：无文件写读 / 无日志 / 无埋点 / 无 localStorage / 无绝对路径拼接 / 无权限', () => {
  const forbidden = [
    'hilog', 'hiAppEvent', 'console.', 'PerformanceAnalysisKit', 'localStorage', 'AppStorage',
    'fileIo', '@ohos.file', 'readFileSync', 'writeFileSync', 'openSync', 'writeAtomic',
    'createEmptyNote', 'ensureDir', 'rename(', 'remove(', 'file://', 'filesDir',
    'getContext', 'context.', 'rootKind', 'absolutePath', 'sandbox', 'external',
    'requestPermissions', 'ohos.permission', 'fetch(', 'http://', 'https://'
  ];
  for (const token of forbidden) {
    assert.ok(!serviceSource.includes(token), 'TodoScanService 出现禁止项: ' + token);
  }
  assert.doesNotMatch(serviceSource, /\bcache\b/i, '扫描服务不得做缓存 / 索引');
  assert.doesNotMatch(serviceSource, /^(let|var) /m, '模块级不允许可变状态');
  // 不排序 / 不分组 / 不筛选：这些是纯函数与页面的事。
  assert.ok(!serviceSource.includes('.sort('), '扫描服务不得排序');
  assert.ok(!serviceSource.includes('.filter('), '扫描服务不得筛选');
  assert.ok(!serviceSource.includes('.reverse('), '扫描服务不得重排');
});

test('源级：Flow 极薄编排——只取 access、委托 scanAccess、异常收敛；无状态 / 无过期逻辑 / 无日志', () => {
  assert.match(flowSource,
    /export async function scanTodoFor\(registry: VaultRegistry, vaultId: string\): Promise<TodoScanOutcome>/);
  assert.match(flowSource, /const access = registry\.accessFor\(vaultId\);/);
  assert.match(flowSource, /return await TodoScanService\.scanAccess\(access, vaultId\);/);
  assert.match(flowSource, /catch \(_error\) \{/);
  assert.match(flowSource, /vaultId: vaultId,\s*tasks: \[\],\s*totalNotes: 0,\s*readNotes: 0,\s*failedCount: 0,\s*failed: true/);

  const imports = [...flowSource.matchAll(/^import .* from '([^']+)';$/gm)].map((m) => m[1]);
  assert.deepEqual(imports, ['./VaultRegistry', './TodoScanService']);
  assert.doesNotMatch(flowSource, /@kit|@ohos|hilog|hiAppEvent|console\.|localStorage|fileIo/);
  // 不持有状态 / 不做过期丢弃（那是 Index 页面的职责）。
  assert.doesNotMatch(flowSource, /@State|@Prop|@Link|class |currentVaultId|generation|seq|Date\.now|setTimeout/);
  // 只调 registry.accessFor，不直接碰 access 的方法。
  assert.doesNotMatch(flowSource, /access\.(allNotes|readText|snapshotReport|stat|listDir)/);
});

/* =========================== 6. Flow 编排（vm 切片 + 桩） =========================== */

/** 切片跳过 import 区，在独立 realm 装载 scanTodoFor；TodoScanService 用桩替换。 */
function loadScanTodoFor(scanAccessImpl) {
  const start = flowSource.indexOf('export async function scanTodoFor');
  assert.ok(start >= 0, '找不到 TodoScanFlow 函数起点');
  const code = transformSync(flowSource.slice(start) +
    '\nmodule.exports = { scanTodoFor };', { loader: 'ts', format: 'cjs' }).code;
  const context = vm.createContext({
    module: { exports: {} },
    TodoScanService: { scanAccess: scanAccessImpl }
  });
  vm.runInContext(code, context);
  return context.module.exports.scanTodoFor;
}

test('scanTodoFor：accessFor(vaultId) 取 access 后委托 scanAccess，透传 outcome', async () => {
  const seen = [];
  const passedOutcome = {
    vaultId: 'vault-7',
    tasks: [{ id: 't1', path: 'a.md', title: 'A', line: 1, text: '任务', dueDate: '', assignees: [], markerOffset: 6 }],
    totalNotes: 1,
    readNotes: 1,
    failedCount: 0,
    failed: false
  };
  const scan = loadScanTodoFor(async (access, vaultId) => {
    seen.push([access, vaultId]);
    return passedOutcome;
  });
  const access = { marker: 'access-vault-7' };
  const requested = [];
  const registry = {
    accessFor: (id) => {
      requested.push(id);
      return access;
    }
  };
  const outcome = await scan(registry, 'vault-7');

  assert.deepEqual(requested, ['vault-7']);
  assert.equal(seen.length, 1);
  assert.equal(seen[0][0], access, '必须把 accessFor 返回的 access 原样交给 scanAccess');
  assert.equal(seen[0][1], 'vault-7', '必须把同一个 vaultId 交给 scanAccess');
  assert.equal(outcome, passedOutcome, 'outcome 原样透传，不重包/不改写');
  assert.deepEqual(plain(outcome), plain(passedOutcome));
});

test('scanTodoFor：accessFor 抛错 → 收敛 failed outcome，绝不抛出，也不调用 scanAccess', async () => {
  let scanCalled = false;
  const scan = loadScanTodoFor(async () => {
    scanCalled = true;
    throw new Error('should not be called');
  });
  const registry = {
    accessFor: () => {
      throw new Error('no access');
    }
  };
  const outcome = await scan(registry, 'vault-x');
  assert.deepEqual(plain(outcome), failedOutcome('vault-x'));
  assert.equal(scanCalled, false);
});

test('scanTodoFor：scanAccess 抛错 / reject → 同样收敛 failed outcome', async () => {
  const throwing = loadScanTodoFor(async () => {
    throw new Error('scan boom');
  });
  const registry = { accessFor: () => ({ any: true }) };
  assert.deepEqual(plain(await throwing(registry, 'vault-throw')), failedOutcome('vault-throw'));

  const rejecting = loadScanTodoFor(() => Promise.reject(new Error('async scan boom')));
  assert.deepEqual(plain(await rejecting(registry, 'vault-reject')), failedOutcome('vault-reject'));
});

test('scanTodoFor：registry 为空 / accessFor 返回 undefined → failed outcome，不抛出', async () => {
  const scan = loadScanTodoFor((access, vaultId) => TodoScanService.scanAccess(access, vaultId));
  assert.deepEqual(plain(await scan(null, 'vault-null')), failedOutcome('vault-null'));

  const registry = { accessFor: () => undefined };
  assert.deepEqual(plain(await scan(registry, 'vault-no-access')), failedOutcome('vault-no-access'));
});

test('scanTodoFor 端到端：真实 TodoScanService 聚合 fake access，vaultId 随参数回显', async () => {
  const scan = loadScanTodoFor((access, vaultId) => TodoScanService.scanAccess(access, vaultId));
  const access = fakeAccess([
    ['笔记/甲.md', '# 甲\n\n- [ ] 甲的待办 📅 2026-12-24\n'],
    ['乙.md', '- [ ] 乙的待办 @张三\n']
  ]);
  const registry = { accessFor: (id) => (id === 'vault-e2e' ? access : undefined) };
  const outcome = await scan(registry, 'vault-e2e');
  assert.equal(outcome.failed, false);
  assert.equal(outcome.vaultId, 'vault-e2e');
  assert.equal(outcome.totalNotes, 2);
  assert.equal(outcome.readNotes, 2);
  assert.equal(outcome.failedCount, 0);
  assert.deepEqual(outcome.tasks.map((t) => t.path), ['笔记/甲.md', '乙.md']);
  assert.deepEqual(outcome.tasks.map((t) => t.line), [3, 1]);
  assert.deepEqual(outcome.tasks.map((t) => t.text), ['甲的待办 📅 2026-12-24', '乙的待办 @张三']);
  assert.equal(outcome.tasks[0].dueDate, '2026-12-24');
  assert.deepEqual(outcome.tasks[1].assignees, ['张三']);
});

/* =========================== 7. 不改输入 =========================== */

test('scanAccess 不修改传入路径数组 / 笔记内容；两次扫描结果互不污染', async () => {
  const contents = [
    '- [ ] B1\n- [x] 已完成\n- [ ] B2\n',
    '- [ ] A1\n'
  ];
  const paths = ['b.md', 'a.md'];
  Object.freeze(paths);
  const access = fakeAccess([['b.md', contents[0]], ['a.md', contents[1]]], { notePaths: paths });

  const first = await TodoScanService.scanAccess(access, 'v');
  assert.deepEqual([...paths], ['b.md', 'a.md'], 'allNotes 返回的数组不得被修改');
  assert.equal(contents[0], '- [ ] B1\n- [x] 已完成\n- [ ] B2\n', '笔记内容不得被改写');
  assert.equal(contents[1], '- [ ] A1\n');
  assert.equal(first.tasks.length, 3);

  // 消费方改动上次 outcome.tasks，不得影响下一次扫描。
  first.tasks.length = 0;
  const second = await TodoScanService.scanAccess(access, 'v');
  assert.equal(second.failed, false);
  assert.equal(second.tasks.length, 3);
  assert.deepEqual(second.tasks.map((t) => t.text), ['B1', 'B2', 'A1']);
  assert.deepEqual(second.tasks.map((t) => t.path), ['b.md', 'b.md', 'a.md']);
  assert.deepEqual(access.calls.readText, ['b.md', 'a.md', 'b.md', 'a.md']);
});
