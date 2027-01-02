import { UIUtils } from '@kit.ArkUI';
import { FontSize, Radius, Size, Space } from '../common/Tokens';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';

@CustomDialog
export struct RenameAgentSessionDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  initialTitle: string = '';
  @State titleDraft: string = '';
  onConfirm: (title: string) => void = (title: string) => {};

  aboutToAppear(): void {
    this.titleDraft = this.initialTitle;
  }

  private confirm(): void {
    const title: string = this.titleDraft.trim();
    if (title.length === 0) {
      return;
    }
    this.controller?.close();
    this.onConfirm(title);
  }

  @Builder
  DialogContent() {
    Column({ space: Space.s2 }) {
      TextInput({ text: this.titleDraft, placeholder: '对话名称' })
        .height(Size.touch)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .padding({ left: Space.s3, right: Space.s3 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .onChange((value: string): void => { this.titleDraft = value; })
      if (this.titleDraft.trim().length === 0) {
        Text('对话名称不能为空')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.danger'))
          .width('100%')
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '保存'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.titleDraft.trim().length > 0), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '重命名对话',
      closeLabel: '关闭重命名对话',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

@CustomDialog
export struct DeleteAgentSessionDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  title: string = '';
  vaultName: string = '';
  onConfirm: () => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm();
  }

  @Builder
  DialogContent() {
    Text('「' + this.title + '」将从知识库“' + this.vaultName + '”中删除。已写入的笔记不会被删除或撤销。此操作无法恢复。')
      .fontSize(FontSize.body3)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .margin({ top: Space.s2, bottom: Space.s3 })
  }

  @Builder
  DialogFooter() {
    Row({ space: Space.s2 }) {
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '取消'), 'secondary', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.controller?.close();
      })
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '删除对话'), 'danger', this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '删除这段对话？',
      closeLabel: '关闭删除对话确认',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
