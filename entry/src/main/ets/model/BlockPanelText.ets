/**
 * BlockPanelText.ets —— 块属性面板的纯文本 / 选项推导（2026-12-23 重构设计阶段一）。
 *
 * 从 components/BlockPropertyPanel.ets 外移的零状态逻辑：标签映射、日期校验与格式化、
 * 下拉选项、双链解析提示、图片宽度与列表类型选项、列表项定位等。
 * 组件保留同名薄委托，把当前状态作为入参传入并渲染；本类不依赖 @State / @Builder /
 * @kit，可在 node vm 中直接单测。视觉（颜色 / 尺寸 / 圆角）不在这里生成，仍在组件里走 token。
 */
import { CalloutSourceModel, FrontmatterPropertyModel, ListItemSourceModel, ListSourceModel,
  MarkdownComplexBlockEdit } from './MarkdownComplexBlockEdit';
import { WikiLinkParser } from './WikiLinkParser';
import { NoteShareService } from './NoteShareService';
import { noteDisplayNameOfPath } from '../common/NoteDisplayName';
import { MarkdownImageParts } from './MarkdownInlineParser';
import { PreviewBlockAnchor, PreviewBlockInlineItem } from '../components/PreviewWebView';

/** 列表类型分段控件选项。 */
export interface ListKindOption {
  kind: string;
  label: string;
}

export class BlockPanelText {
  /** 代码块语言标签：空语言显示「纯文本」。 */
  static codeLanguageLabel(language: string): string {
    return language.length > 0 ? language : '纯文本';
  }

  /** 内联项标签：按同类型前序项序号编号（链接 1 / 图片 1 …）。 */
  static inlineItemLabel(items: PreviewBlockInlineItem[], item: PreviewBlockInlineItem): string {
    let ordinal: number = 0;
    for (const candidate of items) {
      if (candidate.type === item.type) {
        ordinal++;
      }
      if (candidate.index === item.index) {
        break;
      }
    }
    let label: string = '链接';
    if (item.type === 'image') {
      label = '图片';
    } else if (item.type === 'inlinecode') {
      label = '行内代码';
    } else if (item.type === 'mathInline') {
      label = '行内公式';
    } else if (item.type === 'wikilink') {
      label = '双链';
    }
    return `${label} ${ordinal}`;
  }

  static frontmatterKindLabel(entry: FrontmatterPropertyModel): string {
    if (entry.key === 'tags') {
      return '标签';
    }
    if (entry.key === 'aliases') {
      return '别名';
    }
    if (entry.kind === 'list') {
      return '列表';
    }
    if (entry.kind === 'bool') {
      return '开关';
    }
    if (entry.kind === 'date') {
      return '日期';
    }
    if (entry.kind === 'complex') {
      return '嵌套';
    }
    return '文本';
  }

  static frontmatterDateSelectable(value: string): boolean {
    const parts: RegExpExecArray | null = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
    if (parts === null) {
      return false;
    }
    const date: number = Number(parts[1]) * 10000 + Number(parts[2]) * 100 + Number(parts[3]);
    return date >= 19000131 && date <= 21001231;
  }

  static frontmatterDateFromValue(value: string): Date {
    const parts: RegExpExecArray | null = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
    if (parts === null) {
      return new Date();
    }
    return new Date(Number(parts[1]), Number(parts[2]) - 1, Number(parts[3]));
  }

  static frontmatterDateText(value: Date): string {
    const year: string = String(value.getFullYear());
    const month: string = String(value.getMonth() + 1).padStart(2, '0');
    const day: string = String(value.getDate()).padStart(2, '0');
    return `${year}-${month}-${day}`;
  }

  static calloutTypeOptions(model: CalloutSourceModel | null): SelectOption[] {
    const options: SelectOption[] = [];
    const types: string[] = MarkdownComplexBlockEdit.calloutTypes();
    const labels: string[] = MarkdownComplexBlockEdit.calloutLabels();
    if (model !== null && !types.includes(model.type)) {
      options.push({ value: `保留：${model.type}` });
    }
    for (let index: number = 0; index < types.length; index++) {
      options.push({ value: labels[index] });
    }
    return options;
  }

  static calloutTypeIndex(model: CalloutSourceModel | null): number {
    if (model === null) {
      return -1;
    }
    const types: string[] = MarkdownComplexBlockEdit.calloutTypes();
    const index: number = types.indexOf(model.type);
    return index < 0 ? 0 : index + (types.includes(model.type) ? 0 : 1);
  }

  static calloutTypeValue(model: CalloutSourceModel | null): string {
    const options: SelectOption[] = BlockPanelText.calloutTypeOptions(model);
    const index: number = BlockPanelText.calloutTypeIndex(model);
    return index >= 0 && index < options.length ? options[index].value as string : '';
  }

  static calloutFoldOptions(): SelectOption[] {
    return [{ value: '不折叠' }, { value: '默认展开' }, { value: '默认收起' }];
  }

  static calloutFoldValue(fold: string): string {
    const options: SelectOption[] = BlockPanelText.calloutFoldOptions();
    return options[BlockPanelText.calloutFoldIndex(fold)].value as string;
  }

  static calloutFoldIndex(fold: string): number {
    if (fold === '+') {
      return 1;
    }
    return fold === '-' ? 2 : 0;
  }

  static wikiResolutionMessage(target: string, status: string): string {
    if (status === 'resolved') {
      return '';
    }
    if (status === 'missing') {
      return '目标笔记还没有创建；仍可修改显示文字或重新选择目标笔记。';
    }
    if (target.indexOf('#') >= 0) {
      return '标题锚点暂不支持跳转；可改显示文字或重新选择目标笔记。';
    }
    return '目标不唯一或路径无效，请重新选择目标。';
  }

  static wikiSelectOptions(files: string[]): SelectOption[] {
    const options: SelectOption[] = [];
    for (const path of files) {
      options.push({ value: WikiLinkParser.pathToTarget(path) });
    }
    return options;
  }

  static wikiSelectedIndex(resolutionStatus: string, resolutionPath: string,
    files: string[]): number {
    if (resolutionStatus !== 'resolved') {
      return -1;
    }
    const target: string = WikiLinkParser.pathToTarget(resolutionPath);
    const options: SelectOption[] = BlockPanelText.wikiSelectOptions(files);
    for (let i: number = 0; i < options.length; i++) {
      if (options[i].value === target) {
        return i;
      }
    }
    return -1;
  }

  static wikiSelectValue(ready: boolean, resolutionStatus: string, resolutionPath: string,
    target: string): string {
    if (!ready) {
      return '正在读取双链…';
    }
    if (resolutionStatus === 'resolved') {
      return WikiLinkParser.pathToTarget(resolutionPath);
    }
    if (target.length === 0) {
      return '重新选择目标';
    }
    if (resolutionStatus === 'missing') {
      return `${target}（未创建）`;
    }
    if (target.indexOf('#') >= 0) {
      return `${target}（暂不支持标题锚点）`;
    }
    return `${target}（无法解析）`;
  }

  static wikiDisplayText(alias: string, target: string): string {
    if (alias.length > 0) {
      return alias;
    }
    return noteDisplayNameOfPath(target);
  }

  static imageRemote(parts: MarkdownImageParts | null): boolean {
    return parts !== null && NoteShareService.isRemoteImage(parts.destination);
  }

  static imageWidthOptions(): SelectOption[] {
    return [
      { value: '原始' },
      { value: '小 · 240 px' },
      { value: '中 · 360 px' },
      { value: '大 · 480 px' }
    ];
  }

  static imageWidthIndex(width: string): number {
    switch (width) {
      case '':
        return 0;
      case '240':
        return 1;
      case '360':
        return 2;
      case '480':
        return 3;
      default:
        return -1;
    }
  }

  static imageWidthValue(width: string): string {
    if (width.length === 0) {
      return '原始';
    }
    const selected: number = BlockPanelText.imageWidthIndex(width);
    if (selected >= 0) {
      return BlockPanelText.imageWidthOptions()[selected].value as string;
    }
    return '当前 ' + width + ' px';
  }

  static imageWidthForIndex(index: number): string {
    switch (index) {
      case 0:
        return '';
      case 1:
        return '240';
      case 2:
        return '360';
      case 3:
        return '480';
      default:
        return '';
    }
  }

  static listItemMarkerLength(item: ListItemSourceModel): number {
    // 这里的空格是 Markdown 标记内的语法字符（"- " / "1. " / "- [ ] "），不是 UI 间距。
    const syntaxSpace: number = 1;
    if (item.kind === 'task') {
      return item.bullet.length + syntaxSpace + `[${item.taskChecked ? 'x' : ' '}]`.length + syntaxSpace;
    }
    if (item.kind === 'ordered') {
      return item.orderedMarker.length + syntaxSpace;
    }
    return item.bullet.length + syntaxSpace;
  }

  /** 内联项芯片按其全文档绝对偏移落在哪个列表项（块内累计偏移）上。 */
  static listItemIndexOfInlineItem(anchor: PreviewBlockAnchor | null,
    model: ListSourceModel | null, item: PreviewBlockInlineItem): number {
    if (anchor === null || model === null) {
      return -1;
    }
    const blockOffset: number = item.from - anchor.from;
    let cursor: number = 0;
    for (let index: number = 0; index < model.items.length; index++) {
      const listItem: ListItemSourceModel = model.items[index];
      const markerLength: number = BlockPanelText.listItemMarkerLength(listItem);
      const lineLength: number = listItem.indent.length + markerLength + listItem.body.length +
        listItem.ending.length;
      if (blockOffset >= cursor && blockOffset < cursor + lineLength) {
        return index;
      }
      cursor += lineLength;
    }
    return -1;
  }

  static listKindOptions(): ListKindOption[] {
    return [
      { kind: 'list', label: '无序' },
      { kind: 'ordered', label: '有序' },
      { kind: 'task', label: '任务' }
    ];
  }

  static sourceActionLabel(anchor: PreviewBlockAnchor | null): string {
    if (anchor !== null && anchor.type === 'paragraph') {
      return anchor.inlineIndex < 0 ? '以源码编辑这一段' : '以源码编辑这一项';
    }
    return '以源码编辑此块';
  }

  static sourceDescription(anchor: PreviewBlockAnchor | null): string {
    if (anchor !== null && anchor.type === 'paragraph') {
      return anchor.inlineIndex < 0
        ? '只显示这一段的 Markdown，保存后只替换这一段'
        : '只显示这一项的 Markdown，保存后只替换这一项';
    }
    return '只显示这一块的 Markdown，保存后只替换这一块';
  }

  static actionLabel(anchor: PreviewBlockAnchor | null, wikiReady: boolean,
    wikiResolutionStatus: string): string {
    if (anchor === null) {
      return '';
    }
    switch (anchor.tapType) {
      case 'image':
        return '查看大图';
      case 'link':
        return '打开链接';
      case 'wikilink':
        return wikiReady && wikiResolutionStatus === 'resolved'
          ? '打开目标笔记' : '';
      case 'inlinecode':
        return '转为纯文本';
      default:
        return '';
    }
  }
}
