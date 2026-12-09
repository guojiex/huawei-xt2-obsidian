/**
 * VaultDialogs.ets —— 库操作三对话框（新建 / 改名 / 删除确认，结构照原型 confirm 层）
 *
 * 文案铁律（spec FR-011）：删除弹窗必须明示「不可逆 / 无法恢复」；
 * 绝不出现「建议先导出备份」——zip 导出未实现，写了就是骗用户。
 *
 * 消毒与重名预览共用 model 层同一套逻辑（Vault.sanitizeVaultName +
 * VaultRegistry.uniqueVaultId），对话框与注册表不各写一份，避免两处漂移。
 *
 * 视觉全部走 token（v0.2 §3.5）：数值用 common/Tokens.ets，颜色用
 * $r('app.color.*')（base|dark 两套资源，深色模式自动切换）。
 */
import { UIUtils } from '@kit.ArkUI';
import { sanitizeVaultName } from '../model/Vault';
import { VaultRegistry } from '../model/VaultRegistry';
import {
  CLOUD_OPTION_DISABLED_HINT,
  CLOUD_STORAGE_CLOUD,
  CLOUD_STORAGE_LOCAL,
  CloudStorageChoice,
  cloudCreateDialogDescription,
  cloudCreateDialogTitle,
  cloudCreateDirPrefix,
  cloudStorageLabel
} from '../model/CloudUiText';
import { Space, Radius, FontSize, Size, Weight } from '../common/Tokens';
import { UtilityDialogAction, UtilityDialogShell } from './UtilityDialogShell';

/** 非法字符提示（新建/改名共用，照原型 updateHint 文案） */
const BAD_NAME_HINT: string = '名称不能为空，也不能只由 / \\ : * ? " < > | 组成';

/**
 * 新建库对话框（v2.38 38.4）：TextInput + 存储位置段选（本机 / 华为云空间）+
 * 消毒结果与目标路径实时预览 + 空名禁用确认。
 *
 * 段选只在 showStorageChoice=true（特性开关打开）时渲染；关闭态与 v2.38 前完全一致，
 * 默认本机。云空间选项是否可点再由 cloudOptionEnabled 决定（未开通态禁用 + title 提示）。
 * 改名 / 删除对话框不使用本结构，存储位置一经创建不可改（设计 §4）。
 */
@CustomDialog
export struct CreateVaultDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 特性开关：关闭时不渲染存储位置段选，行为回退为只建本地库。 */
  @Prop showStorageChoice: boolean = false;
  /** 云空间段选项是否可点（开通态 true；未开通 false，禁用 + 提示）。 */
  @Prop cloudOptionEnabled: boolean = false;
  /** 预选存储位置（云同步页「新建云空间库」进入时为 cloud；常规入口默认 local）。 */
  @Prop initialStorage: CloudStorageChoice = CLOUD_STORAGE_LOCAL;
  @State rawName: string = '';
  @State storage: CloudStorageChoice = CLOUD_STORAGE_LOCAL;

  aboutToAppear(): void {
    // @State 不能直接用 @Prop 初始化，在生命周期里承接预选值。
    this.storage = this.initialStorage;
  }
  /** 确认回调（传原始输入与存储位置；注册表侧统一消毒——单一真源） */
  onConfirm: (name: string, storage: CloudStorageChoice) => void =
    (name: string, storage: CloudStorageChoice) => {};

  private sanitized(): string {
    return sanitizeVaultName(this.rawName);
  }

  private isCloud(): boolean {
    return this.storage === CLOUD_STORAGE_CLOUD;
  }

  /** 实时预览：消毒结果 + 目标路径（重名自动加后缀，原型行为），前缀随存储位置切换。 */
  private hintText(): string {
    const s: string = this.sanitized();
    if (s.length === 0) {
      return BAD_NAME_HINT;
    }
    const id: string = VaultRegistry.get().uniqueVaultId(s, '');
    const prefix: string = cloudCreateDirPrefix(this.storage);
    if (id !== s) {
      return '目录：' + prefix + id + '（与现有库重名，已自动加后缀）';
    }
    return '目录：' + prefix + id;
  }

  private confirm(): void {
    if (this.sanitized().length === 0) {
      return; // 空名禁用确认（双保险：按钮已 disabled）
    }
    this.controller?.close();
    this.onConfirm(this.rawName, this.storage);
  }

  @Builder
  StorageTab(choice: CloudStorageChoice) {
    Text(cloudStorageLabel(choice))
      .fontSize(FontSize.body3)
      .fontWeight(this.storage === choice ? Weight.medium : FontWeight.Normal)
      .fontColor(this.storage === choice ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .height(Size.buttonH)
      .layoutWeight(1)
      .padding({ left: Space.s2, right: Space.s2 })
      .textAlign(TextAlign.Center)
      .borderRadius(Radius.full)
      .backgroundColor(this.storage === choice ? $r('app.color.bg_card') : Color.Transparent)
      .enabled(choice !== CLOUD_STORAGE_CLOUD || this.cloudOptionEnabled)
      .opacity(choice === CLOUD_STORAGE_CLOUD && !this.cloudOptionEnabled ? 0.5 : 1)
      .id('vault-create-storage-' + choice)
      .onClick(() => {
        this.storage = choice;
      })
  }

  @Builder
  DialogContent() {
    Column() {
      Text(cloudCreateDialogDescription(this.storage))
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .margin({ top: Space.s2, bottom: Space.s3 })
      if (this.showStorageChoice) {
        Row({ space: Space.s1 }) {
          this.StorageTab(CLOUD_STORAGE_LOCAL)
          // 未开通态：云空间项仍占位展示但禁用（StorageTab 内 enabled/opacity 处理），
          // 容器 title 承载系统设置引导（设计 §4：title 提示「需先在系统设置中开启…」）。
          this.StorageTab(CLOUD_STORAGE_CLOUD)
        }
        .width('100%')
        .padding(Space.s1)
        .borderRadius(Radius.full)
        .backgroundColor($r('app.color.bg_secondary'))
        .margin({ bottom: Space.s3 })
        .accessibilityText(this.cloudOptionEnabled ? '' : CLOUD_OPTION_DISABLED_HINT)
      }
      TextInput({ placeholder: '库名称' })
        .height(Size.buttonH)
        .fontSize(FontSize.body2)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .padding({ left: Space.s3, right: Space.s3 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.control)
        .id('vault-create-input')
        .onChange((value: string) => {
          this.rawName = value;
        })
      Text(this.hintText())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ top: Space.s2 })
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '创建'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.sanitized().length > 0), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: cloudCreateDialogTitle(this.storage),
      closeLabel: '关闭新建知识库',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}

/** 改名对话框：同新建结构，预填现名；预览 vaults/旧 → vaults/新 */
@CustomDialog
export struct RenameVaultDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 预填现名（= 当前 id，由 Index 在拉起时传入） */
  initialName: string = '';
  @State rawName: string = '';
  onConfirm: (name: string) => void = (name: string) => {};

  private sanitized(): string {
    return sanitizeVaultName(this.rawName);
  }

  /** 实时预览：改名前后路径对照（改名场景下自己原名不算重名） */
  private hintText(): string {
    const s: string = this.sanitized();
    if (s.length === 0) {
      return BAD_NAME_HINT;
    }
    const id: string = VaultRegistry.get().uniqueVaultId(s, this.initialName);
    if (id !== s) {
      return 'vaults/' + this.initialName + ' → vaults/' + id + '（与现有库重名，已自动加后缀）';
    }
    return 'vaults/' + this.initialName + ' → vaults/' + id;
  }

  private confirm(): void {
    if (this.sanitized().length === 0) {
      return;
    }
    this.controller?.close();
    this.onConfirm(this.rawName);
  }

  @Builder
  DialogContent() {
    Column() {
      Text('目录名一起改，库内的笔记不受影响。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      TextInput({ text: this.initialName, placeholder: '库名称' })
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
      Text(this.hintText())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ top: Space.s2 })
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '保存'), 'primary', this.singleScreen, UIUtils.makeBinding<boolean>(() => this.sanitized().length > 0), (): void => {
        this.confirm();
      })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '重命名「' + this.initialName + '」',
      closeLabel: '关闭重命名知识库',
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
 * 删除确认对话框（spec FR-011）：
 * 标题「删除本地笔记？」+ 不可逆/无法恢复明示 + vaults/<id> 路径展示；
 * 不出现「建议先导出备份」（zip 导出未实现）。
 */
@CustomDialog
export struct DeleteVaultDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待删库 id（= 目录名 = 显示名，由 Index 在拉起时传入） */
  vaultId: string = '';
  isExternal: boolean = false;
  onConfirm: () => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm();
  }

  @Builder
  DialogContent() {
    Column() {
      Text(this.isExternal
        ? '仅移除曜石笔记中的关联和本地私有数据；原目录与其中的文件会保留。其他应用仍可使用原目录。'
        : '将永久删除该库的全部笔记，以及该库的 Agent 对话（含归档和未发送草稿）、运行记录及撤销数据；不会删除远端 Git 仓库。此操作无法撤销。正在运行的 Agent 会阻止删除。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      Text(this.isExternal ? this.vaultId : 'vaults/' + this.vaultId)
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => this.isExternal ? '解除关联' : '确认删除'), 'danger',
        this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.confirm();
        })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: this.isExternal ? '解除外部目录关联？' : '删除本地笔记？',
      closeLabel: this.isExternal ? '关闭解除关联确认' : '关闭删除知识库确认',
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
 * 转为本地库确认对话框（v2.12）：默认软降级（保留 .git 本地历史）；
 * 勾选后 best-effort 删除 .git。文案铁律（FR-011）：删除部分明示不可恢复，
 * 不出现备份话术。
 */
@CustomDialog
export struct DowngradeVaultDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待降级 Git 库 id（由 Index 在拉起时传入） */
  vaultId: string = '';
  /** 待降级 Git 库远端地址（展示用，未配置时隐藏该行） */
  remote: string = '';
  @State removeGit: boolean = false;
  onConfirm: (removeGit: boolean) => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm(this.removeGit);
  }

  @Builder
  DialogContent() {
    Column() {
      Text('转为本地库后将停止同步：不再出现在同步入口，也不再有待推送角标；笔记内容保持不变。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      Text(this.remote)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.icon)
        .margin({ bottom: Space.s3 })
        .visibility(this.remote.length > 0 ? Visibility.Visible : Visibility.None)
      Row() {
        Checkbox().id('vault-downgrade-remove-git')
          .select(this.removeGit)
          .selectedColor($r('app.color.brand'))
          .onChange((value: boolean) => {
            this.removeGit = value;
          })
        Text('同时删除 Git 历史（.git）')
          .fontSize(FontSize.body3)
          .fontColor($r('app.color.text_primary'))
          .margin({ left: Space.s2 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      if (this.removeGit) {
        Text('未推送的本地提交将随 .git 一并删除，不可恢复；远端仓库不受影响。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.warning'))
          .margin({ top: Space.s1, bottom: Space.s2 })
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '转为本地库'), 'primary',
        this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.confirm();
        })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '转为本地库？',
      closeLabel: '关闭转为本地库确认',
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
 * 升回 Git 库确认对话框（v2.18）：v2.12 软降级的库（remote 字段保留）弹回 type='git'。
 * 只翻注册表；笔记文件与 mtime 零改动。文案明示 .git 已删时需先重新关联远端。
 */
@CustomDialog
export struct UpgradeVaultDialog {
  controller?: CustomDialogController;
  @Prop singleScreen: boolean = false;
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  /** 待升回本地库 id（由 Index 在拉起时传入） */
  vaultId: string = '';
  /** 保留的远端地址（展示用，未配置时隐藏该行） */
  remote: string = '';
  onConfirm: () => void = () => {};

  private confirm(): void {
    this.controller?.close();
    this.onConfirm();
  }

  @Builder
  DialogContent() {
    Column() {
      Text('升回后恢复 Git 同步：重新出现在同步入口，待推送角标与分享的远端链接一并恢复；笔记内容保持不变。'
        + '若降级时清理过本地 Git 历史（.git），首次同步前需在同步页重新关联远端；远端仓库不受影响。')
        .fontSize(FontSize.body3)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: Space.s2, bottom: Space.s3 })
      Text('vaults/' + this.vaultId)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.icon)
        .margin({ bottom: Space.s3 })
      Text(this.remote)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .padding({ left: Space.s2, right: Space.s2, top: Space.s1, bottom: Space.s1 })
        .backgroundColor($r('app.color.bg_secondary'))
        .borderRadius(Radius.icon)
        .margin({ bottom: Space.s3 })
        .visibility(this.remote.length > 0 ? Visibility.Visible : Visibility.None)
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
      UtilityDialogAction(UIUtils.makeBinding<string>(() => '升回 Git 库'), 'primary',
        this.singleScreen, UIUtils.makeBinding<boolean>(() => true), (): void => {
          this.confirm();
        })
    }
    .width('100%')
    .justifyContent(this.singleScreen ? FlexAlign.SpaceBetween : FlexAlign.End)
  }

  build() {
    UtilityDialogShell({
      title: '升回 Git 库？',
      closeLabel: '关闭升回 Git 库确认',
      singleScreen: this.singleScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      onClose: (): void => { this.controller?.close(); },
      content: (): void => { this.DialogContent(); },
      footer: (): void => { this.DialogFooter(); }
    })
  }
}
