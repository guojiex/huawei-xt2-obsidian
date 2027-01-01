/**
 * CaptureNoteDialog.ets —— v2.79 随手记面板（输入 / 确认放弃 / 已保存三态）。
 *
 * 设计稿：`docs/prototype/v2/index.html` `#captureDialog`（三态文案与动作顺序同源）；
 * 外壳复用 `UtilityDialogShell`（键盘避让 + 单屏半模态 + 宽屏居中），动作复用 `UtilityDialogAction`。
 * 面板只做捕获：标题与正文草稿的真源由页面按目标库持有在内存，本组件每次打开时接收初值、
 * 输入时回写；真实写入由 NoteService.captureNote 经锁定库的 VaultAccess 完成。
 */
import { UIUtils } from '@kit.ArkUI';
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { captureCanSave, captureIsDirty } from '../model/CaptureNoteLogic';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';

/** 页面持有的面板控制柄：系统返回键 / Esc / 点外部统一走「有输入先确认」链。 */
export class CaptureDialogControl {
  requestClose: () => void = (): void => {};
}

@CustomDialog
export struct CaptureNoteDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 打开时从页面按目标库内存草稿恢复的初值 */
  @Prop initialTitle: string = '';
  @Prop initialBody: string = '';
  /** 输入实时回写页面按库草稿（不写文件 / 日志 / 埋点） */
  onDraftChange: (title: string, body: string) => void =
    (_title: string, _body: string): void => {};
  /** 保存请求：页面异步落盘后以 relPath（成功）或 error（失败）回调 */
  onSave: (title: string, body: string,
    done: (relPath: string, error: string) => void) => void =
    (_title: string, _body: string, _done: (relPath: string, error: string) => void): void => {};
  /** 面板真正关闭时通知页面释放控制柄 */
  onClosed: () => void = (): void => {};
  onControlReady: (control: CaptureDialogControl) => void =
    (_control: CaptureDialogControl): void => {};

  @State private stage: string = 'edit';
  @State private draftTitle: string = '';
  @State private draftBody: string = '';
  @State private savedPath: string = '';
  @State private errorText: string = '';
  @State private saving: boolean = false;

  aboutToAppear(): void {
    this.draftTitle = this.initialTitle;
    this.draftBody = this.initialBody;
    const control: CaptureDialogControl = new CaptureDialogControl();
    control.requestClose = (): void => {
      this.requestClose();
    };
    this.onControlReady(control);
  }

  private isDirty(): boolean {
    return captureIsDirty({ title: this.draftTitle, body: this.draftBody });
  }

  private closeNow(): void {
    this.controller?.close();
    this.onClosed();
  }

  private requestClose(): void {
    if (this.stage === 'edit' && this.isDirty()) {
      this.stage = 'confirm';
      return;
    }
    this.closeNow();
  }

  private dropDraft(): void {
    this.draftTitle = '';
    this.draftBody = '';
    this.errorText = '';
    this.savedPath = '';
    this.stage = 'edit';
    this.onDraftChange('', '');
    this.closeNow();
  }

  private commit(): void {
    if (this.saving || !captureCanSave(this.draftBody)) {
      return;
    }
    const title: string = this.draftTitle;
    const body: string = this.draftBody;
    this.saving = true;
    this.errorText = '';
    this.onSave(title, body, (relPath: string, error: string): void => {
      this.saving = false;
      if (relPath.length > 0) {
        this.draftTitle = '';
        this.draftBody = '';
        this.errorText = '';
        this.onDraftChange('', '');
        this.savedPath = relPath;
        this.stage = 'saved';
      } else {
        // 失败保留输入与焦点，只给操作 / 路径类别说明，不复制用户正文。
        this.errorText = error.length > 0 ? error : '保存失败，请重试';
      }
    });
  }

  @Builder
  DialogContent() {
    Column({ space: Space.s2 }) {
      if (this.stage === 'saved') {
        Column({ space: Space.s1 }) {
          Text('已保存')
            .fontSize(FontSize.body1)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .accessibilityText('已保存')
          Text(this.savedPath)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .accessibilityText('保存位置：' + this.savedPath)
            .id('capture-saved-path')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .accessibilityText('已保存到 ' + this.savedPath)
      } else if (this.stage === 'confirm') {
        Column({ space: Space.s1 }) {
          Text('放弃这次输入？')
            .fontSize(FontSize.body1)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .accessibilityText('放弃这次输入？')
          Text('还没保存，放弃后找不回。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .accessibilityText('还没保存，放弃后找不回。')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .accessibilityText('放弃这次输入？还没保存，放弃后找不回。')
      } else {
        TextInput({ text: this.draftTitle, placeholder: '标题（可不填）' })
          .height(Size.buttonH)
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .padding({ left: Space.s3, right: Space.s3 })
          .backgroundColor($r('app.color.bg_secondary'))
          .borderRadius(Radius.control)
          .accessibilityText('标题，可不填')
          .id('capture-title-input')
          .onChange((value: string): void => {
            this.draftTitle = value;
            this.onDraftChange(value, this.draftBody);
          })
        TextArea({ text: this.draftBody, placeholder: '想到什么，先记下来' })
          .fontSize(FontSize.body2)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .backgroundColor($r('app.color.bg_secondary'))
          .padding(Space.s3)
          .height(Size.drawerW * 0.58)
          .borderRadius(Radius.control)
          .border({ width: 1, color: $r('app.color.line') })
          .accessibilityText('正文')
          .id('capture-body-input')
          .onChange((value: string): void => {
            this.draftBody = value;
            this.onDraftChange(this.draftTitle, value);
          })
        Text('存到「随手记」，不离开当前笔记')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
        if (!captureCanSave(this.draftBody)) {
          Text('请先输入正文')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .id('capture-empty-hint')
        }
        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.danger'))
            .width('100%')
            .accessibilityText(this.errorText)
            .id('capture-error')
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      if (this.stage === 'saved') {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '完成'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.closeNow();
          }, false, 'capture-done')
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '再记一条'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.savedPath = '';
            this.stage = 'edit';
          }, false, 'capture-again')
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '打开'), 'primary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            const path: string = this.savedPath;
            this.closeNow();
            this.onOpenSaved(path);
          }, false, 'capture-open')
      } else if (this.stage === 'confirm') {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '继续写'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.stage = 'edit';
          }, false, 'capture-keep')
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '放弃'), 'danger',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
            this.dropDraft();
          }, false, 'capture-drop')
      } else {
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary',
          this.singleScreen, UIUtils.makeBinding<boolean>(() => !this.saving), (): void => {
            this.requestClose();
          }, false, 'capture-cancel')
        UtilityDialogAction(UIUtils.makeBinding<string>(() => '保存'), 'primary',
          this.singleScreen,
          UIUtils.makeBinding<boolean>(() => captureCanSave(this.draftBody) && !this.saving),
          (): void => {
            this.commit();
          }, false, 'capture-save')
      }
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  /** 打开刚保存的笔记：由页面走既有未保存原稿保护流程，不直接替换 buffer。 */
  onOpenSaved: (relPath: string) => void = (_relPath: string): void => {};

  build() {
    UtilityDialogShell({
      title: '随手记',
      closeLabel: '关闭随手记',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => {
        this.requestClose();
      },
      content: (): void => {
        this.DialogContent();
      },
      footer: (): void => {
        this.DialogFooter();
      }
    })
  }
}
