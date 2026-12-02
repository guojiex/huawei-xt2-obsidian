import assert from 'node:assert/strict';
import test from 'node:test';
import { readSourceFile } from './lib/source.mjs';

// v1.83「空笔记」占位文案统一已被 v2.19「干净空白」撤销（2026-12-02 用户拍板，
// 见 docs/releases/v2.19/需求文档.md）：两态占位文字防线迁移至
// tools/tests/test_v2_19_empty_note_blank.mjs。本文件保留 v1.83 83.2 的
// 「同笔记仅活动栏可编辑」防冲突规则防线（该规则不随占位设计变化）。

const repoRoot = new URL('../../', import.meta.url);
const indexSource = readSourceFile(new URL('entry/src/main/ets/pages/Index.ets', repoRoot));

test('v1.83: same-note single-caret rule is unchanged (83.2)', () => {
  assert.match(
    indexSource,
    /private simplePreviewEditable\(pane: string\): boolean \{\s*if \(this\.experienceMode !== 'simple' \|\| this\.vaultSwitchInProgress\) \{\s*return false;\s*\}\s*const sameNote: boolean = this\.currentFilePath\.length > 0 &&\s*this\.currentFilePath === this\.rightFilePath;\s*return !sameNote \|\| this\.activePane === pane;\s*\}/
  );
  assert.match(indexSource, /private async refreshSharedEditability\(\): Promise<void> \{/);
});
