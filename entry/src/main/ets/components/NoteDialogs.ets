/**
 * NoteDialogs.ets —— 笔记级对话框（v0.2 起：先有「新建笔记」）
 *
 * 与 VaultDialogs 的分工：那边管库的新建/改名/删除，这边管库里笔记文件的操作。
 * v0.2 §3.5 已交付 token，故本文件的样式**直接走 token**，不带 v0.1 那套硬编码色值。
 */
import { LengthMetrics, UIUtils } from '@kit.ArkUI';
import { NoteService } from '../model/NoteService';
import { VaultRegistry } from '../model/VaultRegistry';
import { NoteTemplate, NoteTemplateService } from '../model/NoteTemplateService';
import { Space, Radius, Shadow, FontSize, Size } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';
import { TrashPreviewWeb } from './PreviewWebView';

/**
 * 新建笔记 / 新建文件夹（2026-10-18 方案 A 改版：目录选择器 + 名称分开 + 类型切换）。
 *
 * 改版背景（用户拍板）：原来只有一个名称输入框，想建在子目录里必须手打完整路径，
 * 体感「只能建在根目录」。现在：
 *  - **目录选择器**：对话框里列出全部目录（含「根目录」选项），点开即选；
 *  - **默认目录 = 上次点过的目录**（FileTreeView 点目录行/文件行时记进
 *    `ExpandStore.lastdir`，按库记忆）；+ 按钮入口则预填那个目录；
 *  - 名称框只填名字。两者在确认时拼成完整路径，仍走 NoteService 的统一消毒。
 *
 * 2026-10-18 方案 A（用户拍板，原话「设计稿里面我要怎么新建文件夹？？？」）：
 *  - 对话框顶部加「📄笔记 / 📁文件夹」类型切换。文件夹模式建**空目录**
 *    （名称同样可带 `/` 建多层，重名加后缀，建完 lastDir 记入新文件夹）；
 *  - 目录删除同步配套：FileTreeView 目录行尾加删除按钮 → DeletePathDialog 确认
 *    → NoteService.deletePath 整棵子树移除（原先目录行只有 rename/move）。
 *
 * 为什么目录列表是**内联展开**而不是再套一个弹窗/Select：对话框自己是 CustomDialog，
 * 上面再挂弹层在 ArkUI 里层级与命中都容易出幺蛾子（v0.2 侧栏菜单刚踩过）；
 * 内联展开是一个普通 Column，命中与层级都归对话框管，最稳。
 *
 * 设计稿说明：原型 `side-foot` 的「新建」按钮**没绑任何行为**（无 id、无 JS），
 * 创建流程设计稿从未定义 —— 当前形态全部是自己补的设计。
 */
@CustomDialog
export struct CreateNoteDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 当前库 id（用于重名预览） */
  vaultId: string = '';
  /** 全部可选目录（库内相对路径，`FileTree.allDirs` 扫出来；不含根本身） */
  dirs: string[] = [];
  /** 预选目录（+ 按钮入口 / 上次记忆）；空串 = 根目录 */
  initialDir: string = '';
  /** 名称（不含目录；确认时与 selectedDir 拼接） */
  @State rawName: string = '';
  /** 当前选中的目标目录（空串 = 根目录） */
  @State selectedDir: string = '';
  /** 目录列表展开状态 */
  @State pickerOpen: boolean = false;
  /** 创建类型：'note' 笔记 | 'folder' 空文件夹（2026-10-18 方案 A） */
  @State createType: string = 'note';
  /**
   * v1.59 模板列表（内置 4 个 + 库内 `模板/` 自定义，打开对话框时一次性载入）。
   * 载入失败不阻断新建：保留内置 4 个（allTemplates 内部已对库内列举/读取做降级）。
   */
  @State templates: NoteTemplate[] = [];
  /** 当前选中模板 id（默认 blank；文件夹类型下整块隐藏，确认时也不套模板）。 */
  @State selectedTemplateId: string = 'blank';
  /**
   * 确认回调（传拼接后的原始输入 + 类型 + 选中模板**原始正文**；
   * 消毒与重名处理统一在 NoteService，变量替换在 Index 拿到最终唯一名后做，
   * 避免预览名与落盘标题不一致）。folder 类型第三参恒为空串。
   */
  onConfirm: (relPath: string, createType: string, templateText: string) => void =
    (relPath: string, createType: string, templateText: string) => {};

  aboutToAppear(): void {
    this.selectedDir = this.initialDir;
    this.templates = NoteTemplateService.allTemplates(VaultRegistry.get(), this.vaultId);
    this.selectedTemplateId = 'blank';
  }

  /** 当前选中的模板对象（找不到时回落空白，保证渲染不拿 undefined）。 */
  private selectedTemplate(): NoteTemplate {
    // 先把 @State 拷到局部变量再循环，规避 hp-arkui-no-state-var-access-in-loop（列表很短，纯纪律性写法）。
    const list: NoteTemplate[] = this.templates;
    const selectedId: string = this.selectedTemplateId;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === selectedId) {
        return list[i];
      }
    }
    return NoteTemplateService.builtinTemplates()[0];
  }

  /**
   * 模板预览（59.1）：替换变量后的前 4 个非空行；空白模板显示固定提示。
   * title 取名称输入框 trim 值，为空用「未命名」占位（与 v2 原型 renderTemplateChips 同口径）。
   */
  private templatePreview(): string {
    return NoteTemplateService.previewOf(this.selectedTemplate().text, this.rawName);
  }

  /** 目录 + 名称 → 待创建的库内相对路径（原始串，消毒在 NoteService） */
  private composed(): string {
    if (this.selectedDir.length === 0) {
      return this.rawName;
    }
    return this.selectedDir + '/' + this.rawName;
  }

  /** 归一化结果；不合法返回空串（确认按钮的禁用态看它） */
  private normalized(): string {
    try {
      if (this.createType === 'folder') {
        return NoteService.normalizeDirPath(this.composed());
      }
      return NoteService.normalizeRelPath(this.composed());
    } catch (error) {
      return '';
    }
  }

  /** 实时预览：目标路径 + 重名自动加后缀（与新建库同策略） */
  private hintText(): string {
    if (this.createType === 'folder') {
      let rel: string;
      try {
        rel = NoteService.normalizeDirPath(this.composed());
      } catch (error) {
        // 直接把底层原因显示出来（空名 / 选了目录还没填名字），比一句通用文案可操作
        const err = error as Error;
        return err.message;
      }
      const actual: string = NoteService.uniqueDirPath(VaultRegistry.get(), this.vaultId, rel);
      if (actual !== rel) {
        return '将创建文件夹：' + this.vaultId + '/' + actual + '（同名已存在，自动加后缀）';
      }
      return '';
    }
    let rel: string;
    try {
      rel = NoteService.normalizeRelPath(this.composed());
    } catch (error) {
      // 直接把底层原因显示出来（空名 / 选了目录还没填名字），比一句通用文案可操作
      const err = error as Error;
      return err.message;
    }
    const actual: string = NoteService.uniqueRelPath(VaultRegistry.get(), this.vaultId, rel);
    if (actual !== rel) {
      return this.vaultId + '/' + actual + '（同名已存在，自动加后缀）';
    }
    return '';
  }

  private confirm(): void {
    if (this.normalized().length === 0) {
      return;
    }
    // 文件夹不套模板；笔记空白模板正文本身就是空串，两条路都落到空内容。
    const templateText: string = this.createType === 'note' ? this.selectedTemplate().text : '';
    this.controller?.close();
    this.onConfirm(this.composed(), this.createType, templateText);
  }

  /** 目录选择的一行（根目录或某个目录）；选中态用主色 + 实底，不引入新图标 */
  @Builder
  DirItem(rel: string, label: string) {
    Row({ space: Space.s2 }) {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，选中色必须走 if 分支，不能写成三元实参
      if (this.selectedDir === rel) {
        Icon('folder', 14, $r('app.color.brand'))
      } else {
        Icon('folder', 14, $r('app.color.text_secondary'))
      }
      Text(label)
        .fontSize(FontSize.body3)
        .fontColor(this.selectedDir === rel
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.icon)
    .backgroundColor(this.selectedDir === rel
      ? $r('app.color.brand_bg_solid') : Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.selectedDir = rel;
      this.pickerOpen = false;
    })
    // v1.10 读屏：选中态靠底色表达，读屏读不出来，补进名称
    .accessibilityText(label + (this.selectedDir === rel ? '，已选中' : ''))
  }

  /**
   * v1.59 模板芯片（单选 pill，对齐原型 .template-chips）：选中主色字 + 主色软底 + 主色描边，
   * 未选中常规字色 + 线框。颜色只引 token（约束 17），热区 ≥ Size.touch（粗指针可点）。
   */
  @Builder
  TemplateChip(tpl: NoteTemplate) {
    Text(tpl.name)
      .fontSize(FontSize.body3)
      .fontColor(this.selectedTemplateId === tpl.id
        ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .height(Size.touch)
      .padding({ left: Space.s3, right: Space.s3 })
      .borderRadius(Radius.full)
      .border({
        width: 1,
        color: this.selectedTemplateId === tpl.id
          ? $r('app.color.brand') : $r('app.color.line')
      })
      .backgroundColor(this.selectedTemplateId === tpl.id
        ? $r('app.color.brand_bg_solid') : Color.Transparent)
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .onClick(() => {
        this.selectedTemplateId = tpl.id;
      })
      // 读屏：芯片按单选语义（role=radio）报状态
      .accessibilityRole(AccessibilityRoleType.RADIO)
      .accessibilityText('模板 ' + tpl.name + (this.selectedTemplateId === tpl.id ? '，已选中' : ''))
  }

  @Builder
  DialogContent() {
    Column() {
      Text(this.createType === 'folder'
        ? '选一个父文件夹，再填名字。建出的文件夹是空的，之后可以在里面新建笔记。'
        : '选择目录，填写名字。名称里也可以写 / 直接建更深一层的目录。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })

      // 切类型不清空已输名称，沿用 v2 胶囊分段样式。
      Row({ space: Space.s1 }) {
        Row() {
          Text('笔记')
            .fontSize(FontSize.body2)
            .fontColor(this.createType === 'note'
              ? $r('app.color.brand') : $r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .height(Space.s10)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.full)
        .backgroundColor(this.createType === 'note'
          ? $r('app.color.bg_card') : Color.Transparent)
        .shadow({
          radius: this.createType === 'note' ? Shadow.floatBlur : 0,
          color: $r('app.color.float_shadow'),
          offsetX: 0,
          offsetY: this.createType === 'note' ? Space.s2 : 0
        })
        .onClick(() => {
          this.createType = 'note';
        })
        .accessibilityText('创建笔记' + (this.createType === 'note' ? '，已选中' : ''))

        Row() {
          Text('文件夹')
            .fontSize(FontSize.body2)
            .fontColor(this.createType === 'folder'
              ? $r('app.color.brand') : $r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .height(Space.s10)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.full)
        .backgroundColor(this.createType === 'folder'
          ? $r('app.color.bg_card') : Color.Transparent)
        .shadow({
          radius: this.createType === 'folder' ? Shadow.floatBlur : 0,
          color: $r('app.color.float_shadow'),
          offsetX: 0,
          offsetY: this.createType === 'folder' ? Space.s2 : 0
        })
        .onClick(() => {
          this.createType = 'folder';
        })
        .accessibilityText('创建文件夹' + (this.createType === 'folder' ? '，已选中' : ''))
      }
      .width('100%')
      .padding(Space.s1)
      .backgroundColor($r('app.color.bg_secondary'))
      .borderRadius(Radius.full)
      .margin({ bottom: Space.s3 })

      // 目录选择行：点开/收起内联目录列表
      Row({ space: Space.s2 }) {
        Icon('folder', 16, $r('app.color.text_secondary'))
        Text(this.selectedDir.length > 0 ? this.selectedDir : '根目录')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // L-7/Z2：全局 @Builder 按值实参不随状态刷新，图标名必须走 if 分支，不能写成三元实参
        if (this.pickerOpen) {
          Icon('chevronUp', 14, $r('app.color.text_tertiary'))
        } else {
          Icon('chevronDown', 14, $r('app.color.text_tertiary'))
        }
      }
      .width('100%')
      .height(Size.buttonH)
      .padding({ left: Space.s3, right: Space.s3 })
      .backgroundColor($r('app.color.bg_secondary'))
      .borderRadius(Radius.control)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.pickerOpen = !this.pickerOpen;
      })
      // v1.10 读屏：补位置与展开状态
      .accessibilityText('保存位置：' + (this.selectedDir.length > 0 ? this.selectedDir : '根目录') +
        (this.pickerOpen ? '，已展开' : '，已收起'))

      // 内联目录列表：根目录恒为第一项，其余按扫描顺序；固定高度内部滚
      if (this.pickerOpen) {
        Scroll() {
          Column({ space: 2 }) {
            this.DirItem('', '根目录')
            ForEach(this.dirs, (d: string) => {
              this.DirItem(d, d)
            }, (d: string) => d)
          }
        }
        .width('100%')
        .constraintSize({ maxHeight: 160 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .padding(Space.s1)
        .margin({ top: Space.s1 })
        .edgeEffect(EdgeEffect.Spring)
      }

      TextInput({ placeholder: this.createType === 'folder' ? '文件夹名称' : '笔记名称' })
        .height(Size.buttonH)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .padding({ left: Space.s3, right: Space.s3 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .id('note-create-input')
        .margin({ top: Space.s2 })
        .onChange((value: string) => {
          this.rawName = value;
        })

      // v1.59 模板区（59.1）：仅笔记类型显示，文件夹类型整块隐藏。
      if (this.createType === 'note') {
        Column({ space: Space.s2 }) {
          Text('模板')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(Space.s2), cross: LengthMetrics.vp(Space.s2) }
          }) {
            ForEach(this.templates, (tpl: NoteTemplate) => {
              this.TemplateChip(tpl)
            }, (tpl: NoteTemplate) => tpl.id)
          }
          .width('100%')

          // 等宽浅底预览：替换变量后的前 4 个非空行（空白模板给固定提示）。
          Text(this.templatePreview())
            .width('100%')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .fontFamily('monospace')
            .backgroundColor($r('app.color.bg_secondary'))
            .borderRadius(Radius.control)
            .padding(Space.s3)
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .margin({ top: Space.s3 })
      }

      if (this.hintText().length > 0) {
        Text(this.hintText())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: Space.s2 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.controller?.close();
      })
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '创建'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.normalized().length > 0), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.createType === 'folder' ? '新建文件夹' : '新建笔记',
      closeLabel: this.createType === 'folder' ? '关闭新建文件夹' : '关闭新建笔记',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/**
 * 删除确认（2026-10-18 方案 A 配套；1.7 起文案分流）。
 *
 * 目录与文件共用，**语义不同**（原型 note-del 文案）：
 *  - 文件 → 移入当前库回收站，可恢复（确认后走 TrashService.moveToTrash + 5 秒撤销条）；
 *  - 目录 → 连同整棵子树永久删除，**不可恢复**，不进回收站
 *    （误删一棵子树的代价不该被「撤销」轻描淡写 —— 原型目录不给滑到底删除同理）。
 */
@CustomDialog
export struct DeletePathDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待删路径（库内相对路径） */
  relPath: string = '';
  /** 是否目录（文案不同；目录 = 整棵子树） */
  isDir: boolean = false;
  onConfirm: () => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm();
  }

  @Builder
  DialogContent() {
    Column() {
      Text(this.isDir
        ? '文件夹会连里面的所有内容一起删除，且无法恢复。'
        : '笔记会移入当前库回收站，可恢复。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      Text(this.relPath)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.icon)
        .margin({ bottom: Space.s3 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.controller?.close();
      })
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '确认删除'), 'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.isDir ? '删除文件夹？' : '删除笔记？',
      closeLabel: this.isDir ? '关闭删除文件夹确认' : '关闭删除笔记确认',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/**
 * 回收站条目永久删除确认（47.3）。与 DeletePathDialog 的语义区别：
 * 那边是「还在库里的内容怎么删」，这边是「已在回收站的副本彻底清除」——
 * 确认后 TrashService.purge 直接 unlink 沙箱回收站文件，**不可恢复、不进撤销**，
 * 确认弹窗即唯一保护（原型 trashDeleteDialog）。
 */
@CustomDialog
export struct PurgeTrashDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 显示名（已去掉 .md / .markdown 后缀） */
  noteName: string = '';
  /** 原位置（库内文件夹路径；根目录显示「根目录」） */
  origin: string = '';
  /**
   * 清空模式（55.2）：true = 清空回收站确认（标题/正文/按钮按清空文案，默认焦点在取消）；
   * false = v1.47 单条永久删除原文案，行为不变。快照清单由父级在打开时传入并在确认时执行。
   */
  emptyAll: boolean = false;
  /** 清空模式：当前库名（正文「将永久删除「库名」回收站中的 N 篇笔记：」） */
  vaultName: string = '';
  /** 清空模式：条目总数（正文与按钮数字，防止误以为只删一条） */
  emptyCount: number = 0;
  /** 清空模式：前 3 篇标题（浅底列表 ellipsis；超出由「…等 N 篇」行补足） */
  emptyTitles: string[] = [];
  onConfirm: () => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm();
  }

  @Builder
  DialogContent() {
    if (this.emptyAll) {
      Column() {
        Text('将永久删除「' + this.vaultName + '」回收站中的 ' + this.emptyCount + ' 篇笔记：')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: Space.s2, bottom: Space.s2 })
        Column() {
          ForEach(this.emptyTitles, (title: string, index: number) => {
            Text(title)
              .fontSize(FontSize.body2)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s1 })
          }, (title: string, index: number) => title + '#' + index.toString())
          if (this.emptyCount > this.emptyTitles.length) {
            Text('…等 ' + this.emptyCount + ' 篇')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .maxLines(1)
              .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s1 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: Space.s2, bottom: Space.s2 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        Text('永久删除不进撤销，删除后无法恢复。只影响当前知识库的回收站，其他知识库与未删除的笔记不受影响。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .margin({ top: Space.s3, bottom: Space.s2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else {
      Column() {
        Text('笔记将从回收站彻底清除，无法恢复，也不会进入撤销。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: Space.s2, bottom: Space.s3 })
        Text(this.noteName)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
          .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.icon)
        Text('原位置：' + this.origin)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.icon)
          .margin({ top: Space.s1, bottom: Space.s3 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.controller?.close();
      }, false, this.emptyAll ? 'trash-empty-cancel' : '', this.emptyAll)
      UtilityDialogAction(UIUtils.makeBinding<string>(() => this.emptyAll
        ? '永久删除 ' + this.emptyCount + ' 篇' : '永久删除'), 'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.emptyAll ? '清空回收站？' : '永久删除笔记？',
      closeLabel: this.emptyAll ? '关闭清空回收站确认' : '关闭永久删除确认',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/**
 * 回收站条目只读预览（v1.74 74.2）。点回收站条目打开：只读渲染已删笔记内容，
 * 给「恢复 / 永久删除」决策提供依据。预览只读不可编辑；两个操作各自走既有链——
 * 恢复 → Index.doRestoreFromTrash；永久删除 → Index.openPurgeTrashDialog
 * （v1.47 确认弹窗仍是唯一保护，预览弹窗不直接删）。图片附件不解析（版本边界）。
 */
@CustomDialog
export struct TrashPreviewDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 显示名（已去掉 .md / .markdown 后缀） */
  noteName: string = '';
  /** 原位置（库内文件夹路径；根目录显示「根目录」） */
  origin: string = '';
  /** 笔记 Markdown 原文（弹窗内只读渲染，不落盘不回写） */
  markdown: string = '';
  onRestore: () => void = () => {};
  onPurge: () => void = () => {};

  private restore(): void {
    this.controller?.close();
    this.onRestore();
  }

  private purge(): void {
    this.controller?.close();
    this.onPurge();
  }

  @Builder
  DialogContent() {
    Column() {
      Text('原位置：' + this.origin)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ bottom: Space.s2 })
      TrashPreviewWeb({ markdown: this.markdown })
        .width('100%')
        .layoutWeight(1)
        .backgroundColor($r('app.color.bg_card'))
        .accessibilityText('已删除笔记内容预览，只读')
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '永久删除'), 'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.purge();
      })
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '恢复'), 'brand', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.restore();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.noteName,
      closeLabel: '关闭回收站预览',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      fillContentHeight: true,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/**
 * 重命名文件 / 文件夹（1.6 左滑操作条的「重命名」，原型 note-rename / dir-rename）。
 * - 文件：输入框预填**去掉 .md** 的名字，确认时自动补回；
 * - 目录：预填目录名原样；
 * - 确认后由 Index 调 NoteService.renamePath（消毒、重名加后缀都在那边，这里只收集输入）。
 */
@CustomDialog
export struct RenamePathDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待改名的库内相对路径 */
  relPath: string = '';
  /** 是否目录（标题 / 文案 / 是否补 .md 不同） */
  isDir: boolean = false;
  /** 预填名（文件传去掉扩展名的名字；目录传目录名） */
  initialName: string = '';
  /** 确认回调（传用户输入原文；消毒与重名处理在 NoteService.renamePath） */
  onConfirm: (newName: string) => void = (newName: string) => {};
  @State rawName: string = '';

  aboutToAppear(): void {
    this.rawName = this.initialName;
  }

  private canConfirm(): boolean {
    return this.rawName.trim().length > 0;
  }

  @Builder
  DialogContent() {
    Column() {
      Text(this.isDir
        ? '文件夹名改了，里面的笔记不受影响。'
        : '文件名改了，内容不变。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      Text(this.relPath)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.icon)
        .margin({ bottom: Space.s3 })
      TextInput({ text: this.rawName, placeholder: this.isDir ? '文件夹名称' : '笔记名称' })
        .height(Size.buttonH)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .padding({ left: Space.s3, right: Space.s3 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .onChange((value: string) => {
          this.rawName = value;
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.controller?.close();
      })
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '保存'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.canConfirm()), (): void => {
        if (!this.canConfirm()) {
          return;
        }
        this.controller?.close();
        this.onConfirm(this.rawName);
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.isDir ? '重命名文件夹' : '重命名笔记',
      closeLabel: this.isDir ? '关闭重命名文件夹' : '关闭重命名笔记',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/**
 * 移动文件 / 文件夹（1.6 左滑操作条的「移动」，原型 note-move / dir-move）。
 * - 内联目录选择器（与 CreateNoteDialog 同款交互，为什么内联见那边的注释）；
 * - 候选目录由 Index 传入：目录目标已剔除自身与子孙（移进自己内部 = 消失）；
 * - 确认回调传选中的目标目录（空串 = 库根目录），移动逻辑在 NoteService.movePath。
 */
@CustomDialog
export struct MovePathDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待移动的库内相对路径 */
  relPath: string = '';
  /** 是否目录（文案不同） */
  isDir: boolean = false;
  /** 候选目录（库内相对路径；目录目标不含自身与子孙） */
  dirs: string[] = [];
  /** 预选目录（空串 = 库根目录） */
  initialDir: string = '';
  /** 确认回调（传目标目录，空串 = 库根目录） */
  onConfirm: (destDir: string) => void = (destDir: string) => {};
  @State selectedDir: string = '';
  @State pickerOpen: boolean = false;

  aboutToAppear(): void {
    this.selectedDir = this.initialDir;
  }

  /** 目标选择的一行（根目录或某个目录）；选中态用主色 + 实底（同 CreateNoteDialog.DirItem） */
  @Builder
  DirItem(rel: string, label: string) {
    Row({ space: Space.s2 }) {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，选中色必须走 if 分支，不能写成三元实参
      if (this.selectedDir === rel) {
        Icon('folder', 14, $r('app.color.brand'))
      } else {
        Icon('folder', 14, $r('app.color.text_secondary'))
      }
      Text(label)
        .fontSize(FontSize.body3)
        .fontColor(this.selectedDir === rel
          ? $r('app.color.brand') : $r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.icon)
    .backgroundColor(this.selectedDir === rel
      ? $r('app.color.brand_bg_solid') : Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.selectedDir = rel;
      this.pickerOpen = false;
    })
    // v1.10 读屏：选中态靠底色表达，读屏读不出来，补进名称
    .accessibilityText(label + (this.selectedDir === rel ? '，已选中' : ''))
  }

  @Builder
  DialogContent() {
    Column() {
      Text(this.isDir
        ? '整个文件夹连同里面的笔记一起移动。'
        : '移动到别的文件夹下（选顶层就是移到库根目录）。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })

      // 目标目录选择行（点开/收起内联列表）
      Row({ space: Space.s2 }) {
        Icon('folder', 16, $r('app.color.text_secondary'))
        Text(this.selectedDir.length > 0 ? this.selectedDir : '根目录（库顶层）')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // L-7/Z2：全局 @Builder 按值实参不随状态刷新，图标名必须走 if 分支，不能写成三元实参
        if (this.pickerOpen) {
          Icon('chevronUp', 14, $r('app.color.text_tertiary'))
        } else {
          Icon('chevronDown', 14, $r('app.color.text_tertiary'))
        }
      }
      .width('100%')
      .height(Size.buttonH)
      .padding({ left: Space.s3, right: Space.s3 })
      .backgroundColor($r('app.color.bg_secondary'))
      .borderRadius(Radius.control)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.pickerOpen = !this.pickerOpen;
      })
      // v1.10 读屏：补位置与展开状态
      .accessibilityText('移动目标：' + (this.selectedDir.length > 0 ? this.selectedDir : '根目录') +
        (this.pickerOpen ? '，已展开' : '，已收起'))

      if (this.pickerOpen) {
        Scroll() {
          Column({ space: 2 }) {
            this.DirItem('', '根目录（库顶层）')
            ForEach(this.dirs, (d: string) => {
              this.DirItem(d, d)
            }, (d: string) => d)
          }
        }
        .width('100%')
        .constraintSize({ maxHeight: 160 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .padding(Space.s1)
        .margin({ top: Space.s1 })
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
      Row({ space: Space.s2 }) {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.controller?.close();
        })
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '移动到这里'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.controller?.close();
          this.onConfirm(this.selectedDir);
        })
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '移动「' + this.relPath.substring(this.relPath.lastIndexOf('/') + 1) + '」',
      closeLabel: '关闭移动对话框',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
