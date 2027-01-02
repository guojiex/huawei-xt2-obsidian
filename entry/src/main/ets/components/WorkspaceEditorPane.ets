/**
 * 左栏编辑面板（v2.122 从 Index 的 EditorPane @Builder 下沉）。
 * 编辑桥、栏头 / 格式栏 / 空栏挂载与全部 Web 事件业务仍由 Index 持有；
 * 本组件只收 @Prop / @BuilderParam 与回调并完成展示树与条件挂载。
 */
import { FontSize, Size, Space } from '../common/Tokens';
import { PreviewFollowAnchor } from '../model/PreviewFollowPolicy';
import { EditorBridge, EditorWebView } from './EditorWebView';

@Component
export struct WorkspaceEditorPane {
  @Prop showHingeWarning: boolean = false;
  @Prop experienceMode: string = 'simple';
  @Prop smMode: string = 'edit';
  @Prop currentFilePath: string = '';
  @Prop immersivePane: string = '';
  @Prop workspaceWebsMounted: boolean = false;
  @Prop showLineNumbers: boolean = false;
  bridge: EditorBridge = new EditorBridge();
  onSaveShortcut: () => void = (): void => {};
  onReadAsset: (vaultId: string, relPath: string) => string =
    (_vaultId: string, _relPath: string): string => '';
  onChange: (len: number) => void = (_len: number): void => {};
  onScrollPositionChange: (top: number) => void = (_top: number): void => {};
  onSourceScrollChange: (anchor: PreviewFollowAnchor) => void =
    (_anchor: PreviewFollowAnchor): void => {};
  onCompositionChange: (composing: boolean) => void = (_composing: boolean): void => {};
  onCodeBlockStateChange: (active: boolean) => void = (_active: boolean): void => {};
  onLinkCompletion: (id: number, query: string) => void = (_id: number, _query: string): void => {};
  onPasteImage: (mime: string, fileName: string, dataB64: string) => void =
    (_mime: string, _fileName: string, _dataB64: string): void => {};
  onReady: () => void = (): void => {};
  onError: (msg: string) => void = (_msg: string): void => {};
  onPaneAreaChange: (area: Area) => void = (_area: Area): void => {};
  @BuilderParam paneHead: () => void = this.EmptyBuilder;
  @BuilderParam paneTitle: () => void = this.EmptyBuilder;
  @BuilderParam profFormatDock: () => void = this.EmptyBuilder;
  @BuilderParam emptyPane: () => void = this.EmptyBuilder;

  @Builder
  private EmptyBuilder() {}

  build() {
    Column() {
      // v2.34 34.3：沉浸入口已强制切预览，此栏沉浸时不可见，门控与预览栏保持一致。
      if (this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&
        this.immersivePane !== 'left') {
        this.paneHead()
      }
      if (this.immersivePane !== 'left') {
        this.paneTitle()
      }
      // v1.32 32.2 / v1.46 46.9：专业模式停靠格式栏 —— 仅源码编辑时出现，停靠内容区顶部
      if (this.experienceMode === 'professional' && this.smMode === 'edit' &&
        this.currentFilePath.length > 0 && this.immersivePane !== 'left') {
        this.profFormatDock()
      }

      Stack({ alignContent: Alignment.Bottom }) {
        Stack() {
          // M0.5 spike：CodeMirror 6 跑在 Web 组件里（web/mdeditor → rawfile/mdeditor/index.html）。
          // 内容由本页在「选中文件 / 切库」时读好下发；组件本身不碰文件 IO（硬约束 14）。
          if (this.workspaceWebsMounted) {
            EditorWebView({
              bridge: this.bridge,
              showLineNumbers: this.showLineNumbers,
              experienceMode: this.experienceMode,
              onSaveShortcut: (): void => { this.onSaveShortcut(); },
              onReadAsset: (vaultId: string, relPath: string): string => {
                return this.onReadAsset(vaultId, relPath);
              },
              onChange: (len: number): void => {
                this.onChange(len);
              },
              onScrollPositionChange: (top: number): void => {
                this.onScrollPositionChange(top);
              },
              onSourceScrollChange: (anchor: PreviewFollowAnchor): void => {
                this.onSourceScrollChange(anchor);
              },
              onCompositionChange: (composing: boolean): void => {
                this.onCompositionChange(composing);
              },
              onCodeBlockStateChange: (active: boolean): void => {
                this.onCodeBlockStateChange(active);
              },
              onLinkCompletion: (id: number, query: string): void => {
                this.onLinkCompletion(id, query);
              },
              // v2.14 14.2：粘贴命中剪贴板图片（左栏专业模式源码视图）
              onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
                this.onPasteImage(mime, fileName, dataB64);
              },
              onReady: (): void => {
                this.onReady();
              },
              onError: (msg: string): void => {
                this.onError(msg);
              }
            })
              .width('100%')
              .height('100%')
              .visibility(this.experienceMode === 'professional' && this.smMode === 'edit'
                ? Visibility.Visible : Visibility.Hidden)
          }

          if (this.showHingeWarning) {
            // 被内容横跨的折痕：红色虚线竖标（零宽 Column + 左边框）
            Column()
              .width(0)
              .height('100%')
              .border({ width: { left: 2 }, color: $r('app.color.danger'), style: BorderStyle.Dashed })
              .position({ x: '50%' })
            Text('被内容横跨')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.danger'))
              .position({ x: '50%', y: Space.s3 })
              .translate({ x: Space.s1 })
          }
          if (this.currentFilePath.length === 0) {
            this.emptyPane()
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.bg_card'))
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.onPaneAreaChange(newArea);
    })
  }
}
