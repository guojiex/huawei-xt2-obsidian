# 鸿蒙知识库（HarmonyOS 问答与结论）

> 这里是**本工程与鸿蒙官方 Agent 之间所有技术问答的唯一存放处**，也是所有「HarmonyOS 行为结论」的**单一真源**。
> 无论哪个 Agent / 哪次会话来开发这个仓库，**先读这里，再动手**。

## 为什么要有这个文件夹

鸿蒙的很多行为（折叠态返回值、Web 组件通道、原子写语义）**文档没写、只能靠问官方或真机实测**。
这类知识有三个特点：① 问一次很贵；② 问错了（对方编造接口名）代价极大；③ 隔几轮会话就忘。

所以定死一条规矩：**所有与鸿蒙的问答，一律落在这个目录，不许散落在聊天记录里。**

---

## 目录结构

```
docs/harmonyos/
├── README.md          ← 本文件：规则 + 索引（唯一入口）
├── api_notes.md       ← 【单一真源】按主题分组的核实结论，长期维护
└── qa/                ← 每次问答的存档（原始/要点，一问一文件）
    ├── 2026-10-17_首批回答_API24.md
    ├── 2026-10-17_B组追问_Web组件.md
    ├── 2026-10-17_小艺智能体_端侧意图框架.md
    └── 2026-10-17_埋点与事件打点.md
```

| 文件 | 放什么 | 谁写 |
| --- | --- | --- |
| `api_notes.md` | **提炼后的结论**，按主题分组、带置信度标记、可直接照着落码 | Agent（拿到回答后） |
| `qa/*.md` | 这次问答**问了哪些问题、官方怎么答的**（要点清单，用于**防重复提问**） | Agent（拿到回答后） |

> **`prompts/` 已取消（2026-11-02 用户决定）**：提问原文不再单独入库，历史 12 份已删除（Git 历史可查）。提问的「问了什么」记在 `qa/` 存档里即可，**问题措辞决定了答案覆盖面这一点仍要在 qa 里写清楚**。

---

## 四条铁律

### 1. `api_notes.md` 是唯一真源，别处只准链接，不准复制

`docs/mvp_design.md`、`docs/open_questions.md`、代码注释里**只能写「详见 `docs/harmonyos/api_notes.md` A2」**，
不允许把结论文本复制过去。理由：结论会被推翻，抄一份就漏改一处。

### 2. 提问前先查，问过的不重复问

提问前**必须**先读 `api_notes.md` 与本文件底部的索引表。若问题已问过，只有三种情况值得再问：

- 官方答的是 ⚠️ 推断 / ❓ 不确定，而它**卡住了当前工作**；
- **API 版本变了**（升级 `compatibleSdkVersion` 后旧结论全部待复核）；
- 需要**追问细节**（原答太笼统）。

### 3. 不删旧结论，只标记推翻

被后续问答或真机实测推翻的结论，**保留原文加删除线**，写成：
`~~旧结论~~ → ❌ 已推翻（YYYY-MM-DD）：<原因>；新结论见 <位置>`。
理由：防止下一个 Agent 又走回同一条死路（我们已经在 `FoldSplitContainer` 上踩过一次）。

### 4. 置信度标记（落码前必看）

| 标记 | 含义 | 能不能直接落码 |
| --- | --- | --- |
| ✅ | 官方接口/文档明确记载 | 可以 |
| ⚠️ | 对方基于文档机制**推断** | 可基于已核实的 API 实现，记录推断和待验证风险 |
| ❓ | 官方文档未记载（对方诚实说"不确定"） | **不许押宝**，只做 spike 验证或绕开 |
| ⏸ | 方案暂缓（缺未验证的前提） | 等前提验证 |
| ❌ | 已推翻 | 禁止沿用 |

> 总原则：不把推断或未记载的能力当作已证实的平台事实，也不编造 API。可使用已核实的 API 实现并通过自动测试、模拟器或隔离探针验证；API24 / XT2 表现单独验收，真机验收不作为开始实现的前提。

---

## 工作流

### A. 要问一个新问题

1. 查 `api_notes.md` 和下方索引表 → 确认没问过（见铁律 2）
2. 组织问题：正文里带上**本机 API / SDK 版本与设备**，末尾带上**防编造约束**（"查不到就回答未记载，不要猜接口名"）——这两条决定答复能不能用，跟存不存档无关
3. 粘给鸿蒙官方 Agent / DevEco AI（提问原文不再入库）
4. 拿到回答后走 B

### B. 拿到官方回答

1. **先存档**：`qa/YYYY-MM-DD_主题_APIxx.md`，逐条记「问了什么 → 官方怎么答 → 标记」。逐字原文能留就留，留不下就写要点清单并注明。**「问了什么」必须写到能复现提问的粒度（问题条目 + 关键限定条件）**——提问原文不再单独入库，这一栏是判断「当时到底问没问过某一点」的唯一依据。
2. **再提炼**：把结论写进 `api_notes.md` 对应主题组，**每条必须带置信度标记**（✅/⚠️/❓）。
3. **更新索引**：在本文件底部索引表加一行。
4. **回填影响面**：结论推翻了既有设计，同步改 `docs/mvp_design.md` / 代码，并在 `api_notes.md` 的落地上表里记一笔。

### C. 真机验证之后

把验证结果**回写到 `api_notes.md`**：⚠️/❓ → ✅，并把**实测值**（如三屏态真实 `FoldStatus`、真实折痕 Rect）直接写进文档。
实测值比官方答复更可信，是知识库里价值最高的部分。

---

## 索引表（已问过的问题）

| 日期 | 主题 | 问题数 | 存档 | 关键产出 |
| --- | --- | --- | --- | --- |
| 2026-12-12 | v2.49 笔记内图片跟手浮条：bindMenu / bindContextMenu 触发语义核实（本机 API 26 SDK `26.0.0.105` 声明核对，非新问答） | 1 组 3 条 | — | 见 [api_notes AY1–AY3](api_notes.md)：✅ `bindContextMenu(content, responseType: ResponseType)` 的 `ResponseType` 枚举只有 `RightClick` / `LongPress`（enums.d.ts:2979），**不响应轻点**，@since 12 的 isShown 受控重载也只省样式不省手势；✅ `bindMenu` 锚点是绑定组件本身（默认 Placement.BottomLeft），Web 内图片不是 ArkUI 节点无法绑定；✅ SDK d.ts 无 `onContextMenuShow` 声明。结论：图片浮条沿用 v1.18 `bindPopup` + Blank 锚位 + `calculateAnchoredPopupLayout`（几何锚定 / 键盘避让 / 翻转夹取），不引入菜单组件；❓ 三形态 + 软键盘夹取随 v2.49 XT2 验收回填 |
| 2026-12-10 | v2.39 格式栏拖拽排序（本机 API 26 SDK 声明核对，非新问答） | 1 项结论 | — | 见 [api_notes L-27](api_notes.md)：`ForEach.onMove(handler:(from,to)=>void)` @since 12 是组件级长按拖拽重排，框架只移动组件不改数据、回调里自行 splice（封装为纯函数 reorderFormatDockActions）；无手柄限定 API（手柄仅视觉提示，整条 ListItem 为长按热区）、不支持跨 ListItemGroup；备选 `List.onItemMove` since 7 需编辑态未采用；仅可见行进 List 可拖、隐藏项沉底，行序由 Policy 纯函数 formatDockSettingRows 推导保证「设置顺序=编辑格式栏顺序」。⚠️ SDK 声明级，真机手势待验 |
| 2026-12-10 | **引导跳转「系统云空间设置」（v2.38 应用内开关打开后的系统页引导；本机 API 26 SDK 声明核对 + 社区资料，非官方 Agent 问答）** | 5 问 | [核对归档](qa/2026-12-10_云空间设置引导跳转_API26.md) | 见 [api_notes AN6](api_notes.md#an6-️-引导用户跳系统云空间设置无代开-api三档降级-want2026-12-10-sdk-核实--社区资料待真机)：✅ 无代开 API，只能引导；✅ `openLink` 自定义 scheme 必须 `appLinkingOnly:false`、无处理器抛 16000019、弃用 wantConstant 禁引用、包名 `getBundleInfoForSelfSync` 运行时取（双包不硬编码）；⚠️ 三档目标字面量（hicloud deeplink / `com.huawei.hmos.clouddrive` / `com.huawei.hmos.settings` + `application_info_entry`+`pushParams`）来自社区待 38.6 真机回填，落码固定降级链 + 全失败 toast 手动路径；触发点＝设置 Toggle 翻 ON、云同步页未开启态次按钮 |
| 2026-12-06 | **弹簧曲线与组件转场（v2.26 前置，本机 API 26 SDK 声明核对，非新问答）** | 3 组 API | [核对归档](qa/2026-12-06_弹簧曲线与组件转场SDK核对_API26.md) | 见 [api_notes AU1–AU3](api_notes.md#au-组弹簧曲线与组件转场2026-12-06v226-前置核实本机-api-26-sdk-声明核对)：✅ `curves.springMotion`（since 9，默认 0.55s/0.825）/ `responsiveSpringMotion`（since 9，默认 0.15/0.86/0.25）/ `interpolatingSpring`（since 10）均可用于 API 26；旧 `curves.spring` since 9 deprecated 禁用；✅ 弹簧曲线**忽略 duration**、不可 normalize/interpolate；✅ `AnimateParam.curve` 收 ICurve、`TransitionEffect.animation(AnimateParam)` since 10 可挂弹簧，纯淡入淡出用 `TransitionEffect.OPACITY`；⚠️ 窗口级 `loadContent` 无法加应用内转场，整改面限单页组件级（topView 硬切改 opacity、组件曲线换弹簧、弹窗维持系统转场），真机观感与系统减动效偏好（U1）仍 ❓ |
| 2026-12-05 | **v2.13 13.7 滚轮 / 触控板缩放与平移（本机 API 26 SDK 声明核对，非新问答）** | 4 API | — | 见 [api_notes AP5](api_notes.md#ap-组关系图谱图渲染路线2026-11-22-本机-sdk-声明核对)：✅ 滚轮 / 触控板是**所有组件的通用事件** `.onAxisEvent(AxisEvent)` `@since 17`（推翻 v2.13 首版「Canvas 无滚轮事件」据此延后 13.7 的结论）；✅ `AxisEvent.x/y` 组件坐标（vp）、`scrollStep?` **仅鼠标滚轮**（值域 0–65535）、`getVertical/HorizontalAxisValue()` 轴位移（vp 有符号）、`getPinchAxisScaleValue()` `@since 21` 触控板捏合比例（未接入，双指捏合仍走 onTouch）、`AxisAction.CANCEL=4`（**单 L**）；⚠️ 滚轮**方向语义未记载未实测**——13.7 实现方向取轴值符号（向下 = 缩小）、`scrollStep` 只当档数钳 `wheelStepMax=3`，模拟器 / XT2 验收核对、反了只翻符号 |
| 2026-11-23 | **zlib 流式 inflate 状态语义与逐条目解压能力（Y4 两轮踩坑后的官方求证；官方答复）** | 5 问 | [答复归档](qa/2026-11-23_zlib流式inflate状态语义_API24.md) | 见 [api_notes Y4 2026-11-23 补记](api_notes.md#y4--未核实边界实现期单测--设备验收补齐)：✅ 用法经官方确认无误（指南 = 每次 `inflate()` 后 `getZStream()` 拷回，`inflateInit2(-15)` raw deflate 为标准取值，官方口径 [-15,-8]）；✅ **API ≤ 24 无官方逐条目 / 可取消解压接口**（`OH_Archive_*` since 26 且仅整包）→ 自绘路线被官方背书，v1.36 选型不回炉；⚠️ `getZStream()` 真机/模拟器差异官方「未记载」建议工单 → 印证 2026-11-18 拍板（不依赖 getZStream，长度 + CRC32 权威）正确，**零代码改动**；`decompressFile` CRC/加密/symlink 行为均未记载 |
| 2026-11-22 | **关系图谱图渲染路线（v2.4 原生实现前收口；本机 SDK 声明核对，非官方 Agent 问答）** | 4 API | [核对归档](qa/2026-11-22_关系图谱图渲染路线_API24.md) | 见 [api_notes AP1–AP4](api_notes.md#ap-组关系图谱图渲染路线2026-11-22-本机-sdk-声明核对)：✅ 无现成图谱组件需自绘；Canvas/CanvasRenderingContext2D since 8 首选（本仓 v1.63 已落地）；✅ XComponent since 8 / RenderNode since 11 / OffscreenCanvas since 12 / NodeContainer since 8 均 ≤ API 24；⚠️ OffscreenCanvas「独立线程离屏渲染」完整链路未逐条坐实；❓「Canvas 8000px 上限」为 AI 转述官方未坐实；方向收口＝首选 Canvas + 力导向，原生实现前先 spike |
| 2026-11-21 | **桌面静态快捷方式 icon 规格（v2.0 长按弹层显示成应用图标后的选型核实）** | 4 问 | [答复归档](qa/2026-11-21_桌面快捷方式icon规格_API24.md) | 见 [api_notes AO4](api_notes.md#ao-组应用静态快捷方式长按图标--x-键2026-11-21-本地官方文档库核实)：✅ icon = 资源索引（官方示例均 `$media`），推荐分层图标（前景显示 450×450px / 资源 1024×1024px 透明层、背景 1024×1024px）；✅ 设计规范两格式：SVG 优先（透明背景 24×24vp）或 PNG 1024×1024px 正方形无需圆角（系统最大圆角遮罩裁切）；✅ icon 可缺省（缺省值为空）；❓ 多密度套图 / `$symbol` 支持 / 弹层对 icon 的裁剪底容器缩放 / 弹层与九宫格规格一致性 / 系统应用快捷方式图标资源 / 缺省时展示效果：均未记载；⚠️ 实操结论归 v2.0：复用完整应用图标=显示成应用图标，对齐系统功能入口应改用透明 24×24vp 单色 SVG 线性图标（Symbol 风格）或 1024×1024px 透明前景 PNG |
| 2026-11-21 | **华为云空间同步 = Core File Kit 端云文件协同（需求池 C 节候选 API 24 前置核实）** | 8 问 | [答复归档](qa/2026-11-21_云空间端云文件协同_API24.md) | 见 [api_notes AN1–AN5](api_notes.md#an-组华为云空间同步--core-file-kit-端云文件协同2026-11-21-官方答复--本机-sdk文档库复核)：✅ HarmonyOS 路径 = 端云文件协同（非 Drive Kit），笔记库放 `context.cloudFileDir`（/data/storage/el2/cloud）自动双向同步，`@ohos.file.cloudSync` namespace since 11 / FileSync 12 / CloudFileCache 11，API 24 可用（指南门槛 SDK 21+，设备 HarmonyOS 6.0.0.115+ / 云空间 6.0.0.300+）；✅ `app.json5` `cloudFileSyncEnabled` + 用户侧开关、零新增权限；✅ Location 1/2/3 三态、下行 Location=2 须 `CloudFileCache.start` 缓存后可读；✅ 并发约束（FileSync.start 有限并发、CloudFileCache ≤10、startBatch since 20 单批 ≤400 URI）；✅ `getCachedTotalSize`/`cleanAllFileCache` since 26 API 24 不可用；❓ 多设备冲突策略/版本历史接口/AGC 前置/数量大小限制全部未记载，双机冲突实测 ⏸ 排期前做 |
| 2026-11-20 | **PDF 引擎 createPdf 与 PDF Kit 渲染（v1.94 真机验收前六问；官方答复 + 本机 SDK 逐条坐实）** | 6 问 | [答复归档](qa/2026-11-20_PDF引擎createPdf与PDFKit渲染_API24.md) | 见 [api_notes AD7 / AD8](api_notes.md#ad-组pdf-导出2026-11-10v153-前置核实本机-sdk-声明核对)：✅ `@media print` 在 createPdf（Chromium print 管线）生效有官方记载，`PdfConfiguration` 口径（英寸 / scale 钳制 / `shouldPrintBackground` 默认 false）无 API 24/26 差异标注；❓ **三个行为点未记载只能真机验**：视口布局 print 截断、捕获层遮挡下产物完整性、`position:fixed` 表现（即 v1.94 §2 验收项，零返工）；✅ PDF Kit 渲染 API 24 边界坐实：`getAreaPixelMap` since 12 可用（落地用此）、`getPixelMapWithPages` since **26 不可用**、**`PdfPage.render` 不存在**（v1.94 需求文档 §3.4 提法有误、落码无影响）；✅ 错误码：createPdf 401/17100001，PDF Kit 1011301001~1011301006 |
| 2026-11-18 | **模拟器 FOLDER 模式能力缺失定性、官方依据与绕行**（2026-11-17 轮遗留 3 问的追问；官方答复 + 本机文档库复核 + 既有实测互证） | 3 问 | [答复归档](qa/2026-11-18_模拟器FOLDER模式能力缺失_API24.md) | 见 [api_notes T11 2026-11-18 补记](api_notes.md#t11--folder-模式选择路径交互细节未记载形态不可控以真机为准2026-11-17-官方答复--xt2-实测--本机-sdk-复核)：✅ x86_64 模拟器 FilePicker 未实现 FOLDER 目录选中交互（无成功案例、无参数可解，与 11-17 uitest 实测互证）；✅ 官方依据＝**通用错误码 804**「模拟器不支持此API」（本机文档库原文核实），《模拟器与真机的差异》未记载 FilePicker；✅ **重磅更正：官方指南明文 Phone 设备自 API 26.0.0 起才支持 FOLDER selectMode（此前仅 2in1）**→ T1「API 24 可以用」只对 SDK 声明层成立，API 24/25 Phone 预期 canIUse=false 走既有 -2 降级，XT2（API 26）不受影响，**v1.5 外部库实际可用下限＝系统 API 26 的 Phone**；⚠️ canIUse 识别不了模拟器 Picker 缺口（API26 模拟器实测为 true 仍选不了）；⚠️ 答复「maxSelectNumber 不生效」口径不精确、示例 `productModel` 判模拟器无明文不采纳 |
| 2026-11-17 | **FOLDER 模式「选择路径」Picker 交互与真机/模拟器形态差异**（官方答复 + 本机 SDK 复核 + XT2 hdc 实测） | 3 问 | [答复归档](qa/2026-11-17_FilePicker_选择路径交互_API24.md) | 见 [api_notes T11](api_notes.md)：FOLDER 模式真机交互细节（右上角对勾确认、行点击选中、无底部按钮）❓ 官方未记载——FilePicker 是系统应用、文档不承诺其 UI；真机/模拟器形态差异成因 ❓ 未记载，但确认 Picker UI 由设备预装系统应用渲染、**Picker 界面验证以真机为准**（模拟器「我的手机」弹窗非规范形态）；✅ `DocumentSelectOptions` 无控制 UI 形态的参数（字段清单本机 SDK 逐条复核；`allowsMulFolderSelection` since 26.0.0 且 d.ts 注释限 2in1，答复漏提）；✅ XT2 实测：确认＝右上角对勾、点行＝选中、点箭头＝展开、钻层级不出现底部按钮 |
| 2026-11-13 | **手势条区域应用内容延伸 / 沉浸式规范**（用户质疑 AE1「应用内容按规范不应使用」后向官方求证；官方答复 + 本机 SDK 复核） | 5 问 | [答复归档](qa/2026-11-13_手势条区域应用内容延伸_API24.md) | 见 [api_notes AE1 更正 / AE2](api_notes.md#ae-组expandsafearea-与底部系统安全区2026-11-13)：✅ **导航条区域非系统独占**，官方 UX 标准要求可滚动内容显示在小白条下方、铺满物理下沿，仅固定交互控件避让（推翻 AE1 该断言）；✅ 取高 `getWindowAvoidArea(TYPE_NAVIGATION_INDICATOR)`（since 11）+ `on('avoidAreaChange')`（since 9）；✅ 小白条深浅 `setWindowSystemBarProperties.navigationBarContentColor`（since 8，仅全屏主窗口生效）；❓ 三折叠各形态高度未记载、不硬编码 26vp；⚠️ 本应用现状（交互内容止于安全区、底部 26vp 空带）不符合官方 UX 标准，落地需版本需求承接 |
| 2026-11-10 | **指关节双击截图官方追问**（v1.33 定向追问 + 本机 SDK 逐条复核） | 5 问 | [答复归档](qa/2026-11-10_指关节双击截图追问_API24.md) | 见 [api_notes O5](api_notes.md#o5-指关节双击截图用户转贴答复公开帮助文档与本机-sdk-核对2026-11-05) 2026-11-10 补记：✅ **API 24 无任何生产可用的指关节识别/监听接口**（`SourceType` 仅 TOUCH_SCREEN/PEN/TOUCH_PAD、`gestureEvent` 仅 5 手势，均本机 SDK 核实）；✅ API 26 智慧手势（`SmartGestureController` since 26.0.0）为隔空手势、与指关节无关、无降级途径；⚠️ 系统级行为（前台含 ArkWeb 焦点默认生效、无需任何配置、无开关查询 API）待 XT2 实测；⚠️ 答复建议的 `screenshot.capture` 兜底需新增权限，与硬约束 13 冲突不采纳 → **应用零代码零权限，剩余仅设备验收** |
| 2026-11-08 | **键盘避让 OFFSET_WITH_CARET 与 ArkWeb 避让叠加**（官方文档型答复 + 本机 SDK 复核；v1.46 46.8） | 5 问 | [答复归档](qa/2026-11-08_键盘避让OFFSET_WITH_CARET与ArkWeb叠加_API24.md) | 见 [api_notes L-21](api_notes.md)：`OFFSET_WITH_CARET`(14) 按需上抬、光标变化再触发 ✅；**`WebAttribute.keyboardAvoidMode`(12) 仅 UIContext=RESIZE 时失效**——OFFSET 系下生效且默认 `RESIZE_CONTENT` 与页面上抬双重避让 ⚠️ → `WebKeyboardAvoidMode.RETURN_TO_UICONTEXT`(22，≤24) 收敛 UIContext 一级 ✅ 已落地（编辑器 + 预览两 Web）；弹窗自避让（16vp 间距）不受页面模式影响 ✅；Web 内 contenteditable 光标感知 / `windowSizeChange` 不触发 / avoidArea 报值 ❓ 未记载，XT2 真机验收 |
| 2026-11-08 | **焦点 requestFocus 错误码族 / 节点预查询 / 全局异常兜底**（官方文档型答复 + 本机 SDK 复核） | 5 问（L-19 待官方确认清单） | [答复归档](qa/2026-11-08_焦点requestFocus错误码与全局兜底答复_API24.md) | 见 [api_notes L-19 回填 / L-20](api_notes.md#l-20-✅-requestfocus-错误码族--节点预查询--errormanager-全局兜底官方答复--本机-sdk-复核2026-11-08)：错误码族 `150001`（不可获焦）/`150002`（祖先不可获焦）/`150003`（不在树上）✅，ArkTS **无静默变体** ✅；预查询 `getAttachedFrameNodeById`(12) ✅ 但挡不住 150001/150002，try-catch 不可省；`errorManager.setDefaultErrorHandler`(21，API 24 可用，主线程限定、链式、返回前序处理器) ✅，不替代调用侧 try-catch；落地 v1.46 |
| 2026-11-08 | v1.42 SM 抽屉整列触摸死区根因（onTouch 六层插桩实测，非新问答） | 1 项结论 | — | 见 [api_notes L-18](api_notes.md)：无背景全屏容器自身默认参与命中并阻塞下方兄弟——未平移的兄弟 Stack 整块吞掉抽屉列触摸（a11y 树不可见）；修复 = 该容器加 `hitTestBehavior(HitTestMode.None)`，UiSmDrawer 套件 0/2 → 2/2 |
| 2026-12-07 | v2.29 简单模式列表编辑弹窗（API26 x86_64 模拟器实测，非新问答） | 1 项结论 | — | 见 [api_notes L-26](api_notes.md)：ForEach 的 key 不能含 index——删中间项后 index 前移、key 全变导致 ArkUI diff 错位（列表项少渲染、同 Column 末子按钮 Row 消失），改用模型稳定身份字段 rowId 做 key；附参数式 `TextInput({text})` 首帧绑定同步触发一次同值 onChange 导致脏标记误置，onChange 入口加相等短路。模拟器证据不外推 XT2 真机 |
| 2026-12-07 | v2.28 知识图谱舞台浮层定位修复（API26 x86_64 模拟器实测，非新问答） | 1 项结论 | — | 见 [api_notes L-25](api_notes.md)：`position()` 与 `offset()` 同用时 offset 被整体忽略（官方 FAB 问答 + 位置文档佐证），四浮层改 `position` 的 Edges 形态（@since 12，SDK units.d.ts:2284 / common.d.ts:20390）后两形态几何与边距全部恢复；同轮实测三折叠 `-foldedState` 取值为 single/double/triple（回填 AA6）。模拟器证据不外推 XT2 真机 |
| 2026-11-07 | **系统字号缩放 + 模拟器形态切换**（v1.10 基础无障碍，API26 模拟器环境） | 7 问 | [问答归档](qa/2026-11-07_系统字号缩放与模拟器形态切换_API26.md) | 见 [api_notes AA1–AA6](api_notes.md#aa-组系统字号缩放与模拟器形态切换2026-11-07-官方问答--本机-sdk-核对)：**应用字体默认不跟随系统字号，必须 `configuration.json` 配 `fontSizeScale: "followSystem"` + `app.json5` 引用**（AA1，v1.10 地基）✅；读取/订阅 `Configuration.fontSizeScale`(10) / `onFontSizeScaleUpdated`(24) / `UIContext.getMaxFontScale()`(13) ✅（AA2）；Text `maxFontScale/minFontScale` 语义 ✅（官方说 API18、本机 d.ts @since 12，均 ≤24，AA3）；命令行改系统字号 ❓ 未记载，只能滑条（AA4）；字号(fp) 与显示大小(density) 独立维度 ✅（AA5）；模拟器折叠形态宿主侧 CLI `Emulator -foldedState` ✅、三折叠取值 ✅ 2026-12-07 实测为 `single/double/triple`（AA6，见 L-25 行） |
| 2026-11-06 | v1.36 前置核实：ZIP 导入解压 / picker 限定 `.zip` / 取消与空间不足（本机 SDK 声明核对，非新问答） | 3 组能力 | [核对归档](qa/2026-11-06_ZIP导入解压能力_API24.md) | 结论见 [api_notes Y1–Y4](api_notes.md#y-组zip-导入解压2026-11-06v136-前置核实本机-sdk-声明核对)：逐条目解压方案 ✅ 成立（`createZipSync` + `inflateInit2` Raw Deflate [-15,-1] 均 since 12，自绘 EOCD/Central Directory 校验先行，36.5「解压前检测」不依赖系统拒绝）；`fileSuffixFilters` ✅ since 10 限定 `.zip`；取消走条目间标志、空间不足 `13900025` + `statfs.getFreeSizeSync` since 10 ✅；`ZStream` 运行时语义 ⚠️ 待实现期单测与设备验收 |
| 2026-11-04 / 2026-11-05 | 指关节双击截图（用户转贴 AI 答复、公开帮助文档与本机 SDK 声明核对） | 5 组 + SDK 复核 | [答复与 SDK 复核](qa/2026-11-04_指关节双击截图答复_API24.md) | `screenshotAppEvent` 自 API 20 可用但不含手势来源；`screenshot.capture` 需要权限；`knuckleKnock` 是测试 API；XT2 / API24 系统行为待验，见 [api_notes O5](api_notes.md#o5-指关节双击截图用户转贴答复公开帮助文档与本机-sdk-核对2026-11-05) |
| 2026-11-02 | **子线程文件 IO / 备份判定 / 端侧意图声明与权限 / 自建智能体资格 / 后台任务与通知**（六组 28 条官方问答 + 本机 SDK 版本表核对） | 6 组 28 条 | [答复与核对归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md) | 见 [api_notes C4–C6 / F2 / F11 / F17 / F18 / N1–N3](api_notes.md)：taskpool 子线程 IO ✅、**context 不能传进 taskpool**（传路径字符串）✅、`AsyncRunner`(since 18) 限流 ✅、跨线程并发写**官方不保证** ⚠️；备份按**运行时设备形态**判定，声明 `2in1` **不连坐** phone ✅（体积上限仍 ❓、无主动触发 API ✅）；`@InsightIntentEntry` **since 20 → API 24 可用** ✅、意图**无需权限** ✅、`sendIntentResult` since 23 ✅、`insightIntentsSrcEntry` 数组仍 ❓（SDK 里查无此标识）；⚠️ **答复推荐的两条 API 24 用不了**：`openNotificationSettingsWithResult` 与 `createA2AServer` 均 **since 26.0.0**（前者替代 `openNotificationSettings` since 13）；✅ **AI 编辑 / 多轮工具调用无对应长时任务类型，归任何一类都属超范围** → 假后台彻底不做什么形态：前台执行 + 快速返回 + `sendIntentResult` 延迟回传；短时任务 5 秒申请窗 / ≤3 / **不可续期** ✅；❓ Agent 程序化通道、loop 控制、调用语义（去重 / 轮数 / 超时）、免审边界与三者绑定全部未记载；❓ **本轮漏问**「如何用 hdc / DevEco 直接触发并断点端侧意图」，见 F17 |
| 2026-11-02 | **应用内检测更新能力**（官方答复 + 本机 HMS SDK 声明核对） | 7 组 | [答复与核对归档](qa/2026-11-02_应用内检测更新能力答复_API24.md) | 见 [api_notes V1–V12](api_notes.md#v-组应用内检测更新appgallery-kit-updatemanager2026-11-02)：`@kit.AppGalleryKit` 的 `updateManager.checkAppUpdate` / `showUpdateDialog` **`@since 5.0.0(12)`、无需权限、Stage only** → **方向 A 成立**；应用侧**只有 `updateAvailable` 可用**，市场版本号字段是 `@since 6.0.0(20)` 的元服务专用，**不读、不比较**。⚠️ 答复两处挂错：「30 分钟 / 每天六次」是 `on('updateChange')` 元服务监听的约束，`checkAppUpdate` 阈值 ❓ 未记载；`showUpdateDialog` 抛错列表**无** 1009400003。平台无强更通道，自行下载安装未开放 |
| 2026-11-02 | v1.12 预览缩放与 PinchGesture（**补录**，本机 SDK 声明核对，非新问答） | 1 组 | — | 见 [api_notes W1](api_notes.md)：`PinchGestureInterface` 与 `onActionUpdate` 经重新读取声明确认为 `@since 7`（起始版本满足 API 24）；ArkWeb 内滚动 / DOM 触摸与 ArkUI 手势的竞争关系**无任何记载**，v1.12 仍不接入双指与 Ctrl+滚轮。⚠️ 该轮结论此前只在 v1.12 版本档案里，`api_notes` 从未落条目，导致版本档案的链接指向不存在的小节 —— 本次补齐并修链 |
| 2026-11-02 | v1.11 在线隐私政策查看（本机 API26 SDK 声明核对，非新问答） | 6 组接口 | [核对归档](qa/2026-11-02_ArkWeb隐私政策查看SDK核对_API24.md) | 见 [api_notes B9](api_notes.md#b9-关于页在线隐私政策查看2026-11-02)：页面加载、网络 / HTTP / SSL 错误回调和重试所需接口注解均不高于 API 24；API26 TripleFold 模拟器已检查单 / 双 / 三屏入口及单 / 三屏在线加载和返回，API24 / XT2 仍待用户手动验收 |
| 2026-11-01 | v1.8 专注模式入口无障碍名称与提示（本机 API26 SDK 声明核对，非新问答） | 1 组 | — | 见 [api_notes L-15](api_notes.md#l-15-v18-专注模式入口无障碍名称与提示本机-sdk-声明)：accessibilityText 自 API 11、accessibilityTextHint 自 API 12；屏幕阅读器与 API24 / XT2 表现待验 |
| 2026-11-01 | v0.10 减动效（本机 API26 SDK + 官方公开资料核对，非新问答） | 1 组 | [核对归档](qa/2026-11-01_v0.10减动效SDK与官方文档核对_API24.md) | 见 [api_notes U1](api_notes.md#u-组减少动态效果偏好与arkui-动画)：`getValue` 声明 since 10；缩放项 deprecated since 21；其系统偏好含义与 ArkUI 动画联动仍 ❓，不进入关键路径 |
| 2026-10-31 | v1.5 前置核实：外部目录选择、持久授权与递归读写（本机 SDK 声明 + 官方文档核对，非新问答） | 4 组能力 | [核实归档](qa/2026-10-31_外部目录授权能力_API24.md) | 结论见 [api_notes T1–T10](api_notes.md#t-组外部目录选择与持久授权2026-10-31v15-前置核实)：选目录 ✅ API 24 可用；持久授权 ✅ XT2 实测 **SYSTEM_GRANT / NORMAL**（用户已拍板申请 `FILE_ACCESS_PERSIST`，不再依赖含 ACL 的 debug profile）；递归读写 ✅ T5–T7 已由官方答复 + 设备实测双向坐实（fdopendir 枚举 / Native POSIX 写删改名）；变更感知 T8 无官方 watcher，只能轮询；T9/T10 为编译侧结论 |
| 2026-10-31 | 模拟器 AgentKit 动态加载与设备识别答复核对（用户提供的 AI 答复，非官方答复） | 方案与代码片段核对 | [答复核对归档](qa/2026-10-31_模拟器AgentKit动态加载与设备识别答复核对_API24.md) | 见 [api_notes F1](api_notes.md)：`productModel` 门禁与按需动态加载是隔离方向；具体动态组件挂载、缺 HSP 触发行为和 XT2 仍待验证；当前 main 静态导入仍会阻断模拟器启动 |
| 2026-10-27 | 客服智能体 / Skill 接入建议与官方文档核对 | 2 条路线 | [核对归档](qa/2026-10-27_客服智能体与Skill接入建议_API24.md) | 见 [api_notes F16](api_notes.md)：推荐沿用托管 Agent + 端插件；Skill 亦可接端插件，但不自动解决入口、端执行器与设备条件；不恢复排期 |
| 2026-10-27 | WriteStream 二进制写入规格与需求反馈 | 领域专家回复 | [答复原文与需求草稿](qa/2026-10-27_WriteStream_二进制写入规格答复.md)；结论见 [api_notes.md C1](api_notes.md#c1-原子写--用官方-atomicfile-替换自研-tmprename) | 用户带回答复；适用版本范围未提供，需求草稿未提交 |
| 2026-10-27 | API 24 新建图片附件的写入方案与 AtomicFile 是否强制 | 4 项核实 | **官方提问仍未发**（区分平台要求、推荐方案和应用自身的工程约束） | **工程侧结论已定**：`AtomicFile` 是本项目的完整性策略而非平台强制 API，新建唯一附件按 [api_notes C1](api_notes.md#c1-原子写--用官方-atomicfile-替换自研-tmprename) 与 [Q1](api_notes.md#q1-picker-uri-的授权范围与-sdk-声明存在不同表述) 处理，见 `AGENTS.md` 硬约束 10 |
| 2026-10-26 | Share Kit / 本地 ZIP 官方文档与 SDK 声明核对（非新问答） | 3 组 API 边界 | [核对归档](qa/2026-10-26_ShareKit与本地打包_API24.md) | 结论见 [api_notes O1–O3](api_notes.md)：API 起始版本满足 API 24；接收授权生命周期及 Markdown 长图输出仍待验证 |
| 2026-11-03 | ArkWeb 固定宽度长图截图（本机 SDK + 官方组件截图指南核对，非官方 Agent 问答） | 4 项能力边界 | [核对归档](qa/2026-11-03_ArkWeb长图截图宽度_API24_SDK核对.md) | 见 [api_notes O4](api_notes.md#o4-固定宽度-arkweb-长图离屏截图能力未证实2026-11-03-sdk-核对)：快照限组件布局边界；Surface API 版本满足 API24，但当前分享 Web 为 `SYNC_RENDER`；固定宽度完整捕获未证实 |
| 2026-10-26 | 小艺开放平台官方文档对照（非新问答） | 两份待问清单对照 | [核对归档](qa/2026-10-26_小艺开放平台文档对照_API24.md) | 结论见 [api_notes F1 / F9–F11](api_notes.md)：入口、通信方向、配置前置和版本边界；保留未解问题，不恢复实施排期 |
| 2026-10-26 | 小艺自绘按钮拉起答复与官方 API 对照（社区答复） | 3 项入口问题 | [核对归档](qa/2026-10-26_小艺自绘按钮拉起答复_API24.md) | 结论见 [api_notes F1](api_notes.md)：两条答复对“无自绘按钮启动 API”结论一致；Stack 叠放是未验证建议，原按钮接线仍无公开依据 |
| 2026-10-22 | **API 24/26 AtomicFile.startWrite 用法与失败处理** | 5 | [答复归档](qa/2026-10-22_API24_AtomicFile_startWrite_用法答复.md)（「问题」列即当时的提问清单） | 写入成功用 `finishWrite()`、失败用 `failWrite()`；答复称同步异常的 catch 也调用同一实例 `failWrite()`；不显式关闭返回流。13900020 通用含义已明确，具体触发原因仍未知，详见 [`api_notes.md`](api_notes.md) |
| 2026-10-17 | 首批核实（三折叠 / Web 组件 / 文件存储 / HAR 发布 / 权限网络） | 20 | [`qa/2026-10-17_首批回答_API24.md`](qa/2026-10-17_首批回答_API24.md) | 三折叠恒为 `phone`；折痕接口只返回**单个 Rect**；`FoldSplitContainer` **已否决**；原子写改用 `AtomicFile`；令牌存 `@kit.AssetStoreKit`；`runJavaScript` 长度未记载 → 大数据走 `WebMessagePort`；前台 clone/push 无需额外权限 |
| 2026-10-17 | **B 组追问**（Web 组件六问） | 6 | [`qa/2026-10-17_B组追问_Web组件.md`](qa/2026-10-17_B组追问_Web组件.md) | **拦截方案 ❌ 否决**（`getRequestBody()` 返回 string，push 二进制有风险）；**NodeContainer 卸载会重载页面 → 推翻**，改 `visibility(Hidden)` 常驻；`WebMessagePort` 在 rawfile 可用、支持 ArrayBuffer、上限未记载（分块 4MB）；Worker 可用且 **port 可 transfer 进去**；中文输入法仍 ❓ 且**建议 textarea，与 CodeMirror 6 冲突** |
| 2026-10-17 | **原生埋点能力**（hiAppEvent / UIObserver 做展示·点击·页面上报） | 6 | [`qa/2026-10-17_埋点与事件打点.md`](qa/2026-10-17_埋点与事件打点.md) | **无需第三方 SDK**：曝光 `onVisibleAreaApproximateChange`(17+) / 点击 `UIObserver.on('willClick')`(12+) / 页面 `navDestinationSwitch`(12+)，**API 24 全部可用**；`hiAppEvent.write` 落盘 + `addWatcher` 累积触发批量 `takeNext()` 上报；**全局无侵入**方案（组件只声明 `.id()`/`.customProperty()`，Ability 层统一监听）最匹配文件树；⚠️ 可见区域计算**不支持遮挡与旋转**；🔴 **笔记内容一律禁止进埋点** |
| 2026-10-17 | **小艺智能体 + 端侧意图**（Insight Intent 做笔记编辑） | 9 | [`qa/2026-10-17_小艺智能体_端侧意图框架.md`](qa/2026-10-17_小艺智能体_端侧意图框架.md) | 方案骨架：`FunctionComponent` 拉起自建智能体 + `@InsightIntentEntry` 端侧执行 + git 版本底座；**锚点定位法**是细粒度修改的关键；⚠️ **`onCreate → onExecute` 不建 window → 后台执行时 Web 组件不存在 → 我们的 Web 内 git 无法 commit**（架构冲突，出路待拍板）；⚠️ 官方示例用 TRUNC 覆盖写，**须改 `AtomicFile`** |
| 2026-10-17 | **折痕接口追问**（带五态真机实测反馈） | 5 | [`qa/2026-10-17_折痕接口追问_实测反馈.md`](qa/2026-10-17_折痕接口追问_实测反馈.md) | 官方**无法定性**「两条中心相同 + 五态不变」，倾向系统侧实现限制；**`getLiveCreaseRegion()`（@since 20）为首选替代**（⚠️ 官方示例写错：是 `Display` **实例方法**，须 `getDefaultDisplaySync().getLiveCreaseRegion()`）；**断点方案 = 官方最佳实践**（印证 A3）；「左/右两屏 FS 都=1」**符合预期**（印证 A1）；无设备级常量；`FoldSplitContainer` 措辞修正为「三分栏语义 + 预设比例都不匹配」 |

> **2026-10-25 的 API 24 小艺本地操作接入提问**当时尚未发送。2026-10-27 客服答复与官方文档已明确托管 Agent + FunctionComponent + 端插件路径；未解决的 API 24 执行细节、绑定、设备和审核条件见 F 组，**不要按当时那份未发送的问题原样重发**。

> **2026-10-26 核对增量**：上段 F-A 的接口存在性已补证据，后续不重复提问；其余缺口按 [本次归档](qa/2026-10-26_小艺开放平台文档对照_API24.md) 收敛。F-C 的历史优先级不再适用于首期无 Web/git 的本地操作；真实接入排期保持暂缓。

> **同日续查**：单 Agent、云工作流、端插件、无面板数据交互答复和端侧问答设备限制已补入同一归档；正式结论见 [api_notes F12–F14](api_notes.md)。研究使用当前 API 26 SDK，未调整 API 24 兼容下限；平台托管工具链和自有聊天页模型 Provider 仍须区分。

### 仍未解决（下次提问优先从这里挑）

| # | 问题 | 卡住什么 | 状态 |
| --- | --- | --- | --- |
| ~~A-3~~ | ~~除 `FoldSplitContainer` 外，官方有无面向三折叠三屏态的**多列横排**方案~~ | ~~若有，可省掉自绘 + 真机校准~~ | ✅ **已答**（2026-10-17 折痕追问 Q4）：**没有**。官方立场是「布局适配优先基于响应式断点」，`FoldSplitContainer` 只有 `PresetSplitRatio` 三档预设且不对齐折痕 → **自绘等分是官方认可路线**，不必再找 |
| **C1-API26** | API 26 模拟器 clone 写 `.git/config` 时 `AtomicFile` 返回流的 `WriteStream.write(Uint8Array, ...)` 报 13900020 | v0.3 clone | 🟡 实时 hilog 记录 `Illegal write buffer or encoding` / `Failed to resolve buf and options`；旧 `startWrite failed` UI 标签由共享 `try/catch` 误标，分阶段捕获后定位到 `WriteStream.write()` 参数解析路径。`utf8`、不传 encoding、复制字节数组仍复现；具体原因未知，只在 API 26 模拟器实测，API 24 / XT2 未测试。见 [`api_notes.md`](api_notes.md)、[v0.3 §6](../releases/历史版本归档.md#v03-需求文档)；就此追问过官方「返回流的二进制 `write()` 规格」，答复见 [2026-10-27 WriteStream 答复](qa/2026-10-27_WriteStream_二进制写入规格答复.md) |
| ~~B-1~~ | ~~`onInterceptRequest` 能否拿到 POST body~~ | ~~同步层能否简化为拦截~~ | ✅ **已解决**：能拿到但是 `string`，**拦截方案否决**，转发为最终方案 |
| ~~B-2~~ | ~~`WebMessagePort` 在 rawfile 页面能否建立~~ | ~~大数据通道选型~~ | ✅ **已解决**：可用、支持 ArrayBuffer；剩「上限多少」只能真机测 |
| B-7 | `runJavaScript` 的**实际**长度上限、`WebMessagePort` 单条 ArrayBuffer **实际上限** | 分块大小怎么定 | ❓ 只能真机二分法测 |
| B-8 | 列表组件（List / ListItem 一类）在 **API 24** 是否提供**侧滑出操作区**的官方能力？接口名与用法是什么？ | 文件树左滑操作条怎么实现（自己写手势还是用官方能力） | ❓ 待问（**别凭记忆编接口名**） |
| **F-C** | **后台意图执行（`UI_ABILITY_BACKGROUND`）时，同一 UIAbility 里已挂载的 ArkWeb 组件是否可用？能否跨 Web 边界调用页面内 JS？** | **直接决定「AI 改笔记」里 git commit 走哪条出路**（见 `api_notes.md` F6） | ❓ **待问（AI 功能的第一优先问题）** |
| F-A | `@kit.AgentFrameworkKit` 的 `FunctionComponent` / `FunctionController` 在 **API 24** 是否存在？最低支持版本？ | App 内对话入口能不能做 | ✅ 文档已核实，见 [F1](api_notes.md)；自有消息/工具 Provider 与设备表现仍待验，不重复问接口存在性 |
| F-B | `@InsightIntentEntry` 在 API 24 是否可用？`insight_intent.json` 的 `insightIntentsSrcEntry` **是否支持数组**？文件放哪个目录？ | 意图声明能不能写 | ❓ 待问（官方自己也不确定） |
| F-D | 自建智能体 + 技能（MCP / 插件）发布到**自己智能体**的确切流程，是否真免人工审核 | AI 功能上架路径与周期 | ❓ 待问 |
| F-E | 端侧意图是否需要额外权限声明？真机怎么调试意图调用？ | 落码前准备 | ❓ 待问 |
| G-A | `hiAppEvent.write` 是否需要权限？事件落盘是否在应用沙箱内？ | 埋点链路能否零权限落地 | ❓ 待问（**埋点后置，不阻塞**） |
| G-B | `UIObserver.on('willClick')` 只能观察，还是能拦截点击？ | 埋点是否够用（观察即可满足） | ❓ 待问 |
| G-C | `customProperty()` 的值有无类型 / 长度限制？ | 组件标识怎么编码 | ❓ 待问 |
| **H-1** | **API 24 下运行时读取自身 `versionName` 的确切接口与所需 flag**？读自身包信息要不要权限？ | 「关于」页显示版本号 | ❓ 待问（**别凭记忆写接口**） |
| H-2 | `bundleManager` 的同步版本（如 `getBundleInfoForSelfSync`）在 API 24 是否可用？ | 同上，实现选型 | ❓ 待问 |
| **J-91** | **API ≤ 26 把应用内带截止日期的任务写入系统待办 / 提醒的可用路线**：系统日历事件 / 提醒、代理提醒、华为备忘录 / 系统待办、小艺 / 系统意图框架各自有无公开接口、接口名与 `@since`、所需权限及权限名、能否更新 / 删除 / 标记完成、条目数量上限、应用卸载后行为、是否在负一屏 / 系统待办可见 | **v2.91 91.0 API 门禁**；未过不落码，不得凭记忆写接口名或权限名 | ❓ 待问（问题见下方「v2.91 / v2.77 拟问草稿」） |
| **J-77** | **API ≤ 26 应用内只读渲染当前库本地 PDF（含外部授权 URI）并取得用户真实选区文本与可靠 1-based 页码**：官方组件 / 接口名与 `@since`、是否支持本地文件与沙箱外授权路径、是否可翻页 / 按页取用、选区取字与页码映射能力、扫描无文字层 / 加密 / 损坏 PDF 的区分、是否需新增权限或第三方依赖、API 26 模拟器与 XT2 真机限制 | **v2.77 G1 可行性门禁**；未过停在探针，不用 OCR / 截图 / 系统预览冒充 | ❓ 待问（问题见下方「v2.91 / v2.77 拟问草稿」） |
| **V-1** | **API ≤ 24 有无官方的「应用内检测更新」能力** | **v1.17 的方向 A / B / C 与能否落码**（[需求](../releases/历史版本归档.md#v117-需求文档)） | ✅ **已答**（2026-11-02）：方向 **A 成立**，见 [api_notes V1–V12](api_notes.md#v-组应用内检测更新appgallery-kit-updatemanager2026-11-02)。剩余项转入 V 组「仍未解决」：`checkAppUpdate` 限流阈值 ❓、请求携带信息清单 ❓、真机与市场侧行为 ⚠️；答复的两处口径错位已按本机 SDK 声明修正，**别照转贴的答复原文落码** |

### v2.91 / v2.77 拟问草稿（2026-12-31，尚未发出）

提问正文不入库（2026-11-02 规则），以下只记条目与限定条件，复现时带上本机 SDK / 设备事实与防编造约束：

- **J-91（系统待办同步，v2.91 91.0）**：本机 API 26 SDK、目标设备 XT2（API 26），问四类路线（A 日历事件 / 提醒、B 代理提醒、C 华为备忘录 / 系统待办、D 小艺 / 系统意图框架）：各自可用接口名与最低版本、所需权限名与权限性质、能否更新 / 删除自己写入条目 / 读回完成状态、数量上限与卸载后行为、是否在负一屏 / 系统待办可见；按「零权限优先、能更新删除优先、用户可见位置优先」给出可选路线，查不到就答「未记载」。
- **J-77（PDF 应用内选字，v2.77 G1）**：本机 API 26 SDK、目标设备 XT2（API 26），问应用内只读渲染当前库本地 PDF（含外部授权目录 URI）的官方组件 / 接口与是否可翻页、按页取用；能否取得用户真实选区文本及对应 1-based 页码，能否区分扫描无文字层 / 加密 / 损坏；是否需要新增权限或第三方依赖；模拟器与 XT2 差异。要求逐条给接口名 / `@since` / 权限名，查不到就答「未记载」，不推测可用性。

**真机验证清单（问了也没用，只能实测，已排进 M0.5 spike）**：中文输入法（含 **CodeMirror 6 的 contenteditable** 与 textarea 对比）、`visibility(Hidden)` 时 JS 会不会被暂停、`WebMessagePort` 实际分块上限、三屏态 `FoldStatus` 返回值、铰链实际位置。

---

> 设置内重置 API 与边界已按 SDK 核实，见 [api_notes M1/M2](api_notes.md)。API ≥11/12，可用于 API 24；尚未执行设备清理，不代表真实重置已验收。

## 版本锚点

| 时间 | `compatibleSdkVersion` | 备注 |
| --- | --- | --- |
| 2026-10-17 | **API 24**（DevEco Studio 26.0.0.851，`targetSdkVersion 26.0.0`） | 本目录现有全部结论均基于此版本 |

> 升级 `compatibleSdkVersion` 后：旧结论一律视为「待复核」，在 `api_notes.md` 顶部加一行版本提示，不要直接删。

> Agent 后台与通知：已做 [SDK 声明核对](qa/2026-10-25_API24_Agent后台与通知_SDK核对.md)，结论见 api_notes N1–N3；官方核实提问**尚未发出**，要问的 7 项已列在 api_notes **N 组抬头**，不阻塞 v0.7 本地 mock。

> 应用反馈能力：见 [2026-10-27 核实记录](qa/2026-10-27_应用反馈能力核实_API24.md) 与 api_notes R1–R3；独立 Feedback Kit 说法已撤回，最终产品方案采用配置化反馈邮箱。

> 邮件反馈拉起：见 [2026-10-27 核实记录](qa/2026-10-27_邮件反馈拉起方式_API24.md) 与 api_notes R4；mailto 创建草稿由用户发送，startAbilityByType 转交示例缺少必需第三参数，不可照抄。
