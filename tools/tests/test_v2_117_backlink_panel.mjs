import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const index = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
const panel = readSourceFile(
  new URL('../../entry/src/main/ets/components/WorkspaceBacklinkPanel.ets', import.meta.url));
const moduleJson = readSourceFile(new URL('../../entry/src/main/module.json5', import.meta.url));

test('117.1 反链面板组件：只收 @Prop 与回调、零 @State、不依赖 Index 业务方法', () => {
  assert.match(panel, /export struct WorkspaceBacklinkPanel \{/);
  for (const prop of ['backlinkPaths: string[]', 'expanded: boolean', 'loading: boolean',
    'failed: boolean', 'activeNotePath: string']) {
    assert.match(panel, new RegExp('@Prop ' + prop.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ' = '),
      '缺 @Prop ' + prop);
  }
  assert.match(panel, /onCollapse: \(\) => void =/);
  assert.match(panel, /onSelectPath: \(path: string\) => void =/);
  assert.ok(!/@State\b/.test(panel), '反链面板不得持有 @State');
  assert.ok(!/this\.(onSelectFile|activeFilePath|backlinksExpanded|backlinksLoading|backlinksFailed|backlinksPane)\b/.test(panel),
    '反链面板不得直接调用 Index 业务成员');
  assert.ok(!/@kit\.|promptAction|hilog|hiAppEvent|preferences|fileIo|NoteService|VaultRegistry/.test(panel),
    '反链面板不得引入系统 kit / 服务 / 日志 / 存储');
});

test('117.2 Index 只留薄适配 Builder：原展示树删除、状态与回调单源接线保留', () => {
  assert.match(index, /import \{ WorkspaceBacklinkPanel \} from '\.\.\/components\/WorkspaceBacklinkPanel';/);
  const a = index.indexOf('  BacklinkPanel() {');
  const b = index.indexOf('  /** 库管理视图：整体替换内容区', a);
  assert.ok(a > 0 && b > a);
  const adapter = index.slice(a, b);
  for (const wiring of [
    'WorkspaceBacklinkPanel({',
    'backlinkPaths: this.backlinkPaths,',
    'expanded: this.backlinksExpanded,',
    'loading: this.backlinksLoading,',
    'failed: this.backlinksFailed,',
    'activeNotePath: this.activeFilePath(),',
    'onCollapse: (): void => { this.backlinksExpanded = false; },',
    'onSelectPath: (path: string): void => { this.onSelectFile(path); }'
  ]) {
    assert.ok(adapter.includes(wiring), '反链适配层缺接线: ' + wiring);
  }
  for (const gone of ["Text('反链读取失败')", "Text('正在读取反链…')",
    'this.backlinkPaths.length.toString()', 'ForEach(this.backlinkPaths']) {
    assert.ok(!index.includes(gone), 'Index 仍残留旧反链展示树: ' + gone);
  }
  assert.equal((index.match(/this\.BacklinkPanel\(\)/g) || []).length, 2, '两处挂载点保持不变');
});

test('117.3 视觉与交互契约原样保留：文案 / 状态分支 / 令牌与点击行为不变', () => {
  for (const phrase of [
    "Text('反链')", "Text(this.backlinkPaths.length.toString())",
    "Text(this.expanded ? '收起' : '展开')",
    "Text('正在读取反链…')", "Text('反链读取失败')",
    "Text(this.activeNotePath.length === 0 ? '选择笔记后可查看反链' : '暂无来源笔记')",
    'this.onCollapse()', 'this.onSelectPath(path);',
    '.height(Size.buttonH)', '.height(Size.itemH * 2)', '.edgeEffect(EdgeEffect.Spring)',
    'app.color.bg_card', 'app.color.brand'
  ]) {
    assert.ok(panel.includes(phrase), '反链面板缺 ' + phrase);
  }
  // 不新增权限 / 依赖 / 埋点。
  const permissions = [...moduleJson.matchAll(/ohos\.permission\.([A-Z_]+)/g)].map((m) => m[1]);
  assert.deepEqual(permissions, ['INTERNET', 'FILE_ACCESS_PERSIST']);
});
