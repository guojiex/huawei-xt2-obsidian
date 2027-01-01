/**
 * WorkspaceMoreMenu.ets —— 顶栏「更多」菜单（v2.73 从 Index @Builder 下沉）。
 *
 * 2026-12-20 重构分析 6.8 第二步：原 Index 的 MoreMenuButton + MoreMenu +
 * MobileMoreMenuNoteGroup / ExperienceGroup / AppGroup + MobileMoreMenuItem /
 * StatsItem / SegButton / GitSyncItem 共 9 个 @Builder 收到本组件。
 * Index 只保留 MoreMenuButton() 薄接线（传 @Prop 与回调闭包）。
 *
 * 设计选择（见 docs/releases/v2.73/需求文档.md 73.1）：
 * - hover 态随菜单搬入本组件 @State，三个原语仍共享同一个值（视觉与行为等价）；
 * - NoteGroup 条件由 Index 算成显式 boolean / string，以 @Prop 宽面传入，不建 spec 数组。
 * 菜单项、顺序、门控、a11y 文案、id、定宽 272vp 与动作实现均保持原样。
 */
import { FocusRequest } from '../common/FocusRequest';
import { KeyCode } from '@ohos.multimodalInput.keyCode';
import { Icon } from '../common/Icons';
import { FontSize, Radius, Shadow, Size, Space, Weight } from '../common/Tokens';
import { DEFAULT_EDITOR_EXPERIENCE, EditorExperienceMode } from '../model/EditorExperiencePolicy';

@Component
export struct WorkspaceMoreMenuButton {
  @Prop menuOpen: boolean = false;
  @Prop focusOnAppear: boolean = false;
  @Prop singleScreen: boolean = false;
  @Prop experienceMode: EditorExperienceMode = DEFAULT_EDITOR_EXPERIENCE;
  @Prop scopeLabel: string = '当前笔记';
  @Prop hasActiveNote: boolean = false;
  @Prop activeFavorite: boolean = false;
  /** v2.76：激活栏笔记是否已在「稍后再看」与可用性（在线 Markdown 笔记且库可用）。 */
  @Prop activeLater: boolean = false;
  @Prop laterEnabled: boolean = false;
  /** v2.115：「复制为新笔记」可用性（当前笔记为在线 Markdown 笔记且库可用）。 */
  @Prop copyNoteEnabled: boolean = false;
  /** v2.114：激活栏阅读态可开启遮挡；开关状态由该栏 PreviewBridge 持有。 */
  @Prop readingCoverAvailable: boolean = false;
  @Prop readingCoverOn: boolean = false;
  /** v2.79：随手记入口可用性（只取决于当前库可用，无当前笔记也可打开）。 */
  @Prop captureEnabled: boolean = false;
  @Prop activeBacklinksShown: boolean = false;
  @Prop hasWikiLinks: boolean = false;
  @Prop followPreviewEnabled: boolean = false;
  @Prop showFollowToggle: boolean = false;
  @Prop canSwitchActiveNote: boolean = false;
  @Prop switchTargetName: string = '';
  @Prop statsEnabled: boolean = false;
  @Prop statsScanning: boolean = false;
  @Prop statsFailed: boolean = false;
  @Prop statsStreakDays: number = 0;
  @Prop showGitEntry: boolean = false;
  @Prop gitAheadCommitCount: number = 0;
  @Prop gitAheadLabel: string = '';
  onMenuOpenChange: (open: boolean) => void = (open: boolean): void => {};
  onFocusHandled: () => void = (): void => {};
  onWikiLinksRefresh: () => void = (): void => {};
  onShareNote: () => void = (): void => {};
  onToggleFavorite: () => void = (): void => {};
  /** v2.76：切换激活栏笔记的「稍后再看」（执行在 Index）。 */
  onToggleLater: () => void = (): void => {};
  /** v2.115：复制当前笔记为新笔记（执行在 Index）。 */
  onCopyNote: () => void = (): void => {};
  /** v2.114：切换激活栏阅读遮挡（执行在 Index）。 */
  onToggleReadingCover: () => void = (): void => {};
  /** v2.79：打开随手记面板（执行在 Index）。 */
  onOpenCapture: () => void = (): void => {};
  onToggleBacklinks: () => void = (): void => {};
  onOpenGraphFromNote: () => void = (): void => {};
  onOpenGraphGlobal: () => void = (): void => {};
  onEnterImmersive: () => void = (): void => {};
  /** v2.86：进入演示状态（按二级标题分页的只读全屏演示）。 */
  onEnterPresentation: () => void = (): void => {};
  onOpenNoteHistory: () => void = (): void => {};
  onPreviewInOtherPane: () => void = (): void => {};
  onSetPreviewFollow: (enabled: boolean) => void = (enabled: boolean): void => {};
  onSwitchActivePane: () => void = (): void => {};
  onSelectExperience: (mode: EditorExperienceMode) => void = (mode: EditorExperienceMode): void => {};
  onOpenStats: () => void = (): void => {};
  onOpenScreenSaver: () => void = (): void => {};
  onOpenSettings: () => void = (): void => {};
  onOpenGitSync: () => void = (): void => {};
  @BuilderParam gitAheadBadge: () => void = this.EmptyGitAheadBadge;
  @State mobileMoreHoveredAction: string = '';

  @Builder
  private EmptyGitAheadBadge() {}

  build() {
    this.MoreMenuButton()
  }

  @Builder
  MoreMenuButton() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Row() {
        Icon('more', Space.s5, $r('app.color.text_secondary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Radius.icon)
      if (this.showGitEntry && this.gitAheadCommitCount > 0) {
        this.gitAheadBadge()
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .borderRadius(Radius.icon)
    .focusable(true)
    .id('workspace-more-button')
    .onClick(() => {
      // v2.13 验收反馈：开菜单时顺带复查双链存在性（索引已建时只是遍历一次 Map）。
      this.onWikiLinksRefresh();
      this.onMenuOpenChange(!this.menuOpen);
    })
    .accessibilityText('更多菜单')
    .accessibilityTextHint(this.menuOpen ? '收起菜单' : '展开菜单')
    .onAppear((): void => {
      if (this.focusOnAppear) {
        FocusRequest.safely(this.getUIContext(), 'workspace-more-button');
        this.onFocusHandled();
      }
    })
    .bindPopup(this.menuOpen, {
      builder: this.MoreMenu(),
      placement: Placement.BottomRight,
      enableArrow: false,
      offset: { x: 0, y: Space.s1 },
      mask: false,
      autoCancel: true,
      popupColor: Color.Transparent,
      onWillDismiss: (action: DismissPopupAction): void => {
        action.dismiss();
        this.onMenuOpenChange(false);
        // v1.31 31.6：点外部关闭后把焦点还给「…」
        FocusRequest.safely(this.getUIContext(), 'workspace-more-button');
      }
    })
  }

  @Builder
  MoreMenu() {
    Column() {
      // 31.1 三组：当前笔记 / 编辑模式 / 应用
      this.MobileMoreMenuNoteGroup()
      this.MobileMoreMenuExperienceGroup()
      this.MobileMoreMenuAppGroup()
    }
    // 31.6 外形：定宽 s16×4.25（272，border-box），上下内边距 s1，--r 圆角 + --float-shadow。
    // 不用 constraintSize minWidth，根因与规避方式见本菜单定宽约束说明（faqs-arkui-95）。
    .width(Space.s16 * 4.25)
    .padding({ top: Space.s1, bottom: Space.s1 })
    .borderRadius(Radius.menu)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
    .shadow({ radius: Shadow.floatBlur, color: $r('app.color.float_shadow'), offsetX: 0, offsetY: 8 })
    // 31.6：Escape 关闭并把焦点还给「…」
    .onKeyEvent((event: KeyEvent): boolean => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.onMenuOpenChange(false);
        FocusRequest.safely(this.getUIContext(), 'workspace-more-button');
        return true;
      }
      return false;
    })
  }

  /** 工作区更多菜单：笔记操作统一作用于当前激活栏，并在双栏时标明栏位。 */
  @Builder
  MobileMoreMenuNoteGroup() {
    Column() {
      Text(this.scopeLabel)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_secondary'))
        .padding({ left: Space.s3, right: Space.s3, top: Space.s1, bottom: Space.s1 })
        .accessibilityText(this.scopeLabel)
      // v2.6 2.6.7：单屏顶栏无分享按钮，菜单是唯一入口；双/三屏由顶栏按钮承载，菜单不重复。
      if (this.singleScreen) {
        this.MobileMoreMenuItem('share', 'share', '分享笔记',
          this.hasActiveNote, (): void => {
            this.onShareNote();
          })
      }
      // v1.97 97.2：收藏切换（54.2「⋯」菜单入口，动态 label 反映当前状态）。
      this.MobileMoreMenuItem('favorite', 'star',
        this.activeFavorite ? '取消收藏此笔记' : '收藏此笔记',
        this.hasActiveNote, (): void => {
          this.onToggleFavorite();
        })
      // v2.76：稍后再看（单屏菜单，收藏之后、复制之前；动态反映状态）。
      this.MobileMoreMenuItem('later', 'later',
        this.activeLater ? '移出稍后再看' : '稍后再看', this.laterEnabled, (): void => {
          this.onToggleLater();
        })
      // v2.115：复制为新笔记（当前笔记组，收藏之后；只对在线 Markdown 笔记可用）。
      this.MobileMoreMenuItem('copyNote', 'copyNote', '复制为新笔记',
        this.copyNoteEnabled, (): void => {
          this.onCopyNote();
        })
      this.MobileMoreMenuItem('readingCover', 'readingCover',
        this.readingCoverOn ? '显示全部（取消遮挡）' : '遮住加粗与高亮',
        this.readingCoverAvailable, (): void => {
          this.onToggleReadingCover();
        })
      this.MobileMoreMenuItem('backlinks', 'link',
        this.activeBacklinksShown ? '隐藏反链' : '查看反链',
        this.hasActiveNote, (): void => {
          this.onToggleBacklinks();
        })
      // v2.13 13.10：以当前笔记为中心打开知识图谱（本篇视角 + 预选中）。
      // 验收反馈：库内一条双链都没有时隐藏入口（图谱只剩孤立点，无信息量）。
      if (this.hasWikiLinks) {
        this.MobileMoreMenuItem('graphFromNote', 'link', '在图谱中查看',
          this.hasActiveNote, (): void => {
            this.onOpenGraphFromNote();
          })
      }
      // v2.34 34.2：沉浸阅读入口（顶栏「⋯」当前笔记组，对激活栏生效）。
      this.MobileMoreMenuItem('immersive', 'focus', '沉浸阅读',
        this.hasActiveNote, (): void => {
          this.onEnterImmersive();
        })
      // v2.86：演示入口（沉浸阅读之后；当前激活栏）。
      this.MobileMoreMenuItem('presentation', 'presentation', '演示',
        this.hasActiveNote, (): void => {
          this.onEnterPresentation();
        })
      // v2.17 17.3：版本历史入口（「⋯」菜单，跟随激活栏，桌面 / 移动共用本菜单）。
      this.MobileMoreMenuItem('noteHistory', 'archive', '版本历史',
        this.hasActiveNote, (): void => {
          this.onOpenNoteHistory();
        })
      if (this.experienceMode === 'professional' && !this.singleScreen &&
        this.hasActiveNote) {
        this.MobileMoreMenuItem('preview', 'fileReference', '在另一栏预览', true, (): void => {
          this.onPreviewInOtherPane();
        })
      }
      if (this.showFollowToggle) {
        this.MobileMoreMenuItem('follow', 'follow',
          '跟随编辑：' + (this.followPreviewEnabled ? '开' : '关'), true, (): void => {
            this.onSetPreviewFollow(!this.followPreviewEnabled);
          })
      }
      if (this.canSwitchActiveNote) {
        this.MobileMoreMenuItem('switch', 'swap',
          '切换到笔记：' + this.switchTargetName,
          true, (): void => {
            this.onSwitchActivePane();
          })
      }
    }
    .width('100%')
    .padding({ top: Space.s1, bottom: Space.s1, left: Space.s2, right: Space.s2 })
  }

  /** v1.31 31.3：组二「编辑模式」——笔线稿 + 标题与简单/专业分段同行；选中 --blue-soft 底 + --blue 字 + 600 字重 */
  @Builder
  MobileMoreMenuExperienceGroup() {
    Row() {
      Row({ space: Space.s3 }) {
        Icon('rename', Space.s5, $r('app.color.text_primary'))
        Text('编辑模式')
          .fontSize(FontSize.body1)
          .fontColor($r('app.color.text_primary'))
      }
      Row({ space: Space.s1 }) {
        this.MobileMoreSegButton('simple', '简单')
        this.MobileMoreSegButton('professional', '专业')
      }
      .padding(Space.s1)
      .borderRadius(Radius.full)
      .backgroundColor($r('app.color.bg_secondary'))
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
    .padding({ top: Space.s2, bottom: Space.s2, left: Space.s5, right: Space.s2 })
    .border({ width: { top: 1 }, color: $r('app.color.line') })
  }

  /** v1.31 / v1.67：组三「应用」——统计、屏保与设置；设置始终在末尾。 */
  @Builder
  MobileMoreMenuAppGroup() {
    Column() {
      // v2.6 2.6.7：单屏顶栏无同步按钮，菜单是唯一入口；双/三屏由顶栏 GitSyncButton 承载。
      if (this.singleScreen && this.showGitEntry) {
        this.MobileMoreGitSyncItem()
      }
      // v2.79：随手记（原型 #mobileCapture；当前库不可写时禁用，无当前笔记仍可用）。
      this.MobileMoreMenuItem('capture', 'capture', '随手记', this.captureEnabled, (): void => {
        this.onOpenCapture();
      })
      // v1.67：写作统计统一放在「应用」组的设置与关于之前；行尾是连写缓存值。
      if (this.statsEnabled) {
        this.MobileMoreStatsItem()
      }
      // v2.13 13.10：知识图谱入口（全库视角，无中心）；空双链库不显示（验收反馈）。
      if (this.hasWikiLinks) {
        this.MobileMoreMenuItem('graph', 'link', '知识图谱', true, (): void => {
          this.onOpenGraphGlobal();
        })
      }
      // v1.65 65.1：屏保 / 台历常驻入口；设置与关于仍保持组末位。
      this.MobileMoreMenuItem('screenSaver', 'screenSaver', '屏保 / 台历', true, (): void => {
        this.onOpenScreenSaver();
      })
      this.MobileMoreMenuItem('settings', 'settings', '设置与关于', true, (): void => {
        this.onOpenSettings();
      })
    }
    .width('100%')
    .padding({ top: Space.s1, bottom: Space.s1, left: Space.s2, right: Space.s2 })
    .border({ width: { top: 1 }, color: $r('app.color.line') })
  }

  /** v1.31 31.2：单屏菜单图标行——20 线稿 + body 文本 + 48 行高 + hover --nav 底；文本过长省略；31.5 禁用 40% */
  @Builder
  MobileMoreMenuItem(action: string, icon: string, label: string, isEnabled: boolean, onTap: () => void) {
    Row({ space: Space.s3 }) {
      Icon(icon, Space.s5, $r('app.color.text_secondary'))
      Text(label)
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .backgroundColor(this.mobileMoreHoveredAction === action
      ? $r('app.color.bg_secondary') : Color.Transparent)
    .opacity(isEnabled ? 1 : 0.4)
    .enabled(isEnabled)
    .focusable(true)
    .onHover((isHover: boolean): void => {
      this.mobileMoreHoveredAction = isHover && isEnabled ? action : '';
    })
    .onClick((): void => {
      this.onMenuOpenChange(false);
      onTap();
    })
    .accessibilityText(label)
  }

  /** v1.58 / v1.67：「⋯」应用组的写作统计行，行尾显示连写天数。 */
  @Builder
  MobileMoreStatsItem() {
    Row({ space: Space.s3 }) {
      Icon('flame', Space.s5, $r('app.color.text_secondary'))
      Text('写作统计')
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.statsScanning || this.statsFailed
        ? '…' : '连写 ' + this.statsStreakDays.toString() + ' 天')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .maxLines(1)
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .backgroundColor(this.mobileMoreHoveredAction === 'stats'
      ? $r('app.color.bg_secondary') : Color.Transparent)
    .focusable(true)
    .onHover((isHover: boolean): void => {
      this.mobileMoreHoveredAction = isHover ? 'stats' : '';
    })
    .onClick((): void => {
      this.onMenuOpenChange(false);
      this.onOpenStats();
    })
    .accessibilityText('写作统计')
  }

  /** v1.31 31.3：分段按钮——选择后立即生效并关闭菜单（沿用 v1.7 行为） */
  @Builder
  MobileMoreSegButton(mode: EditorExperienceMode, label: string) {
    Text(label)
      .fontSize(FontSize.body2)
      .fontWeight(this.experienceMode === mode ? 600 : 400)
      .fontColor(this.experienceMode === mode ? $r('app.color.brand') : $r('app.color.text_primary'))
      .textAlign(TextAlign.Center)
      .height(Space.s10)
      .padding({ left: Space.s4, right: Space.s4 })
      .borderRadius(Radius.full)
      .backgroundColor(this.experienceMode === mode ? $r('app.color.brand_bg') : Color.Transparent)
      .focusable(true)
      .accessibilityText(label + (this.experienceMode === mode ? '，已选中' : ''))
      .onClick((): void => {
        this.onMenuOpenChange(false);
        this.onSelectExperience(mode);
      })
  }

  /** v1.31 31.4：同步到 Git——待推送为 --blue 底圆形计数徽标（与顶栏角标一致），读屏「N 个提交待推送」 */
  @Builder
  MobileMoreGitSyncItem() {
    Row({ space: Space.s3 }) {
      Icon('sync', Space.s5, $r('app.color.text_secondary'))
      Text('同步到 Git')
        .fontSize(FontSize.body1)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.gitAheadCommitCount > 0) {
        Text(this.gitAheadLabel)
          .fontSize(FontSize.caption)
          .fontWeight(Weight.semibold)
          .lineHeight(Space.s5)
          .fontColor($r('app.color.on_brand'))
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: Space.s5 })
          .padding({ left: Space.s1, right: Space.s1 })
          .borderRadius(Radius.full)
          .backgroundColor($r('app.color.brand'))
          .accessibilityText(this.gitAheadCommitCount.toString() + ' 个提交待推送')
      }
    }
    .width('100%')
    .height(Size.touch)
    .padding({ left: Space.s3, right: Space.s3 })
    .borderRadius(Radius.control)
    .backgroundColor(this.mobileMoreHoveredAction === 'sync'
      ? $r('app.color.bg_secondary') : Color.Transparent)
    .focusable(true)
    .onHover((isHover: boolean): void => {
      this.mobileMoreHoveredAction = isHover ? 'sync' : '';
    })
    .onClick((): void => {
      this.onMenuOpenChange(false);
      this.onOpenGitSync();
    })
    .accessibilityText('同步到 Git')
    .accessibilityTextHint(this.gitAheadCommitCount > 0
      ? '有 ' + this.gitAheadCommitCount.toString() + ' 个提交待推送' : '打开 Git 同步窗口')
  }
}
