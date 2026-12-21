# AGENTS.md —— 本仓库开发手册

> **曜石笔记**：为华为 XT2 三折叠做的本地 Markdown 笔记应用。
> ArkTS · Stage 模型 · **API 26**（`compatibleSdkVersion 26.0.0`，2026-12-01 从 API 24 提升）· 包名 `com.jxg.huaweiobsidian`。
>
> 📌 **本文件只讲「怎么在这个仓库里干活」**：硬约束、命令、坑、工作流。
> **决策、进度、里程碑一律看 `docs/`**（本文件不复制它们，避免两处不一致）。
>
> ⚠️ 鸿蒙很多行为文档没写，凭通用移动端经验猜会直接写错 —— 先读 `docs/harmonyos/`。

## 持续开发执行入口

持续领取版本需求、修复或验收前，读取仓库 Skill：
[`xt2-release-delivery`](.agents/skills/xt2-release-delivery/SKILL.md)。
不支持自动发现 Skill 的模型也按该文件执行。它约束任务收敛、验证和提交节奏，不替代下方硬约束或版本需求文档。

执行模拟器回归（`docs/testing/` 用例）前，读取仓库 Skill：
[`xt2-emulator-regression`](.agents/skills/xt2-emulator-regression/SKILL.md)。
它区分 Windows x86_64 与 Mac arm64 宿主环境，约束环境前置检查、EM-C0 探针与证据记录；不替代 API24 / XT2 真机验收。

## Git 工作流（2026-11-30 用户拍板）

- **开工前先同步**：动代码前先 `git pull`（有冲突先解决再写），避免在过期基线上落码。
- **写完即提交**：每完成一个可验证的改动（构建 / 测试通过）就 `git commit` 并 `git push`，不攒大提交。提交规范、暂存范围与部分暂存规则仍按 [`xt2-release-delivery`](.agents/skills/xt2-release-delivery/SKILL.md) §退出执行。
- **提交后有问题再改再回滚**：小问题直接新提交修复；需要撤销时优先 `git revert`，禁止 force-push。
- **多会话并行：禁止 `git reset --hard` / `git checkout .` 等会整体丢弃工作树未提交改动的操作**（2026-12-11 实测踩坑）。同一仓库可能有多个会话同时在不同文件上干活，一次 `git reset --hard HEAD` 会把**所有**会话未提交的工作一起抹掉，当天曾两次因此丢失另一会话的完整改动。只清自己的改动时用 `git restore -- <显式 pathspec>` / `git stash push -- <显式 pathspec>`，永远带文件路径、不用裸 `--hard`。自己的可验证改动要小步快跑、尽快 `git commit` 落库——提交一旦入库，他人的 reset 就抹不掉；提交时只 `git add -- <自己的文件>`，禁止 `git add -A` / `git add .` 把别人的在途改动裹进自己的提交。
- **多会话并行：stash 列表也是共享的（2026-12-15 实测踩坑）**。`git stash pop` 前必须先 `git stash list` 确认栈顶是自己刚 push 的条目——当天 pop 弹出了另一会话遗留的 `parallel-wip-before-rebase`，7 文件冲突 + 5 文件被误暂存；幸而 stash 因冲突未被删除，按显式 pathspec `git restore --staged --worktree` 还原 HEAD、删除 pop 带来的未跟踪文件后才无损恢复。同样，`git stash push -- <pathspec>` 报「No local changes to save」时，先 `git log -- <path>` 怀疑自己的改动已被并行会话提交收编，**不要**接着执行链上的 `git stash pop`（那会弹出别人的 stash）。
- 该规则即视为对 push 的持续授权，Skill 中「不操作真实 Git 远端」以本节为准放宽到 `git pull` / `git push`；发布、商店审核等其余边界不变。

## 开工前读什么

| 顺序 | 文件 | 看什么 |
| --- | --- | --- |
| 1 | `docs/mvp_design.md` | 范围、架构、多库模型、**里程碑与进度（第 7 节）**、验收标准 |
| 2 | `docs/open_questions.md` | **已定决策总表**（别重新讨论）+ 待拍板项 + TODO 挂起 |
| 3 | `docs/harmonyos/api_notes.md` | 鸿蒙行为结论的**单一真源**，带 ✅/⚠️/❓ |
| 4 | `docs/releases/README.md` | **版本化开发规则**；再读当前版本的 `vX.Y/需求文档.md` |
| 5 | `docs/harmonyos/README.md` | 问答规则：提问前先查，别重复问 |
| 6 | 本文件 §硬约束 + §已知坑 | 违反会编译失败或返工 |

## 硬约束

| # | 约束 | 原因 |
| --- | --- | --- |
| 1 | **ArkTS + Stage 模型**，禁止 FA 模型 / JS | 官方已不推荐 FA |
| 2 | **只用 API ≤ 26 的接口**（2026-12-01 用户拍板：兼容下限从 API 24 提到 API 26） | 此前「API 26 不可用」类结论自动解禁（`listFileExt`、`textSearchImage`、`imageSuperResolution`、`getPixelMapWithPages` 等），用前逐条按 api_notes 流程重核；历史文档条目按当期下限保留不改写 |
| 3 | 断点用 `window.on('windowSizeChange')` + `px2vp()`，**不要用 `getFoldDisplayMode()` 做形态分支** | 官方推荐统一断点机制，该接口不返回全部形态值 |
| 4 | 三折叠在系统里**始终是 `phone`**，`deviceTypes` 保持 `["phone","tablet","2in1"]` | 全展开 10 英寸也不会变成 tablet/2in1 |
| 5 | **三栏自绘**，禁用 `FoldSplitContainer` | 已否决，见决策总表 |
| 6 | 同步优先验证并采用 **Native libgit2**；仅当 Native 经验证不可行时评估备选。若使用现有 Web 路线，只用 JS 自定义 HTTP client 转发到 `@ohos.net.http`，拦截方案已否决 | `getRequestBody()` 返回 string，二进制 packfile 有风险 |
| 7 | Web 备选的 packfile / 大文本走 **WebMessagePort + ArrayBuffer + 分块（4MB）**；`runJavaScript` 只走控制指令 | `runJavaScript` 返回值是 string，上限未记载 |
| 8 | Web 备选的 git 容器**常驻**：`Stack` + `visibility(Hidden)`，**不用 `NodeContainer` 动态卸载** | 卸载会销毁 Web 实例、JS 状态全丢 |
| 9 | Web 备选的 git 桥接**先主线程**；要进 Worker 必须把 port **transfer** 进去 | Worker 内无 window，拿不到 `javaScriptProxy` |
| 10 | **`AtomicFile` 是完整性方案，不是 HarmonyOS 强制 API。** 更新已有文件、失败时必须保留旧内容，或不能让目标路径出现半成品时用 `fileIo.AtomicFile`；不要自行用 tmp + `renameSync` 模拟原子替换。对新建且唯一命名的图片附件，可在 API ≤24 接口核实后用 `fileIo.copyFile` 从已授权源 fd 复制到解析器给出的新目标；等待复制完成、校验后再插入 Markdown 引用，失败时删除可能的半成品。复制中断可能留下不完整目标；若产品不接受此风险则用 `AtomicFile`。 | `AtomicFile` 保留原文件的失败回滚语义见 `api_notes.md` C1；Picker URI 授权见 Q1。`copyFile` 默认覆盖同名目标，必须使用新路径；API 声明与 URI/fd 用法须以当前 SDK 和官方资料核实 |
| 11 | 令牌存 **`@kit.AssetStoreKit`**（敏感值只放 `SECRET`），不写明文 | 无需权限；`ALIAS` 不加密 |
| 12 | 异步渲染下 **Web 组件宽高 ≤ 7680px 物理像素** | 超过会白屏；三栏各 1/3 约 1061px，安全 |
| 13 | 沙箱内读写**不需要任何权限**；只申请 `INTERNET` 就够。**已拍板例外（2026-10-31）**：v1.5 外部目录持久授权需要 `ohos.permission.FILE_ACCESS_PERSIST`，已在 `module.json5` 声明 —— 沙箱库不受影响，非 v1.5 功能**不得**新增任何权限。**已拍板例外（2026-12-21 用户）**：① `ohos.permission.ACCESS_BIOMETRIC`，仅用于 [v1.60](docs/releases/v1.60/需求文档.md) 笔记库锁的指纹 / 人脸解锁；② [v2.91](docs/releases/v2.91/需求文档.md) 待办同步到系统所需的日历 / 提醒类权限，具体权限名以 91.0 API 门禁核实结果为准，核实前不得声明。两项都只在对应功能落码时声明，用途写进审核自测说明 | 官方确认；例外依据见 `docs/harmonyos/api_notes.md` T2。XT2（API26）实测 `SYSTEM_GRANT`/`NORMAL`，**声明即授予、无运行时弹窗、不依赖含 ACL 的 profile**；该受限权限已随 1.9.0、1.12.0 等版本通过 AGC 审核上架，后续版本沿用既有授权、无需重新申请（2026-12-06 以上架事实确认） |
| 14 | 路径**只能**由 `context.filesDir` 等 Context 属性拼出，禁止硬编码沙箱目录字符串；库内相对路径 → 绝对路径**只用一层解析器**。**v1.5 延伸（2026-10-31）**：外部授权目录没有绝对路径，文件 IO 统一走 `VaultRegistry.accessFor(vaultId)` 拿到的 `VaultAccess`（沙箱 / 外部两个实现），上层**不得按 `rootKind` 分叉**，也不许把 Picker 给的 URI 当路径拼 | 官方强调；UI 与意图执行器共用，别各拼一遍。外部侧若到处写 `if (isExternal)` 就是新的多层解析器，详见 `docs/releases/历史版本归档.md#v15-需求文档` §6.2 |
| 15 | 端侧意图 / AI 修改已有笔记**同样走 `AtomicFile`** —— 禁止用 `openSync(READ_WRITE\|TRUNC)` 覆盖原内容；新建唯一附件按硬约束 10 选择写入方式 | 这是保护现有笔记内容的工程策略，不是 HarmonyOS 平台强制要求 |
| 16 | 埋点用**原生 `hiAppEvent` + `UIObserver`**，不引第三方 SDK；**笔记内容一律禁止进埋点**（标题/文件名/路径/正文/字数/标签全禁） | 个人知识库的隐私红线；采集内容会抬高合规与审核成本 |
| 17 | 颜色 / 圆角 / 间距 / 字号**只引用 token**（`app.color.*` / `app.float.*` 或常量模块），**组件里禁止散写数值**；唯一设计真源是 `docs/prototype/v2/index.html` 的 `:root` / `[data-theme="dark"]`。编辑器、预览和原生资源按明确映射同步；组件里不散写数值，具体差异与验证见 v0.9 迁移清单。v1 设计稿保持从工作树删除；历史对照只读 Git 历史，不恢复或归档旧稿 | 散写会让深色模式与换主色变成全局搜替换（2026-10-17 定，落地在 v0.2） |
| 18 | 禁止凭记忆写 **`Hds*` 组件名**或 **`sys.symbol.*` 资源 id**；UI Design Kit / Symbol 未核实前用自绘兜底 | 同铁律：编造 API 会直接编译失败；待核实项见 `api_notes.md` **I 组** |
| 19 | **`build-profile.json5` 永久保持 `"signingConfigs": []`**；签名改由工程级 **`hvigorfile.ts` 的 `config.ohos.overrides.signingConfig`** 注入，凭据只存在于 `.local/local-signing.json`（已 gitignore） | DevEco 自动签名会往 `build-profile.json5` 回写**密码明文 + 本机绝对路径**，而该文件**不能 ignore**（移除后 hvigor 报 `00304035 Not Found`，实测）。⚠️ **签名链必须同源（2026-10-31 实测踩到的第二个签名坑）**：
`profile(.p7b)` 里带的 development-certificate 必须与 `certpath(.cer)` / `storeFile(.p12)`
是**同一个开发证书**，否则装机报 `code:9568322 signature verification failed due to not
trusted app source`，**连真机都部署不上去**。当时是把 profile 换成了从别处下载的含 ACL
的 p7b（证书 SHA1 `65E4…`），而本机 keystore 属于 DevEco 自动签名那套（`C7FA…`），两者
不同源。查法：解析 p7b 的 `bundle-info.development-certificate` 与 `certpath` 证书算 SHA1 比对。
工程已支持 `$env:OHOS_SIGNING_PROFILE = 'file-access'` 切到含 ACL 的那套，但**只有当你手上有
与该 profile 配套的 p12/cer 时才用得起来**；日常（`default`）就用 DevEco 自动签名那套。

⚠️ **本地凭据过期会连坐 IDE 部署（第三个坑，2026-10-31）**：`.local/local-signing.json`
由 `hvigorfile.ts` 以 `overrides.signingConfig` 注入，**优先级高于 IDE 自己的签名配置**。
所以一旦 DevEco 重新生成了 keystore（`.ohos\config` 里 cer/p12/p7b 整套被重写，文件同名），
而 `.local` 里那份还对应旧 keystore，就会出现「命令行和 IDE 点运行都报错」
`11014003 Init keystore failed · keystore password was incorrect`。
识别方法：对比 `.ohos\config\*.p12` 的修改时间与 `.local\local-signing.json` 的写入时间。
恢复（三步，hvigorfile / build.ps1 都已针对该报错自动打印这段提示）：
```powershell
# 1) DevEco：File > Project Structure > Signing Configs → 自动签名 → Apply（写回凭据）
.\tools\signing.ps1 -Import   # 2) 抽到 .local 并还原 build-profile.json5 为干净版
.\tools\build.ps1             # 3) 两条路都恢复
```
应急：把 `.local\local-signing.json` 移走，IDE 就退回用它自己的签名配置去部署。

机制与 ⚠️ 运行时 schema（**只接受 `material` / `type`，写 `name` 构建失败**）见 `api_notes.md` **I4**；日常用 `.\tools\signing.ps1 -Import` 抽凭据，`-InstallHook` 装 pre-commit 兜底 |

## ArkTS 代码风格（约定层）

机器规则不在这里重复：格式（分号、单引号、缩进、尾随空白）归根 `code-linter.json5`，
ArkTS 编译红线（无类型对象字面量等）归 hvigor 严格模式与编译器。本节只记录**工具管不到、
但仓库已稳定遵守**的项目级约定；与硬约束冲突时以硬约束为准。

1. **声明尽量带显式类型**：函数签名、局部变量、对象字面量都写类型，不靠类型推断。现状 model 层
   约九成 `const` 带显式注解，新代码向此看齐；ArkTS「不允许无类型对象字面量」是编译红线，不在此重复。
2. **私有成员不加 `_` 前缀**，统一用 `private` 关键字（全仓现状零下划线前缀）。纯数据形态优先
   `interface`，需要行为 / 封装才用 `class`；类型定义放 `model/`，不要寄生在 `components/` 文件里。
3. **禁止结构化类型**：字段相同、名字不同的接口不能互传，抽公共基接口 + `extends` 解决
   （细节与实测见 `docs/harmonyos/api_notes.md` T9，不在此复制）。
4. **组件通信只用「@Prop 单向下传 + 回调闭包上抛」**：现状除 `VaultManagerView.vaults` 一处
   v0.1 遗留 `@Link`（见 `docs/engineering/代码重构分析.md` 七.3）外，全仓零 `@Link` / `@Provide` /
   `@Consume` / `@ObjectLink`；既有三种特殊通道（bridge 引用、命令式句柄如 ShareFlowApi、seq 数字信号）按
   `docs/engineering/代码重构分析.md` 1.5 沿用，拆新组件不引入新状态机制。
5. **窗口度量新组件一律 `@StorageProp('windowWidthVp')`**（先例 `components/StartupMask.ets`），
   不再新增逐层透传的 `@Prop windowWidthVp` 钻孔；老组件不专门返工，背景见重构分析 2.5。
6. **样式只引用 token**（`app.color.*` / `app.float.*` 或 `common/Tokens.ets`），组件里不散写数值——
   即硬约束 17，此处只做交叉引用，细节以该条为准。

## 目录地图

```
AppScope/                     应用级配置（app_name = 曜石笔记）
entry/src/main/ets/
  entryability/               EntryAbility（断点监听注册处）
  git/                        GitBridgeModels / GitFsBackend / GitHttpBackend / GitBridgeView
  pages/                      Index.ets、SyncPage.ets
  resources/rawfile/gitbridge/index.html   ← 构建产物，已入库（268KB）
web/gitbridge/                Web 内 isomorphic-git 桥接层（独立 npm 包源码）
  src/                        codec / channel / fsBridge / httpBridge / index
  test/node_smoke.mjs         node 冒烟（真 clone GitHub / Gitee）
docs/
  mvp_design.md               设计主文档（含进度与里程碑）
  requirements_backlog.md     需求池（所有想做的，未分配）
  releases/                   ★ 版本档案：vX.Y/需求文档.md（**落码前必看**）；已完结 115 版合并档案见 releases/历史版本归档.md（2026-11-20 起，锚点 #vXY-文档名），速查索引见 releases/历史版本速查.md
  open_questions.md           已定决策总表 + 待决 + TODO 挂起
  harmonyos/                  ★ 鸿蒙知识库：api_notes.md（真源）/ qa/（问答存档）
  prototype/v2/index.html     当前单文件交互原型（浏览器直接打开）
tools/
  build.ps1                   命令行构建 HAP（不用开 DevEco）
  install.ps1                 装 HAP 到真机 / 拉起
  signing.ps1                 签名配置挂载(-On) / 还原(-Off) / 状态(-Status) / 装钩子
  reqboard.ps1                一键启动需求看板（浏览器可视化需求池/版本，编辑直接写回 markdown）
  tests/                      全部 Node/Python 测试（test_*.mjs、test_changelog.py、lib/source.mjs）
  generators/                 生成器与图标脚本（build_*.py、gen_*.py）
  reqboard/                   需求看板本地服务（parse.mjs / server.mjs / index.html，node 零依赖）
.local/                       ★ 本地私有：签名版 build-profile 备份（已 gitignore）
```

## 命令

macOS 可从仓库根目录运行 `./hvigorw assembleHap --mode module -p product=default`；包装脚本默认使用 DevEco 自带 JBR、SDK 与 Node，可通过 `DEVECO_CONTENTS` 指定 DevEco 的 `Contents` 目录。

```powershell
.\tools\build.ps1              # 构建 debug HAP（已设好 JAVA_HOME → DevEco jbr）
.\tools\build.ps1 -Task clean
.\tools\build.ps1 -OhpmInstall # 缺依赖时
.\tools\install.ps1 -Run    # 装到真机并拉起（前置：DevEco 里做过自动签名）
```

```powershell
# 需求看板：浏览器可视化需求池 / 版本，编辑直接写回 markdown（node 零依赖）
.\tools\reqboard.ps1            # 启动并自动开浏览器 → http://127.0.0.1:7812
.\tools\reqboard.ps1 -Port 7813 # 换端口；-NoOpen 不自动开浏览器
```

```powershell
# 签名：凭据放 .local，build-profile.json5 永久干净，构建即签名
.\tools\signing.ps1 -InstallHook   # 首次：装 pre-commit，凭据被 git add 直接拒提交
.\tools\signing.ps1 -Import        # DevEco 自动签名后跑一次：抽凭据到 .local 并还原干净版
.\tools\signing.ps1 -Status        # 看三态（build-profile 干净？本地凭据在？钩子装了？）
.\tools\build.ps1                  # 直接就是签名构建（hvigorfile.ts 注入）
```

### 双包共存（dev product，2026-11-20 落地）

真机同时装**应用市场线上包**（`com.jxg.huaweiobsidian`）与**开发调试包**
（`com.jxg.huaweiobsidian.dev`，桌面名「曜石笔记开发版」），彻底消除覆盖安装报
9568286（app source not match）。机制：根 `build-profile.json5` 多 product
（`dev` 只覆盖 `bundleName`）+ entry 模块 target 的 `resource.directories` 叠
`src/devres` 名称覆盖（**先列者优先**，restool 按资源名去重，实测无重复值歧义）。
构建目录与产物全按 product 分：`entry\build\<product>\outputs\<product>\`。

```powershell
.\tools\build.ps1 -Product dev     # 开发调试包（签名读 .local/dev-signing.json）
.\tools\install.ps1 -Product dev -Run   # 装调试包并拉起
.\tools\build.ps1                 # 不带参数仍是线上包，链路零改动
```

- dev 包首次装机前置（一次性）：AGC 创建 `com.jxg.huaweiobsidian.dev` 应用 →
  用现有调试证书为该包名申请调试 Profile（p7b）→ 复制 `.local/local-signing.json`
  为 `.local/dev-signing.json`，把 `profile` 指到新 p7b（storeFile/storePassword
  不变，调试 p7b 绑定 bundle-name，**不能**复用线上包的 p7b）。
- 调试 p7b 必须与 keystore 同一开发证书（同源校验见硬约束 19 的 9568322 坑）。
- `-Product dev` 不能与 `-Release` 同用（上架只有 default）；hvigorfile.ts 按
  `-p product=` 自动分流签名凭据，无需环境变量。
- dev 包在设置页隐藏「检查更新」组（不上 AGC）；实现细节与坑见
  `docs/harmonyos/api_notes.md` 双包条目与 `tools/tests/test_dev_product.mjs`。

### 发布签名（上架 AGC，2026-10-31 落地）

调试凭据与发布凭据**分开两套**，互不通用：发布签名的包装不上真机，调试签名上不了架。

```powershell
$env:OHOS_SIGNING_PROFILE = 'release'   # 让 hvigorfile.ts 改读 .local/release-signing.json
.\tools\build.ps1 -Release              # 发布构建（默认 assembleApp，强制 arm64）
```

材料放 `.local/release-signing/`（`yaoshi_release.p12` / `.csr` / `.cer` / `.p7b`，密码同目录
`keystore.pass.txt`），与 `build-profile.json5` 无签名配置的做法一致。

⚠️ **三个实测硬约束**（都踩过，别再犯）：

0. **密码必须是 DevEco 密文，不能是明文**。hvigor 的 `getKeyStorePwd()` **无条件**把
   `material.storePassword` 当 hex 密文做 AES-128-GCM 解密，密钥取自
   `dirname(storeFile)/material`（必须含 `fd/`(3 项)、`ac/`(1 文件)、`ce/`(1 文件)）。
   填明文会在 SignHap 阶段报
   `00308018 … ENOENT: no such file or directory, stat '<storeFile 同级目录>\material'`。
   密文生成：`tools\encode_signing_pwd.mjs`（算法照 DevEco 的 `decipher-util.js` 复刻，
   密钥只依赖 material 内容，与密码本身无关）。发布材料目录里那份
   `.local/release-signing/material` 是从 `.ohos\config\material` 复制来的，**别删**。

1. **`storePassword` / `keyPassword` 必须 ≥ 32 位**，否则签名阶段直接失败：
   `00303116 Configuration Error … length of the storePassword or keyPassword field … is less than 32`。
   生成时就给 40 位纯字母数字。
2. **改密钥库口令必须「先写密码文件，再执行 keytool」**。反过来的话一旦中途失败，
   库已换新口令而新口令没落盘 → 私钥永久不可恢复 → 证书 + Profile 全部作废，只能重新申请。
   另外 **PKCS12 不支持 `keytool -keypasswd`**（`UnsupportedOperationException`），
   改 `-storepasswd` 就等于同时改了 key password。

```bash
cd web/gitbridge
node build.mjs                 # 改了 src/ 后必做：重新打包 rawfile 产物
npm run smoke                  # node 冒烟（真 clone）
```

## Native 构建与跨机器 ABI（重要）

App 的 git 能力走 `native/git2_napi`（libgit2 编成 so），**`.build/` 是 gitignore 的**：
换机器 / 全新 clone 之后第一次构建 HAP 之前必须先编 native，否则 CMake 直接
`FATAL_ERROR: Build native/git2_napi before assembling the App HAP`。

```bash
./native/git2_napi/build.sh                    # 默认 arm64-v8a，真机 / Apple Silicon Mac 用这个
OHOS_ARCH=x86_64 ./native/git2_napi/build.sh   # 仅本机 Windows 模拟器需要，见下
export OHOS_NDK=...                            # Windows 本机要显式指向 DevEco 的 native SDK
```

| 宿主 | 模拟器镜像架构 | 能否装 arm64-only HAP |
| --- | --- | --- |
| XT2 真机 / Mac Apple Silicon（arm64 镜像） | arm64 | ✅ 直接用默认配置 |
| **Windows 本机**（DevEco 只提供 x86 镜像） | x86_64 | ❌ `bm install` 报 code:9568347 需要开覆盖 |

仓库提交的 `entry/build-profile.json5` **永远只有 `arm64-v8a`**，不要为了本机环境改它。
Windows 本机要跑模拟器时：

```powershell
bash ./native/git2_napi/build.sh                             # arm64（默认架构，一次即可）
OHOS_ARCH=x86_64 bash ./native/git2_napi/build.sh            # x86_64，产物放 .build/out/libs/x86_64
.\tools\abi.ps1 -Dual          # ★ 推荐：同时编两种 ABI，模拟器与 XT2 真机共用同一个包
.\tools\abi.ps1 -Set x86_64    # 只编 x86_64（不再也为真机出包时用）
.\tools\abi.ps1 -Reset         # 恢复 arm64-only（出上架包前必做）
.\tools\abi.ps1 -Status        # 看当前状态
```

`-Dual` 的前提是**两个架构的 libgit2 都已编过**（`.build/out/libs/` 下要有 `arm64-v8a/` 与
`x86_64/` 两个目录）。开着的包同时含两份 so（约 18MB vs 单架构约 10MB），好处是不用来回切：
本机模拟器与 XT2 真机装同一个 HAP 都行。

> ⚠️ **IDE 里点「运行」报 code:9568347 时的第一件事**：先跑 `.\tools\abi.ps1 -Status`。
> 覆盖是**关着**的（该文件被 `build.ps1 -Abi` 的 finally 撤回了，或换过机器 / 清过
> `.local/`），构建就会退回 arm64-only → x86_64 模拟器拒装。2026-10-31 第二次踩到。
> `.local/` 是 gitignore 的本地目录，不含他改动时不该被清理。

原理：`.local/local-abi.json`（gitignore）由 **entry/hvigorfile.ts** 通过
`overrides.buildOption.externalNativeOptions.abiFilters` 注入 hvigor pipeline。
**必须注入在 pipeline 里** —— 只改命令行脚本没用，IDE 点「运行」走的是它自己的
hvigor，读不到脚本参数（这是 2026-10-31 踩过的坑：改了 build.ps1 后 IDE 部署照旧失败）。

单次覆盖用 `.\tools\build.ps1 -Abi x86_64`（只管这一次，跑完撤回）；
想让 IDE 也能部署就用 `abi.ps1 -Set`，它能一直生效到 `-Reset`。

> x86_64 模拟器只能用来验收 UI，**它的证据不能外推到 API 24 / XT2 真机**。

## 静态内容生成

- 样例真源：`sample_vault/notes/` + `manifest.json`，运行 `python3 tools/generators/build_sample_vault.py`。
- 版本记录真源：`changelog.json`，运行 `python3 tools/generators/build_changelog.py`；App 包版本仍取 `AppScope/app.json5` / 运行时包信息。
- 两个脚本都提供 `--check`，提交前检查并连同生成产物提交；不要手改生成的 ETS、CHANGELOG.md 或原型标记区。
- 复用说明见 `docs/engineering/数据驱动页面.md`，不把个人笔记、令牌或运行时状态写入静态产物。

## 鸿蒙知识库工作流

与官方 Agent 的问答**一律落 `docs/harmonyos/`**，规则见其 `README.md`，摘要：

1. **提问前**查 `api_notes.md` 与 `qa/` 索引，问过的不重复问
2. 提问正文带上**本机 API / SDK 版本与设备**，末尾带**防编造约束**（查不到就答"未记载"，不许猜接口名）—— **提问原文不再入库**（2026-11-02 取消 `prompts/`）
3. 拿到回答：先存档 `qa/YYYY-MM-DD_主题_APIxx.md`（**「问了什么」要写到能复现提问的粒度**）→ 再提炼进 `api_notes.md`（每条带 ✅/⚠️/❓）→ 更新索引
4. 真机验证后把 ⚠️/❓ 改成 ✅ 并写**实测值**
5. 结论只准链接不准复制到别的文档；被推翻的加删除线保留（不删）

## 版本化开发（详见 `docs/releases/README.md`）

- **一个版本一个目录**（`v0.1` / `v0.2` …），每个目录必须有 `需求文档.md`
- **任何落码都必须能对应到当前版本需求文档里的某条需求** —— 需求池里没分配进版本的不许开工
- **纯代码修复豁免（2026-11-15）**：不改 UI 的代码修复（性能 / bug / 重构）不占版本需求、不立版本目录，直接落码，动机与数据写进提交信息和 `docs/`；涉及 UI 的改动仍必须走版本需求
- **开新版本 = 先建目录 + 先写需求文档，再动手写代码**（不许先写代码后补文档）
- 需求**只能从 `requirements_backlog.md` 分配进版本**，不许在版本目录里凭空新增
- **交给别人实现**：直接把该版本的 `需求文档.md` 交出去（范围、约束、验收都在里面）。**不再写 `实现提示词.md`** —— 该规则已于 2026-11-02 取消，历史文件全部删除
- 版本发布后**冻结需求文档**（它是承诺记录），遗留问题进 `验收记录.md` 或回流需求池

## 已知坑

1. **命令行构建必须设 `JAVA_HOME`** → 用 `tools\build.ps1`，否则 `spawn java ENOENT`。
2. **`.codegenie/` 是 IDE 误建的嵌套空 git 仓库**，会让 `git add -A` 报 `does not have a commit checked out`。已忽略，别去删。
3. **改完 `web/gitbridge/src` 必须重新打包并把产物一起提交**，否则真机跑旧代码。
4. **base64 只解一层**：桥接 `channel.onResult` 内部已解过，调用方别再解。
5. **Gitee 用 Basic（`username:私人令牌`），GitHub 用 `Bearer <PAT>` 且用户名留空** —— 两者不同。
6. **ArkTS 不允许无类型对象字面量**，HTTP 请求等要显式声明类型。
   ⚠️ **同样的事还有一条：ArkTS 不支持结构化类型**（10605030 `arkts-no-structural-typing`）。
   字段相同、名字不同的两个接口不能互传，只能抽公共基接口 + `extends`（详见
   `docs/harmonyos/api_notes.md` T9）。写通用工具函数时，形参收「只用到的最小接口」而不是某个具体结果类型。
7. ⚠️ **CodeMirror 6 基于 `contenteditable`，官方建议优先 `textarea`**（输入法兼容性更好）。M0.5 必须两者对比实测，否则 M2 可能被卡死。
8. **`.ps1` 必须是 UTF-8 with BOM**：PowerShell 5.1 在无 BOM 时按 GBK 读脚本，中文注释里的字节会被误解析成引号，报出「字符串缺少终止符」这类看起来毫无关联的错。新建 .ps1 后检查一次。
9. **PowerShell 里别用 `$profile` 当变量名**（它是自动变量 = 用户配置文件路径）；函数返回**单元素数组会被解包成标量**，`$x[0]` 会变成字符串首字符。
10. **改动 UI 开关类能力要想到 IDE 那条路**：命令行脚本的参数 IDE 读不到，必须注入 hvigor pipeline（见上面 ABI 覆盖）。

## 规范

- 中文文件名：**下划线，不用空格与连字符**。
- 涉及鸿蒙 API 的结论必须能指到 `docs/harmonyos/api_notes.md` 的具体条目，**不许凭记忆编接口名**。
- 决策写进 `docs/`（见开工前第 2 条），不要写进本文件。
