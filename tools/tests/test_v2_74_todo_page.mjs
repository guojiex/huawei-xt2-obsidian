// v2.74 全库待办 · 独立页面 ArkUI 组件源码级契约（TodoPage.ets）
//
// 为什么是源码级：ArkUI 组件不能在 Node 里真实渲染；这里锁定的是「页面契约」——
// 上层 Index 的传参 / 三种宽度 / 页面状态文案 / 两个独立命中区 / 读屏名称 / token-only /
// 无 IO 无持久化 / 稳定 id。数据口径（解析、排序、分组、筛选、日期标签）由 TodoTasks 的
// 纯逻辑单测覆盖（test_v2_74_todo_model.mjs），本文件只验证组件确实调用这些纯函数而不是自己实现。
//
// 说明：断言前剥离注释，避免注释里的「不 maxLines(1)」「不写 AppStorage」等说明造成误报；
// 需要看文档约定时仍读原始源码。
import test from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const src = readSourceFile(new URL('../../entry/src/main/ets/components/TodoPage.ets', import.meta.url));
const model = readSourceFile(new URL('../../entry/src/main/ets/model/TodoTasks.ets', import.meta.url));
const breakpoint = readSourceFile(new URL('../../entry/src/main/ets/model/Breakpoint.ets', import.meta.url));
const design = readSourceFile(new URL('../../docs/prototype/v2/全库待办视图设计.md', import.meta.url));
const prototype = readSourceFile(new URL('../../docs/prototype/v2/index.html', import.meta.url));

// 剥掉注释（块注释 + 行注释），只留可执行源码；本文件的字符串里没有 // 或 /*。
const code = src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/[^\n]*/g, '');
const rowStart = code.indexOf('struct TodoTaskRow');
const pageStart = code.indexOf('export struct TodoPage');
assert.ok(rowStart > 0 && pageStart > rowStart, '找不到 TodoTaskRow / TodoPage 结构');
const bannerCode = code.slice(code.indexOf('struct TodoBanner'), rowStart);
const rowCode = code.slice(rowStart, pageStart);
const pageCode = code.slice(pageStart);

function sliceBetween(text, start, end) {
  const s = text.indexOf(start);
  assert.ok(s >= 0, `找不到源码片段起点：${start}`);
  const e = text.indexOf(end, s + start.length);
  assert.ok(e > s, `找不到源码片段终点：${end}（起点 ${start}）`);
  return text.slice(s, e);
}

const refreshCode = sliceBetween(pageCode, 'RefreshButton() {', '@Builder\n  Header() {');
const headerCode = sliceBetween(pageCode, 'Header() {', '@Builder\n  OverviewEyebrow() {');
const overviewContentCode = sliceBetween(pageCode, 'OverviewContent() {', '@Builder\n  RailCard() {');
const railCardCode = sliceBetween(pageCode, 'RailCard() {', '@Builder\n  SummaryCard() {');
const summaryCardCode = sliceBetween(pageCode, 'SummaryCard() {', '@Builder\n  SortButton(');
const sortButtonCode = sliceBetween(pageCode, 'SortButton(mode: string, label: string) {', '@Builder\n  SortControl() {');
const filterChipCode = sliceBetween(pageCode, 'FilterChip(option: TodoAssigneeOption) {', '@Builder\n  FilterWrap() {');
const filterWrapCode = sliceBetween(pageCode, 'FilterWrap() {', '@Builder\n  ControlsWide() {');
const controlsWideCode = sliceBetween(pageCode, 'ControlsWide() {', '@Builder\n  ControlsMedium() {');
const controlsMediumCode = sliceBetween(pageCode, 'ControlsMedium() {', '@Builder\n  ControlsPhone() {');
const controlsPhoneCode = sliceBetween(pageCode, 'ControlsPhone() {', '@Builder\n  FootNote() {');
const listHeadCode = sliceBetween(pageCode, 'ListHead() {', '@Builder\n  Banners() {');
const bannersCode = sliceBetween(pageCode, 'Banners() {', '@Builder\n  SkeletonCard() {');
const skeletonCode = sliceBetween(pageCode, 'SkeletonCard() {', '@Builder\n  LoadingState() {');
const loadingCode = sliceBetween(pageCode, 'LoadingState() {', '@Builder\n  ActionButton(kind: string) {');
const actionButtonCode = sliceBetween(pageCode, 'ActionButton(kind: string) {', '@Builder\n  StateCard(kind: string) {');
const stateCardCode = sliceBetween(pageCode, 'StateCard(kind: string) {', '@Builder\n  ListArea() {');
const listAreaCode = sliceBetween(pageCode, 'ListArea() {', '@Builder\n  DueList() {');
const dueListCode = sliceBetween(pageCode, 'DueList() {', '@Builder\n  GroupCard(group: TodoGroup) {');
const groupCardCode = sliceBetween(pageCode, 'GroupCard(group: TodoGroup) {', '@Builder\n  GroupList() {');
const groupListCode = sliceBetween(pageCode, 'GroupList() {', '@Builder\n  WideBody() {');
const wideBodyCode = sliceBetween(pageCode, 'WideBody() {', '@Builder\n  MediumBody() {');
const mediumBodyCode = sliceBetween(pageCode, 'MediumBody() {', '@Builder\n  PhoneBody() {');
const phoneBodyCode = sliceBetween(pageCode, 'PhoneBody() {', '  build() {');
const buildCode = pageCode.slice(pageCode.lastIndexOf('  build() {'));

// 任务行内两个命中区（先按 builder 名切，再做独立断言）。
const checkCode = sliceBetween(rowCode, 'CheckButton() {', '@Builder\n  OpenButton() {');
const openCode = sliceBetween(rowCode, 'OpenButton() {', '  build() {');
const rowBuildCode = rowCode.slice(rowCode.indexOf('  build() {'));
const dueFgCode = sliceBetween(rowCode, 'private dueFg(): Resource {', 'private dueBg(): Resource {');
const dueBgCode = sliceBetween(rowCode, 'private dueBg(): Resource {', 'private dueSpeech(): string {');
const checkLabelCode = sliceBetween(rowCode, 'private checkLabel(): string {', 'private openLabel(): string {');
const openLabelCode = sliceBetween(rowCode, 'private openLabel(): string {', 'private checkDisabled(): boolean {');

// 页面状态文案与动作的数据源 helper。
const stateTitleCode = sliceBetween(pageCode, 'private stateTitle(kind: string): string {', 'private stateDesc(kind: string): string {');
const stateDescCode = sliceBetween(pageCode, 'private stateDesc(kind: string): string {', 'private stateIcon(kind: string): string {');
const stateActionLabelCode = sliceBetween(pageCode, 'private stateActionLabel(kind: string): string {', 'private stateActionId(kind: string): string {');
const stateActionIdCode = sliceBetween(pageCode, 'private stateActionId(kind: string): string {', 'private stateActionPrimary(kind: string): boolean {');
const handleStateActionCode = sliceBetween(pageCode, 'private handleStateAction(kind: string): void {', '@Builder\n  RefreshButton() {');
const emptyFilterCode = sliceBetween(pageCode, 'private emptyFilterTitle(): string {', 'private todayText(): string {');
const totalTextCode = sliceBetween(pageCode, 'private totalText(): string {', 'private totalSpeech(): string {');
const listMetaCode = sliceBetween(pageCode, 'private listMeta(): string {', 'private emptyFilterTitle(): string {');

/* ===========================================================================
 * 1. 组件契约（Lead 在 Index.ets 按这些名字传参）
 * ========================================================================= */

test('v2.74 TodoPage 导出契约：14 个 @Prop 与 5 个回调的名字 / 类型 / 默认值', () => {
  assert.match(code, /@Component\s+export struct TodoPage\s*\{/);
  const props = [
    "@Prop vaultName: string = '';",
    '@Prop tasks: TodoTask[] = [];',
    '@Prop hasNotes: boolean = false;',
    '@Prop loading: boolean = false;',
    '@Prop refreshing: boolean = false;',
    '@Prop failedCount: number = 0;',
    '@Prop scanFailed: boolean = false;',
    "@Prop busyTaskId: string = '';",
    "@Prop errorMessage: string = '';",
    "@Prop noticeMessage: string = '';",
    "@Prop updatedLabel: string = '';",
    "@Prop today: string = '';",
    '@Prop singleScreen: boolean = false;',
    '@Prop windowWidthVp: number = 0;'
  ];
  for (const prop of props) {
    assert.ok(pageCode.includes(prop), `缺少契约 @Prop：${prop}`);
  }
  assert.equal((pageCode.match(/@Prop /g) || []).length, 14, '@Prop 数量应与契约一致，不偷偷加传参');

  const callbacks = [
    'onBack: () => void = () => {};',
    'onRefresh: () => void = () => {};',
    'onRetryFailed: () => void = () => {};',
    'onToggle: (task: TodoTask) => void = (_task: TodoTask): void => {};',
    'onOpenTask: (task: TodoTask) => void = (_task: TodoTask): void => {};'
  ];
  for (const callback of callbacks) {
    assert.ok(pageCode.includes(callback), `缺少契约回调：${callback}`);
  }
  // 排序 / 筛选是页面内部状态，默认值按契约：按笔记、全部负责人。
  assert.match(pageCode, /@State private sortMode: string = 'note';/);
  assert.match(pageCode, /@State private assignee: string = 'all';/);
  // 不引入 @Link / @Provide / @Consume / @ObjectLink 等新的双向状态机制。
  assert.doesNotMatch(pageCode, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/);
});

/* ===========================================================================
 * 2. 数据只走 TodoTasks 纯函数
 * ========================================================================= */

test('v2.74 TodoPage 只从 TodoTasks 取数：分组 / 排序 / 筛选 / 归一 / 日期标签，不复制解析或排序', () => {
  const importMatch = code.match(/import \{([\s\S]*?)\} from '\.\.\/model\/TodoTasks';/);
  assert.ok(importMatch, '缺少 TodoTasks import');
  const importNames = importMatch[1].split(',').map((s) => s.trim()).filter(Boolean);
  for (const name of ['TodoTask', 'TodoGroup', 'TodoAssigneeOption', 'TODO_FILTER_ALL', 'TODO_FILTER_NONE',
    'todoDueState', 'todoDueLabel', 'todoSortByDue', 'todoGroupByNote', 'todoAssigneeOptions',
    'todoFilterTasks', 'todoNormalizeAssignee']) {
    assert.ok(importNames.includes(name), `TodoTasks 契约 import 缺少 ${name}`);
  }

  assert.match(pageCode, /return todoGroupByNote\(this\.filteredTasks\(\)\);/);
  assert.match(pageCode, /return todoGroupByNote\(this\.tasks\);/);
  assert.match(pageCode, /return todoSortByDue\(this\.filteredTasks\(\)\);/);
  assert.match(pageCode, /return todoAssigneeOptions\(this\.tasks\);/);
  assert.match(pageCode, /return todoFilterTasks\(this\.tasks, this\.effectiveAssignee\(\)\);/);
  assert.match(pageCode, /return todoNormalizeAssignee\(this\.tasks, this\.assignee\);/);
  assert.match(rowCode, /todoDueState\(this\.task\.dueDate, this\.today\)/);
  assert.match(rowCode, /todoDueLabel\(this\.task\.dueDate, this\.today\)/);

  // 组件里不出现自己的解析 / 排序 / 日期合法性逻辑：这些只能来自纯逻辑模块。
  assert.doesNotMatch(code, /\.sort\(/, '组件不得自己 sort，排序只走 todoSortByDue');
  assert.doesNotMatch(code, /📅|\[ \]|\[x\]|\[X\]/, '组件不得抄原型正则 / 解析任务标记');
  assert.doesNotMatch(code, /new RegExp|\.match\(|\.exec\(|parseTodoTasksForPath|todoNoteTitle|toggleTodoTaskInText/);
  assert.doesNotMatch(code, /isValidDate|new Date\(this\.today|getUTC|dueDate\s*</, '日期合法性与先后比较由纯函数负责');
  // 组件只 import 四个相对模块（无 I/O / 无 @kit）。
  const imports = [...code.matchAll(/from '([^']+)'/g)].map((m) => m[1]);
  assert.deepEqual(imports.slice().sort(), [
    '../common/Icons',
    '../common/Tokens',
    '../model/Breakpoint',
    '../model/TodoTasks'
  ]);
});

/* ===========================================================================
 * 3. 三种宽度
 * ========================================================================= */

test('v2.74 TodoPage 三宽度：>=840 宽屏两栏 / 600–840 单列摘要 / <600 或单屏手机', () => {
  // 阈值真源仍在 Breakpoint：600 / 840。
  assert.match(breakpoint, /static readonly MD_THRESHOLD_VP: number = 600;/);
  assert.match(breakpoint, /static readonly LG_THRESHOLD_VP: number = 840;/);
  assert.match(pageCode, /private isWide\(\): boolean \{\s*return !this\.singleScreen && this\.windowWidthVp >= Breakpoint\.LG_THRESHOLD_VP;\s*\}/);
  assert.match(pageCode, /private isPhone\(\): boolean \{\s*return this\.singleScreen \|\| this\.windowWidthVp < Breakpoint\.MD_THRESHOLD_VP;\s*\}/);
  assert.match(pageCode, /private isMedium\(\): boolean \{\s*return !this\.isWide\(\) && !this\.isPhone\(\);\s*\}/);

  // build 按三档分流：宽屏 / 手机 / 其余（双栏）。
  assert.match(buildCode, /if \(this\.isWide\(\)\) \{\s*this\.WideBody\(\)\s*\} else if \(this\.isPhone\(\)\) \{\s*this\.PhoneBody\(\)\s*\} else \{\s*this\.MediumBody\(\)\s*\}/);
  // 内容限宽居中（复用统计页 1080vp 内容宽），不把清单摊成多列。
  assert.match(buildCode, /\.constraintSize\(\{ maxWidth: Size\.statsPageMaxW \}\)/);
  assert.match(buildCode, /\.alignItems\(HorizontalAlign\.Center\)/);

  // 宽屏：Row 两栏（左概览栏 + 右清单），左栏固定 240vp（Size.sidebarW），右栏 layoutWeight(1)。
  assert.match(wideBodyCode, /Row\(\{ space: Space\.s6 \}\) \{\s*this\.RailCard\(\)/);
  assert.match(wideBodyCode, /\.layoutWeight\(1\)/);
  assert.match(railCardCode, /\.width\(Size\.sidebarW\)/);
  assert.match(railCardCode, /this\.OverviewContent\(\)/);
  assert.match(railCardCode, /this\.ControlsWide\(\)/);
  assert.match(railCardCode, /this\.FootNote\(\)/);

  // 双栏：单列纵向；概览收成横向摘要卡；排列与负责人同一 Flex 横排且可换行。
  assert.match(mediumBodyCode, /Column\(\{ space: Space\.s4 \}\)/);
  assert.match(mediumBodyCode, /this\.SummaryCard\(\)/);
  assert.match(mediumBodyCode, /this\.MediumControlsCard\(\)/);
  assert.match(summaryCardCode, /Row\(\{ space: Space\.s4 \}\)/);
  assert.match(controlsMediumCode, /Flex\(\{ wrap: FlexWrap\.Wrap, alignItems: ItemAlign\.Start \}\)/);
  assert.match(controlsMediumCode, /this\.SortControl\(\)/);
  assert.match(controlsMediumCode, /this\.FilterWrap\(\)/);
  assert.match(filterWrapCode, /Flex\(\{ wrap: FlexWrap\.Wrap, alignItems: ItemAlign\.Center \}\)/);

  // 手机：纵向堆叠（概览 → 控件 → 清单头），负责人横滑。
  assert.match(phoneBodyCode, /this\.OverviewContent\(\)/);
  assert.match(phoneBodyCode, /this\.PhoneControlsCard\(\)/);
  assert.match(controlsPhoneCode, /Scroll\(\) \{[\s\S]*?\.scrollable\(ScrollDirection\.Horizontal\)/);
  assert.match(controlsPhoneCode, /ForEach\(this\.options\(\)/);
});

/* ===========================================================================
 * 4. 安全区（绕过 Appbar 的全屏自绘页）
 * ========================================================================= */

test('v2.74 TodoPage 安全区：状态栏避让 + 根容器 expandSafeArea(TOP,BOTTOM) + 底部手势条让位', () => {
  assert.match(pageCode, /@StorageProp\('statusBarHeightPx'\) statusBarHeightPx: number = 0;/);
  assert.match(pageCode, /private statusBarClearanceVp\(\): number \{\s*return px2vp\(Math\.max\(0, this\.statusBarHeightPx\)\);\s*\}/);
  assert.match(pageCode, /private headerTopPadding\(\): number \{\s*return this\.statusBarClearanceVp\(\) \+ Space\.s3;\s*\}/);
  assert.match(headerCode, /top: this\.headerTopPadding\(\)/);

  assert.match(pageCode, /@StorageProp\('navIndicatorHeightPx'\) navIndicatorHeightPx: number = 0;/);
  assert.match(pageCode, /private navClearanceVp\(\): number \{\s*return px2vp\(Math\.max\(0, this\.navIndicatorHeightPx\)\);\s*\}/);
  assert.match(buildCode, /bottom: Space\.s8 \+ this\.navClearanceVp\(\)/);

  // 根容器铺到状态栏 / 手势条之下；顶部由 Header 的 padding 避让，底部由内容 padding 让位。
  assert.match(buildCode, /\.id\('todo-page'\)[\s\S]*?\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.TOP, SafeAreaEdge\.BOTTOM\]\)/);
  // 页面自己就是全屏根：不嵌 Appbar / Tabs / Navigation。
  assert.doesNotMatch(pageCode, /Appbar|Tabs\(|Navigation\(|NavDestination/);
});

/* ===========================================================================
 * 5. token-only / 深浅主题
 * ========================================================================= */

test('v2.74 TodoPage token-only：无十六进制 / rgb 颜色，颜色引用全走 $r(app.color.*) 且浅深都有定义', () => {
  assert.doesNotMatch(code, /#[0-9a-fA-F]{3,8}\b/, '不得出现十六进制颜色字面量');
  assert.doesNotMatch(code, /\brgba?\(/, '不得出现 rgb()/rgba() 颜色');
  assert.doesNotMatch(code, /\bColor\.(?!Transparent\b)[A-Za-z]+/, '除 Color.Transparent 外不得用内置颜色枚举');

  // 所有直接传入的 fontColor / backgroundColor 参数必须是 app.color token、Color.Transparent 或返回 token 的 helper。
  for (const m of code.matchAll(/\.(?:fontColor|backgroundColor)\(/g)) {
    const tail = code.slice(m.index, m.index + 320);
    assert.match(tail, /\$r\('app\.color\.|Color\.Transparent|this\.[a-zA-Z]+\(/, `颜色参数未走 token：${tail.slice(0, 90)}`);
  }
  // 字号 / 圆角 / 间距不裸写数值。
  assert.doesNotMatch(code, /\.fontSize\(\s*\d/);
  assert.doesNotMatch(code, /\.borderRadius\(\s*\d/);
  assert.doesNotMatch(code, /\.(?:padding|margin)\(\s*\d/);
  assert.doesNotMatch(code, /\.lineHeight\(\s*\d/);

  const colorNames = [...new Set([...code.matchAll(/\$r\('app\.color\.([a-zA-Z0-9_]+)'\)/g)].map((m) => m[1]))];
  assert.ok(colorNames.length >= 15, `颜色 token 引用应覆盖页面所需，当前只有 ${colorNames.length} 个`);
  const light = readSourceFile(new URL('../../entry/src/main/resources/base/element/color.json', import.meta.url));
  const dark = readSourceFile(new URL('../../entry/src/main/resources/dark/element/color.json', import.meta.url));
  for (const name of colorNames) {
    const pattern = new RegExp(`"name":\\s*"${name}"`);
    assert.match(light, pattern, `浅色色板缺少 app.color.${name}`);
    assert.match(dark, pattern, `深色色板缺少 app.color.${name}`);
  }
  // 深色只通过资源色板切换：组件里没有按主题分支的写死浅色 / 深色。
  assert.doesNotMatch(code, /theme|darkMode|isDark|colorMode/i);
});

/* ===========================================================================
 * 6. 无日志 / 网络 / 权限 / 埋点 / 持久化
 * ========================================================================= */

test('v2.74 TodoPage 边界：无日志 / 网络 / 权限 / 埋点 / 持久化 / 页面偏好写回', () => {
  for (const banned of ['hilog', 'console.', '@ohos.net', 'http', 'fetch(', 'requestPermissions',
    'ohos.permission', 'hiAppEvent', 'UIObserver', 'analytics', 'telemetry']) {
    assert.ok(!code.includes(banned), `组件不得包含 ${banned}`);
  }
  for (const banned of ['Preference', 'AppStorage', 'localStorage', 'PersistentStorage', 'setOrCreate',
    'aboutToAppear', 'aboutToDisappear', 'onPageShow', 'onPageHide']) {
    assert.ok(!code.includes(banned), `组件不得包含 ${banned}`);
  }
  // 没有 logger，也就不存在把任务文字交给日志的路径；读屏 / 文本展示之外的 task.text 使用只有原样渲染。
  assert.doesNotMatch(code, /task\.text[^\n]*(?:log|Log|console|hilog)/);
  // 任务文字原样渲染：唯一进入 Text 的地方是 Text(this.task.text) / a11y 拼接。
  assert.match(rowCode, /Text\(this\.task\.text\)/);
  // 不新增权限 / 模块声明：本文件没有 @kit / @ohos import（imports 断言在第 2 个 test 已锁）。
  assert.doesNotMatch(code, /from '@(kit|ohos)\./);
});

/* ===========================================================================
 * 7. 页头
 * ========================================================================= */

test('v2.74 TodoPage 页头：返回 48vp、库名、全库待办、副标题、更新时间、刷新（禁用 / 刷新中…）', () => {
  assert.ok(headerCode.length > 1000, 'Header 块过小');
  // 返回：icon back + 48vp 热区 + a11y + 回调。
  assert.match(headerCode, /Icon\('back', Space\.s5, \$r\('app\.color\.text_primary'\)\)/);
  assert.match(headerCode, /\.width\(Size\.touch\)\s*\.height\(Size\.touch\)/);
  assert.match(headerCode, /\.focusable\(true\)/);
  assert.match(headerCode, /\.accessibilityText\('返回笔记'\)/);
  assert.match(headerCode, /\.id\('todo-back'\)/);
  assert.match(headerCode, /\.onClick\(\(\): void => \{ this\.handleBack\(\); \}\)/);
  assert.match(pageCode, /private handleBack\(\): void \{\s*this\.onBack\(\);\s*\}/);

  // 库名小字 + 标题 + 副标题 + 更新时间。
  assert.match(headerCode, /Text\(this\.vaultName\.length > 0 \? this\.vaultName : '当前库'\)/);
  assert.match(headerCode, /Text\('知识库待办'\)/);
  assert.match(headerCode, /Text\('全库待办'\)/);
  assert.match(headerCode, /Text\('当前库里散落在笔记中的未完成事项'\)/);
  assert.match(headerCode, /Text\(this\.updatedText\(\)\)/);
  assert.match(pageCode, /private updatedText\(\): string \{[\s\S]*?return this\.updatedLabel;/);

  // 手机隐藏副标题与更新时间（只保留库名、标题、返回、刷新图标）。
  assert.match(headerCode, /if \(!this\.isPhone\(\)\) \{\s*Text\('当前库里散落在笔记中的未完成事项'\)/);
  assert.match(headerCode, /if \(!this\.isPhone\(\) && this\.updatedText\(\)\.length > 0\) \{\s*Text\(this\.updatedText\(\)\)/);

  // 刷新：replay/sync 图标 + 48vp 热区 + 按钮；loading/refreshing 禁用并显示「刷新中…」。
  assert.match(refreshCode, /Icon\('sync', Space\.s4/);
  assert.match(refreshCode, /Text\(this\.refreshLabel\(\)\)/);
  assert.match(refreshCode, /\.height\(Size\.touch\)/);
  assert.match(refreshCode, /\.constraintSize\(\{ minWidth: Size\.touch \}\)/);
  assert.match(refreshCode, /\.enabled\(!this\.refreshBusy\(\)\)/);
  assert.match(refreshCode, /\.focusable\(true\)/);
  assert.match(refreshCode, /\.accessibilityText\(this\.refreshA11y\(\)\)/);
  assert.match(refreshCode, /\.id\('todo-refresh'\)/);
  assert.match(refreshCode, /this\.handleRefresh\(\)/);
  assert.match(headerCode, /this\.RefreshButton\(\)/);
  assert.match(pageCode, /private refreshBusy\(\): boolean \{\s*return this\.loading \|\| this\.refreshing;\s*\}/);
  assert.match(pageCode, /private refreshLabel\(\): string \{\s*return this\.refreshBusy\(\) \? '刷新中…' : '刷新';\s*\}/);
  assert.match(pageCode, /private refreshA11y\(\): string \{\s*return this\.refreshBusy\(\) \? '正在刷新待办，刷新中…' : '刷新待办';\s*\}/);
  assert.match(pageCode, /private handleRefresh\(\): void \{\s*if \(this\.refreshBusy\(\)\) \{\s*return;\s*\}\s*this\.onRefresh\(\);\s*\}/);
  // 手机刷新按钮只显示图标；忙碌时仍显示「刷新中…」文案（可见反馈）。
  assert.match(refreshCode, /if \(!this\.isPhone\(\) \|\| this\.refreshBusy\(\)\) \{\s*Text\(this\.refreshLabel\(\)\)/);
});

/* ===========================================================================
 * 8. 排序控件
 * ========================================================================= */

test('v2.74 TodoPage 排列：按笔记（默认）/ 按截止日期，只改 @State sortMode，不持久化', () => {
  assert.match(pageCode, /@State private sortMode: string = 'note';/);
  assert.match(pageCode, /this\.SortButton\(TODO_SORT_NOTE, '按笔记'\)/);
  assert.match(pageCode, /this\.SortButton\(TODO_SORT_DUE, '按截止日期'\)/);
  assert.match(sortButtonCode, /\.height\(Size\.touch\)/);
  assert.match(sortButtonCode, /\.focusable\(true\)/);
  assert.match(sortButtonCode, /\.accessibilityRole\(AccessibilityRoleType\.BUTTON\)/);
  assert.match(sortButtonCode, /this\.sortMode === mode/);
  assert.match(sortButtonCode, /id\(mode === TODO_SORT_DUE \? 'todo-sort-due' : 'todo-sort-note'\)/);
  assert.match(sortButtonCode, /\.accessibilityText\(label \+ '排列' \+ \(this\.sortMode === mode \? '，已选中' : ''\)\)/);
  assert.match(sortButtonCode, /this\.handleSort\(mode\)/);
  assert.match(pageCode, /private handleSort\(mode: string\): void \{\s*if \(this\.sortMode === mode\) \{\s*return;\s*\}\s*this\.sortMode = mode;\s*\}/);
  assert.doesNotMatch(sortButtonCode, /Preference|AppStorage|setOrCreate|persist/i);
  // 选中态靠 token 色区分，不只靠颜色（文案带「已选中」）。
  assert.match(sortButtonCode, /backgroundColor\(this\.sortMode === mode \? \$r\('app\.color\.bg_card'\) : Color\.Transparent\)/);
  assert.match(sortButtonCode, /fontColor\(this\.sortMode === mode\s*\? \$r\('app\.color\.brand'\) : \$r\('app\.color\.text_secondary'\)\)/);
});

/* ===========================================================================
 * 9. 负责人筛选
 * ========================================================================= */

test('v2.74 TodoPage 负责人筛选：options 来自纯函数、带数量、单选、手机横滑 / 双栏换行、未选中回落全部', () => {
  assert.match(pageCode, /@State private assignee: string = 'all';/);
  assert.match(pageCode, /private options\(\): TodoAssigneeOption\[\] \{\s*return todoAssigneeOptions\(this\.tasks\);\s*\}/);
  assert.match(filterChipCode, /Text\(option\.label\)/);
  assert.match(filterChipCode, /Text\(option\.count\.toString\(\)\)/);
  assert.match(filterChipCode, /option\.value === this\.effectiveAssignee\(\)/);
  assert.match(filterChipCode, /\.height\(Size\.touch\)/);
  assert.match(filterChipCode, /\.focusable\(true\)/);
  assert.match(filterChipCode, /\.id\('todo-filter-' \+ option\.value\)/);
  assert.match(filterChipCode, /\.accessibilityText\(option\.label \+ '，' \+ option\.count\.toString\(\) \+ ' 项'/);
  assert.match(filterChipCode, /this\.handleFilter\(option\.value\)/);
  assert.match(pageCode, /private handleFilter\(value: string\): void \{\s*if \(this\.assignee === value\) \{\s*return;\s*\}\s*this\.assignee = value;\s*\}/);
  assert.match(pageCode, /private handleShowAll\(\): void \{\s*this\.assignee = TODO_FILTER_ALL;\s*\}/);
  assert.match(pageCode, /todoNormalizeAssignee\(this\.tasks, this\.assignee\)/);
  // 筛选项的「全部 / 未标负责人」由纯函数给出（组件直接渲染 option.label，不自己拼假项）。
  assert.match(model, /label: '全部'/);
  assert.match(model, /label: '未标负责人'/);
  assert.match(pageCode, /TODO_FILTER_NONE/);
  assert.match(pageCode, /TODO_FILTER_ALL/);
  // 宽屏换行、双栏换行、手机横滑。
  assert.match(filterWrapCode, /Flex\(\{ wrap: FlexWrap\.Wrap/);
  assert.match(controlsPhoneCode, /\.scrollable\(ScrollDirection\.Horizontal\)/);
  assert.match(controlsPhoneCode, /\.scrollBar\(BarState\.Off\)/);
  // 筛选同时作用于两种排列（两种列表都基于 filteredTasks）。
  assert.match(pageCode, /private filteredTasks\(\): TodoTask\[\] \{\s*return todoFilterTasks\(this\.tasks, this\.effectiveAssignee\(\)\);\s*\}/);
  assert.match(pageCode, /private dueTasks\(\): TodoTask\[\] \{\s*return todoSortByDue\(this\.filteredTasks\(\)\);\s*\}/);
  assert.match(pageCode, /private noteGroups\(\): TodoGroup\[\] \{\s*return todoGroupByNote\(this\.filteredTasks\(\)\);\s*\}/);
});

/* ===========================================================================
 * 10. 按笔记分组
 * ========================================================================= */

test('v2.74 TodoPage 按笔记：todoGroupByNote 分组卡 + 标题 / 相对路径 / 项数，组内行不显示来源', () => {
  assert.match(pageCode, /return todoGroupByNote\(this\.filteredTasks\(\)\);/);
  assert.match(groupCardCode, /Text\(group\.title\)/);
  assert.match(groupCardCode, /Text\(group\.path\)/);
  assert.match(groupCardCode, /Text\(group\.tasks\.length\.toString\(\) \+ ' 项'\)/);
  assert.match(groupCardCode, /ForEach\(group\.tasks, \(task: TodoTask, index: number\) => \{\s*TodoTaskRow\(\{/);
  assert.match(groupCardCode, /showOrigin: false/);
  assert.match(groupCardCode, /\.accessibilityText\(group\.title \+ '，' \+ group\.path \+ '，'/);
  assert.match(groupListCode, /ForEach\(this\.noteGroups\(\), \(group: TodoGroup\) => \{\s*this\.GroupCard\(group\)/);
  assert.match(groupListCode, /\.id\('todo-note-list'\)/);
  // 组头永远渲染路径（不只同名时），同名笔记不会只靠标题猜。
  assert.doesNotMatch(groupCardCode, /if \([^)]*title[^)]*\)[\s\S]{0,80}Text\(group\.path\)/);
});

/* ===========================================================================
 * 11. 按截止日期平铺
 * ========================================================================= */

test('v2.74 TodoPage 按截止日期：todoSortByDue 平铺单卡，每条显示来源笔记名与路径', () => {
  assert.match(pageCode, /return todoSortByDue\(this\.filteredTasks\(\)\);/);
  assert.match(dueListCode, /ForEach\(this\.dueTasks\(\), \(task: TodoTask, index: number\) => \{\s*TodoTaskRow\(\{/);
  assert.match(dueListCode, /showOrigin: true/);
  assert.match(dueListCode, /\.id\('todo-due-list'\)/);
  assert.match(openCode, /if \(this\.showOrigin\) \{\s*Text\('来自 ' \+ this\.task\.title\)/);
  assert.match(openCode, /Text\(this\.task\.path\)/);
  assert.match(pageCode, /this\.sortMode === TODO_SORT_DUE \? '按截止日期浏览' : '按笔记浏览'/);
  assert.match(listAreaCode, /\} else if \(this\.sortMode === TODO_SORT_DUE\) \{\s*this\.DueList\(\)\s*\} else \{\s*this\.GroupList\(\)\s*\}/);
  // 无日期排后 / 同日按路径行号稳定排序由纯函数保证，组件不重排。
  assert.doesNotMatch(code, /\.sort\(/);
});

/* ===========================================================================
 * 12. 两个独立命中区
 * ========================================================================= */

test('v2.74 TodoTaskRow：左侧复选框（onToggle）与右侧文字按钮（onOpenTask）是两个独立子节点，命中区不重叠', () => {
  // 左侧：复选框，48vp，CHECKBOX 角色，名称含原文 / 完成态，展开中禁用。
  assert.match(checkCode, /\.width\(Size\.touch\)\s*\.height\(Size\.touch\)/);
  assert.match(checkCode, /\.focusable\(true\)/);
  assert.match(checkCode, /\.enabled\(!this\.checkDisabled\(\)\)/);
  assert.match(checkCode, /\.accessibilityRole\(AccessibilityRoleType\.CHECKBOX\)/);
  assert.match(checkCode, /\.accessibilityText\(this\.checkLabel\(\)\)/);
  assert.match(checkCode, /\.id\('todo-check-' \+ this\.task\.id\)/);
  assert.match(checkCode, /\.onClick\(\(\): void => \{ this\.handleCheck\(\); \}\)/);
  assert.doesNotMatch(checkCode, /onOpenTask|handleOpen|todo-open-/);

  // 右侧：任务文字按钮，48vp 可点区域，BUTTON 角色，名称是「查看原文…」。
  assert.match(openCode, /\.focusable\(true\)/);
  assert.match(openCode, /\.accessibilityRole\(AccessibilityRoleType\.BUTTON\)/);
  assert.match(openCode, /\.accessibilityText\(this\.openLabel\(\)\)/);
  assert.match(openCode, /\.id\('todo-open-' \+ this\.task\.id\)/);
  assert.match(openCode, /\.onClick\(\(\): void => \{ this\.handleOpen\(\); \}\)/);
  assert.doesNotMatch(openCode, /onToggle|handleCheck|todo-check-/);

  // 两个子节点各自独立挂在 Row 下；Row 自身不挂 onClick（不会出现第三个重叠命中区）。
  assert.match(rowBuildCode, /Row\(\{ space: Space\.s1 \}\) \{\s*this\.CheckButton\(\)\s*this\.OpenButton\(\)\s*\}/);
  assert.doesNotMatch(rowBuildCode, /\.onClick\(/);
  // 回调只在各自的 handle 里发出，且工单期间禁用重复点击。
  assert.match(rowCode, /private handleCheck\(\): void \{\s*if \(this\.checkDisabled\(\)\) \{\s*return;\s*\}\s*this\.onToggle\(this\.task\);\s*\}/);
  assert.match(rowCode, /private handleOpen\(\): void \{\s*this\.onOpenTask\(this\.task\);\s*\}/);
  assert.match(rowCode, /private checkDisabled\(\): boolean \{\s*return this\.locked \|\| this\.busy;\s*\}/);
  // 整页锁定：busyTaskId 非空时所有行都禁用（不只当前行）。
  assert.match(pageCode, /private rowLocked\(\): boolean \{\s*return this\.busyTaskId\.length > 0 \|\| this\.loading \|\| this\.refreshing \|\| this\.scanFailed;\s*\}/);
  assert.match(dueListCode, /locked: this\.rowLocked\(\)/);
  assert.match(groupCardCode, /locked: this\.rowLocked\(\)/);
});

/* ===========================================================================
 * 13. 任务文字不截断 + 读屏名称
 * ========================================================================= */

test('v2.74 TodoTaskRow 读屏与原文：文字不 maxLines / 不 Ellipsis；完成态、第 N 行、原文、日期、负责人都在读屏名称里', () => {
  // 行内任何文本都不做单行截断；任务原文更是保留完整、允许换行。
  assert.doesNotMatch(rowCode, /maxLines\(|textOverflow|Ellipsis|lineClamp/, '任务行不得截断任务文字');
  const textStart = openCode.indexOf('Text(this.task.text)');
  assert.ok(textStart >= 0, '找不到任务原文 Text(this.task.text)');
  const textBlock = openCode.slice(textStart, openCode.indexOf('Flex(', textStart));
  assert.ok(textBlock.length > 80, '任务文字块过小');
  assert.doesNotMatch(textBlock, /maxLines|textOverflow|Ellipsis/);
  assert.match(textBlock, /\.fontSize\(FontSize\.body1\)/);
  assert.match(textBlock, /\.lineHeight\(FontSize\.body1 \* LINE_HEIGHT_BODY\)/);
  assert.match(textBlock, /\.width\('100%'\)/);

  // 复选框读屏：「完成待办：<原文>，未完成」+ 写入中 + 日期 + 负责人。
  assert.match(checkLabelCode, /return '完成待办：' \+ this\.task\.text \+ '，未完成'\s*\+ \(this\.busy \? '，正在写入' : ''\) \+ this\.dueSpeech\(\) \+ this\.assigneeSpeech\(\);/);
  // 原文按钮读屏：「查看原文：<标题>，第 N 行：<原文>」+ 日期 + 负责人。
  assert.match(openLabelCode, /return '查看原文：' \+ this\.task\.title \+ '，第 ' \+ this\.task\.line\.toString\(\) \+ ' 行：'\s*\+ this\.task\.text \+ this\.dueSpeech\(\) \+ this\.assigneeSpeech\(\);/);
  // 日期 / 负责人补齐读屏。
  assert.match(rowCode, /private dueSpeech\(\): string \{\s*const label: string = todoDueLabel\(this\.task\.dueDate, this\.today\);\s*return label\.length > 0 \? '，截止 ' \+ label : '';\s*\}/);
  assert.match(rowCode, /private assigneeSpeech\(\): string \{[\s\S]*?speech \+= '，负责人 @' \+ this\.task\.assignees\[i\];/);
  assert.match(openCode, /Text\('第 ' \+ this\.task\.line\.toString\(\) \+ ' 行'\)/);
});

/* ===========================================================================
 * 14. 日期标签 / 负责人标签
 * ========================================================================= */

test('v2.74 TodoTaskRow 标签：截止日期三态（overdue=danger / today=brand / future=text_secondary）+ @负责人 chip + 写入中', () => {
  assert.match(dueFgCode, /const state: string = todoDueState\(this\.task\.dueDate, this\.today\);/);
  assert.match(dueFgCode, /if \(state === 'overdue'\) \{\s*return \$r\('app\.color\.danger'\);/);
  assert.match(dueFgCode, /if \(state === 'today'\) \{\s*return \$r\('app\.color\.brand'\);/);
  assert.match(dueFgCode, /return \$r\('app\.color\.text_secondary'\);/);
  assert.match(dueBgCode, /if \(state === 'overdue'\) \{\s*return \$r\('app\.color\.danger_bg'\);/);
  assert.match(dueBgCode, /if \(state === 'today'\) \{\s*return \$r\('app\.color\.brand_bg'\);/);
  assert.match(dueBgCode, /return \$r\('app\.color\.bg_secondary'\);/);

  // 空 dueDate 不渲染日期标签（纯函数 future/none 时 label 为 ''）。
  assert.match(openCode, /if \(this\.task\.dueDate\.length > 0\) \{\s*Text\(todoDueLabel\(this\.task\.dueDate, this\.today\)\)/);
  assert.match(openCode, /\.fontColor\(this\.dueFg\(\)\)\s*\.backgroundColor\(this\.dueBg\(\)\)/);
  // 负责人逐个渲染成 '@名字' chip（可换行）。
  assert.match(openCode, /ForEach\(this\.task\.assignees, \(name: string\) => \{\s*Text\('@' \+ name\)/);
  assert.match(openCode, /\.backgroundColor\(\$r\('app\.color\.bg_secondary'\)\)/);
  // 写入中：行内文字 + 复选框 LoadingProgress / brand 边框。
  assert.match(openCode, /if \(this\.busy\) \{\s*Text\('写入中…'\)/);
  assert.match(checkCode, /if \(this\.busy\) \{\s*LoadingProgress\(\)/);
  assert.match(rowBuildCode, /\.backgroundColor\(this\.busy \? \$r\('app\.color\.brand_bg'\) : Color\.Transparent\)/);
});

/* ===========================================================================
 * 15. 首次加载
 * ========================================================================= */

test('v2.74 TodoPage 首次加载：总计显示 … 而不是假 0；骨架 + 正在读取当前库的笔记…；刷新 / 勾选禁用', () => {
  assert.match(pageCode, /private firstLoading\(\): boolean \{\s*return this\.loading && this\.tasks\.length === 0;\s*\}/);
  assert.match(totalTextCode, /if \(this\.firstLoading\(\)\) \{\s*return '…';\s*\}/);
  // 先返回占位再数任务，不显示假 0。
  assert.ok(totalTextCode.indexOf("return '…'") < totalTextCode.indexOf('this.allTaskCount()'), '占位分支必须在计数之前');
  assert.match(pageCode, /private totalSpeech\(\): string \{\s*if \(this\.firstLoading\(\)\) \{\s*return '正在读取未完成数量';\s*\}/);
  assert.match(pageCode, /if \(this\.firstLoading\(\)\) \{\s*return '正在读取这个知识库…';\s*\}/);
  assert.match(listMetaCode, /if \(this\.firstLoading\(\)\) \{\s*return '正在读取…';\s*\}/);
  assert.match(pageCode, /if \(this\.firstLoading\(\)\) \{\s*return '读取中';\s*\}/);

  // 骨架占位 + 明确加载文案。
  assert.match(loadingCode, /LoadingProgress\(\)/);
  assert.match(loadingCode, /Text\('正在读取当前库的笔记…'\)/);
  assert.match(loadingCode, /this\.SkeletonCard\(\)/);
  assert.match(skeletonCode, /\.accessibilityLevel\('no'\)/);
  assert.match(loadingCode, /Text\('正在读取当前库的笔记…'\)[\s\S]*?this\.SkeletonCard\(\)\s*this\.SkeletonCard\(\)/);

  // 加载中刷新禁用（refreshBusy 含 loading），所有勾选锁定（rowLocked 含 loading）。
  assert.match(pageCode, /private refreshBusy\(\): boolean \{\s*return this\.loading \|\| this\.refreshing;\s*\}/);
  assert.match(refreshCode, /\.enabled\(!this\.refreshBusy\(\)\)/);
  assert.match(pageCode, /private rowLocked\(\): boolean \{\s*return this\.busyTaskId\.length > 0 \|\| this\.loading \|\| this\.refreshing \|\| this\.scanFailed;\s*\}/);
  assert.match(checkCode, /\.enabled\(!this\.checkDisabled\(\)\)/);
  assert.match(listAreaCode, /if \(this\.firstLoading\(\)\) \{\s*this\.LoadingState\(\)\s*\}/);
});

/* ===========================================================================
 * 16. 整体失败
 * ========================================================================= */

test('v2.74 TodoPage 整体失败：待办暂时没有读出来 + 原笔记没有被改动 + 重新读取 → onRefresh；不渲染假清单', () => {
  assert.match(pageCode, /private scanError\(\): boolean \{\s*return this\.scanFailed && !this\.loading;\s*\}/);
  assert.match(stateTitleCode, /if \(kind === 'error'\) \{\s*return '待办暂时没有读出来';\s*\}/);
  assert.match(stateDescCode, /if \(kind === 'error'\) \{\s*return '当前库暂时无法读取，原笔记没有被改动。稍后可以重新读取。';\s*\}/);
  assert.match(stateActionLabelCode, /if \(kind === 'error'\) \{\s*return '重新读取';\s*\}/);
  assert.match(stateActionIdCode, /if \(kind === 'error'\) \{\s*return 'todo-retry-scan';\s*\}/);
  assert.match(handleStateActionCode, /if \(kind === 'error'\) \{\s*this\.handleRefresh\(\);\s*return;\s*\}/);
  assert.match(handleStateActionCode, /if \(kind === 'error'\)[\s\S]*?this\.handleRefresh\(\)/);
  // 重新读取走 onRefresh（同一刷新入口，不另造第二套读取路径）。
  assert.match(pageCode, /private handleRefresh\(\): void \{[\s\S]*?this\.onRefresh\(\);/);
  // 整体失败分支在任务数判断之前：读到旧任务也不显示假清单，只给错误态。
  assert.match(listAreaCode, /\} else if \(this\.scanError\(\)\) \{\s*this\.StateCard\('error'\)\s*\} else if \(this\.allTaskCount\(\) === 0\) \{/);
  assert.ok(listAreaCode.indexOf("this.StateCard('error')") < listAreaCode.indexOf('this.DueList()'));
  // Icon 是全局 @Builder（按值实参首帧固化）：图标名 / 颜色随 kind 切换必须走 if/else 分支，不能传 this.。
  assert.doesNotMatch(stateCardCode, /Icon\([^)]*this\./);
  assert.match(stateCardCode, /if \(kind === 'error'\) \{\s*Icon\('close', Space\.s8, \$r\('app\.color\.danger'\)\)/);
  assert.match(stateCardCode, /Icon\('task', Space\.s8, \$r\('app\.color\.cb_warn'\)\)/);
  assert.match(stateCardCode, /Icon\('check', Space\.s8, \$r\('app\.color\.success'\)\)/);
  assert.match(stateCardCode, /Icon\('note', Space\.s8, \$r\('app\.color\.brand'\)\)/);
  assert.match(stateCardCode, /Icon\('search', Space\.s8, \$r\('app\.color\.brand'\)\)/);
  assert.match(stateCardCode, /\.accessibilityLevel\('no'\)/);
  // 整体失败时手机 / 双栏也收起排序与筛选（三种宽度一致）；加载中仍显示控件。
  assert.match(railCardCode, /if \(!this\.scanError\(\)\) \{\s*this\.ControlsWide\(\)/);
  assert.match(mediumBodyCode, /if \(!this\.scanError\(\)\) \{\s*this\.MediumControlsCard\(\)/);
  assert.match(phoneBodyCode, /if \(!this\.scanError\(\)\) \{\s*this\.PhoneControlsCard\(\)/);
});

/* ===========================================================================
 * 17. 部分失败（有任务）
 * ========================================================================= */

test('v2.74 TodoPage 部分失败：还有 N 篇没有读到 + 已先列出其余 X 项 / 这不代表全部 + 重试读取 → onRetryFailed', () => {
  assert.match(pageCode, /private partialFailure\(\): boolean \{\s*return this\.failedCount > 0 && !this\.scanError\(\) && !this\.firstLoading\(\);\s*\}/);
  assert.match(bannersCode, /if \(this\.partialFailure\(\)\) \{\s*TodoBanner\(\{\s*kind: 'warning',/);
  assert.match(bannersCode, /title: '还有 ' \+ this\.failedCount\.toString\(\) \+ ' 篇笔记没有读到'/);
  assert.match(bannersCode, /'已先列出其余笔记里的 ' \+ this\.allTaskCount\(\)\.toString\(\)\s*\+ ' 项待办；这不代表全部。'/);
  assert.match(bannersCode, /actionLabel: '重试读取'/);
  assert.match(bannersCode, /actionId: 'todo-banner-retry'/);
  assert.match(bannersCode, /onAction: \(\): void => \{ this\.handleRetryFailed\(\); \}/);
  assert.match(bannersCode, /bannerId: 'todo-banner-partial'/);
  assert.match(pageCode, /private handleRetryFailed\(\): void \{\s*this\.onRetryFailed\(\);\s*\}/);
  // 部分失败时仍显示已读任务：Banners 在 ListArea 之前，ListArea 不因 failedCount 拦截任务清单。
  assert.ok(mediumBodyCode.indexOf('this.Banners()') < mediumBodyCode.indexOf('this.ListArea()'));
  assert.doesNotMatch(listAreaCode, /failedCount > 0\)\s*\{\s*return/);
  // 警告条重试按钮本身也是可聚焦 48vp 按钮（TodoBanner）。
  assert.match(bannerCode, /\.height\(Size\.touch\)/);
  assert.match(bannerCode, /\.focusable\(true\)/);
  assert.match(bannerCode, /\.id\(this\.actionId\)/);
  assert.match(bannerCode, /\.accessibilityRole\(AccessibilityRoleType\.BUTTON\)/);
  assert.match(bannerCode, /\.onClick\(\(\): void => \{ this\.onAction\(\); \}\)/);
});

/* ===========================================================================
 * 18. 部分失败且没有任何已读任务
 * ========================================================================= */

test('v2.74 TodoPage 部分失败且 0 任务：走「已读的笔记里没有未完成事项」而不是空库 / 无任务', () => {
  const zeroBranch = sliceBetween(listAreaCode, '} else if (this.allTaskCount() === 0) {', '} else if (this.filteredTasks().length === 0) {');
  assert.match(zeroBranch, /if \(this\.failedCount > 0\) \{\s*this\.StateCard\('partial'\)\s*\} else if \(!this\.hasNotes\) \{\s*this\.StateCard\('empty'\)\s*\} else \{\s*this\.StateCard\('done'\)\s*\}/);
  // 无任务空态必须经过 failedCount === 0 的检查（else-if 结构保证）。
  assert.ok(zeroBranch.indexOf('this.failedCount > 0') < zeroBranch.indexOf('!this.hasNotes'), 'failedCount 判断必须在空库分支之前');
  assert.ok(zeroBranch.indexOf('this.failedCount > 0') < zeroBranch.indexOf("this.StateCard('empty')"));
  assert.match(stateTitleCode, /if \(kind === 'partial'\) \{\s*return '已读的笔记里没有未完成事项';\s*\}/);
  assert.match(stateDescCode, /if \(kind === 'partial'\) \{\s*return '还有 ' \+ this\.failedCount\.toString\(\) \+ ' 篇笔记没有读到。重新读取后再看完整清单。';\s*\}/);
  assert.match(stateActionLabelCode, /if \(kind === 'partial'\) \{\s*return '重试读取';\s*\}/);
  assert.match(stateActionIdCode, /if \(kind === 'partial'\) \{\s*return 'todo-retry-failed';\s*\}/);
  assert.match(handleStateActionCode, /if \(kind === 'partial'\) \{\s*this\.handleRetryFailed\(\);\s*return;\s*\}/);
  // 警告条同时仍在（Banners 独立于 ListArea 的空态分支）。
  assert.match(bannersCode, /if \(this\.partialFailure\(\)\)/);
});

/* ===========================================================================
 * 19. 刷新中
 * ========================================================================= */

test('v2.74 TodoPage 刷新中：旧清单保持可读 + 正在刷新，先为你保留刚才的清单 + 刷新 / 勾选禁用', () => {
  assert.match(pageCode, /private refreshingView\(\): boolean \{\s*return this\.refreshing \|\| \(this\.loading && this\.tasks\.length > 0\);\s*\}/);
  assert.match(bannersCode, /if \(this\.refreshingView\(\)\) \{\s*TodoBanner\(\{\s*kind: 'info',\s*title: '正在刷新，先为你保留刚才的清单',\s*message: '已显示的内容仍可查看，完成后会在这里告诉你结果。',\s*bannerId: 'todo-banner-refresh'/);
  // ListArea 不因 refreshing / loading+tasks 绕开列表：有旧任务时仍走 filtered / 排序 / 分组。
  assert.doesNotMatch(listAreaCode, /refreshing|refreshBusy|refreshingView/);
  assert.match(listAreaCode, /if \(this\.firstLoading\(\)\)/);
  assert.match(pageCode, /private firstLoading\(\): boolean \{\s*return this\.loading && this\.tasks\.length === 0;\s*\}/);
  // 刷新按钮与所有勾选在 refreshing 时禁用。
  assert.match(pageCode, /private refreshBusy\(\): boolean \{\s*return this\.loading \|\| this\.refreshing;\s*\}/);
  assert.match(refreshCode, /\.enabled\(!this\.refreshBusy\(\)\)/);
  assert.match(pageCode, /private rowLocked\(\): boolean \{[\s\S]*?this\.refreshing/);
  assert.match(checkCode, /\.enabled\(!this\.checkDisabled\(\)\)/);
  // 刷新中不把提示混成加载态：首载占位与刷新型是两个分支。
  assert.match(pageCode, /private updatedText\(\): string \{[\s\S]*?if \(this\.refreshingView\(\)\) \{\s*return '正在刷新…';\s*\}/);
});

/* ===========================================================================
 * 20. 空库 / 无任务
 * ========================================================================= */

test('v2.74 TodoPage 空库与无任务分开：这个库还没有笔记 / 暂时没有未完成的事 → 返回笔记 onBack', () => {
  assert.match(stateTitleCode, /if \(kind === 'empty'\) \{\s*return '这个库还没有笔记';\s*\}/);
  assert.match(stateTitleCode, /if \(kind === 'done'\) \{\s*return '暂时没有未完成的事';\s*\}/);
  assert.match(stateDescCode, /if \(kind === 'empty'\) \{\s*return '写下第一篇笔记后，散落其中的待办会出现在这里。';\s*\}/);
  assert.match(stateDescCode, /if \(kind === 'done'\) \{\s*return '笔记里的待办都完成了，或者还没有写下新的任务。新的待办写下后，会出现在这里。';\s*\}/);
  assert.match(stateActionLabelCode, /return '返回笔记';/);
  assert.match(stateActionIdCode, /return 'todo-empty-back';/);
  assert.match(handleStateActionCode, /this\.handleBack\(\);/);
  assert.match(pageCode, /private handleBack\(\): void \{\s*this\.onBack\(\);\s*\}/);
  assert.match(actionButtonCode, /\.id\(this\.stateActionId\(kind\)\)/);
  // 有笔记且无任务（failedCount===0）才走 done；空库走 empty。
  assert.match(listAreaCode, /else if \(!this\.hasNotes\) \{\s*this\.StateCard\('empty'\)\s*\} else \{\s*this\.StateCard\('done'\)\s*\}/);
  const doneBranch = sliceBetween(listAreaCode, "this.StateCard('done')", '} else if (this.filteredTasks().length === 0) {');
  assert.match(doneBranch, /this\.StateCard\('done'\)/);
});

/* ===========================================================================
 * 21. 筛选后为空
 * ========================================================================= */

test('v2.74 TodoPage 筛选后为空：没有 @某人 / 没有未标负责人的待办 + 查看全部；总数仍是全库未完成数', () => {
  assert.match(emptyFilterCode, /if \(this\.effectiveAssignee\(\) === TODO_FILTER_NONE\) \{\s*return '没有未标负责人的待办';\s*\}/);
  assert.match(emptyFilterCode, /return '没有 @' \+ this\.effectiveAssignee\(\) \+ ' 的待办';/);
  assert.match(stateDescCode, /return '换一位负责人看看，或查看全部未完成事项。';/);
  assert.match(stateActionLabelCode, /if \(kind === 'filter'\) \{\s*return '查看全部';\s*\}/);
  assert.match(stateActionIdCode, /if \(kind === 'filter'\) \{\s*return 'todo-show-all';\s*\}/);
  assert.match(handleStateActionCode, /if \(kind === 'filter'\) \{\s*this\.handleShowAll\(\);\s*return;\s*\}/);
  assert.match(pageCode, /private handleShowAll\(\): void \{\s*this\.assignee = TODO_FILTER_ALL;\s*\}/);
  // 筛选空态只在有任务但 filtered 为空时触发；总数不跟着变。
  assert.match(listAreaCode, /\} else if \(this\.filteredTasks\(\)\.length === 0\) \{\s*this\.StateCard\('filter'\)\s*\} else if \(this\.sortMode === TODO_SORT_DUE\)/);
  assert.match(pageCode, /return '当前筛选 0 项';/);
  assert.match(pageCode, /private allTaskCount\(\): number \{\s*return this\.tasks\.length;\s*\}/);
  assert.match(totalTextCode, /return this\.allTaskCount\(\)\.toString\(\);/);
  assert.doesNotMatch(totalTextCode, /filteredTasks/, '概览总数必须是全库未完成数，不随筛选变化');
  // 有效筛选归一：刷新后选中负责人消失 → 回落全部，不当成空列表。
  assert.match(pageCode, /return todoNormalizeAssignee\(this\.tasks, this\.assignee\);/);
  assert.match(pageCode, /return todoFilterTasks\(this\.tasks, this\.effectiveAssignee\(\)\);/);
});

/* ===========================================================================
 * 22. 错误 / 成功提示
 * ========================================================================= */

test('v2.74 TodoPage 错误与成功横幅：原样展示上层 errorMessage / noticeMessage，不重复拼前缀（这一条没有改成已完成 / 只改了这一行）', () => {
  assert.match(bannersCode, /if \(this\.errorMessage\.length > 0\) \{\s*TodoBanner\(\{\s*kind: 'error',\s*message: this\.errorMessage,\s*bannerId: 'todo-banner-error'\s*\}\)/);
  assert.match(bannersCode, /if \(this\.noticeMessage\.length > 0\) \{\s*TodoBanner\(\{\s*kind: 'success',\s*message: this\.noticeMessage,\s*bannerId: 'todo-banner-notice'\s*\}\)/);
  // 原样展示：组件代码里不出现这两句固定前缀 / 后缀字面量，避免与上层完整句子重复。
  assert.doesNotMatch(code, /'这一条没有改成已完成/);
  assert.doesNotMatch(code, /'只改了这一行/);
  assert.doesNotMatch(bannersCode, /'这一条没有改成已完成：'\s*\+|'只改了这一行'|已完成「'\s*\+/);
  // 错误 / 成功均带读屏名称（TodoBanner 整条横幅 accessibilityText）。
  assert.match(bannerCode, /\.accessibilityText\(this\.bannerSpeech\(\)\)/);
  assert.match(bannerCode, /private bannerSpeech\(\): string \{\s*if \(this\.title\.length > 0\) \{\s*return this\.title \+ '。' \+ this\.message;\s*\}\s*return this\.message;\s*\}/);
  assert.match(bannersCode, /bannerId: 'todo-banner-error'/);
  assert.match(bannersCode, /bannerId: 'todo-banner-notice'/);
  // 错误用 danger/danger_bg，成功用 success/success_bg；仅靠颜色以外还有图标 / 文案。
  assert.match(bannerCode, /if \(this\.kind === 'error'\) \{\s*return \$r\('app\.color\.danger'\);\s*\}/);
  assert.match(bannerCode, /if \(this\.kind === 'error'\) \{\s*return \$r\('app\.color\.danger_bg'\);\s*\}/);
  assert.match(bannerCode, /if \(this\.kind === 'success'\) \{\s*return \$r\('app\.color\.success'\);\s*\}/);
  assert.match(bannerCode, /if \(this\.kind === 'success'\) \{\s*return \$r\('app\.color\.success_bg'\);\s*\}/);
  // Icon 是全局 @Builder（按值实参首帧固化）：横幅图标按 kind 走 if/else 分支，不能传 this.。
  assert.doesNotMatch(bannerCode, /Icon\([^)]*this\./);
  assert.match(bannerCode, /if \(this\.kind === 'error'\) \{\s*Icon\('close', Space\.s5, \$r\('app\.color\.danger'\)\)/);
  assert.match(bannerCode, /if \(this\.kind === 'success'\) \{\s*Icon\('check', Space\.s5, \$r\('app\.color\.success'\)\)/);
  // 上层文案示例确实带固定语义（Index 负责拼，组件测试不重复断言）。
  const indexSrc = readSourceFile(new URL('../../entry/src/main/ets/pages/Index.ets', import.meta.url));
  assert.match(indexSrc, /这一条没有改成已完成：/);
  assert.match(indexSrc, /只改了这一行/);
  // TodoBanner 整条横幅含 icon 或 title 时不吞读屏：非装饰文案由 Text 提供，icon 装饰层 accessiblityLevel('no')。
  assert.match(bannerCode, /\.accessibilityLevel\('no'\)/);
});

/* ===========================================================================
 * 23. 触控热区 / 可聚焦
 * ========================================================================= */

test('v2.74 TodoPage 触控热区：复选框 / 返回 / 刷新 / 筛选 / 排序 / 空态动作 / 横幅动作均 >=48vp 且可聚焦，无 focusable(false)', () => {
  assert.equal((code.match(/\.focusable\(false\)/g) || []).length, 0, '不得吞焦点');
  const focusableCount = (code.match(/\.focusable\(true\)/g) || []).length;
  assert.ok(focusableCount >= 8, `focusable(true) 数量不足：${focusableCount}`);
  const touchCount = (code.match(/Size\.touch/g) || []).length;
  assert.ok(touchCount >= 10, `Size.touch 使用数量不足：${touchCount}`);

  assert.match(checkCode, /\.width\(Size\.touch\)\s*\.height\(Size\.touch\)/);
  assert.match(headerCode, /\.width\(Size\.touch\)\s*\.height\(Size\.touch\)/);
  assert.match(refreshCode, /\.height\(Size\.touch\)/);
  assert.match(refreshCode, /\.constraintSize\(\{ minWidth: Size\.touch \}\)/);
  assert.match(filterChipCode, /\.height\(Size\.touch\)/);
  assert.match(sortButtonCode, /\.height\(Size\.touch\)/);
  assert.match(actionButtonCode, /\.height\(Size\.touch\)/);
  assert.match(bannerCode, /\.height\(Size\.touch\)/);
  // 手机紧凑行只收 padding，复选框 48vp 不变。
  assert.match(rowCode, /compact \? Space\.s1 : Space\.s2/);
  assert.match(rowCode, /compact \? Space\.s1 : Space\.s3/);
  // 交互控件均有读屏名称。
  for (const [block, name] of [[checkCode, '复选框'], [openCode, '原文按钮'], [sortButtonCode, '排序按钮'],
    [filterChipCode, '负责人芯片'], [refreshCode, '刷新'], [headerCode, '返回'], [actionButtonCode, '空态动作'],
    [bannerCode, '横幅动作']]) {
    assert.match(block, /\.accessibilityText\(/, `${name} 缺 accessibilityText`);
  }
});

/* ===========================================================================
 * 24. 稳定 id
 * ========================================================================= */

test('v2.74 TodoPage 稳定 id：todo-page / back / refresh / sort / filter / check / open / banner / group / list', () => {
  assert.match(buildCode, /\.id\('todo-page'\)/);
  assert.match(headerCode, /\.id\('todo-back'\)/);
  assert.match(refreshCode, /\.id\('todo-refresh'\)/);
  assert.match(sortButtonCode, /'todo-sort-due' : 'todo-sort-note'/);
  assert.match(checkCode, /\.id\('todo-check-' \+ this\.task\.id\)/);
  assert.match(openCode, /\.id\('todo-open-' \+ this\.task\.id\)/);
  assert.match(filterChipCode, /\.id\('todo-filter-' \+ option\.value\)/);
  assert.match(pageCode, /\.id\('todo-sort-note'\)|'todo-sort-note'/);
  assert.match(pageCode, /\.id\('todo-sort-due'\)|'todo-sort-due'/);
  for (const id of ['todo-banner-refresh', 'todo-banner-partial', 'todo-banner-error', 'todo-banner-notice',
    'todo-banner-retry', 'todo-retry-scan', 'todo-retry-failed', 'todo-show-all', 'todo-empty-back',
    'todo-note-list', 'todo-due-list', 'todo-group-', 'todo-row-']) {
    assert.ok(code.includes(id), `缺少稳定 id：${id}`);
  }
});

/* ===========================================================================
 * 25. 设计真源对齐
 * ========================================================================= */

test('v2.74 设计 / 原型关键文案与状态在组件中有落点（加载、刷新、部分失败、整体失败、空库、无任务、筛选空、写回边界）', () => {
  // 设计稿与原型都要求的文案 / 状态。
  for (const phrase of ['待办暂时没有读出来', '正在刷新，先为你保留刚才的清单', '已先列出其余笔记里的 ',
    '这不代表全部', '这个库还没有笔记', '暂时没有未完成的事', '已读的笔记里没有未完成事项',
    '只改勾选的那一行，其余原文不动。']) {
    assert.ok(prototype.includes(phrase), `原型缺少状态文案：${phrase}`);
    assert.ok(code.includes(phrase), `TodoPage 缺少状态文案：${phrase}`);
  }
  for (const phrase of ['这个库还没有笔记', '暂时没有未完成的事', '只改勾选的那一行，其余原文不动。']) {
    assert.ok(design.includes(phrase), `设计稿缺少约定：${phrase}`);
  }
  for (const phrase of ['按笔记', '按截止日期', '负责人', '全部', '未标负责人']) {
    assert.ok(prototype.includes(phrase), `原型缺少控件事项：${phrase}`);
  }
  // 设计稿 §3 三档宽度、§5 状态表与 §4 任务行语义都存在（防止文档被删后测试失去真源）。
  assert.match(design, /宽屏 \/ 三栏/);
  assert.match(design, /双栏/);
  assert.match(design, /手机 \/ 单屏/);
  assert.match(design, /部分失败且已读笔记里也没有任务时/);
  assert.match(design, /任务原文与次要信息/);
  // 组件 sm 的默认标题 / 控件文案落点。
  for (const phrase of ['全库待办', '按笔记', '按截止日期', '负责人', '未完成事项', '当前库里散落在笔记中的未完成事项']) {
    assert.ok(code.includes(phrase), `TodoPage 缺少基础文案：${phrase}`);
  }
});
