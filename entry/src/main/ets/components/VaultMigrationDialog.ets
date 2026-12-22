/**
 * VaultMigrationDialog.ets —— 已有库迁入/迁出华为云空间（v2.93）
 *
 * 三态自管理弹窗：确认 → 运行中（模态进度 / 仅复制阶段可取消）→ 失败（重试 / 放弃）。
 * 迁移引擎、journal、路径解析全部在 VaultMigrationService；本组件不读写文件、不拼路径。
 * 所有文案只含计数 / 阶段，绝不展示文件名、路径或原始错误详情。
 */
import { UIUtils } from '@kit.ArkUI';
import { FontSize, Radius, Space, Weight } from '../common/Tokens';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';
import {
  MigrationRunHooks,
  MigrationRunResult
} from '../model/VaultMigrationService';
import {
  MIGRATION_PHASE_COPYING,
  MIGRATION_STAGE_COMPLETED,
  MIGRATION_STAGE_NONE,
  MIGRATION_STAGE_POST_COMMIT,
  MIGRATION_STAGE_PRE_COMMIT,
  MIGRATION_TO_CLOUD
} from '../model/VaultMigration';

const MODE_CONFIRM: string = 'confirm';
const MODE_RUNNING: string = 'running';
const MODE_FAILED: string = 'failed';

function migrationStageIsPostCommit(stage: string): boolean {
  return stage === MIGRATION_STAGE_POST_COMMIT || stage === MIGRATION_STAGE_COMPLETED;
}

function migrationHasPendingJournal(stage: string): boolean {
  return stage === MIGRATION_STAGE_PRE_COMMIT || stage === MIGRATION_STAGE_POST_COMMIT ||
    stage === MIGRATION_STAGE_COMPLETED;
}

function migrationFormatSize(totalBytes: number): string {
  const safeBytes: number = totalBytes > 0 ? totalBytes : 0;
  if (safeBytes < 1024 * 1024) {
    if (safeBytes === 0) {
      return '0 KB';
    }
    return Math.max(1, Math.round(safeBytes / 1024)) + ' KB';
  }
  const megabytes: number = Math.round(safeBytes / (1024 * 1024) * 10) / 10;
  return megabytes.toFixed(1) + ' MB';
}

@CustomDialog
export struct VaultMigrationDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  vaultId: string = '';
  vaultName: string = '';
  migrationDirection: string = MIGRATION_TO_CLOUD;
  @Prop fileCount: number = 0;
  @Prop totalBytes: number = 0;
  @Prop pendingStage: string = MIGRATION_STAGE_NONE;
  onRun: (id: string, direction: string, hooks: MigrationRunHooks) => Promise<MigrationRunResult> =
    async (id: string, direction: string, hooks: MigrationRunHooks): Promise<MigrationRunResult> => {
      const empty: MigrationRunResult = {
        completed: false, cancelled: false, verifyFailed: false, finalPhase: MIGRATION_PHASE_COPYING
      };
      return empty;
    };
  onAbandon: (id: string, cancelled: boolean) => Promise<void> =
    async (id: string, cancelled: boolean): Promise<void> => {};
  onFailureStage: (id: string) => string = (id: string): string => MIGRATION_STAGE_NONE;
  onCompleted: (id: string, direction: string, result: MigrationRunResult) => Promise<void> =
    async (id: string, direction: string, result: MigrationRunResult): Promise<void> => {};

  @State private mode: string = MODE_CONFIRM;
  @State private copiedFiles: number = 0;
  @State private totalFiles: number = 0;
  @State private copiedBytes: number = 0;
  @State private fetchDone: number = 0;
  @State private fetchTotal: number = 0;
  @State private progressPhase: string = MIGRATION_PHASE_COPYING;
  @State private copyFinished: boolean = false;
  @State private cancelRequested: boolean = false;
  @State private cancelling: boolean = false;
  @State private abandoning: boolean = false;
  @State private hasPendingJournal: boolean = false;
  @State private postCommit: boolean = false;
  @State private failureDetail: string = '';

  aboutToAppear(): void {
    this.hasPendingJournal = migrationHasPendingJournal(this.pendingStage);
    this.postCommit = migrationStageIsPostCommit(this.pendingStage);
    this.totalFiles = this.fileCount;
    this.copyFinished = this.fileCount === 0;
  }

  private isToCloud(): boolean {
    return this.migrationDirection === MIGRATION_TO_CLOUD;
  }

  private dialogTitle(): string {
    if (this.mode === MODE_RUNNING) {
      return this.isToCloud() ? '正在迁到云空间' : '正在迁回本机';
    }
    if (this.mode === MODE_FAILED) {
      return this.postCommit ? '继续完成迁移' : '迁移未完成';
    }
    if (this.hasPendingJournal) {
      return '继续迁移？';
    }
    return this.isToCloud() ? '迁到云空间？' : '迁回本机？';
  }

  private progressPercent(): number {
    if (this.totalFiles <= 0) {
      return 0;
    }
    const percent: number = Math.floor(this.copiedFiles * 100 / this.totalFiles);
    if (percent < 0) {
      return 0;
    }
    if (percent > 100) {
      return 100;
    }
    return percent;
  }

  private progressLabel(): string {
    if (this.copyFinished) {
      return '正在校验并收尾';
    }
    if (this.fetchTotal > 0) {
      return '正在取回云端文件';
    }
    if (this.progressPhase === MIGRATION_PHASE_COPYING) {
      return '正在复制文件';
    }
    return '正在迁移';
  }

  private canCancel(): boolean {
    return this.mode === MODE_RUNNING && this.progressPhase === MIGRATION_PHASE_COPYING &&
      !this.copyFinished && !this.cancelling && !this.abandoning;
  }

  private primaryConfirmLabel(): string {
    if (this.hasPendingJournal) {
      return this.postCommit ? '继续完成' : '重试';
    }
    return this.isToCloud() ? '迁到云空间' : '迁回本机';
  }

  private requestCancel(): void {
    if (!this.canCancel()) {
      return;
    }
    this.cancelRequested = true;
    this.cancelling = true;
  }

  private closeDialog(): void {
    if (this.mode === MODE_RUNNING) {
      return;
    }
    this.controller?.close();
  }

  private async abandon(cancelled: boolean): Promise<void> {
    if (this.abandoning) {
      return;
    }
    this.abandoning = true;
    try {
      await this.onAbandon(this.vaultId, cancelled);
      this.controller?.close();
    } catch (error) {
      this.abandoning = false;
      this.hasPendingJournal = true;
      this.postCommit = migrationStageIsPostCommit(this.onFailureStage(this.vaultId));
      this.failureDetail = '清理未完成，请重试放弃或继续迁移。';
      this.mode = MODE_FAILED;
    }
  }

  private async run(): Promise<void> {
    if (this.mode === MODE_RUNNING) {
      return;
    }
    this.mode = MODE_RUNNING;
    this.copiedFiles = 0;
    this.totalFiles = this.fileCount;
    this.copiedBytes = 0;
    this.fetchDone = 0;
    this.fetchTotal = 0;
    this.progressPhase = MIGRATION_PHASE_COPYING;
    this.copyFinished = this.fileCount === 0;
    this.cancelRequested = false;
    this.cancelling = false;
    this.failureDetail = '';
    const hooks: MigrationRunHooks = {
      onProgress: (phase: string, copiedFiles: number, totalFiles: number, copiedBytes: number): void => {
        this.progressPhase = phase;
        this.copiedFiles = copiedFiles;
        this.totalFiles = totalFiles;
        this.copiedBytes = copiedBytes;
        this.fetchTotal = 0;
        if (totalFiles > 0 && copiedFiles >= totalFiles) {
          this.copyFinished = true;
        }
      },
      onFetchProgress: (doneBatches: number, totalBatches: number): void => {
        this.fetchDone = doneBatches;
        this.fetchTotal = totalBatches;
      },
      shouldContinue: (): boolean => !this.cancelRequested
    };
    try {
      const result: MigrationRunResult = await this.onRun(this.vaultId, this.migrationDirection, hooks);
      if (result.completed) {
        // 迁移已经提交成功：收尾刷新失败不能反报为迁移失败，否则会误导用户再次运行。
        try {
          await this.onCompleted(this.vaultId, this.migrationDirection, result);
        } catch (error) {
          // 隐私红线：忽略刷新异常详情，只按迁移结果关闭弹窗。
        }
        this.controller?.close();
        return;
      }
      if (result.cancelled) {
        await this.onAbandon(this.vaultId, true);
        this.controller?.close();
        return;
      }
      this.hasPendingJournal = true;
      this.postCommit = migrationStageIsPostCommit(this.onFailureStage(this.vaultId));
      this.failureDetail = result.verifyFailed ? '迁移期间库内容有变化，请重试。' : '';
      this.mode = MODE_FAILED;
    } catch (error) {
      this.hasPendingJournal = true;
      this.postCommit = migrationStageIsPostCommit(this.onFailureStage(this.vaultId));
      this.failureDetail = '';
      this.mode = MODE_FAILED;
    }
  }

  @Builder
  DialogHeaderTexts() {
    Text(this.dialogTitle())
      .fontSize(FontSize.s3)
      .fontWeight(Weight.semibold)
      .fontColor($r('app.color.text_primary'))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
    if (this.vaultName.length > 0) {
      Text(this.vaultName)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
  }

  @Builder
  StatsBox() {
    Column({ space: Space.s1 }) {
      Text('库：' + this.vaultName)
        .fontSize(FontSize.body3)
        .fontWeight(Weight.medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('共 ' + this.fileCount + ' 个文件 · 约 ' + migrationFormatSize(this.totalBytes))
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(Space.s3)
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_secondary'))
  }

  @Builder
  ConfirmContent() {
    Column({ space: Space.s3 }) {
      if (this.hasPendingJournal) {
        if (this.postCommit) {
          Text('迁移已提交，但收尾尚未完成。继续完成迁移会幂等补齐剩余步骤，不会重复复制，也不会影响已提交的数据。')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        } else {
          Text('上次迁移尚未完成，原库未受影响。可以重试，或放弃迁移并清理目标位置的半成品。')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        this.StatsBox()
      } else if (this.isToCloud()) {
        Text('将把这个笔记库复制到华为云空间，同账号设备将自动看到它。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        this.StatsBox()
        Text('迁移成功后，原本机目录会被删除；迁移失败或取消时原库不受影响。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        if (this.vaultName === '我的笔记') {
          Text('库名为「我的笔记」时，请先确认其他设备没有同名本机库；如有，请先改名，避免冲突。')
            .fontSize(FontSize.body3)
            .fontColor($r('app.color.warning'))
            .width('100%')
        }
        Text('迁移期间请勿编辑笔记，也不要让多台设备同时编辑同一篇笔记。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      } else {
        Text('迁回后，其他同账号设备将不再看到这个库。')
          .fontSize(FontSize.body3)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.danger'))
          .width('100%')
          .padding(Space.s3)
          .borderRadius(Radius.control)
          .backgroundColor($r('app.color.danger_bg'))
        this.StatsBox()
        Text('将把这个库复制回本机。仅存云端的文件需要先联网取回，请保持网络连接；迁移成功后云空间中的副本会被移除。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  RunningContent() {
    Column({ space: Space.s3 }) {
      Row() {
        Text(this.progressLabel())
          .fontSize(FontSize.body3)
          .fontWeight(Weight.medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(this.progressPercent() + '%')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(Space.s2)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.line'))
        Row()
          .width(this.progressPercent() + '%')
          .height(Space.s2)
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.brand'))
      }
      .width('100%')
      .height(Space.s2)
      if (this.fetchTotal > 0) {
        Text('正在取回云端文件：' + this.fetchDone + ' / ' + this.fetchTotal + ' 批')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      } else {
        Text('已复制 ' + this.copiedFiles + ' / ' + this.totalFiles + ' 篇')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
      if (this.copiedBytes > 0) {
        Text('已复制约 ' + migrationFormatSize(this.copiedBytes))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      Text(this.cancelling ? '正在取消，请稍候…' : '迁移期间请保持应用在前台，不要编辑笔记或关闭弹窗。')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FailedContent() {
    Column({ space: Space.s3 }) {
      Text(this.postCommit ? '迁移已提交，但收尾未完成，请继续完成迁移。' : '迁移未完成，原库未受影响。')
        .fontSize(FontSize.body3)
        .fontWeight(Weight.medium)
        .fontColor(this.postCommit ? $r('app.color.warning') : $r('app.color.text_primary'))
        .width('100%')
      if (this.failureDetail.length > 0) {
        Text(this.failureDetail)
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
      if (this.postCommit) {
        Text('请保持网络连接并点击「继续完成」，应用会幂等补齐剩余步骤。迁移已提交，不能放弃。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      } else {
        Text('可以重试迁移；也可以放弃迁移，清理目标位置的半成品。原库不会受影响。')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogContent() {
    if (this.mode === MODE_RUNNING) {
      this.RunningContent()
    } else if (this.mode === MODE_FAILED) {
      this.FailedContent()
    } else {
      this.ConfirmContent()
    }
  }

  @Builder
  DialogFooter() {
    if (this.mode === MODE_RUNNING) {
      Row({ space: Space.s2 }) {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.cancelling ? '正在取消…' : '取消迁移'),
          'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.canCancel()), (): void => {
            this.requestCancel();
          })
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.cancelling ? '正在取消…' : '迁移中…'),
          'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => false), (): void => {})
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
    } else if (this.mode === MODE_FAILED) {
      Row({ space: Space.s2 }) {
        if (!this.postCommit) {
          UtilityDialogAction(UIUtils.makeBinding<string>(() => this.abandoning ? '正在清理…' : '放弃迁移'),
            'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.abandoning), (): void => {
              void this.abandon(false);
            })
        }
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.abandoning ? '正在清理…' :
          (this.postCommit ? '继续完成' : '重试')),
          'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.abandoning), (): void => {
            void this.run();
          })
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
    } else {
      Row({ space: Space.s2 }) {
        if (this.hasPendingJournal) {
          if (this.postCommit) {
            UtilityDialogAction(UIUtils.makeBinding<string>(() => '关闭'), 'secondary', this.singleScreen,
              UIUtils.makeBinding<boolean>(() => true), (): void => {
                this.controller?.close();
              })
          } else {
            UtilityDialogAction(UIUtils.makeBinding<string>(() => this.abandoning ? '正在清理…' : '放弃迁移'),
              'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.abandoning), (): void => {
                void this.abandon(false);
              })
          }
        } else {
          UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen,
            UIUtils.makeBinding<boolean>(() => true), (): void => {
              this.controller?.close();
            })
        }
        UtilityDialogAction(UIUtils.makeBinding<string>(() => this.abandoning ? '正在清理…' : this.primaryConfirmLabel()),
          'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.abandoning), (): void => {
            void this.run();
          })
      }
      .width('100%')
      .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
    }
  }

  build() {
    UtilityDialogShell({
      closeLabel: '关闭迁移弹窗',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => {
        this.closeDialog();
      },
      headerTexts: (): void => { this.DialogHeaderTexts(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
