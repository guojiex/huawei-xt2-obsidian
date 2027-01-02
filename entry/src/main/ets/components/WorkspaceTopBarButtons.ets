/**
 * 顶栏原子按钮组（v2.120 从 Index 的 NoteNavigationToggleButton / FocusModeButton /
 * ReferencePaneButton / QuickNoteButton / WorkspaceLayoutButton / GitAheadBadge /
 * GitSyncButton @Builder 下沉）。
 * 专注 / 双栏 / 一键新建 / Git 同步的业务与状态真源仍由 Index 持有；
 * 各组件只收 @Prop 并上抛意图，视觉、a11y、id 与门控不变。
 */
import { Icon } from '../common/Icons';
import { FontSize, Radius, Size, Space } from '../common/Tokens';

@Component
export struct WorkspaceNavigationButton {
  onHamburger: () => void = (): void => {};

  build() {
    Row() {
      Icon('menu', Space.s5, $r('app.color.text_secondary'))
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(Color.Transparent)
    .focusable(true)
    .id('workspace-navigation-button')
    .accessibilityText('展开或收起笔记列表')
    .onClick((): void => {
      this.onHamburger();
    })
  }
}

@Component
export struct WorkspaceLayoutButtons {
  @Prop canToggleFocus: boolean = false;
  @Prop focused: boolean = false;
  @Prop referenceShown: boolean = false;
  @Prop singleScreen: boolean = false;
  onToggleFocus: () => void = (): void => {};
  onToggleReference: () => void = (): void => {};

  @Builder
  FocusModeButton() {
    Row() {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，图标名+色必须走 if 分支，不能写成三元实参
      if (this.focused) {
        Icon('columns', Space.s5, $r('app.color.brand'))
      } else {
        Icon('focus', Space.s5, $r('app.color.text_secondary'))
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(this.focused ? $r('app.color.brand_bg') : Color.Transparent)
    .accessibilityText(this.focused ? '退出专注模式' : '进入专注模式')
    .accessibilityTextHint(this.focused ? '恢复目录和参考栏' : '隐藏目录和参考栏，聚焦当前笔记')
    .onClick((): void => {
      this.onToggleFocus();
    })
  }

  @Builder
  ReferencePaneButton() {
    Row() {
      // L-7/Z2：全局 @Builder 按值实参不随状态刷新，选中色必须走 if 分支，不能写成三元实参
      if (this.referenceShown) {
        Icon('columns', Space.s5, $r('app.color.brand'))
      } else {
        Icon('columns', Space.s5, $r('app.color.text_secondary'))
      }
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(this.referenceShown ? $r('app.color.brand_bg') : Color.Transparent)
    .accessibilityText(this.referenceShown ? '关闭双栏' : '打开双栏')
    .accessibilityTextHint('显示或收起右侧参考栏')
    .onClick((): void => {
      this.onToggleReference();
    })
  }

  build() {
    if (this.canToggleFocus) {
      this.FocusModeButton()
    } else if (!this.singleScreen) {
      this.ReferencePaneButton()
    }
  }
}

/**
 * v2.82 82.2（D5）：顶栏常驻「新建笔记」按钮，单屏 / 双栏 / 三栏笔记视图都显示，
 * 位置在 WorkspaceLayoutButton / 更多菜单之前。图标用 Icons.ets 既有 `plus`，
 * 热区沿用顶栏 IconButton 的 Size.touch，颜色只用 token；库不可用 / 创建中禁用并说明。
 */
@Component
export struct WorkspaceQuickNoteButton {
  @Prop dimmed: boolean = false;
  @Prop hint: string = '';
  onTap: () => void = (): void => {};

  build() {
    Row() {
      Icon('plus', Space.s5, $r('app.color.text_secondary'))
    }
    .width(Size.touch)
    .height(Size.touch)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.icon)
    .backgroundColor(Color.Transparent)
    .opacity(this.dimmed ? 0.4 : 1)
    .onClick((): void => {
      this.onTap();
    })
    .id('quick-note-button')
    .accessibilityText('新建笔记')
    .accessibilityTextHint(this.hint)
  }
}

@Component
export struct WorkspaceGitAheadBadge {
  @Prop count: number = 0;
  @Prop label: string = '';

  build() {
    if (this.count > 0) {
      Text(this.label)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.on_brand'))
        .padding({ left: Space.s1, right: Space.s1, top: Space.s1, bottom: Space.s1 })
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.brand'))
    }
  }
}

@Component
export struct WorkspaceGitSyncButton {
  @Prop aheadCount: number = 0;
  @Prop aheadLabel: string = '';
  onOpenGitSync: () => void = (): void => {};

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Row() {
        Icon('sync', Space.s5, $r('app.color.text_secondary'))
      }
      .width(Size.touch)
      .height(Size.touch)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Radius.icon)
      WorkspaceGitAheadBadge({ count: this.aheadCount, label: this.aheadLabel })
    }
    .width(Size.touch)
    .height(Size.touch)
    .onClick((): void => {
      this.onOpenGitSync();
    })
    .id('git-sync-button')
    // v1.10 读屏：纯图标按钮补名称与待推送状态
    .accessibilityText('Git 同步')
    .accessibilityTextHint(this.aheadCount > 0
      ? '有 ' + this.aheadCount.toString() + ' 个提交待推送' : '打开同步窗口')
  }
}
