import assert from 'node:assert/strict';
import { test } from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { readSourceFile } from './lib/source.mjs';

// v2.92：库管理页按 v2 原型逐项收口（不是新设计，不新增锁等未实现功能）。
const require = createRequire(new URL('../../web/mdpreview/package.json', import.meta.url));
const { transformSync } = require('esbuild');
const manager = readSourceFile(new URL(
  '../../entry/src/main/ets/components/VaultManagerView.ets', import.meta.url));
const prototype = readSourceFile(new URL(
  '../../docs/prototype/v2/index.html', import.meta.url));
const tokens = readSourceFile(new URL(
  '../../entry/src/main/ets/common/Tokens.ets', import.meta.url));
const icons = readSourceFile(new URL(
  '../../entry/src/main/ets/common/Icons.ets', import.meta.url));

function loadModule(source) {
  const code = transformSync(source.replace(/^import .*;\n/gm, ''), {
    loader: 'ts',
    format: 'cjs'
  }).code;
  const module = { exports: {} };
  vm.runInNewContext(code, { module, exports: module.exports });
  return module.exports;
}

const text = loadModule(readSourceFile(new URL(
  '../../entry/src/main/ets/model/VaultManagerText.ets', import.meta.url)));

test('92.2 卡片说明按状态 · 篇数展示；v2.81 后不显示库目录路径', () => {
  const base = { vaultKey: 'k', createdAt: 0 };
  assert.equal(text.vaultManagerMeta({ ...base, id: 'work', type: 'local' }, 3),
    '仅存在本机 · 3 篇笔记');
  assert.equal(text.vaultManagerMeta({ ...base, id: 'repo', type: 'git' }, 0),
    '通过 Git 同步 · 0 篇笔记');
  assert.equal(text.vaultManagerMeta({ ...base, id: 'cloud-work', type: 'local', rootKind: 'cloud' }, 8),
    '华为云空间 · 已同步 · 8 篇笔记');
  const external = text.vaultManagerMeta({
    ...base, id: 'external-work', type: 'local', rootKind: 'external', rootUri: 'file://docs/secret-path'
  }, 2);
  assert.equal(external, '已关联原目录 · 直接读写，不复制文件 · 2 篇笔记');
  assert.ok(!external.includes('file://docs'));
  assert.ok(!external.includes('secret-path'));
  assert.equal(text.vaultManagerMeta({ ...base, id: 'work', type: 'local' }, -1),
    '仅存在本机', '篇数取不到时不能冒充 0 篇');
});

test('92.1 布局对齐原型：660vp 居中、s6 留白、保留导航条避让', () => {
  assert.match(prototype,
    /\.vault-manager-scroll\{flex:1;min-height:0;overflow:auto;padding:var\(--s6\)\}/);
  assert.match(prototype, /\.vault-manager-content\{width:min\(100%,var\(--reading-width\)\);margin:auto\}/);
  assert.match(tokens, /static readonly vaultManagerContentW: number = 660;/);
  assert.match(manager, /\.constraintSize\(\{ maxWidth: Size\.vaultManagerContentW \}\)/);
  assert.match(manager, /left: Space\.s6, right: Space\.s6,\s*top: Space\.s6, bottom: Space\.s6 \+ this\.navClearanceVp\(\)/);
  assert.doesNotMatch(manager, /pageGutter|contentGutter|@StorageProp\('breakpoint'\)|windowHeightVp/);
  assert.match(manager, /@StorageProp\('navIndicatorHeightPx'\)/);
  assert.match(manager, /expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.BOTTOM\]\)/);
  assert.match(manager, /Text\('新建空白笔记库，或关联已有本地目录；各库独立管理。'\)\s*\.fontSize\(FontSize\.caption\)/);
  assert.doesNotMatch(manager, /每个库在应用中独立管理/);
});

test('92.2 卡片标题/说明/当前态和列表间距对齐原型', () => {
  assert.match(prototype,
    /\.vault-card-list\{display:flex;flex-direction:column;gap:var\(--s3\);margin:var\(--s4\) 0\}/);
  assert.match(manager, /Column\(\{ space: Space\.s3 \}\) \{[\s\S]*?ForEach\(this\.vaults/);
  assert.match(manager, /\.margin\(\{ top: Space\.s4, bottom: Space\.s4 \}\)/);
  assert.match(manager, /Row\(\{ space: Space\.s3 \}\) \{\s*Column\(\) \{\s*Text\(v\.id\)\s*\.fontSize\(FontSize\.body2\)\s*\.fontWeight\(Weight\.semibold\)/);
  assert.match(manager, /Text\(vaultManagerMeta\(v, this\.vaultNoteCount\(v\.id\)\)\)\s*\.fontSize\(FontSize\.caption\)/);
  const meta = manager.slice(manager.indexOf('Text(vaultManagerMeta('), manager.indexOf('}', manager.indexOf('Text(vaultManagerMeta(')));
  assert.doesNotMatch(meta, /maxLines\(1\)|textOverflow|Ellipsis/,
    '原型 meta 用 overflow-wrap:anywhere 可换行，不截成单行');
  assert.match(manager, /\.alignItems\(VerticalAlign\.Top\)/);
  assert.match(manager, /Text\('当前'\)\s*\.fontSize\(FontSize\.caption\)\s*\.fontColor\(\$r\('app\.color\.brand'\)\)\s*\.flexShrink\(0\)/);
  assert.doesNotMatch(manager, /this\.Tag\(|cloudVaultTag|cloudVaultSubtitle|这个库还没有笔记'\)/);
  assert.doesNotMatch(manager, /margin\(\{ bottom: Space\.s4 \}\)\s*\.id\('vault-manager-cloud-entry'\)/);
  assert.match(manager, /\.backgroundColor\(v\.id === this\.currentVaultId\s*\? \$r\('app\.color\.brand_bg_solid'\) : \$r\('app\.color\.bg_card'\)\)/);
});

test('92.2 空库占位与原型虚线空态一致', () => {
  assert.match(prototype, /暂无知识库。创建一个本地笔记库后即可开始记录。/);
  assert.match(manager, /if \(this\.vaults\.length === 0\) \{\s*Text\('暂无知识库。创建一个本地笔记库后即可开始记录。'\)[\s\S]*?\.textAlign\(TextAlign\.Center\)[\s\S]*?\.padding\(Space\.s4\)[\s\S]*?BorderStyle\.Dashed/);
});

test('92.3 操作按钮继承 body 字号、48vp 触控、10vp 圆角、s2 换行间距', () => {
  const actionStyle = manager.slice(manager.indexOf('@Extend(Text)'), manager.indexOf('@Component\nexport struct VaultManagerView'));
  assert.match(actionStyle, /\.fontSize\(FontSize\.body2\)/);
  assert.match(actionStyle, /\.height\(Size\.buttonH\)/);
  assert.match(actionStyle, /\.padding\(\{ left: Space\.s4, right: Space\.s4 \}\)/);
  assert.match(actionStyle, /\.borderRadius\(Radius\.control\)/);
  assert.match(actionStyle, /\.backgroundColor\(\$r\('app\.color\.bg_navigation'\)\)/);
  assert.match(manager, /Flex\(\{\s*wrap: FlexWrap\.Wrap,\s*space: \{ main: LengthMetrics\.vp\(Space\.s2\), cross: LengthMetrics\.vp\(Space\.s2\) \}\s*\}\)/);
  assert.match(manager, /import \{ LengthMetrics \} from '@kit\.ArkUI'/);
  assert.match(prototype, /\.vault-card-actions\{display:flex;flex-wrap:wrap;gap:var\(--s2\);margin-top:var\(--s3\)\}/);
  assert.match(manager, /\.margin\(\{ top: Space\.s3 \}\)\s*\}\s*\.width\('100%'\)\s*\.alignItems\(HorizontalAlign\.Start\)\s*\.padding\(Space\.s4\)/);
});

test('92.3 分享禁用态用透明度，删除类全部 nav 底 + danger 字', () => {
  assert.match(tokens, /class Interaction \{\s*static readonly disabledOpacity: number = 0\.45;/);
  assert.match(prototype, /button:disabled\{opacity:\.45;cursor:default\}/);
  const share = manager.slice(manager.indexOf("Text('分享')"), manager.indexOf("Text('改名')"));
  assert.match(share, /\.opacity\(this\.vaultHasNoNotes\(v\.id\) \? Interaction\.disabledOpacity : 1\)/);
  assert.match(share, /\.actionBtn\(\$r\('app\.color\.text_primary'\)\)/,
    '原型禁用态只降透明度，不另外把文字换成 tertiary');
  assert.doesNotMatch(share, /\.padding\(/);
  // v2.83：删除 / 解除关联收进「更多」菜单，文案与危险色由模型给出；解除关联为普通色。
  const actions = readSourceFile(new URL(
    '../../entry/src/main/ets/model/VaultManagerActions.ets', import.meta.url));
  assert.match(actions, /'解除关联'/);
  assert.match(actions, /'移除'/);
  assert.match(actions, /'删除'/);
  assert.match(actions, /tone: v\.rootKind === 'external' \? 'default' : 'danger'/);
  assert.match(manager, /if \(tone === 'danger'\) \{\s*return \$r\('app\.color\.danger'\);/);
  const menuCode = manager.slice(manager.indexOf('private menuTextColor('), manager.indexOf('build() {'));
  assert.doesNotMatch(menuCode, /danger_bg/);
  assert.match(prototype, /\.vault-card-menu button\[data-vault-danger=true\]\{color:var\(--danger\)\}/);
});

test('92.4 云入口：40vp 圆形图标底、单行摘要省略、pill 内边距与箭头', () => {
  const cloud = manager.slice(manager.indexOf('CloudEntryCard() {'), manager.indexOf('build() {'));
  assert.match(cloud, /Stack\(\) \{\s*Icon\('cloud', Space\.s5, \$r\('app\.color\.text_tertiary'\), 1\.7\)\s*\}\s*\.width\(Space\.s10\)\s*\.height\(Space\.s10\)\s*\.borderRadius\(Radius\.full\)\s*\.backgroundColor\(\$r\('app\.color\.bg_navigation'\)\)/);
  assert.match(cloud, /Text\(this\.cloudEntrySummary\)\s*\.fontSize\(FontSize\.caption\)[\s\S]*?\.maxLines\(1\)\s*\.textOverflow\(\{ overflow: TextOverflow\.Ellipsis \}\)/);
  const title = cloud.slice(cloud.indexOf("Text('华为云空间')"), cloud.indexOf('Text(this.cloudEntrySummary)'));
  assert.match(title, /\.fontWeight\(Weight\.bold\)/);
  assert.doesNotMatch(title, /maxLines\(1\)|textOverflow|Ellipsis/,
    '原型只给摘要单行省略，标题是普通 block strong');
  const pill = cloud.slice(cloud.indexOf('Text(this.cloudPillText)'), cloud.indexOf("Icon('chevronRight'"));
  assert.doesNotMatch(pill, /\.fontWeight\(/,
    '原型 pill 继承按钮常规字重，不额外加 medium');
  assert.match(tokens, /static readonly bold: number = 700;/);
  assert.match(cloud, /\.padding\(\{ left: Space\.s3, right: Space\.s3, top: Space\.s1, bottom: Space\.s1 \}\)/);
  assert.match(cloud, /Icon\('chevronRight', Space\.s5, \$r\('app\.color\.text_tertiary'\), 1\.7\)/);
  assert.match(cloud, /\.margin\(\{ top: Space\.s4 \}\)/);
  assert.doesNotMatch(cloud, /\.margin\(\{ bottom: Space\.s4 \}\)/);
  assert.match(icons, /const P_CLOUD: string =[\s\S]*?C 21\.13 11\.20/);
  assert.match(icons, /name === 'cloud'\) \{\s*return P_CLOUD;/);
  assert.match(prototype, /\.cloud-entry-icon\{flex:none;display:grid;place-items:center;width:var\(--s10\);height:var\(--s10\);border-radius:var\(--pill\);background:var\(--nav\);color:var\(--muted\)\}/);
});

test('92.5 删除原型没有的技术说明卡；不新增未实现的锁入口', () => {
  assert.doesNotMatch(manager, /本地库改名会改 vaults\//);
  assert.doesNotMatch(manager, /删除本地库会清除其内容/);
  assert.doesNotMatch(manager, /Git 库可转为本地库；转后不再同步/);
  assert.doesNotMatch(manager, /降级时保留的远端配置/);
  assert.doesNotMatch(manager, /Text\('加锁'\)|Text\('访问密码'\)/, '访问密码属于未实现的 v1.60 功能，不画假入口');
  assert.match(manager, /id\('vault-manager-import-button'\)/);
  assert.match(manager, /Text\('＋ 新建笔记库'\)/);
});
