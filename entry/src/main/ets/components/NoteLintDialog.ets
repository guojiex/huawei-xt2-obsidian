/**
 * NoteLintDialog.ets —— Markdown 格式检查弹窗（v2.65 · 65.2）
 *
 * 按需只读检查：打开即对目标笔记当前正文做一次扫描（数据来源由 Index 注入
 * loadReport，取编辑器当前内容或读盘兜底）。列表行 = 行号 chip + 类别 badge +
 * 说明 + 原文单行节选；零问题给通过空态；读取失败给失败态 + 可重试。
 * 本组件不碰 IO、不写任何文件、不进埋点（硬约束 16：笔记内容 / 路径不入埋点）。
 */
import { UIUtils } from '@kit.ArkUI';
import { Space, Radius, FontSize, Size, Weight } from '../common/Tokens';
import { Icon } from '../common/Icons';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';
import { NoteLintIssue, NoteLintReport } from '../model/NoteLint';

function emptyLintReport(): NoteLintReport {
  const report: NoteLintReport = { issues: [], lineCount: 0 };
  return report;
}

@CustomDialog
export struct NoteLintDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 笔记显示名（已去后缀）。 */
  noteName: string = '';
  /** 取当前正文并扫描（Index 注入；读取失败应 reject）。 */
  loadReport: () => Promise<NoteLintReport> = (): Promise<NoteLintReport> => Promise.resolve(emptyLintReport());
  /** 读取失败时的统一提示（toast）。 */
  notifyFailure: (message: string) => void = (message: string): void => {};

  /** idle（首次检查前）/ loading / ready / failed。 */
  @State phase: string = 'idle';
  @State issues: NoteLintIssue[] = [];

  aboutToAppear(): void {
    this.runCheck();
  }

  /** 重新检查：只在非 loading 时允许（按钮同条件禁用）。 */
  private runCheck(): void {
    if (this.phase === 'loading') {
      return;
    }
    this.phase = 'loading';
    this.issues = [];
    let pending: Promise<NoteLintReport> | null = null;
    try {
      pending = this.loadReport();
    } catch (error) {
      this.failCheck();
      return;
    }
    pending.then((report: NoteLintReport): void => {
      this.issues = report.issues;
      this.phase = 'ready';
    }, (): void => {
      this.failCheck();
    });
  }

  private failCheck(): void {
    this.phase = 'failed';
    this.notifyFailure('读取笔记内容失败，请重试');
  }

  private summaryLine(): string {
    if (this.phase === 'ready' && this.issues.length === 0) {
      return '《' + this.noteName + '》没有发现格式问题';
    }
    if (this.phase === 'ready') {
      return '《' + this.noteName + '》共 ' + this.issues.length + ' 项问题';
    }
    return '《' + this.noteName + '》';
  }

  @Builder
  IssueRow(issue: NoteLintIssue, index: number) {
    Column({ space: Space.s1 }) {
      Row({ space: Space.s2 }) {
        Text('第 ' + issue.line + ' 行')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .padding({ left: Space.s2, right: Space.s2 })
          .height(Space.s6)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.bg_secondary'))
        Text(issue.label)
          .fontSize(FontSize.caption)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.brand'))
          .padding({ left: Space.s2, right: Space.s2 })
          .height(Space.s6)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.brand_bg'))
      }

      Text(issue.message)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(issue.excerpt)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: Space.s2, bottom: Space.s2, left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_secondary'))
    .accessibilityText('第 ' + issue.line + ' 行，' + issue.label + '，' + issue.message)
  }

  @Builder
  PassContent() {
    Column({ space: Space.s2 }) {
      Icon('check', Space.s8, $r('app.color.brand'))
      Text(this.summaryLine())
        .fontSize(FontSize.body1)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)
      Text('已检查代码块、标题层级与本地图片引用')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: Space.s8, bottom: Space.s8 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  FailedContent() {
    Column({ space: Space.s2 }) {
      Icon('note', Space.s8, $r('app.color.text_tertiary'))
      Text('读取笔记内容失败')
        .fontSize(FontSize.body1)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)
      Text('《' + this.noteName + '》可能已被移动或删除，请点「重新检查」重试。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: Space.s8, bottom: Space.s8 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  DialogContent() {
    if (this.phase === 'loading' || this.phase === 'idle') {
      Column() {
        Text('检查中…')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .padding({ top: Space.s8, bottom: Space.s8 })
      .alignItems(HorizontalAlign.Center)
      .accessibilityText('检查中')
    } else if (this.phase === 'failed') {
      this.FailedContent()
    } else if (this.issues.length === 0) {
      this.PassContent()
    } else {
      Column({ space: Space.s2 }) {
        Text(this.summaryLine())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        ForEach(this.issues, (issue: NoteLintIssue, index: number) => {
          this.IssueRow(issue, index)
        }, (issue: NoteLintIssue, index: number) => index + '|' + issue.kind + '|' + issue.line + '|' +
          issue.message)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  DialogFooter() {
    Column({ space: Space.s2 }) {
      Row({ space: Space.s2 }) {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '重新检查'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => this.phase !== 'loading'), (): void => {
            this.runCheck();
          })
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '关闭'), 'brand',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.controller?.close();
          })
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)

      Text('只读检查，不会修改笔记')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .textAlign(TextAlign.Center)
    }
    .width('100%')
  }

  build() {
    UtilityDialogShell({
      title: '格式检查',
      closeLabel: '关闭格式检查',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => {
        this.controller?.close();
      },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
