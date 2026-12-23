import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readSourceFile } from './lib/source.mjs';

const parent = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPropertyPanel.ets', import.meta.url));
const child = readSourceFile(new URL(
  '../../entry/src/main/ets/components/BlockPanelFrontmatter.ets', import.meta.url));

function count(source, text) {
  return source.split(text).length - 1;
}

function method(source, signature) {
  const start = source.indexOf(signature);
  assert.ok(start >= 0, `找不到方法：${signature}`);
  return source.slice(start, source.indexOf('\n  }', start) + 4);
}

test('94.1 子组件只收三项 @Prop，拥有且仅拥有添加表单草稿', () => {
  assert.match(child, /export struct BlockPanelFrontmatter\s*\{/);
  assert.match(child, /@Prop entries: FrontmatterPropertyModel\[\] = \[\];/);
  assert.match(child, /@Prop message: string = '';/);
  assert.match(child, /@Prop @Watch\('onResetTokenChange'\) resetToken: number = 0;/);
  for (const name of ['onDraftChange', 'onCommitText', 'onSaveProperty', 'onOpenDate', 'onOpenSource']) {
    assert.match(child, new RegExp(`^  ${name}: \\(`, 'm'), `缺回调 ${name}`);
  }
  assert.equal((child.match(/^\s*@Prop\b/gm) || []).length, 3);
  assert.equal((child.match(/^\s*@State\b/gm) || []).length, 3);
  assert.match(child, /@State private adding: boolean = false;/);
  assert.match(child, /@State private newKey: string = '';/);
  assert.match(child, /@State private newValue: string = '';/);
  assert.equal(count(child, '@State'), 3);
});

test('94.1 子组件无共享状态通道、存储引用或写回入口', () => {
  assert.doesNotMatch(child, /@Link\b|@Provide\b|@Consume\b|@ObjectLink\b/);
  assert.doesNotMatch(child, /saveBlockPanelFrontmatterProperty|replaceBlockPanelInlineSource/);
  assert.doesNotMatch(child, /EditorBridge|PreviewBridge|\bVaultRegistry\b|\bMarkdownComplexBlockEdit\./);
  assert.doesNotMatch(child, /blockPanelFrontmatterEntries|blockPanelFrontmatterRaw/);
  assert.match(child, /import \{ BlockPanelText \} from '\.\.\/model\/BlockPanelText';/);
  assert.match(child, /BlockPanelText\.frontmatterKindLabel\(entry\)/);
});

test('94.2 父组件移除 frontmatter 旧 UI 与添加草稿状态，保留真源和唯一写回链', () => {
  for (const builder of ['BlockPanelFrontmatterPanel', 'BlockPanelFrontmatterSourceRow',
    'BlockPanelFrontmatterRow', 'BlockPanelFrontmatterAddForm', 'BlockPanelFrontmatterRemoveButton']) {
    assert.doesNotMatch(parent, new RegExp(`\\b${builder}\\s*\\(`), `父组件仍有旧 builder ${builder}`);
  }
  assert.doesNotMatch(parent, /blockPanelFrontmatter(?:NewKey|NewValue|Adding)\b/);
  assert.equal(count(parent, 'BlockPanelFrontmatter({'), 1);
  assert.match(parent, /@State blockPanelFrontmatterResetToken: number = 0;/);
  assert.equal(count(parent, 'this.blockPanelFrontmatterResetToken += 1;'), 2);
  for (const state of ['Ready', 'Entries', 'Message', 'Saving']) {
    assert.match(parent, new RegExp(`@State blockPanelFrontmatter${state}\\b`));
  }
  assert.match(parent, /private blockPanelFrontmatterRaw: string = '';/);
  assert.match(parent, /private blockPanelFrontmatterModel: FrontmatterSourceModel \| null = null;/);
  assert.match(parent, /private blockPanelFrontmatterSaveTail: Promise<void> = Promise\.resolve\(\);/);
  assert.match(parent, /private saveBlockPanelFrontmatterProperty\(/);
  assert.match(parent, /private async applyBlockPanelFrontmatterProperty\(/);
});

test('94.2 父组件把属性、日期、源码与保存回调接回原方法', () => {
  const wiring = parent.slice(parent.indexOf('BlockPanelFrontmatter({'),
    parent.indexOf('\n                })', parent.indexOf('BlockPanelFrontmatter({')));
  assert.match(wiring, /entries: this\.blockPanelFrontmatterEntries/);
  assert.match(wiring, /message: this\.blockPanelFrontmatterMessage/);
  assert.match(wiring, /resetToken: this\.blockPanelFrontmatterResetToken/);
  assert.match(wiring, /this\.updateBlockPanelFrontmatterDraft\(key, value\)/);
  assert.match(wiring, /this\.commitBlockPanelFrontmatterText\(key\)/);
  assert.match(wiring, /void this\.saveBlockPanelFrontmatterProperty\(action, key, value\)/);
  assert.match(wiring, /this\.openBlockPanelFrontmatterDate\(key, value\)/);
  assert.match(wiring, /void this\.openBlockSourceDrawer\(\)/);
  assert.equal(count(wiring, 'void this.saveBlockPanelFrontmatterProperty('), 1);
});

test('94.2/94.3 文本草稿即时上抛，失焦与提交都读父组件当前草稿再保存', () => {
  const draft = method(parent, '  private updateBlockPanelFrontmatterDraft(');
  assert.match(draft, /entry\.text = value;/);
  assert.match(draft, /this\.blockPanelFrontmatterEntries = entries;/);
  const commit = method(parent, '  private commitBlockPanelFrontmatterText(');
  assert.match(commit, /for \(const entry of this\.blockPanelFrontmatterEntries\)/);
  assert.match(commit, /value = entry\.text;/);
  assert.match(commit, /if \(found\) \{\s*void this\.saveBlockPanelFrontmatterProperty\('set', key, value\);/);
  assert.doesNotMatch(commit, /entry\.text\);\s*$/m);
  assert.equal(count(child, 'this.onCommitText(entry.key);'), 2);
  assert.match(child, /\.onChange\(\(value: string\): void => \{\s*this\.onDraftChange\(entry\.key, value\);/);
  assert.doesNotMatch(child, /saveBlockPanelFrontmatterProperty/);
});

test('94.3 UI 文案、分支、可访问性与 token 保持', () => {
  for (const copy of ['还没有属性', '从下面添加第一个属性', '添加属性', '保留原值', '选择日期',
    '以源码编辑此块', '只显示这一块的 Markdown，保存后只替换这一块',
    '只重写你改动过的属性；其他行（含嵌套结构和注释）逐字保留。', '名称', '值', '取消', '添加',
    '值写成「a、b」会保存为列表']) {
    assert.ok(child.includes(copy), `子组件缺文案：${copy}`);
  }
  for (const a11y of ['添加属性', '新属性名称', '新属性值', '以源码编辑此块']) {
    assert.match(child, new RegExp(`\\.accessibilityText\\('${a11y}'\\)`));
  }
  assert.match(child, /accessibilityText\(`\$\{entry\.key\} \$\{entry\.kind === 'list' \? '列表' : '文本'\}`\)/);
  assert.match(child, /accessibilityText\(`移除属性 \$\{entry\.key\}`\)/);
  assert.match(child, /accessibilityText\(`日期 \$\{entry\.text\}，点按选择`\)/);
  assert.match(child, /\.accessibilityText\(`\$\{entry\.key\} \$\{entry\.text === 'true' \? '开启' : '关闭'\}`\)/);
  assert.match(child, /Toggle\(\{ type: ToggleType\.Switch, isOn: entry\.text === 'true' \}\)/);
  assert.match(child, /if \(entry\.kind !== 'complex'\) \{\s*this\.RemoveButton\(entry\)/);
  assert.match(child, /if \(this\.entries\.length === 0\)/);
  assert.match(child, /this\.onOpenDate\(entry\.key, entry\.text\);/);
  assert.match(child, /this\.onSaveProperty\('remove', entry\.key, ''\);/);
  assert.match(child, /this\.onSaveProperty\('add', this\.newKey, this\.newValue\);/);
  assert.match(child, /this\.onSaveProperty\('set', entry\.key, checked \? 'true' : 'false'\);/);
  assert.match(child, /FontSize\.caption \* 1\.6/);
  assert.match(child, /Size\.hsRowMinH \+ Space\.s2/);
  assert.match(child, /\.backgroundColor\(\$r\('app\.color\.bg_paper'\)\)/);
  assert.match(child, /Radius\.menu/);
  assert.match(child, /\.width\(Space\.s10\)\s*\.height\(Size\.touch\)\s*\.padding\(0\)/);
});

test('94.3 重置令牌：新开面板与成功添加各触发一次，子组件清空三项草稿', () => {
  const reset = method(child, '  private onResetTokenChange(): void {');
  assert.match(reset, /this\.clearDraft\(\);/);
  const clear = method(child, '  private clearDraft(): void {');
  assert.match(clear, /this\.adding = false;/);
  assert.match(clear, /this\.newKey = '';/);
  assert.match(clear, /this\.newValue = '';/);
  assert.equal(count(child, 'this.clearDraft();'), 2);
  const open = method(parent, '  private applyOpenPush(');
  assert.match(open, /this\.blockPanelFrontmatterEntries = \[\];/);
  assert.match(open, /this\.blockPanelFrontmatterResetToken \+= 1;/);
  assert.ok(open.indexOf('this.blockPanelFrontmatterResetToken += 1;') <
    open.indexOf('this.blockPanelFrontmatterSaveTail = Promise.resolve();'));
  const apply = method(parent, '  private async applyBlockPanelFrontmatterProperty(');
  assert.ok(apply.indexOf("if (action === 'add')") >= 0);
  assert.match(apply, /if \(action === 'add'\) \{\s*this\.blockPanelFrontmatterResetToken \+= 1;\s*\}/);
});
