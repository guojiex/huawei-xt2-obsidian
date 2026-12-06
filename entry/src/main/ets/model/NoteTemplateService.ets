/**
 * NoteTemplateService.ets —— 模板与今日笔记（v1.59）
 *
 * 两件事（需求文档 v1.59 §1）：
 *  1. 新建笔记可选模板：内置「空白 / 日记 / 会议记录 / 读书笔记」，并读取库内
 *     `模板/` 文件夹（仅一级）下的 `.md` 作为自定义模板，与 Obsidian 核心插件
 *     「模板」目录约定兼容；
 *  2. 今日笔记：文件栏日历按钮一键打开 `日记/YYYY-MM-DD.md`，不存在时用日记模板创建。
 *
 * 设计边界（v1.59 §4）：不做日历视图 / 月浏览 / 设置项 / 模板脚本 / 另存为模板。
 *
 * 纯逻辑与 IO 的分界：
 *  - 变量替换、日期键、预览切片、模板数据结构是**纯函数**，不碰文件系统，
 *    可在 Node（esbuild + vm）单测里直接跑；
 *  - 库内模板发现 / 今日笔记落盘走 `VaultRegistry.accessFor()` 拿到的 VaultAccess，
 *    上层不按 rootKind 分叉（硬约束 14），沙箱与外部库同一条路径。
 *
 * 隐私红线（硬约束 16）：模板正文、笔记标题、库内路径一律不进埋点、不打日志。
 */
import { VaultRegistry } from './VaultRegistry';
import { VaultAccess, VaultDirChild, isVaultNoteName } from './VaultAccess';

/** 模板来源：内置固定 4 个，或库内 `模板/` 自定义。 */
export type NoteTemplateKind = 'builtin' | 'custom';

/** 模板描述。id 内置用固定字面量，自定义用库内相对路径保证唯一。 */
export interface NoteTemplate {
  id: string;
  name: string;
  /** 模板正文（自定义模板在打开对话框时一次性读入；空白模板为空串）。 */
  text: string;
  kind: NoteTemplateKind;
}

/** 今日笔记解析结果：目标路径 + 该用的模板正文（自定义 `模板/日记.md` 优先）。 */
export interface DailyNotePlan {
  /** 库内相对路径，固定 `日记/YYYY-MM-DD.md`。 */
  relPath: string;
  /** 日期键 `YYYY-MM-DD`（同时是文件名 stem 与 {{date}} 值）。 */
  dateKey: string;
  /** 创建时写入的正文（已替换变量；已存在的笔记不会被重写）。 */
  content: string;
  /** 实际使用的模板显示名（toast 文案用）。 */
  templateName: string;
}

export class NoteTemplateService {
  /** 库内自定义模板目录名（与 Obsidian 核心插件「模板」目录约定兼容）。 */
  static readonly TEMPLATE_DIR: string = '模板';
  /** 今日笔记固定文件夹（v1.59 59.5，首期不提供修改入口）。 */
  static readonly DAILY_DIR: string = '日记';
  /** 今日笔记默认模板文件名（库内存在则优先于内置日记模板）。 */
  static readonly DAILY_TEMPLATE_FILE: string = '日记.md';
  /** 预览只显示替换变量后的前 4 个非空行（v1.59 59.1）。 */
  static readonly PREVIEW_MAX_LINES: number = 4;
  private static readonly WEEKDAYS: string[] =
    ['日', '一', '二', '三', '四', '五', '六'];

  /**
   * 内置 4 个模板（正文与 v2 原型 NOTE_TEMPLATES 逐字一致，需求文档 59.2）。
   * 列表项刻意避免空 `- `（简单模式会触发「请在专业模式编辑」），用占位文字代替。
   */
  static builtinTemplates(): NoteTemplate[] {
    const templates: NoteTemplate[] = [];
    templates.push({
      id: 'blank',
      name: '空白',
      text: '',
      kind: 'builtin'
    });
    templates.push({
      id: 'daily',
      name: '日记',
      text: '# {{date}} {{weekday}}\n\n## 今天做了什么\n\n\n## 想法与记录\n\n\n## 明天\n\n- [ ] 明天最重要的一件事',
      kind: 'builtin'
    });
    templates.push({
      id: 'meeting',
      name: '会议记录',
      text: '# {{title}}\n\n- 时间：{{date}} {{time}}\n- 参与人：\n\n## 议题\n\n## 结论\n\n## 待办\n\n- [ ] 待办事项（负责人）',
      kind: 'builtin'
    });
    templates.push({
      id: 'reading',
      name: '读书笔记',
      text: '---\ntitle: {{title}}\n作者: \n读完: {{date}}\n---\n\n## 摘录\n\n> 摘录原文\n\n## 我的想法\n\n',
      kind: 'builtin'
    });
    return templates;
  }

  /** 两位补零。 */
  private static pad2(value: number): string {
    return value < 10 ? '0' + value.toString() : value.toString();
  }

  /** 本地时区日期键 `YYYY-MM-DD`（文件名与 {{date}} 共用）。 */
  static dateKey(date: Date): string {
    return date.getFullYear().toString() + '-' +
      NoteTemplateService.pad2(date.getMonth() + 1) + '-' +
      NoteTemplateService.pad2(date.getDate());
  }

  /** 本地时间 `HH:mm`（{{time}}）。 */
  static timeLabel(date: Date): string {
    return NoteTemplateService.pad2(date.getHours()) + ':' +
      NoteTemplateService.pad2(date.getMinutes());
  }

  /** `星期X`（{{weekday}}，周日 getDay()=0 → 星期日）。 */
  static weekdayLabel(date: Date): string {
    return '星期' + NoteTemplateService.WEEKDAYS[date.getDay()];
  }

  /**
   * 变量替换（v1.59 59.2）：
   * {{title}} 笔记名、{{date}} YYYY-MM-DD、{{time}} HH:mm、{{weekday}} 星期X，
   * 按创建时刻的本地时间替换；**未知变量原样保留**（只替换这四个已知 token）。
   */
  static fillTemplate(text: string, title: string, date: Date = new Date()): string {
    return text
      .replace(/\{\{title\}\}/g, title)
      .replace(/\{\{date\}\}/g, NoteTemplateService.dateKey(date))
      .replace(/\{\{time\}\}/g, NoteTemplateService.timeLabel(date))
      .replace(/\{\{weekday\}\}/g, NoteTemplateService.weekdayLabel(date));
  }

  /**
   * 预览文本：替换变量后的前 4 个非空行；空白模板给固定提示（59.1）。
   * title 为空时原型用「未命名」占位，保证预览里 {{title}} 有可视结果。
   */
  static previewOf(text: string, title: string, date: Date = new Date()): string {
    if (text.length === 0) {
      return '不使用模板，从空白开始';
    }
    const filled: string = NoteTemplateService.fillTemplate(
      text, title.trim().length > 0 ? title.trim() : '未命名', date);
    const nonEmpty: string[] = [];
    const lines: string[] = filled.split('\n');
    for (let i = 0; i < lines.length && nonEmpty.length < NoteTemplateService.PREVIEW_MAX_LINES; i++) {
      if (lines[i].trim().length > 0) {
        nonEmpty.push(lines[i]);
      }
    }
    return nonEmpty.join('\n');
  }

  /** 去掉笔记后缀，作为自定义模板芯片名（`周报.md` → `周报`）。 */
  private static templateDisplayName(fileName: string): string {
    const lower: string = fileName.toLowerCase();
    if (lower.endsWith('.markdown')) {
      return fileName.substring(0, fileName.length - '.markdown'.length);
    }
    if (lower.endsWith('.md')) {
      return fileName.substring(0, fileName.length - '.md'.length);
    }
    return fileName;
  }

  /**
   * 库内自定义模板发现（59.3）：读当前库 `模板/` 文件夹（仅一级）下的笔记文件，
   * 以去后缀文件名作为芯片名，排在内置模板之后。
   * - 目录不存在 / 列举失败：返回空数组，**不自动创建**该文件夹；
   * - 与内置重名时两者都显示，自定义名加「（库内）」后缀（去重由调用方按 name 判定）。
   * 读取统一走 VaultAccess（硬约束 14），不按 rootKind 分叉。
   */
  static customTemplates(registry: VaultRegistry, vaultId: string): NoteTemplate[] {
    const access: VaultAccess = registry.accessFor(vaultId);
    const dirRel: string = NoteTemplateService.TEMPLATE_DIR;
    if (!access.exists(dirRel)) {
      return [];
    }
    let children: VaultDirChild[] = [];
    try {
      children = access.listDir(dirRel);
    } catch (_error) {
      // 列举失败按「无自定义模板」降级，不拖崩新建对话框（与快照列不到当空目录同策略）。
      return [];
    }
    const builtinNames: Set<string> = new Set<string>();
    const builtins: NoteTemplate[] = NoteTemplateService.builtinTemplates();
    for (let i = 0; i < builtins.length; i++) {
      builtinNames.add(builtins[i].name);
    }
    const out: NoteTemplate[] = [];
    for (let i = 0; i < children.length; i++) {
      const child: VaultDirChild = children[i];
      if (child.isDir || !isVaultNoteName(child.name)) {
        continue;
      }
      const relPath: string = dirRel + '/' + child.name;
      let text: string;
      try {
        text = access.readText(relPath);
      } catch (_error) {
        // 单个模板读失败跳过这一篇，其余模板照常可用。
        continue;
      }
      const baseName: string = NoteTemplateService.templateDisplayName(child.name);
      const duplicated: boolean = builtinNames.has(baseName);
      out.push({
        id: 'custom:' + relPath,
        name: duplicated ? baseName + '（库内）' : baseName,
        text: text,
        kind: 'custom'
      });
    }
    return out;
  }

  /** 内置 + 库内自定义的完整模板列表（内置在前，顺序与 59.3 一致）。 */
  static allTemplates(registry: VaultRegistry, vaultId: string): NoteTemplate[] {
    const out: NoteTemplate[] = NoteTemplateService.builtinTemplates();
    const customs: NoteTemplate[] = NoteTemplateService.customTemplates(registry, vaultId);
    for (let i = 0; i < customs.length; i++) {
      out.push(customs[i]);
    }
    return out;
  }

  /**
   * 今日笔记落盘计划（59.4 / 59.5）：
   * 固定 `日记/YYYY-MM-DD.md`；模板优先库内 `模板/日记.md`，否则内置「日记」。
   * 纯计算，不写文件 —— 幂等判定与原子写入在 openDailyNote。
   */
  static planDailyNote(registry: VaultRegistry, vaultId: string,
    date: Date = new Date()): DailyNotePlan {
    const dateKey: string = NoteTemplateService.dateKey(date);
    const relPath: string = NoteTemplateService.DAILY_DIR + '/' + dateKey + '.md';
    const customDailyRel: string =
      NoteTemplateService.TEMPLATE_DIR + '/' + NoteTemplateService.DAILY_TEMPLATE_FILE;
    let templateText: string;
    let templateName: string;
    const access: VaultAccess = registry.accessFor(vaultId);
    if (access.exists(customDailyRel)) {
      // 库内自定义日记模板读失败时回落内置，避免按钮因一篇坏模板整体不可用。
      try {
        templateText = access.readText(customDailyRel);
        templateName = '日记（库内）';
      } catch (_error) {
        templateText = NoteTemplateService.builtinDailyText();
        templateName = '日记';
      }
    } else {
      templateText = NoteTemplateService.builtinDailyText();
      templateName = '日记';
    }
    const content: string = NoteTemplateService.fillTemplate(templateText, dateKey, date);
    return { relPath: relPath, dateKey: dateKey, content: content, templateName: templateName };
  }

  /** 内置「日记」模板正文（今日笔记与内置芯片共用同一份字面量）。 */
  static builtinDailyText(): string {
    const builtins: NoteTemplate[] = NoteTemplateService.builtinTemplates();
    for (let i = 0; i < builtins.length; i++) {
      if (builtins[i].id === 'daily') {
        return builtins[i].text;
      }
    }
    return '';
  }
}
