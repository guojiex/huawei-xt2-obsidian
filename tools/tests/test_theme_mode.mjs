import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { test } from 'node:test';
import { createRequire } from 'node:module';
import { basePreferenceStoreSource, hilogStub } from './lib/preference_base.mjs';

const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const read = (relative) => fs.readFileSync(new URL(relative, import.meta.url), 'utf8');
const themeSource = read('../../entry/src/main/ets/common/AppTheme.ets');
const storeSource = read('../../entry/src/main/ets/model/AppThemePreferenceStore.ets');
const indexSource = read('../../entry/src/main/ets/pages/Index.ets');
const themeFlowSource = read('../../entry/src/main/ets/model/AppThemeFlow.ets');
const settingsSource = read('../../entry/src/main/ets/components/SettingsView.ets');
const entryAbilitySource = read('../../entry/src/main/ets/entryability/EntryAbility.ets');
const markdownAbilitySource = read('../../entry/src/main/ets/entryability/MarkdownViewAbility.ets');
const graphSource = read('../../entry/src/main/ets/components/KnowledgeGraphPage.ets');

const storeStart = storeSource.indexOf('export class AppThemePreferenceStore');
assert.ok(storeStart >= 0, '找不到 AppThemePreferenceStore');
const classSource = storeSource.slice(storeStart)
  .replace('export class AppThemePreferenceStore extends BasePreferenceStore {',
    'class AppThemePreferenceStore extends BasePreferenceStore {');
const themePure = themeSource.replace(/^import .*;\r?\n/gm, '').replace(/^export /gm, '');
const code = transformSync(
  `${basePreferenceStoreSource}\n${themePure}\n${classSource}\n` +
  'module.exports = { AppThemePreferenceStore, appThemeForColorMode, normalizeAppThemeMode, ' +
  'resolveAppThemeForMode, colorModeForAppThemeMode, readSystemAppTheme };',
  { loader: 'ts', format: 'cjs' }).code;

const ColorMode = {
  COLOR_MODE_LIGHT: 0,
  COLOR_MODE_DARK: 1,
  COLOR_MODE_NOT_SET: -1
};
let appearanceDarkMode = 1;
let appearanceThrows = false;
const appearanceStub = {
  DarkMode: { ALWAYS_DARK: 0, ALWAYS_LIGHT: 1 },
  getDarkMode() {
    if (appearanceThrows) throw new Error('uiAppearance unavailable');
    return appearanceDarkMode;
  }
};
const mixed = { ...requireThemeExports() };

function requireThemeExports() {
  const module = { exports: {} };
  vm.runInContext(code, vm.createContext({
    module,
    exports: module.exports,
    ConfigurationConstant: { ColorMode },
    uiAppearance: appearanceStub,
    JSON
  }));
  return module.exports;
}

function createStore({ raw = undefined, initError = false, readError = false, writeError = false, flushError = false } = {}) {
  const calls = [];
  let persisted = raw;
  const preferences = {
    getPreferencesSync(context, options) {
      calls.push(['open', context, options]);
      if (initError) throw new Error('preferences unavailable');
      return {
        getSync(key, fallback) {
          calls.push(['get', key, fallback]);
          if (readError) throw new Error('read failed');
          return persisted === undefined ? fallback : persisted;
        },
        putSync(key, value) {
          calls.push(['put', key, value]);
          if (writeError) throw new Error('write failed');
          persisted = value;
        },
        flushSync() {
          calls.push(['flush']);
          if (flushError) throw new Error('flush failed');
        }
      };
    }
  };
  const module = { exports: {} };
  vm.runInContext(code, vm.createContext({
    module,
    exports: module.exports,
    preferences,
    hilog: hilogStub,
    ConfigurationConstant: { ColorMode },
    uiAppearance: appearanceStub,
    JSON
  }));
  const store = new module.exports.AppThemePreferenceStore({ filesDir: '/test/files' });
  return { store, calls, get persisted() { return persisted; } };
}

test('主题三态默认跟随系统，非法与不可读值安全回退', () => {
  const fixture = createStore();
  assert.equal(fixture.store.load(), 'system');
  assert.equal(JSON.stringify(fixture.calls), JSON.stringify([
    ['open', { filesDir: '/test/files' }, { name: 'appearance_preferences' }],
    ['get', 'theme_mode', 'system']
  ]));
  assert.equal(createStore({ raw: 'auto' }).store.load(), 'system');
  assert.equal(createStore({ raw: '' }).store.load(), 'system');
  assert.equal(createStore({ readError: true }).store.load(), 'system');
  const unavailable = createStore({ initError: true });
  assert.equal(unavailable.store.load(), 'system');
  assert.equal(unavailable.store.save('dark'), false);
});

test('显式浅色/深色/跟随系统会立即落盘，并在重建后保留', () => {
  for (const mode of ['light', 'dark', 'system']) {
    const fixture = createStore({ raw: 'dark' });
    assert.equal(fixture.store.save(mode), true);
    assert.equal(fixture.persisted, mode);
    assert.equal(JSON.stringify(fixture.calls.slice(-2)), JSON.stringify([
      ['put', 'theme_mode', mode],
      ['flush']
    ]));
    assert.equal(createStore({ raw: fixture.persisted }).store.load(), mode);
  }
});

test('只接受三态；非法模式不写偏好，写/刷盘失败返回 false', () => {
  for (const invalid of ['auto', 'DARK', '', undefined, null]) {
    const fixture = createStore();
    assert.equal(fixture.store.save(invalid), false);
    assert.equal(fixture.persisted, undefined);
    assert.equal(fixture.calls.some(([kind]) => kind === 'put' || kind === 'flush'), false);
  }
  assert.equal(createStore({ writeError: true }).store.save('dark'), false);
  assert.equal(createStore({ flushError: true }).store.save('light'), false);
});

test('模式解析：固定模式不随系统变化，跟随系统才用系统明暗', () => {
  assert.equal(mixed.appThemeForColorMode(ColorMode.COLOR_MODE_DARK), 'dark');
  assert.equal(mixed.appThemeForColorMode(ColorMode.COLOR_MODE_LIGHT), 'light');
  assert.equal(mixed.appThemeForColorMode(ColorMode.COLOR_MODE_NOT_SET), 'light');
  assert.equal(mixed.resolveAppThemeForMode('system', 'dark'), 'dark');
  assert.equal(mixed.resolveAppThemeForMode('system', 'light'), 'light');
  assert.equal(mixed.resolveAppThemeForMode('light', 'dark'), 'light');
  assert.equal(mixed.resolveAppThemeForMode('dark', 'light'), 'dark');
  assert.equal(mixed.normalizeAppThemeMode('bogus'), 'system');
  assert.equal(mixed.normalizeAppThemeMode(undefined), 'system');
  assert.equal(mixed.colorModeForAppThemeMode('system'), ColorMode.COLOR_MODE_NOT_SET);
  assert.equal(mixed.colorModeForAppThemeMode('light'), ColorMode.COLOR_MODE_LIGHT);
  assert.equal(mixed.colorModeForAppThemeMode('dark'), ColorMode.COLOR_MODE_DARK);
});

test('系统真实明暗来自 uiAppearance；服务异常时返回已知兜底值', () => {
  appearanceThrows = false;
  appearanceDarkMode = appearanceStub.DarkMode.ALWAYS_DARK;
  assert.equal(mixed.readSystemAppTheme('light'), 'dark');
  appearanceDarkMode = appearanceStub.DarkMode.ALWAYS_LIGHT;
  assert.equal(mixed.readSystemAppTheme('dark'), 'light');
  appearanceThrows = true;
  assert.equal(mixed.readSystemAppTheme('light'), 'light');
  assert.equal(mixed.readSystemAppTheme('dark'), 'dark');
  appearanceThrows = false;
});

test('设置页展示三态显示主题选择，不回退到只读提示', () => {
  assert.match(settingsSource, /@Prop appThemeMode: AppThemeMode = 'system';/);
  assert.match(settingsSource, /onAppThemeModeChange: \(mode: AppThemeMode\) => void/);
  assert.match(settingsSource, /this\.AppearanceModeRow\(\)/);
  assert.match(settingsSource, /return \[\{ value: '跟随系统' \}, \{ value: '浅色' \}, \{ value: '深色' \}\];/);
  assert.match(settingsSource, /if \(index === 1\) \{\s*return 'light';/);
  assert.match(settingsSource, /if \(index === 2\) \{\s*return 'dark';/);
  assert.match(settingsSource, /Text\('显示主题'\)/);
  assert.doesNotMatch(settingsSource, /this\.SettingValueRow\('外观'\)/);
  assert.match(indexSource, /@State appThemeMode: AppThemeMode = 'system';/);
  assert.match(indexSource, /appThemeMode: this\.appThemeMode/);
  assert.match(indexSource, /onAppThemeModeChange: \(mode: AppThemeMode\): void => \{ this\.setAppThemeMode\(mode\); \}/);
});

test('主应用切换会保存、立即发布有效主题并调用 setColorMode，失败不清空已生效状态', () => {
  const start = indexSource.indexOf('private setAppThemeMode(mode: AppThemeMode): void {');
  const end = indexSource.indexOf('\n  private ensureXiaoyiEntryPreferenceStore', start);
  const body = indexSource.slice(start, end);
  assert.ok(start >= 0 && end > start);
  assert.ok(body.indexOf('.save(mode)') < body.indexOf('this.appThemeMode = mode'));
  assert.match(body, /AppStorage\.setOrCreate\(APP_THEME_MODE_STORAGE_KEY, mode\)/);
  assert.match(body, /const systemTheme: AppTheme = currentSystemTheme\(\);/);
  assert.match(body, /AppStorage\.setOrCreate\(APP_SYSTEM_THEME_STORAGE_KEY, systemTheme\)/);
  assert.match(body, /AppStorage\.setOrCreate\('appTheme', resolveAppThemeForMode\(mode, systemTheme\)\)/);
  assert.match(body, /applyAppThemeColorMode\(mode\)/);
  assert.doesNotMatch(body, /this\.appThemeMode = mode[\s\S]*if \(!saved\)[\s\S]*this\.appThemeMode = /);
  assert.match(themeFlowSource, /\.getApplicationContext\(\)\.setColorMode\(colorModeForAppThemeMode\(mode\)\)/);
  assert.match(indexSource, /偏好保存和系统主题应用失败；重启后可能无法保留本次选择/);
  assert.match(indexSource, /系统主题应用失败；如界面未变化，请重试或重启应用/);
  assert.match(indexSource, /this\.appThemePreferenceStore = null;/);
  assert.match(indexSource, /this\.setAppThemeMode\(mode\)/);
  assert.match(themeFlowSource, /return readSystemAppTheme\(tracked\);/);
});

test('EntryAbility 首帧前读取偏好，系统明暗变化只重算有效主题，页面加载后才应用 setColorMode', () => {
  assert.match(entryAbilitySource, /this\.prepareAppTheme\(\);\s*\/\//);
  assert.ok(entryAbilitySource.indexOf('this.prepareAppTheme();') <
    entryAbilitySource.indexOf("windowStage.loadContent(this.resolveInitialPage()"));
  assert.match(entryAbilitySource, /onColorModeUpdated: \(colorMode: ConfigurationConstant\.ColorMode\): void => \{\s*this\.publishAppTheme\(colorMode\);/);
  assert.match(entryAbilitySource, /new AppThemePreferenceStore\(this\.context\)\.load\(\)/);
  assert.match(entryAbilitySource, /AppStorage\.setOrCreate\(APP_SYSTEM_THEME_STORAGE_KEY, systemTheme\)/);
  assert.match(entryAbilitySource, /resolveAppThemeForMode\(normalizedMode, systemTheme\)/);
  assert.match(entryAbilitySource, /this\.publishAppThemeState\(mode, readSystemAppTheme\(appThemeForColorMode\(colorMode\)\)\)/);
  assert.match(entryAbilitySource, /const systemTheme: AppTheme = readSystemAppTheme\(fallback\);/);
  assert.match(entryAbilitySource, /this\.refreshAppThemeFromSystem\(\)/);
  assert.match(entryAbilitySource, /this\.context\.getApplicationContext\(\)\.setColorMode\(colorModeForAppThemeMode\(mode\)\)/);
  assert.match(entryAbilitySource, /colorModeForAppThemeMode\(mode\)/);
  const loadStart = entryAbilitySource.indexOf('windowStage.loadContent(this.resolveInitialPage()');
  assert.ok(loadStart > 0 && entryAbilitySource.indexOf('this.applyPersistedAppThemeMode();', loadStart) > loadStart);
  assert.equal((entryAbilitySource.match(/this\.applyPersistedAppThemeMode\(\);/g) ?? []).length, 2);
});

test('只读 Markdown 页不依赖库也能跟随同一偏好，且 loadContent 成功后才 setColorMode', () => {
  assert.match(markdownAbilitySource, /new AppThemePreferenceStore\(this\.context\)\.load\(\)/);
  assert.match(markdownAbilitySource, /APP_THEME_MODE_STORAGE_KEY/);
  assert.match(markdownAbilitySource, /this\.pageLoaded = true;\s*this\.applyThemeColorMode\(\);/);
  assert.match(markdownAbilitySource, /if \(this\.pageLoaded\) \{\s*this\.applyThemeColorMode\(\);/);
  assert.match(markdownAbilitySource, /this\.context\.getApplicationContext\(\)\.setColorMode\(colorModeForAppThemeMode\(mode\)\)/);
  assert.match(markdownAbilitySource, /const systemTheme: AppTheme = readSystemAppTheme\(fallback\);/);
  assert.match(markdownAbilitySource, /AppStorage\.setOrCreate\(APP_SYSTEM_THEME_STORAGE_KEY, systemTheme\)/);
  assert.match(markdownAbilitySource, /onSystemConfigurationUpdated\(this\.colorModeObserver\)/);
  assert.match(markdownAbilitySource, /offSystemConfigurationUpdated\(this\.colorModeObserver\)/);
  assert.doesNotMatch(markdownAbilitySource, /from '\.\.\/model\/VaultRegistry'/);
});

test('已挂载的知识图谱会在系统/用户主题变化时即时同步星图配色', () => {
  assert.match(graphSource, /@StorageProp\('appTheme'\) @Watch\('onAppThemeChanged'\) private appTheme: string = 'light';/);
  assert.match(graphSource, /private onAppThemeChanged\(\): void \{\s*const nextCosmos: boolean = this\.appTheme === 'dark';\s*if \(nextCosmos === this\.cosmos\) \{\s*return;\s*\}\s*this\.cosmos = nextCosmos;\s*this\.bgDirty = true;\s*this\.applyFilters\(false\);/);
});
