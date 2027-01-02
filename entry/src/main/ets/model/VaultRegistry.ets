/**
 * VaultRegistry.ets —— 库注册表（单例）：CRUD + 当前库 + preferences 持久化
 *
 * 设计依据（plan.md R3 / R5 / R7）：
 * - 注册表存 preferences 单 key JSON（mvp_design.md §4.5「MVP 存 preferences，app.db 是 v2 的事」），
 *   自带落盘，本版本无需 AtomicFile；
 * - 删库先递归移除子项，最后对空目录调用 fileIo.rmdirSync；
 * - 改名/删除遵循「文件系统操作成功后才改注册表」——失败即回滚到未动状态，禁止半状态；
 * - 消毒与重名规则收口在 model 层（Vault.sanitizeVaultName + 本类 uniqueVaultId），
 *   新建/改名/对话框共用同一套逻辑，避免两处漂移。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import fileIo from '@ohos.file.fs';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DEFAULT_VAULT_ID, sanitizeVaultName, VaultEntry } from './Vault';
import { VaultPathResolver } from './VaultPathResolver';
import { VaultAccess } from './VaultAccess';
import { createExternalVaultAccess, createSandboxVaultAccess, createCloudVaultAccess } from './VaultAccessDevice';
import { SearchVaultRegistry } from './SearchStore';
import { CLOUD_ROOT_KIND, cloudFactoryDecision, cloudStorageOptionEnabled } from './CloudFeature';

const REG_DOMAIN: number = 0x0001;
const REG_TAG: string = 'VaultRegistry';

/** 导入中临时库 id 的后缀（单一真源）：clone 先落 `<id>__importing`，成功后 rename 到正式 id。 */
export const GIT_IMPORTING_SUFFIX: string = '__importing';

/** 注册表持久化结构（JSON 存 preferences 单 key，plan.md R3）。 */
interface VaultRegistryState {
  vaults: VaultEntry[];
  currentVaultId: string;
  initialNotePath?: string;
}

/** JSON.parse 的原始载体：解析结果先落此类型，经 typeof 校验后才拷入严格模型。 */
interface VaultRegistryRaw {
  vaults?: Object[];
  currentVaultId?: Object;
  initialNotePath?: Object;
}

/** 单个库条目的原始（未校验）形态。 */
interface VaultEntryRaw {
  id?: Object;
  vaultKey?: Object;
  type?: Object;
  createdAt?: Object;
  remote?: Object;
  branch?: Object;
  pushBranch?: Object;
  authUsername?: Object;
  lastSyncAt?: Object;
  rootKind?: Object;
  rootUri?: Object;
  grantedAt?: Object;
}

export class VaultRegistry implements SearchVaultRegistry {
  private static instance: VaultRegistry | null = null;

  /** preferences 实例名（单一真源，plan.md Data Model）。 */
  static readonly PREF_NAME: string = 'vault_registry';
  /** 注册表 JSON 所在 key（单一真源）。 */
  private readonly PREF_KEY: string = 'vault_registry_json';

  private context: common.UIAbilityContext;
  private resolver: VaultPathResolver;
  private store: preferences.Preferences | null = null;
  private state: VaultRegistryState = { vaults: [], currentVaultId: '' };
  private initialized: boolean = false;
  private vaultKeySerial: number = 0;
  /** vaultId → VaultAccess 的缓存（只缓存 accessor，不缓存 fd）。 */
  private accessCache: Map<string, VaultAccess> = new Map<string, VaultAccess>();

  private constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.resolver = new VaultPathResolver(context);
  }

  /**
   * 创建单例并初始化（在 EntryAbility.onWindowStageCreate 中调用，先于 UI 加载）。
   * 幂等：重复调用不会重复初始化。
   */
  static initialize(context: common.UIAbilityContext): VaultRegistry {
    if (VaultRegistry.instance === null) {
      VaultRegistry.instance = new VaultRegistry(context);
    }
    VaultRegistry.instance.init();
    return VaultRegistry.instance;
  }

  /** 取已初始化的单例（UI 层使用；initialize 必须已调用过）。 */
  static get(): VaultRegistry {
    if (VaultRegistry.instance === null) {
      throw new Error('VaultRegistry 未初始化：请先在 EntryAbility 中调用 initialize');
    }
    return VaultRegistry.instance;
  }

  /** 加载/创建注册表；全新安装创建空白个人库并进入该库（v1.82 起不再预置教程样例库）。 */
  private init(): void {
    if (this.initialized) {
      return;
    }
    try {
      this.store = preferences.getPreferencesSync(this.context, { name: VaultRegistry.PREF_NAME });
    } catch (error) {
      hilog.error(REG_DOMAIN, REG_TAG, 'getPreferencesSync 失败');
      this.store = null;
    }
    const rawJson: string = this.store !== null ? (this.store.getSync(this.PREF_KEY, '') as string) : '';
    const loaded: VaultRegistryState | null = this.parseState(rawJson);
    if (loaded !== null) {
      this.state = loaded;
      // 自愈：沙箱目录被清理等极端情况下按注册表补建目录，保证库模型完整
      this.ensureVaultDirs();
      this.ensureCurrentValid();
      this.persist();
    } else {
      // 无注册表时按全新安装处理；保留失去注册表时的已有内容（目录不删不改）。
      this.state = { vaults: [], currentVaultId: '' };
      this.createInitialVaults();
    }
    this.recoverGitImportResidues();
    this.initialized = true;
  }

  /** 首装教程笔记路径；仅既有安装的历史标记，新安装不再赋值（v1.82）。 */
  firstInstallNotePath(): string {
    return typeof this.state.initialNotePath === 'string' ? this.state.initialNotePath : '';
  }

  /** 教程笔记成功打开并保存工作区后清除首装标记。 */
  markFirstInstallNoteOpened(): boolean {
    if (this.state.initialNotePath === undefined) {
      return true;
    }
    const initialNotePath: string = this.state.initialNotePath;
    this.state.initialNotePath = undefined;
    if (this.persist()) {
      return true;
    }
    this.state.initialNotePath = initialNotePath;
    return false;
  }

  /** 库列表（返回拷贝，调用方改动不影响注册表内部状态）。 */
  list(): VaultEntry[] {
    const copy: VaultEntry[] = [];
    for (let i = 0; i < this.state.vaults.length; i++) {
      const v: VaultEntry = this.state.vaults[i];
      const item: VaultEntry = { id: v.id, vaultKey: v.vaultKey, type: v.type, createdAt: v.createdAt };
      if (v.remote !== undefined) {
        item.remote = v.remote;
      }
      if (v.branch !== undefined) {
        item.branch = v.branch;
      }
      if (v.type === 'git') {
        item.pushBranch = v.pushBranch ?? 'xt2';
      }
      if (v.pushBranch !== undefined) {
        item.pushBranch = v.pushBranch;
      }
      if (v.authUsername !== undefined) {
        item.authUsername = v.authUsername;
      }
      if (v.lastSyncAt !== undefined) {
        item.lastSyncAt = v.lastSyncAt;
      }
      if (v.rootKind !== undefined) {
        item.rootKind = v.rootKind;
      }
      if (v.rootUri !== undefined) {
        item.rootUri = v.rootUri;
      }
      if (v.grantedAt !== undefined) {
        item.grantedAt = v.grantedAt;
      }
      copy.push(item);
    }
    return copy;
  }

  /** 当前库 id。 */
  currentId(): string {
    return this.state.currentVaultId;
  }

  /** UIAbilityContext 转发（给需要 preferences 的子系统用，避免各处重复取 context） */
  abilityContext(): common.UIAbilityContext {
    return this.context;
  }

  /** Reload the just-restored registry and discard accessors bound to the previous library set. */
  reloadAfterBackupRestore(): void {
    const store: preferences.Preferences = preferences.getPreferencesSync(this.context, { name: VaultRegistry.PREF_NAME });
    const rawJson: string = store.getSync(this.PREF_KEY, '') as string;
    const loaded: VaultRegistryState | null = this.parseState(rawJson);
    if (loaded === null) {
      throw new Error('恢复后的知识库注册信息无效；已保留恢复记录供下次启动修复。');
    }
    this.store = store;
    this.state = loaded;
    this.accessCache.clear();
    this.ensureVaultDirs();
    this.ensureCurrentValid();
    this.persist();
  }

  /** 当前库条目（不存在/列表空时返回 null）。 */
  currentEntry(): VaultEntry | null {
    return this.findEntry(this.state.currentVaultId);
  }

  /** 按库 id 查条目（不存在时返回 null）。 */
  entryById(id: string): VaultEntry | null {
    return this.findEntry(id);
  }

  /** 当前库是否为 Git 库（无当前库时返回 false）。 */
  currentIsGitVault(): boolean {
    const entry: VaultEntry | null = this.currentEntry();
    return entry !== null && entry.type === 'git';
  }

  /* ----------------------------------------------------------------------- */
  /* v1.5：库访问层（沙箱 / 外部授权目录的统一入口）                          */
  /* ----------------------------------------------------------------------- */

  /**
   * 取某个库的 VaultAccess —— **这是 15.3 之后所有文件读写的唯一入口**。
   *
   * 为什么上层不许再碰 `vaultDirOf` / `absoluteIn`：外部授权目录给不出绝对路径
   * （Picker 只给 `file://docs/...` 这种 URI，`listFileSync` 收 URI 直接报
   * 13900002，见 api_notes T3）。差异全部关在 VaultAccess 的两个实现里，上层
   * 拿到什么 kind 都照同一个接口用。
   *
   * 缓存的是「低值 accessor」而不是 fd：真正的目录 fd 每次调用现开现关
   * （DeviceExternalFdSource），避免跨应用重启后拿着失效 fd 报莫名其妙的 EBADF。
   */
  accessFor(id: string): VaultAccess {
    const cached: VaultAccess | undefined = this.accessCache.get(id);
    if (cached !== undefined) {
      return cached;
    }
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在: ' + id);
    }
    if (this.isExternalEntry(entry)) {
      const externalAccess: VaultAccess = createExternalVaultAccess(entry.rootUri as string);
      this.accessCache.set(id, externalAccess);
      return externalAccess;
    }
    // 云库分流（v2.38 · 38.2）：特性开关关闭时遇到历史 cloud 条目必须显式报错，
    // 绝不能退回沙箱路径静默读错目录（cloudFileDir 与 filesDir 是两棵不同的根）。
    const cloudDecision: 'cloud' | 'block' | 'other' = cloudFactoryDecision(entry.rootKind);
    if (cloudDecision === 'block') {
      throw new Error('当前版本未启用华为云空间库，无法打开该库: ' + id);
    }
    const created: VaultAccess = cloudDecision === 'cloud' ?
      createCloudVaultAccess(this.resolver, entry.id) :
      createSandboxVaultAccess(this.resolver, entry.id);
    this.accessCache.set(id, created);
    return created;
  }

  /** 当前库的 VaultAccess（currentVaultId 为空时抛错，调用方需保证已选库）。 */
  currentAccess(): VaultAccess {
    return this.accessFor(this.state.currentVaultId);
  }

  /** 扔掉缓存的 accessor：删库、改名、重新授权后必须调，否则会拿着旧的 URI 干活。 */
  forgetAccess(id: string): void {
    if (this.accessCache.has(id)) {
      this.accessCache.delete(id);
    }
  }

  /** 外部库的判定收口：三个字段必须齐活，缺一个就当沙箱处理（见 parseState 的同款守卫）。 */
  private isExternalEntry(entry: VaultEntry): boolean {
    return entry.rootKind === 'external' && typeof entry.rootUri === 'string' && entry.rootUri.length > 0;
  }

  /** 稳定的库身份，用于库改名后继续定位库外 Agent 私有数据。 */
  vaultKeyOf(id: string): string {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在: ' + id);
    }
    return entry.vaultKey;
  }

  /** 切换当前库（切库后上下文归零是允许的，spec.md FR-012）。 */
  setCurrent(id: string): void {
    if (this.findEntry(id) === null) {
      throw new Error('目标库不存在，无法切换: ' + id);
    }
    if (this.state.currentVaultId === id) {
      return;
    }
    this.state.currentVaultId = id;
    this.persist();
  }

  /**
   * 新建本地库：消毒 → 重名加 -2/-3 → mkdir → 入表 → 持久化。
   * 消毒结果为空 → 抛错（UI 层应提前禁用确认按钮，此处为兜底）。
   */
  createLocal(name: string): VaultEntry {
    const sanitized: string = sanitizeVaultName(name);
    if (sanitized.length === 0) {
      throw new Error('库名不能为空，也不能只由 / \\ : * ? " < > | 等字符组成');
    }
    const id: string = this.uniqueVaultId(sanitized, '');
    this.ensureVaultsRoot();
    const dirPath: string = this.resolver.vaultDir(id);
    if (!fileIo.accessSync(dirPath)) {
      // mkdir 失败会抛错 → 不入表，无半状态
      fileIo.mkdirSync(dirPath);
    }
    const entry: VaultEntry = { id: id, vaultKey: this.newVaultKey(), type: 'local', createdAt: Date.now() };
    this.state.vaults.push(entry);
    this.persist();
    return entry;
  }

  /**
   * 新建云空间协同库（v2.38 · 38.2）。
   *
   * 与 createLocal 的唯一差别是根目录：这里在 `cloudFileDir/vaults/<id>` 建目录、
   * 入表时打 rootKind='cloud' 标记。系统随后在文件层自动端云协同（api_notes AN1/AN3），
   * 应用侧不做任何上传动作。
   *
   * 门控：特性开关关闭时直接抛错，确保关闭态零云库创建路径（CloudFeature 编译期开关，
   * 与 UI 段选的 cloudStorageOptionEnabled 双保险）。mkdir 失败则不入表，无半状态。
   */
  createCloudVault(name: string): VaultEntry {
    if (!cloudStorageOptionEnabled()) {
      throw new Error('当前版本未启用华为云空间库，无法新建云空间库');
    }
    const sanitized: string = sanitizeVaultName(name);
    if (sanitized.length === 0) {
      throw new Error('库名不能为空，也不能只由 / \\ : * ? " < > | 等字符组成');
    }
    const id: string = this.uniqueVaultId(sanitized, '');
    this.ensureCloudVaultsRoot();
    const dirPath: string = this.resolver.cloudVaultDir(id);
    if (!fileIo.accessSync(dirPath)) {
      // mkdir 失败会抛错 → 不入表，无半状态；成功后系统接管端云协同
      fileIo.mkdirSync(dirPath, true);
    }
    const entry: VaultEntry = {
      id: id,
      vaultKey: this.newVaultKey(),
      type: 'local',
      createdAt: Date.now(),
      rootKind: CLOUD_ROOT_KIND,
      grantedAt: Date.now()
    };
    this.state.vaults.push(entry);
    this.persist();
    return entry;
  }

  /** 云空间 vaults 根目录补建（对照 ensureVaultsRoot，根换成 cloudVaultsRoot）。 */
  private ensureCloudVaultsRoot(): void {
    const root: string = this.resolver.cloudVaultsRoot();
    if (!fileIo.accessSync(root)) {
      fileIo.mkdirSync(root, true);
    }
  }

  /**
   * 登记导入完成的 Git 库（v0.3 / M3.5）。
   * 前置：库目录已 clone 完成并 rename 到正式 id 位置（调用方保证，此处校验存在性）；
   * 本方法只做入表 + 持久化，不碰文件系统 —— 失败时注册表未动（禁半状态）。
   * remote / branch / authUsername 随注册表存 preferences（非敏感）；令牌只进 Asset Store Kit。
   */
  registerGit(id: string, remote: string, branch: string, authUsername: string): VaultEntry {
    const dirPath: string = this.resolver.vaultDir(id);
    if (this.findEntry(id) !== null) {
      throw new Error('库已登记，拒绝重复登记: ' + id);
    }
    if (!fileIo.accessSync(dirPath)) {
      throw new Error('库目录不存在，拒绝登记: ' + id);
    }
    const entry: VaultEntry = { id: id, vaultKey: this.newVaultKey(), type: 'git', createdAt: Date.now() };
    if (remote.length > 0) {
      entry.remote = remote;
    }
    if (branch.length > 0) {
      entry.branch = branch;
    }
    entry.pushBranch = 'xt2';
    if (authUsername.length > 0) {
      entry.authUsername = authUsername;
    }
    this.state.vaults.push(entry);
    try {
      this.persist(true);
    } catch (error) {
      const err = error as BusinessError;
      this.state.vaults.pop();
      this.persist();
      throw new Error(err.message);
    }
    return entry;
  }

  /**
   * 登记从 ZIP 备份导入完成的本地库（v1.36 36.6）。
   * 前置：内容已解压到以 importingId 命名的临时库目录并 rename 到 id 位置（调用方保证，
   * 沿用 beginGitImport / cleanupGitImport / finishGitImport 的标记机制，此处校验存在性）；
   * 与 registerGit 同构，仅少 git 相关字段；失败时注册表未动（禁半状态）。
   */
  registerImportedLocal(id: string): VaultEntry {
    const dirPath: string = this.resolver.vaultDir(id);
    if (this.findEntry(id) !== null) {
      throw new Error('库已登记，拒绝重复登记: ' + id);
    }
    if (!fileIo.accessSync(dirPath)) {
      throw new Error('库目录不存在，拒绝登记: ' + id);
    }
    const entry: VaultEntry = { id: id, vaultKey: this.newVaultKey(), type: 'local', createdAt: Date.now() };
    this.state.vaults.push(entry);
    try {
      this.persist(true);
    } catch (error) {
      const err = error as BusinessError;
      this.state.vaults.pop();
      this.persist();
      throw new Error(err.message);
    }
    return entry;
  }

  /**
   * 登记用户授权的既有 Markdown 目录（v1.5 15.2）。
   * 这里只保存 URI 元数据；目录读写仍必须经 accessFor()，注册本身不复制或改写用户文件。
   * 调用方须先通过 ExternalVaultAuthorizationService 完成持久授权，并在本方法失败时撤销该授权。
   */
  registerExternal(displayName: string, rootUri: string, grantedAt: number): VaultEntry {
    if (!rootUri.startsWith('file://') || rootUri.length <= 'file://'.length) {
      throw new Error('外部库目录授权 URI 无效');
    }
    if (!Number.isFinite(grantedAt) || grantedAt <= 0) {
      throw new Error('外部库授权时间无效');
    }
    for (let i = 0; i < this.state.vaults.length; i++) {
      const existing: VaultEntry = this.state.vaults[i];
      if (this.isExternalEntry(existing) && existing.rootUri === rootUri) {
        throw new Error('该目录已经关联为知识库');
      }
    }

    const sanitized: string = sanitizeVaultName(displayName);
    if (sanitized.length === 0) {
      throw new Error('目录名称不可用，请为知识库指定名称');
    }
    const access: VaultAccess = createExternalVaultAccess(rootUri);
    const snapshot = access.snapshot();
    let markdownCount: number = 0;
    for (let i = 0; i < snapshot.length; i++) {
      if (!snapshot[i].isDir && snapshot[i].name.toLowerCase().endsWith('.md')) {
        markdownCount++;
      } else if (!snapshot[i].isDir && snapshot[i].name.toLowerCase().endsWith('.markdown')) {
        markdownCount++;
      }
    }
    if (markdownCount === 0) {
      throw new Error('所选目录中没有可见的 Markdown 笔记');
    }

    const id: string = this.uniqueVaultId(sanitized, '');
    const entry: VaultEntry = {
      id: id,
      vaultKey: this.newVaultKey(),
      type: 'local',
      createdAt: Date.now(),
      rootKind: 'external',
      rootUri: rootUri,
      grantedAt: grantedAt
    };
    this.state.vaults.push(entry);
    try {
      this.persist(true);
    } catch (error) {
      this.state.vaults.pop();
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
    this.accessCache.set(id, access);
    return entry;
  }

  /** 记录前台 Git 同步完成时间；不保存令牌或提交内容。 */
  recordGitSync(id: string, timestamp: number): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null || entry.type !== 'git') {
      throw new Error('目标不是已登记的 Git 库: ' + id);
    }
    const previous: number | undefined = entry.lastSyncAt;
    entry.lastSyncAt = timestamp;
    try {
      this.persist(true);
    } catch (error) {
      if (previous === undefined) {
        entry.lastSyncAt = undefined;
      } else {
        entry.lastSyncAt = previous;
      }
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
  }

  /** 保存当前 Git 库的非敏感用户名；令牌仍只由 GitCredentialStore 管理。 */
  updateGitAuthUsername(id: string, username: string): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null || entry.type !== 'git') {
      throw new Error('目标不是已登记的 Git 库: ' + id);
    }
    const previous: string | undefined = entry.authUsername;
    const normalized: string = username.trim();
    if (previous === normalized || (previous === undefined && normalized.length === 0)) {
      return;
    }
    if (normalized.length === 0) {
      entry.authUsername = undefined;
    } else {
      entry.authUsername = normalized;
    }
    try {
      this.persist(true);
    } catch (error) {
      if (previous === undefined) {
        entry.authUsername = undefined;
      } else {
        entry.authUsername = previous;
      }
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
  }

  /** 更新当前库的非敏感推送目标；注册表写失败时恢复内存值。 */
  updateGitPushBranch(id: string, pushBranch: string): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null || entry.type !== 'git') {
      throw new Error('目标不是已登记的 Git 库: ' + id);
    }
    const normalized: string = pushBranch.trim();
    if (normalized.length === 0) {
      throw new Error('推送分支不能为空');
    }
    const previous: string | undefined = entry.pushBranch;
    if (previous === normalized) {
      return;
    }
    entry.pushBranch = normalized;
    try {
      this.persist(true);
    } catch (error) {
      entry.pushBranch = previous;
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
  }

  /**
   * v2.12：Git 库软降级为本地库。只翻 type='local' 并持久化（失败恢复内存再抛错）；
   * remote / branch / pushBranch / authUsername / lastSyncAt 与令牌全部保留（可逆性）。
   * removeGitDir=true 时在注册表落盘成功后 best-effort 删 vaults/<id>/.git：
   * 删除失败不回滚降级，仅返回 false 供调用方提示。
   */
  downgradeGitVaultToLocal(id: string, removeGitDir: boolean): boolean {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在: ' + id);
    }
    if (entry.type !== 'git') {
      throw new Error('目标不是已登记的 Git 库: ' + id);
    }
    entry.type = 'local';
    try {
      this.persist(true);
    } catch (error) {
      entry.type = 'git';
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
    if (!removeGitDir) {
      return true;
    }
    const gitDir: string = this.resolver.vaultDir(id) + '/.git';
    if (!fileIo.accessSync(gitDir)) {
      return true;
    }
    try {
      this.removePathTree(gitDir);
      return true;
    } catch (error) {
      // 隐私红线：注册表日志不携带 err.message（可能含库标识 / 路径）
      hilog.warn(REG_DOMAIN, REG_TAG, 'remove .git failed after downgrade');
      return false;
    }
  }

  /**
   * v2.18：v2.12 软降级的本地库升回 Git 库。前置 type='local' 且 remote 保留；
   * 只翻 type='git' 并持久化（失败恢复内存再抛错），字段与令牌一律不动。
   * .git 缺失（降级时勾删）不在本方法处理——同步页 repositoryState 打开失败 +
   * probeMissingGit 通用判断自动进 v2.10「重新关联远端」卡片态。
   */
  upgradeLocalVaultToGit(id: string): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在: ' + id);
    }
    if (entry.type !== 'local' || entry.remote === undefined) {
      throw new Error('目标不是可升回的本地库: ' + id);
    }
    entry.type = 'git';
    try {
      this.persist(true);
    } catch (error) {
      entry.type = 'local';
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
  }

  /**
   * v2.51 · 51.1：翻转库条目的根类型（'sandbox' ⇄ CLOUD_ROOT_KIND）。
   * 这是库迁移 commit 点的唯一注册表原语：翻 'cloud' 时打 rootKind + grantedAt；
   * 翻回 'sandbox' 时两个字段都清成 undefined——JSON.stringify 落盘时 undefined
   * 字段不写出，与老沙箱条目语义完全一致（parseState 缺字段即按沙箱）。
   * persist 失败恢复内存再抛错（禁半状态）；成功后必须 forgetAccess，
   * 否则调用方拿着绑定旧根的 accessor 继续读写错目录。
   * 幂等：目标态与当前态相同则直接返回。
   */
  flipVaultRootKind(id: string, rootKind: string): void {
    const entry: VaultEntry | null = this.findEntry(id);
    if (entry === null) {
      throw new Error('库不存在: ' + id);
    }
    if (rootKind !== 'sandbox' && rootKind !== CLOUD_ROOT_KIND) {
      throw new Error('不支持的根类型: ' + rootKind);
    }
    if ((entry.rootKind ?? 'sandbox') === rootKind) {
      return;
    }
    const previousRootKind: string | undefined = entry.rootKind;
    const previousGrantedAt: number | undefined = entry.grantedAt;
    if (rootKind === CLOUD_ROOT_KIND) {
      entry.rootKind = CLOUD_ROOT_KIND;
      entry.grantedAt = Date.now();
    } else {
      entry.rootKind = undefined;
      entry.grantedAt = undefined;
    }
    try {
      this.persist(true);
    } catch (error) {
      entry.rootKind = previousRootKind;
      entry.grantedAt = previousGrantedAt;
      this.persist();
      const err = error as BusinessError;
      throw new Error(err.message);
    }
    this.forgetAccess(id);
  }

  /** 在 clone 开始前登记恢复意图；标记目录与库内容分离，不进入 Git 工作树。 */
  beginGitImport(finalId: string, importingId: string): void {
    this.recoverGitImportResidues();
    if (!importingId.startsWith(finalId + GIT_IMPORTING_SUFFIX)) {
      throw new Error('导入临时库 id 不匹配: ' + importingId);
    }
    if (this.idTaken(finalId, '') || this.idTaken(importingId, '')) {
      throw new Error('导入目标已存在，拒绝覆盖');
    }
    this.ensureVaultsRoot();
    const markerRoot: string = this.resolver.gitImportMarkersRoot();
    if (!fileIo.accessSync(markerRoot)) {
      fileIo.mkdirSync(markerRoot);
    }
    const markerDir: string = this.resolver.gitImportMarkerDir(finalId);
    if (fileIo.accessSync(markerDir)) {
      throw new Error('导入恢复标记已存在: ' + finalId);
    }
    fileIo.mkdirSync(markerDir);
    try {
      fileIo.mkdirSync(this.resolver.gitImportTempMarkerDir(finalId, importingId));
    } catch (error) {
      const err = error as BusinessError;
      fileIo.rmdirSync(markerDir);
      throw new Error(err.message);
    }
  }

  /** 失败时仅删除由本次导入标记拥有且尚未登记的目录。清理失败时保留标记供重启恢复。 */
  cleanupGitImport(finalId: string, importingId: string): void {
    const markerDir: string = this.resolver.gitImportMarkerDir(finalId);
    if (!fileIo.accessSync(markerDir)) {
      return;
    }
    if (!importingId.startsWith(finalId + GIT_IMPORTING_SUFFIX)) {
      throw new Error('导入临时库 id 不匹配，拒绝清理: ' + importingId);
    }
    if (!fileIo.accessSync(this.resolver.gitImportTempMarkerDir(finalId, importingId))) {
      throw new Error('导入恢复标记不属于本次导入，拒绝清理');
    }
    if (this.findEntry(importingId) === null) {
      this.removePathTreeIfExists(this.resolver.vaultDir(importingId));
    }
    if (this.findEntry(finalId) === null) {
      this.removePathTreeIfExists(this.resolver.vaultDir(finalId));
    }
    this.removeImportMarker(finalId, importingId);
  }

  /** 登记成功后移除恢复标记；清理异常留给下一次启动重试，不撤销已持久化的库。 */
  finishGitImport(finalId: string, importingId: string): void {
    if (this.findEntry(finalId) === null) {
      throw new Error('Git 导入尚未登记: ' + finalId);
    }
    try {
      this.removeImportMarker(finalId, importingId);
    } catch (error) {
      hilog.warn(REG_DOMAIN, REG_TAG, 'Git 导入标记清理失败，将在下次启动重试');
    }
  }

  /**
   * 库改名 = 改目录名（显示名与目录名不分离，FR-010）。
   * 顺序：先 renameSync 目录，成功后才更新注册表——失败即抛错且注册表未动（禁半状态）。
   * 消毒后与现名相同则无操作直接返回。
   */
  rename(id: string, newName: string): VaultEntry {
    const target: VaultEntry | null = this.findEntry(id);
    if (target === null) {
      throw new Error('库不存在: ' + id);
    }
    const newId: string = this.previewRenameId(id, newName);
    if (newId === id) {
      return target;
    }
    // 外部库的目录是用户的，改名只改「本 App 里怎么称呼它」，一个字节都不往磁盘上动。
    if (!this.isExternalEntry(target)) {
      const oldDir: string = this.resolver.vaultDir(id);
      const newDir: string = this.resolver.vaultDir(newId);
      // 目标名经 uniqueVaultId 保证不存在，不覆盖已有目录（spec.md Edge Cases）
      fileIo.renameSync(oldDir, newDir);
    }
    target.id = newId;
    if (this.state.currentVaultId === id) {
      this.state.currentVaultId = newId;
    }
    this.forgetAccess(id);
    this.persist();
    return target;
  }

  /** 预览改名后实际库 id，供相关本地数据在库目录改名前迁移。 */
  previewRenameId(id: string, newName: string): string {
    if (this.findEntry(id) === null) {
      throw new Error('库不存在: ' + id);
    }
    const sanitized: string = sanitizeVaultName(newName);
    if (sanitized.length === 0) {
      throw new Error('库名不能为空，也不能只由 / \\ : * ? " < > | 等字符组成');
    }
    return this.uniqueVaultId(sanitized, id);
  }

  /**
   * v1.5：外部库的目录树归用户所有，删库**不许动用户文件**（需求 15.5）。
   * 沙箱库照旧递归删目录；外部库只把自己的记录从注册表里摘掉，磁盘上的笔记原封不动
   * ——用户在别的应用里还能照常看到，顶多是本 App 不再记得这个库。
   */
  remove(id: string): void {
    const target: VaultEntry | null = this.findEntry(id);
    if (target === null) {
      throw new Error('库不存在: ' + id);
    }
    const isExternal: boolean = this.isExternalEntry(target);
    if (!isExternal) {
      this.removeVaultTree(id, '');
    }
    const previousVaults: VaultEntry[] = this.state.vaults;
    const previousCurrentVaultId: string = this.state.currentVaultId;
    const kept: VaultEntry[] = [];
    for (let i = 0; i < this.state.vaults.length; i++) {
      if (this.state.vaults[i].id !== id) {
        kept.push(this.state.vaults[i]);
      }
    }
    this.state.vaults = kept;
    if (this.state.currentVaultId === id) {
      // 删除当前库 → 回落列表第一个；空列表为理论不可达，仍以空串兜底（spec.md Edge Cases）
      this.state.currentVaultId = this.state.vaults.length > 0 ? this.state.vaults[0].id : '';
    }

    if (isExternal) {
      // 外部授权已由调用方先释放。先确保解除关联确实写入 Preferences，再删除沙箱私有数据；
      // 落盘失败时恢复内存注册表并保留 trash/drafts，避免一次存储错误丢失可恢复内容。
      try {
        this.persist(true);
      } catch (error) {
        this.state.vaults = previousVaults;
        this.state.currentVaultId = previousCurrentVaultId;
        this.forgetAccess(id);
        const err = error as Error;
        throw new Error(err.message);
      }
      this.forgetAccess(id);
      this.removePrivateData(target);
      return;
    }

    this.removePrivateData(target);
    this.forgetAccess(id);
    this.persist();
  }

  /**
   * 删库时一并清掉这个库的 App 私有数据：回收站 + 崩溃恢复草稿（v1.5 15.6，用户拍板）。
   *
   * 这两样现在都在沙箱里按 `vaultKey` 分目录（15.6），跟用户文件已经是两回事，
   * 所以**沙箱库和外部库一视同仁地清** —— 用户的笔记在 15.5 里原封不动留着，
   * 但 App 自己的回收站与草稿没有理由在「删库」之后还赖在磁盘上。
   * **刻意做成 best-effort**：沙箱库目录已删除，或外部库关联已从注册表持久移除；
   * 如果回收站 / 草稿清理失败再抛错，会把一个已经完成的移除操作报告成失败。失败只记日志，
   * 避免出现「移除已完成但界面仍按操作失败处理」的半状态。孤儿草稿可由启动清理发现；
   * 回收站若残留则仍在沙箱内，不会触碰授权目录。
   * 必须在 `target` 还在注册表里时调用：出表后就查不到 vaultKey 了。
   */
  private removePrivateData(target: VaultEntry): void {
    const dirs: string[] = [
      this.resolver.trashDir(target.vaultKey),
      this.resolver.draftsVaultDir(target.vaultKey),
      this.resolver.historyVaultDir(target.vaultKey)
    ];
    for (let i = 0; i < dirs.length; i++) {
      try {
        this.removePathTreeIfExists(dirs[i]);
      } catch (error) {
        hilog.warn(0x0000, 'VaultRegistry', '私有数据清理失败');
      }
    }
  }

  private removeVaultTree(vaultId: string, relativePath: string): void {
    const path: string = relativePath.length === 0
      ? this.resolver.vaultDir(vaultId)
      : this.resolver.resolve(vaultId, relativePath);
    this.removePathTree(path);
  }

  private removePathTreeIfExists(path: string): void {
    if (fileIo.accessSync(path)) {
      this.removePathTree(path);
    }
  }

  private removePathTree(path: string): void {
    const stat: fileIo.Stat = fileIo.statSync(path);
    if (!stat.isDirectory()) {
      fileIo.unlinkSync(path);
      return;
    }
    const names: string[] = fileIo.listFileSync(path);
    for (let i = 0; i < names.length; i++) {
      this.removePathTree(path + '/' + names[i]);
    }
    fileIo.rmdirSync(path);
  }

  /**
   * 重名处理（对外公开供对话框实时预览共用）：base 被占用则依次尝试 base-2、base-3…
   * 同时检查注册表与文件系统（沙箱里可能残留注册表之外的孤儿目录）。
   * excludeId 用于改名场景：改成自己的原名不算重名。
   */
  uniqueVaultId(base: string, excludeId: string): string {
    let candidate: string = base;
    let n: number = 2;
    while (this.idTaken(candidate, excludeId)) {
      candidate = base + '-' + n;
      n++;
    }
    return candidate;
  }

  /**
   * 库内相对路径 → 沙箱绝对路径（转发唯一解析器）。
   * 子系统（NoteService 等）要用绝对路径时走这里，不得自己拼 `filesDir + '/vaults/...'`
   * （硬约束 #14：路径拼接只允许出现在 VaultPathResolver）。
   */
  absoluteIn(vaultId: string, relativePath: string): string {
    return this.resolver.resolve(vaultId, relativePath);
  }

  draftsRoot(): string {
    return this.resolver.draftsRoot();
  }

  sharePath(relativePath: string): string {
    return this.resolver.resolveShare(relativePath);
  }

  draftsRootRecoveryFile(): string {
    return this.resolver.draftsRootRecoveryFile();
  }

  draftsVaultDirOf(vaultId: string): string {
    return this.resolver.draftsVaultDir(this.vaultKeyOf(vaultId));
  }

  draftDirectory(vaultId: string, relativeDirectory: string): string {
    return this.resolver.draftDirectory(this.vaultKeyOf(vaultId), relativeDirectory);
  }

  absoluteDraftIn(vaultId: string, relativePath: string): string {
    return this.resolver.resolveDraft(this.vaultKeyOf(vaultId), relativePath);
  }

  /** v2.17：单篇笔记的历史目录（App 私有；转发唯一解析器）。 */
  historyNoteDirOf(vaultId: string, relativePath: string): string {
    return this.resolver.historyNoteDir(this.vaultKeyOf(vaultId), relativePath);
  }

  /** v2.17：历史目录内快照文件路径（转发唯一解析器）。 */
  resolveHistorySnapshotIn(vaultId: string, relativePath: string, snapshotName: string): string {
    return this.resolver.resolveHistorySnapshot(this.vaultKeyOf(vaultId), relativePath, snapshotName);
  }

  /** v2.17：单库历史根（按 vaultKey 分段；孤儿清理 / 删库私有数据清理用）。 */
  historyVaultDirOf(vaultId: string): string {
    return this.resolver.historyVaultDir(this.vaultKeyOf(vaultId));
  }

  /** v2.17：目录级历史镜像根（目录改名 / 移动 / 永久删除时整棵搬 / 清）。 */
  historySubtreeDirOf(vaultId: string, dirRelPath: string): string {
    return this.resolver.historySubtreeDir(this.vaultKeyOf(vaultId), dirRelPath);
  }

  /**
   * 孤儿草稿整棵删掉：删的原因是「这个 vaultKey 在注册表里已经不存在了」，
   * 所以这里拿不到 vaultId，只能按 key 直接删目录（孤儿清理专用）。
   */
  removeDraftsTreeByKey(vaultKey: string): void {
    this.removePathTreeIfExists(this.resolver.draftsVaultDir(vaultKey));
  }

  /** 库目录绝对路径（转发唯一解析器，供 UI 展示路径但不自行拼接）。 */
  vaultDirOf(id: string): string {
    return this.resolver.vaultDir(id);
  }

  /**
   * 回收站目录绝对路径（转发唯一解析器，1.7；v1.5 起落在沙箱 filesDir/trash/<vaultKey>）。
   */
  trashDirOf(id: string): string {
    return this.resolver.trashDir(this.vaultKeyOf(id));
  }

  /** 回收站内相对路径 → 沙箱绝对路径（转发唯一解析器，1.7）。 */
  absoluteInTrash(vaultId: string, relativePath: string): string {
    return this.resolver.resolveInTrash(this.vaultKeyOf(vaultId), relativePath);
  }

  /** 注册表展示用相对路径：vaults/<id>（仅展示，不是文件系统绝对路径）。 */
  static displayPath(id: string): string {
    return 'vaults/' + id;
  }

  /** vaults 根目录绝对路径（转发唯一解析器；git 桥接的初始 fs root 用）。 */
  vaultsRootDir(): string {
    return this.resolver.vaultsRoot();
  }

  agentConversationsDirOf(vaultId: string): string {
    return this.resolver.agentConversationsDir(this.vaultKeyOf(vaultId));
  }

  agentConversationDirOf(vaultId: string, conversationId: string): string {
    return this.resolver.agentConversationDir(this.vaultKeyOf(vaultId), conversationId);
  }

  agentConversationFileOf(vaultId: string, conversationId: string): string {
    return this.resolver.agentConversationFile(this.vaultKeyOf(vaultId), conversationId);
  }

  agentVaultDirOf(vaultId: string): string {
    return this.resolver.agentVaultDir(this.vaultKeyOf(vaultId));
  }

  agentRunDirOf(vaultId: string, conversationId: string, runId: string): string {
    return this.resolver.agentRunDir(this.vaultKeyOf(vaultId), conversationId, runId);
  }

  agentRunsDirOf(vaultId: string, conversationId: string): string {
    return this.resolver.agentRunsDir(this.vaultKeyOf(vaultId), conversationId);
  }

  agentRunStateFileOf(vaultId: string, conversationId: string, runId: string): string {
    return this.resolver.agentRunStateFile(this.vaultKeyOf(vaultId), conversationId, runId);
  }

  agentRunOperationsDirOf(vaultId: string, conversationId: string, runId: string): string {
    return this.resolver.agentRunOperationsDir(this.vaultKeyOf(vaultId), conversationId, runId);
  }

  agentOperationFileOf(vaultId: string, conversationId: string, runId: string, operationId: string): string {
    return this.resolver.agentOperationFile(this.vaultKeyOf(vaultId), conversationId, runId, operationId);
  }

  private idTaken(id: string, excludeId: string): boolean {
    if (id.length > 0 && id === excludeId) {
      return false;
    }
    for (let i = 0; i < this.state.vaults.length; i++) {
      if (this.state.vaults[i].id === id) {
        return true;
      }
    }
    try {
      return fileIo.accessSync(this.resolver.vaultDir(id)) ||
        fileIo.accessSync(this.resolver.gitImportMarkerDir(id));
    } catch (error) {
      return false;
    }
  }

  private findEntry(id: string): VaultEntry | null {
    for (let i = 0; i < this.state.vaults.length; i++) {
      if (this.state.vaults[i].id === id) {
        return this.state.vaults[i];
      }
    }
    return null;
  }

  /** 解析并校验注册表 JSON；空串/损坏 → 返回 null（调用方走首启建库分支）。 */
  private parseState(rawJson: string): VaultRegistryState | null {
    if (rawJson.length === 0) {
      return null;
    }
    try {
      const parsed = JSON.parse(rawJson) as VaultRegistryRaw;
      if (typeof parsed !== 'object' || parsed === null) {
        return null;
      }
      const rawVaults = parsed.vaults;
      if (!Array.isArray(rawVaults)) {
        return null;
      }
      const vaults: VaultEntry[] = [];
      const usedVaultKeys: Map<string, boolean> = new Map<string, boolean>();
      for (let i = 0; i < rawVaults.length; i++) {
        const item = rawVaults[i] as VaultEntryRaw;
        if (typeof item !== 'object' || item === null) {
          continue;
        }
        if (typeof item.id !== 'string' || typeof item.type !== 'string' ||
          typeof item.createdAt !== 'number') {
          continue;
        }
        // 校验通过后拷入严格模型，不直接引用解析产物
        let vaultKey: string = typeof item.vaultKey === 'string' && this.isSafeVaultKey(item.vaultKey) ?
          item.vaultKey : '';
        if (vaultKey.length === 0 || usedVaultKeys.has(vaultKey)) {
          vaultKey = this.newVaultKey(usedVaultKeys);
        }
        usedVaultKeys.set(vaultKey, true);
        const entry: VaultEntry = { id: item.id, vaultKey: vaultKey, type: item.type, createdAt: item.createdAt };
        if (typeof item.remote === 'string') {
          entry.remote = item.remote;
        }
        if (typeof item.branch === 'string') {
          entry.branch = item.branch;
        }
        entry.pushBranch = typeof item.pushBranch === 'string' && item.pushBranch.length > 0
          ? item.pushBranch : 'xt2';
        if (typeof item.authUsername === 'string') {
          entry.authUsername = item.authUsername;
        }
        if (typeof item.lastSyncAt === 'number') {
          entry.lastSyncAt = item.lastSyncAt;
        }
        // v1.5 外部库字段。rootUri 必须伴随 rootKind='external' 才作数，
        // 否则宁可退化成沙箱语义——带着半个外部标记会走到「既打不开、又不报错」的死区。
        if (typeof item.rootKind === 'string' && typeof item.rootUri === 'string' &&
          item.rootKind === 'external' && item.rootUri.length > 0) {
          entry.rootKind = item.rootKind;
          entry.rootUri = item.rootUri;
          if (typeof item.grantedAt === 'number') {
            entry.grantedAt = item.grantedAt;
          }
        }
        // v2.38 云空间库字段。云库根由 cloudFileDir+vaultId 确定、无授权 URI，
        // 故只认 rootKind='cloud' 单字段；与外部库同款「半个标记退化成沙箱」的守卫，
        // 但 cloud 一旦误判成沙箱会读错根（filesDir 与 cloudFileDir 是两棵树），
        // 所以这里独立成段，缺字段时干脆不打 cloud 标记，由 accessFor 的 block 分支兜底。
        if (typeof item.rootKind === 'string' && item.rootKind === CLOUD_ROOT_KIND) {
          entry.rootKind = item.rootKind;
          if (typeof item.grantedAt === 'number') {
            entry.grantedAt = item.grantedAt;
          }
        }
        vaults.push(entry);
      }
      const rawCurrent = parsed.currentVaultId;
      const currentVaultId: string = typeof rawCurrent === 'string' ? rawCurrent : '';
      const state: VaultRegistryState = { vaults: vaults, currentVaultId: currentVaultId };
      if (typeof parsed.initialNotePath === 'string') {
        state.initialNotePath = parsed.initialNotePath;
      }
      return state;
    } catch (error) {
      hilog.warn(REG_DOMAIN, REG_TAG, '注册表 JSON 解析失败，按首启处理');
      return null;
    }
  }

  /** 校验 currentVaultId 必须存在于 vaults，失配回落第一个（plan.md 校验规则）。 */
  private ensureCurrentValid(): void {
    if (this.findEntry(this.state.currentVaultId) !== null) {
      return;
    }
    this.state.currentVaultId = this.state.vaults.length > 0 ? this.state.vaults[0].id : '';
  }

  private ensureVaultsRoot(): void {
    const root: string = this.resolver.vaultsRoot();
    if (!fileIo.accessSync(root)) {
      fileIo.mkdirSync(root);
    }
  }

  /** 按注册表补建缺失的库目录（自愈，不视为错误）。 */
  private ensureVaultDirs(): void {
    try {
      this.ensureVaultsRoot();
      for (let i = 0; i < this.state.vaults.length; i++) {
        const candidate: VaultEntry = this.state.vaults[i];
        // 云库根在 cloudFileDir，绝不能在 filesDir 下补建出一个同名空目录（会制造两棵树）；
        // 外部授权库本就没有沙箱路径，同样跳过。云目录的建库由 createCloudVault 显式负责。
        if (this.isExternalEntry(candidate) || candidate.rootKind === CLOUD_ROOT_KIND) {
          continue;
        }
        const dirPath: string = this.resolver.vaultDir(candidate.id);
        if (!fileIo.accessSync(dirPath)) {
          fileIo.mkdirSync(dirPath);
        }
      }
    } catch (error) {
      hilog.error(REG_DOMAIN, REG_TAG, '补建库目录失败');
    }
  }

  private createInitialVaults(): void {
    try {
      this.ensureVaultsRoot();
      const dirPath: string = this.resolver.vaultDir(DEFAULT_VAULT_ID);
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath);
      }
      this.state.vaults.push({ id: DEFAULT_VAULT_ID, vaultKey: this.newVaultKey(), type: 'local', createdAt: Date.now() });
      this.state.currentVaultId = DEFAULT_VAULT_ID;
      this.persist();
    } catch (error) {
      hilog.error(REG_DOMAIN, REG_TAG, '创建默认库失败');
    }
  }

  /** 注册表落盘（preferences putSync + flushSync，API 14+ 已于 T002 核对）。 */
  private persist(mustSucceed: boolean = false): boolean {
    if (this.store === null) {
      hilog.error(REG_DOMAIN, REG_TAG, 'preferences 实例不可用，注册表未持久化');
      if (mustSucceed) {
        throw new Error('preferences 实例不可用，注册表未持久化');
      }
      return false;
    }
    try {
      this.store.putSync(this.PREF_KEY, JSON.stringify(this.state));
      this.store.flushSync();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(REG_DOMAIN, REG_TAG, '注册表持久化失败');
      if (mustSucceed) {
        throw new Error(err.message);
      }
      return false;
    }
  }

  recoverGitImportResidues(): void {
    const markerRoot: string = this.resolver.gitImportMarkersRoot();
    if (!fileIo.accessSync(markerRoot)) {
      return;
    }
    const finalIds: string[] = fileIo.listFileSync(markerRoot);
    for (let i = 0; i < finalIds.length; i++) {
      const finalId: string = finalIds[i];
      try {
        const markerDir: string = this.resolver.gitImportMarkerDir(finalId);
        const importingIds: string[] = fileIo.listFileSync(markerDir);
        let safeToFinish: boolean = true;
        for (let j = 0; j < importingIds.length; j++) {
          const importingId: string = importingIds[j];
          if (!importingId.startsWith(finalId + GIT_IMPORTING_SUFFIX)) {
            safeToFinish = false;
            continue;
          }
          if (this.findEntry(importingId) === null) {
            this.removePathTreeIfExists(this.resolver.vaultDir(importingId));
          }
          fileIo.rmdirSync(this.resolver.gitImportTempMarkerDir(finalId, importingId));
        }
        if (!safeToFinish) {
          continue;
        }
        if (this.findEntry(finalId) === null) {
          this.removePathTreeIfExists(this.resolver.vaultDir(finalId));
        }
        fileIo.rmdirSync(markerDir);
      } catch (error) {
        hilog.warn(REG_DOMAIN, REG_TAG, 'Git 导入残留恢复失败，将保留标记供重试');
      }
    }
  }

  private removeImportMarker(finalId: string, importingId: string): void {
    const tempMarker: string = this.resolver.gitImportTempMarkerDir(finalId, importingId);
    if (fileIo.accessSync(tempMarker)) {
      fileIo.rmdirSync(tempMarker);
    }
    const markerDir: string = this.resolver.gitImportMarkerDir(finalId);
    if (fileIo.accessSync(markerDir) && fileIo.listFileSync(markerDir).length === 0) {
      fileIo.rmdirSync(markerDir);
    }
  }

  private newVaultKey(usedKeys?: Map<string, boolean>): string {
    let candidate: string = '';
    do {
      this.vaultKeySerial++;
      candidate = 'vault-' + Date.now().toString() + '-' + this.vaultKeySerial.toString();
    } while (this.vaultKeyTaken(candidate) || (usedKeys !== undefined && usedKeys.has(candidate)));
    return candidate;
  }

  private vaultKeyTaken(key: string): boolean {
    for (let i = 0; i < this.state.vaults.length; i++) {
      if (this.state.vaults[i].vaultKey === key) {
        return true;
      }
    }
    return false;
  }

  private isSafeVaultKey(value: string): boolean {
    if (value.length === 0) {
      return false;
    }
    for (let i = 0; i < value.length; i++) {
      const code: number = value.charCodeAt(i);
      const ch: string = value.charAt(i);
      const alphaNumeric: boolean = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122);
      if (!alphaNumeric && ch !== '-' && ch !== '_') {
        return false;
      }
    }
    return true;
  }
}
