import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const colors = readSourceFile(
  new URL('../../entry/src/main/ets/common/CloudPillColors.ets', import.meta.url));
const cloudPage = readSourceFile(
  new URL('../../entry/src/main/ets/components/CloudSyncPage.ets', import.meta.url));
const manager = readSourceFile(
  new URL('../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));

test('云 pill 配色单一真源：状态卡与库管理云入口共用 common/CloudPillColors', () => {
  assert.match(colors, /export function cloudPillBg\(tone: CloudPillTone\): ResourceColor/);
  assert.match(colors, /export function cloudPillFg\(tone: CloudPillTone\): ResourceColor/);
  assert.match(colors, /brand_bg_solid/);
  assert.match(colors, /app\.color\.danger_bg/);
  assert.match(colors, /app\.color\.bg_navigation/);
  assert.match(colors, /app\.color\.text_tertiary/);
  assert.match(cloudPage, /import \{ cloudPillBg, cloudPillFg \} from '\.\.\/common\/CloudPillColors';/);
  assert.match(manager, /import \{ cloudPillBg, cloudPillFg \} from '\.\.\/common\/CloudPillColors';/);
  for (const [name, source] of [['CloudSyncPage', cloudPage], ['VaultManagerView', manager]]) {
    assert.ok(!/function cloud(Entry)?Pill(Bg|Fg)\(/.test(source), name + ' 不应再本地定义 pill 配色');
  }
  assert.ok(!/cloudEntryPill/.test(manager), '库管理云入口应改用共享函数');
});
