/**
 * NoteHistoryDialog.ets —— 版本历史弹窗（v2.17 · 17.2）
 *
 * 形态对齐 v2.2 原型（panel=history）：列表行 = 来源标签 + 相对时间 + 字数
 * （与当前一致时标注）+ 行尾「恢复」图标按钮；点行只读预览（复用 v1.74 回收站
 * 只读预览结构：TrashPreviewWeb 只读渲染，不可编辑）；预览内「恢复此版本」
 * 「删除此版本」；弹窗底部「保存当前版本」；空态（v2.61）展示只读「当前版本」
 * 对照行 + 自动留档引导，不再只显示「还没有历史版本」。
 *
 * 与原型的实现级偏差（验收记录已写明）：原型是列表 / 预览两个 dialog 叠开，
 * 端侧收敛为单弹窗内部「列表 ⇄ 预览」状态切换 —— 视觉形态一致，少一层弹层。
 *
 * 数据与操作全部回调进 Index（组件不碰 IO，硬约束 14）：留档 / 恢复 / 删除的
 * 串行与节流都在 NoteHistoryService，本组件只管展示与转发。
 */
import { UIUtils } from '@kit.ArkUI';
import { Space, Radius, FontSize, Size } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';
import { TrashPreviewWeb } from './PreviewWebView';
import { NoteHistoryEntry, NoteHistorySource, NOTE_HISTORY_MAX_SNAPSHOTS } from '../model/NoteHistoryService';

/** 来源 → 标签文案（原型 historyKindLabel 同口径）。 */
export function noteHistorySourceLabel(source: NoteHistorySource): string {
  if (source === 'manual') {
    return '手动保存';
  }
  if (source === 'pre_restore') {
    return '恢复前留档';
  }
  return '自动保存';
}

/** 相对时间（原型 historyWhen 同口径：刚刚 / N 分钟前 / N 小时前 / 昨天 / N 天前）。 */
export function noteHistoryWhenLabel(now: number, timestamp: number): string {
  const diff: number = Math.max(0, now - timestamp);
  if (diff < 60000) {
    return '刚刚';
  }
  if (diff < 3600000) {
    return Math.max(1, Math.floor(diff / 60000)) + ' 分钟前';
  }
  if (diff < 86400000) {
    return Math.floor(diff / 3600000) + ' 小时前';
  }
  if (diff < 172800000) {
    return '昨天';
  }
  return Math.floor(diff / 86400000) + ' 天前';
}

@CustomDialog
export struct NoteHistoryDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 笔记显示名（已去后缀）。 */
  noteName: string = '';
  /** 列表数据源（打开与每次操作后刷新都走这里，Index 内读 NoteHistoryService.list）。 */
  loadEntries: () => NoteHistoryEntry[] = (): NoteHistoryEntry[] => [];
  /** 读某条快照正文（Index 内读 NoteHistoryService.readSnapshot，异常由 Index 转文案）。 */
  readSnapshot: (entry: NoteHistoryEntry) => string = (): string => '';
  /** 该条快照是否与当前笔记内容一致（Index 侧比对最近保存基线，行内标注「与当前一致」）。 */
  entryMatchesCurrent: (entry: NoteHistoryEntry) => boolean = (entry: NoteHistoryEntry) => false;
  /** 当前笔记正文去空白字数（仅空态当前版本行使用，Index 侧 countNonWhitespace 计算后回传）。 */
  loadCurrentWordCount: () => number = (): number => 0;
  /** 恢复：Index 负责「先留档当前内容（pre_restore）→ AtomicFile 写目标版本 → 刷新编辑区」。 */
  onRestore: (entry: NoteHistoryEntry) => Promise<boolean> =
    (entry: NoteHistoryEntry): Promise<boolean> => Promise.resolve(false);
  /** 删除单条版本（版本不是笔记，不做二次确认）。 */
  onDeleteSnapshot: (entry: NoteHistoryEntry) => Promise<boolean> =
    (entry: NoteHistoryEntry): Promise<boolean> => Promise.resolve(false);
  /** 「保存当前版本」手动留档（Index 内 toast「已保存当前版本」）。 */
  onSaveCurrent: () => Promise<boolean> = (): Promise<boolean> => Promise.resolve(false);
  /** 操作失败的统一提示（恢复 / 删除 / 保存失败时弹 toast）。 */
  notifyFailure: (message: string) => void = (message: string) => {};

  @State entries: NoteHistoryEntry[] = [];
  /** -1 = 列表；≥0 = 预览 entries[previewIndex]。 */
  @State previewIndex: number = -1;
  @State previewText: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.entries = this.loadEntries();
  }

  private sourceColor(source: NoteHistorySource): Resource {
    // 原型口径：手动=品牌蓝、自动=muted、恢复前留档=danger 系。
    if (source === 'manual') {
      return $r('app.color.brand');
    }
    if (source === 'pre_restore') {
      return $r('app.color.danger');
    }
    return $r('app.color.text_secondary');
  }

  private wordCountLabel(entry: NoteHistoryEntry): string {
    const base: string = entry.wordCount + ' 字';
    return this.entryMatchesCurrent(entry) ? base + ' · 与当前一致' : base;
  }

  private restore(entry: NoteHistoryEntry): void {
    void this.onRestore(entry).then((ok: boolean) => {
      if (!ok) {
        this.notifyFailure('恢复失败，请重试');
        return;
      }
      this.previewIndex = -1;
      this.reload();
    }, () => {
      this.notifyFailure('恢复失败，请重试');
    });
  }

  private deleteEntry(entry: NoteHistoryEntry): void {
    void this.onDeleteSnapshot(entry).then((ok: boolean) => {
      if (!ok) {
        this.notifyFailure('删除版本失败，请重试');
        return;
      }
      this.previewIndex = -1;
      this.reload();
    }, () => {
      this.notifyFailure('删除版本失败，请重试');
    });
  }

  private saveCurrent(): void {
    void this.onSaveCurrent().then((ok: boolean) => {
      if (!ok) {
        this.notifyFailure('保存当前版本失败，请重试');
        return;
      }
      this.reload();
    }, () => {
      this.notifyFailure('保存当前版本失败，请重试');
    });
  }

  private openPreview(entry: NoteHistoryEntry): void {
    let text: string = '';
    try {
      text = this.readSnapshot(entry);
    } catch (error) {
      this.notifyFailure('该版本内容读取失败，可能已被清理');
      this.reload();
      return;
    }
    this.previewText = text;
    this.previewIndex = this.entries.indexOf(entry);
  }

  @Builder
  CurrentVersionRow() {
    // v2.61 空态对照行：视觉规格对齐 HistoryRow，但无恢复图标、无点按/预览动作（只读、不可恢复）。
    Row({ space: Space.s2 }) {
      Text('当前版本')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .padding({ left: Space.s2, right: Space.s2 })
        .height(Space.s6)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_secondary'))
      Column({ space: Space.s1 }) {
        Text('当前内容')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
        Text(this.loadCurrentWordCount() + ' 字')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: Space.s2, bottom: Space.s2, left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.control)
    .border({ width: 1, color: $r('app.color.line') })
    .accessibilityText('当前版本，只读，暂无可恢复的历史快照')
  }

  @Builder
  HistoryRow(entry: NoteHistoryEntry) {
    Row({ space: Space.s2 }) {
      Text(noteHistorySourceLabel(entry.source))
        .fontSize(FontSize.caption)
        .fontColor(this.sourceColor(entry.source))
        .padding({ left: Space.s2, right: Space.s2 })
        .height(Space.s6)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_secondary'))
      Column({ space: Space.s1 }) {
        Text(noteHistoryWhenLabel(Date.now(), entry.timestamp))
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
        Text(this.wordCountLabel(entry))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Row() {
        Icon('restore', Space.s5, $r('app.color.text_secondary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Radius.control)
      .accessibilityText('恢复 ' + noteHistoryWhenLabel(Date.now(), entry.timestamp) + '的版本')
      .onClick(() => {
        this.restore(entry);
      })
    }
    .width('100%')
    .padding({ top: Space.s2, bottom: Space.s2, left: Space.s2, right: Space.s2 })
    .borderRadius(Radius.control)
    .onClick(() => {
      this.openPreview(entry);
    })
    .accessibilityText('预览 ' + noteHistoryWhenLabel(Date.now(), entry.timestamp) + '的版本')
  }

  @Builder
  DialogContent() {
    if (this.previewIndex >= 0 && this.previewIndex < this.entries.length) {
      this.PreviewContent(this.entries[this.previewIndex])
    } else if (this.entries.length === 0) {
      Column() {
        this.CurrentVersionRow()
        Text('编辑保存后会自动留档；也可点下方「保存当前版本」立即留档。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .padding({ top: Space.s2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else {
      Column() {
        ForEach(this.entries, (entry: NoteHistoryEntry) => {
          this.HistoryRow(entry)
        }, (entry: NoteHistoryEntry) => entry.id)
      }
      .width('100%')
    }
  }

  @Builder
  PreviewContent(entry: NoteHistoryEntry) {
    Column() {
      Text(noteHistorySourceLabel(entry.source) + ' · ' +
        noteHistoryWhenLabel(Date.now(), entry.timestamp))
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ bottom: Space.s2 })
      TrashPreviewWeb({ markdown: this.previewText })
        .width('100%')
        .layoutWeight(1)
        .backgroundColor($r('app.color.bg_card'))
        .accessibilityText('历史版本内容预览，只读')
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    if (this.previewIndex >= 0 && this.previewIndex < this.entries.length) {
      Row({ space: Space.s2 }) {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '返回列表'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.previewIndex = -1;
          })
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '删除此版本'), 'danger',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.deleteEntry(this.entries[this.previewIndex]);
          })
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '恢复此版本'), 'brand',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.restore(this.entries[this.previewIndex]);
          })
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
    } else {
      // v2.59：按钮必须由 Row 承载——UtilityDialogAction 内 layoutWeight 只在父容器主轴
      // （横向）分配宽度；直接挂在 Column（主轴纵向）下时 layoutWeight 对宽度无效，
      // 子项反被 Column 交叉轴 stretch 拉成弹窗全宽长条（单屏用户实测缺陷）。
      Column({ space: Space.s2 }) {
        Row({ space: Space.s2 }) {
          UtilityDialogAction(UIUtils.makeBinding<string>(() => '保存当前版本'), 'brand',
            this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
              this.saveCurrent();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        Text('按保存留档；恢复前会自动保存当前内容，可再次恢复回来。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }

  build() {
    UtilityDialogShell({
      title: this.previewIndex >= 0 ? '预览历史版本' : '版本历史',
      closeLabel: this.previewIndex >= 0 ? '关闭历史版本预览' : '关闭版本历史',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      fillContentHeight: this.previewIndex >= 0,
      onClose: (): void => {
        if (this.previewIndex >= 0) {
          this.previewIndex = -1;
          return;
        }
        this.controller?.close();
      },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
