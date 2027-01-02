/**
 * 左栏预览面板（v2.122 从 Index 的 PreviewPane @Builder 下沉）。
 * 预览桥、栏头 / 反链 / 格式栏 / 块面板 / 工具栏挂载与全部 Web 事件业务仍由 Index 持有；
 * 本组件只收 @Prop / @BuilderParam 与回调并完成展示树与条件挂载。
 */
import {
  PreviewBlockAnchor,
  PreviewBridge,
  PreviewCodeEditRequest,
  PreviewWebView
} from './PreviewWebView';

@Component
export struct WorkspacePreviewPane {
  @Prop experienceMode: string = 'simple';
  @Prop currentFilePath: string = '';
  @Prop immersivePane: string = '';
  @Prop backlinksExpanded: boolean = false;
  @Prop backlinksPane: string = '';
  @Prop workspaceWebsMounted: boolean = false;
  @Prop editable: boolean = false;
  @Prop zoomControlsVisible: boolean = false;
  @Prop themeOverride: string = '';
  @Prop simpleFormatVisible: boolean = false;
  bridge: PreviewBridge = new PreviewBridge();
  onReadAsset: (relPath: string) => string = (_relPath: string): string => '';
  onScrollPositionChange: (top: number, progressPercent?: number) => void =
    (_top: number, _progressPercent?: number): void => {};
  onImageViewerStateChange: (open: boolean) => void = (_open: boolean): void => {};
  onImmersiveChromeToggle: () => void = (): void => {};
  onPresentationState: (payload: string) => void = (_payload: string): void => {};
  onReady: () => void = (): void => {};
  onWikiLinkClick: (target: string) => void = (_target: string): void => {};
  onVaultLinkClick: (href: string) => void = (_href: string): void => {};
  onNoteTagClick: (tag: string) => void = (_tag: string): void => {};
  onImageOcrRequest: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string): void => {};
  onImageSuperResRequest: (requestId: number, relPath: string) => void =
    (_requestId: number, _relPath: string): void => {};
  onEnhancedImageConfirm: (requestId: number) => void = (_requestId: number): void => {};
  onEnhancedImageCancel: (requestId: number) => void = (_requestId: number): void => {};
  onOcrCopy: (text: string) => void = (_text: string): void => {};
  onOcrInsert: (text: string) => void = (_text: string): void => {};
  onPasteImage: (mime: string, fileName: string, dataB64: string) => void =
    (_mime: string, _fileName: string, _dataB64: string): void => {};
  onEditableContentChange: (content: string) => void = (_content: string): void => {};
  onCompositionChange: (composing: boolean) => void = (_composing: boolean): void => {};
  onSimpleTextFocusChange: (focused: boolean) => void = (_focused: boolean): void => {};
  onCodeBlockEdit: (request: PreviewCodeEditRequest) => void =
    (_request: PreviewCodeEditRequest): void => {};
  onTableActionMessage: (message: string) => void = (_message: string): void => {};
  onCodeBlockEditingChange: (editing: boolean) => void = (_editing: boolean): void => {};
  onCopyCodeBlockContent: (content: string) => void = (_content: string): void => {};
  onCodeBlockCopyFailed: () => void = (): void => {};
  onSimpleFormatUnsupported: () => void = (): void => {};
  onLockedContentTap: (anchor: PreviewBlockAnchor | null) => void =
    (_anchor: PreviewBlockAnchor | null): void => {};
  onError: (msg: string) => void = (_msg: string): void => {};
  onPaneAreaChange: (area: Area) => void = (_area: Area): void => {};
  @BuilderParam paneHead: () => void = this.EmptyBuilder;
  @BuilderParam paneTitle: () => void = this.EmptyBuilder;
  @BuilderParam backlinkPanel: () => void = this.EmptyBuilder;
  @BuilderParam simpleFormatDock: () => void = this.EmptyBuilder;
  @BuilderParam blockPanel: () => void = this.EmptyBuilder;
  @BuilderParam blockToolbar: () => void = this.EmptyBuilder;
  @BuilderParam imageToolbar: () => void = this.EmptyBuilder;
  @BuilderParam emptyPane: () => void = this.EmptyBuilder;

  @Builder
  private EmptyBuilder() {}

  build() {
    Column() {
      // v2.34 34.3：沉浸阅读期隐藏栏头/栏标题/反链/格式栏。
      if (this.experienceMode === 'professional' && this.currentFilePath.length > 0 &&
        this.immersivePane !== 'left') {
        this.paneHead()
      }
      if (this.immersivePane !== 'left') {
        this.paneTitle()
      }
      if (this.currentFilePath.length > 0 && this.backlinksExpanded && this.backlinksPane === 'left' &&
        this.immersivePane !== 'left') {
        this.backlinkPanel()
      }
      // v1.30 30.1/30.2 / v1.46 46.9：简单模式停靠格式栏 —— 仅编辑聚焦时出现，停靠内容区顶部
      if (this.experienceMode === 'simple' && this.currentFilePath.length > 0 &&
        this.simpleFormatVisible && this.immersivePane !== 'left') {
        this.simpleFormatDock()
      }
      Stack() {
        if (this.workspaceWebsMounted) {
          PreviewWebView({
            bridge: this.bridge,
            editable: this.editable,
            // v1.30 30.5：该栏编辑聚焦时隐藏缩放控件，结束编辑恢复；34.3 沉浸期统一隐藏
            zoomControlsVisible: this.zoomControlsVisible,
            themeOverride: this.themeOverride,
            componentId: 'note-left-preview-web',
            onReadAsset: (relPath: string): string => {
              return this.onReadAsset(relPath);
            },
            onScrollPositionChange: (top: number, progressPercent?: number): void => {
              this.onScrollPositionChange(top, progressPercent);
            },
            onImageViewerStateChange: (open: boolean): void => {
              this.onImageViewerStateChange(open);
            },
            onImmersiveChromeToggle: (): void => {
              this.onImmersiveChromeToggle();
            },
            onPresentationState: (payload: string): void => {
              this.onPresentationState(payload);
            },
            onReady: (): void => {
              this.onReady();
            },
            onWikiLinkClick: (target: string): void => {
              this.onWikiLinkClick(target);
            },
            onVaultLinkClick: (href: string): void => {
              this.onVaultLinkClick(href);
            },
            onNoteTagClick: (tag: string): void => {
              this.onNoteTagClick(tag);
            },
            // v2.15 图片 AI 工具箱（15.2/15.3）
            onImageOcrRequest: (requestId: number, relPath: string): void => {
              this.onImageOcrRequest(requestId, relPath);
            },
            onImageSuperResRequest: (requestId: number, relPath: string): void => {
              this.onImageSuperResRequest(requestId, relPath);
            },
            onEnhancedImageConfirm: (requestId: number): void => {
              this.onEnhancedImageConfirm(requestId);
            },
            onEnhancedImageCancel: (requestId: number): void => {
              this.onEnhancedImageCancel(requestId);
            },
            onOcrCopy: (text: string): void => {
              this.onOcrCopy(text);
            },
            onOcrInsert: (text: string): void => {
              this.onOcrInsert(text);
            },
            // v2.14 14.2：粘贴命中剪贴板图片（左栏简单模式预览）
            onPasteImage: (mime: string, fileName: string, dataB64: string): void => {
              this.onPasteImage(mime, fileName, dataB64);
            },
            onEditableContentChange: (content: string): void => {
              this.onEditableContentChange(content);
            },
            onCompositionChange: (composing: boolean): void => {
              this.onCompositionChange(composing);
            },
            onSimpleTextFocusChange: (focused: boolean): void => {
              this.onSimpleTextFocusChange(focused);
            },
            onCodeBlockEdit: (request: PreviewCodeEditRequest): void => {
              this.onCodeBlockEdit(request);
            },
            onTableActionMessage: (message: string): void => {
              this.onTableActionMessage(message);
            },
            onCodeBlockEditingChange: (editing: boolean): void => {
              this.onCodeBlockEditingChange(editing);
            },
            onCopyCodeBlockContent: (content: string): void => {
              this.onCopyCodeBlockContent(content);
            },
            onCodeBlockCopyFailed: (): void => {
              this.onCodeBlockCopyFailed();
            },
            onSimpleFormatUnsupported: (): void => {
              this.onSimpleFormatUnsupported();
            },
            onLockedContentTap: (anchor: PreviewBlockAnchor | null): void => {
              this.onLockedContentTap(anchor);
            },
            onError: (msg: string): void => {
              this.onError(msg);
            }
          })
            .width('100%')
            .height('100%')
        }
        this.blockPanel()
        this.blockToolbar()
        this.imageToolbar()
        if (this.currentFilePath.length === 0) {
          this.emptyPane()
        }
      }
      .layoutWeight(1)
      .width('100%')
      .onAreaChange((oldArea: Area, newArea: Area) => {
        this.onPaneAreaChange(newArea);
      })
    }
    .width('100%')
    .height('100%')
  }
}
