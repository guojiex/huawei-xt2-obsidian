# HarmonyOS API 核实笔记（API 26）

> 📌 本文件是**所有鸿蒙行为结论的单一真源**，维护规则见 [`README.md`](README.md)：
> 提问前先查这里；结论只准链接不准复制；被推翻的加删除线保留；真机验证后把 ⚠️/❓ 改成 ✅ 并写实测值。
>
> **来源**：华为官方 AI 助手对工程 2026-10-17 首批提问的答复（提问原文不再入库，问了哪几项见 [`qa/2026-10-17_首批回答_API24.md`](qa/2026-10-17_首批回答_API24.md)）。
> 本机版本：`compatibleSdkVersion 26.0.0` = **API 26**（2026-12-01 从 `6.1.1(24)` 提升，用户拍板），`targetSdkVersion 26.0.0`。
> 下限提升后，历史「API 26 不可用」类结论自动解禁（`listFileExt`、`getPixelMapWithPages`、`textSearchImage`、`imageSuperResolution` 等），用前逐条重核；既有条目按当期下限记录，不改写。
>
> **可信度标记**（落码前必看）：
> ✅ 官方接口/文档明确记载，可直接落码
> ⚠️ 对方基于文档机制**推断**，务必真机验证
> ❓ 官方文档未记载（对方已诚实标注"不确定"），不要押宝
>
> **总原则：真机验收不作为实现前提。** ⚠️ / ❓ 不代表平台行为已证实；基于已核实 API 实现并记录风险，API24 / XT2 表现独立验收。

---

## A 组：三折叠形态与折痕

### A1 折叠状态 ✅ —— **Mate XT2 五态实测完成（2026-10-17）**

```typescript
import { display } from '@kit.ArkUI';

display.isFoldable(): boolean          // 是否可折叠
display.getFoldStatus(): display.FoldStatus
display.on('foldStatusChange', cb) / off
display.on('foldAngleChange', cb: Callback<Array<number>>)  // 三折叠返回【两个】角度，从右到左为折轴一、折轴二
```

**`FoldStatus` 完整枚举**（SDK 实证：`sdk/default/openharmony/ets/api/@ohos.display.d.ts:708`）：

| 值 | 名字 | 文档语义 | since |
| --- | --- | --- | --- |
| 0 | `UNKNOWN` | 未知 / 不可折叠 | 10 |
| 1 | `EXPANDED` | 完全展开；**双轴设备：折轴一全开 + 折轴二折叠** | 10 |
| 2 | `FOLDED` | 合起；**双轴设备：两轴均折叠** | 10 |
| 3 | `HALF_FOLDED` | 半折；双轴设备：折轴一半折 + 折轴二折叠 | 10 |
| **11** | `EXPANDED_WITH_SECOND_EXPANDED` | **双轴均全开（= 三屏全展开）** | **15** |
| 12 | `FOLDED_WITH_SECOND_EXPANDED` | 折轴一折叠 + 折轴二全开 | 15 |
| 13 | `HALF_FOLDED_WITH_SECOND_EXPANDED` | 折轴一半折 + 折轴二全开 | 15 |
| 21 | `EXPANDED_WITH_SECOND_HALF_FOLDED` | 折轴一全开 + 折轴二半折 | 15 |
| 22 | `FOLDED_WITH_SECOND_HALF_FOLDED` | 折轴一折叠 + 折轴二半折 | 15 |
| 23 | `HALF_FOLDED_WITH_SECOND_HALF_FOLDED` | 两轴均半折 | 15 |

> 早先 A1 只写了 4 个值（`UNKNOWN/EXPANDED/FOLDED/HALF_FOLDED`）—— 那是 **since 10** 的老枚举。
> 三折叠需要的双轴组合值是 **since 15** 才加的，我们 `compatibleSdkVersion` = 6.1.1(24)，**全部可用**。

#### 真机实测（Mate XT2，状态栏 `FS:` 读数，2026-10-17）

| 形态 | 窗口宽 vp | `FS` | 对应枚举 |
| --- | --- | --- | --- |
| 外屏合起 | 380 | **2** | `FOLDED` ✅ 与文档一致 |
| 内屏只用最左一屏 | 379 | **12** | `FOLDED_WITH_SECOND_EXPANDED`（折轴一折 + 折轴二全开）✅ |
| 左两屏展开 | 709 | **1** | `EXPANDED` ✅ 与文档一致 |
| 右两屏展开 | **683** | **1** | `EXPANDED` ⚠️ 与左两屏同值 |
| 三屏全展开 | 1061 | **11** | `EXPANDED_WITH_SECOND_EXPANDED` ✅ **A1 的 ❓ 销账** |

> **修正（第四轮）**：首轮把「只用最左一屏」读成 11，是**读数滞后**——折完没等刷新就抄了。
> 停稳后实测是 **12**。所以单屏(12) / 三屏(11) **本来就能区分**，歧义 ② 解除。

#### ⚠️ 仍存在的歧义（实测得出）

**`1` 同时表示「左两屏 709vp」与「右两屏 683vp」** —— 两种折法的窗口宽度**不一样**，
但 `foldStatus` 完全无法区分。只靠它连该分几栏都定不了。

#### ✅ 副产品：三块物理屏宽的反推被交叉验证

| 形态 | 实测 vp | 由 379/330/352 推算 | 差 |
| --- | --- | --- | --- |
| 左两屏 | 709 | 379 + 330 = 709 | 0 |
| 右两屏 | **683** | 330 + 352 = 682 | **1vp** |
| 三屏 | 1061 | 379 + 330 + 352 = 1061 | 0 |

→ **反推值可信度大幅提升**（三态自洽，误差 1vp 属取整）。
但性质不变：它仍是**反推**，`creaseRects` 的接口直读值**仍待 A2 采集**（D3）。

#### 结论（架构级，加固 A3 决策）

**`foldStatus` 不可用于任何布局分支**：它有歧义（左/右两屏都是 1，而两者窗口宽不同：709 vs 683），
而**窗口宽度 vp 能唯一区分全部形态**（380 / 379 / 709 / 683 / 1061）。

→ **A3「断点只由窗口宽度决定、不用 `getFoldStatus()` 做形态分支」的决策，被真机数据进一步坐实。**
`foldStatus` 的定位确定为：**只读数、只写日志、只做诊断显示，绝不进布局算式。**

### A2 折痕区域 ⚠️ **官方答复已被 SDK 实证推翻（2026-10-17）**

```typescript
// ❌ 官方 Agent 的答复（2026-10-17 首批）：「只返回单个 Rect」
~~display.getCurrentFoldCreaseRegion(): display.Rect~~

// ✅ SDK 类型定义实证（v0.1 落码时查得）：返回结构体，折痕是【数组】
display.getCurrentFoldCreaseRegion(): display.FoldCreaseRegion
// FoldCreaseRegion { displayId: number, creaseRects: Array<Rect> }
```

**结论修正**：折痕是 **`creaseRects` 数组**，不是单个 Rect —— 这意味着三折叠的两条铰链**有可能**一次性全部拿到。
（出处：`docs/releases/历史版本归档.md#v01-需求文档` §6.1 验收记录；代码见 `EntryAbility.logFoldCalibration()`，它打印的类型就是 `display.FoldCreaseRegion`。）

> ⚠️ 但这**只是类型定义层面的事实**，不等于三折叠运行时真的返回两段 —— 仍属 ❓；布局实现须处理该行为未证实的情况，真机表现另行验证。
> 教训记一笔：**官方 Agent 的答复也要交叉验证**，能查 SDK 类型定义时优先查 SDK（这次就是靠 SDK 发现答复错了）。

#### 🔴 真机实测（2026-10-17，Mate XT2）：接口返回**不可用**

状态栏 `C:` 读数（折痕中心 x，vp，多条逗号分隔）在**五种形态下全部是 `372,372`**：

| 形态 | 窗口宽 vp | `FS` | `C:` 读数 |
| --- | --- | --- | --- |
| 外屏合起 | 380 | 2 | **372,372** |
| 内屏只用最左一屏 | 379 | 12 | **372,372** |
| 左两屏展开 | 709 | 1 | **372,372** |
| 右两屏展开 | 683 | 1 | **372,372** |
| 三屏全展开 | 1061 | 11 | **372,372** |

两个致命问题：

1. **两条 rect 中心 x 完全相同** —— 第二条折痕（反推应在 709）完全没体现。
2. **不随形态变化** —— 与接口名 `getCurrent...` 的字面语义矛盾，更像设备级常量而非当前态。

（数值上 372 与反推的第一条折痕 379 差 7vp，接近但不相等。）

→ **结论：该接口在三折叠上不足以支撑「按折痕动态分栏」。**
已就此事咨询鸿蒙官方（提问模板已按 2026-11-02「提问原文不再入库」规则清理，Git 历史可查），答复存档见 [`qa/2026-10-17_折痕接口追问_实测反馈.md`](qa/2026-10-17_折痕接口追问_实测反馈.md)。

#### 📨 官方答复（2026-10-17 收到，已交叉验证后落码）

**Q1 定性**：两条 rect **符合预期**（三折叠是双折轴设备）；但「两条中心 x 相同 + 五种形态不变」
与 `getCurrent...` 的字面语义**不符**，官方**未**将其说明为三折叠预期行为、也无公开已知问题声明。
推断为**系统侧未完整实现双折轴上报**，属设备/系统实现限制的可能较大，建议走工单反馈。
→ 也就是说：**官方也没法确认这是 bug 还是限制**，但承认现象与语义矛盾。

**Q2 单位与坐标系**：单位是 px ✅（`px2vp()` 换算正确）；坐标系相对 `FoldCreaseRegion.displayId` 对应显示设备；
`creaseRect` 是**有面积的折痕避让区**，`width/height` 是该区域尺寸（不是零宽度的线）；
判折痕方向看宽高比 —— **`width < height` = 竖向折痕（左右分区）**；`left + width / 2` 取中心线 ✅。
⚠️ 官方也说了：因该机型返回值不随形态变，**无法据此反推参考系**。

**Q3 替代方案（按官方推荐序）**：

| 方案 | 能否给折痕坐标 | 备注 |
| --- | --- | --- |
| **`display.getLiveCreaseRegion()`**（**@since 20**） | ✅ 同样返回 `FoldCreaseRegion` | **首选**，官方称更适合动态折叠角度场景 |
| `display.on('foldAngleChange')` | ❌ 只有角度 0~180 | 适合判悬停/半折姿态，推不出位置 |
| `display.getFoldDisplayMode()` | ❌ | 只有 MAIN / FULL，无坐标 |
| **断点方案（我们在用的）** | ❌ | **官方明确说这是最佳实践**：布局适配优先基于响应式断点而非折叠状态 |

> ✅ **官方顺带印证了 A1 的结论**：「左两屏与右两屏 `getFoldStatus()` 都是 1」是**符合预期**的 ——
> 三折叠上 `FOLD_STATUS_EXPANDED` 对应双屏态（M 态），左右两种双屏**本就不可区分**，
> **窗口宽度（709 vs 683）才是区分二者的正确依据**。我们的 A1 判断被官方确认。

**Q4 / Q5**：见 A2-bis（FoldSplitContainer）与下方「设备级常量」。

#### ⚠️ 官方示例代码**两处**不能直接照抄（SDK 实证 + 编译实测）

1. **`display.getLiveCreaseRegion()` 编译不过**。
   SDK 里它是 **`interface Display` 的实例方法**（`@ohos.display.d.ts:1432`，`@since 20`），
   而 `getCurrentFoldCreaseRegion()` 才是**模块函数**（同文件 425 行）。必须写成：

   ```typescript
   display.getDefaultDisplaySync().getLiveCreaseRegion()   // ✅
   // display.getLiveCreaseRegion()                        // ❌ 10505001 Property does not exist
   ```

   （编译实测报错：`ERROR: 10505001 ArkTS Compiler Error — Property 'getLiveCreaseRegion' does not exist on type 'typeof display'`）
2. **`px2vp()` 建议在页面侧（UI 上下文）换算**，UIAbility 早期生命周期调用可能异常。
   已照做：`AppStorage` 只存 **px**（`creasePx`），换算放到 `Index.statusRightText()` 里。

> 教训（第二次）：**官方答复 + 示例代码也要用 SDK 与编译器验证**。
> 上一次是 `build-profile` 的 `name` 字段（d.ts 说要、运行时 schema 拒绝），这一次是接口挂错了对象。

#### 🧪 模拟器反证（2026-10-18，Huawei_TripleFold / API 26）：**接口本身没问题，是 XT2 的锅**

同一份代码、同一套采集逻辑，在三折叠**模拟器**上跑出来的值**随形态变化**：

| 形态 | 窗口宽 | `FS` | `C:`（折痕中心 vp） | 说明 |
| --- | --- | --- | --- | --- |
| 外屏合起（single） | 351 | 2 | `388,388` | 两条相同，但 388 > 351 —— 折痕在可视区外 |
| 展开双屏（double） | 712 | 1 | `373` | **只有一条** |
| 三屏展开（triple） | 1107 | 11 | `373,753` | **两条不同**，比例约 33.7% / 68% |

→ **结论升级**：我们的用法（采集时机、px 换算、接口调用方式）**没有问题** ——
模拟器上能拿到随形态变化的两条折痕，**真机恒定 `372,372` 是 XT2 设备/系统侧的实现缺陷**（与官方 Q1 的推断一致）。
⚠️ 但这**不改变布局决策**：真机上数据就是错的，动态分栏在 XT2 上仍然做不了。
→ **副产品**：三档断点在模拟器上同样验证通过（351→sm、712→md、1107→lg），
说明断点阈值不是「只对 XT2 成立」的偶然值。

#### 已落码：双接口同采，等第六轮读数

`EntryAbility.collectCreasePx()` 现在**两个接口都读一遍**（都写 hilog，状态栏优先显示 live），
已构建装机（`entry-default-signed.hap` **00:03:44**）。判定表：

| 三屏态 `C:` 读数 | 结论 |
| --- | --- |
| `379,709`（与反推吻合、随形态变） | live 接口可用 → **动态分栏重新变得可行** |
| 仍是 `372,372` 或恒定不变 | 两接口同病 → **维持等分，动态分栏就此结案** |
| 单条 / `-` | live 接口也取不到 → 维持等分 |

决策不变（且理由更硬了）：本版本**折痕只做日志采集与读数**，布局按等分；
是否做动态分栏，等官方答复 —— 见 **A6**。

#### ⚠️ XT2 折叠几何与亮屏规则（2026-11-20 用户真机口述，待系统性复测）

1. **U 字型折叠，非 Z 字型**：三块屏是同一连续面、两道铰链同向折（不是 Galaxy Fold 式内外双面结构）。
2. **折起任一 1/3，亮屏恒为未折的另外 2/3**：折起侧熄屏，只作物理支撑；不存在「折起侧亮屏」的形态。
3. **铰链只能向屏幕一侧折（凹面），不能反折**（不存在屏幕背靠背的形态）。支架姿态 = 折起的一块绕**竖向铰链**向背后仰作后撑（立式画板相），亮屏 2/3 面向用户；折起侧屏幕朝前上方但熄屏。
4. **推论**：Galaxy 式 flex「笔记本模式」（平放半屏亮屏当工具坞）与「折起侧挂到主屏背后的相框式」（需反折）在 XT2 上均**物理不成立**；悬停可用的只有上述立式支架形态，且折起侧熄屏、无交互价值。v1.95 支架悬停阅读据此立项后**同日关闭（2026-11-20）**：产品价值不成立，用户拍板砍掉（`docs/releases/历史版本归档.md` v1.95 节，锚点 `#v195-需求文档`）。
5. 旁证：本节实测表「左两屏 709vp vs 右两屏 683vp」两双屏宽度不等（三块屏宽度不一）。原计划的逐形态复测（v1.95 §95.1）随版本关闭取消，后续形态需求用到时再测。

> ⚠️ 以上为用户口述实测（2026-11-20），未做逐形态系统采集；v1.95 §95.1 复测坐实后更新本条并移除口述标记。

### A2-bis `FoldSplitContainer` 核实结论：**不适用本工程**（2026-10-17 查官方参数表 + SDK 复核）

曾把它列为首选方案（悬停态自动避让折痕 + 支持三分栏），查完官方参数表后**否决**。三条硬伤：

> 🔄 **措辞修正（2026-10-17 官方答复后）**：官方 Q4 说「`FoldSplitContainer` **支持**三分栏」，
> 我们此前写的是「**不能**做三列横排」—— **两边都对，只是说的不是同一件事**：
> 它确实有 `primary` / `secondary` / `extra` 三个区域（SDK 实证：`FoldSplitContainerOptions` 含
> `extraRegionPosition`、`horizontalSplitRatio`），**但 `horizontalSplitRatio` 是「primary 与 extra 的宽度比」**，
> 取值只有 `PresetSplitRatio` 三个预设 —— `LAYOUT_1V1` / `LAYOUT_2V3` / `LAYOUT_3V2`（`@ohos.arkui.advanced.FoldSplitContainer.d.ets:202`），
> **没有任何 1:1:1 三列横排的档位**；官方自己也说「分栏边界由窗口宽度与预设比例决定，**不保证落在物理折痕上**，仅悬停态自动避让」。
> → **结论不变（不适用），但以后引述要说「三分栏语义 + 预设比例都不匹配」，别说「不支持三分栏」**。

**① 它的"三分栏"不是三列横排，是「侧列贯穿 + 另两栏上下堆叠」。**

```
FoldSplitContainer 三分栏实际结构：

+---------------------------+------------------+
|        primary            |                  |
|        （主区）            |      extra       |
+---------------------------+   （扩展区，      |
|        secondary          |    上下贯穿）     |
|        （次区）            |                  |
+---------------------------+------------------+
        ↑ verticalSplitRatio     ↑ horizontalSplitRatio
         控制 primary:secondary     控制 (primary+secondary) : extra
         的【高度】比               的【宽度】比
```

横排的列只有 **2 个**（左半区上下两栏 + 右半区一个贯穿列）。
我们要的是**三块物理屏横向排列 → 文件树 | 编辑器 | 预览 三列横排**，模型对不上。

**② 分栏比例只能用预设枚举，且没有 1:1:1。**

`PresetSplitRatio` 只有三个值：`LAYOUT_1V1`(1:1) / `LAYOUT_3V2`(3:2) / `LAYOUT_2V3`(2:3)。
**不支持任意比例**，做不到各占 1/3。默认值：有 extra 时 `horizontalSplitRatio` 默认 `LAYOUT_3V2`，即右侧列只占 2/5。

**③ 它是为双折叠的「悬停态」设计的。**
核心卖点是悬停态自动避让折痕；三折叠的三屏态（G 态）不在它的模型里。二分栏时只有 `verticalSplitRatio`（**上下**分），连"列表 | 详情"左右分栏都不是它的默认形态。

> 补充事实（与选型无关但有用）：导入路径是 **`import { FoldSplitContainer } from '@kit.ArkUI'`**，
> 不是独立的 advanced 包；配套类型 `ExpandedRegionLayoutOptions` / `HoverModeRegionLayoutOptions` /
> `FoldedRegionLayoutOptions` / `PresetSplitRatio` / `ExtraRegionPosition` 同样从 `@kit.ArkUI` 导入。
> 事件：`onHoverStatusChange`。

→ **决策：三档布局全部自绘**，见 A2 末尾的三条出路之 ②/③。

### 修正后的出路（按推荐顺序）

1. **自绘 + 真机校准**（推荐起步方式）：自绘三档布局，宽度先用等分（50% / 1/3），
   真机打印 `getCurrentFoldCreaseRegion()` 与 `foldAngleChange` 双角度，**校准后写死校准值**。
2. **等分 + 折痕只做标注**：维持 50% / 1/3，折痕不参与决定栏宽。校准前的默认状态。
3. （已否决）~~`FoldSplitContainer`~~ —— 模型与比例都不匹配，见上。

> 官方折痕避让设计标准（悬停态）：上半屏内容由中线**向上避让 16vp**、下半屏**向下避让 40vp**。
> 这条仍有参考价值：三折叠若进入类似的半折悬停姿态，可照此避让。

### A3 断点获取 ✅ —— 现有方案就是官方推荐

`window.on('windowSizeChange')` + `px2vp()` **就是官方推荐做法**，窗口属性里没有直接的 vp 宽度字段。

官方明确建议：**优先用统一断点机制（一次开发多端部署），不要用 `getFoldDisplayMode()` 一类形态接口做分支**（该接口出于兼容考虑不返回全部形态值）。

→ **我们的三档断点（sm/md/lg）方案与官方思路一致，保持不变。**

#### 真机实测（2026-10-17，Mate XT2 三折叠，首轮）

| 形态 | 窗口宽 vp | 断点判定 |
| --- | --- | --- |
| 外屏合起 | 380 | sm ✅ |
| 内折只用第一屏 | 379 | sm ✅ |
| 展开双屏 | 709 | md ✅（∈[600,840)） |
| 三屏全展开 | 1061 | lg ✅（≥840） |

阈值 600 / 840 **四态全部命中**，断点矩阵真机验证通过（A3 ✅ → 已由真机加固）。

⚠️ 但同一批数据推翻了「三栏等分 = 一栏一块物理屏」的假设，见 **A6**。

### A6 ⚠️ 三栏等分 ≠ 一栏一块物理屏 —— 真机实测推翻（2026-10-17）

由首轮实测的四个窗口宽反推 **XT2 三块物理屏的 vp 宽度**：

| 块 | 宽度 vp | 怎么来的 |
| --- | --- | --- |
| 第一屏 | **379** | 内折只用第一屏时窗口宽 |
| 第二屏 | **330** | 709 − 379 |
| 第三屏 | **352** | 1061 − 709 |
| 合计 | **1061** | = 三屏全展开窗口宽 ✅ 完全吻合 |

等分三栏每栏 `1061 / 3 = 353.7`，栏边界落在 **353.7 / 707.3**；
真实折痕在 **379 / 709** → 第一处偏 **25.3vp**，第二处仅偏 **1.7vp**。

→ 这解释了用户的体感「大体上三分之一是准的，但和折痕有点差距」：第二处几乎重合，第一处明显偏。
→ **结论**：设计前提「一栏 = 一整块物理屏、栏边界压折痕」（plan.md R5）**无法靠等分实现**，物理三屏不等宽。

#### ✅ 决策（2026-10-17 用户拍板）：**不做精细适配**

> 用户原话：「我觉得就按他官方给的折痕就差不多了，不用搞太精细没意义。」

采纳如下，**推翻上面三条出路里的精细方案**：

| 项 | 结论 |
| --- | --- |
| 三栏栏宽 | **维持等分**（`layoutWeight` 1:1:1），**不**按物理屏宽 379:330:352 动态分栏 |
| 折痕数据用途 | **只用于标注**（原型里的橙色/红色虚线），不参与分栏 |
| 精度要求 | 不追求像素级。等分与真实折痕最大偏 25vp，视觉可接受，精细适配成本高收益低 |

#### 🔴 实测补强（2026-10-17 晚）：动态分栏**不只是「不值得做」，是「接口做不了」**

上面「警示线位置取官方折痕值」这条已**实测否决** —— `getCurrentFoldCreaseRegion()`
在五种形态下都返回 `372,372`（两条 rect 同值、且不随形态变），详见 **A2 实测段**。

| 原计划 | 实测后 |
| --- | --- |
| 警示线位置改用官方折痕值 | ❌ **维持写死 50%** —— 接口值不可信（比反推的 379 还差 7vp，且不随形态变） |
| 动态分栏「不立项」（成本理由） | ✅ 升级为**实测不可行**（接口理由），等官方答复再议 |

→ 折痕值在本项目的定位彻底明确：**只读数、只标注，绝不做任何几何计算**。
→ 三栏等分与折痕的偏差（最大 25vp）是**已知取舍**，不是 bug，也不是没调好。

→ 即：出路 ③（等分 + 折痕只做标注）**+** 警示线按官方折痕取值。
→ 本条从 v0.2 重排里**降级**：v0.2 只需做「警示线位置改用官方折痕」，动态分栏**不再立项**。

⚠️ 前提：`EditorPane` 的红色警示线位置目前写死「编辑区宽 50%」（`position({ x: '50%' })`）。
lg 收起态编辑区占前两块屏 709vp，折痕在 379vp → 精确值 `379/709 ≈ 53.5%`，与 50% 差约 25vp。
按本决策，改为读官方折痕值即可，**不做机型校准表**。

### A4 折叠切换时 UIAbility ✅ 不重建

窗口尺寸变化走事件通知，`onDestroy`/`onCreate` 由系统调度（销毁、内存回收），**与尺寸变化无关**。
HarmonyOS 的 `module.json5` **不存在**类似 Android `configChanges` 的"排除配置变更"配置项，无需配置。

→ 但仍建议编辑中内容定期落盘或存 `AppStorage`（防内存回收等极端场景）。

### A5 设备类型 ✅

三折叠手机在系统中**始终是 `phone`**，全展开 10 英寸的 G 态也不会变成 tablet / 2in1。
我们的 `deviceTypes: ["phone","tablet","2in1"]` 合适，断点差异靠 `windowSizeChange` 处理。

---

## B 组：Web 组件

### B1 大数据通道 ❓ → 应改用 WebMessagePort

`runJavaScript()` 的脚本长度上限**官方未记载**。但它的返回值是 string，100KB 级文本经它往返有明显序列化开销，**不适合做数据通道**。

官方大数据通道是 **WebMessagePort**：

```typescript
controller.createWebMessagePort()   // 建立双向端口
port.postMessage(...)               // 支持 string、ArrayBuffer
```

→ **通道分工（待落码）**：控制指令走 `runJavaScript` / `javaScriptProxy`；**大文本与 git packfile 走 MessagePort 传 ArrayBuffer**。

> 📌 **二次核实（2026-10-17，见 `qa/2026-10-17_B组追问_Web组件.md` B-3）**：
> `runJavaScript(script: string, callback: (result: string) => void)` —— **参数与返回值的长度上限官方均未记载** ❓。
> 返回值是 JS 表达式的字符串化结果，二进制要先 base64（**膨胀 33%**）。→ 结论不变：packfile 走 MessagePort。

### B2 隐藏的计算型 Web 组件 ⚠️ → **常驻用 `visibility(Hidden)`，不要用 NodeContainer 卸载**

`visibility(Hidden)` / `opacity(0)` 时组件仍在树上、JS 环境保留（反向推断，未逐字记载）。**不建议用 1×1 像素**。

> ❌ **已推翻（2026-10-17）**：~~官方方案是 `NodeController` + `NodeContainer` 动态挂载/卸载~~ —— 二次核实确认
> **NodeContainer 从组件树移除时 Web 组件被销毁、Chromium 实例释放，重新挂载会重新加载页面，JS 状态（变量/闭包/Worker）全丢**（⚠️ 推断，文档未记载"节点缓存/后台保活"）。
>
> ✅ **正确做法**：git 计算容器**常驻**，用 `Stack` + `visibility(Hidden)` 控制可见性而非存在性：
> ```typescript
> Stack() {
>   Web({ src: $rawfile('gitbridge/index.html'), controller: this.controller })
>     .width('100%').height('100%')
>     .visibility(this.webVisible ? Visibility.Visible : Visibility.Hidden)
>   NoteEditor()
> }
> ```
> ⚠️ 待真机验证：Hidden 状态下 ArkWeb 会不会做内存优化（暂停 JS 执行 / 降低优先级）。
> 详见 `qa/2026-10-17_B组追问_Web组件.md` B-4。

### B3 Worker 内无法访问 javaScriptProxy ⚠️ —— 影响我们的"桥接放 Worker"计划

- Web 页面内可用标准 Web Worker（ArkWeb 基于 Chromium M114，推断）
- **Worker 内访问不到 `javaScriptProxy` 注入的对象**：注入是"注入到 window 对象"，Worker 是独立全局作用域、没有 window

→ **原计划"fs 桥接放 Worker"行不通**（直接调 javaScriptProxy 这条路）。
→ **MVP 决策：先放主线程**（数百篇量级可接受），性能实测不够再优化。文档里"必须批量化并放 Worker"的表述已修正。

> 📌 **二次核实（2026-10-17，见 `qa/2026-10-17_B组追问_Web组件.md` B-6）**：Worker 可救，只是要换通道。
> ArkWeb 基于 Chromium M114，标准 Web Worker 可用（⚠️ 推断）；`javaScriptProxy` 不可访问（因为它绑在 window 上）。
> **绕过办法**：把原生侧的 `WebMessagePort` **transfer 进 Worker**，Worker 内直接用它收发 ArrayBuffer 与原生通信：
> ```typescript
> worker.postMessage({ type: 'init', port }, [port]);   // 主线程把 port 转移进 Worker
> // worker 内：nativePort.onmessage = e => handle(e.data /* ArrayBuffer */)
> ```
> → **性能优化路径已明确**：桥接要进 Worker 时，走 transferred MessagePort，而不是 javaScriptProxy。MVP 仍先主线程。

### B4 rawfile 页面的 origin 与 CORS ✅ —— 官方更推荐"拦截"而非"转发"

`$rawfile` 页面走 `resource://rawfile/` 协议，**ArkWeb 内核明确禁止 file / resource 协议的跨域访问**，页面内 fetch 会被拦。
（与我们的实测一致：github.com 的 git 端点不返回 CORS 头。）

官方给的**首选方案是拦截，不是转发**：

```
onInterceptRequest 拦截请求
  → 原生层用 @ohos.net.http 真正发出
  → WebResourceHandler.didReceiveResponseBody(data: ArrayBuffer) 流式回填
```

这样 isomorphic-git **继续用原生 fetch、JS 侧代码零改动**，原生层对 JS 完全透明，也绕开 CORS。

> ⚠️ **但拦截方案有一个我们还没验证的致命前提**：`git-receive-pack`（push）是 **POST + 大二进制 body**。
> `onInterceptRequest` 回调的 `WebResourceRequest` **能否完整拿到 POST 请求体**，官方答复未覆盖。拿不到 → 拦截方案在 push 场景直接废掉。
> 现有方案（JS 侧自定义 http client 转发到原生）已在 node 冒烟测试中**真实 clone 成功**，POST body 由我们自己构造、不受此限制。
>
> **决策（2026-10-17 二次核实后定案）**：**拦截方案 ❌ 否决（对 push 不适用）**，现有转发方案为最终方案。
>
> 📌 二次核实结果（`qa/2026-10-17_B组追问_Web组件.md` B-1）：
> - ✅ `WebResourceRequest` 有 `getMethod()` / `getUrl()` / `getHeader()` / **`getRequestBody(): string`**
> - ⚠️ **返回类型是 `string` 而非 `ArrayBuffer`** → 文本 body 没问题，**二进制 packfile 经 string 序列化有编码损坏风险**
> - ❓ 官方既未说"支持二进制"也未说"仅支持文本"
>
> → 结论：**clone/fetch（GET 为主）走拦截可行，但 `git-receive-pack`（push，POST + 大二进制）不可靠**。
> 既然 push 是硬需求，统一走**转发**更省心，不再保留"拦截迁移"这条优化线。
> ⚠️ 新接口名 `getRequestBody()` 本次答复**未附文档链接**，若将来真要用拦截，落码前在 DevEco 里用 `@kit.ArkWeb` 补全复核。

### B5 尺寸变化不重载 ✅，但有尺寸上限要注意

`onPageEnd` 只在加载完成触发，尺寸变化不构成导航，**页面不重载**，滚动位置与编辑内容自然保留。

两个坑（文档记载）：
- **异步渲染模式下 Web 组件宽高不能超过 7680px（物理像素），超过会白屏**。三折叠全展开宽度大，全屏 Web 要留意；我们三栏各 1/3 时单栏约 1061px，安全。
- `onRenderExited`（渲染子进程异常退出）后需 `loadUrl` 重载，此时状态会丢 → 回调里做数据保存。

### B6 中文输入法 ❓ —— M0.5 spike 尚未收口

Huawei_TripleFold API 26 arm64 模拟器已确认安装并运行系统输入法；历史操作还观察到 `textarea` 能唤起中文拼音键盘，随后 CodeMirror 可收到已提交的“你好”。完整的 composition 事件序列、首次点击 CodeMirror 未弹键盘的原因，以及系统性 A/B 对照仍待验证。按当前验收顺序先继续模拟器验证，XT2 真机项目留到功能开发完成后统一验收。

可配置项：`keyboardAvoidMode`（软键盘避让）、`blurOnKeyboardHideMode`、`onInterceptKeyboardAttach` + `WebKeyboardController`（完全接管键盘）。
页面级键盘避让：`win.setWindowAvoidAreaTypes([AvoidAreaType.TYPE_KEYBOARD], cb)`。

> 📌 **二次核实（2026-10-17，见 `qa/2026-10-17_B组追问_Web组件.md` B-5）**：官方仍**无**明确记载 ❓。
> ⚠️ 上述键盘配置项主要影响**容器布局**，不直接管 Web 内部的输入逻辑。
> ⚠️ **对方建议优先用 `<textarea>` 而非 `contenteditable`**（输入法兼容性更好）→ **与我们的选型冲突**：
> 编辑器方案 A 用的 **CodeMirror 6 基于 `contenteditable`**。
> → **M0.5 spike 必须实测**：拼音 / 语音 / 手写三种输入下的 **composition 预编辑事件**与**光标定位**。
> 若 CM6 实测有问题，提前准备降级路径（textarea 自绘高亮 / CodeMirror 的 textarea 模式）。

**2026-10-22 模拟器能力检查（Huawei_TripleFold，HarmonyOS 7.0.0.107，API 26，arm64）**：HDC 查询到
系统包 `com.huawei.hmos.inputmethod` 已安装（版本 `1.2.6.463`），进程列表中有 `inputmethod_service`；应用
`com.jxg.huaweiobsidian`（v0.2.0，compatibleSdkVersion 6.1.1(24)）正在运行。17:33 屏幕截图中软键盘已显示，底栏可见“中/英”；随后在 CodeMirror 中逐键输入 `nihao`，键盘显示拼音 `ni'hao` 和候选“你好”，点候选后编辑区出现“你好”。按两次退格并等待 2 秒后，编辑区恢复为空白。截图：`.local/shots/pinyin_nihao_20261022_173935.png`、`.local/shots/pinyin_cleared_20261022_174110.png`。此前一次点按未观察到键盘，不代表输入法不可用。
此前的实际操作记录见 [2026-10-19 模拟器输入法答复](qa/2026-10-19_API26_三折叠模拟器输入法答复.md)：`textarea` 曾唤起中文拼音键盘，之后 CodeMirror 可输入并提交中文。现有截图与留存事件记录没有完整的 `compositionstart/update/end` 序列，因此只确认系统输入法可用、拼音候选可提交到 CodeMirror；composition 细节、光标与滚动、首次焦点差异和系统性 A/B 对照仍待模拟器验证。结论只适用于此 API 26 arm64 模拟器，不外推到 API 24 x86 或 XT2。

**2026-10-29 键盘避让区声明与 UI 验证**：本机 API 26 SDK `@ohos.window.d.ts` 将 `AvoidAreaType.TYPE_KEYBOARD`、`Window.getWindowAvoidArea()` 与 `Window.on/off('avoidAreaChange')` 标记为 `@since 9`，回调使用的 `AvoidAreaOptions` 标记为 `@since 12`，均不高于工程 API 24 上限。原生用该事件发布键盘底部避让高度，Aa 浮层据此重新计算所属栏可视区。unsigned HAP 构建并在 API 26 Huawei TripleFold 实际点按：键盘显示时打开 Aa、滚动选项后“完成”仍可见并成功关闭面板，键盘继续显示。此为本机 API 26 SDK 声明与模拟器结果；API 24 / XT2 运行时行为仍待验。

**2026-10-31 M0.5 部分复验（API 26 arm64 隔离模拟器）**：A/B 页面分别加载 500 行样例，切换编辑器后页面载入时间未变；CodeMirror 短程滚动可从第 1 行移至第 8 行，光标读数保持行 1、列 1、offset 0。该轮未重新输入拼音，没有新 composition 事件证据。之后模拟器报告 `render_service SERVICE_BLOCK`，屏幕变黑且无当前 mission，故停止完整长文滚动与折叠 resize；故障原因未判定。语音、手写、XT2/API24 均未测。本段仅记录部分模拟器观察，B6 仍为 ❓，不据此选择最终编辑器方案。

---

### B7 WebMessagePort：rawfile 页面可用，支持 ArrayBuffer，上限未记载 （2026-10-17 新增）

- ✅ `WebMessage` 定义 `interface WebMessage { data: string | ArrayBuffer }` —— **文档明确支持 ArrayBuffer**
- ✅ `controller.createWebMessagePort()` 返回一对 port：一端注入 HTML（`postMessage`），一端原生持有（`onMessageEvent`）
- ⚠️ **`resource://rawfile/` 页面可用**：它是 ArkWeb 内部协议，`createWebMessagePort` 是**组件级** API，不受页面协议的跨域策略影响
- ❓ **单条消息的 ArrayBuffer 大小上限未记载**；推断受 Chromium IPC 单条上限（数十 MB 级）与设备内存约束
- ⚠️ **传输策略：分块**（示例 4MB/块，末尾发完成标记如 `__TRANSFER_COMPLETE__`），不要赌单条上限

```typescript
// 原生侧接收
nativePort.onMessageEvent((result: WebMessage) => {
  if (result.data instanceof ArrayBuffer) { /* new Uint8Array(result.data) */ }
});
```

→ **通道选型定案**：控制指令走 `runJavaScript` / `javaScriptProxy`；**大文本与 packfile 走 MessagePort + ArrayBuffer + 分块**。
→ 真机需实测：上限具体多少、分块大小取多少最稳（列入 M0.5 spike）。

### B9 关于页在线隐私政策查看（2026-11-02，本机 SDK 声明核对）

- ✅ API 26 SDK 声明：`Web` / `javaScriptAccess` / `onPageBegin` / `onPageEnd` 最低 `@since 8`；`WebviewController.loadUrl(url)` 为 `@since 9`。
- ✅ `onErrorReceive` / `onHttpErrorReceive` 的新事件类型为 `@since 12`，`WebResourceRequest.isMainFrame()` 为 `@since 8`；`onSslErrorEventReceive` 为 `@since 12`，无参 `SslErrorHandler.handleCancel()` 为 `@since 9`。带 boolean 的重载为 API 20，本实现不使用。
- ✅ 版本注解均不高于工程 API 24 兼容下限；工程已有 `ohos.permission.INTERNET`，无需新增权限。
- ⚠️ 以上仅为本机 API 26 SDK 声明核对与构建类型检查，不证明 API 24 / XT2 运行时行为。核对明细见 [2026-11-02 SDK 记录](qa/2026-11-02_ArkWeb隐私政策查看SDK核对_API24.md)。

### B10 ArkWeb 视口不被窗口裁剪压矮 ✅ —— 真机 XT2 实测（2026-11-20，v1.93）

- **结论**：把 Web 组件放在**超出窗口尺寸**的父容器里（`Stack` + `clip(false)` + 定尺寸子组件），
  **Web 的布局视口跟随组件自身尺寸，不会被窗口可见区压矮**。实测：XT2 窄窗
  `win=380×814vp`，Web 定尺寸 `700×991vp`，web 回传的 `#content` `clientWidth/clientHeight`
  = **700/991**，与目标**完全相等**（`degraded=0`，未触发降级）。
- **推翻的旧假设**：2026-11-11 修「PDF 分页高度不足」时，把根因归为「捕获层超出布局边界 →
  `#content` 视口被压矮 → `scrollHeight` 补不齐」，并据此把捕获页尺寸做成窗口自适应
  （窄窗 380×538vp）。该归因**不成立**——超窗渲染不会压矮视口；真正的约束是**页面本身高度**
  与分页算法的 `scrollHeight ≥ 末页顶 + 页高` 要求，与捕获层是否超窗无关。
  固定大页后旧病不复现（20/20 页正常分页，两轮页数一致）。
- **配套结论**：同工程长图路径宽度 `'wide'`=720vp 在窄窗下一直能正常工作，与本条互相印证
  （宽度超窗可行；2026-11-11 的病根在高度不在宽度）。
- **⚠️ 仍未明文**：官方文档未记载此行为，结论来自真机实测（`pdfgeo` 打点，
  见 `docs/releases/历史版本归档.md#v193-需求文档` §2.1）。**不要把它当官方保证**，改动捕获层形态时
  需重测。超过 B5 的 7680px 物理像素上限仍会白屏（本工程 700vp×dpr3=2100px，安全）。

### B11 ArkWeb 主线程同步输入时间查询可阻塞致 AppFreeze ⚠️（2026-11-28，x86 模拟器）

- **现象**：应用闲置约 40 分钟（双常驻预览 Web 持续 vsync）后点击文件树行，出现
  `AppFreeze`（`THREAD_BLOCK_6S`，主线程阻塞 ≥6s）。faultlog 主线程栈：
  `libarkweb_engine.so` → `OH_Input_GetIntervalSinceLastInput`（libmmi-client/libohinput）
  → binder 同步调用 mmi_service 不回包。应用代码不在故障链中。
- **根因在系统侧**：ArkWeb 主线程的动态帧率决策路径同步调 MMI 查询「距上次输入的时间」，
  binder 对端不响应即卡主线程；属 ArkWeb + 输入子系统组合缺陷，应用无法根治
  （换 ASYNC_RENDER、改 watchdog 均不可缓解）。
- **应用侧缓解（已落地，2026-11-28）**：`EntryAbility.onBackground` 发布
  `AppStorage('appInForeground')=false` / `onForeground` 发布 `true`；常驻 Web 组件
  （`PreviewWebView`、`EditorWebView`）用 `@StorageProp + @Watch` 在后台调
  `webview.WebviewController.onInactive()`、回前台调 `onActive()`，缩小 ArkWeb
  后台/闲置时的帧率决策暴露面。controller 未关联 Web 组件时（17100001）忽略。
- **⚠️ 边界**：冻结触发时应用在前台，`onInactive()` 只覆盖后台暴露面，**不能保证前台
  闲置不再冻结**——本条为缓解非根治；触发时宿主 `iowait` 46%，mmi 不回包或与宿主 IO
  压力相关。证据：`appfreeze-com.jxg.huaweiobsidian-20020063-20261128171443294.log`
  （x86 模拟器；其证据不外推 API 24 / XT2 真机）。根治建议向华为提单（AGC/DevEco）。
- **onInactive/onActive 语义（官方 FAQ 核实）**：`onInactive()` 通知 Web 进入未激活态
  （应用失焦时的恰当行为），`onActive()` 通知进入前台激活态；二者正是官方对
  「切换可见状态出现残留帧」等场景给出的生命周期接口（API 9+，≤24 可用）。

---

## C 组：文件系统与存储

### C1 原子写 ✅ —— 用官方 AtomicFile 替换自研 tmp+rename

`renameSync` 在 dest 已存在时是否覆盖、是否原子，**官方均未记载**（不要把笔记完整性押在它上面）。

官方专门能力：**`fileIo.AtomicFile`（API 15+，我们的 API 24 可用）**

**2026-10-27 二进制能力限制（⚠️ 用户转贴的领域专家答复）**：官方支持回复明确称“当前 WriteStream 调用父类接口 write 不支持二进制为领域规格”，可走新增需求流程。原文及需求草稿见 [答复归档](qa/2026-10-27_WriteStream_二进制写入规格答复.md)。因此不能根据父类 `Writable.write` 的 `Uint8Array` 类型声明认定 `AtomicFile` 返回流支持二进制，也不再将更换 encoding 作为有依据的修复方向。该答复解释了既有 `WriteStream.write(Uint8Array)` 路径为何不受支持；未附 API 版本范围、修复计划或其他替代接口，也未逐项解释旧 hilog 与错误码。API 24 / XT2 运行行为仍待设备验证；此前“根因未知”是 2026-10-22 当时记录，不表示继续尝试 encoding。字符串保存结论不受此二进制限制推翻。

**2026-10-27 新 clone 受控替代写入**：本机 API 26 SDK 的 `ets/api/@ohos.file.fs.d.ts` 声明 `openSync(path, mode?)`、`writeSync(fd, buffer: ArrayBuffer | string, options?)` 与 `closeSync(file)` 均为 `@since 9`；`writeSync` 返回实际写入字节数。新 clone 可在未登记的专属导入目录内用 `OpenMode.WRITE_ONLY | CREATE | TRUNC` + `ArrayBuffer` 写入，循环处理短写并关闭 fd。此路径没有 AtomicFile 的失败回滚保证，只能用于本次新导入数据，不能用于已有库文件。该结论来自本机 API 26 SDK 的版本注解，API 24 / XT2 运行行为仍待设备验收。SDK 的 `renameSync(oldPath, newPath)` 同为 `@since 9`，但声明没有承诺覆盖/原子性；项目只在确认正式目标不存在后用于新目录改名，不据此保护旧文件。


⚠️ **🔴 崩溃实证（2026-10-18 真机级定位，重要）**：`stream.close()` 后再 `finishWrite()` 会
**SIGSEGV cppcrash**（栈：`musl free ← napi_delete_reference ← libfs.z.so`）。`close()` 已释放
native 侧写句柄，`finishWrite()` 再清理同一引用 = **double free**。**AtomicFile 全程不要调 `close()`**。

**官方示例的正确姿势**（js-apis-file-fs.md，write 走回调、`finishWrite()` 在回调里，无 close）：

```typescript
import { fileIo } from '@kit.CoreFileKit';

let atomicFile = new fileIo.AtomicFile(targetPath);
try {
  let stream = atomicFile.startWrite();   // 返回 WriteStream（不是 File！）
  if (content.length > 0) {
    stream.write(content, 'utf-8', (err: BusinessError) => {   // Writable.write：回调 = 落盘完成点
      if (err) { atomicFile.failWrite(); return; }
      atomicFile.finishWrite();          // 成功：临时文件重命名到目标位置
    });
  } else {
    atomicFile.finishWrite();            // 空内容：startWrite 已建空 tmp，直接 finish = 截断为 0 字节
  }
} catch (err) {
  atomicFile.failWrite();                // 失败：删临时文件，原文件不受影响
}
```

⚠️ **要点（2026-10-18 实测定案）**：
- 写入口是 **`startWrite()`**（非 `openWrite()`），返回 **`WriteStream`**（非 `File`）；
  写/关方法是 **`write(str)`**，**没有** `writeSync`/`closeSync`（那是 `File` 的方法）。
- `WriteStream.write` 继承 `stream.Writable`，**禁空字符串**（抛 401）——空内容直接 `finishWrite()` 截断。
- **write 是异步缓冲写**：回调触发才算写完；不传回调返回 boolean 只代表入缓冲。保存路径必须
  等回调（`NoteService.saveNote` 用 Promise 包回调 + 3s 超时兜底 + `saveChain` 串行化并发保存）。
- **回调不触发会永久挂起**（拿它 await 的调用方全部卡死）——必须带超时。

→ **已落地**（NoteService.saveNote），模拟器实测：保存 14 字笔记成功、进程不崩
（修复前同场景 SIGSEGV）。

**2026-10-22 用法追问答复（用户带回）**：答复称官方 `failWrite()` 示例在 `try/catch` 的 `catch`
中对同一 `AtomicFile` 实例调用 `failWrite()`，覆盖 `startWrite()` / `write()` 同步抛错；异步
`write()` 回调失败时调用 `failWrite()`，成功时调用 `finishWrite()`。AtomicFile 示例不对
`startWrite()` 返回的 `WriteStream` 显式 `close()`；写入会话以 `finishWrite()` / `failWrite()` 收尾。
该答复没有附逐项文档直链，已存档于 [2026-10-22 AtomicFile 用法答复](qa/2026-10-22_API24_AtomicFile_startWrite_用法答复.md)。
`failWrite()` 自身可能抛错，调用方应捕获清理异常；`delete()` 会删除原始文件和临时文件，不是
保留旧文件的失败回滚替代方案。实例复用、重试和并发保证仍未记载。

**13900020 边界**：用户带回答复将其通用含义确认为 “Invalid argument”，并指出在线方法章节引用
基础文件 IO 错误码，SDK `@throws` 列表并不穷尽运行时可能返回的错误码。本机 API 26
`@ohos.file.fs.d.ts` 的 `startWrite()` 列表仍未包含 13900020；这不解释其在本次调用中的具体
触发条件，也不证明错误来自临时文件或某一内部操作。API 26 模拟器根因仍未知；不外推至 API 24
运行时或 XT2。

**2026-11-07 x86_64 模拟器 write 回调早于落盘（🔴 探针矩阵实测，全工程改用 `end` 收尾）**：
Windows x86_64 Huawei_TripleFold 模拟器（API 26）上，`WriteStream.write(content, 'utf-8', cb)`
的回调在数据落盘**之前**触发：回调后立即读文件 size=0 / 内容为空，数据约 ≤800ms 后才真正
出现（late 读 size/内容全恢复）。此前 arm64 镜像（10-18 / 10-22）「回调触发 = 落盘完成」的
实测在该镜像**不成立**——同一行为按镜像分叉。后果：finishWrite 在 write 回调里执行时，改名
落位的 tmp 是空文件；「写后立即读回校验」的场景（回收站删除）当场失败，无人立即读回的场景
（样例导入）表现为「成功」但崩溃窗口内丢数据。探针 7 组实验：write 各变体（utf-8/utf8、
长短内容、中英路径）全部复现「回调早、数据晚」；**`stream.end(content, 'utf-8', cb)` 回调内
立即读 size/内容全对**（end 回调才是数据写完点，finishWrite 安全）；`writeSync` 对照正常。
修复：8 处 AtomicFile 调用点（TrashService / VaultAccess / AgentConversationStorage /
AgentOperationStorage / NoteDraftService / NoteShareService / GitFsBackend /
ExternalDirProbeDevice）统一 `write` → `end`；仍保留 3s 超时、空内容直接 finishWrite、
全程禁 `close()`。API 24 / XT2 真机的 end 语义待回归验证。

**2026-11-07 撤销失败二段：end+finishWrite 全部完成后读回仍可能间歇性旧读（⚠️ 重试缓解）**：
`end` 修复落地后同一 x86_64 模拟器删除立即成功，但随后一次「撤销（回收站恢复）」在恢复目标的
读回校验处失败（12:53:15；该文件事后在设备上完整存在、回收站副本保留、无 unlink 与成功日志）。
当时诊断记录只落了泛型（Index 的 catch 吞掉真实 code/message），无法区分「内容不一致」与
「瞬时读取错误」两种形态。结论按 ⚠️ 记：`readText`/`readTextSync` 无应用层缓存
（VaultAccess 每次直读），end+finishWrite 完成后**立即读回仍可能间歇性拿到过期内容或瞬时
错误**，非确定性（探针单次采样曾显示立即读正常）。缓解（已落地）：TrashService 三处读回校验
（删除副本 / 旧回收站迁移 / 恢复读回）统一改为退避重试 `readBackWithRetry`（20/50/100/200/
400/800ms；首读一致零延迟；累计约 1.6s 仍不一致按原格式报错，私有副本 / 回收站原件保留）；
Index 的撤销与回收站恢复 catch 改为透出真实 code+message 进诊断记录与用户提示。
API 24 / XT2 真机是否存在同类竞态待回归。

### C2 目录删除与 `rmdirSync` ⚠️（SDK 声明核实，未作设备故障实验）

- 本机 HarmonyOS SDK 的 `ets/api/@ohos.file.fs.d.ts` 声明 `rmdirSync(path: string)`（since 9，低于 API 24），无递归参数；API 文本明确说明同步删除目录及其子目录和文件，异常列表包含 13900032 “Directory not empty”。
- ~~因此它只用于删除空目录，不能当作递归删库接口。~~ 该句是此前对无递归参数及异常列表的过度推断，与 SDK 方法说明冲突；本项目仍用 `listFileSync` + `statSync` 显式逐层删除，便于把清理目标限制在本次导入目录。
- 需要删除目录树时，先用 `listFileSync` 枚举子项、`statSync().isDirectory()` 区分目录与文件，递归删除子项，再对空目录调用 `rmdirSync`；文件用 `unlinkSync`。路径仍须来自统一解析器或基于已解析目录的子项遍历。
- 以上是本机 SDK 声明核实，不代表 API 24 设备运行验收；本项目不通过模拟器强杀或写入中断验证删除恢复。

**2026-10-22 API 26 模拟器 clone 复测补充（⚠️ 具体根因未确认）**：Huawei_TripleFold 模拟器
（系统识别型号 `emulator`，HarmonyOS 7.0.0.107、API 26、arm64-v8a）上，独立
`filesDir/atomicfile_probe_20261022/probe.md` 字符串写入通过；非空 Git clone 仍在 `.git/config` 写入时返回
13900020。早先 UI 的 `AtomicFile startWrite failed` 是因为实现把 `startWrite()` 与 `stream.write()` 放在同一
`try/catch`，不能用作阶段证据。开启实时 hilog 后，同一应用进程记录 `GetWriteArg: Illegal write buffer or encoding`
与 `WriteExec: Failed to resolve buf and options`；将两阶段分开捕获后，UI 显示
`AtomicFile write failed for .git/config: 13900020: Invalid argument`。这支持“失败发生在 `WriteStream.write()`
参数解析路径”的判断，不证明哪一个参数具体非法，也不证明 API 26 SDK 声明错误。

本机 SDK 26.0.0.105 的 `@ohos.util.stream.d.ts` 声明 `Writable.write(chunk?: string | Uint8Array, encoding?: string,
callback?: Function)`，列出的编码为 `utf8`、`gb18030`、`gbk`、`gb2312`。在新隔离目标上使用 `utf8`、省略 encoding、复制
`Uint8Array` 后仍复现；这是该 API 26 模拟器的运行时证据，不外推至 API 24 运行时或 XT2。HTTP fixture 的
`info/refs` 与 `git-upload-pack` 均返回 200；clone 未通过。设备、构建与逐轮页面结果见 [v0.3 §6](../releases/历史版本归档.md#v03-需求文档)，
需向鸿蒙核实二进制 chunk 的官方调用方式及该日志错误码的含义；2026-10-27 已就「返回流的二进制 `write()` 规格」追问，答复见 [WriteStream 二进制写入规格答复](qa/2026-10-27_WriteStream_二进制写入规格答复.md)。

**2026-10-27 API 26 图片导入复验补充**：在 `Huawei_TripleFold_v05Clean` API 26 arm64 模拟器中，经系统 Photo Picker 选中图片后，应用已完成 Picker 资产查询、源 URI 打开和大小读取；随后对 `AtomicFile` 返回的 `WriteStream` 写入 `Uint8Array` 时回报 `13900020: Invalid argument`，应用调用 `failWrite()`，没有插入 Markdown 引用。最初以测试截图复验后，用户补入 JPEG 再次选择并完成，UI 即时捕获同一分阶段错误；随后将调用第二参数从 `undefined` 临时改为 `'utf8'`，重建并替换安装，再次对该 JPEG 导入仍得到同一 `Invalid argument`；本轮改用 `'utf-8'` 复验，构建、安装后再次选择同一图片，仍得到相同错误。编码参数取省略占位、`'utf8'` 或 `'utf-8'` 均未解决失败，根因仍未知。前述临时笔记已移入回收站；本轮使用既有样例笔记且正文未变化。附件目录内容未核验。此结果不外推至 API 24 / XT2。详见 [v1.3 §6](../releases/历史版本归档.md#v13-需求文档)。

**同日 SDK 参数复核**：本轮查看 `Writable.write(chunk?: string | Uint8Array, encoding?: string, callback?: Function)` 声明和编码说明后，代码去掉了显式 `'utf8'`，以 `undefined` 保留第三参数回调。Hypium 任务与 HAP 构建通过；API26 替换安装后再次从 Picker 选图并点“完成”，但测试笔记没有出现 Markdown 图片引用，且笔记恢复后的编辑器未确认光标焦点，故无法区分图片复制是否完成与引用插入是否因无光标而未执行。此轮不是写入成功证据，也不能确认修复了 `Invalid argument`；应在不接受输入法协议的前提下安排能明确建立编辑器光标的后续复验。API 24 / XT2 仍待设备验证。

### C2 目录遍历 ✅

`listFileSync(path, options)` **无分页游标**，一次性返回 `string[]`；`ListFileOptions` 有 `recursion`、`listNum`（0 = 全部）。
~~**API 26 才有 `listFileExt`（支持 `fileFilter`），我们 API 24 用不了** → 按后缀过滤要自己写。~~
**2026-12-01 更新**：兼容下限提到 API 26，`listFileExt` 解禁可用；既有自写后缀过滤继续沿用，不强制迁移。

TaskPool / Worker 中可调用 `@ohos.file.fs`，官方推荐把 IO 放 TaskPool；未记载"必须主线程"的接口。
上千文件：子线程遍历 + 分批处理，别在主线程一次性构建大数组。

### C3 访问令牌 ✅ —— Asset Store Kit，无需权限

```typescript
import { asset } from '@kit.AssetStoreKit';

// 写入
let attr: asset.AssetMap = new Map();
attr.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(token));  // 加密存储位
attr.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto('github_token')); // 检索用，不加密
asset.addSync(attr);

// 读取（未找到抛 24000002，需捕获）
let query: asset.AssetMap = new Map();
query.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto('github_token'));
query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
let secret = asset.querySync(query)[0].get(asset.Tag.SECRET) as Uint8Array;
```

- 模块 `@ohos.security.asset`，导入 `@kit.AssetStoreKit`，首批 API 11+，`addSync/querySync` API 12+
- **无需申请任何权限**（SystemCapability.Security.Asset，非权限管控）
- **ALIAS 与含 DATA_LABEL 的属性不加密**，敏感数据只能放 `SECRET`
- 多库场景下 token 按库存 → **ALIAS 用 `vault:<库id>:token`**

### C4 备份 ✅（体积上限 ❓，判定依据已于 2026-11-02 核实）

`backup_config.json` 的 `includes` 支持目录与通配符，可覆盖含子目录的整个文件树。**体积上限仍未记载**（官方答复确认文档无总量与单文件数字）；唯一相邻数字是应用数据迁移「单个应用最长 15 分钟」，那是时限不是体积。

- **判定按运行时设备能力，不按应用声明** ✅：官方原文为「设备不支持任务保留（比如 PC/2in1 设备），则备份恢复机制不生效」。
  ~~我们的 `deviceTypes` 含 `2in1` → 备份会整体失效~~ → ❌ 已修正（2026-11-02）：声明 `["phone","tablet","2in1"]` **不会**让 phone 上的备份失效。但**导出 zip 照做不撤**——应用真跑在 PC/2in1 上时备份确实不生效，结论方向不变、理由换成「运行形态」。
- **XT2 三形态可用性 ⚠️ / 自由多窗 ❓**：折叠形态不改 `deviceType = phone`，推断不受影响；但「Tablet 开自由多窗后不生效」在 phone + 自由多窗下**未记载**，须 XT2 真机在三形态 × 自由多窗开关两态实测。
- **恢复要求应用已安装** ✅（官方验证指导：恢复侧未安装待测应用 → 恢复失败）；由系统框架在数据克隆 / 换机流程调度，**不是装机即恢复**。应用侧只能靠 `BackupExtensionAbility.onRestore(bundleVersion)` 感知执行，**「恢复完成 / 失败」的结果回调未记载** ❓。
- **无应用侧主动触发备份的公开 API** ✅（答复：只能被动响应）→ 保命通道仍以导出 zip 为主。

来源：[2026-11-02 六组问答归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md) §二。

#### 2026-11-15 官方指南复核

- 官方指南列出的 `backup_config.json` 标准路径包含应用 `files`、`preferences` 与 `database` 等沙箱目录；系统框架仍负责调度备份 / 恢复。`BackupExtensionAbility.onRelease(scenario)` 自 API 20 起作为流程结束后的生命周期收尾钩子，系统随后可能释放进程，扩展最多约 5 秒完成收尾；这不是应用侧主动触发接口，也不能据此视为前台 UI 可用的明确成功 / 失败回调。
- 指南的配置路径未记载 AssetStoreKit 凭据覆盖，故不推断其支持迁移。Git 令牌继续从应用 ZIP 与系统迁移说明中排除，恢复后重新填写。
- **结论**：Backup Extension 可作为系统换机流程的条件性补充，但设备形态、安装状态、系统调度和 AssetStoreKit 未记载限制使它不能作为唯一保命通道。继续保留手动 ZIP 应用备份。
- 官方来源：[应用接入数据备份恢复](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/app-file-backup-extension/)。

### C5 TaskPool 子线程文件 IO ✅（AtomicFile 部分 ⚠️）

官方两篇最佳实践（I/O 密集型任务开发指导、多线程操作密集型文件读写）直接在 `@Concurrent` 函数内使用 `fileIo.open/write/close` 与 `fileIo.statSync/readSync` → **子线程做文件 IO 是官方推荐模式，无限制记载**。

- `fs.listFileSync` / `renameSync` / `copyFile` / `statSync` / `mkdirSync` / `accessSync`：模块未声明「仅主线程」，子线程可用 ✅。
- 「耗时 IO 请用异步接口避免崩溃」那条提示**针对主线程**；在 taskpool 里用 `*Sync` 正是推荐写法，无死锁类记载 ✅。
- ⚠️ `fileIo.AtomicFile`（`@ohos.file.atomicFile`）**未单独声明线程约束**，官方答复自标为推断（该模块基于 fs 实现）。落子线程写前按本条自证：本机 `@ohos.file.atomicFile.d.ts` 无「仅主线程」注记 + XT2 真机中断实验。

### C6 子线程取沙箱路径与 IO 限流 ✅

- **不能把 context 传进 taskpool**（不可序列化对象）✅。官方做法：主线程取 `context.filesDir` 拼好路径，把**字符串**作为任务参数传入；确需传上下文相关对象才用 `@Sendable`。与硬约束 14 一致 —— 路径解析仍只走一层。
- **限流用 `taskpool.AsyncRunner`**（本机版本表 `since 18` → API 24 可用 ✅）：构造时指定并发数与队列容量，`runner.execute(task)` 提交；**队列满时最早任务被丢弃并报 10200054**，必须捕获或按容量提交。工作线程数取决于物理核数、系统动态扩缩，**无固定数值记载** ❓。优先级 `taskpool.Priority.HIGH/MEDIUM/LOW` ✅。
- ⚠️ **跨线程读写同一文件官方不保证**：答复明确未给一致性声明，同一 fd/路径并发行为未定义。→ 本工程做法：**同一 vault 的写操作收敛到单一任务队列**（配合 C1 的 AtomicFile 语义），别指望文件系统兜底；真机验证前不进关键路径。

来源：[2026-11-02 六组问答归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md) §一。

### C7 `mkdirSync` 单级 vs 递归 ✅（2026-11-07 模拟器实测，回收站删除全败根因）

本机 SDK `@ohos.file.fs.d.ts` 声明核对 + API26 模拟器实测：

- `mkdirSync(path)`（since 9）**只创建一级目录**，父目录缺失时抛 ENOENT（`code: 13900002`），不会自动补建。
- `mkdirSync(path, true)`（`recursion` 参数，**since 11**，API 24 可用 ✅）逐级补建缺失的父目录。
- **实测教训**：v1.5 把回收站搬到 `filesDir/trash/<vaultKey>` 后，`TrashService` 仍用单级 `mkdirSync` 建回收站根，而 `filesDir/trash` 父目录无人创建 → 全新安装上**第一次删除笔记必然 ENOENT**，且被上层吞成「原因未确定」。回归被 Node mock 测试掩盖（mock 的 `mkdirSync` 忽略参数、总是成功）。修复：`mkdirSync(trashRoot, true)`（TrashService 两处），测试补递归断言。
- 通用规则：**凡可能一次创建多级的目录（目标目录的父目录不保证存在），必须传 `recursion: true`**；父目录由上游确保存在时单级即可。

---

## D 组：HAR 打包与 ohpm 发布

### D1 HAR 内 rawfile ✅（建议编译确认）

HAR 的资源（含 `resources/rawfile`）编译期合并进依赖方 HAP，主模块可直接 `$rawfile('xxx/index.html')`。
注意主模块与 HAR 的 rawfile **重名冲突**问题。

→ 抽库的前置风险基本解除，但仍建议先建个空 HAR 编译确认一次。

### D2 ohpm 发布 ✅（是否必须 release ❓，审核周期 ❓）

```bash
ohpm config set publish_registry https://ohpm.openharmony.cn/ohpm/
ohpm config set publish_id <发布码>
ohpm publish yourlib.har
```

- 流程：准备 `oh-package.json5`（name/version 须符合 semver）→ 生成公私钥、公钥上传中心仓取**发布码** → `.ohpmrc` 配 `publish_registry`/`publish_id`/私钥路径 → 构建 .har → `ohpm publish`
- 包大小上限 **300MB**（ohpm 5.0.1+）
- `@<group>/<package>` 只有组织成员可发布；库名被占用后不能重复发布

---

## E 组：权限与网络

### E1 沙箱权限 ✅ —— 无需任何权限，当前无遗漏

应用对自己沙箱（`filesDir`）内自建文件有完全读写能力。只申请 `INTERNET` 是对的。

### E2 ARRAY_BUFFER 大小 ❓

`@ohos.net.http` 无流式读取接口，一次性返回完整响应。几十 MB 可行但占内存峰值。
超大对象可用 HTTP Range 分片自行拼接。

### E3 长时间网络 ✅

前台 clone/push **无需额外权限**。只有退后台仍需传输时才需 `KEEP_BACKGROUND_RUNNING` + `DATA_TRANSFER` 长时任务。

→ **决策：clone/push 保持前台执行 + 进度提示**（最简单合规）。不做后台同步。

---

## F 组：小艺托管 Agent、FunctionComponent 与端插件（Insight Intent 执行器）

> 2026-10-25 范围调整见 [v0.6 需求](../releases/历史版本归档.md#v06-需求文档)：首期本地操作不调用 Web/git，F6 的冲突仅约束未来自动 commit；F-A/F-B 等接口置信度未因此改变。2026-10-25 拟发的接入核实提问**未单独留档**（提问原文不再入库），其未决点即下方标 ⚠️/❓ 的条目。

> 来源：[`qa/2026-10-17_小艺智能体_端侧意图框架.md`](qa/2026-10-17_小艺智能体_端侧意图框架.md)（2026-10-17）
> ~~本组所有结论均未附文档链接~~ → 2026-10-26：F1、F9–F11 已补官方文档核对，见 [对照归档](qa/2026-10-26_小艺开放平台文档对照_API24.md)。其他旧结论置信度保持原标记；落码前仍须复核对应 SDK 和目标设备。
> **2026-10-27 路线结论**：采用平台单 Agent + `FunctionComponent` 入口 + 端插件；端插件在 App 内由 Insight Intent 执行器承接。F2–F8 中与旧方案有关的问法保留作历史记录，不能覆盖 F15 的配置式插件路径；能力、项目绑定和设备验收分别判断，见 F1/F15/F16。
> **不要在别的文档里复制本组结论**，一律链接过来 —— 下面标 ⚠️ 的随时可能被推翻。

### F1 应用内对话入口：`FunctionComponent` ✅ 官方入口明确 / ⚠️ 目标设备与资格待验

[官方 API](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/hmaf-function-component) 标明 `FunctionComponent` 支持 Phone / Tablet、Stage 模型，起始于 HarmonyOS 6.0.0(API 20)。本工程 `targetSdkVersion=26.0.0`、`compatibleSdkVersion=6.1.1(24)`，版本范围满足该起始版本，但不证明 XT2 / 当前系统可运行。

[通过 Function 组件拉起智能体](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/hmaf-function) 明确组件分图标和按钮：不传标题显示图标，传标题显示按钮；按钮可配置功能描述。指南要求创建智能体、关联应用、设备登录华为账号并联网；组件需传 `agentId`、`onError`，可设初始 `queryText`，并可用 `isAgentSupport` 检查、监听对话框打开/关闭事件。`FunctionController` 没有普通 ArkUI Button 可调用的公开 `open` / `launch` 方法，因此支持路径是把 `FunctionComponent` 本身放在入口位置，由用户点击该组件启动；不能由普通自绘 Button 程序化拉起，也不能假定能保留自定义图标。标题可用“Agent 对话”，但系统组件的最终外观须在目标设备确认。

2026-10-30 API 26 SDK 样式声明核对：`@hms.ai.AgentFramework.d.ets` 的 `BaseOptions` / `FunctionOptions` 还公开 `titleFontSize`（14–16vp）、`iconSize`（16–24vp）、`iconColors`（单色图标着色）、`controlSize`、`buttonType`（`CIRCLE` / `CAPSULE` / `ICON_ABOVE_TITLE`）、`isShowShadow`（仅 Capsule）、`backgroundColor` 与 `titleColors`（单色或双色）。这些选项能调整系统组件样式，但未提供自定义图像图标或任意自绘外观。`ICON_ABOVE_TITLE` 声明从 HarmonyOS 6.0.1(API 21) 起；其余相关选项在 SDK 中标为 6.0.0(API 20) 起。工程顶栏选择常规尺寸胶囊、14vp 标题、20vp 图标及品牌色，无阴影；XT2 上各选项的显示效果尚未实测。

2026-10-27 客服答复同样建议以 Function 组件作为应用入口，详见[客服与官方文档核对归档](qa/2026-10-27_客服智能体与Skill接入建议_API24.md)。这解决了“是否有受支持的接入路线”，没有验证 AGC 关联状态、Agent 发布/测试资格或 XT2 运行。此前社区答复与 Stack 覆盖 spike 仍是历史证据：公开自绘按钮启动 API 仍不存在；模拟器因缺少 `agentKitHsp` 启动失败，不证明目标真机也缺少该系统 HSP，也不能证明遮罩方案可行。详见[旧答复归档](qa/2026-10-26_小艺自绘按钮拉起答复_API24.md)。

2026-10-26 Stack 覆盖 spike：API 26 模拟器构建成功，但启动接入 `FunctionComponent` 的 HAP 时触发 `SIGABRT`；Faultlogger 的 `LastFatalMessage` 为缺少 `com.huawei.hmsapp.hiai.hsp/agentKitHsp`，尚未进入 UI 触摸验证。该结果说明当前模拟器运行环境不具备此组件依赖，**不能判断遮罩视觉或点击命中是否可行**；临时接线和无效 `agentId` 已撤下，XT2 真机仍待测。

2026-10-30 模拟器启动隔离复验：华为[模拟器与真机差异指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/ide-emulator-specification)指出，Kit 能力不支持导致应用闪退时可尝试动态引入 Kit，并给出缺少 Kit HSP 的 `LoadJSPandaFile` 报错示例；[ArkTS 动态加载指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-dynamic-import)说明动态 `import` 可按条件延迟加载模块。当前实现把 `@kit.AgentFrameworkKit` 静态导入及 `FunctionComponent` 放到 `AgentKitPage`，首页根据 `deviceInfo.productModel` 是否包含 `emulator` 决定是否展示入口，并仅在其他设备上动态导入该页。当前 API 26 模拟器通过 HDC 查询到 `const.product.model=emulator`；unsigned HAP 构建、覆盖安装、拉起后，应用主进程仍在运行，UI 树有 111 个节点，未包含 Agent 入口文案，未观察到本次启动的 `agentKitHsp` / `SIGABRT` 匹配日志。这里验证的是当前模拟器启动隔离；`deviceInfo.productModel` 在其他模拟器型号上的具体取值、真实设备的动态页面加载/Agent 拉起，以及模拟器点击绕过 guard 后的行为均未验证。API 26 SDK 将 `deviceInfo.productModel` 标为 API 6 起；动态路由代码已编译，真实设备页面路由待测。

2026-10-31 用户提供的 AI 答复与补充答复核对见[归档](qa/2026-10-31_模拟器AgentKit动态加载与设备识别答复核对_API24.md)。官方模拟器 FAQ 索引中有“在应用中如何区分真机和模拟器”条目，但本轮正文访问超时，未独立复核条目所述 `emulator` 值；本机 API26 模拟器的系统属性值 `emulator` 已有 HDC 实测。动态加载 Kit 依赖并用设备型号跳过模拟器路径，是文档支持的隔离方向；早先直接把动态导入的 `@Component` 类型作为组件调用没有通过 ArkTS 编译。

2026-10-31 代码修复与模拟器复验：`Index` 不再静态导入 `@kit.AgentFrameworkKit`；本机模拟器型号为 `emulator` 时不执行动态导入。Kit 依赖留在 `AgentKitSlot.ets`，由模块内 `@Builder` 经 `wrapBuilder` 包装后导出，首页只在非模拟器路径动态导入并调用包装后的 Builder。Hvigor `assembleHap` 编译及签名成功；签名包覆盖安装因已有安装包签名不一致而失败，同次构建 unsigned HAP 安装成功。重新启动后模拟器显示笔记工作区，日志未发现本次启动对应的 `agentKitHsp` / `SIGABRT` 匹配项。该结果验证当前 API26 模拟器跳过 Kit 模块时可进入应用；真机动态导入、顶栏实际渲染与 Agent 拉起仍未验证。此前“当前 main 已恢复首页静态 Kit 导入、启动再次命中 HSP”的结论只描述本次修复前状态，不再是当前代码状态。

官方指南另要求先创建智能体、关联应用，并确保设备已登录华为账号且联网。`FunctionOptions.queryText` 可设置初始查询文本。满足版本范围不等于本机 Agent 可用，仍需支持查询及设备验证。

2026-11-13 核实：`FunctionOptions` **仅有 `queryText` 这一个文本注入字段**（官方 d.ts 与参考文档均确认，无 `variables`/`context`/`conversationVariables` 等运行时变量注入字段；且"所有参数仅在组件实例化时生效"）。小艺开放平台侧的"智能体变量"是平台配置项，不是 App 运行时→Agent 的注入通道——对"当前打开笔记"这类运行时上下文无效。**当前工程约定（2026-11-15 定）**：App 侧**不设置 `queryText`**，`FunctionComponent.options` 只保留 `title`，运行时笔记上下文不注入。理由：① `queryText` 是用户可见的输入框初始文本，不是系统提示词 / 运行时变量通道，塞工作约束或笔记标识，普通用户看到的是看不懂的行话或自己的笔记名；② 所有参数仅在组件实例化时生效，填运行时信息切换笔记后即为过期信息。能力引导改由平台 Agent 的欢迎语 / 推荐问题承载，安全约束放在平台角色指令（见 `docs/prompts/小艺_LLM_Wiki_提示词与测试工作流.md`）。⚠️ 性质边界：`queryText` 仅是输入框初始文本，用户可改可删，小艺**不会**当作系统级上下文；平台是否自动提交预填属平台行为，未在 XT2 实测。编译构建已通过；XT2 真机上的组件渲染、对话框拉起仍须设备复核。

该组件用于拉起已上线的指定智能体面板。本文列出的控制器没有消息流、历史注入或工具调用回传接口，**不能据此认定已满足自有聊天工作区的 Provider 协议**；是否存在其他正式接口仍待核实。

~~无需人工审核（技能发布到自己的智能体即可；仅主入口需审核）~~ → ⚠️ 2026-10-26 撤回无依据的泛化：本次文档未证明该免审核规则，发布与调试须按具体模式核实；端 A2A 已有明确前置，见 F10。

### F16 客服推荐的 Agent / Skill 路线 ✅ 路径明确 / ⚠️ 项目闭环待验

2026-10-27 客服回复与官方文档核对见[归档](qa/2026-10-27_客服智能体与Skill接入建议_API24.md)。官方[快速开始](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/quickstart-0000002762985731)列出单 Agent 的模型、插件和关联应用能力；结合 F1、F12、F15，当前需求可走“平台托管单 Agent + `FunctionComponent` 入口 + 端插件调用本地执行器”。客服建议的 AGC 创建/签名、关联、真机调试和上架步骤是路线指导，不等于项目已完成绑定、审核资格或发布。

✅ [Skill 插件指南](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/skill-plugin-0000002592771624)明确 Skill 可添加云、端或 MCP 插件；端插件用于构建设备侧应用交互通路。该文档没有给出从本 App 直接拉起 Skill 的完整接口/生命周期，因此 Skill 记作备选编排形式，当前不替代单 Agent + FunctionComponent 路线。端插件仍需 App 执行器、授权范围、AtomicFile 写保护与撤销逻辑；端插件支持设备侧执行，不代表平台模型聊天全离线。

2026-10-27 平台 Agent“曜石笔记助手”已创建为单 Agent 草稿；预览普通问答可返回，询问本地库访问时也明确回答无法访问。当前角色指令为空、插件数为 0；六项“曜石笔记”插件草稿尚未绑定该 Agent，AGC 应用关联状态未核实。因此现有验证只证明平台预览可对话，不证明端插件执行或 App 接入。API 24 / XT2、AgentKit 系统依赖、真机调试与审核/发布仍待验；不自动恢复 v0.6 排期。

### F2 意图声明：`@InsightIntentEntry` 装饰器 ✅（数组形式仍 ❓）

意图执行器用 `@InsightIntentEntry({...})` 装饰，参数用 **JSON Schema 内联声明**；
执行文件在 `insight_intent.json` 里用 `insightIntentsSrcEntry` 声明。

- **装饰器与基类 `InsightIntentEntryExecutor` 首批接口 `@since 20`、仅 Stage 模型** → **API 24 可用**，2026-11-02 本机 SDK 版本表坐实（`device-define/api-version/AbilityKit.json`：`since 20`，syscap `Ability.AbilityRuntime.Core`；`@ohos.app.ability.InsightIntentDecorator.d.ts` 内所有成员均 `@since 20`，`executeMode` 声明为 `insightIntent.ExecuteMode[]`）。导入：`import { InsightIntentEntry, InsightIntentEntryExecutor } from '@kit.AbilityKit'`。
- ⚠️→❓ **`insightIntentsSrcEntry` 是否支持数组：仍未定**。官方答复 2026-11-02 改称「文档记载为单个路径字符串」，但**本机 openharmony `ets/api` 全量声明里检索不到该标识** —— 它是 `insight_intent.json` 的 JSON 字段，d.ts 无法证伪。→ 落码前建单文件最小样例跑通编译，或直接查 DevEco 对该 JSON 的 schema 校验；两种组织方式二选一：各执行器被一个入口文件 import、`insightIntentsSrcEntry` 只指入口，或每个意图在 `insightIntents[].srcEntry` 分别指定。

### F3 参数传递：同名属性自动注入 ⚠️

大模型解析出的参数**自动赋值给执行器的同名类属性**，随后触发 `onExecute()`。
**每个字段的 `description` 会被大模型用来理解怎么填参 —— 务必写清楚**，这是意图能不能填对的关键。

### F4 生命周期：`onCreate → onExecute`，不建 window ⚠️⚠️

后台执行模式（`UI_ABILITY_BACKGROUND`）下若冷启动，生命周期顺序是
`onCreate → onExecute`，**不经过 `onWindowStageCreate`**。
→ 需在 `EntryAbility.onCreate` 里把 context 存进全局单例，否则执行器拿不到 `filesDir`。
→ ⚠️ **这条对我们是致命的**：不建 window 意味着 **ArkWeb 组件没挂载 → 我们的 gitbridge 不可用 →
意图内无法同步 commit**。详见 §F6。

### F5 路径与写入 ✅ / ⚠️ 混合

- ✅ **路径必须基于 `context.filesDir` 等 Context 属性动态获取，禁止硬编码沙箱目录字符串**
  （与我们的既有硬约束一致）。
- ⚠️ 官方示例代码用 `openSync(READ_WRITE | TRUNC)` 覆盖写 —— **违反我们的原子写硬约束（见 C1）**。
  → **意图执行器里的写回必须换成 `fileIo.AtomicFile`**，别被示例带偏。
- ✅ 单篇数 MB 时 `readTextSync` 全量读入内存有风险，改用 `createReadStream` 分段读。

### F6 ⚠️ **关键冲突：git 版本底座在本工程里不成立**

官方方案假定存在一个**原生 ArkTS git**（`GitService.commit()`）。
我们的 git 是 **isomorphic-git 打包进 `rawfile/gitbridge/index.html`，跑在 ArkWeb 页面里**，
ArkTS 侧只有 fs / http 桥接。叠加 F4 的「后台执行不建 window」：

> **后台意图执行时，Web 组件可能根本不存在 → commit 无处调用。**

三种出路（**待拍板**，记录在 `docs/open_questions.md`）：

| 出路 | 做法 | 代价 |
| --- | --- | --- |
| **A. commit 入队、延迟执行** ⭐推荐 | 执行器写文件后把「待 commit 路径 + 消息」写进队列文件；App 回前台、Web 就绪后由主线程消费 | 反馈文案要改成「已修改，版本待提交」 |
| B. 执行时同步拉起不可见 Web 再 commit | 冷启动建 WebView 有耗时，且 Hidden 下 JS 是否执行未验证 | 慢 + 不可靠 |
| C. 放弃意图内 git，改文件级备份 | 写前复制 `.bak` / 自建轻量历史目录 | 失去 git log 摘要等扩展，且污染 vault |

→ 在出路拍板前，**不要把「AI 改笔记」排进 MVP 主链路**。

### F7 意图设计：锚点定位法 ✅（值得直接采纳）

「细粒度修改」的关键不在代码而在**参数设计**：修改指令必须携带 `anchor`（笔记原文中的精确片段），
执行器用字符串定位后按 `action` 重组。比「第几行」「标题路径」可靠——
大模型读完原文后擅长精确复制片段，且锚点对不上时可以**拒绝执行并要求重新读取**（防错改的闸门）。

建议意图清单：`QueryNotes` / `ReadNote` / `EditNote`（`replace`·`insertBefore`·`insertAfter`·`delete`）/
`AppendNote`（高频简单操作单独开意图，降低出错率）/ `UndoLastEdit`。

→ **我们要补的工程细节**：anchor 在文中出现**多次**时必须拒绝执行，
执行器应校验出现次数 >1 就要求智能体给更长的锚点。

### F8 智能体侧约束 ✅（建议照抄进系统提示词）

> 修改任何笔记前必须先调用 `ReadNote` 获取原文；
> `anchor` 必须取自原文，禁止凭记忆编造；
> 执行修改后向用户复述变更内容。

高风险操作（删除整篇）**单独设意图**，并在智能体侧配置执行前向用户确认。

---

### F9 端 A2A：小艺调用 App 已有 Agent ✅ 文档明确 / ❓ 模型 Provider 未核实

[端 A2A 入门](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/device-a2a-quickstart-0000002733266338) 面向已有可对话 Agent 的 HarmonyOS App；[应用内接入](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/agent2agent-inapp-0000002735604994) 要求实现 `AgentExtensionAbility`，用 `module.json5` 注册 `type: "agent"`，metadata 的 `ohos.extension.agent` 指向 `resources/base/profile/agent_config.json`。`AgentUIExtensionAbility` 仅自定义卡片按需实现。

文档列出 `onCreate → onConnect → onAuth（可选）→ onData → onDisconnect → onDestroy`，通过 `AgentHostProxy` 接收 JSON 并以 `sendData` 回传结果。这里是**小艺客户端 → App Agent → 返回小艺**的通信方向；它不证明小艺给 App 提供可调用的模型推理、动态系统提示词或结构化工具规划能力。自有聊天工作区能否接小艺模型仍为 ❓。

### F10 端 A2A 平台与调试前置 ✅ 文档明确 / ❓ 资格与豁免未核实

[官方入门](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/device-a2a-quickstart-0000002733266338) 列出 App 已开发并在 AGC 发布、已有可对话 Agent、设备支持 API 24 及以上等前置。配置需关联应用、填写真实 agent Ability 名称、导入 AgentCard、保存并发布真机测试；当前华为账号需进入有效测试用户组。端 Agent 不支持云侧调试，错误排查使用 DevEco HiLog 查看 `onData` 与回包结果。

这证明有测试白名单路径，不证明个人开发者自动获准、不用审核或未发布 App 可跳过前置。可选端插件权限也不能直接等同于本应用沙箱笔记读写权限或正文不出端保证。

### F11 端 A2A 的 API 24 / 26 边界 ⚠️ 必须分开实现依据

[端 A2A 入门](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/device-a2a-quickstart-0000002733266338) 称支持 API 24 及以上，并区分手工创建和 26.0.0 IDE 创建方式。但它链接的 [A2A ArkTS helper](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/hmaf-a2a-protocol) 将 `createA2AServer`、`Server`、`RequestContext` 等明确标为 **26.0.0 起始**，不能直接用于 API ≤24 的关键路径。

不能由 helper 的版本反推 API 24 不支持端 A2A。API 24 的完整收发/鉴权与报文处理路径仍需逐项核对 SDK / 协议和最小编译，并在 API 24 / XT2 联调。本次未执行这些验证；A2A 任务状态与流式能力也不提供后台常驻资格，继续见 N 组。

> **2026-11-02 本机版本表坐实**：`device-define/api-version/AgentFrameworkKit.json` 里 `@hms.ai.A2A` 的 `createA2AServer` **`since 26.0.0`**，且 `deviceTypes` 的 phone / tablet 均 `since 26.0.0` → **API 24 拿不到 A2A helper**，不能当作可直接落码的程序化通道。同时 `AgentExtensionAbility`（AgentRuntime 体系，syscap `Ability.AgentRuntime.Core`）**`since 24`** 声明存在，另有同名 `partnerAgent.AgentExtensionAbility`（`since 23`，syscap `Communication.FusionConnectivity.Core`）—— 两个不是一回事，核对时按 syscap 区分。有 Ability 声明但没有 helper 支持，仍不构成 API 24 的完整收发路径，F13 的 ❓ 结论不变。

---

### F12 单 Agent + 端插件可形成托管工具链 ✅ 文档明确 / ⚠️ 项目未联调

[单 Agent 文档](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/llm-mode-gent-0000002762843985) 支持角色指令、插件参数和输出融合生成。[端插件实现](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/corresponding-code-implementation-of-plug-in-tools-0000002733287138) 明确通过 `InsightIntentExecutor` 的前台/后台执行方法接收工具名称、参数并返回结果。故意图框架可以承载模型调用的本地笔记工具，不能笼统认定“意图框架不能用”。这种托管链路的提示词/调度和对话由平台承担，不自动满足 App 自有 Agent loop 协议。

[云工作流指南](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/workflow-mode-agent-base-0000002765293833) 适合固定流程，开放式对话与自主工具调用优先单 Agent。两者文档均未给出本项目自有原生聊天页主动调用模型的完整协议。端插件的后台执行不等于 App 的任意后台常驻，继续遵守 N 组。

### F13 自有聊天页调用小艺模型：❓ 未找到完整公开协议

来源与 SDK 核对范围见 [同日续查 S8–S13](qa/2026-10-26_小艺开放平台文档对照_API24.md)。[技术支持工程师发布的问题集](https://developer.huawei.com/consumer/cn/forum/topic/0207212692647212464) 对“无对话框获取输出”推荐端插件，并强调智能体必须已运行；其原始答复是被官方栏目收录的社区答复，不是模型 SDK 契约。

结合本机 API 26 `AgentFrameworkKit` 的组件与 A2A 服务端导出，本次未找到完整覆盖历史、动态提示词、流式输出、结构化工具请求/结果回传的 App 主动调用小艺模型协议。**未找到不等于证明绝对不支持**；工作台内部 run 请求、平台界面资源和端插件回调不能替代公开 Provider 契约。模型接入选型须以实际协议为依据，不据此修改排期或发送笔记。

### F14 Data Augmentation Kit 端侧问答不覆盖 XT2 phone ✅ 文档设备约束

[官方简介的设备约束表](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/dataaugmentation-introduction) 明确：RAG 和端侧问答模型支持 PC/2in1，智慧数据检索才包含 Phone；该 Kit 暂不支持模拟器。因此不能把这里的端侧问答模型作为 XT2 的已支持模型 Provider。此结论只针对该 Kit 的对应能力，不泛化成所有手机端侧模型都不支持。

---

### F15 端插件按名称/版本映射到本地意图执行器 ✅ 文档、SDK 与本地接线 / ⚠️ 设备和平台闭环待验

[官方端侧配置文档](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/plugin-to-terminal--configuration-0000002733447010) 要求创建 `entry/src/main/resources/base/profile/insight_intent.json`，`insightIntents` 数组内的 `intentName` / `intentVersion` 与平台工具名/版本完全一致；`srcEntry` 指向执行器，`uiAbility.ability` 指向对应 UIAbility，后台工具示例配置 `executeMode: ["background"]`。这里的配置式 `insightIntents` 不等于 F2 待核实的装饰器 `insightIntentsSrcEntry`。

本机 API 26 SDK 的 `@ohos.app.ability.InsightIntentExecutor.d.ts` 声明 `onExecuteInUIAbilityBackgroundMode(name, param)` 自 API 11 支持，返回 `ExecuteResult` 或其 Promise。冷启动由 UIAbility `onCreate` 进入执行回调，不要求创建 window；热启动直接进入回调。这是 SDK 声明，不是本项目设备运行证据。

2026-10-28 项目进展：仓库已为平台 `ListVaults` 0.1.0 增加配置映射及后台 `InsightIntentExecutor`，把 `VaultRegistry.list()` 投影为知识库 id/name/type/isCurrent 字段。其他六项工具、FunctionComponent 接线、平台调用与 API 24 / XT2 运行仍未验；本次代码只说明本机 SDK 编译目标上的接线实现，不代表设备闭环。平台代码页提供的是 ai_plugin JSON / OpenAPI YAML 声明，不是 App 的完整 ArkTS 业务实现；早期六项草稿配置不等于已经能读写设备笔记。核对来源见 [当日归档](qa/2026-10-26_小艺开放平台文档对照_API24.md)。

2026-10-30 实施更新：本工程 `Index` 已在笔记工作区顶栏接入 `FunctionComponent` 并监听关闭事件刷新文件；`insight_intent.json` 增加 `QueryNotes`、`ReadNote`、`CreateNote`、`AppendNote`、`EditNote`、`UndoLastEdit` / `0.1.0` 后台映射，统一执行器复用 `VaultRegistry`、`FileTree`、`NoteService`、`AgentOperationStorage` 与 `AtomicFile`。源码级工具契约/文本规则测试及 API 26 SDK 目标 HAP 构建通过。平台 Agent 仍是草稿，测试组、平台真实调用、API 24 / XT2 与发布审核尚未验证；SDK 构建不能表述为设备或端到端成功，详见 [v0.6 验收记录](../releases/历史版本归档.md#v06-验收记录)。

### F17 意图配置位置、权限与 `executeMode`（2026-11-02 官方答复 + 本机 SDK 坐实）

- **配置文件位置 ✅**：`entry/src/main/resources/base/profile/insight_intent.json`（经 module.json5 的 profile 引用）；HSP/HAR 可各自声明意图配置。**资源限定词目录不需要冗余** —— 意图配置非本地化资源，本地化文案走意图的 `displayName` 等字段。
- **权限 ✅ 无需任何权限**：端侧意图体系未声明权限要求，非受限权限、无 ACL（硬约束 13 不因意图功能松动）。module.json5 侧除引用 profile 外无额外配置项。
- **`executeMode` 取值 ✅**：`foreground` → `onExecuteInUIAbilityForegroundMode`（startAbility 启动）；`background` → `onExecuteInUIAbilityBackgroundMode`（**Call 调用**启动，不创建 window）。本机声明 `insightIntent.ExecuteMode` = `UI_ABILITY_FOREGROUND(0)` / `UI_ABILITY_BACKGROUND(1)`；随体系 `@since 20` 引入 → **API 24 可用 ✅**。
- ❓ **两处都写以哪处为准「未记载」**（JSON 的 `"executeMode": ["foreground"]` vs 装饰器的 `executeMode: [insightIntent.ExecuteMode.…]`）。→ **工程规则：同一意图只用一种声明方式，保持单一来源。** 本工程现有意图走 JSON + `InsightIntentExecutor` 基类，就不要再加装饰器。
- **超时与延迟回传 ✅**：官方未给回调最长执行时长（❓），但给了出路 —— `insightIntentProvider.sendIntentResult(instanceId: number, result: insightIntent.IntentResult<T>): Promise<void>`，本机版本表 **`since 23` → API 24 可用**，配合 `InsightIntentContext.instanceId` 可在先返回后主动回传结果。**这是长任务在 API 24 上的官方推荐形态，优先于自造「假后台」。**
- ⚠️ **后台态能力边界（全部待真机）**：(a) 不创建 window → 需 UIContext/窗口的 Toast/Dialog 类推断**不可用**，失败只能靠日志与稍后通知；(b) 网络、沙箱读写、Native NAPI 推断**可用**（回调跑在应用进程内），本工程 libgit2 NAPI 属此列；(c)(d)(e) 见 N 组与归档 §4。
- ❌ ~~**仍未问过**：不经小艺、如何用 hdc / DevEco 直接触发一次端侧意图执行并断点观察~~ → **作废（2026-11-02
  用户决定不接入意图框架，理由是该框架不向个人开发者开放）**。本条原本确属本轮提问漏项，但调试路径已无需求，不补问。F10 只记载了端
  A2A 用 DevEco HiLog 看 `onData` 回包，留档备用。
- ❓ **校验 `insight_intent.json` 的工具/规则 ID** 官方答「未检索到」，只能靠编译期 schema 报错自证。

来源：[2026-11-02 六组问答归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md) §三、§四、§2 表。

### F18 自建智能体：个人开发者资格与审核边界（2026-11-02 官方答复）

> ❌ ~~**本节已停止追问（2026-11-02 用户决定）**：意图框架不向个人开发者开放，本项目不接入端侧意图 / 小艺智能体~~ → **已撤销（2026-11-13）**：用户确认小艺已接通（agentId 可解析、对话框正常），并将三项 Wiki 意图登记到 `insight_intent.json`（现共 11 项）。2026-11-14 网页核对：原「曜石笔记」资源已上架且含 8 项旧工具；本轮新建 `SearchNotes` / `ListTree` / `GetLinks` 0.1.0 草稿，尚未升级 / 绑定；Agent「曜石笔记助手」显示「上架审核不通过」，原因未查明。以上项目状态见 [v1.16 验收记录](../releases/v1.16/需求文档.md#5-验收记录)，不改变本节的官方未记载项，也不代表平台调用或 API24 / XT2 闭环通过。

- ✅ **个人账号可创建智能体**：DevEco 侧「生成意图插件和创建小艺智能体」需登录个人账号并完成**实名认证**（可切团队账号）；小艺开放平台的创建流程为登录 → 创建智能体 → 名称/头像/描述/分类/**运行设备**。
- ✅ **真机调试与端插件开发需 HarmonyOS 5.1.0 Release 及以上设备**（与既有 F10 的「API 24 及以上」前置并存，不冲突）。
- ❓ **「是否必须已上架、有无企业资质要求」官方检索不到明文**；「仅发布到我自己的智能体是否免人工审核」**未记载** —— 已记载的只有「审核通过的 Skill 才能被其他用户搜索并使用」，反推仅自己可见可能不走公开审核，属**推断**，端插件本身是否单独审核同样未记载。**不许按免审押宝。**
- ✅ 公开分发/上架升级必须过 Agent 上架审核，未通过则线上保留上一通过版本；⏱ **审核检查项与周期未记载** ❓；华为侧协议保留内容审查权，可要求修改直至终止服务。
- ❓ **AGC 项目 / 小艺智能体 / 端插件三者的绑定字段与配置位置未检索到明文**；可确认的只有「绑定流程可在 DevEco 内发起」。bundleName / appId 一致性、应用未上架能否先绑定并在真机调通 —— 均 ❓，只能实跑一遍创建流程取证。
- 与既有排期的关系：这些官方未记载项不改变 v0.6 / v1.16 的设备验收要求，也**不构成**任何上架承诺；当前平台工具草稿和 Agent 审核状态按 v1.16 验收记录更新。是否可在用户自己的 Agent 内使用、如何绑定资源、运行约束仍须按本节逐项实测。

来源：[2026-11-02 六组问答归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md) §五。

### F19 端插件权限用途描述：写入类工具的平台配置前置（2026-11-15 官方文档 + 真机报错）

- ✅ **官方明文
  **：[端插件权限管控](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/end-plug-in-permissions-0000002437785766) ——
  在智能体或工作流中添加需要配置权限的端插件时，**权限配置页会自动生成对应权限项，但「权限用途描述」为空、须手动填写**
  ；「若没有填写用途描述，无法上架智能体」，填写后可正常上架。工作流中使用需权限插件同样会生成权限项；其他权限经「添加权限」按钮选择并填写用途。手机端使用需要权限的智能体时
  **需要用户授权**。
- ✅ **实测现象（2026-11-15 用户测试）**：让 Agent「新建一篇笔记」返回「执行错误，没有备忘录写入权限的用途描述」。全仓无此字符串，不是
  `InsightIntentExecutorImpl` / `InsightIntentNoteService` 的错误码，也不是 App 侧 `module.json5` 缺 `reason` —— 本工程仅声明
  `INTERNET` 与 `FILE_ACCESS_PERSIST`，**不存在「备忘录写入」这一 HarmonyOS 应用权限**。结论：这是小艺开放平台智能体的配置校验，与
  F17「端侧意图体系无需权限」分属两层，不矛盾。
- ⚠️ **强候选原因**：这很可能就是 v1.16 §5 记录「Agent『曜石笔记助手』上架审核不通过，原因未查明」的驳回原因（社区审核案例亦有「权限用途描述不准确」驳回）。
  **尚未在开放平台复核，不改写历史验收结论**。
- **填写口径**：明确、准确、具体，说清权限用于什么功能；❌「获取权限」「为了提供更好的服务」这类模糊表述会被判不准确。可直接复制的两版文案（本工程
  `CreateNote` / 系统「备忘录-CreateNote」）见 `docs/prompts/小艺_LLM_Wiki_提示词与测试工作流.md` §1「平台侧权限配置」。
- ⚠️ **待核对**：平台把该权限命名为「备忘录写入」，须确认 Agent 绑定的是本工程意图框架端插件还是系统备忘录端插件；若实际走系统备忘录，笔记不会落入本
  App 知识库，T3 的「返回真实路径 / `operationId`」判据不成立。
- **工程边界**：修复动作在开放平台（填用途描述 → 重新提交审核 → 手机端授权），**不改 ArkTS 代码、不新增 `module.json5` 权限**
  （硬约束 13 不变）；完成前写入类用例记「阻塞」，见 `docs/prompts/` T0-4。

**2026-11-15 平台侧答复核对（鸿蒙 AI 问答，页面标注「内容由 AI 生成，仅供参考」）**：与我方判断一致且可执行的部分 ——
报错来自平台端插件权限管控校验，指令**未下发到应用**（因此无授权弹窗、端侧无 `onExecute` 记录）；入口在**智能体编排页 → 权限配置
**模块（只有添加带权限的端插件后才出现，工作流同理，追加权限用「添加权限」按钮）；每个权限项单独填用途描述，填完调试台验证 →
重新提交上架审核 → 手机端授权；驳回意见可在智能体列表「不通过」标签悬浮、或编排页「保存」左侧「版本记录」图标查看。⚠️
答复中「草稿/未上架状态不允许外部正常调用」「鸿蒙 7 智能体权限细粒度开关」「调试态填完即可执行」及错误码 `1000101101` 的具体含义
**未取得官方明文，标待核实**，不写成结论。

### F20 两条意图体系的名称规范差异（2026-11-15 已收敛：端插件路径允许自定义工具名）

> ✅ **当前结论（以此为准）**：Intents Kit《接入方案》的「仅支持预置垂域意图、不允许自定义 `intentName`」**只约束系统推荐场景**
> （小艺建议 / 习惯 / 位置 / 事件推荐 / 技能调用）的意图注册；小艺开放平台**端插件配置式**路径的 `intentName`
> 就是平台插件工具名，由开发者自定义，只需与端侧 `insight_intent.json` 逐字一致。**本工程 11 项自定义名合法，F15 / F17
结论维持不变，`insight_intent.json` 无需改动。** ⚠️ **命名 / 配置合法 ≠ 意图注册可用**；本项目的资质与上架条件边界见
> F21「项目条件边界」。

- ✅ **官方明文（最硬证据）**：F15
  所依据的[插件工具对应在端侧文件配置](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/plugin-to-terminal--configuration-0000002733447010)
  首句即「端插件工具的名称和版本号一定要和 insight_intent.json 文件中的 intentName、intentVersion 匹配」；其示例 5 个
  `intentName` **全是自定义名**（`CallPhone` / `LoadCalendarEventCard` / `Travel` / `SearchWeather` /
  `ServiceExtensionIntent`），`domain` **全部为 `""`**，`executeMode` 同时出现 `foreground` 与 `background`
  。示例本身就是「自定义名 + 空 domain」的官方用法，不存在「必须选预置垂域意图」的要求。
- ✅ **官方明文（字段规范）
  **：[使用配置文件开发意图](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/insight-intent-config-development) ——
  `intentName`「取值为首字母大写、包含字母和数字的字符串」；`intentVersion`「支持用点分隔开的三段数据序列」（`0.1.0` 格式合法）；
  `executeMode` 取值范围 `foreground` / `background`；`domain` 字段不可缺省，但值可为空串（端插件官方示例即 `""`）。
- ✅ **Intents Kit 侧（历史核对留档）**
  ：官方[接入方案](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/intents-habit-rec-access-programme)
  与 [V5 版](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-v5/intents-skill-all-rec-access-programme-V5)
  写「当前仅支持预置垂域意图，不允许自定义」，示例 `PlayMusic` / `ViewTravelGuides` 带 `MusicDomain` / `TravelDomain`
  ，应用上架时校验；该路径的意图能力申请仅面向**企业开发者**，与 F18 历史结论一致。小艺开放平台端插件创建路径已对个人开发者放开，两者不互相约束。
- ⚠️ **命名口径差异（社区结论，非官方明文）**：平台创建工具时提示「仅支持字母、数字、下划线」，端侧 `insight_intent.json` 校验更严，正则
  `^[A-Z][a-zA-Z0-9]+$`（大驼峰、不含下划线）。**平台能建成功的下划线名，端侧会解析失败**；创建平台工具一律用大驼峰。本工程 11
  项已全部符合该正则（核对表见 F21）。
- ⚠️ **仍未闭环**：命名合法 ≠ 端到端已通。v1.16 §5 记「真实平台调用未验证、没有传输或读取真实笔记」，本次「执行错误」发生在平台权限拦截层，
  **至今没有端插件被真正调用过的证据**（端侧无 `onExecute` 日志）。当前动作是补权限用途描述 + 逐项核对两端一致性，见 F19 /
  F21 与 `docs/prompts/` T0-4 / T0-5；不需要改配置或重写工具名。
- **来源分级**：2026-11-15 第二轮鸿蒙 AI 问答答复（页面标注「内容由 AI
  生成，仅供参考」）给出上述路径区分，核心结论已由本节两条官方文档独立印证，可采信；答复中「资源库 → 插件 → 新建插件 / 意图框架
  vs 直接创建」等页面路径**未能抓取正文核实**（两个 `developer.huawei.com/consumer/cn/doc/service/...`
  链接只返回「文档中心」），一律以平台实际页面为准。

### F21 端插件联调执行层前置：两端一致性、注册与签名（2026-11-15）

> 用途：权限用途描述补齐后若仍调不通（`204` / `1000101101` / `VersionNotMatch` / 端侧无日志），按本节顺序排查。*
*代码侧已核对通过，缺口全在平台配置与装机链路。**

**✅ 本地静态核对（2026-11-15 实跑 `insight_intent.json`，11 项全部通过）**

| 字段                  | 端侧实际值                                                                                                                                                          | 判定                                               |
|---------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------------|
| `intentName`        | `ListVaults` / `CreateVault` / `QueryNotes` / `ReadNote` / `CreateNote` / `AppendNote` / `EditNote` / `UndoLastEdit` / `SearchNotes` / `ListTree` / `GetLinks` | 11/11 符合 `^[A-Z][a-zA-Z0-9]+$`，无下划线              |
| `intentVersion`     | 全部 `0.1.0`                                                                                                                                                     | 三段点分，格式合法（关键在平台侧同值）                              |
| `domain`            | 全部 `""`                                                                                                                                                        | 字段存在、值为空串，与官方端插件示例一致                             |
| `uiAbility.ability` | 全部 `EntryAbility`                                                                                                                                              | 与 `module.json5` 一致，且该 ability `exported: true`  |
| `executeMode`       | 全部 `["background"]`                                                                                                                                            | 合法取值；执行器已实现 `onExecuteInUIAbilityBackgroundMode` |
| `srcEntry`          | 全部 `./ets/entryability/InsightIntentExecutorImpl.ets`                                                                                                          | 单一执行器，长度 < 127 字节                                |

**⚠️ 必须去平台逐项核对（本地无法验证，按优先级）**

1. **11 个工具名逐字一致** —— 大小写、数字、无下划线，尤其核对 8 项旧工具是否在平台上用了下划线名。
2. **平台侧 `intentVersion` 是否也是 `0.1.0`** —— v1.16 §5 只记录三项 Wiki 草稿为 0.1.0，**8 项旧工具的平台版本号从未登记
   **，这是最可能有偏差的一项。
3. **平台工具「执行类型」是否为后台执行** —— 端侧全 `background`；v1.16 §5 记三项草稿为「后台执行」，8 项旧工具待核。前台/后台不匹配会收不到回调。
4. `ability` 名称 / `srcEntry` 与平台配置一致；权限配置页自动生成的权限项对应哪个插件（F19）。
5. 三项 Wiki 草稿仍是 0.1.0 草稿未升级绑定、Agent 审核未通过 —— 升级与重新提审前须取得用户确认（v1.16 §3）。

**错误码 / 现象排查（社区强线索，非官方明文）**

| 现象                | 社区给出的根因                                                                                                          | 处置                                                                          |
|-------------------|------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------|
| `204`「未安装或未升级」    | `intentVersion` 两端不一致；或改过 `insight_intent.json` 后覆盖安装留下注册缓存                                                      | 先统一版本号；仍失败再完全卸载 → 重启设备 → 重装 → 手动打开应用一次                                      |
| `VersionNotMatch` | AGC 未上传并解析带 Insight Intent 的包，云端拿不到 `intentVersion`                                                              | ⚠️ 修复需 AGC 发布环境，**本项目当前不具备**，见下方「项目条件边界」                                    |
| `1000101101`      | 「应用未在 Insight Intent 框架完成注册」；**debug 签名直装的 App 不会触发注册**，需 AGC 上架 / 指定设备发布后由系统解析；DevEco 自动签名的 AppId 与 AGC 不一致也会中招 | ⚠️ 修复需首发上架 + 发布证书 + AGC 调测环境，**本项目当前不具备**；不要写成下一步，见下方「项目条件边界」               |
| 执行器收不到回调          | `executeMode` 声明与实现的回调不匹配                                                                                        | 我们只声明 `background`，`onExecuteInUIAbilityBackgroundMode` 已实现；改执行类型时须同步实现对应回调 |

⚠️ 上表四条来自华为开发者论坛 / 社区实践，**不是官方明文**；F19 曾把 `1000101101` 标为「含义未取得官方明文」，此处升级为「社区强线索」但仍需
XT2 实测。本工程日常用 `tools/build.ps1` 构建 **debug HAP** 装真机。`insight_intent.json` / `module.json5` /
执行器路由均已符合官方示例与字段规范，**不改代码、不新增权限**（硬约束 13）。

**项目条件边界（2026-11-15 用户重申：意图框架这条路走不了）**

- ❌ **「去 AGC 上架 / 换 release + 指定设备发布 profile / 让系统解析意图声明」不是本项目的可执行修复路径**。项目主体是*
  *个人开发者**、应用**未上架**、没有发布证书与 AGC 发布环境；v1.17 §3.6 已明确「真实市场更新链路需要已上架应用、发布 / 调测证书及
  AGC 发布环境，用户完成首发上架并提供调测环境后再验」。F18 官方答复亦记：「是否必须已上架、有无企业资质要求**未检索到明文**
  」「未上架能否先绑定并在真机调通**未记载**」—— 也就是说，**AGC 上架究竟是不是意图注册的必需前置，官方没有明文**
  ，社区结论只是强线索。不得把社区结论 + 不具备的环境拼成「下一步」。
- ⚠️ **别把「撤销」当成「打通」**：2026-11-02「意图框架不向个人开发者开放、本项目不接入」的决定已在 **2026-11-13 撤销**
  ，但撤销的只是「不登记平台工具 / 不做端插件增量」—— 依据是用户确认小艺已接通（agentId 可解析、对话框正常），并把三项 Wiki
  意图补登进 `insight_intent.json`。**这不等于 AGC 上架链路、企业资质或意图框架注册已可用。** 至今可确认的只有：对话框能拉起、11
  项意图已登记；**端插件指令是否真正下发到端侧，仍无任何证据**（本次「执行错误」发生在平台拦截层，端侧无 `onExecute` 日志）。
- ✅ **当前唯一低成本、可在本项目条件下做的验证**：在 `InsightIntentExecutorImpl.onExecuteInUIAbilityBackgroundMode`
  入口加日志，用现有 debug HAP 在 XT2 上跑一次工具调用，看回调是否被调用。**无日志 = 指令未到端侧**
  ，与权限用途描述是否填好无关，直接判为注册 / 资质层阻塞并记「阻塞」，由用户决定是否投入首发上架或改走别的方案；**不要继续往
  AGC 方向加排查步骤**。
- **结论**：端插件的**配置规范**（F20：自定义名合法、两端一致）与**运行资格**（本节：注册 / 上架 / 资质）是两件事。前者已核对通过，后者在本项目条件下
  **未打通且无已就绪的修复路径**。命名合法、用途描述补齐都不能推出「端插件能用」。

来源：官方[插件工具对应在端侧文件配置](https://developer.huawei.com/consumer/cn/doc/doccenter-celia/plugin-to-terminal--configuration-0000002733447010)、[使用配置文件开发意图](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/insight-intent-config-development)
；社区[命名规则差异讨论](https://bbs.itying.com/topic/6a40c2018f179d005129e7ff)、[204 / 版本不一致踩坑](https://juejin.cn/post/7678533346700230692)、[debug 签名注册失败 1000101101](https://developer.huawei.com/consumer/cn/forum/topic/0203219456337589188)
；2026-11-15 第二轮鸿蒙 AI 问答答复。


---

## G 组：埋点与事件打点（hiAppEvent / UIObserver）

> 来源：2026-10-17 官方答复，**附了信息来源链接**（比前两批无链接答复可信度高一档）。
> 存档：`qa/2026-10-17_埋点与事件打点.md`。核实深度：**答复口径**，未逐条对照官方文档原文。

### G1 三类埋点都有原生能力，且版本全部可用 ✅

| 类型 | API | 起始版本 | API 24 可用 |
| --- | --- | --- | --- |
| 曝光（组件级） | `onVisibleAreaApproximateChange` | **17+** | ✅ |
| 曝光（全局无侵入） | `FrameNode.setOnVisibleAreaApproximateChange` | **12+** | ✅ |
| 点击 | `UIObserver.on('willClick')`（点击前回调，可拿 `ClickEvent` + `FrameNode`） | **12+** | ✅ |
| 页面切换 | `UIObserver.on('navDestinationSwitch')` | **12+** | ✅ |

**能力分层**：采集 → `hiAppEvent.write` 落盘 → `addWatcher` 订阅 → `onTrigger` 批量 `takeNext()` → 自建 http 上报。
→ **无需引入第三方埋点 SDK。**

### G2 曝光埋点细节 ✅

- `ratios: [0.5]` 的**实际生效阈值区间是 `[0.0, 0.5]`**，回调在比值**跨越**阈值时触发（非每帧）。
- 用 `onVisibleAreaApproximateChange` 而非 `onVisibleAreaChange`：计算频度由 `expectedUpdateInterval` 控制，**列表大量注册时功耗更优** → 文件树场景应当用它。
- ⚠️ **去重必须自己做**，官方示例的 `exposedSet` 是**内存态**，进程重启失效。

### G3 批量取出 ✅ / ⚠️

`triggerCondition: { row, size }` 满足任一即触发；`onTrigger` 里 `holder.takeNext()` 取到 null 为止。
⚠️ `addWatcher` 涉及 I/O，**性能敏感场景放子线程**，且该线程在使用周期内**不能被销毁**；watcher **同名会覆盖前一次订阅**。

### G4 全局无侵入方案 ✅（最匹配我们的文件树）

业务组件只声明 `.id()` 与 `.customProperty()` 标识身份；Ability 层统一用 `UIObserver` + `FrameNode.setOnVisibleAreaApproximateChange` 监听，**业务代码零侵入**。
点击同理：`observer.on('willClick', cb)` **全局注册一次**，回调里读 `FrameNode` 标识。

### G5 明确的能力限制 ⚠️

可见区域计算**不支持**：兄弟组件遮挡、窗口遮挡、组件旋转；只算自身节点相对祖先直至窗口边界的裁切比。
→ 三折叠形态切换瞬间的曝光比值**准确性无保证**，相关埋点只作趋势看。

### G6 另一条路径：华为分析 Analytics Kit ✅

上架华为应用市场后可用，AGC 控制台直接看板，免自建后台。与原生方案可**并用**（hiAppEvent 落盘保不丢 + 云端看板）。
差别：原生方案**数据归你自己**；Analytics Kit 数据在华为侧。

### G7 🔴 本项目红线：笔记内容一律不得进入埋点

**可采集**：行为坐标（目录层级、当前形态、按钮点击、同步成败与耗时）。
**禁止采集**：笔记标题、文件名、路径、正文、字数、标签。

理由：① 这是个人知识库，不是内容社区；② 采集用户内容会显著抬高隐私合规成本与上架审核风险。
→ **埋点字段设计必须先过这条红线再落码。**

### G8 我们补的三条工程约束（官方没提）

1. **曝光去重按「会话内」定义指标** —— 官方 Set 是内存态，重启后同一批笔记会重复计曝光。推荐先把指标定义为"单会话内曝光"，而非跨会话去重。
2. **上报非实时、失败即丢** —— `triggerCondition` 本就是累积触发；**不做重试队列**，避免埋点上报与 git 同步抢带宽、拖累主链路。
3. **埋点不得阻塞主链路** —— 采集与上报全部走旁路，异常吞掉，不许让埋点崩溃影响编辑/同步。

### G9 待核实 ❓（不阻塞）

| 编号 | 问题 |
| --- | --- |
| **G-A** | `hiAppEvent.write` 是否需要权限？落盘是否在应用沙箱内？ |
| **G-B** | `UIObserver.on('willClick')` 只能观察，还是能拦截点击？ |
| **G-C** | `customProperty()` 的值有无类型/长度限制？ |

---

## H 组：应用元信息与版本读取

> 2026-10-17 建立。起因：需要「关于」页显示版本号，**运行时怎么读 `versionName` 尚未核实**。

### H1 版本号的单一真源是 `AppScope/app.json5` ✅

```
AppScope/app.json5 → app.versionCode / app.versionName
```

`versionName` 跟随**对外版本**（真源 `changelog.json` 的 `version` 字段，当前 `1.8.0`），
**不与内部版本目录对应**（`docs/releases/vX.Y` 是迭代编号，2026-11-09 纠正，见 `docs/releases/README.md` R1）；
`versionCode` 单调递增（当前 `1000005`）。
**发布时必须同步核对**，否则关于页版本号与更新日志过滤（v1.32 32.9 按 `versionName` 过滤）会误判
——`versionName` 滞后会让「更新日志」被过滤成空、只剩「当前版本的更新说明将在发布后显示。」空态（已实测踩到）。

### H2 运行时读取版本号 ✅ 已核实（实现见 `SettingsView.ets`）

候选路径（**已用第一条，落码于 2026-10-18 设置与关于页**）：

| 候选 | 说明 | 状态 |
| --- | --- | --- |
| `bundleManager.getBundleInfoForSelfSync(bundleFlags: number): BundleInfo` → `BundleInfo.versionName` / `versionCode` / `name` | 读自身包信息，**API 24 可用、读自身包无需额外权限** | ✅ 已用（`GET_BUNDLE_INFO_WITH_APPLICATION`） |
| 资源文件 `$r('app.string.xxx')` 手写版本字符串 | 简单但**必然与 app.json5 漂移** | ❌ 不推荐 |
| 构建期注入常量 | 需改构建脚本 | ❓ 待评估 |

> **硬规则**：版本号**只能从包信息读出**或**构建期注入**，**禁止在源码里手写版本字符串**——手写必然与 `app.json5` 不一致，且每次发版都要记得改。
>
> ⚠️ 实测要点：`BundleInfo` 自身就带 `versionName` / `versionCode` / `name`（不必走 `appInfo` 子对象）；
> 该同步接口读**自身**包信息不需要 `ohos.permission.GET_BUNDLE_INFO` 等权限；整段包在 `try/catch` 内，读不到时不崩、显示占位。

### H3 待核实清单

| 编号 | 问题 | 状态 |
| --- | --- | --- |
| **H-1** | API 24 下运行时读取自身 `versionName` 的**确切接口与所需 flag**？读自身包信息是否需要权限？ | ✅ 已核实：`getBundleInfoForSelfSync` + `GET_BUNDLE_INFO_WITH_APPLICATION`，无权限 |
| **H-2** | `bundleManager` 的同步版本（如 `getBundleInfoForSelfSync`）在 API 24 是否可用？ | ✅ 已核实：可用 |

---

## I 组：视觉与设计系统（UI Design Kit / Symbol / 字体）

> 2026-10-17 建立。起因：用户要求设计稿按华为设计资源修，引出的**落码侧待核实项**。
> ~~⚠️ 本组全部未核实，未核实项不进关键路径，先用兜底方案。~~ → 已于 2026-10-18 核实，当前结论见 **J 组**；以下保留最初的问题清单，不再作为待问项。

### I1 三个待核实项 ❓（对应需求池 J 节）

| 编号 | 问题 | 兜底方案 |
| --- | --- | --- |
| **J-1** | **UI Design Kit（`Hds*` 组件）能否直接引入？** 引入方式、最低版本、是否需额外依赖 | ⚠️ 旧结论「不存在」已作废（2026-11-19 SDK 升到 API26 后组件存在且编译通过，见 J 组）；**当前仍自绘**同观感列表项（风格原因，非组件缺失） |
| **J-2** | **HarmonyOS Symbol 在 ArkTS 中的引用方式**：`SymbolGlyph($r('sys.symbol.xxx'))` 的资源 id 从哪里查？自定义 SVG 是否要转资源？ | 自绘 SVG / Path 图标，风格统一（24 viewBox 描边、圆头圆角） |
| **J-3** | **HarmonyOS Sans 是否需显式指定**：ArkUI 的 `fontFamily` 默认值是什么？要显式写 `'HarmonyOS Sans'` 吗？ | 不指定（用系统默认），但**字号/字重阶梯照 token 走** |

### I2 已确定的部分 ✅（不依赖上面三项）

- **token 化本身没有技术风险**：`app.color.*` / `app.float.*` 资源或常量模块，纯工程约定。
- **深色模式**：ArkUI 有系统级深色资源目录（`resources/dark/`），
  但**在 J-1～J-3 核实前**，本版本只保证「另有一套 token」，不承诺手动切换开关（需求池 J 节已标后置）。
- **token 真源**：`docs/prototype/v2/index.html` 的 `:root` 与 `[data-theme="dark"]` 段。
  ArkTS 侧改值时**两边同步**。

### I3 系统返回键 / 侧滑返回的拦截 —— **I-1 ✅ 已核实（2026-10-17）**

> 起因：2026-10-17 用户指出「库管理、配置页没有返回按钮」。查代码发现**视图切换是条件渲染（`if (this.showVaultManager)`），不是 Navigation 路由**，
> 所以系统返回手势不会"回上一页"，而是**直接退出应用**。

| 编号 | 问题 | 兜底 |
| --- | --- | --- |
| **I-1** ✅ **已核实：可用。** 见下方 I3.1 |
| **I-2** ❓ **不再需要。** 条件渲染 + `onBackPress` 已能覆盖当前全部次级页面，**不重构 Navigation**；后续若出现真正的层级导航（如设置 → 子设置）再评估 |

> 结论仍成立：**任何次级页面（库管理 / 导入 / 设置）必须有可见的顶栏返回箭头**——这是 UI 层的硬要求，
> 不依赖系统返回可否拦截。系统返回拦截现在是**已实现的增强项**，不再是"能拦就拦"。

### I3.1 `onBackPress` 核实结论 ✅（双证据）

**证据一：本地 SDK 实证**（`sdk/default/hms/ets/api/device-define/api-version/ArkUI.json`）

```
apiText:     onBackPress?(): boolean
kit:         ArkUI          isSystemApi: false
syscap:      SystemCapability.ArkUI.ArkUI.Full
since:       4（OpenHarmony）；phone/tablet 12、2in1 13
```

**证据二：官方文档原文**（自定义组件的生命周期）

> `onBackPress?(): void | boolean`
> 当用户点击返回按钮时触发，**仅 `@Entry` 装饰的自定义组件生效**。
> 返回 `true` 表示页面自己处理返回逻辑，不进行页面路由；
> 返回 `false` 表示使用默认的路由返回逻辑，**不设置返回值按照 false 处理**。

**落地结论**：条件渲染视图（非路由）下，`@Entry` 页面的 `onBackPress()` 返回 `true` 即可拦截退出 ——
**不需要为了系统返回而改用 Navigation**。v0.1 需求 2.7 已按此实现（库管理视图返 `true` 回笔记视图，笔记视图返 `false`）。

### ✅ 侧滑返回也会触发 `onBackPress` —— 真机实测（2026-10-17，Mate XT2）

官方只写了「用户**点击返回按钮**时触发」，**侧滑手势是否同样触发**没明说，
第三方文章的说法不足为据，所以一直是 ❓。真机结论：

| 触发方式 | 结果 | 判定 |
| --- | --- | --- |
| 顶栏 `‹` | 回到笔记视图 | ✅ |
| 系统返回键 | 回到笔记视图，**不退出应用** | ✅ |
| **屏幕边缘侧滑** | 回到笔记视图，**不退出应用** | ✅ **官方未记载，本次实测确认** |

→ **`onBackPress()` 同时覆盖返回键与侧滑手势**，条件渲染视图不需要为侧滑另写兜底。
→ 需求 2.7 真机验收通过，该❓销账。

⚠️ 未测的边界（不阻塞 v0.1）：sm 态抽屉打开时按返回键是否只关抽屉（2.7b 的分档逻辑）、
库管理页顶栏是否只有一个标题。见 `docs/releases/历史版本归档.md#v01-真机验证清单` §B 的 B4/B6。

> 🔴 **红线**：禁止凭记忆编 `Hds*` 组件名或 `sys.symbol.*` 资源 id。
> 查不到就在需求文档的验收记录里写明「未核实，用兜底」。

### I4 签名配置注入：`config.ohos.overrides.signingConfig` ✅ 已核实并落地（2026-10-17）

**结论**：工程级 `hvigorfile.ts` 可用 `config.ohos.overrides.signingConfig` 覆盖
`build-profile.json5` 的签名配置 → **后者永久保持 `"signingConfigs": []`**，凭据只留本地。
这解决了「build-profile.json5 必须入库、但 DevEco 自动签名会往里写密码明文」的死结
（该文件不能 ignore：移除后 hvigor 直接报 `00304035 Not Found`，实测）。

**SDK 证据**（`C:\Program Files\Huawei\DevEco Studio\tools\hvigor\hvigor-ohos-plugin`）：

| 文件 | 内容 |
| --- | --- |
| `src/options/build/app-ohos-config.d.ts` | `AppOhosConfig = { overrides?: Overrides }`，`Overrides = { appOpt?, signingConfig?: SigningConfigBuildOpt }` |
| `src/tasks/sign/sign-util.d.ts` | `mergeSigningConfig(signingConfig, signingConfigFromHvigorfile)` → **overrides 优先级更高** |
| `src/options/build/project-build-profile.d.ts` | `MaterialBuildOpt` 七字段（全必填）：`storeFile` `storePassword` `keyAlias` `keyPassword` `signAlg` `profile` `certpath` |

⚠️ **运行时 schema 比 `.d.ts` 更严**（实测 `ERROR 00303038 Schema validate failed`）：
`.d.ts` 里 `SigningConfigBuildOpt extends RequiredNamed`（含 `name: string`），
但**写 `name` 会直接构建失败**——schema 只允许 `material` 与 `type` 两个字段：

```
instancePath '/overrides/signingConfig', keyword 'enum',
  params: { allowedValues: [ 'material', 'type' ] }
instancePath '/overrides/signingConfig', keyword 'propertyNames',
  params: { propertyName: 'name' } → 'property name must be valid'
```

→ **类型定义与运行时校验冲突时，以运行时为准**（又一个「别只信 d.ts」的实证）。
→ 工程级用 `appTasks`（不是 `hapTasks`，那是模块级）。

**落地方式**：根 `hvigorfile.ts` 读 `.local/local-signing.json`（已 gitignore），
有则注入、无则不签名（构建照样成功，产物 `-unsigned.hap`）。
实测：`BUILD SUCCESSFUL` + `entry-default-signed.hap`，`build-profile.json5` 保持 `[]`。
凭据抽取走 `.\tools\signing.ps1 -Import`。

### I5 `CustomDialogControllerOptions.onWillDismiss` ✅ SDK 声明可用于 API 24；运行时待验

本机 DevEco API 26 SDK 的
`ets/component/custom_dialog_controller.d.ts` 声明 `onWillDismiss?: Callback<DismissDialogAction>`
与 `DismissDialogAction.dismiss` 均为 `@since 12`。回调注册后，遮罩、系统返回、Esc 和侧滑不会直接关闭弹窗；
调用 `action.dismiss()` 才执行关闭。API 24 高于声明起始版本，故 v1.27 可用该回调在同步期间阻止交互式关闭。
此结论仅来自 SDK 声明；API24 / XT2 的实际关闭行为仍需设备验收。

---

## J 组：视觉基线的三个待核实项（J-1 / J-2 / J-3）—— ✅ 全部核实完毕（2026-10-18；J-1 于 2026-11-19、J-2 于 2026-11-22 重新评估并更新）

> 来源：需求池 J 节 → v0.2 §3.5。铁律：**查不到就用兜底，禁止凭记忆编 `Hds*` 或 `sys.symbol.*`**。

### J-1 `Hds*` 组件能否直接引？ ⚠️ **旧结论「不存在」已作废：SDK 升级后存在且可编译；当前仍自绘（风格原因）**

> **2026-11-19 重新评估**：本机 SDK 已从「API 24」升到 **HarmonyOS 26.0.0（API 26，26.0.0.105）**，
> 旧的「0 命中」结论基于旧 SDK + 只搜了 `openharmony/ets/`；Hds 组件实际在 **HMS 侧 `hms/ets/`**，
> 当时的搜法也漏了目录。旧结论据此作废，新证据如下。

**SDK 声明核对（2026-11-19）**：
- `hms/ets/kits/@kit.UIDesignKit.d.ts` 存在，导出 `HdsListItem` / `HdsSnackBar` / `HdsNavigation` / `HdsSideBar` / `HdsActionBar` / `HdsTabs` 等全套组件；
- `hms/ets/build-tools/ets-loader/kit_configs/@kit.UIDesignKit.json` 有逐符号映射；kit 头标注 `@since 5.0.0(12)`；
- 组件级 `@since` 多为 `6.0.0(20)` / `6.1.0(23)`（≤ 当前 `compatibleSdkVersion 6.1.1(24)`，API24 设备可用），**少数成员标 `26.0.0`（API24 不可用，用到需查声明）**；
- 是 SDK **内置 kit**，`import from '@kit.UIDesignKit'` 即可，**不需要 ohpm install、不需额外权限**。

**真实编译验证（2026-11-19，挂到入口 import 的临时探针，验后已删）**：
- 反证：import 不存在的 `HdsListItem_FAKE_DOES_NOT_EXIST` → `Module '"@kit.UIDesignKit"' has no exported member` ❌（证明编译链路确实在逐成员校验）；
- 正证：import 真实 `HdsListItem` / `HdsSnackBar` / `HdsNavigation` → 无解析错误，`BUILD SUCCESSFUL`（仅一条探针 `void` 表达式的无害 WARN）。
- 结论：**当前 SDK 下 `@kit.UIDesignKit` 的 Hds 组件可正常 import 并编译通过**（`targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.1.1(24)`）。

**当前决定（不变）**：仍按自绘同观感列表项（主文本 16fp / 副文本 12fp / 行高 56vp / 选中主色实底）。
理由不再是「组件不存在」，而是：① 硬约束 17 视觉只认 v2 原型 token，Hds 是系统观感，直接引入会跟自绘 token 体系混成两套；
② 不为一个列表项引整套 Design Kit（v0.2 §4「明确不做」仍成立）。
**如将来决定引入**：需整体替换、与 token 体系对齐，并逐个核对组件 `@since` 与 API24 下限。

### J-2 `SymbolGlyph` + `sys.symbol.*` 能否覆盖图标清单？ ✅ **全量名单已找到（2026-11-22），旧结论「名单查不全」作废；当前仍自绘，待整包迁移**

> **2026-11-22 重新核实**：`sys.symbol.*` 的**全量名单就在 SDK 本地**，旧的「只有 d.ts 注释里 3 个」
> 结论是当时搜法漏了文件，据此作废。新证据如下。

**名单位置（2026-11-22 实测，SDK 26.0.0.105）**：
- `<SDK>\default\openharmony\ets\build-tools\ets-loader\sysResource.js` —— `module.exports.sys`
  下的 `symbol:` 段即 `$r('sys.symbol.*')` 的全量映射（本机该段 3372–7415 行，共 **4042 个 id**，
  键名即资源名、值是数值 id）。`hms\ets\sysResource.js` **没有** symbol 段（只有 string/media/color/float）。
- 同一份名单另见 `<SDK>\default\openharmony\toolchains\id_defined.json`（**2026-11-15 复核时即已发现**，
  当时结论记在 `Icons.ets` 头注释而**漏记进本条**，本次补记）；官方图标库
  `developer.huawei.com/consumer/cn/design/harmonyos-symbol` 可按名检索（579 个）。
- 这两份文件是 ets-loader 的**编译期 id 映射**：`$r('sys.symbol.名字')` 按键名解析成数值 id，
  所以「名字必须在名单里」是硬校验，名单外必挂。

⚠️ **真机渲染风险（2026-11-15 记录，未消除）**：名单内 ≠ 设备能渲染。
社区实测 **API 24 上部分名称编译通过却不渲染**（当时仅 `arrow_clockwise` 等 8 个确认可用）；
symbol 字形由**设备系统字体**提供，HAP 未上架、真机 symbol 字体版本不可控。
**迁移到 SymbolGlyph 的每个图标都必须在 XT2 真机逐个目检渲染**（真机验收归用户，见
releases/README 2026-11-01/11-18 口径）；渲染缺失的图标按验收记录回退自绘或换 id。

**pin / unpin 相关已核实 id**（当前自绘图标丑的直接解法，值见 sysResource.js）：
`sys.symbol.pin`（125831547）/ `sys.symbol.pin_fill`（125831548）/ `sys.symbol.pin_slash`（125831549）/
`sys.symbol.pin_fill_1`（125833456）/ `sys.symbol.pin_vertical_fill`（125831437）/
`sys.symbol.mappin_and_rectangle`（125832204，地图钉勿混用）。
注意 `pin_dot` 是 **media** 段不是 symbol（sysResource.js 3334 行），别引错。

**覆盖面抽查**：项目现有图标词汇（chevron / folder / doc / trash / star / star_slash / settings /
gearshape / search / plus / more / share / sync=arrow_2_circlepath / edit=square_and_pencil /
image / keyboard / medal / flame / bold / italic / underline / strikethrough / textformat …）
**全部在名单内**，整包迁移可行。

**结论**：
- `SymbolGlyph` 组件存在（API 11+），用法 `SymbolGlyph($r('sys.symbol.pin')).fontSize(size).fontColor([颜色])`。
- **当前实现仍是自绘**（`entry/src/main/ets/common/Icons.ets`：24 viewBox 描边、`strokeWidth 2`、圆头圆角）。
  只把 pin/unpin 单独换成 SymbolGlyph 会与自绘**混成两套风格**（4.7 明确禁止混用）。
- → **待办**：立版本**整包迁移** `Icon()` → `SymbolGlyph`（对应需求池 J 节「图标换 HarmonyOS Symbol」），
  迁移时逐个核对名单 + XT2 真机渲染验收 + 深浅色 token 走 `fontColor`。

> ⚠️ 自绘踩坑记录（两次，都已修）：
> ① `Shape().viewPort()` **不缩放子 Path** —— 图标被渲染成几个像素的点；
> ② `Path.commands` 的坐标单位是 **px**，而 `.width(size)` 是 **vp** ——
>    直接按 24→size 缩放只能占容器 35%（460dpi 上看起来还是个点），
>    系数必须是 `vp2px(size) / 24`。
> ③ 路径**只用直线命令**（M/L/H/V/Z）：弧线命令 `a/A` 里的 flag 是 0/1，
>    整体乘缩放系数会破坏语义，所以约定新增图标不许用弧线。

### J-3 要不要显式 `fontFamily: 'HarmonyOS Sans'`？ ❌ **不需要**

- SDK 自带 `HarmonyOS_Sans.ttf` / `HarmonyOS_Sans_Condensed.ttf`（`previewer/common/bin/fonts/`）；
- HarmonyOS 系统的**默认字体就是 HarmonyOS Sans**，ArkUI 不设 `fontFamily` 即等于它。

**结论**：**不写** `fontFamily`。显式写死反而会在多语言/系统换字体时变成硬编码负担。
（若日后要区分 Condensed 做数字排版，再按需显式指定。）

---

## K 组：zip 导出（打包 + FilePicker）

> 2026-10-17 建立。⚠️ **Q2 已决定后置（2026-10-17 用户决定）**：MVP 未在真机跑通、无用户、无笔记存量，
> 导出无对象。**本组当前不进任何版本**，仅作为将来开工时的预先登记。
> 触发条件见 `open_questions.md` Q2（真机上有真实存量 / 换机 / 有第二个用户 / 系统备份确认不可用）。
> 本组**全部未核实**，按铁律 5：未核实项不进关键路径。

### K1 两个待核实项 ❓

| 编号 | 问题 | 兜底方案 |
| --- | --- | --- |
| **K-1** | **打包能力**：API 24 下 ArkTS 侧有没有现成的压缩 API（`@kit.PerformanceAnalysisKit` 的 zlib？`fileIo`？还是完全没有）？如果没有，是否要在 Web 侧用 JSZip 打包再回传 | 兜底：Web 侧 JSZip（与编辑器同一条 Web 链路），或先导出到应用沙箱 `Download` 目录再由用户取 |
| **K-2** | **保存位置**：`picker.DocumentViewPicker` 的保存模式在 API 24 的准确用法？是否需要权限？能否拿到用户选择的目录 uri 再写入 | 兜底：写到应用沙箱 Download 目录（用户可在「文件管理 > 我的手机 > 应用」里找），**体验降级但不阻塞** |

### K2 已确定的部分 ✅

- **系统备份不能当唯一保命通道**：官方明确 **PC/2in1 不支持备份恢复、Tablet 开自由多窗后也不生效**，
  而 `deviceTypes` 含 `2in1`；且沙箱目录在系统文件管理器里**不可见**。所以导出是**唯一**保命通道。
- **导出范围 = 整库**（`vaults/<id>/`），导出后目录结构与库内一致（不做筛选、不做格式转换）。
- **入口放在「设置与关于」页**，不在文件树上加入口（原型已留占位）。

> 🔴 **红线**：禁止凭记忆编压缩 API 名或 `picker.*` 的用法。查不到就在报告里列出并用兜底。

---

## L 组：弹层、命中与 JS 桥接的坑（2026-10-18 实测，侧栏下拉菜单 + 文件树 + M0.5 spike）

> 全部是**模拟器实测复现 + 修复验证**过的，不是纸面结论。踩坑位置：`VaultSidebar` 库切换下拉菜单、`FileTreeView` 行点击、`EditorWebView` + `web/mdeditor` 桥接。

### L-1 下拉菜单被文件树盖住 → 必须用 `bindPopup`，不能自己摆溢出节点 ❓→✅

**现象**：库切换菜单能弹出来，但下半部分被左边的文件树盖住，点不动。

**根因**：菜单原来是「Stack 内一个 `offset({ y: ... })` 溢出的普通 `Column`」。它是**页面内普通子节点**，
而侧栏里文件树在它之后声明 —— **ArkUI 同级组件后声明的绘制在上层**，于是菜单被树盖住
（`Stack` 默认不裁剪溢出内容，所以能看见、但点不到）。

**修法**：改用官方弹层 `bindPopup(show, CustomPopupOptions)`，弹层挂在**窗口覆盖层**上，
层级高于页面内一切组件，天然不可能被遮挡：

```typescript
.bindPopup(this.menuOpen, {
  builder: this.VaultMenu(),          // @Builder 里放完全自定义的 token 化内容
  placement: Placement.BottomLeft,
  offset: { x: 0, y: Space.s2 },
  mask: false,                        // 轻量下拉不需要半透明遮罩
  autoCancel: true,                   // 点外面自动收起
  popupColor: Color.Transparent,      // 底色由内容 Column 自己给（走 token）
  onWillDismiss: (action: DismissPopupAction): void => {
    action.dismiss();                 // ⚠️ 不调 dismiss() 菜单不会真消失
    this.menuOpen = false;            // 同步 chevron 图标状态
  }
})
```

**实测结论（2026-10-18 三屏态）**：
- 弹层在控件树里排在页面内容**之后**（独立节点，不嵌在侧栏 Column 里）→ 层级正确；
- 点菜单项命中并跳转库管理页 ✅；点外面自动收起 ✅；再点一次切换器收起 ✅（**无双重 toggle**，
  outside touch 被弹层消费、不会透传到底层组件的 `onClick`）；
- ~~内容宽 240vp = `Size.sidebarW`、行高 48vp = `Size.touch`，与原型 vault-menu 一致~~（2026-10-21 修订：原型 `.vault-menu` 是 `left:0; right:0` 于切换卡片 —— **与卡片同宽**而非固定 240；现由卡片 `onAreaChange` 实测宽回填 `@State menuW`。行高 48 = `Size.touch` 不变）。

> 同类需求（任何「浮在页面内容之上」的东���）一律走弹层：`bindPopup` / `bindMenu` / `bindContextMenu` / `openMenu`。
> **不要**再用「绝对定位 + offset 溢出」手搓浮层 —— z-order 取决于声明顺序，是个定时炸弹。

### L-2 行内子控件吃掉点击 → `hitTestBehavior(HitTestMode.None)` ❓→✅

**现象**：文件树里**目录行**点得了（折叠/展开正常），**文件行**点文件名没反应，点行的空白处才生效。

**根因**：行内子控件（文件名 `Text`、图标、缩进格）各自是命中目标，会**吃掉**点击，
`onClick` 挂在外层 `Row` 上反而不触发。目录行早期测试点到了箭头图标附近，看起来像好的，误判过一轮。

**修法**：把行内不参与命中的子节点（缩进格 + 内容 `Row`）统一设
`.hitTestBehavior(HitTestMode.None)`，让整行点击冒泡到外层 `Row` 的 `onClick`。

> 判别实验（值得复用的思路）：同一行点上半部/下半部、点最左侧空白 —— 都用同一套坐标注入，
> 只有「文件行文本区」失败，才定位到是子控件吃点击，而不是注入失效或应用崩溃。

### L-3 `versionCode` 必须单调递增 ⚠️

把 versionCode 从 1000000（v0.1）改成 2000（v0.2）→ 装机报
`install version downgrade code:9568263`，**已装旧包的设备/模拟器一律装不上**。
`versionCode` 是装机唯一判定依据，语义版本放 `versionName`。
本项目口径：v0.1 = 1000000，v0.2 = **1000001**（只递增）。

### L-4 JS 调 ArkTS 桥接（`registerJavaScriptProxy`）两个坑 ❓→✅

> 2026-10-18 排查 M0.5 spike「ready 事件不过桥」定位，模拟器实测修复验证。
> 踩坑位置：`EditorWebView.ets` + `web/mdeditor/src/index.ts`。

**坑 1（真正的根因）：桥接方法必须挂在注入对象上直接调用，不能 detach。**

```typescript
// ❌ 抛 "Javascript bridge method can't be invoked on a non-injected object"
const fn = window.__arkts?.postMessage
fn(JSON.stringify(msg))
// ✅ 直接挂在对象上调
window.__arkts.postMessage(JSON.stringify(msg))
```

Chromium 桥接方法（与 Android `@JavascriptInterface` 同款机制，crbug 514628）依赖**接收者 `this`**
做注入校验：方法一旦从对象上取下来再调，`this` 丢失，一律判「非注入对象」。
**误判警示**：此时 `typeof window.__arkts.postMessage === 'function'` 仍然是 true ——
曾据此误判成「对象只是个未注入的壳」，白排查一轮。typeof 正常但调用报 non-injected，
第一反应应该是查调用方式（detach / this），不是查注册。

**坑 2（注册时机）：在 `onControllerAttached` 里注册，不要等 `onPageEnd`。**

- `onControllerAttached`（SDK `component/web.d.ts:7214`，**@since 10**）是官方生命周期文档
  建议的注入时机：controller 绑定后、页面加载前 → 代理随本次页面加载一起注入，
  **无需 `refresh()`、页面只加载一次**，页面脚本首轮执行就能看到对象（实测 `try=0 arkts=yes`）。
- `onPageEnd` 里注册：SDK 原话 *"Registed objects will not appear in JavaScript until the page
  is next (re)load."* —— 必须再 `refresh()`，页面加载两遍。
- `onPageBegin` 注册已属太晚（页面已开始加载）。

**`WebviewController.registerJavaScriptProxy` 正确签名**（位置参数版，API 9+；options 对象版属于
已 deprecated 的 `WebController`，混用直接编译错）：

```typescript
registerJavaScriptProxy(jsObject: object, name: string, methodList: Array<string>,
                        asyncMethodList?: Array<string>, permission?: string): void
```

- `methodList` 同步方法（可拿返回值）；`asyncMethodList` 异步方法（不阻塞 JS 线程、无返回值）；
  同一方法只注册到一个列表，重复注册默认按异步。
- `permission` 默认空串 = 不做 URL 白名单校验；rawfile 页面生产环境建议显式配
  `{"scheme":"resource","host":"rawfile","port":"","path":""}`。
- 注册后必须 `refresh()` 才生效**仅对「注册时页面已加载」成立**；`onControllerAttached` 时机不需要。

**实测通过（2026-10-18 三屏态）**：`onControllerAttached` 注册 → 页面单次加载 →
`announceReady try=0 arkts=yes` → `ready sent to ArkTS at try=0` → ArkTS 侧
`Web 编辑器页面就绪，桥接已建立`。JS→ArkTS 方向自此跑通（此前 gitbridge 只验证过 ArkTS→JS）。

### L-5 `width('100%')` 配水平 margin = 溢出父级 ❓→✅

> 2026-10-18 用户报告「vault-switch 卡片超出侧栏宽度」，模拟器 UI 树实测定位 + 修复验证。
> 踩坑位置：`VaultSidebar.ets` 头部库切换卡片。

```typescript
// ❌ 卡片占宽 = 侧栏宽 + 2×margin，右缘越过栏间分隔线伸进编辑区
.width('100%').margin({ left: Space.s2, right: Space.s2 })
// ✅ inset 放外包层 padding（盒内，不溢出）；卡片自身只留垂直 margin
Column() { Row(...).width('100%')... }.padding({ left: Space.s2, right: Space.s2 })
```

ArkUI 的百分比取**父级内容盒的 100%**，margin 加在盒外 —— 与 CSS `content-box` 同款行为，
但 ArkUI 没有 `box-sizing` 和 `width:auto` 收缩兜底（块级子元素不设宽度才是撑满-减去margin）。
**判别特征**：控件右缘越过父容器边界 / 压到相邻栏的分隔线。
原型 `.vault-switch` 用 CSS `margin` + `width:auto` 不溢出，照抄进 ArkUI 必须换成外包层 padding。

**实测通过（2026-10-18 三屏态，UI 树读数）**：侧栏 0–1061px（369vp），卡片
`left:23, width:1013`（右缘 1036px = 360vp）✅ 不再越界；修前右缘 ≈1084px、探出 8vp。
已全库扫同类反模式（`width('100%')` + 水平 margin），仅此一处。

### L-6 Web 内 CodeMirror：`setState` 重建会剥掉后挂的 listener；双 ready 会重建 view ❓→✅

> 2026-10-18 排查「编辑器 change 事件绝迹 → 自动保存/预览联动全死」。模拟器日志定位 + 修复验证。
> 踩坑位置：`web/mdeditor/src/index.ts` + `EditorWebView.ets`。

**现象**：编辑器加载后 `updateListener`（CodeMirror `EditorView.updateListener`）从不触发，
防抖自动保存、预览联动全部失效；但 `getContent`/`setContent` 桥接正常。

**根因（两层叠加）**：
1. **双 ready**：web 侧 `announceReady` 发一次 `ready`，ArkTS `onPageEnd` → `onArktsReady` 又发一次
   （启动日志实证：37.267 与 37.470 两次「页面就绪」）。第二次 ready 走 `impl 已建 → setTheme` 分支。
2. **setTheme 丢 listener**：`view.setState(EditorState.create({ extensions: extensionsFor(theme) }))`
   —— 若 `updateListener` 是建 view 后才 concat 进 extensions 的（或在 `extensionsFor` 之外），
   重建 state 时就**永久丢失**。change 事件从此绝迹。

**修法（两层都要）**：
- `updateListener` 挪进 `extensionsFor()` 内部 —— **任何 state 重建路径都自动带上**；
- ArkTS 侧 ready 去重：`this.impl` 已存在则忽略第二次 ready（不重建 impl、不重发 onReady）。
  重建会丢 in-flight `getContent` waiter；重发 onReady 会触发 loadFile 重读文件冲掉未保存改动。

**判别特征**：桥接命令（runJavaScript 方向）正常但事件（postMessage 方向）不来，
第一反应查「listener 被谁剥了」，而不是查注册时机。

### L-7 `@Builder` 按值传参不随状态刷新 —— 要刷新用 `$$` + 命名 interface ❓→✅

> 2026-10-18 修复「PaneHead 标题永远停在『源模式』」。踩坑位置：`Index.ets` 三栏 PaneHead。

```typescript
// ❌ 按值传参：调用时求值快照，this.mode 变了标题不动
this.PaneHead('源模式')
// ✅ 按引用传参：$$ 指向命名 interface 字段，状态变化自动重渲染
interface PaneHeadParam { title: string }
this.PaneHead({ title: ... })   // @Builder PaneHead($$: PaneHeadParam)
```

⚠️ `$$: { title: string }` 内联对象类型违反 `arkts-no-obj-literals-as-types`，**必须命名 interface**。
**判别特征**：组件首帧渲染正确、状态变化后纹丝不动 → 查 `@Builder` 参数是不是按值快照。

**2026-11-15 再犯（文件树笔记图标停在旧笔记，用户报障）**：树行 `Icon(color)` 按值传参，
切换笔记后蓝色笔记图标不动、蓝框正常——行背景 / 标题色是直接属性绑定走局部更新，
@Builder 实参是调用时快照。且切换笔记不触发树 reload，`|s/|u` 键值后缀也不会被重算，帮不上忙。
修法：`Icons.ets` 导出 `iconCommands()`，`FileTreeView` 树行图标内联 `Path`，
`.stroke()` 直接绑 `currentFilePath`。

**2026-12-07 第三次踩中（v2.30，知识图谱三个显示选项开关状态不刷新，用户报障「点了没反应」）**：
`KnowledgeGraphPage.OptionRow(label, key, on: boolean)` 把布尔 `on` 按值传入 @Builder，
真机 `uitest dumpLayout` 取证——点击后功能全部生效（星图外观根容器背景 `#FFE9EDF2 → #FF070A18`
立即变化），但 builder 内 `Text(on?'开':'关')` 与 `uiChipBg(on)` 冻结在首帧，连续 4 次采样
跨 2.8 秒不变；同面板 DepthChip/LegendChip 因 builder 体内直读 `this.depth`/`this.hiddenFolders`
而正常，反证根因。判别要点：**直接绑 `this.xxx` 的属性照常刷新，只有吃按值实参的控件纹丝不动**。
修法（不造 `$$` interface 的更简方案）：删掉按值形参，builder 内加 `optionStateOf(key)` 按 key
直读组件自身 `@State`（showOrphans/allLabels/cosmos），并把「开/关」文字换成
`Toggle({ type: ToggleType.Switch, isOn: this.optionStateOf(key) })`、点击统一走 Toggle.onChange
（Row 不挂 onClick，避免双触发）。教训：组件自身 `@State` 优先「builder 体内直读」，
`$$`+命名 interface 更适合状态在外部对象、需要按引用透传的场景。

### L-8 模拟器环境限制清单（2026-10-18 定案）⚠️

模拟器（API 24 x86）上一批接口/能力**确定性不可用**，别再在模拟器上验证这些项：

| 项 | 表现 | 结论 |
| --- | --- | --- |
| IME × Web contenteditable | attach 失败 `errcode=80`，重启不恢复 | 真机才可验（M0.5 头号项） |
| `uitest uiInput inputText` | 报成功但无 text 事件进 Web | 依赖 IME，同上废 |
| `uinput -K -t '文本'` | 产生 kChar 事件但无 text payload，不插入 | 只能发键码，不能发文本 |
| ArkWeb 异步渲染 | 编辑区像素 100% 纯白（连行号槽都没有），JS/桥接正常 | 模拟器白屏是常态；`renderMode: RenderMode.SYNC_RENDER`（since 12）已加，模拟器死亡未验完，**真机复验** |
| 视觉验证 | 截图纯白但视觉模型会「看出」caret/文本 | **幻觉**：关键结论必须像素检测/日志佐证 |

注入替代通道：**临时调试钩子**（隐形 `Text` + `LongPressGesture` → `editorBridge.setContent`）——
`setContent` 派发的 doc 变更走真实 change→自动保存链，可验证保存链路；验收后移除。

**2026-11-07 修正（UI 自动化首轮落地实测，x86_64 模拟器，17/17 回归）**：

- **触摸点击与滑动注入实测可用**（`Driver.click` / `Driver.swipe` px 坐标、
  `ListItem.swipeAction` 手势路径半滑/全滑均有效）——上表未列触摸注入，此前「手势注入不可靠」
  的印象仅对**拖拽**成立（未验）。左滑删除等手势路径可自动化。
- **冷启动首分钟 UiTest 点击间歇无效**：同坐标 `uinput` 注入正常、晚于约 1 分钟的点击正常，
  判 UiTest 注入层问题；套「点击→短期等目标→未出现重试」模式可解。
- 文本注入补充：IME×Web 不可用结论不变；**原生 TextInput 的 inputText 注入可用**（新建弹窗实测）。
- `waitForComponent` 超时**返回 null 不抛错**（文档未记载，实测）；x86 整树一次匹配可花 ~12s。
- 证据：`docs/testing/UI自动化测试.md`「实测结论与坑」、`.local/uitest/20261107_*`（gitignore）。

**2026-11-16 修正（v1.71 拖拽修复实测，API26 arm64 模拟器，Mac 宿主）**：

- **拖拽注入实测可用**：`uitest uiInput drag <x1> <y1> <x2> <y2> [velocity]`（velocity 200-40000，
  默认 600）能注入真实系统拖拽（ArkUI `onDragStart/onDrop` 全链路触发，AceDrag/msdp 日志齐全，
  树内移动 + 栏落点双场景验证通过）——此前「拖拽未验」状态**解除**（2026-11-07 修正中
  「仅对拖拽成立（未验）」一句作废）。注意两点：① 刚 `install -r` + 冷启动后的首次注入可能
  整条拖拽不触发（无任何 DragManager 日志），等应用稳定（约 1 分钟）再注入即可复现；
  ② `uitest dumpLayout -p` 拿 px 坐标定位拖拽起终点最稳。
- 证据：`.local/uitest/20261116_*`、`docs/releases/历史版本归档.md#v171-需求文档` §6。

### L-9 `ListItem.swipeAction` 三档手势落地（2026-10-21，SDK 核实 + 构建通过）✅ 签名 / ⚠️ 运行时待验

API 24 SDK 签名（`sdk/default/openharmony/ets/component/list_item.d.ts:563`）：

```ts
swipeAction(value: SwipeActionOptions): T
SwipeActionOptions { start?, end?: CustomBuilder | SwipeActionItem, edgeEffect?: SwipeEdgeEffect }
SwipeActionItem {
  builder: CustomBuilder,
  actionAreaDistance?: Length,
  onAction?: (isOperation?: boolean) => void,   // 手势松手越过 actionAreaDistance 后回调
  onEnterActionArea?, onExitActionArea?, onStateChange?, ...
}
SwipeEdgeEffect { None, Spring, FolderLockMode }
```

三档语义的映射（原型 `index.html` 左滑行为 → ArkUI）：

| 原型行为 | 落法 |
| --- | --- |
| 拖一半吸附露出 3 按钮条 | `swipeAction({ end: { builder: SwipeBar, ... }, edgeEffect: Spring })`，SwipeBar 自绘 重命名/移动/删除 三按钮（各 48vp） |
| 滑到底 → 直接删除 + 5 秒撤销条 | `actionAreaDistance: Size.swipeDelExtra(36vp)`，松手越阈值触发 `onAction` → 移入回收站 + UndoBar（**只对文件行**） |
| 文件夹没有第三档（回弹） | 目录行 `onAction` 空操作（不注册删除）；Spring 自动回弹 |

- 状态：签名已在 SDK 核实、`arkts_check` + 签名 HAP 构建通过；**运行时已在 x86_64 模拟器经手势注入
  验证**（2026-11-07：半滑出 SwipeBar（重命名/移动/删除）、全滑触发 `onAction` → 回收站 + 撤销条，
  UiNoteFlow 套件 8/8 与全量 17/17 回归，见 `docs/testing/UI自动化测试.md`）；
  **手势手感 / actionAreaDistance 阈值体感**仍随真机验收。
- 关联落码：`FileTreeView.ets`（SwipeBar + swipeAction）、`TrashService.ets`（`vaults/<库>/.trash/` 回收站 + 恢复拒绝覆盖）、`Index.ets`（UndoBar + doTrashFile）；详见 `docs/releases/历史版本归档.md#v02-需求文档` §6。

### L-10 v0.4 快切遮罩外点击命中（2026-10-23，API SDK 声明 + API 26 模拟器）✅

- 本机 API 24 SDK 的 `component/common.d.ts` 声明 `CommonMethod.onClick`、`onAreaChange`；`ClickEvent.windowX/windowY` 标注 API 10 起。`component/units.d.ts` 中 `Area.globalPosition` 是当前窗口坐标，标注 API 8 起；`Area.width/height` 提供控件实际尺寸。这些接口都不高于 API 24。
- 快切遮罩与卡片是同屏自绘层。外层 `Row` 横向铺满屏幕，点在卡片左右间隙时会命中它，不能只依赖下层遮罩的点击回调。实现用 `onAreaChange` 记录卡片窗口边界，并在该 `Row` 的 `onClick` 里比较窗口坐标；卡片内点击不关闭，边界外点击关闭。
- API 26 TripleFold 模拟器实测：sm、md、lg 左右空白均能关闭；md/lg 卡片与屏幕边缘之间的空白也能关闭。搜索框点击后保持焦点且弹层不误关。API 24 设备和 XT2 运行时仍待验。
- 输入框聚焦时模拟器第一次系统 Back 只清除焦点、弹层仍在，第二次 Back 才关闭。尝试在输入框处理 Back 未改变该现象；目前尚未确定是输入焦点处理还是 IME 消费，API 24 / XT2 需实测，不宣称该状态下单次返回关闭。

### L-11 v0.7 分栏手势与单屏横向窗口识别（API 24 SDK 声明）⚠️

- 本机 API 24 SDK 的 `ets/component/gesture.d.ts` 声明 `PanGesture`、`onActionStart` / `onActionUpdate` / `onActionEnd` 与 `GestureEvent.offsetX` 均 since 7；`offsetX` 单位为 vp，且相对手指按下位置，可用于分隔条拖动。
- v1.22 补充核对：`ets/component/common.d.ts` 的 `responseRegion(Rectangle)` since 8、`mouseResponseRegion(Rectangle)` since 10，可扩展触摸 / 鼠标命中区域而不改变组件布局尺寸；`onHover`、`focusable`、`onFocus` / `onBlur` 均 since 8，`tabStop` since 14。上述声明均不高于工程 API 24 上限；不证明目标设备实际命中或焦点表现。
- v1.22 提示浮层补充：`common.d.ts` 的 `offset(Position)`、`zIndex(number)` 均 since 7；`hitTestBehavior(HitTestMode)` 及 `HitTestMode.None` 均 since 9。用于把纯反馈浮层放在分隔条上方且不截获底层交互，声明版本均不高于 API 24。
- v1.22 拖动补充：`GestureEvent` 继承 `BaseEvent`，`getModifierKeyState(['Alt'])` 在 `common.d.ts` since 12，声明支持 Alt；可让鼠标拖动暂时停用默认比例吸附。该方法不支持触控笔输入，实际设备修饰键路由仍待验。
- v1.22 键盘补充：`common.d.ts` 的 `onKeyEvent(KeyEvent => boolean)` since 15；`keyCode.d.ts` 的 `KEYCODE_ESCAPE`、DPAD 左 / 右、`KEYCODE_MOVE_HOME` / `KEYCODE_MOVE_END` 与 `KEYCODE_ENTER` 均 since 9；`KeyEvent.getModifierKeyState(['Shift'])` since 12。均不高于 API 24；焦点与按键路由仍待设备验收。
- 原生通过现有 `windowSizeChange` 的宽高 vp 判断紧凑横向窗口：宽度落入 md 范围、窗口高度低于 md 下限且宽大于高。此判断只使用窗口几何，不读 `foldStatus`，也不复用原型预设值；它是项目布局规则，不是系统提供的物理屏幕类型。
- 该几何规则及手势仅经 API 24 声明和本机构建核实；真实 XT2 的横向窗口读数、触控手感与旋转继承仍待设备验证。宽度小于所有栏最小值总和时无法同时满足 240vp，此时仅作窄窗口退让，设备目标尺寸不应进入该分支。

### L-12 会话重命名的双击与 F2 输入（SDK 声明 + API 26 模拟器）⚠️

- 当前本机 HarmonyOS SDK 的 `ets/component/gesture.d.ts` 声明 `TapGesture` since 7、连续点击参数 `count` since 11；`ets/component/common.d.ts` 声明 `onKeyEvent` since 7；`ets/api/@ohos.multimodalInput.keyCode.d.ts` 声明 `KEYCODE_F2 = 2091` since 9。均早于工程兼容上限 API 24，未使用更新接口。
- API 26 TripleFold lg 实测：双击会话标题打开改名；键盘路径需先 Tab 将焦点移至会话行，再发送 F2。该结果只证明当前模拟器交互，不证明 API 24/XT2 的焦点行为。

### L-13 v0.9 章节侧栏键盘导航（本机 SDK 声明）⚠️

- 本机 HarmonyOS SDK 的 `ets/api/@ohos.multimodalInput.keyCode.d.ts` 声明方向键 `KEYCODE_DPAD_UP/DOWN/LEFT/RIGHT` 为 2012–2015、中心键 2016、空格 2050、Enter 2054、Home/End 2081–2082，均为 since 9。
- `ets/component/common.d.ts` 的布尔型 `onKeyEvent` 回调为 since 15（void 型重载为 since 7），组件 `id()` 为 since 11；`ets/api/@ohos.arkui.UIContext.d.ts` 的 `UIContext.getFocusController()` / `FocusController.requestFocus()` 为 since 12。声明版本均不高于工程兼容上限 API 24。
- 文件树操作菜单快捷键声明：`ets/api/@ohos.multimodalInput.keyCode.d.ts` 的 `KEYCODE_MENU` / `KEYCODE_F10` 均为 since 9；ArkUI `KeyEvent.getModifierKeyState(['Shift'])` 以及 `DismissPopupAction.reason` / `dismiss()` 均为 since 12，`DismissReason.PRESS_BACK` 包含 Esc 与系统 Back。均不高于 API 24；这只是本机 SDK 声明核对，不证明键盘路由、弹层焦点或设备交互。
- v1.18 块源码抽屉使用的 `KEYCODE_ENTER` 声明 since 9，`KeyEvent.metaKey` since 7，`getModifierKeyState(['Ctrl'])` since 12；`getModifierKeyState` 仅声明支持 Ctrl / Alt / Shift，`metaKey` 文档描述 Meta 键，不证明 Apple 键盘的 Cmd 映射。该实现的快捷键和 TextArea 焦点仍需 API26 模拟器及 API24 / XT2 验收。
- v1.18 源码抽屉快捷键仅完成本机 SDK 声明核对；未在 API 26 模拟器实际注入键盘事件，也没有 API 24 / XT2 键盘路由证据。

### L-14 v1.7 编辑模式设置的键盘选择（SDK 声明 + API 26 模拟器）⚠️

- 本机 API 26 SDK 的 `ets/component/button.d.ts` 声明 `Button` 自定义子组件及 `ButtonType.Normal` 均 since 7；`ets/component/common.d.ts` 声明 `tabStop(boolean)` since 14；`ets/api/@ohos.multimodalInput.keyCode.d.ts` 声明 Tab / DPAD / Enter 键值 since 9。均不高于工程 API 24 兼容上限。
- API 26 TripleFold 当前 unsigned HAP 中，从设置页用 `uitest uiInput keyEvent 2049` 顺序 Tab 到模式按钮，Enter（2054）选中专业模式；Up（2012）将焦点移到简单模式，再按 Enter 选回简单模式。模式选中标志由设置页控件树确认。只验证该模拟器的键盘注入路径，不代表真实实体键盘或 API 24 / XT2。
- API24 / XT2 的焦点顺序、按键路由和返回设置触发按钮仍待用户手动验收。

### L-15 v1.8 专注模式入口无障碍名称与提示（本机 SDK 声明）✅

- 本机 API 26 SDK 的 `ets/component/common.d.ts` 声明 `accessibilityText(value: string)` 与 `accessibilityTextHint(value: string)` 均自 API 12 起，低于工程兼容上限 API 24。专注按钮按当前状态设置“进入专注模式” / “退出专注模式”名称及对应操作提示。
- 这里只核对 API 声明并据此接入代码；屏幕阅读器播报、键盘焦点和 API24 / XT2 表现仍待设备验收。

### L-16 v1.18 预览 Web 系统焦点框样式（本机 SDK 声明）⚠️

- 本机 API 26 SDK 声明 `focusBox(FocusBoxStyle)`、`FocusBoxStyle.strokeWidth`、`FocusBoxStyle.strokeColor`、`LengthMetrics.vp()` 与 `ColorMetrics.rgba()` 均为 API 12 起，低于工程 API 24 上限；`@kit.ArkUI` 导出 `LengthMetrics` 与 `ColorMetrics`。
- 本机 SDK `ets/component/common.d.ts` 说明 `focusBox` 只影响焦点遍历时显示系统焦点框的组件；它不适用于本次触摸正文后出现的描边。此前在 `PreviewWebView` 设置零宽透明 `focusBox` 未消除该现象，现已移除。
- 2026-11-04 API 26 `Huawei_TripleFold` 模拟器实测：冷启动首屏无框；点按正文后黑框沿滚动正文视口出现。HDC hilog 记录 `Web/secure_field RequestFocusImmediately`、ArkWeb `GestureTap` 与 `OnCursorUpdate`，但未提供 DOM 命中标签。`#content:focus:not(:focus-visible)` 未能消除黑框；改为 `#content:focus { outline: none; }` 后，同一位置点按不再出现黑框，点击及光标更新事件仍出现。仅为 API 26 模拟器证据，不外推 API 24 / XT2。
- 2026-11-04 最终包复验：临时 DOM 诊断在普通段落点按时记录 `target=p`、`block=paragraph`、`active=body`、`outline=none`；移除诊断代码后重建并以匹配 `appSignType=none` 的 unsigned HAP 覆盖安装，重启后同类点按截图无黑框。安装失败与复验时间线见 [v1.18 §6](../releases/历史版本归档.md#v118-需求文档)。仅为 API 26 模拟器结果。
- 2026-11-08 简单模式段落宿主复现与修复：简单模式为纯文本段落宿主 `div` 加 `contenteditable="true"` 后，点按聚焦宿主（`document.activeElement` = 宿主）再次触发引擎黑框——**新聚焦目标，非 `#content` 回归**（11-04 时 `active=body`，宿主级 contenteditable 尚未引入）。像素实测框四边 ≈ a11y 树宿主节点 bounds `[1176,1247][3071,1333]`，近黑 RGB≈13；桌面 Chromium 同 CSS computed `outline: none` 无框（无头 Edge CDP 复现），确认为 ArkWeb 引擎行为。修复：`#content [contenteditable="true"]:focus { outline: none; }`（覆盖段落宿主 / 空占位 / callout 正文），API26 x86_64 模拟器点按复验光标 + 格式栏正常、像素扫描无框；见 [v1.46 46.4](../releases/历史版本归档.md#v146-需求文档)。仍不外推 API 24 / XT2。

### L-17 v1.29 单屏导航遮罩的命中与无障碍属性（本机 SDK 声明）⚠️

- 本机 DevEco Studio API 26 SDK 的 `ets/component/enums.d.ts` 声明 `HitTestMode.Block` 与 `HitTestMode.None` 均自 API 9 起；注释分别说明 Block 节点自身接收命中并阻止子级、兄弟及祖先参与，None 节点不接收命中且不阻止下层节点。
- `ets/component/common.d.ts` 声明 `hitTestBehavior()` 自 API 9、`focusable()` 自 API 8、`accessibilityLevel()` 自 API 12 起，均低于工程 API 24 兼容上限；`accessibilityLevel('no')` 将该组件排除在无障碍服务识别之外。焦点 ID 与 `requestFocus()` 的版本见 L-13。
- 这些声明支持采用非焦点、读屏隐藏的遮罩，并在导航打开时阻止命中穿透；它们不证明 API 24 / XT2 上 ArkWeb 的实际事件路由。设备触控、焦点和读屏表现仍待用户验收；系统减少动态效果偏好仍按 U1 保持未核实。

### L-18 ✅ 无背景全屏容器自身默认可命中并阻塞下方兄弟——SM 抽屉整列触摸死区根因（2026-11-08 插桩实测）

- 现象：v1.42 SM 分支（commit 1de59fea2 引入内层 `Stack` 包裹内容列 + 遮罩）后，抽屉打开时**整个导航列**（vault 切换器 / tab / 搜索 / 树行 / × 按钮，x < 抽屉宽全高）触摸无响应；a11y 树全部 enabled/visible/clickable 正常，scrim 像素与位置正常，无系统窗口遮挡——表象与「命中被吞」一致但吞者不可见。
- 定位方法：给 SM 分支 6 层（工作区根 / SM Stack / nav Column / 内层 Stack / 内容列 / scrim）各挂 `.onTouch` hilog 探针（tag SMDBG），重建后点击树行 (443,987)：**WSROOT / SMSTK / INNER 三层收到事件，NAV 未收到**，且 INNER 的两个子节点（内容列、scrim，均已平移出该 x 区）也未收到——命中目标是 INNER 这个透明容器**自身**。
- 结论：ArkUI 容器**无背景也在自身 bounds 内参与命中**（`HitTestMode.Default` 自身命中即阻塞下方兄弟）；后声明、未平移的全屏兄弟 Stack 会整块吞掉下层兄弟（这里是抽屉列）的触摸。遮挡与 a11y 无关，dumpLayout / hidumper / 像素比对均不可见——只能靠 onTouch 插桩分诊。
- 修复：该全屏容器加一行 `.hitTestBehavior(HitTestMode.None)`——自身退出命中、不阻塞兄弟，子节点（内容列、scrim）照常参与；与 L-17 遮罩关闭态用 `None` 让触摸穿透同一语义，与本仓库既有运行行为互证。
- 验证：修复后同探针点 (443,987) 树行 16→18（文件夹展开）；`UiSmDrawer` 套件 0/2（四轮 toggle 卡死）→ 2/2；`UiPanels` 基线 A/B 1 过 5 错 → 3 过 3 错（净改善，剩余 3 错与触摸无关，见 `.local/uitest/20261108_121654|122211`）。x86_64 模拟器实测；API 24 / XT2 待真机回归。

### L-19 ✅ `requestFocus` 目标不存在时**同步抛** `150003` BusinessError——未捕获即 JSCrash（2026-11-08 jscrash 实证）

- 现象：v0.2.0(1000003) debug 包在 x86_64 `Huawei_TripleFold` 模拟器点「完成编辑」闪退；faultlogger 记 `js_crash`（PID 14490，fingerprint `3bc38c…`），栈顶 `Index.ets` `finishSimpleEditingFor` 内 `requestFocus('pane-title-' + pane)`，`Error code: 150003`，`The component doesn't exist, is currently invisible, or has been disabled.`（报告：`dfx-reports/dfx-report-js_crash-20261108-162044.html`）。
- 结论1：`FocusController.requestFocus(id)` 在目标组件**不存在 / 不可见 / 已禁用**时抛同步 `BusinessError 150003`；调用方不捕获 → 应用 JSCrash。该行为**模拟器同样触发**——推翻 `docs/testing/bug回归清单.md` 旧备注「150003 为真机焦点错误码，模拟器不触发」（该备注已就地更正）。
- 结论2：`setTimeout(0)` 延迟**不能**保证目标已挂载/可见（本次崩溃点即包了 `setTimeout(0)`），只是降低窗口；正确写法是**捕获并降级**，不把焦点请求当致命路径。
- 收口：全仓 22 处调用点统一走 `common/FocusRequest.ets` 的 `FocusRequest.safely(uiContext, focusId)`——try-catch 吞 `150003`、`hilog.warn` 兜底（不记录 focusId：文件树焦点 id 含笔记路径，触隐私红线 AGENTS.md 硬约束 16）；两次 DFX JSCrash（2026-11-06 a849690、2026-11-08 本条）同构自证裸调写法是系统性缺陷。
- 待官方确认（已列入提问清单）：是否存在不抛异常的安全请求焦点 API；`1500003` 错误码族完整触发条件；官方推荐封装；能否先查询目标 id 是否存在；应用侧能否全局兜底未捕获异常。**→ 已全部答毕（2026-11-08）**，见 [qa 归档](qa/2026-11-08_焦点requestFocus错误码与全局兜底答复_API24.md) 与 [L-20](#l-20-✅-requestfocus-错误码族--节点预查询--errormanager-全局兜底官方答复--本机-sdk-复核2026-11-08)。

### L-20 ✅ requestFocus 错误码族 / 节点预查询 / errorManager 全局兜底（官方答复 + 本机 SDK 复核，2026-11-08）

- 来源：[qa/2026-11-08_焦点requestFocus错误码与全局兜底答复_API24.md](qa/2026-11-08_焦点requestFocus错误码与全局兜底答复_API24.md)（官方文档型答复 + 本机 SDK 声明逐条复核，声明行号见归档；本条只留结论）。
- **错误码族**：`FocusController.requestFocus(key)`（since 12）抛三个同步 `BusinessError` —— `150001` 组件本身不可获焦（`focusable` false 等）、`150002` 祖先不可获焦、`150003` 不在树上 / 不存在。ArkTS 侧**无**「目标不存在静默返回」的安全变体（官方明确未记载）；NDK 的 `OH_ArkUI_FocusRequest` 返回值式 C API 不适用 ArkTS。官方推荐 FocusController 而非旧式 `focusControl.requestFocus`。
- **节点预查询**（`UIContext`，均 since 12）：`getAttachedFrameNodeById(id): FrameNode | null` 获取**已挂载**节点（推荐）；`getFrameNodeById(id)` 遍历查询性能较差。预查询可挡「未挂载」，但挡不住 150001/150002 与「查询后、请求前被销毁」窗口 —— **try-catch 仍不可省**。
- **id 注册时序**：官方未记载；`setTimeout(0)` 不保证目标挂树（与 L-19 结论2 实测互证），事件驱动（目标 `onAppear` 置位后再请求）才是可靠模式。**已落地**：v1.46 46.5 —— `focusEmptyPane` 撤除定时器猜测，`getAttachedFrameNodeById` 预查询 + 目标行 `onAppear` 补齐。
- **全局兜底**：`errorManager.setDefaultErrorHandler(handler)`（`@kit.AbilityKit` 导出，since 21，API 24 可用）—— JS_CRASH 时链式回调、**返回前序处理器**、**仅主线程**（子线程抛 16000205）；`ErrorHandler = (errObject: Error) => void`（since 21）；旧接口 `on('uncaughtException')`（API 9）不再主推。无前序处理器时官方示例用 `new process.ProcessManager().exit(0)` 同步退出（`process` 自 `@kit.ArkTS`）。定位是崩溃后的**兜底与观测，不替代调用侧 try-catch**。
- 落地：v1.46 —— `FocusRequest.safely` 日志按 150001/150002/150003 区分错误码（仍不记录 focusId）；`EntryAbility` 主线程安装 setDefaultErrorHandler 兜底，崩溃兜底日志只进 hilog 本地诊断、**禁止进埋点 / 上报**（硬约束 16）。

### L-21 ⚠️ 页面级键盘避让：默认 OFFSET 双重避让 → RESIZE 全页重排 → OFFSET_WITH_CARET + Web RETURN_TO_UICONTEXT（SDK 声明 + x86 模拟器对照 + 官方答复，2026-11-08）

- SDK 声明（本机 API 26 `@ohos.arkui.UIContext.d.ts`：setKeyboardAvoidMode 约 4834 行、`KeyboardAvoidMode` const enum 约 5645 行）：`setKeyboardAvoidMode` / `getKeyboardAvoidMode` since 12；`KeyboardAvoidMode` since 11（OFFSET=0 / RESIZE=1 / OFFSET_WITH_CARET=2 / RESIZE_WITH_CARET=3 / NONE=4），`@kit.ArkUI` 导出 `KeyboardAvoidMode`。**页面默认避让模式为 OFFSET（页面上抬），不是 RESIZE**。
- 现象（XT2 真机反馈，API 24）：键盘弹出后系统 OFFSET 把整页抬到键盘上方，应用侧格式栏 dock 又有 `margin(bottom: keyboardInsetVp())`（v1.30 30.3）→ **双重避让**：dock 悬空约一个键盘高度；Web 被挤矮后聚焦行无滚回机制，末行被裁剪。
- 模拟器为何不复现：x86_64 模拟器 IME 走 **WM 层窗口收矮**（app 内容压到 y≤1318、inset≈0、margin≈0，等价 RESIZE），掩盖 OFFSET 缺陷——模拟器键盘证据不能外推真机。
- 修复一（v1.46 46.6，已被修复二取代）：`aboutToAppear` 显式 `setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE)` 固定单一避让；**删除** dock 的 keyboardInset margin；Web 侧 `resize` 监听把聚焦可编辑块光标行滚回 `#content` 可见区（caret rect 优先、块 rect 兜底）。
- **修复一的副作用（同日真机反馈）**：RESIZE 把每次键盘起落变成一次**全窗口 resize** —— `windowSizeChange`（EntryAbility 140 行）重发布 → `windowHeightVp` 变化 → 三栏 + 两个 Web 全页重排；中文输入法面板更高、带候选栏、高度分级到位，窗口 resize 两次，整页「刷新弹一遍」。
- 修复二（v1.46 46.8，现行）：`setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET_WITH_CARET)`（since 14 ≤ 24）——上抬家族、按需上抬（光标可见即可）、**光标位置变化会再次触发避让**（SDK 注释）；窗口不做压缩 → 预期无 `windowSizeChange` 全页重排（官方未对该回调行为做模式级承诺，真机日志验证）。
- **Web 级避让与页面级的叠加关系（官方答复 + 本机 SDK 复核，[qa 归档](qa/2026-11-08_键盘避让OFFSET_WITH_CARET与ArkWeb叠加_API24.md)）**：`WebAttribute.keyboardAvoidMode(mode: WebKeyboardAvoidMode)`（since 12，默认 **RESIZE_CONTENT**，`component/web.d.ts` 约 7637 行）**仅在 UIContext=RESIZE 时失效**——UIContext 为 OFFSET 系（含 OFFSET_WITH_CARET）时 Web 自己的避让模式**生效**，默认 RESIZE_CONTENT（视口避让）会与页面级上抬**叠加成双重避让**。消解：`WebKeyboardAvoidMode.RETURN_TO_UICONTEXT`（**since 22** ≤ 24，`component/web.d.ts` 约 5345 行）——Web 不再处理避让、完全跟随 UIContext 模式。**已落地**：`EditorWebView` / `PreviewWebView` 两个 Web 显式设置（只读的 FormulaPreviewWeb / PrivacyPolicyView / git 桥不设）。
- 页面级 OFFSET_WITH_CARET 能否感知 ArkWeb 内 contenteditable 光标 rect：**官方未记载**——真机若发现 Web 内光标跟踪不生效，回退评估 Web 默认 RESIZE_CONTENT 的取舍。
- **弹窗自成一系**：`setKeyboardAvoidMode` 仅对页面生效，对 Dialog / Popup / Menu / BindSheet / BindContentCover / Toast / OverlayManager **不生效**；弹窗自行避让（与键盘 16vp 间距、极限高度后压缩外层容器；API 15 起 `CustomDialogControllerOptions.keyboardAvoidDistance` 可调）——格式弹窗等 Dialog 内消费点不受页面级模式切换影响。
- RESIZE 下既有消费点自然退化：`keyboardInsetPx`（EntryAbility avoidAreaChange 发布）趋 0，`saveFeedbackBottomMargin` / 格式弹层 `keyboardSafeBottom` 由 `Math.max(0, …)` / `visibleBottom` 兜住，无需按避让模式分叉；OFFSET_WITH_CARET 下 avoidArea 报值官方未记载（既有事实仅：键盘弹出 >0、收起为 0），消费点防护同前。
- x86_64 模拟器回归（v1.46 46.6，verify_ui）：RESIZE 路径格式栏贴键盘无空隙、末行滚回可见——但模拟器本身走 WM 收矮，**只证明 RESIZE 路径无回归，不证明 OFFSET 缺陷的修复效果**。
- ⚠️ 待真机验收：API 24 / XT2 上 OFFSET_WITH_CARET 实际效果——键盘起落无全页重排、dock 贴键盘、Web 内末行光标可见、avoidArea 报值、上抬动画平滑度。


### L-22 ⚠️ EM 夹具注入：debug HAP 沙箱对 shell「可读可删、不可建/写」（SELinux Enforcing，2026-11-15 x86_64 实测）

- 实测（API26 x86_64 模拟器，目标为 debug 签名应用 `com.jxg.huaweiobsidian`）：`hdc shell`（uid 2000，context `u:r:sh:s0`）对 `haps/entry/files/vaults/...`（标签 `o:object_r:debug_hap_data_file:s0:...`，目录 DAC `drwxrwxrwx`）——`od` / `cat` / `ls` 读取 ✅、`rm`（unlink）✅；`touch` 新建 ❌ `Permission denied`、`hdc file send` 写入 ❌ `Error opening file: permission denied`；`su` 不存在，无提权通道。`getenforce` = Enforcing——拦截在 SELinux 而非 DAC。
- 影响：EM 用例不能靠 shell 往库里「注入」新笔记夹具（如带 BOM 的 md）；夹具只能走应用自身链路（新建 / 导入 / Git clone）或使用沙箱内既有文件。[UI 自动化测试](../testing/UI自动化测试.md)记载的 harness 宿主侧 `rm -rf uitest*` 残留清理仍成立（unlink 放行，实测 RM_OK）。
- 依据：EM-C12（BOM 回归用例）补建时实测（2026-11-15）；BOM 误报修复见 [v1.70 需求文档](../releases/历史版本归档.md#v170-需求文档) 70.5 与 AG1。

### L-23 ⚠️ 预览 Web 内点 http(s) 外链默认**在 Web 里当网页加载**——须 `onLoadIntercept` 拦下交系统打开（官方 FAQ，未真机实测）

- 现象：mdpreview 预览（阅读态 / 回收站只读预览）里点 `<a href="https://...">`，Web 组件直接顶层导航去加载该网页，笔记页变成浏览器（2026-11-16
  用户报告）。
- 官方方案（[FAQ faqs-arkweb-143](https://developer.huawei.com/consumer/cn/forum/)「Web组件如何实现拦截网络超链接后在浏览器中打开」，本地
  `devecocli docs` 检索）：`Web.onLoadIntercept` 回调里 `event.data.getRequestUrl()` 拿 URL，http(s) 时
  `startAbility(Want{ action:'ohos.want.action.viewData', entities:['entity.system.browsable'], uri })`
  交给系统弹应用选择 / 默认浏览器，回调 `return true` 阻止 Web 内加载；其余 `return false` 放行。
- 本机 SDK 复核（API24 组件 `web.d.ts`）：`onLoadIntercept(callback: Callback<OnLoadInterceptEvent, boolean>)`，
  `OnLoadInterceptEvent{ data: WebResourceRequest }`，`getRequestUrl(): string`，since 10 —— 签名与 FAQ
  示例一致。语义为「navigation 被拦截时触发」：**顶层导航**才走它，图片等子资源走 `onInterceptRequest`，rawfile / data /
  页内锚点不受影响（本组件此前否决的是 `onInterceptRequest` 转发方案，见决策表，与本条无关）。
- 落地：`PreviewWebView.ets` 主预览与 `TrashPreviewWeb` 两处 Web 挂 `onLoadIntercept`，模块级 `isExternalHttpUrl` /
  `openUrlExternally` 共用；URL 属笔记内容，不进 hilog（硬约束 16）。
- ⚠️ 待验：模拟器 / XT2 真机点外链应弹「选择打开方式」或拉起默认浏览器，而非在笔记页内加载网页；`entity.system.browsable`
  在无默认浏览器时的表现待实测。

### L-24 ✅ ArkUI `ClickEvent` **没有 `stopPropagation()`**——点击命中即消费，不做 DOM 式冒泡（本机 API 26 SDK 声明 + arkts_check 实证，2026-12-05）

- 背景：v2.17 `NoteHistoryDialog` 行尾恢复按钮原想调 `ClickEvent.stopPropagation()` 防「点按钮同时触发行点击」，
  `arkts_check` 直接报方法不存在。
- 本机 SDK 复核（API 26 `component/common.d.ts`）：`ClickEvent extends BaseEvent`，自有成员仅
  `globalDisplayX / globalDisplayY / displayX / displayY / windowX / windowY / screenX / screenY / x / y / hand /
  preventDefault`（继承 `BaseEvent` 的 `target / timestamp / source`）——**无 `stopPropagation`**。
  `stopPropagation: () => void` 存在于 `HoverEvent` 与 `KeyEvent`，别与点击事件混淆。
- 结论：ArkUI 的 `onClick` 不是 DOM 冒泡模型——命中子组件即消费，子组件点击不会触发父组件 `onClick`，
  无需也无从 `stopPropagation`；确需「子点击让父也响应」用命中透传 `.hitTestBehavior(HitTestMode.None)`
  （见 L-2）或 `onTouch` 自行分发。

### L-25 ✅ `position()` 与 `offset()` 同用时 offset 被忽略——舞台浮层改 `position` 的 Edges 形态（API26 x86_64 模拟器实测，2026-12-07，v2.28）

- 现象：知识图谱左下「显示选项」齿轮按钮（后声明、绘制在上层）压住展开面板的图例 chip 左半，chip 该区域点按被按钮吃掉；右下缩放组同时丢失 16vp 边距、贴到舞台右下边缘。
- 根因：四个舞台浮层（选项面板 / 齿轮 / 右下缩放组 / 详情卡）都用 `.position({ x/y: 百分比 })` + `.markAnchor(...)` + `.offset(...)` 组合定位。**`position` 绝对定位与 `offset` 同用时只有 position 生效，offset 位移被整体忽略**（官方开发者问答同模式 FAB 案例佐证：https://developer.huawei.com/consumer/cn/forum/topic/0211127789185579102 ；位置属性文档：https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/ts-universal-attributes-location ）。`uitest dumpLayout` 的 `bounds` 与 `origBounds` 逐节点相同、且与像素连通块（白色浮层 r>240 近中性阈值）吻合，证明 dump bounds 即真实渲染框、位移确实未发生。判别探针：点按 offset 生效后才会到达的位置未命中目标控件。
- 修法：浮层定位全部改为 `position` 的 **Edges 形态**（SDK `component/units.d.ts:2284` `interface Edges { top?; left?; bottom?; right?: Dimension }`，@since 12；`common.d.ts:20390` `position(value: Position | Edges | LocalizedEdges)`），删除全部 `.markAnchor()` / `.offset()`。Edges 直接按父容器四边距定位，无锚点叠加：
  - 左下面板 `{ left: Space.s4, bottom: Space.s4 + Graph.floatBtn + Space.s2 }`（底距 64vp）；齿轮 `{ left: Space.s4, bottom: Space.s4 }`；右下缩放组 `{ right: Space.s4, bottom: Space.s4 }`；详情卡单屏 `{ right: s4, bottom: s4 }` / 宽屏 `{ right: s4, top: Graph.detailTop }`。
- 实测（Huawei_TripleFold API26 x86_64，密度 2.877px/vp）：triple 态面板底 1969px 与齿轮顶 1991px 间为 22px≈8vp（Space.s2）画布背景间隙，像素探针确认间隙带为画布色 (233,236,241)；原被压的 `30_回顾` chip 左半点按命中 chip 而非按钮；齿轮自身开关正常；右下组右/底边距均恢复 46px≈16vp。single 态（1008px 宽）无图例卡、无缩略图，面板与按钮同样 8vp 间隙；详情卡两分支几何与设计值逐一吻合（单屏右下 16vp 边距、宽屏 top=320+84vp≈562px、宽 863px=300vp）。
- 防回归：`tools/tests/test_knowledge_graph.mjs` 断言本页零 `.offset(`、四浮层 Edges 表达式存在且无 `.markAnchor(`、Edges 内无独立数字字面量（硬约束 17）。与 L-1 的关系：L-1 针对「溢出普通布局流的手搓弹层被兄弟节点盖 z-order」结论不变，要求弹层走 bindPopup/bindMenu；本条针对**父容器内常驻控件**的边距定位——这类不适合弹窗的常驻浮层用 Edges，不要再用 position+offset 组合。模拟器证据不外推 XT2 真机。

### L-26 ✅ ForEach 的 key 不能含 index——删中间项导致 diff 错位、同 Column 末子节点消失；附 TextInput 参数式首帧同步触发 onChange（API26 x86_64 模拟器实测，2026-12-07，v2.29）

- 现象（列表结构化编辑面板 BlockPanelListPanel）：ForEach 渲染列表项，删除中间一项后，剩余项只渲染出 2 个 TextInput（应还有 4 项），且**同一 Column 的末子节点——底部「添加一项/应用」按钮 Row 从组件树彻底消失**；uitest dumpLayout 实锤节点缺失，非视觉遮挡。
- 根因：key 生成器写成 `(item, index) => \`${index}:${item.indent}:${item.kind}:${item.body}\``，**key 里带了 index**。删除中间项后，剩余项的 index 整体前移、所有 key 都变，ArkUI ForEach 按 key 做组件复用 diff 时无法把旧组件稳定映射到新数据项，复用错位并波及同容器末尾兄弟节点。ArkUI 要求 ForEach 的 key 在数据项生命周期内稳定且唯一，index 会随增删重排，不能进 key。
- 修法：给数据模型加运行时稳定身份字段（`ListItemSourceModel.rowId: number`，私有静态 seed 自增；parseList 与 addListItem 分配新 id、cloneListModel 沿用旧 id、removeListItem 走 clone+splice 剩余 id 自然不变；该字段仅 UI 用、不参与 stringify、不进序列化），keyGen 改为只用身份 `(item) => \`list-row-${item.rowId}\``。附带好处：打字改 body 时 key 不变，TextInput 不重建、输入焦点不丢。防回归断言锁 keyGen 不含 `${...index...}` / `${...item.body...}`。
- 同轮第二个坑（独立）：参数式 `TextInput({ text: item.body })` 在首帧绑定时会**同步触发一次 onChange**，回调值与当前 body 相同。面板的 onChange 会把「正文已修改」标记 InlineStale 置真，导致面板刚打开、用户还没输入就显示「正文已修改，内联项停用」。修法：onChange 入口加相等短路（新值 === 当前项 body 直接 return）。onClick 类手势事件无此首帧行为，不用加。
- 边界：本条是 ArkUI 框架 diff/回调时序行为，非本仓业务逻辑；与 L-7（@Builder 按值传参是调用时快照）同属「ArkUI 首帧/复用不随状态直觉刷新」家族但机制不同——L-7 是 builder 实参快照，本条是 ForEach key 标识与 TextInput 首帧回调。模拟器证据不外推 XT2 真机；Node 层用 esbuild+vm 单测覆盖 rowId 身份语义（增删改后 id 不重排、stringify 不含 rowId）。

### L-27 ⚠️ `ForEach.onMove(from,to)` 是组件级长按拖拽重排（since 12），框架不动数据——回调里自行 splice（本机 API26 SDK 声明核对，2026-12-10，v2.39；真机手势待验）

- 背景：v2.36 设置-格式栏排序用「上移/下移」两个箭头按钮，用户要求改成拖动（m00001）。v2.39 选型核实 ArkUI 的拖拽重排能力。
- 声明位置：`component/for_each.d.ts` 的 ForEachAttribute 上挂 `onMove(handler: OnMoveHandler): ForEachAttribute`，`type OnMoveHandler = (from: number, to: number) => void`，`@since 12`（API26 SDK 内 common.d.ts 另有 DynamicNode 同名定义）。这是**挂在 ForEach 上的通用属性**，不是 List 专属；但官方拖拽排序示例都把它放在 List 的 ForEach 上，且要求每个迭代项包一个 ListItem。
- 语义要点（SDK 声明 + 官方示例）：
  - 触发方式为**长按 ListItem 后拖动**，框架在拖动过程中给落位动画；**没有「只允许从某个手柄起拖」的限定 API**——要手柄语义只能把手柄做成视觉提示（本仓自绘六点 `Icon('dragHandle')`），整条 ListItem 仍是长按热区。
  - 离手后回调给**原始索引 from 与目标索引 to**；框架**只移动了组件位置，不改数据源**，必须自己 `splice`（先 `splice(from,1)` 再 `splice(to,0,moved)`），下次渲染才与组件位序一致。本仓纯函数 `reorderFormatDockActions(orderedIds,from,to)` 封装该 splice 并对越界/同位/空数组做 no-op 拷贝。
  - 不支持跨 ListItemGroup 拖动；分组列表的组间排序用不了它。
  - 备选老接口 `List.onItemMove(from,to)`（since 7，配合 `editMode(true)`/`onItemDragStart` 等编辑态 API）能力更老、需要显式进编辑态，v2.39 不采用；若 onMove 在真机有兼容问题再退回它。
- 本仓落地（`entry/src/main/ets/components/SettingsView.ets`）：List > ForEach(this.visibleFormatDockRows()).onMove(...)，每个迭代是 ListItem；key 只用稳定 id（`row => row.id`，呼应 L-26：index 不进 key，onMove 重排后 key 仍稳定）。仅**可见行**进这个 List 且可拖；隐藏项放在 List 外按出厂序沉底置灰、不参与拖拽。行序数据源 `formatDockSettingRows(actions)` 是 Policy 纯函数（可见按偏好序在前 + 隐藏按出厂序追加），与原型 `renderFormatDockSettings` 同构——保证「设置里看到的顺序 = 编辑格式栏真实顺序」。
- 边界：本条为 SDK 声明级结论（⚠️ 未真机），长按起拖手感、落位动画与与 Toggle 子控件的触摸竞争留 XT2/模拟器目视验收；Node 层 esbuild+vm 覆盖 Policy 的 reorder/settingRows 语义，源码断言锁 `.onMove((from: number, to: number)` 与旧箭头符号零残留。与 AH 组（统一拖放 allowDrop/UDMF）的区别：AH 是跨组件/跨应用数据投递，本条是**同一列表内的原地重排手势**，两套 API 不混用。

### L-28 ✅ bindPopup 静默关闭**不走 onWillDismiss**——绑定状态卡 true 后要点两次才弹出，必须补 `onStateChange` 同步（API26 x86_64 模拟器复现 + 修复验证，2027-01-01）

**现象**（用户 XT2 报障，模拟器 100% 复现）：侧栏库切换弹层要点**两次**才弹出——第一次点击无任何反应，第二次列表才出来。

**根因**：弹层开着时窗口形态变化（切后台、最小化成浮窗、拖拽最大化 / 三折叠形态切换），系统**静默撤掉弹层**，**不走 `onWillDismiss`**，绑定状态 `menuOpen` 卡在 true。之后第一次点击 = toggle 成 false（无可见反应），第二次才真正打开。卡死现场可直接观察：卡片 chevron 停在 ˄（状态 true）而弹层不在。

**复现链路**（2in1 模拟器）：弹层开着 → 顶部下滑最小化成浮窗 → 点浮窗回前台（弹层仍在）→ 拖标题到顶边最大化 → 弹层被撤、状态卡 true → 点卡片一次无反应、两次才弹出。修复前控件树取证：第一次点击后 `POPUP_CLOSED`、第二次后 `POPUP_OPEN`。

**修法**：`CustomPopupOptions.onStateChange`（本机 SDK `component/common.d.ts` 核对：回调 since 8，参数 `PopupStateChangeParam.isVisible`）把绑定状态强同步为弹层真实可见性：

```typescript
onStateChange: (event: PopupStateChangeParam): void => {
  if (event.isVisible !== this.menuOpen) {
    this.menuOpen = event.isVisible;
  }
},
```

**实测结论**：修复后同链路走完，第一次点击即弹出 ✅；单击开 / 关基线（开→关→开）无回归 ✅。`onWillDismiss` 继续负责用户主动关闭（点外面 / 返回键）的同步，`onStateChange` 兜住其余一切静默路径，两者并存不冲突。

**适用**：所有「状态变量 + bindPopup」绑定的浮层（VaultSidebar 排序菜单、FileTreeView 行菜单等）同理——本次按最小修复范围只改库切换，其余浮层若复现同症状按同款处理。

---


## 落地决策表

| 结论 | 决策 | 何时做 |
| --- | --- | --- |
| 三档断点用 windowSizeChange + px2vp | ✅ 维持原方案 | 已是现状 |
| UIAbility 折叠切换不重建 | ✅ 解除顾虑，仍需定期落盘 | 已是现状 |
| 三折叠恒为 phone | ✅ deviceTypes 不动 | 已是现状 |
| ~~折痕接口只返回单个 Rect~~ | ⚠️ **纠正**：SDK 实证返回 `FoldCreaseRegion{ creaseRects: Array<Rect> }`（官方答复错了）。决策不变：**自绘等分 + 真机校准**（~~`FoldSplitContainer`~~ 已于 2026-10-17 否决） | 已定为自绘；真机校准待做 |
| **三屏态 FoldStatus 返回值未知** | ⚠️ 真机打印建映射表 | M0.5 顺带做 |
| **AtomicFile 官方原子写** | ✅ **替换自研 tmp+rename** | M0.2 落码时 |
| **Asset Store Kit 存令牌** | ✅ **实现 TokenStore，alias 按库** | M3.5 前 |
| **大文本/packfile 走 WebMessagePort** | ✅ 新增通道（**分块 4MB**），替代 runJavaScript 传大数据 | 真机验证上限后 |
| **Worker 内拿不到 javaScriptProxy** | ✅ 桥接**先放主线程**；要进 Worker 时把 port **transfer** 进去 | 性能优化时 |
| 拦截方案（onInterceptRequest） | ❌ **否决（2026-10-17）**：`getRequestBody()` 返回 **string**，二进制 packfile 有损坏风险 → push 不可靠 | 转发方案为最终方案 |
| 离线 Web 组件（NodeContainer） | ❌ **推翻（2026-10-17）**：卸载即销毁、重挂会重载页面 → git 容器改 **`visibility(Hidden)` 常驻** | M0 落码时 |
| 沙箱无权限需求 | ✅ 确认无遗漏 | — |
| 后台同步不做 | ✅ 保持前台 | — |
| HAR rawfile 可加载 | ✅ 抽库前置风险基本解除 | 抽库前编译确认 |
| Web 组件 7680px 上限 | ✅ 三栏各 1/3 安全，全屏 Web 要留意 | 编码时注意 |
| **zip 导出** | ⏸ **后置**（Q2，2026-10-17 用户决定）：MVP 未在真机跑通、无用户、无存量；打包能力与 FilePicker 用法待核实（**K 组**）。触发条件见 `open_questions.md` Q2 | 未定（≥ v0.4） |
| 中文输入法 | ❓ **M0.5 spike 头号验证项**；⚠️ 官方建议优先 textarea，**与 CodeMirror 6（contenteditable）冲突**，实测不过要准备降级路径 | M0.5 |
| **小艺智能体 + 端侧意图** | ⚠️ 方案可行但**未附文档链接**，且 §F6 与我们的 Web 内 git **存在架构冲突** → 出路未拍板前**不进 MVP 主链路** | 核实 F-A/F-B/F-C 后 |
| 意图执行器写文件 | ⚠️ 官方示例用 TRUNC 覆盖写 —— **必须改成 `AtomicFile`**（C1 硬约束优先于示例） | 落码时 |
| **视觉 token 落地** | ✅ **并入 v0.2**（用户 2026-10-17 拍板），v0.1 界面不动；待核实 J-1/J-2/J-3 见 **I 组**，核实前用兜底方案 | v0.2 |
| **埋点（曝光/点击/页面）** | ✅ **用原生 `hiAppEvent` + `UIObserver`，不引第三方 SDK**；三类 API 起始版本 12–17，**API 24 全部可用**；🔴 **笔记内容一律禁止进埋点** | **后置**（不在 v0.1–v0.3） |
| 埋点上报策略 | ✅ 非实时批量 + **失败即丢**（不做重试），避免与 git 同步抢带宽 | 落码时 |
| 形态分布埋点（sm/md/lg 使用占比） | ✅ 本项目最独有的数据，**v0.1 发布后即可采集**且不触碰内容红线 | v0.1 之后评估 |
| **浮在内容之上的菜单/浮层** | ✅ **一律走官方弹层**（`bindPopup` 等）；❌ 禁「offset 溢出 + 绝对定位」手搓浮层（会被后声明组件盖住，**L-1 实测**） | 已落地（侧栏库切换菜单） |
| **行内子控件吃点击** | ✅ 行内不参与命中的节点统一 `hitTestBehavior(HitTestMode.None)`，冒泡到外层 Row（**L-2 实测**） | 已落地（文件树行） |
| **versionCode** | ✅ 单调递增（v0.1=1000000 → v0.2=1000001）；调小直接 `install version downgrade` 装不上（**L-3 实测**） | 已是现状 |
| **JS→ArkTS 桥接调用方式** | ✅ 桥接方法**必须挂在注入对象上直接调**（`window.__arkts.postMessage(x)`）；detach 后调用抛 `non-injected object`，且 `typeof` 仍是 function（**L-4 实测**，曾误判成「壳」） | 已落地（EditorWebView / gitbridge 复用） |
| **桥接代理注册时机** | ✅ `onControllerAttached`（页面加载前，单次加载即注入）；❌ `onPageEnd` 注册要 `refresh()` 且页面加载两遍（**L-4 实测**） | 已落地（EditorWebView） |
| **控件 inset 的写法** | ✅ 外包层 `padding` 做 inset；❌ 控件自身 `width('100%')` + 水平 `margin`（占宽 = 父宽 + 2×margin，溢出）（**L-5 实测**） | 已落地（VaultSidebar 库切换卡片） |
| **registerJavaScriptProxy 签名** | ✅ 位置参数版 `(obj, name, methodList, asyncMethodList?, permission?)`；options 对象版是 deprecated `WebController` 的，编译直接错 | 已是现状 |
| **AtomicFile 用法** | ✅ **回调式 `end` + 回调内 `finishWrite()`，全程禁 `close()`**（close+finish = double free → SIGSEGV，C1 实测；x86_64 模拟器 write 回调早于落盘，2026-11-07 改 end，C1 探针矩阵）；空内容直接 finishWrite；写路径必须超时+串行化 | 已落地（全工程 8 处调用点） |
| **CodeMirror state 重建剥 listener** | ✅ updateListener 进 `extensionsFor()` 内部 + ArkTS 侧 ready 去重（双 ready 重建会永久丢 change 事件，**L-6 实测**） | 已落地（mdeditor） |
| **@Builder 传参刷新** | ✅ 需随状态刷新的参数用 `$$: 命名 interface` 按引用传；按值传参是调用时快照（**L-7 实测**） | 已落地（PaneHead） |
| **子组件普通成员冻结** | ✅ 子 @Component 未装饰普通成员只在首帧求值，父重渲染只重跑 @BuilderParam、不刷新它——随父刷新的 UI 改 `@BuilderParam` 交给调用方渲染（**Z4 实测三版**：普通成员冻结首帧；`@Prop` 方案 rerender 时值为 undefined 崩；`Binding<string>` 因宿主片段不重跑仍冻结；终案 headerTexts @BuilderParam） | 已落地（UtilityDialogShell headerTexts） |
| **模拟器能力边界** | ⚠️ IME×Web（errcode=80）/ ArkWeb 渲染在模拟器全不可用；文本注入仅 IME×Web 废（原生 TextInput 可用）；触摸点击/滑动注入实测可用、拖拽注入实测可用（**L-8** 2026-11-16 实测解除未验状态）；编辑器/输入法验证一律真机 | 已定案 |
| **列表项三档左滑** | ✅ `ListItem.swipeAction` + `SwipeActionItem.actionAreaDistance/onAction`（`edgeEffect: Spring`），签名 API 24 已核实（**L-9**）；文件夹不注册 onAction 即无第三档；运行时已 x86 模拟器手势注入验证（2026-11-07） | 已落地（FileTreeView，手感待真机） |
| **回收站位置** | ✅ `vaults/<库>/.trash/` 镜像原相对路径：FileTree 天然过滤点前缀、库 rename/delete 自动带着走、恢复目标=镜像路径无需元数据；**v0.3 Git 同步须给 `.trash` 配 .gitignore** | 已落地（TrashService） |


## M 组：设置内重置数据（2026-10-25）

### M1 ApplicationContext.clearUpApplicationData ✅ SDK 明确 / ⚠️ 设备未验

本机 SDK `ets/api/application/ApplicationContext.d.ts`：`clearUpApplicationData(): Promise<void>`，`@since 11`、Stage、主线程调用；声明明确清理应用文件路径数据并撤销应用请求的用户授权，**会终止应用进程，终止后后续回调不再触发**。不是 `restartApp()`，不应在成功回调中恢复库或提示“完成”；产品要求用户重新打开，由首装链路恢复样例。

声明异常：16000011（context 不存在）、16000050（内部错误）。无新增权限要求。此处是 SDK 契约核实，尚未实际清空模拟器或 XT2；它不证明设备清理/重开结果。

### M2 Git 凭据清理 ✅ SDK 签名 / ⚠️ 运行时未验

`ets/api/@ohos.security.asset.d.ts`：`querySync` 与 `removeSync` 自 API 12；查询用 `ReturnType.ATTRIBUTES`（只读属性，不取 SECRET），按返回的 ALIAS 删除本应用 `vault:*:token` 条目，包含 pending-import。24000002 表示不存在，视为无需删除；其他错误中止本次重置并展示失败。不要假定 M1 自动清除了 AssetStore 的安全资产，因此显式清理当前应用的 Git 别名后再调用 M1。

全链路逻辑由 mock 单测验证，禁止为了测试而清空已有设备数据。用户在 App 内主动确认的重置功能与主动制造崩溃实验不同。


## N 组：Agent 后台与通知（2026-10-25 SDK 声明核对 → 2026-11-02 官方问答坐实）

来源：[本机 SDK 核对记录](qa/2026-10-25_API24_Agent后台与通知_SDK核对.md) 与 [2026-11-02 六组问答归档](qa/2026-11-02_子线程IO与意图后台与任务通知_API24.md)。SDK 实际为 API26；@since 只证明声明范围，不等于 API24/XT2 运行验证。

> ~~官方核实**尚未提问**，要问的是 7 项~~ → ✅ 已于 2026-11-02 全部提问（提问清单见归档 §0）。回收情况：⑤ 短时/长时任务拿到明文数值；⑦ 拿到「可 SDK 定论 / 必须真机」的分界与开通要求；①②③④⑥ 官方对**核心语义一律答「未记载」**，只有旁证（A2A helper、`instanceId`、通知授权流程）。
> ❌ **原 7 项里漏问了一条**（如何用 hdc / DevEco 直接触发并断点端侧意图执行）—— 随 2026-11-02「**不接入意图框架**」决定*
*作废，不补问**（理由：该框架不向个人开发者开放，见 F18 抬头与 [open_questions 已定决策](../open_questions.md)）。本组**仍然有效
**的是与意图无关的通用结论：短时/长时任务约束与通知授权流程（本地同步收尾、提醒类功能照用）。

### N1 ✅ 短时/长时任务数值与权限已明确；「AI 编辑」无对应长时类型 → 不开假后台

短时任务（官方 2026-11-02 明文 ✅）：`requestSuspendDelay(reason, callback)` 返回 `DelaySuspendInfo{requestId, actualDelayTime}`，实际时长由系统分配；约束是**应用退后台后 5 秒内**才允许申请、同时**不超过 3 个**、有每日配额且耗尽不再放行；**无续期接口** ❌，超时前 callback 收到即将超时通知，应主动 `cancelSuspendDelay`，剩余时间用 `getRemainingDelayTime` 查询，每日配额具体数值 ❓（运行时 `getTransientTaskInfo` 读 remainingQuota）。→ 短时任务**不足以覆盖整轮 Agent loop**，只能给「退后台瞬间收尾一次保存」兜底。

长时任务（✅）：API 24 三种申请形态 `startBackgroundRunning(context, bgMode, wantAgent)`（since 9）、`(..., bgModes: string[], wantAgent)`（since 12）、`ContinuousTaskRequest`（since 21）；**同一时间最多 10 个**；需 `ohos.permission.KEEP_BACKGROUND_RUNNING`（normal 级、system_grant，无需 ACL）。

> ⚠️ **本轮最有约束力的结论（✅ 官方明文）**：长时任务面向**用户可感知场景**（音频播放、导航、录音、数据传输等）。「本地笔记的 AI 编辑 / 多轮工具调用」**没有对应类型** —— 纯文本编辑不属媒体处理，**归进任何一类都属超范围使用**。`MODE_SPECIAL_SCENARIO_PROCESSING`（本机枚举值 **13**，子模式 `SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION` = 9）需 `KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO` 或 `KEEP_BACKGROUND_RUNNING_SYSTEM` 的 **ACL**，还要承诺场景说明并遵守接入规范 —— 不为纯文本编辑去申请。
> → 「默认前台、不开启假后台模式」由 ⚠️ 推断升级为 ✅ 有官方依据。采纳的形态：**前台执行 + 意图回调内快速返回 + `sendIntentResult` 延迟回传**（见 F17）。
> 撤销：错误码 9800005（申请校验失败）/ 9800006（通知校验失败）、用户移除通知栏长时任务通知即取消 ✅；**应用侧撤销回调 ❓ 未记载**；**进程回收后的任务结果恢复通道 ❓ 未记载** → 应用自行把进度持久化到沙箱、重启后自恢复。

### N2 ✅ 通知授权流程明确；⚠️ 答复推荐的 `openNotificationSettingsWithResult` 在 API 24 用不了

本机声明 `publish(request)` since 9、`isNotificationEnabled()` since 11（`…Sync` since 12）、`requestEnableNotification(context, cb)` since 10 —— 均为**用户授权**，非受限权限、无 ACL ✅；拒绝判定错误码 **1600004** ✅。授权申请需 UI 已加载，被拒后 `requestEnableNotification` **无法再次拉起弹窗** ✅，再次申请的间隔要求 ❓ 未记载。

- ❌ **已推翻（2026-11-02）**：~~答复建议「拒绝后改用 `openNotificationSettingsWithResult` 拉通知管理半模态」~~ → 本机版本表 `since **26.0.0**`（syscap `Notification.NotificationSettings`），**高于本工程 API 24，不能用**。API 24 上的替代是 `openNotificationSettings(context)`（**since 13** ✅，无返回值），配合 `isNotificationEnabled` 自行判断结果。
- **两条通知并存 ✅**：长时任务自身发系统通知栏消息（无提示音），与应用自己 `publish` 的是**不同 id 的两条独立通知**；`ContinuousTaskRequest.combinedTaskNotification = true` 可合并（此时对应通知 id 必填，本机声明坐实）；数据传输类型与其他类型混用时系统发 **2 条**长时任务通知。意图后台执行期发通知无特殊限制记载 ✅。
- 点击通知回指定 UIAbility：`wantAgent.getWantAgent` 配 `WantAgentInfo.wants`（bundleName + abilityName）与 `OperationType.START_ABILITY`，长时任务申请时即传入 ✅；回「指定对话」在 want parameters 带自定义参数、`onCreate`/`onNewWant` 解析路由（官方未直接记载该玩法，属常规 want 路由，⚠️）。
- 通知内容：普通 `publish` 未检索到禁止条款，但**本工程红线不变** —— 通知正文不含笔记内容或文件信息（硬约束 16）。

### N3 ❓ 小艺后台意图不等于自有 Agent loop 可后台常驻（API 24 无程序化通道）

F4 仍为未充分核实的平台生命周期记录；不能据此声称支持持续模型请求、工具循环、流式回调或进程回收后的恢复。Worker/脱离 Web 的原生 Runner 也不提供系统运行许可。v0.7 mock 独立推进；v0.6 等待正式消息/工具协议、背景资格与通知路径核实，不因本组声明核对恢复实施。

2026-11-02 问答回收（**核心语义全部 ❓ 未记载**，不改变上述决定）：
- **App 主动发提示词 / 收流式回复 / 回传工具结果的程序化通道：官方答「未记载」**。`FunctionComponent` 仍只是 UI 入口（`@Component`，本机 `since 6.0.0(20)` ✅）。A2A 方向有 `AgentExtensionAbility`（since 24）但 `createA2AServer` helper **since 26.0.0** → **API 24 走不通**，见 F11。
- **Agent loop 控制粒度（自有 UI、动态系统提示词、会话隔离、取消/恢复）：未记载** ❓。与 F13「未找到完整公开协议」一致。
- **工具调用语义：去重、稳定调用 ID、失败/超时语义、多轮最大轮数与超时值全部未记载** ❓。唯一可用对账线索 ✅：`InsightIntentContext.instanceId`（`instanceId: number`，本机声明存在）+ `sendIntentResult(instanceId, result)`（since 23）。
- **XT2 切后台 / 锁屏 / 熄屏后的对话与流式行为：未记载，必须真机实测** ❓（归档 §4）。
- 官方自给的定论分界 ✅：一/三/四组大部分、短时数值、长时接口与权限、通知授权流程可靠 SDK+文档定论；1-4 跨线程并发、2-2 XT2 三形态备份、4-3 后台态边界、①②③、5-4 绑定流程**必须真机**。



## O 组：本地文件分享与 ZIP 打包（2026-10-26 官方文档 / 本机 SDK 声明核对）

来源：[核对记录](qa/2026-10-26_ShareKit与本地打包_API24.md)。本机 HarmonyOS SDK 为 API 26.0.0.105，工程 `compatibleSdkVersion` 为 6.1.1(24)；以下 API 起始版本均不高于 24。当前只确认文档与声明，不等于 API 24 / XT2 运行验收。

### O1 ✅ 系统分享面板与 App 文件 URI 可用；授权生命周期待运行验证

- `@kit.ShareKit` / `systemShare.SharedData` / `systemShare.ShareController` 在本机声明标注 since 4.1.0(11)；`ShareController.show(UIAbilityContext, options)` 返回 `Promise<void>`。官方文本、视频示例分别使用文本内容和 `fileUri.getUriFromPath(path)` 构造分享数据并调起面板，见[分享文本](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/share-utd-text)与[分享视频](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V5/share-utd-video-V5)。
- 文本记录使用 `UniformDataType.TEXT` 和 `SharedRecord.content`，不需要文件 URI；本机 SDK 的 `SharedData` 声明注明最多 500 条记录、总大小限制 200 KB。实现应在超限或目标拒绝时显示分享失败，不静默截断文本。
- `ShareController.on/off('dismiss', callback)` 标注 since 4.1.0(11)，用于监听分享面板关闭；`on/off('shareCompleted', callback)` 标注 since 5.1.0(18)，在用户完成分享时返回所用分享渠道，可用于统计。两者均不证明目标应用已读取文件或接收人已收到内容。
- `SharedRecord.uri` 明确支持 App file URI 与 user file URI；`fileUri.getUriFromPath(path)` 的 SDK 声明 since 9。官方资料没有明确说明接收方临时授权何时授予、何时失效，`dismiss` / `shareCompleted` 与授权撤销或临时文件安全清理的关系，也没有说明 `show()` 的 Promise 何时 resolve；需以系统面板正常交接和目标应用读取结果验证。
- `@ohos.fileshare` 的持久化授权接口标注 since 11，且需要 `ohos.permission.FILE_ACCESS_PERSIST`。该持久化能力不等同于 Share Kit 单次交接授权；不得在未确认需求前额外申请持久化授权。

**2026-10-30 API 26 运行观察（不外推至 API 24 / XT2）**：`Huawei_TripleFold` 对样例 `快速上手.md`（611 B）调起系统面板后，列出“华为分享 / 复制 / 另存为 / 添加至中转站”，未显示微信或飞书。点“另存为”进入“将文件保存至‘我的手机’”界面，列出 `Download` 与 `Documents`；系统 Back 返回分享面板，未保存文件。点“华为分享”后出现设备发现 / 传输权限说明；本轮取消授权，随后只看到“点击开启”页面，没有发现或选择接收设备。截图：`.local/shots/v09_share_system_targets_api26_20261030.png`、`v09_share_save_as_target_api26_20261030.png`、`v09_share_huawei_prompt_api26_20261030.png`、`v09_share_huawei_landing_api26_20261030.png`、`v09_share_after_save_cancel_api26_20261030.png`。此观察只证明 API 26 系统面板和本机保存目标 UI 可达；不证明任何目标应用读取文件或接收人收到内容。

**2026-10-30 API 26 另存为补验（不外推至 API 24 / XT2）**：分享 `欢迎使用.md`（729 B），在系统保存界面选择 `Download` 并确认后返回笔记页。此结果只证明目标选择 / 确认流程可达；HDC shell 无媒体目录权限，首次启动系统文件管理器要求隐私授权，本轮取消，因此未确认下载文件是否存在或内容是否正确，也没有接收方读取证据。控件树留在本机忽略目录 `.local/shots/v09_share_receive_panel_ui.md`、`v09_share_receive_save_as_ui.md`、`v09_share_receive_download_folder_ui.md`、`v09_share_receive_saved_ui.md`。

### O2 ✅ 沙箱文件 / 目录压缩 API 可用于 API 24；目录结构以产物检查验收

- 本机 `@ohos.zlib` 声明 `compressFile(inFile, outFile, options)` since 9，可将沙箱文件或目录压缩成文件；`compressFiles(inFiles, outFile, options)` since 12。API 24 可用前者打包准备好的临时目录。需以解压后文件集合、相对路径和中文 / 空格文件名测试确认实际产物。
- `Options.keepTopLevelFolder` 标注 since 26，API 24 不能配置；实现不得引用此新选项。临时源目录和 zip 路径仍必须由 Context 属性取得并经统一路径解析层生成。

### O3 ✅ PixelMap 可拼接为单张长图 / ⚠️ 设备与接收限制待验

来源：本机 DevEco SDK 26.0.0.105，`openharmony/ets/api/@ohos.multimedia.image.d.ts`（2026-11-01 核对）；工程兼容 API 24。以下仅证明 SDK 声明范围，不代表 API 24 / XT2 运行已验。

- `PixelMap.readPixels(area)` / `writePixels(area)` 声明起始 API 7，支持用 `PositionArea` 在指定区域读取、写入 BGRA_8888 数据；`image.createPixelMapSync(options)` 空 PixelMap 重载起始 API 12，`InitializationOptions.editable` 可设为 `true`；`PixelMap.scale(x, y)` 起始 API 9；`ImagePacker.packToFile(PixelMap, fd, options)` 起始 API 11。可在 API 24 范围内按视口截取、写入同一个可编辑 PixelMap，并编码为单张 JPEG。
- PixelMap 类型声明的说明给出序列化大小上限 128 MB（宽 × 高 × 每像素字节数）；分配仍可能因平台资源不足而失败。v1.9 将目标图限制在 96 MiB 作为工程安全预算，超限时整体等比缩小；仍低于最小输出宽度时明确拒绝，不分拆、不截断。该 96 MiB 是项目策略，不是平台上限。
- 已落地 v1.9 的视口级捕获与 BGRA_8888 合成流程，最后只保存一个 JPEG 并交给单条 Share Kit JPEG record；当前 API 声明与源码状态不构成编译、运行或接收验收。
- 官方声明未给出本工程 API 24 / XT2 的实际 PixelMap 分配余量、长图 JPEG 接收大小、系统分享接收应用的最大尺寸或内容展示能力。需分别记录目标设备生成、保存和接收端可读取 / 显示结果；Share Kit 面板可达仍不能证明接收成功。

### O4 ⚠️ 固定宽度 ArkWeb 长图离屏截图能力未证实（2026-11-03 SDK 核对）

来源：本机 DevEco Studio 26.0.0.851 SDK 声明及 [HarmonyOS 使用组件截图指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-uicontext-component-snapshot)；核对范围与逐条证据见 [SDK 核对归档](qa/2026-11-03_ArkWeb长图截图宽度_API24_SDK核对.md)。本机 SDK 为 API 26，工程 `compatibleSdkVersion` 为 API 24。

- `ComponentSnapshot` 的 API 起始版本满足 API 24，但快照受目标组件布局边界限制；长内容按滚动位置捕获是既有视口分段模型，不会自动扩展到超出组件边界的 DOM 内容。
- `WebviewController.getSurfaceId()` 起始 API 12，仅在 `RenderMode.ASYNC_RENDER` 且 Web 初始化后有效；`image.createPixelMapFromSurface(surfaceId, region)` 起始 API 11。现有分享 `Web` 使用 `SYNC_RENDER`，不能直接套用 `getSurfaceId()`。
- `RenderMode.SYNC_RENDER` 的 SDK 宽度上限为 500,000 px；这只说明 Web 组件 API 的声明范围，不证明其能突破 ArkUI 父容器宽度或被完整截取。异步模式 7,680 px 限制亦不证明宽页面布局行为。
- API 12 起的 `ComponentSnapshot.createFromBuilder()` 声明可离屏构建含 Web 的自定义组件，但 SDK 同时提示 Web 加载任务可能尚未完成即产生快照。尚无本工程固定宽度、加载就绪和截图内容一致性的运行证据。
- **结论：**手机 / 宽版固定宽度是否可在窗口以外完整排版并可靠捕获仍为 ⚠️ 未验证，不能据此进入关键路径。2026-11-03 核对时 API 26 模拟器未在线，计划按隔离合成 Markdown 探针恢复验证。此限制不阻塞不依赖固定宽度的分享面板布局工作；API24 / XT2 仍由用户手动验收。
- **2026-11-05 状态复核：**HDC `list targets` 返回 `127.0.0.1:5555`；该目标 `const.ohos.apiversion` 为 `26`、`const.product.model` 为 `emulator`。`aa dump -a` 显示 `com.jxg.huaweiobsidian` 的 `EntryAbility` 在前台，但 `window attached #0`。本次仅确认模拟器目标在线，未取得可见应用窗口，未运行离屏截图探针；固定宽度排版与完整捕获仍未证实。


### O5 ⚠️ 指关节双击截图（用户转贴答复、公开帮助文档与本机 SDK 核对，2026-11-05）

- [华为“截取完整屏幕”帮助文档](https://consumer.huawei.com/cn/support/content/zh-cn15991530/)描述通过系统设置开启指关节截屏，并以单指指关节双击截取完整屏幕。该资料支持优先考虑系统截图，但未确认对应 XT2 当前系统版本或本应用运行行为。
- [用户转贴的 AI 答复](qa/2026-11-04_指关节双击截图答复_API24.md)关于“系统识别指关节、应用不能接收事件”的说法仍未获 XT2 设备验证；其中关于 API 24 没有截图事件回调的表述与本机 SDK 声明不符，详见该 QA 归档的 SDK 复核补记。
- 本机 DevEco Studio 26.0.0.851 / API 26 SDK：`ets/api/@ohos.window.d.ts` 声明 `Window.on/off('screenshotAppEvent')` 与 `ScreenshotEventType` 均 `@since 20`，API 24 兼容目标可用。事件文档列出控制中心、快捷键和滚动截屏；枚举只区分系统截图成功 / 中止与滚动截屏状态，不含手势来源，也不提供截图像素数据。因此它不能证明或识别单指关节双击。
- 同一 SDK 的 `ets/api/@ohos.screenshot.d.ts` 声明 `screenshot.capture()` 自 API 14 起可截取指定整块屏幕并返回 `PixelMap`，需要 `ohos.permission.CUSTOM_SCREEN_CAPTURE`（API 14–21）或 `CUSTOM_SCREEN_CAPTURE` / `CUSTOM_SCREEN_RECORDING`（API 22 起）。这是应用主动截图接口，不是指关节手势入口；本需求不据此新增权限。`AGENTS.md` 硬约束 13 规定 v1.5 外部目录功能之外不得新增权限。
- `ets/api/@ohos.UiTest.d.ts` 的 `Driver.knuckleKnock()` 为 API 22、`@test`、`SystemCapability.Test.UiTest` 声明，只能作为测试驱动能力，不可用于生产手势识别。
- 源码核对未发现本应用订阅 `screenshotAppEvent` 或实现应用级指关节识别；现有标题双击仅用于 Agent 会话重命名，与笔记截图无关。
- XT2 上系统开关状态、当前系统版本的手势归属、应用前台 / ArkWeb 编辑时能否截图、单 / 双 / 三屏行为及触摸冲突仍未验。先复用系统既有截图；没有生产手势 API 依据时不新增应用级识别、截图入口或权限。API24 / XT2 验收由用户手动执行。

**2026-11-10 官方追问坐实（[QA 归档](qa/2026-11-10_指关节双击截图追问_API24.md) + 本机 SDK 复核）**：

- ✅ **API 24 无任何生产可用的指关节识别/监听接口**——本机 SDK 逐条核实：`@ohos.multimodalInput.touchEvent` 的 `SourceType` 仅 `TOUCH_SCREEN(0)/PEN(1)/TOUCH_PAD(2)`（@since 9）；`@ohos.multimodalInput.gestureEvent` 仅 `Pinch/Rotate/ThreeFingersSwipe/FourFingersSwipe/ThreeFingersTap` 五接口（@since 10/11）；官方答复确认指关节双击截屏为系统级手势，系统层识别与消费，不透传给应用，`TouchEvent.sourceType` 与 NDK `GetSourceType()/GetToolType()` 之外无扩展能力。
- ✅ **API 26 智慧手势与指关节无关**——`SmartGestureController` / `UIContext.getSmartGestureController()` / `smartGestureShortcut` 均 `@since 26.0.0`（本机 `@ohos.arkui.UIContext.d.ts` 核实），语义为「敲一敲/划一划/翻腕」隔空手势，API 24 无降级途径，不混淆。
- ⚠️ **系统行为结论（官方答复，待 XT2 实测）**：指关节截屏由系统统一识别，应用前台（含 ArkWeb 焦点编辑场景）默认生效，应用无需任何 `module.json5` 声明 / 权限 / 配置；**无公开 API 查询「指关节截屏」开关状态**，只能文字引导用户到 设置 → 辅助功能 → 快捷启动及手势 → 截屏；ArkWeb 等场景失效无官方应用侧修复方案，路径是排查系统开关 / 隐私模式，或向华为提单。
- ⚠️ 答复建议的「应用侧兜底」`screenshot.capture()` 需新增 `CUSTOM_SCREEN_CAPTURE` 权限，与 AGENTS.md 硬约束 13（非 v1.5 功能不得新增权限）冲突，未经用户拍板不采纳；`screenshot.pick()` 免权限但为系统框选 UI，`componentSnapshot` 免权限但仅截组件——均不改变 v1.33「应用零代码」的结论。
- **工程结论**：指关节双击截图完全视为系统行为，应用不做任何手势识别、不新增截图入口或权限；剩余工作仅 API24 / XT2 设备验收（系统开关状态、应用前台 / ArkWeb 焦点场景触发、折叠形态表现），归用户手动。

## P 组：系统主题变更通知（2026-10-27 本机 SDK 声明核对）

### P1 ✅ ApplicationContext 系统配置回调含颜色模式更新

本机 API 26 SDK 的 `ets/api/application/ApplicationContext.d.ts` 声明 `onSystemConfigurationUpdated(callback)` 与 `offSystemConfigurationUpdated(callback?)` 均为 Stage API `@since 24`，并要求主线程调用；其 callback 类型位于 `@ohos.app.ability.systemConfiguration.UpdatedCallback`，其中 `onColorModeUpdated(colorMode)` 明确描述为系统颜色模式更新时调用，同样 `@since 24`。`Configuration.colorMode` 与颜色模式枚举声明为 `@since 9`。因此可用于工程 API 24 上限；本声明核对不等于 API 24 / XT2 运行验收。

本版将系统回调映射到 AppStorage，再由编辑器与预览 WebView 显式同步主题。模拟器系统主题切换和 XT2 仍待正常 UI 验收；禁止把 SDK 声明当作设备实测。


## Q 组：v1.3 相册 Picker 图片读取（API 起始版本核对）

### Q1 ⚠️ Picker URI 的授权范围与 SDK 声明存在不同表述

本机 API 26 `@ohos.file.photoAccessHelper.d.ts` 声明 `PhotoViewPicker`、`PhotoSelectOptions`、`PhotoSelectResult.photoUris` 和 `PhotoAsset.displayName` 均早于 API 24；其中 `photoUris` 注释明确要求通过 `PhotoAccessHelper.getAssets()` 的临时授权使用。`getAssets()` 的通用声明带 `ohos.permission.READ_IMAGEVIDEO` 标注，但华为 Media Library 文档说明，通过 Photo Picker 访问用户明确选择的媒体可不申请图库读取权限。实现仅用 Picker URI 查询所选 `PhotoAsset`，不枚举相册，也不新增 `READ_IMAGEVIDEO`；原始 URI 不直接交给文件 API。官方 FAQ 有直接 `openSync(photoUris[0])` 的示例，与当前 SDK 对 `photoUris` 的限定不一致，因此以 SDK 声明为准。

`PhotoAsset.uri` 为媒体 URI；`fileIo.openSync(path, READ_ONLY)` 接受 URI，二者 API 起始版本均不高于 API 24。当前 `NoteImageService` 在 `getAssets()` 返回所选资产后打开资产 URI，再以 `fileIo.copyFile(sourceFd, uniqueTargetPath)` 复制到库内；`VaultAccess.writeNewBinary` 先校验非空长度，复制后逐字节比较源副本，不只比较文件大小，通过后才返回并插入 Markdown。相关代码和字节相等/冲突/失败回归见 v1.3 §6。

本机 API 26 SDK 的 `copyFile` 声明仅支持 `mode=0`，语义是覆盖并截断同名目标，没有不覆盖选项；`@since 9` 标注只证明声明层级，不证明 API 24 / XT2 运行时。沙箱侧先检查路径并为同一进程的并发导入加入序号，减少生成同名路径；这不能提供跨进程 TOCTOU 原子排他。外部目录 Native 写入使用 `O_CREAT | O_EXCL`。复制失败或字节校验失败会尽力删除本次目标；若删除本身失败，未被笔记引用的孤立文件可能留在库中，应用不扫描后自动删除附件，以免误删用户数据。API 26 图片插入 / 预览已有交互记录，API 24 / XT2 仍待验。Picker URI 授权与元数据查询的上述声明/文档差异仍按 Q1 保留。

**2026-10-27 API 26 运行复验**：`copyFile` 复制到唯一命名附件后，检查目标文件大小与源 fd 相同；第一次交互因包内编辑器 rawfile 过期而未插入 Markdown，重新打包 `web/mdeditor` 并安装后，第二次交互成功插入相对引用并在预览显示 JPEG。确认插入失败时源代码已有 `insertText`、但 rawfile 未更新；这不是 `copyFile` 失败。当前图片导入不走 `AtomicFile`；半成品清理是复制失败后的尽力删除，并不具有 AtomicFile 回滚保证。API24 / XT2 尚未实测。

来源：[Photo Picker 访问图片/视频](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-v5/component-guidelines-photoviewpicker-V5)、[图库图片选择常见问题](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/media-library-kit-faqs-0004)、[图片 Picker 预览 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/video-thumbnail-system)。

## R 组：应用反馈能力核实（2026-10-27）

### R1 ❓ Feedback Kit 独立通用 SDK 未获证实

用户转交答复的提供方已撤回其独立 Kit 说法；本机 SDK 中反馈相关占位文件无可调用签名，不能作为接入依据。自建反馈后台也不能默认与华为运营反馈后台互通。来源与边界见 [核实记录](qa/2026-10-27_应用反馈能力核实_API24.md)。

### R2 ✅ commentManager 是评分评论，声明起始 API20

本机 SDK 明确提供 showCommentDialog，但它不是普通问题反馈表单或工单接口；未登录与频率限制等情况有专用错误码。声明可用于 API24 不等于本应用运行验证。签名与官方链接见同一核实记录。

### R3 ✅ FunctionalButton.onFeedback 仅适用元服务

SDK 声明起始 API20，注释明确仅元服务可用，不能据此为当前普通 App 接线。用户最终选择邮箱方案，原生邮件能力须另行核实；本轮未做设备验证。证据见同一核实记录。

### R4 ✅ 邮件拉起接口存在；⚠️ mailto 设备匹配待验

本机 SDK 的 UIAbilityContext.startAbility Promise 签名自 API9，wantConstant 有 ACTION_SEND_TO_DATA；可作为邮件草稿方案的基础。startAbilityByType Promise 签名自 API11，必需 type/wantParam/abilityStartCallback 三参数，用户转交的两参数例子不能照抄。邮件预填与无客户端处理仍须正常设备验证；不据拉起结果宣称邮件发送/送达，不提供后台静默发送承诺。来源与实施边界见 [邮件反馈核实](qa/2026-10-27_邮件反馈拉起方式_API24.md)。

## S 组：Native libgit2 N-API 封装 PoC（2026-10-27）

### S1 ⚠️ N-API 声明可编译，API 24 设备加载待验

本机安装的 HarmonyOS Native SDK 为 API 26（26.0.0.105）。其 `sysroot/usr/include/napi/native_api.h` 声明 `napi_module_register`、`napi_create_promise`、`napi_create_async_work`、`napi_queue_async_work`、`napi_create_threadsafe_function`、`napi_call_threadsafe_function` 等 N-API 接口；线程安全函数接口起始 API10。`sysroot/usr/lib/aarch64-linux-ohos/libace_napi.z.so` 提供链接库。使用此 SDK 配置 `OHOS_COMPATIBLE_SDK_VERSION=24` 可生成 `aarch64-linux-ohos24.0.0` 编译目标，但仍以 API 26 sysroot 编译，不等于 API 24 SDK 或设备验收。

本机 `@ohos.net.http.d.ts` 的 `HttpRequestOptions.caPath` 从 API10 起可用；不设置时，SDK 声明网络栈使用系统预设 CA，并给出 `/etc/ssl/certs/cacert.pem` 路径。Native libgit2 在 HTTPS 操作前把此路径交给 libgit2/mbedTLS，`caFile` 仅作可选覆盖。API26 模拟器公开 GitHub HTTPS clone 通过；这是 Native 对系统 CA 路径的设备证据，不等同于 API24 / XT2 验收或服务商 HTTPS 认证。

2026-10-31：Native 模块已编入主 App 与 `ohosTest` HAP；API26 模拟器 `Git2Native` Hypium 9/9，包括 Native 模块加载、隔离认证、`xt2` 分支、进度、clone 字节哈希、stage/commit/fetch/push、失败清理、索引写失败保护、`.trash` 排除和非快进拒绝。当前实现没有调用 checkout，也未实现 pull：libgit2 不承诺 checkout 多文件写入/删除的整体原子性或失败/中断整库回滚；`AtomicFile` 不能包裹其原生写入。API24 / XT2、生产 App 页面端到端、AssetStoreKit 真机读令牌和真实服务商 HTTPS 认证仍待验。详见 [v0.3 验收记录](../releases/历史版本归档.md#v03-需求文档)。

## T 组：外部目录选择与持久授权（2026-10-31，v1.5 前置核实）

### T1 ✅ API 24 可以用官方 Picker 选目录
本机 `@ohos.file.picker.d.ts`：`DocumentViewPicker.select()` 自 API9；`DocumentSelectOptions.selectMode` 与 `DocumentSelectMode.FOLDER` 自 API11（syscap `FileManagement.UserFileService.FolderSelection`），均在 API 24 内。`maxSelectNumber` 注释写明目录一次只能选一个；`authMode`（since 12）注释写明只在 2-in-1 设备生效，手机上无效果，不能依赖。

> **2026-11-18 更正**：~~API 24 可以用官方 Picker 选目录~~——「可以」只对 **SDK 声明层**成立。官方《选择用户文件》明文（本机文档库核实）：**Phone 设备自 API 26.0.0 起才支持 `selectMode = FOLDER`**（此前仅 2in1）。API 24/25 Phone 上 `canIUse` 预期 false（❓ 无该档位真机，待实测），v1.5 走既有 -2「此设备不支持系统目录选择」降级；XT2（系统 API 26）不受影响。详见 [T11 2026-11-18 补记](#t11--folder-模式选择路径交互细节未记载形态不可控以真机为准2026-11-17-官方答复--xt2-实测--本机-sdk-复核) 与 [答复归档](qa/2026-11-18_模拟器FOLDER模式能力缺失_API24.md)。

### T2 ⚠️→✅ 持久授权依赖 `FILE_ACCESS_PERSIST`；2026-10-31 用户拍板申请；**2026-12-06 确认已随上架版本过审，后续版本沿用、无发布前待办**

> **2026-12-06 上架事实确认（最新结论，以此为准）**：含 `FILE_ACCESS_PERSIST` 声明的 1.9.0（versionCode 1000006）、1.12.0（1000009）等版本均已通过 AppGallery Connect 审核并成功上架——受限权限若未获批，包根本无法过审，由此反证该权限的 AGC 授权**早已完成**。1.16.0（1000013）及以后版本直接沿用既有授权，**无需重新申请、无需在发布清单中再列此项**。下方 2026-10-31 记录的「发布前必须走 AGC 三步」是当时尚未上架时的官方流程指引，作为首次申请的流程资料保留；其命令式待办语气（本节 2014 / 2018 / 2036 行）已被本确认取代。XT2（API26）实测 `SYSTEM_GRANT`/`NORMAL`，`module.json5` 声明即授予、无运行时弹窗、不依赖含 ACL 的 profile（见下方实测 ②）。
`@ohos.fileshare.d.ts` 的 `persistPermission` / `activatePermission` / `deactivatePermission` / `revokePermission` 自 API11，`checkPersistentPermission` 自 API17，全部 ≤ API 24；`OperationMode` 仅 `READ_MODE`(0b1) 与 `WRITE_MODE`(0b10) 可用（`CREATE_MODE` / `DELETE_MODE` 自 API20，超出范围）。五个接口**全部**要求权限 `ohos.permission.FILE_ACCESS_PERSIST`。持久授权存在系统数据库里，**应用或设备重启后必须调 `activatePermission()` 激活**。

**权限等级口径（两个来源，取严者执行）**：
- 官方 Restricted Permissions 文档把该权限列在受限清单内，条目 NOTE 原文：「In API version 12, the permission level of this permission is changed to normal. If the application is only for local debugging: For versions before API version 12, you still need to use this permission by following the restricted permission application method. **For API version 12 and later only, you can directly declare the permission.** If the application needs to be released to an application market: You still need to use this permission by following the restricted permission application method.」
- 官方论坛答疑（华为侧回复开发者同名提问）：该权限属「特殊情况」，等级虽降为 normal，**文档仍特殊说明须按受限权限申请方式**——即 AGC 申请权限 → 申请 profile 时勾选 → `module.json5` 声明，三步齐全才生效。
- 结论（2026-10-31 当时）：~~发布上架必须走受限权限申请（AGC 审核）~~ **【2026-12-06 更新：该申请已随 1.9.0/1.12.0 上架完成，后续版本沿用，见本节顶部确认块】**；本地调试按 NOTE 可直接声明，实测 ② 后确认本机无需含 ACL 的 profile。

**本机证据（2026-10-31）**：用户提供的调试 profile `测试profileDebug.p7b`（存于 `.local/profile-file-access-persist.p7b`，gitignore）解析结果——`type: debug`、`bundle-name: com.jxg.huaweiobsidian`（与本工程一致）、`apl: normal`、`acls.allowed-acls: ["ohos.permission.FILE_ACCESS_PERSIST"]`、`permissions: {}`、`validity` 覆盖至 2027-10-31。调试期 ACL 通道成立。

**连带变更**：`module.json5` 首次出现 `INTERNET` 之外的权限（`ohos.permission.FILE_ACCESS_PERSIST`），仓库手册硬约束 13 已按「已拍板的例外」补记。~~发布前仍需完成 AGC 受限权限申请，否则上架版本拿不到该权限~~ **【2026-12-06 更新：AGC 授权已随 1.9.0/1.12.0 上架获批，后续版本沿用，无待办】**。

**设备实测 ①（2026-10-31，API26 x86_64 模拟器 + 上述 ACL profile 签名包）**：
- `atm dump -d -p ohos.permission.FILE_ACCESS_PERSIST` → `grantMode: SYSTEM_GRANT`、`availableLevel: NORMAL`、`availableType: NORMAL`、`provisionEnable: true`、`distributedSceneEnable: false`。**即：声明即授予，运行时不需要 `requestPermissionsFromUser` 弹窗**。
- `atm dump -t -b com.jxg.huaweiobsidian` → 该权限与 `INTERNET` 同为 `grantStatus: 0`、`grantFlag: 4`（`0` = 已授予；未授权场景表现为 `-1`）。
- ⚠️ 模拟器非 XT2，且当时只用含 ACL 的 profile 测过，一度误判为「profile 必须含该权限」（见下方实测 ② 的更正）。

**设备实测 ②（2026-10-31 晚，XT2 真机 LAP-AL10 / 系统 API 26 —— 结论推翻了实测 ① 的推论）**：改用 **DevEco 自动签名的 profile（`acls` 为空数组）** 构建，仅凭 `module.json5` 里那一行声明：

```
atm dump -d -p ohos.permission.FILE_ACCESS_PERSIST
    grantMode: SYSTEM_GRANT   availableLevel: NORMAL   availableType: NORMAL   provisionEnable: true
atm dump -t -b com.jxg.huaweiobsidian
    FILE_ACCESS_PERSIST  grantStatus: 0  grantFlag: 4   ← 与 INTERNET 一致，已授予
```

**结论（以本条为准）**：在 API ≥ 12 的设备上（本 XT2 实测为 API 26），**profile 不需要包含 `FILE_ACCESS_PERSIST` 的 ACL，只需要在 `module.json5` 声明即被授予**。`provisionEnable: true` 不等于「profile 必须带权限」——实测 ① 把这个字段解释错了。`Strictly speaking`：我们在 XT2 真机上的这个文件权限已被授予。

这条更正同时意味着：**v1.5 的开发 / 真机调试不需要专门去申请含 ACL 的 debug profile**（那个 profile 反而因为证书不同源导致装不上，见 AGENTS.md 硬约束 19 附带的坑）。~~发布上架仍按上面的 AGC 三步走~~ **【2026-12-06 更新：AGC 审核已通过（1.9.0/1.12.0 上架为证），后续版本无需重走，见本节顶部确认块】**。

**残留风险**：以上均为 **API 26 设备**（模拟器 + XT2 真机）证据。目标设备兼容级别为 API 24，官方 NOTE 明确「API version 12 及以后可直接声明」，24 > 12 故预期一致；但手上没有真正只到 API 24 的设备，**不外推**，v1.5 §6.1 仍保留「待验证（需 XT2/API24）」的字样直到其完成判定跑通。

**发布链路：AGC 受限权限申请（官方流程，来源：[申请使用受限权限](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V14/declare-permissions-in-acl-V14) / [Requesting Restricted Permissions](https://developer.huawei.com/consumer/en/doc/doccenter-capabilities/declare-permissions-in-acl)）**：
1. **AGC 申请权限证书**：在 AppGallery Connect 提交受限权限申请，审核结果通过互动中心与邮件通知（官方称「within the specified review period」，Restricted Permissions 列表里多数标注 3 个工作日）。官方强调「应优先使用 Picker / 安全控件等替代方案，仅少量符合特殊场景的应用被允许申请」——本权限官方给的典型场景正是「文档编辑类应用期望历史记录里直接打开，不必再次拉起 Picker」，与本工程 v1.5 场景吻合。
2. **申请 Profile 时勾选该权限**：必须在 AGC「添加 Profile」页面申请对应受限权限，否则审核被驳回。Profile 里权限没覆盖代码使用的范围会导致签名失败或上架驳回。
3. **工程内声明**：`module.json5` 的 `requestPermissions` 声明；仅 `user_grant` 权限还需运行时弹窗（本权限实测为 `SYSTEM_GRANT`，不需要）。

- ⚠️ 官方明确：**未申请权限证书却在配置文件声明该权限，会导致应用安装失败**。本工程能安装成功，反证当前 profile 已带该权限证书。
- **上架时**：AGC 会按使用场景复核，需为每个受限权限填写权限说明并**上传视频说明使用场景**。
- **调试阶段捷径**：官方写明 DevEco Studio 自动签名会代为向 AGC 申请受限权限；本机所用含 ACL 的 debug profile 与这一机制一致。**发布阶段必须手动按上述 1–3 步重走。**

### T3 ✅ 目录 URI 不能用 `listFileSync` 枚举 —— 官方确认 + 设备实测双向坐实
**结论（2026-10-31 已闭环）**：`fs.listFile* ` 的 path 契约是「应用沙箱路径」，传 Picker 目录 URI
**必然报 13900002（ENOENT）**，官方答复确认不支持、也无公开支持计划。

SDK 契约对照（本机 `@ohos.file.fs.d.ts`）——同一个 URI 在不同接口上的命运由 `@param` 写死：

| 接口 | 行 | path 参数原文 |
| --- | --- | --- |
| `fs.open` | 2491 / 2529 / 2582 | Application sandbox path **or URI** of a file or directory |
| `fs.lstat` | 1711 / 1733 | Application sandbox path **or URI** of the file（注明 URIs can be passed since API n） |
| `fs.listFile` | 1548 起（所有重载） | Application sandbox path of the directory（**无 URI 字样**） |

XT2 实测同一时刻同串两种结果：`listFileSync(uri, {recursion:true})` → 13900002；
`openSync(uri, READ_ONLY)` → 成功拿到 fd。**所以网上「listFile 递归遍历外部目录」的社区示例无官方出处，不可依赖。**

### T4 ❓ 外部变更感知与跨应用共管没有本地证据
`fileshare` 只描述本应用视角的授权；另一款软件能否管理同一目录取决于目录所在命名空间（如 Download 公共目录），不是本 App 授予的权限。此项须选定场景后设备实测。

### T5 ✅ 三方枚举目录 URI 的唯一通路：`open` 拿 fd → Native `fdopendir`（2026-10-31 官方答复 + 设备实测）
官方答复（2026-10-31）明确：**ArkTS 侧没有基于 fd 的 readdir 语义接口，遍历入口在 Native 侧**。
三方应用、NORMAL 权限可用的完整链路：

```
DocumentViewPicker(FOLDER) → file://docs/... 目录 URI
  → fileShare.persistPermission(READ|WRITE)   → fileShare.activatePermission
  → fs.openSync(uri, READ_ONLY | OpenMode.DIR) → 目录 fd
  → Native: dup(fd) → fdopendir(dupFd) → readdir → openat(fd, 子项名) 递归
```

**XT2 实测（LAP-AL10 / API 26，hilog `ProbeRunner`）**：

| 步骤 | 结果 |
| --- | --- |
| `native_flat`（单层 `fdopendir`） | ✅ 16 条 —— 与 Picker 自报「Download 16 项」一致 |
| `native_recursive`（递归 `openat`） | ✅ 31 条，**路径含子目录前缀**（如 `com.xueqiu.hm/xxx.pdf`）→ 授权顺延到子目录得到证明 |

结论：**不存在能力缺口，产品形态不用改**（官方答复 Q5-C 明确不成立）。

实现位置：`native/vaultdir_napi`（C，`listDirByFd` / `listDirRecursiveByFd`）、
`model/VaultDirNative.ets`（ArkTS 封装 + 依赖注入）、
`ExternalDirProbeDevice.ets` 的 `DeviceVaultDirFs` / `DeviceVaultDirNative`。

两个必守的坑：
- **`fdopendir` 接管 fd 所有权** —— 必须先 `dup()`，否则 ArkTS 侧 `closeSync` 会 double close。
- **`OpenMode.READ_DIR` 不存在** —— 官方答复示例写错了，真实是 `OpenMode.DIR = 0o200000`（d.ts L199），
  开目录写 `READ_ONLY | DIR`。**这是第 4 次官方答复出现具体 API 名错误。**

Native 返回约定：相对路径**不带前导斜杠**（与 `listFileSync` 的「以 / 开头」不同），**目录项以 '/' 结尾**，
按 `endsWith('/')` 区分类型，不必再 `stat`。失败返回 `ok:false + errno` 而非抛异常 —— 抛出去 errno 会被
ArkTS 的 Error 包装吃掉。

### T6 ✅ `AtomicFile` 对外部 URI 不可用（code=-1），来自 SDK 契约而非用法错

**已定位并有 SDK 出处**：`AtomicFile(path)` 的 path 参数契约是
"Application sandbox path of the file"（d.ts L4718），**不收 URI**，
传目录 URI / 拼接的子文件 URI 都失败，实测 **code=-1**（非 BusinessError，拿不到 errno）。
官方第二轮答复确认同口径，并明确**ArkTS 侧没有面向外部目录的原子写 API**。

同一坑位的还有：`createStream`(L902/948)、`unlink`(L3455)、`rename`(L3009/3044)、
`createWatcher` —— path 全 Written as 沙箱路径。只有 `open`(L2491/2529/2582) 写的是
"Application sandbox path **or URI**"。

### T7 ✅ 外部目录的写 / 删 / 改名：**全部走 Native POSIX**（2026-10-31 第二轮答复 + 设备实测）

读写删改统一收敛到 `native/vaultdir_napi`，ArkTS 侧只负责 Picker、`fileShare`
持久化与激活、把 dirFd 传进去。**关键是全程用相对名字，不拼 URI** ——
官方明确不保证应用自拼 URI 的可用性（涉及百分号编解码）。

| 动作 | Native 实现 | 实测 |
| --- | --- | --- |
| 读笔记 | `openat(dirFd, name, O_RDONLY)` + 循环 read | ✅ |
| 原子保存 | 写 `name.<pid>.tmp` → `fsync` → `renameat(dirFd, tmp, dirFd, name)` | ✅ 76 字节写后回读一致 |
| 变短覆盖 | 同上（renameat 是整块替换，天然无残留尾部） | ✅ 76 → 7 字节，回读无旧尾 |
| 改名 | `renameat(dirFd, old, dirFd, new)` | ✅ 按新名可读 |
| 删除 | `unlinkat(dirFd, name, 0)` | ✅ 自清理成功（递归仍 31 条，未变 32） |

- **持久化 WRITE_MODE 已覆盖子树的写 / 删 / 改名，系统不再逐次弹窗确认**（答复 Q4）。
  产品层面要不要加确认对话框是 UX 选择，不是系统要求。
- `renameat` 之后对 `dirFd` 做一次 `fsync` 让目录项落盘；部分 DFS/FUSE 挂载点会返回
  `EINVAL`，此时数据本身已在 rename 前 fsync 过，**只降级为软警告，不把写判死**。
- 不使用 NDK 私有 API，只依赖 POSIX 基线 + 官方文档认可的通路，答复明确**不会因此被上架驳回**。
- **重激活后写链路仍成立**：杀进程重启 → `activatePermission` → 写 / 覆盖 / 改名 / 删除全部 ✅。

### T9 ✅ ArkTS 不做结构化类型：同构但异名的结果接口不能互传（2026-10-31 编译实测）

**现象（本机 `-Wall -Wextra` 之外的 ArkTS 编译器实测，错误码 10605030）**：
`entry/src/main/ets/model/VaultAccess.ets` 里 `throwExternalFailure(result: ExternalIoResult, ...)`
被调用时传入 `ExternalReadResult` / `ExternalBinaryResult` / `ExternalStringResult` /
`ExternalFdResult`，编译器逐条报：

```
ERROR: 10605030 ArkTS Compiler Error
Error Message: Structural typing is not supported (arkts-no-structural-typing)
```

这四者与 `ExternalIoResult` 的字段**完全一样或包含它的全部字段**（多一个 `content` / `bytes` /
`entries` / `fd` 而已），在 TS 里合法，在 ArkTS 里非法——**ArkTS 只认声名字，不看结构**。
`as ExternalIoResult` 强转能绕过，但那是把编译期检查按回去，属于技术债，不采用。

**采用的解法（语义上也更准）**：抽公共状态基接口，各结果接口 `extends` 它，抛错函数只收状态部分。

```typescript
export interface ExternalIoStatus { ok: boolean; code: number; message: string; }
export interface ExternalIoResult extends ExternalIoStatus {}
export interface ExternalReadResult extends ExternalIoStatus { content: string; }
export interface ExternalBinaryResult extends ExternalIoStatus { bytes: Uint8Array; }
export interface ExternalStringResult extends ExternalIoStatus { entries: string[]; }
export interface ExternalStatResult extends ExternalIoStatus { size: number; mtime: number; isDir: boolean; }
export interface ExternalFdResult extends ExternalIoStatus { fd: number; }

function throwExternalFailure(result: ExternalIoStatus, action: string): void { /* 只用到 code / message */ }
```

继承关系是 ArkTS 认可的兼容方式，比之一份合一字母段的胖接口（会让文本读也背一个 `bytes`）更贴近语义：
**抛错这件事本来就只关心 `ok/code/message`，不关心载荷类型**。

**连带结论**：Native 返回值在设备侧的转发层（`VaultAccessDevice.ets`）同样要守住这道线——
`.d.ts` 里的 `VaultDir*Result` 与 model 层的 `External*Result` 是两份声明，跨层赋值必须当场
`as` 到目标名（这一处是**有意为之**：`VaultAccessDevice.ets` 是全仓唯一的转译点，转译完以后
model 层再无结构类型混用）。

**校验方式**：hvigor `assembleHap` 全量编译通过（含 x86_64 与 arm64-v8a 两个 ABI 的 Native 编译），
`tools/tests` 345/345 用例通过。

**2026-11-13 补充（AtomicWrite.ets 编译实测 + scratch 探针二分）**：`Error` 本身就是这道线的
重灾区——**`extends Error` 的自定义错误类，其实例不能作为实参 / 赋值目标传给显式标注 `Error`
的形参 / 变量**，同样报 10605030：

- 触发：`fail('write', new AtomicWriteError(...))`（实参位）、`const e: Error = new AtomicWriteError(...)`
  （赋值位）；
- **不触发**的位置：`throw new 子类(...)`（既有 ZipImportError / VaultAccessError 全走这条）；
  函数**直返**（`function f(): Error { return new 子类(...); }` 探针干净）；形参未标类型
  （HEAD 已上线代码 `reject(new ProbeWriteError(...))` 合法，因为 Promise executor 参数无标注）；
- 解法（`common/AtomicWrite.ets` 落地）：加一个以 `Error` 静态类型**直返**子类实例的包装函数
  （`function atomicWriteErrorOf(error: Error): Error { const err = error as BusinessError; return new AtomicWriteError(err.message, err.code ?? -1); }`），
  调用点改走它——实参静态类型即 `Error`，语义零变化；
- 机理：ArkTS 标准库的 `Error` 声明为**接口**，`class X extends Error` 与 `Error` 之间编译器
  只能做结构兼容判断 → 被 arkts-no-structural-typing 拦截；`throw` 与直返位置不做该检查。

### T10 ✅ Native 侧补齐 15.3 需要的四个能力（2026-10-31 编译 + 既有设备通路实测）

在既有 T5（枚举）/ T7（写链路）之上补了四个方法，均走同一条「持有目录 fd + 相对名字」通路：

| 方法 | Native 实现 | 用途 | 状态 |
| --- | --- | --- | --- |
| `statByFd(fd, name)` | `fstatat(fd, name, &meta, 0)`；`name` 为空串时 `fstat(fd)` | 文件树判定目录 / 文件、15.4 授权体检看目录还在不在 | 编译通过，待设备实跑一次确认 errno |
| `mkdirByFd(fd, name)` | 逐段 `mkdirat` + `openat(O_DIRECTORY)` 进入下一段 | 写文件前备好父目录（`mkdir -p` 语义） | 同上 |
| `removeDirByFd(fd, name)` | `unlinkat(AT_REMOVEDIR)` + 递归清内容 | 删目录树；外部目录没有 `.trash`，这是真删 | 同上 |
| `readBinaryByFd(fd, name)` | `openat` + 按 `st_size` 读成 `Uint8Array` | 图片附件；走 `readFileByFd` 会因 UTF-8 编解码坏字节 | 同上 |

**编译侧踩坑（写下来防复发）**：`stat_by_fd` 里局部变量不能叫 `info` —— 与同函数的形参
`napi_callback_info info` 同名，clang 报 `redefinition of 'info' with a different type`。
局部变量统一改名 `meta`。

> **2026-11-01 实现补记（保留上表作为 2026-10-31 的初始能力记录）**：当前代码已将相对路径父目录改为逐段 `openat(O_DIRECTORY | O_NOFOLLOW)`，拒绝绝对路径、空段、`.` / `..`，避免中间目录符号链接逃出已授权根；`statByFd` 末段使用 `fstatat(..., AT_SYMLINK_NOFOLLOW)` 并标记链接，递归扫描跳过链接。二进制附件目标用 `O_CREAT | O_EXCL`，写入与 `fsync` 失败会清理本次新建目标；ArkTS 侧完成读回逐字节验证后才写 Markdown 引用。本机 API 24 Native SDK 的 `native_api.h` 声明 `napi_get_typedarray_info`，arm64-v8a Native + ArkTS HAP 编译通过；Node 回归覆盖路径 / 冲突保护。**这些是源码、单测和编译证据；本补记中的加固没有新的 XT2 / 模拟器运行时实测。**

### T8 ✅ 外部目录变更感知：没有官方方案，只能轮询

`fileIo.createWatcher` 的 path 契约是**沙箱路径**，不支持外部目录 URI；
媒体库观察者只覆盖媒体类文件，`Download` 下的 documents 目录不在范围。
→ v1.5 若要「用户在 PC 改了 md，App 自动发现」，只能自己轮询（工程建议非官方规范）：
前台可见时轮询、间隔秒级、**目录 mtime 变化才重新扫描子目录**，其余只 stat 已知文件。

来源与逐条证据见 [外部目录授权能力核实记录](qa/2026-10-31_外部目录授权能力_API24.md)、
[目录 URI 遍历答复核验](qa/2026-10-31_目录URI遍历答复核验.md) 与
[目录 URI 写链路答复核验](qa/2026-10-31_目录URI写链路答复核验.md)。
T1 / T2 / T3 / T5 / T6 / T7 / T8 均有设备实测支撑；T9 / T10 由本机编译 + 既有设备通路支撑，
尚未单独上机跑验收用例。
**所有读数来自 API 26 设备（XT2 / 模拟器），目标兼容级别为 API 24，未完成判定跑通前不外推。**

> **2026-11-01 v1.5 轮询实现选择**：页面处于前台时每 5 秒经 `VaultAccess.snapshot()` 比较可见树，并逐字读取当前打开的最多两篇笔记；路径集合变化时刷新文件树，内容变化时按编辑器是否有本地改动决定自动重载或显示冲突。实现使用现有、深度和节点数有上限的统一快照，避免为每个已知目录 / 文件分别打开关闭外部根 fd；它偏向可验证的简单性。这个具体间隔与扫描策略是工程选择，不是 HarmonyOS 官方承诺，仍需在 API24 / XT2 上观察性能与响应时间。

### T11 ✅ FOLDER 模式「选择路径」交互：细节未记载、形态不可控，以真机为准（2026-11-17 官方答复 + XT2 实测 + 本机 SDK 复核）

背景：v1.5「导入本地目录」在 XT2 真机上被反馈「钻到最深层子目录也没有确认按钮」。
官方答复（2026-11-17，3 问）+ hdc 抓屏实测 + 本机 SDK 逐字段复核，全文见
[FilePicker「选择路径」交互与形态差异](qa/2026-11-17_FilePicker_选择路径交互_API24.md)。

- ❓ **交互细节官方未记载**：「行点击选中 + 箭头展开、右上角对勾确认、无底部按钮、
  『仅可访问所选项目』提示」是系统 FilePicker 应用自身 UI，官方文档（API 参考
  《@ohos.file.picker》+ 开发指南《选择用户文件》）均不记载、不承诺。
- ⚠️ **真机与模拟器形态差异成因未记载**；已确认的机制：Picker UI 由**设备预装的系统
  FilePicker 应用**渲染、随系统版本演进，官方不保证模拟器与真机一致，并明确
  **涉及 Picker 的界面验证以真机为准**。本机 x86_64 模拟器的「我的手机」弹窗形态
  **不是规范形态**，不得据其推断真机交互（2026-11-17 本次即为教训）。
- ✅ **`DocumentSelectOptions` 无任何控制 UI 形态的参数**（弹窗/页面不可控）；字段清单
  本机 SDK 逐条复核一致：`defaultFilePathUri`(10) / `fileSuffixFilters`(10) /
  `maxSelectNumber`(10) / `selectMode`(11) / `authMode`(12，仅 2in1) /
  `multiAuthMode`(15) / `multiUriArray`(15，仅手机仅文件) / `mergeMode`(15，仅手机) /
  `isEncryptionSupported`(19，仅文件) / `allowsMulFolderSelection`(26.0.0——
  **d.ts 注释写「Only 2-in-1 devices are supported」，官方答复漏提该限制**，答复与
  SDK 错位的又一例；超出 API 24 本工程不可用)。唯一官方记载的「自定义文件选择界面」
  途径是 ArkWeb `onShowFileSelector`（Web 组件场景，不适用普通页面）。
- ✅ **XT2 实测值（2026-11-17，hdc 抓屏）**：「选择路径」独立页，左上 X、右上
  新建文件夹 + **对勾＝确认**；**点行＝选中**（浅蓝高亮 + 底部「已选中 xxx」），
  **点箭头＝展开**（展开≠选中）；**无底部确认按钮，钻多深都不会出现**——确认入口
  始终在右上角。用户「没有确认按钮」的体感由此而来，非缺陷。
- 产品侧含义：导入引导文案**不得假设固定形态**（如「点击底部确认」）；当前
  `ImportVaultDialog` 文案（「在系统选择器中选一个文件夹」）未写死形态，无需返工。

**2026-11-18 追问补记（模拟器能力缺失定性 + Phone 支持起点更正）**，答复与本机复核全文见
[模拟器 FOLDER 模式能力缺失归档](qa/2026-11-18_模拟器FOLDER模式能力缺失_API24.md)：

- ✅ **x86_64 模拟器 FilePicker 未实现 FOLDER 目录选中交互，属模拟器侧能力限制**：无公开成功案例、
  无参数可解（与 2026-11-17 `uitest` 节点树实测互证）。官方承认该类情况的依据是**通用错误码 804**
  「The capability is not supported on the emulator at this time」（本机文档库《通用错误码》原文核实，
  可能原因即「模拟器暂未实现此API，将在后续版本实现」，处理＝真机调测）；《模拟器与真机的差异》
  未记载 FilePicker 条目。
- ✅ **Phone 设备 FOLDER selectMode 支持起点 = 系统 API 26.0.0**：官方《选择用户文件》明文
  「从API版本26.0.0开始，当文件类型是FOLDER时，Phone设备支持该参数」（本机文档库核实；答复称
  此前仅 2in1，两端一致）。→ **T1「API 24 可以用」只对 SDK 声明层成立**：API 24/25 Phone 上
  `canIUse` 预期 false（❓ 无该档位真机），v1.5 走既有 -2 降级；XT2（系统 API 26）不受影响。
  产品语义：v1.5 外部库实际可用下限是「系统 API 26 的 Phone」。
- ⚠️ **`canIUse` 识别不了模拟器 Picker 缺口**：2026-11-17 模拟器会话中产品链路 canIUse 门禁放行
  （即 API26 x86_64 模拟器上为 true）、Picker 拉起，但选不了目录——`canIUse` 只识别设备 / 系统
  版本能力缺口，不识别模拟器 Picker 实现缺口；答复「canIUse 比设备类型判断更可靠」仅对前者成立。
- ⚠️ 答复口径不精确两处：「FOLDER 模式 maxSelectNumber 不生效」（指南按版本分档：23 起取消目录
  数量限制）；示例代码 `deviceInfo.productModel` 判模拟器无官方明文，不采纳，产品代码不做模拟器
  分支 mock（模拟器仅作 UI 证据、不外推）。
- 可选待办：经 DevEco 反馈入口提单，推动《模拟器与真机的差异》补记 FilePicker 条目；不阻塞 v1.5。

## U 组：减少动态效果偏好与 ArkUI 动画

### U1 ❓ `ANIMATOR_DURATION_SCALE` 不能作为系统减动效偏好的已证实接口（2026-11-01）

本机 SDK `@ohos.settings.d.ts` 声明 `settings.display.ANIMATOR_DURATION_SCALE` 自 API 7 起，且标记 deprecated since 21；Stage `settings.getValue(context, name)` 自 API 10 起。声明只描述动画时长缩放因子，没有证明其代表无障碍“减少动态效果”偏好，也没有证明系统缩放会联动 ArkUI 属性动画。官方公开资料核对范围、结论与限制见[本机 SDK 与官方文档核对记录](qa/2026-11-01_v0.10减动效SDK与官方文档核对_API24.md)。**不在 v0.10 关键路径调用该候选项；API 24 / XT2 运行行为仍未验证。**

### V1.12 预览缩放与 `PinchGesture` SDK 声明（2026-11-02）

- ✅ 本机 DevEco Studio 26.0.0.851 的 API 26 SDK `ets/component/gesture.d.ts` 声明 `PinchGestureInterface`、`onActionStart`、`onActionUpdate`、`onActionEnd` 与取消回调 `@since 7`；因此声明版本低于工程 API 24 兼容下限。源码位置与核对范围见[本机 SDK 记录](qa/2026-11-02_v1.12_预览缩放手势SDK核对_API24.md)。
- ❓ SDK 声明未说明 ArkUI `PinchGesture` 与 ArkWeb 内部滚动、DOM 触摸 / 浏览器页面缩放之间的事件仲裁。API 26 SDK 类型存在不等于 API 24 / XT2 运行通过，也不构成此交互受支持的证据。
- **当前实现只提供固定比例控件，不接入双指或 Ctrl+滚轮。** 需先在正常交互中确认滚动、缩放及系统默认缩放没有冲突；API24 / XT2 由用户手动验收。

### U2 ✅ 启动页循环动效与氛围层 API 声明核对（2026-11-13，v1.63）

- 本机 API26 SDK（`sdk/default/openharmony/ets/component/common.d.ts`、`enums.d.ts`、`canvas.d.ts`、`api/@ohos.arkui.UIContext.d.ts`）声明：`AnimateParam.iterations` 默认 1、`-1` 表示无限循环，`delay` 允许负值并从绝对时间点的状态起播（`@since 7`）；`UIContext.keyframeAnimateTo(param: KeyframeAnimateParam, keyframes: Array<KeyframeState>)` 与 `KeyframeState { duration, curve, event }` 自 API 11 起，`KeyframeAnimateParam.iterations:-1` 同样表示无限循环。均低于工程 API 24 兼容下限。
- 通用属性：`CommonMethod.blur(value, options?)`（前景模糊，`@since 7`）、`hitTestBehavior(HitTestMode)` / `HitTestMode.None`（`@since 9`）、`blendMode(BlendMode, BlendApplyType?)`（`BlendMode.MULTIPLY = 25` / `SCREEN = 15`，`@since 11`）；`CanvasRenderingContext2D.fillStyle: string | number | CanvasGradient | CanvasPattern` 与 `fillRect`（`@since 8`）。`radialGradient` / `linearGradient` 的 options 接口自 API 18 起声明，方法本身自 API 7 起。
- **v1.63 用法**：循环动效用 `keyframeAnimateTo({ iterations: -1 })` 的两 / 四段帧，终态回到起点，不用 `PlayMode.Alternate`（SDK 注释要求有限轮次奇偶匹配）；浮尘用负 `delay` 做初始相位；退出用 `animateTo({ duration: 0 })` 变更同一属性停止循环（AnimateParam 注释明载）；装饰层 `HitTestMode.None`。噪点用 Canvas 静态绘制 + 浅深两档半透明色，**未启用 `blendMode`**（浏览器 multiply / screen 的近似替代，避免离屏合成）；逐字 blur 按 [启动页设计 §6](../prototype/v2/启动页设计.md) 降级为 opacity / translate。
- ⚠️ 以上仅为 SDK 声明与静态用法核对：**负 `delay` 在无限循环下的实际起播相位、`keyframeAnimateTo` 无限循环在 API 24 / XT2 的资源占用、Canvas 噪点观感与 blur 性能均待设备目视**；自动测试与 HAP 构建不构成运行证据。系统减少动态效果偏好仍按 U1 保持未核实，v1.63 只提供组件入参 `reduceMotion`。

### U3 ✅ 启动页自定义衬线字体与去模糊浮现 API 声明核对（2026-11-13，v1.64）

- 系统字体：J-3 已核实 HarmonyOS 默认字体为 HarmonyOS Sans，SDK 仅随附 `HarmonyOS_Sans.ttf` / `HarmonyOS_Sans_Condensed.ttf`（`previewer/common/bin/fonts/`）；ArkUI 通用 `serif` 族名无对应系统衬线体，回退默认无衬线。**结论**：启动页衬线体必须注册自定义字体，不能靠 `fontFamily('serif')`。
- `UIContext.getFont(): Font`（`api/@ohos.arkui.UIContext.d.ts:4440`）→ `Font.registerFont(options: font.FontOptions)`（同文件 `:69`、`api/@ohos.font.d.ts:448`）；`FontOptions { familyName: string | Resource, familySrc: string | Resource }`，`@since 9`，`familySrc` 可传 `$rawfile(...)` 资源，`familyName` 即后续 `fontFamily` 使用的注册名。SDK 注释要求用 UIContext 版本以避免 ambiguous UI context。
- `CommonMethod.blur(value: number, options?)`（`@since 7`）可用于图标 / 逐字去模糊，值随 `@State` 在 `animateTo` 闭包内变更；`CanvasRenderingContext2D.createImageData(sw, sh)` / `putImageData(...)` 与 `ImageData.data: Uint8ClampedArray`（`@since 8`）；`markAnchor(Position)` 支持百分比锚点。`blendMode(BlendMode, BlendApplyType?)`（`@since 11`）可用但需离屏合成，启动首帧未启用。
- **v1.64 用法**：`StartupMask.aboutToAppear` 注册两档静态子集（wght 400 / 600，`OS/2.usWeightClass` 同步、内部族名改写、版权与 OFL name 记录保留）；品牌名用 Semibold family + `fontWeight(600)`，名言 / 出处 / 页脚 / 大引号用 Regular family；图标与逐字用 `.blur()` 从 6 / 8 / 6vp 消融到 0；噪点用 `ImageData` 逐 2px 块随机 alpha（浅 7% / 深 5%）；紫色极光用 `markAnchor(100%)` + `position(96%,98%)` 等效 CSS `right:4%;bottom:2%`。
- ⚠️ 仅为 SDK 声明与静态核对：**自定义字体在 API 24 / XT2 的实际加载与字形、逐字 blur 合成开销、全屏 `ImageData` 噪点的首帧耗时、`markAnchor` 百分比定位**均待设备目视；自动测试与 HAP 构建不构成运行证据。授权与再分发规则见 [v1.64 §2](../releases/历史版本归档.md#v164-需求文档)。

### U4 ✅ 显式动画起播时机：`aboutToAppear` 中动画不生效（2026-11-13，v1.64 修订）

- **官方规范（非本机推测）**：华为《显式动画 animateTo》与《易错 API 使用规范》明确「不推荐在 `aboutToAppear()` / `aboutToDisappear()` 中调用动画」——`aboutToAppear` 时自定义组件的 `build()` 尚未执行、内部组件未创建，**动画属性没有初值，无法对组件产生动画**；点名禁止 `animateTo()`、`animateToImmediately()`、`keyframeAnimateTo()`。官方给出的起播位置是组件 **`onAppear`**（示例 1 的无限循环动画即写在 `.onAppear()` 内）或 `onDidBuild`。
- 本机 API26 SDK `CommonMethod.onAppear(event: () => void): T`（`component/common.d.ts:19988`，`@since 7`）注释：「This callback may be called after the component layout and rendering process.」——即布局与渲染完成后触发，动画属性已有初值。项目内 `Index.ets` / `SettingsView.ets` / `FileTreeView.ets` 等已有 11 处 `.onAppear()` 用法，非新 API。
- **v1.63 缺陷**：`StartupAmbience.aboutToAppear()` 里直接起播极光 1.6s 淡入（`animateTo`）、三团无限漂移与 16 粒浮尘上浮（`keyframeAnimateTo`）；状态变量会被直接置为终值，但过渡 / 循环不生效 → 浅蓝极光团静止、浮尘不可见。品牌层因走 `setTimeout` 异步调度（`build()` 之后）而正常，故表现为「只有文字浮现」。自动测试只查源码存在性、HAP 构建只验编译，均无法发现运行期不生效。
- **现行口径**：氛围层所有动画 API 统一由根节点 `.onAppear()` 起播；`aboutToAppear()` 只做数据准备与 `reduceMotion` 静态终态；`ambienceStarted` / `moteStarted` 一次性守卫防止 `onAppear` 重复触发叠加无限循环。`test_startup_mask_design.mjs` 断言 `aboutToAppear` 体内不得出现动画 API（对 `StartupMask.ets` / `StartupAmbience.ets` 同时生效）。
- ⚠️ 仍需设备目视：`onAppear` 后极光淡入 / 漂移 / 浮尘是否按 22 / 27 / 31s 与 16–30s 正常播放、负 `delay` 在无限循环下的起播相位、循环动画资源占用。自动测试与构建不构成运行证据。

## V 组：应用内检测更新（AppGallery Kit `updateManager`，2026-11-02）

> 证据构成：鸿蒙官方 Agent 答复 + **本机 HMS SDK 声明逐条核对**（`sdk/default/hms/ets/api/@hms.core.appgalleryservice.updateManager.d.ts`、`kits/@kit.AppGalleryKit.d.ts`）。
> **没有任何 API 24 / XT2 运行时证据**；声明只证明接口存在、签名与起始版本。逐条来源与分歧见 [答复归档](qa/2026-11-02_应用内检测更新能力答复_API24.md)。服务 [v1.17](../releases/历史版本归档.md#v117-需求文档)。

### V1 ✅ 端侧检查更新接口存在，API 12 起，无需权限

`import { updateManager } from '@kit.AppGalleryKit'`；`updateManager.checkAppUpdate(context: common.UIAbilityContext): Promise<CheckUpdateResult>`，`@since 5.0.0(12)`、`@stagemodelonly`、`SystemCapability.AppGalleryService.Distribution.Update`。声明块内**无 `@permission`** → 现有 `INTERNET` 权限集不变（硬约束 13 不被触发）。形参只有 context，**应用侧无法注入任何请求内容**，笔记数据不可能进入该链路（硬约束 16 在架构上满足）。

### V2 ✅ 结果只有「有 / 无新版本」一个可用字段

`CheckUpdateResult.updateAvailable: UpdateAvailableCode`，枚举 `LATER_VERSION_NOT_EXIST = 0` / `LATER_VERSION_EXIST = 1`（均 `@since 5.0.0(12)`）。

### V3 ⚠️ 拿不到市场侧版本号，也不要做客户端比较

`CheckUpdateResult.versionName?` 与 `versionCode?` 是 **`@since 6.0.0(20)`** 加入的字段，SDK 注释「available only for atomic services」。官方答复称应用场景返回 `undefined` —— 方向一致但**属运行时推断，未实测**。→ **本项目不读这两个字段**：不显示目标版本号、不比较版本字符串，结论只来自 `updateAvailable`。

### V4 ✅ 更新引导用系统弹框，不自己拼市场跳转

`updateManager.showUpdateDialog(context): Promise<ShowUpdateResultCode>`，`@since 5.0.0(12)`；`ShowUpdateResultCode { SHOW_DIALOG_SUCCESS = 0, SHOW_DIALOG_FAILURE = 1 }`。弹框由系统提供、UI 不可自定义，用户确认后进入市场更新流程；未装市场时由系统侧先提示安装（答复，⚠️ 未实测）。**官方无公开市场 DeepLink scheme，禁止自拼 URL**（答复）。方向 B 备选 `productViewManager.loadProduct(context, want, callback)`（`@since 4.1.0(11)`）存在，`Want` 用法 ❓ 未核实，本版不需要。

### V5 ❓ `checkAppUpdate` 的限流阈值未记载 —— 「30 分钟」别挂错接口

`checkAppUpdate` 声明抛 `1009400006 - Time limited`，但**没有给出阈值数字**。官方答复转述的「至少 30 分钟间隔 / 每天六次」在 SDK 里挂在 **`on('updateChange')`（元服务更新监听，`@since 6.0.0(20)`）** 的 NOTE 上，不是 `checkAppUpdate` 的承诺。→ 工程做法：仅用户主动点击触发 + 应用内自建冷却，**冷却值是工程选择，不是官方保证**。

### V6 ✅ 错误码全集（`checkAppUpdate` 声明逐条命中）

`401` 参数错误、`1009400001` SA 连接、`1009400002` 请求服务、`1009400003` 网络、`1009400004` **不在前台**、`1009400005` **未同意应用市场隐私协议**、`1009400006` 限流、`1009400007` 其他。
`showUpdateDialog` 的抛错列表**不含 `1009400003`**（弹框不联网查询），两者分支要分开写。无「应用未上架」专用码 —— 未上架时按答复通常表现为「查不到更新」，⚠️ 未实测，UI 不得把它当成「已是最新版本」的确证。

### V7 ✅ 平台不提供强更通道

`CheckUpdateResult` 仅三个字段，**无强更标记**；答复引 FAQ「暂不提供」，系统弹框允许用户稍后处理。→ 「不更新不让用」只能自研阻断，本版禁止（见 v1.17 §5）。

### V8 ⚠️ 应用不得自行下载安装更新包

答复称 HarmonyOS 未向三方开放「下载更新包并触发安装」的公开 API，更新链路统一收敛到应用市场。**「SDK 中不存在」这一全称判断本轮未逐一枚举验证**，按平台惯例采纳；对本工程的实际约束只是「本版不做，且只走 V1/V4 两个接口」。

### V9 ⚠️ 新版本判定口径 = `versionCode`

答复依据是 AGC 提审提示「`versionCode` 与在架版本相同时，已安装同版本号用户无法升级到该版本」；`versionName` 仅展示。控制台侧原文本轮未核对。→ 与仓库既有发布纪律一致，作为**发布纪律**：每次发版必须抬 `versionCode`，抬 `versionName` 不抬 `versionCode` 会让更新检测静默失效。

### V10 ⚠️ 首发后可用调测证书联调整条链路

答复引官方 FAQ：先正式上架一个不含该功能的版本（`versionCode` > 1000000），之后可用调测证书在本地开发环境直接调试「检查更新 + 跳转市场更新」全链路。→ 意味着 v1.17 不必等市场上出现更高版本才拿到端到端证据。**AGC / FAQ 原文未核对，发布前复核。**

### V11 合规边界（⚠️ 条款原文未逐字核对）

- 审核禁止引导到第三方渠道下载（答复引审核指南）；我们只有市场一个渠道，天然合规。
- 新增联网检查入口建议在隐私政策补一句说明（答复标注为**推断**，非单一条款强制）；请求由系统服务发起、不携带笔记数据，风险低。核对挂在 [v1.11](../releases/历史版本归档.md#v111-需求文档) 的政策一致性项。
- 应用市场自身的更新提醒默认生效，无需开发者额外配置（答复，未在本机 AGC 核实）。

### V12 ✅ HMS Kit 在本工程可用的旁证

项目已在使用 `@kit.AgentFrameworkKit`，而该 Kit 只存在于 `sdk/default/hms/ets/kits/`（OpenHarmony SDK 的 `kits/` 无此项）。→ 引入 `@kit.AppGalleryKit` 属同类 HMS Kit，预期无需新增依赖配置；仍以实际构建通过为准。

### 仍未解决

- `checkAppUpdate` 实际限流阈值（❓ 官方未记载）。
- 检查请求逐项携带的应用 / 设备信息清单（❓ 未记载；隐私政策措辞按「会通过华为应用市场服务查询版本更新信息」处理）。
- 应用场景下 `versionName` / `versionCode` 的真实返回值（⚠️ 不采用，无需再问）。
- 未上架 / 无更新时的可辨识状态（⚠️ 需真机与发布环境实测）。


## W 组：预览缩放与 PinchGesture（2026-11-02 补录，本机 OpenHarmony SDK 声明核对）

### W1 ⚠️ 双指缩放手势接口层级满足 API 24，但 ArkWeb 内的手势竞争无结论（补录 2026-11-02）

本组是 [v1.12 需求文档](../releases/历史版本归档.md#v112-需求文档) 那轮 SDK 核对的**补录**：当时结论只写进了版本档案，`api_notes.md` 里从未落条目，而 v1.12 已按 R5 规则把链接指到这里 —— 链接因此是坏的。本轮按声明文件重新核对并补齐。

- **本机 SDK 声明**（`sdk/default/openharmony/ets/component/gesture.d.ts`，2026-11-02 重新读取）：`interface PinchGestureInterface extends GestureInterface<PinchGestureInterface>` 标注 `@since 7`、`@syscap SystemCapability.ArkUI.ArkUI.Full`；其 `onActionUpdate(event: (event: GestureEvent) => void): PinchGestureInterface` 同样 `@since 7`。声明注释给出参数语义：`fingers` 最小触发指数为 2–5（默认 2，越界回落到默认值），`distance` 为最小识别距离、单位 vp、默认 5。→ **起始版本远低于 API 24 兼容下限，声明层面无障碍。**
- **声明不能证明的事**（这条才是 v1.12 的实际卡点）：ArkWeb 组件内部的滚动、DOM 层触摸事件与 ArkUI 手势识别之间的**竞争/优先级关系**没有任何记载；`pinch` 构造器本身不在本文件的核对范围内（未单独取到 `@since`，不在此断言）。
- **状态**：⚠️ 未进入关键路径。v1.12 当前**不接入双指或 Ctrl+滚轮**，等正常交互验证与需求评估；本轮同样**没有 API 24 / XT2 运行时证据**。

## X 组：半模态面板 bindSheet（2026-11-02，v1.18 块属性面板前置核实）

### X1 ✅ bindSheet 适合作为「块属性面板」的载体，官方默认形态就是底部半屏 + 拖拽条 + 关闭图标

- **官方 API 参考**（[Sheet Transition](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-attributes-sheet-transition)，最后更新 2026-09-08）：`bindSheet(isShow, builder, options?: SheetOptions)` 自 **API 10** 起支持，仅 stage 模型、不支持路由跳转；`isShow` 自 API 10 起支持 `$$` 双向绑定（API 18 起 `!!`）。→ **起始版本远低于 API 24 兼容下限，声明层面无障碍。**
- **SheetOptions（继承 BindOptions）中与本项目相关者**：`height`（默认 `LARGE`，可取 `SheetSize.MEDIUM` / `LARGE` / `FIT_CONTENT` 或具体 Length；**底部半模态竖屏最大高度距状态栏 8vp**；设了 `detents` 时该属性失效）、`detents`（API 11+，多档位，元组首个为初始高度）、`dragBar`（控制条 / 拖拽条显隐）、`showClose`（关闭图标，默认显示）、`title`（API 11+，`SheetTitleOptions { title, subtitle }`）、`radius`（圆角）、`backgroundColor` / `maskColor` / `blurStyle`、`preferType`、`enableOutsideInteractive`、`onWillDismiss`（API 12+，可拦截关闭）。
- **本机 API 26 SDK 版本注解核对（2026-11-03）**：`ets/build-tools/ets-loader/declarations/common.d.ts` 标记 `SheetOptions.preferType` 自 API 11 起，API 11 的取值类型为 `CENTER | POPUP`，API 12 起为完整 `SheetType`；`BOTTOM / CENTER / POPUP` 枚举自 API 11 起，`SIDE / CONTENT_COVER` 自 API 20 起。因此这些声明版本均不高于工程 API 24 兼容下限。官方 [ArkUI FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-arkui-1033) 的侧边弹窗示例指定 `SheetType.SIDE`。
- **关闭方式**（官方 Modal Page Overview 对 semi-modal 的描述）：侧滑、点遮罩、点关闭按钮、下拉四种；生命周期 `onWillAppear → onAppear → onWillDisappear → onDisappear`；面板内滚动默认嵌套策略 `{Forward: PARENT_FIRST, Backward: SELF_FIRST}`。
- **两个坑**：① 未用 `$$` 双向绑定时，**拖拽关闭不会改变 `isShow` 的值**（必须 `$$`）；② 宿主节点未挂载时设 `isShow=true` **不会显示**，建议在 `onAppear` 之后再弹。
- **本项目判断**：块属性面板用 `bindSheet` 单档 `SheetSize.MEDIUM`（约半屏）+ `dragBar: true` + `showClose: true` + `title: { title: <块类型名> }`；**不用多档 `detents`** —— 它是设置面板，不需要在半屏 / 全屏之间拖拽切换，多档反而会让内容高度不确定。
- **状态**：⚠️ `preferType` 的 API 24 声明范围已由本机 API 26 SDK 版本注解核实，官方 FAQ 仅作类型用法旁证；**没有 API 24 / XT2 运行时证据**。v1.18 的 18.5 锚点 / 浮条框架、18.6 `bindSheet` 面板入口及 18.7 块级源码抽屉已有源码和自动测试；签名调试 arm64-v8a HAP 构建通过。原型 `docs/prototype/v2/index.html` 已按该形态给出 HTML 示意（顶部拖拽条、右上关闭图标、遮罩、分组列表行），**原型不能代替原生外观与设备验收**。

## Y 组：ZIP 导入解压（2026-11-06，v1.36 前置核实，本机 SDK 声明核对）

> 核对对象：`openharmony/ets/api/@ohos.zlib.d.ts`（`@kit.BasicServicesKit`）、`@ohos.file.picker.d.ts`、`@ohos.file.fs.d.ts`、`@ohos.file.statvfs.d.ts`（`@kit.CoreFileKit`）。核对存档：[qa/2026-11-06_ZIP导入解压能力_API24.md](qa/2026-11-06_ZIP导入解压能力_API24.md)。

### Y1 ✅ 逐条目 ZIP 解压方案成立（自绘解析 + `Zip.inflateInit2` Raw Deflate）

- `zlib.createZipSync(): Zip`、`Zip.inflateInit2(strm, windowBits)`、`Zip.inflate(strm, flush)`、`inflateEnd(strm)`、`ZStream` 均 **since 12** ≤ API 24；`windowBits ∈ [-15,-1]` 即 **Raw Deflate**（ZIP 条目 method 8 载荷格式），`CompressFlushMode.FINISH` / `ReturnStatus.STREAM_END` since 12。
- 自绘链路：`fs` 读字节 → 解析 EOCD + Central Directory（条目名 / 大小 / method / flag / external attributes）→ **解压前**校验全部条目（`..` 越级、绝对路径、反斜杠、盘符、加密位、symlink 模式位、ZIP64、条目数与总大小上限）→ 逐条目 raw inflate → `fs` 写临时库目录。36.5 的「解压前检测」由我方 central directory 校验满足，**不依赖系统运行时拒绝**。
- 整包兜底（非本版路线）：`zlib.decompressFile` since 9，条目名含 `../` 时抛 `900003`（API 13+），`getOriginalSize` since 12。
- `Options.pathSeparatorStrategy`（since 21）、`keepTopLevelFolder`（since 26）均 **> API 24，禁止引用**。

### Y2 ✅ 文件选择器可限定 `.zip`

- `DocumentSelectOptions.fileSuffixFilters?: Array<string>` **since 10**，格式 `'描述|.zip'`；配 `maxSelectNumber: 1`（since 10）。授权范围与时长沿用 [T 组](#t-组外部目录选择与持久授权2026-10-31v15-前置核实)与 Q 组 picker 临时 URI 结论，导入侧走「复制已授权 fd 到沙箱」链路，零新增权限。

### Y3 ✅ 取消与空间不足形态已定

- 取消：`decompressFile` 无取消参数；自绘逐条目方案在**条目间检查取消标志**即可中断，无需额外 API。
- 空间不足：`fs` 写类 API 抛 **`13900025 No space left on device`**；预检用 `statfs.getFreeSizeSync(path)` **since 10**（导出命名空间为 `statfs`，来自 `@ohos.file.statvfs`）。
- 顺序读：`fs.read` `ReadOptions { offset, length }` **since 11**；⚠️ offset 注释为「current filePointer **plus** offset」而非绝对位置，实现期以实测为准。

### Y4 ⚠️ 未核实边界（实现期单测 + 设备验收补齐）

- `Zip.inflateInit2` Raw Deflate 在 API 24 运行时的 `ZStream` 字段更新语义与错误码 `17800004/17800005` 触发形态——声明齐全但未实测；声明可编译 ≠ 解压已验收。
- API 24 / XT2 的真实 Picker `.zip` 过滤视觉与取消行为未验收。
- **实现期补充（2026-11-07，v1.36 落码，声明核对）**：随机读改用 `RandomAccessFile`（`fileIo.createRandomAccessFileSync` / `setFilePointer` / `read(buffer): Promise<number>` / readonly `filePointer`，均 `@ohos.file.fs` **since 10**），**绕开 Y3 ⚠️ 的 `fs.read` ReadOptions.offset 存疑语义**——实现不依赖该存疑行为。`ZStream` 字段按声明使用（nextIn/availableIn/totalIn/nextOut/availableOut/totalOut/dataType/adler，全可选）。设备链路封装于 `entry/src/main/ets/model/ZipImportDevice.ets`；解析 / 校验 / 解压编排在 `ZipImportService.ets`（零 `@kit`，Node 侧真实 zlib deflateRaw 交叉验证，`tools/tests/test_zip_import.mjs` 25/25），签名 HAP 构建通过。⚠️ 项不变：`17800004/17800005` 触发形态与 Picker 过滤视觉仍待 API 24 / XT2 真机验收（`docs/releases/历史版本归档.md#v136-需求文档` §6.2）。
- **✅ `ZStream` 字段更新语义已实测确认（2026-11-17，x86_64 API26 模拟器实测 + d.ts/官方 FAQ 佐证）**：`Zip.inflate` 等流式操作**不回写调用方传入的 `ZStream` 对象**——操作后读 `strm.availableOut/totalOut` 拿到的仍是**初始值**；当前真实状态必须 `await zip.getZStream()` 重取（`@ohos.zlib.d.ts:1215`，官方 FAQ「zip.deflate 压缩数据后……totalOut 都没有发生改变……每次操作完成，需要重新 getZStream() 获取最新状态」）。**踩坑记录**：`ZlibRawInflate.inflateRaw` 曾在 STREAM_END 后直接读 `strm.availableOut`（恒为初始值 `expectedSize`），完整性检查 `expectedSize - availableOut !== expectedSize` 对**所有非空 deflate 条目恒真**→ 一律误判「ZIP 数据损坏」——应用备份恢复必现「备份文件损坏或格式不完整」（备份 zip 全部 18 条目均为 method 8，首个非空条目 manifest.json 即失败），含非空笔记的 vault ZIP 导入同理必现；解压本身成功、输出 buffer 字节正确，纯检查误杀。**修复**：STREAM_END 后 `const current = await zip.getZStream();` 读 `current.availableOut`（缺省回落 0，空表不误伤；extract 的长度 + CRC32 校验仍在兜底）。修复后模拟器上导出→恢复全链路实测通过（预览 15 文件、替换恢复、重启后数据完整）。空条目（uncompressedSize 0）走提前返回不经 zlib，故 0 字节笔记库导入此前侥幸通过、掩盖了该缺陷。XT2 / API 24 真机复验仍待做（沿 Y4 原 ⚠️ 项）。
- **⚠️ 真机复验失败，availableOut 检查整体移除（2026-11-18，XT2 真机用户复测）**：用户在 XT2 真机上「ZIP 导出后再导入」仍报「格式已损坏」——getZStream 版修复在 x86_64 模拟器通过但真机不通过，说明 **`getZStream()` 返回语义随系统构建而异**（XT2 固件可能仍返回初始 `availableOut`、或该调用抛错落入 catch→corrupt；亦不排除真机装的是修复前构建，两种情形的嫌疑环节相同）。**拍板：设备层不再做任何 `availableOut` 后置检查**（`ZipImportDevice.ets` 移除 getZStream 判定，`tools/tests/test_zlib_inflate_state.mjs` 改为断言无 availableOut 判定 + 服务层校验仍在）：该检查本就冗余——`ZipImportService.extract` 对返回字节做**长度 + CRC32 双重权威校验**，比 availableOut 更强且与设备固件无关；设备层只保留 `ReturnStatus.STREAM_END` 终态要求。getZStream 的平台事实（读状态须重取）不变，但本项目不再依赖它做判定。真机后续实测结果照实回填本条。
- **✅ 用法经官方确认无误 + 自绘路线被官方背书（2026-11-23，官方答复，[归档](qa/2026-11-23_zlib流式inflate状态语义_API24.md)）**：① 本项目 `inflateInit2(-15)` + NO_FLUSH 循环 + `STREAM_END` 终态与官方《压缩与解压》指南一致（指南未要求特定 flush 值 / 分段；windowBits raw deflate 官方口径 **[-15,-8]**，-15 为标准取值——本条目此前 [-15,-1] 的口径不精确，-15 用法无影响）；② 指南写法为**每次 `inflate()` 后 `getZStream()` 逐字段拷回**再判定，原地更新语义官方未做「保证」措辞声明；③ **API 24 真机与 API 26 模拟器 `getZStream()` 返回语义差异与已知缺陷——官方「未记载」**，建议工单渠道反馈——印证 2026-11-18 拍板（不依赖 getZStream 判定）正确，官方同时明确兜底姿势 =「输出长度 + CRC32 校验为准、getZStream 仅辅助」，与本项目现状一致，**零代码改动**；④ **API ≤ 24 不存在官方逐条目 / 带进度 / 可取消的 ZIP 解压接口**（带进度回调的 `OH_Archive_*` C API since 26 且仅整包 `ExtractAllFile`），本项目「自绘容器解析 + 逐条目流式 inflate + 自行 CRC32」被确认为 API 24 约束下与官方能力对齐的合理做法，v1.36 选型不回炉；⑤ `decompressFile`：包内条目名含 `../` 抛 `900003`（API 13+）有记载，**解压前是否校验条目 CRC / 加密 ZIP 行为 / symlink 条目行为均「未记载」**——不得假设 `decompressFile` 做了完整性 / 安全性兜底；⑥ `17800004`（压缩/解压流错误，含未初始化就调流式接口）/ `17800005`（传入数据错误，数据非压缩格式 / 损坏 / 未压缩）触发条件已记载。

### Y5 ✅ `fs.utimes(path, mtime)` 可在导入后回填文件修改时间（2026-11-10，本机 SDK 声明核对）

- `@ohos.file.fs` 的 `utimes(path: string, mtime: number): void` **since 11** ≤ API 24（本机 SDK `ets/api/@ohos.file.fs.d.ts:3523` 核对）：改「最后修改时间」，`mtime` 为 Epoch **毫秒**；抛 `13900001/02/12/20/27/42`。
- **限应用沙箱路径**（声明注释原文 "Application sandbox path"）——匹配 ZIP 导入产物（沙箱库）；外部授权目录（v1.5 `VaultAccess` 外部实现）不适用，不得对外部路径调用。
- 用途（2026-11-10 拍板，需求池「ZIP 导入恢复文件 mtime」）：ZIP 导入时从 central directory 的 DOS date/time（Y1 解析器已逐条目读头部，字段就在其中）读出条目修改时间，解压写盘后 `fs.utimes` 回填——保住 v1.52 统计的写作历史（活跃日按 mtime 归日）与 v1.49 按 mtime 排序在导入库上的正确性。⚠️ DOS 时间 **2 秒精度**、**按本地时区存取**（无时区字段），跨时区迁移日粒度可能偏移一天——日级统计影响可忽略，实现期以单测锁语义。
- 同步/备份边界：`utimes` 只救「经 App ZIP 导入」的链路；绕过 App 手动拷贝文件、Git checkout（mtime=检出时刻）不经回填不保写作历史——Git 导入的 per-file 最后提交时间回填（native `utimensat` + libgit2 log）为可选二期，未排期。

## Z 组：@BuilderParam 引用传参丢失 this（2026-11-06，v1.32 弹窗闪退实测）

### Z1 ✅ 成员 @Builder 以 `this.xxx` 引用传给子组件 @BuilderParam 时，this 指向子组件实例

- 官方 FAQ `faqs-arkui-229`（「使用BuilderParam在父组件调用this的方法报错：Error message: undefined is not callable」，devecocli docs 可查）：引用式传参后 builder 体内的 `this` 是**接收方子组件**，不是定义方；事件回调与重渲染同样命中。
- 实测（x86_64 模拟器，v1.32 构建）：新建笔记弹窗重渲染 `this.selectedDir.length` 抛 `Cannot read property length of undefined`（NoteDialogs.ets:239）；删除笔记点「确认删除」`this.confirm()` 抛 `confirm is not callable, confirm is undefined`（NoteDialogs.ets:369）。`this` 实为 UtilityDialogShell 实例。
- **修复（官方解法）**：传递处箭头包裹——`content: (): void => { this.DialogContent(); }`；箭头词法绑定把 this 固定回弹窗实例。**禁止** `content: this.DialogContent` 引用式写法。
- 区分：`builder: this.MoreMenu()`（带括号的**调用求值**）不受影响；只有**不带括号的引用**才丢 this。
- 防回归：`tools/tests/test_utility_dialog_shell.mjs` 扫 5 个消费文件，断言箭头包裹且无引用式传参。

### Z2 ✅ 全局 @Builder 多参按值传参不触发动态渲染——UIUtils.makeBinding 按回调传递修复（2026-11-07，EM-B2 实测）

- 官方 arkts-builder 文档「限制」第 3 条：@Builder 传入**两个及以上参数**且未按回调传递时，**不会触发动态渲染 UI**；按引用传递只在「单参数且直接传对象字面量」时生效。全局 @Builder（非组件方法）无 this 上下文，按值实参在首次渲染固化。
- 实测（x86_64 API26 模拟器，v1.32 构建）：Z1 修复把弹窗 content/footer lambda 化后，`UtilityDialogAction`（全局 @Builder、6 参按值）的 `enabled` 不再随弹窗状态刷新——新建笔记输入合法名（「笔记名为空」hint 消失 = onChange 已提交、rawName 非空）后「创建」按钮仍禁用灰、点击无效（EM-B2）。同弹窗内 if 分支与属性表达式（hint、描述文字）照常刷新，仅嵌套全局 @Builder 调用的按值实参陈旧。Z1 之前引用式传参时整个 footer 随弹窗重建，掩盖了本条。
- **修复（官方「按回调传递参数」解法，API 20 起）**：参数类型 `Binding<boolean>`（`import { Binding, UIUtils } from '@kit.ArkUI'`），调用点 `UIUtils.makeBinding<boolean>(() => …)`，builder 体内读 `.value`；绑定自带状态跟踪，不依赖外层 @BuilderParam 的重渲染路径。附带写回调的 `MutableBinding` 可把 builder 内修改传回调用组件（本例只读未用）。
- 防回归：`test_utility_dialog_shell.mjs` 断言 4 个消费文件全部 22 处调用的 enabled 均为 makeBinding 包裹且导入 UIUtils。

### Z3 ⚠️ x86 系模拟器 IME×Web 不可输入与 API 版本无关——API26 x86_64 复现（2026-11-07，EM-C0 实测）
- 实测（Windows 本机 API26 x86_64 模拟器，v1.32 构建）：Web 编辑面（mdpreview 可编辑预览）单击 / 双击均无光标、不唤起 IME；`devecocli ui text` 与 `uitest uiInput inputText` 注入均未上屏（字数恒 0 字）；同轮新建弹窗原生 TextInput 注入两次全部正常上屏。与 L-8 的 API24 x86 表现一致。
- 对照：API26 arm64 模拟器拼音输入历史证据可用（B6）→ L-8 类限制按 CPU 架构（x86）成立，与 API 版本无关。x86 宿主上 EM-C0 探针预期「不可输入」，C 组输入类用例按 docs/testing 规则记环境阻塞。

### Z4 ✅ 子组件未装饰普通成员在父重渲染时冻结首帧——随父刷新的 UI 用 @BuilderParam 交给调用方渲染（2026-11-11，EM-J2 实测；@Prop 崩、Binding 不刷新，三版终案）
- 实测（Windows 本机 API26 x86_64 模拟器，`uitest dumpLayout` 控件树取证）：分享面板 `ShareNoteDialog` 点「知识库」范围 tab 后，`@BuilderParam content`（描述、格式行）**照常刷新**为知识库范围内容，但传给 `UtilityDialogShell` 的 `title`/`subtitle`（未装饰普通成员）**纹丝不动**——标题仍「分享笔记」、副标题仍「快速上手.md · 当前编辑内容」。shell 自身无任何被装饰状态、不重渲染，普通成员只在首帧求值一次。
- 机理：与 L-7（@Builder 按值传参快照）、Z2（全局 @Builder 多参按值固化）同一族「按值固化」，但发生在**子 @Component 的普通成员**上——父组件重渲染只重跑 @BuilderParam 闭包（其状态依赖被追踪），不会重新求值子组件构造参数里的普通成员、也不会触发子组件重渲染。
- **⚠️ @Prop 方案实测崩（第二轮）**：title/subtitle 先改 `@Prop` 单向同步——x86 模拟器跑 UiShare 用例 2 时 App died：`selectScope` 的 `animateTo` 触发 shell rerender，此刻 `@Prop` 值为 **undefined**（shell:83 `this.subtitle.length` 抛 `TypeError: Cannot read property length of undefined`；`Text(this.title)` 不抛错所以 title 是否同为 undefined 不可辨）。完整栈：selectScope → animateTo → shell rerender(147) → updateDirtyElements → shell:83。崩溃证明 @Prop 的响应式接线本身是通的（shell 确实因 selectedScope 变化而重渲染），坏的是**同步到子组件的值**在更新路径成了 undefined；该路径官方 @Prop 文档（arkts-prop）未记载。证据：`.local/uitest/20261111_003710/`。
- **⚠️ Binding 方案实测不刷新（第三轮）**：改 Z2 同款 `Binding<string>` + `UIUtils.makeBinding`（16 处调用点全包）后手动复现：点「知识库」tab 内容切换但标题**仍冻结**「分享笔记」（证据 `.local/uitest/20261111_010143/`）。机理反推：`.value` 是惰性求值，**只有在所在片段重跑时才会重新执行 lambda**——Z2 场景（UtilityDialogAction）的宿主片段会随调用方状态重跑所以有效；而这里 shell 自身无观察状态、`build` 片段永不重跑，Binding 与普通成员同样冻结。**Z2 的 Binding 模式只适用于「宿主片段会重跑」的场景，救不了无状态组件自身的片段。**
- **终修复（第三版，机理与 content 一致）**：标题区改 `@BuilderParam headerTexts`——**@BuilderParam 片段在调用方视图执行、其状态依赖注册在调用方组件上、随调用方 @State 重跑**（与 content 同机制；DialogContent 里 `Text(this.currentOption().description)` 切范围即刷新即证）。需要动态标题的调用方（ShareNoteDialog）传自己的 @Builder（状态读取写在 @Builder 体内），静态调用方不传、走 shell 默认 `DefaultHeaderTexts` 渲染普通成员。title/subtitle 回落为普通 string 成员（静态调用方用），16 处 makeBinding 包裹全部拆除。
- 防回归：`test_utility_dialog_shell.mjs` 断言 shell 有 headerTexts @BuilderParam（默认 DefaultHeaderTexts）且 build 里调用、title/subtitle 是普通 string、调用点 title/subtitle 不得 makeBinding 包裹、ShareNoteDialog 传 headerTexts 且 `Text(this.currentOption().title)` 读在 @Builder 体内；**不得退回 @Prop**（undefined 崩溃）、**不得回 Binding**（片段不重跑，冻结）；`UiShare#share_scope_segments_switch_formats` 端到端锁住「切范围后标题必刷新」。

### Z5 ✅ `Color.Transparent` = rgba(0,0,0,0)（透明黑）——animateTo 向它插值必过灰黑中途帧（2026-11-11，用户报障「切范围旧按钮闪一下」）

- **官方明载**（FAQ `faqs-arkui-1192`，devecocli docs 可查）：`Color.Transparent` 的值是 **`rgba(0,0,0,0)`**（透明黑）；`'#00FFFFFF'` 才是全透明白。该 FAQ 以 linearGradient 渐变到透明出现黑色记录了同一族问题，属性动画同样命中。
- **报障与机理（2026-11-11，XT2 用户报障）**：分享面板切范围 tab 时「点新按钮，旧按钮闪一下」。`ShareNoteDialog.selectScope` 把 `selectedScope` 变更包进 `animateTo(200ms)`（v1.25 25.13 引入），显式动画对**本轮重渲染所有属性变化**做 ARGB 四通道线性插值——旧 tab `.backgroundColor` 从 `$r('app.color.bg_card')`（浅色 #FFFFFF）过渡到 `Color.Transparent`，中途帧 ≈ `rgba(128,128,128,.5)` 半透明灰黑：白底先变灰黑再消失 =「闪一下」；新 tab 反向插值同样路过灰黑帧。深色模式 bg_card（#1D232B）本身接近黑，插值无感——**闪帧主要是浅色模式现象**。
- **修复**：未选中底色改用「与 bg_card 同 RGB、只降 alpha」的主题资源 `bg_card_transparent`（base `#00FFFFFF` / dark `#001D232B`），插值退化为纯 alpha 渐变，两主题都干净。其余 9 处 `bg_card : Color.Transparent` 三元（Index / NoteDialogs / QuickSwitcher / ImportVaultDialog / ShareImage* 等）**未包 animateTo**，瞬时切换无插值中途帧，不受影响、不强制迁移。
- 防回归：`test_share_scope_dialog.mjs` 锁 ScopeTab 用 `bg_card_transparent`、全文件无 `Color.Transparent`，且 base/dark 资源 `#00FFFFFF` / `#001D232B` 就位。修复效果待 API24 / XT2 真机目视验收。

## AA 组：系统字号缩放与模拟器形态切换（2026-11-07 官方问答 + 本机 SDK 核对）

> 背景：v1.10 基础无障碍（系统字号适配 + 形态矩阵）。问答存档：[qa/2026-11-07_系统字号缩放与模拟器形态切换_API26.md](qa/2026-11-07_系统字号缩放与模拟器形态切换_API26.md)。

### AA1 应用字体默认不跟随系统字号 —— 必须显式配置 followSystem ✅（2026-11-07 模拟器实测生效）

- **应用字体大小默认不跟随系统变化**。需在 `AppScope/resources/base/profile/configuration.json` 写 `"fontSizeScale": "followSystem"`，并在 `AppScope/app.json5` 用 `"configuration": "$profile:configuration"` 引用，fp 字号才跟随系统字号缩放。
- 配置后系统字号变化实时生效：前台 UIAbility 收到 `onConfigurationUpdate`（API 24 起另有 `onFontSizeScaleUpdated` 订阅），UI 自动重排，无需重启。
- 若调用应用侧 `setFontSizeScale` 自定义字体，则不再跟随系统，也不再触发订阅。
- 适老化适配指南建议：最大适配 1.75 倍（部分组件 2 倍），即 configuration 标签的 `fontSizeMaxScale` 建议配 1.75。
- **实测（API 26 x86_64 模拟器）**：滑条 标准→特大 后应用进程实时收到 `onFontSizeScaleUpdated`（1 → 1.45），同页文字高度精确 ×1.45；拖回标准回调恢复 1，无需重启。证据记录见 [v1.10 需求文档 §4.3](../releases/历史版本归档.md#v110-需求文档)。

### AA2 应用侧读取 / 订阅字号缩放系数的 API ✅

- `Configuration.fontSizeScale`（`context.config`）：API 10 起。
- `ApplicationContext.onSystemConfigurationUpdated`（回调含 `onFontSizeScaleUpdated`）/ `offSystemConfigurationUpdated`，`@ohos.app.ability.systemConfiguration`：API 24 起。
- `UIContext.getMaxFontScale()`：API 13 起，返回受 `fontSizeMaxScale` 约束的最大字体倍率。

### AA3 Text `maxFontScale` / `minFontScale` ⚠️ 版本记载有出入（不影响可用）

- 官方回答称 API 18 起（Text/Button/Search）；**本机 SDK `ets/component/text.d.ts` 声明两者均 `@since 12`**。均 ≤ 工程兼容上限 24，可用；差异已记录，不视为冲突。
- `maxFontScale` 范围 [1, +∞)（<1 按 1），限制系统缩放的放大上限；`minFontScale` 范围 [0,1]，限制缩小下限。
- 只约束「系统字号缩放」维度，不改显式 `fontSize` 基准：实际渲染 = fontSize × 钳制后的系统缩放系数；不设置默认不钳制（前提是 AA1 的 followSystem 已配置）。

### AA4 命令行修改系统字体大小：❓ 未记载（滑条档位已部分实测）

- hdc 与模拟器命令行均无改系统字号的记载；`settings list system/global` 也无相关键（本机核实）。**系统字号放大验证只能手动 / UI 自动化操作设置滑条**。
- **滑条档位实测（API 26 模拟器，部分）**：字体大小滑条共 5 档 —— 第 2 档「标准」= 1.0，第 5 档「特大」= 1.45（常规最大，页内提示更大字体走「关怀模式」）；第 1/3/4 档（小 / 大 / 更大?）未逐档实测。滑条 UI 值是档位索引（非倍率）。
- **UI 自动化注意**：`uitest uiInput click` 点击滑条轨道可直接跳到最近档位（tap-to-jump）；但 `drag` 注入在恢复后的设置页可能不生效（拖完全程值不变），优先用 click 跳档。

### AA5 字号缩放与显示大小是两个独立维度 ✅

- 字体大小（fontSizeScale）作用于 fp 字号；显示大小影响 vp↔px 换算（density），`window.getWindowDensityInfo()`（API 15 起）的 `systemDensity` 范围 0.5–4.0。两个滑条独立取值；布局（vp）只受显示大小影响。

### AA6 模拟器折叠形态切换命令 ✅（宿主侧 CLI）

- `Emulator -instance {模拟器名称} -foldedState {open|half-open|close}`（模拟器命令行，非 hdc shell）。双折叠 / Pura X Max 支持 `open|half-open|close`。
- ~~**三折叠设备的取值未记载**~~ → **2026-12-07 本机实测（Huawei_TripleFold，API26）：三折叠取值为 `single|double|triple`**，`open/half-open/close/folded` 均报 `Scenario simulation failed: Incorrect folding state ..., device type: triplefold`。三态窗口物理分辨率实测：single 1008×2232、double 2048×2232、triple 3184×2232（与历史 v0.2 记录一致）。切换不杀进程，应用窗口随 `windowSizeChange` 重排（A4）。

### AA7 模拟器显示尺寸切换可致渲染状态损坏（窗口整屏均匀色）⚠️（2026-11-07 实测踩到）

- 现象：模拟器显示尺寸切换（实测 3184×2232 → 2048×2232）后，WM 与 RenderService 状态不一致（RS 报物理屏 2232×3184 竖屏、SystemUI 窗口残留旧几何如 `y=-11362048`）。此后应用窗口**渲染整屏均匀色**（截图 stddev=0，只有状态栏/手势条可见），但 UI 树完整、应用进程持续绘制（chromium eglSwapBuffers 正常）、桌面等其他窗口渲染正常。
- 判别法（不要误判为应用白屏 bug）：像素统计截图（整屏 std=0 = 均匀色）+ `uitest dumpLayout` UI 树完整 + `hidumper -s RenderService -a 'screen'` 与 WindowManagerService 几何对不上 → 模拟器合成层问题。
- 恢复：`hdc shell reboot` 重启模拟器即恢复。**注意重启会把系统字号设置复位为标准**（字号实测时需重拖滑条）。
- 另：`aa start` 设置需用全名 `-a com.huawei.hmos.settings.MainAbility -b com.huawei.hmos.settings`，短名 `MainAbility` 报 10104001 ability 不存在。

## AB 组：应用启动页（startWindow 简易 / 增强，2026-11-07 官方文档核对）

> 背景：启动页重设计（v2 原型先行，见 [启动页设计](../prototype/v2/启动页设计.md)）。来源：官方文档「配置应用启动页」（本机 `devecocli docs`）+ Code Linter 规则；**未做真机 / 模拟器实测**，实测后更新状态标记。设计稿当前按「维持简易启动页」绘制，增强启动页为可选升级路线。

### AB1 启动页分简易与增强两类 ✅ 文档明确 / ⚠️ 未实测

- **简易启动页**：`module.json5` abilities 的 `startWindowIcon` + `startWindowBackground`（模板默认，即本工程现状）。图标**按实际大小居中显示，不随窗口尺寸缩放**；背景**不建议透明色**。全屏素材、需要随窗口缩放的元素不建议走简易启动页。
- **增强启动页**：同标签 `startWindow` 字段指向二级 JSON（推荐 `resources/base/profile/start_window.json`，配置 `"startWindow": "$profile:start_window"`），**API 19 起**，本工程 API 24 可用。配置 `startWindow` 后 `startWindowIcon` / `startWindowBackground` **失效**。
- FAQ 佐证：启动页图标显示异常、平板显示不全、周边白边等 FAQ 均指向「图标按实际大小显示、无自适应缩放」这一行为（faqs-ability-159 / faqs-arkui-501 / faqs-ability-119）。

### AB2 增强启动页字段 ✅ 文档明确 / ⚠️ 未实测（均 API 19 起，另注除外）

- `startWindowAppIcon`：上部图标，系统侧缩放至完全显示（保持宽高比）；展示区域尺寸由系统按窗口选取：**128vp / 192vp / 256vp 见方**。与插画同时配置时**只显示图标**。
- `startWindowIllustration`：上部插画；超出展示区等比缩小，未超出保持原尺寸。
- `startWindowBrandingImage`：底部品牌图；超出展示区等比缩小；**窗口高度不足 300vp 时隐藏**。
- `startWindowBackgroundColor`：增强背景色，填充整窗、显示层级最低、不建议透明；**如未配置则增强启动页配置整体不生效，回退简易启动页**。
- `startWindowBackgroundImage` / `startWindowBackgroundImageFit`：背景图与填充方式（`Contain` / `Cover` / `Auto` / `Fill` / `ScaleDown` / `None`，默认 `Cover`）。
- `startWindowType`（API 20 起）：`REQUIRED_SHOW` / `REQUIRED_HIDE` / `OPTIONAL_SHOW`，仅 PC/2in1 或平板的自由多窗模式下使用，默认 `REQUIRED_SHOW`。
- `startWindowColorModeType`（API 20 起）：`FOLLOW_SYSTEM` / `FOLLOW_APPLICATION`，默认跟随系统深浅色。

### AB3 启动页图片的性能约束 ✅ Code Linter 规则明确

- **启动页图片分辨率建议不超过 256×256**（`@performance/start-window-icon-check`）：启动页图片资源的解码包含在应用进程创建里，图片越大冷启动时延越长。增强启动页同样建议 jpg / png、控制分辨率。
- 本工程现状 `startIcon.png` 为 152×152，达标；重设计不得引入超限的大图启动素材。

## AC 组：RDB 全文索引（2026-11-07 官方文档与 SDK 声明核对）

来源：华为开发者文档[如何通过关系型数据库实现全文检索](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-local-database-management-64/)（页面更新于 2026-10-27，本次直接读取正文）；[OpenHarmony 官方 Tokenizer 文档](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkdata/arkts-apis-data-relationalStore-e.md)；本机 API26 SDK `openharmony/js/api/@ohos.data.relationalStore.d.ts`。工程兼容 API24；下列起始版本来自声明核对，不是 API24 / XT2 运行证据。未发起官方 Agent 问答。

### AC1 ✅ 原生 RDB 提供持久化及 FTS 建表 / 查询方案

- `relationalStore` 属于 `@kit.ArkData`；`getRdbStore` 的 Context 接入、`StoreConfig` 由系统管理数据库位置。正文索引可使用 SQL `CREATE VIRTUAL TABLE ... USING fts5(...)` 与参数绑定的 `MATCH`，不是让系统自动扫描 Markdown。
- 华为官方示例分别展示 `fts4(... tokenize=icu zh_CN)` 和 `fts5(... tokenize=customtokenizer)`。默认 FTS 内容表的示例显式插入正文；不等于使用 RDB 就必须把数据库当笔记唯一真源。
- Markdown 文件更新、改名、删除或其他应用修改后的索引同步属于应用逻辑，不能从 RDB 存在推导出自动文件索引能力。

### AC2 ✅ 中文分词与支持性检测声明均不高于 API24；⚠️ 设备支持待验

- `StoreConfig.tokenizer`、`Tokenizer.ICU_TOKENIZER` 自 API17；`Tokenizer.CUSTOM_TOKENIZER` 与 `isTokenizerSupported(tokenizer)` 自 API18。后者名称指平台自研分词器，不等同于要求应用编写 Native 插件。
- 平台自研分词器支持中文简繁体、英文和阿拉伯数字；官方提供 `customtokenizer cut_mode short_words` 的 FTS5 短词模式示例。
- 华为 FAQ 明确：FTS5 不支持 ICU；使用 ICU 中文分词需 FTS3/FTS4。FAQ 亦明确现有 ICU 和自研分词均按词条处理，**不支持中文单字检索**；不可因短词模式而承诺任意单字 / 子串命中。
- 文档与 SDK 声明证明可按此设计；XT2 的 `isTokenizerSupported` 返回值、实际中文命中、短词效果和资源占用未测。实现须检测支持性，不能编造成功或无条件选择已知不支持的分词器。

### AC3 ✅ 数据库事务与内置加密有 API≤24 声明；⚠️ 跨存储一致性仍由应用处理

- SDK 的 `StoreConfig.encrypt` 自 API9；`RdbStore.createTransaction` 自 API14。采用内置加密不等于可忽略数据库正文的分享 / 日志 / 删除边界；配置及密钥生命周期实际行为待实施验证。
- RDB 事务只协调数据库中的元信息、FTS 和待处理任务；不包含 `VaultAccess` / `AtomicFile` 的文件提交。没有依据把“保存 Markdown + 更新 RDB”描述为跨存储原子事务。
- 数据库损坏处理、升级、回收磁盘页、残留数据清除、API24 大正文容量和完整性能尚未在本项目实测；不能据数据库删行声称安全擦除，也不能把官方演示的同步查询直接当适合 UI 主线程的大库实现。

## AD 组：PDF 导出（2026-11-10，v1.53 前置核实，本机 SDK 声明核对）

来源：本机 API24 SDK `hms/ets/api/@hms.officeservice.pdfservice.d.ts`、`hms/ets/kits/@kit.PDFKit.d.ts`、`openharmony/ets/api/@ohos.print.d.ts`、`openharmony/ets/api/@ohos.data.uniformTypeDescriptor.d.ts`、`openharmony/toolchains/lib/PermissionDefinitions.json`。声明核对，非 API24 / XT2 运行证据。未发起官方 Agent 问答。

### AD1 ✅ HMS PDF Kit 可从零构建 PDF（since 5.0.0(12) ≤ API24）

- Kit 入口 `@kit.PDFKit`（导出 `pdfService` / `pdfViewManager` / `PdfView`），实现文件 `@hms.officeservice.pdfservice.d.ts`。
- 构建链（全部 since 5.0.0(12)，syscap `SystemCapability.OfficeService.PDFService.Core`，@stagemodelonly，声明无 `@permission` 标注）：
  `new pdfService.PdfDocument()` → `createDocument(width, height): boolean`（空白文档，单位 point，1 英寸 = 72 pt）→ `insertBlankPage(index, width, height): PdfPage` → `PdfPage.addImageObject(path, x, y, width, height): void`（图片文件路径，point 坐标）→ `saveDocument(path): boolean`（沙箱路径）→ `releaseDocument(): void`。
- 另有 `addTextObject(text, x, y, style)`（单段文本 + `TextStyle`，适合页码 / 页眉，不适合富文本排版）、`insertPageFromDocument`（从他文档抄页）、`deletePage` / `movePage` / `getPage` / `getPageCount`。
- 本版采用「图片→PDF」路线：逐页 JPEG 经 `addImageObject` 全幅贴页；文字为图片态（不可选中 / 复制）。

### AD2 ✅ 打印框架路线否决：新增权限且出口不受控

- `@ohos.print`（BasicServicesKit，since 10）的 `print(files: Array<string>, context): Promise<PrintTask>`（since 11）接受 `.pdf/.txt/.png/.jpg/.docx` 等沙箱文件（路径经 `fileUri.getUriFromPath` 转 URI），拉起**系统打印 UI**。
- 需要 `ohos.permission.PRINT`（PermissionDefinitions.json：system_grant、availableLevel normal、since 10、provisionEnable false）。**非 v1.5 功能新增任何权限违反硬约束 13**，且「保存为 PDF」出口未记载、不保证产出 PDF 文件。否决，不采用。

### AD3 ✅ 分享 utd：PDF 精确类型存在

- `uniformTypeDescriptor.UniformDataType.PDF = 'com.adobe.pdf'`（@ohos.data.uniformTypeDescriptor.d.ts:731）。现有 `openShareFilePreview` 统一用 `UniformDataType.FILE` 分享（ZIP 亦然）；PDF 传精确 utd 利于接收方识别。

### AD4 ⚠️ 未记载 / 待实测项（真机验收补齐）

- ~~`addImageObject` 支持的图片格式细节（本版用 JPEG，与长图链路一致）未在声明中列举，真机验证。~~
  ✅ 2026-11-18 XT2 / API24 实测：JPEG 逐页贴图导出成功（Home.pdf，7 页约 0.95MB）。
- XT2 / API24 对 `SystemCapability.OfficeService.PDFService.Core` 的设备支持未核实；实现必须 `canIUse('SystemCapability.OfficeService.PDFService.Core')` 检测，不支持时优雅降级（分享面板不显示 PDF 选项）。
- `createDocument` 后未 `insertBlankPage` 直接 `saveDocument` 的行为（空文档）未记载，不依赖。
- PDF 文件体积（逐页 JPEG 贴图）真机实测后回填。

### AD5 ✅ createDocument 自带一张初始空白页；deletePage 只摘页树不做字节回收（2026-11-11 模拟器实测）

来源：模拟器 127.0.0.1:5555（API26）真机行为取证，产物 PDF-1.7 结构逐对象解析；SDK 声明 `@hms.officeservice.pdfservice.d.ts`。非 API24 / XT2 证据，真机验收时顺带回归。

- **`createDocument(width, height)` 会自带一张初始空白页**：实测 `createDocument` 后逐图
  `insertBlankPage(i, w, h)` + `addImageObject`，1 张图产出 2 页 PDF——带图页（有
  `/Resources`+`/Contents`）+ 初始空白页（`/Resources<<>>` 无内容流）悬在文档**末尾**。
  即 `insertBlankPage(0)` 是在初始页**之前**插入。若逐页贴图前不做处理，**每本 PDF 都会
  多一张空白尾页**。
- **规避**：贴完图后按 `getPageCount() - 图片数` 的富余量删尾页：
  `deletePage(pageJpegs.length, surplus)`（`deletePage(index: number, count: number): void`，
  since 5.0.0(12)）。`surplus` 为 0 时跳过，兼容不建初始页的实现。落地：
  `entry/src/main/ets/model/NotePdfDocumentService.ets` `exportFromPageImages`。
- **`deletePage` 只把页从页树（`/Kids`）摘除，孤儿对象字节仍留在文件内**：实测删后产物
  页树 `/Count 1`、`Kids[ 5 0 R ]` 仅一页（正确），但被删页的 `n 0 obj` 及其字典字节仍在
  文件里，无人引用（PDF Kit `saveDocument` 不做垃圾回收）。读取器按页树渲染，无功能影响；
  文件体积近似不变。
- ⏭ 待真机回归：API24 / XT2 上 `createDocument` 是否同样自带初始页（用「分享 PDF → 产物
  无空白尾页」验收即可，不必解析结构）。

### AD6 ✅ addImageObject 的 y 原点在页底，顶对齐须传 页高−图高（2026-11-18 XT2 实测）

来源：XT2（API24）导出的 Home.pdf（7 页 A4，逐页 JPEG 贴图）用 PyMuPDF 解析贴图矩形；
SDK 声明 `@hms.officeservice.pdfservice.d.ts` 只写 "Y coordinate, in points"，**未记载原点**。

- **实测**：`addImageObject(path, 0, 0, w, h)` 在不满页高的页上图被精确钉在**页底**
  （贴图矩形底边 = 页底 842pt，白边留页顶）。即 y 采用 **PDF 原生坐标系：原点在
  左下、向上为正**，图占 `[y, y+h]`。
- **顶对齐**：传 `y = 页高 − 图高`（本仓 `A4_HEIGHT_PT - drawHeight`，落地
  `NotePdfExportDevice.ets exportFromPageImages`）。页图恒 ≤ 页高 → y ≥ 0，
  满足 SDK "y must be ≥ 0" 约束。
- 图满页（h = 页高）时 y=0 顶=底重合，与旧行为一致——此前满页贴图掩盖了该语义，
  2026-11-18 修复 display:contents 分页（多页笔记真出多页）后才暴露。
- 源级防回归：`tools/tests/test_pdf_pagination.mjs` 断言不得再写死 `y=0`。

### AD7 ⚠️ createPdf 的 print 媒体生效有官方记载；视口截断 / 遮挡 / fixed 三个行为点未记载（2026-11-20 官方答复 + v1.94 真机验收项）

来源：[qa/2026-11-20_PDF引擎createPdf与PDFKit渲染_API24.md](qa/2026-11-20_PDF引擎createPdf与PDFKit渲染_API24.md)
（v1.94 落码后、真机验收前的六问官方核实；本机 API 26 SDK 复核）。

- ✅ **`@media print` 在 createPdf（Chromium print 管线）下生效**：官方指南《使用Web组件保存
  前端页面为PDF》明确推荐「通过 CSS 媒体查询（@media print）优化 PDF 排序」。
- ✅ **`PdfConfiguration` 参数口径**：width/height 单位英寸（像素 = 96 × 英寸）、scale
  [0.0, 2.0] 越界钳制、边距 [0, 半页高/宽) 越界置 0、`shouldPrintBackground` 默认 false；
  官方未标注 API 24 与 26 差异，可视为一致。与 v1.94 落码取值（8.27 / 11.69 /
  `shouldPrintBackground: true`）一致。
- ❓ **三个行为点官方均未记载**，只能真机验证（即 v1.94 §2 验收项，不是新增风险）：
  ① 视口应用布局（`body{height:100%}` + `overflow:hidden` + `#content{overflow-y:auto}`）
  print 下是否截断为第一页——官方建议在 `@media print` 显式重置（v1.94 已做，见 web 侧
  `@media print` 块）；② 捕获层被父级不透明容器完全遮住时 createPdf 能否出完整内容
  （官方前提仅「Web 组件已加载且内容渲染完成」）；③ `position:fixed` 元素在产物中
  每页重复 / 仅一次 / 被裁掉的表现（v1.94 水印已改 `position: static` 规避）。
- ❓ **产物是否矢量**（可选中可搜索）与**页数 / 耗时上限**未记载——以 v1.94 真机产物解析
  （`%PDF-` + 文本对象）与实测时长回填。
- ✅ **createPdf 错误码（API 24）**：401 参数校验失败；17100001 WebviewController 未与
  Web 组件绑定（v1.94 经 `onControllerReady` 交出 controller 的做法正是规避后者）。

### AD8 ✅ PDF Kit 渲染 API 24 边界：getAreaPixelMap(12) 可用、getPixelMapWithPages(26) 不可用、`PdfPage.render` 不存在（2026-11-20 官方答复 + 本机 SDK 逐条坐实）

来源：同 [qa/2026-11-20_PDF引擎createPdf与PDFKit渲染_API24.md](qa/2026-11-20_PDF引擎createPdf与PDFKit渲染_API24.md)；
本机 API 26 SDK `hms/ets/api/@hms.officeservice.pdfservice.d.ts` 行号复核。

- ✅ `PdfPage.getAreaPixelMap(matrix, bitmapwidth, bitmapHeight, isGray, drawAnnotations):
  image.PixelMap` —— **@since 5.0.0(12)**，API 24 可用；`getAreaPixelMapWithOptions`
  （`options?: PixelOptions`）—— @since 5.1.0(18)，`PixelOptions` 同 18；整页转图
  `getPagePixelMap()` —— @since 5.0.0(12)。**预览渲染走这三个，v1.94 落地用
  `getAreaPixelMap`（`NotePdfEngineDevice.ets`）**。
- ✅ `getPixelMapWithPages(...)`（多页合并转图）—— **@since 26.0.0**，API 24 **不可用**
  （d.ts 约 :1100）；官方指南也明确多页合并转图为 26 新增。
- ✅ **`PdfPage.render` 在 SDK 中不存在**（全文件无此方法）——~~v1.94 需求文档 §3.4
  「PDF Kit `PdfPage.render()` 渲染各页」提法有误~~，实际落码即 `getAreaPixelMap`，
  无代码影响；后续文档一律用真实接口名。
- ✅ `loadDocument(path, password?, onProgress?): ParseResult` —— @since 5.0.0(12)
  （不支持重复 loadDocument）；`getPage(index)` —— @since 5.0.0(12)。
- ✅ **PDF Kit 错误码（API 24 适用）**：1011301001 pageIndices/matrices 长度不匹配、
  1011301002 页码越界、1011301003 bitmap 像素数超上限（减小宽高）、1011301004 创建
  bitmap 失败（资源不足，减少渲染页数/尺寸）、1011301005 bitmap 渲染失败（文档不完整）、
  1011301006 文档未加载（重新 loadDocument）。⚠️ 前三个与 API 26 `getPixelMapWithPages`
  关联；后三个为通用错误码，`getAreaPixelMap` 遇到按括号内步骤排查。
- 📌 官方落地建议：API 24 多页合并渲染不可用，预览逐页 `getAreaPixelMap` 或直接用
  `PdfView` 组件（since 12）——v1.94 选前者（缩略图进现有 `SharePdfPreviewDialog`，
  不引入新预览形态）。
- ✅ **🔴 2026-11-20 XT2 实测补记：动态 import 不支持 `@kit.*`，kit 一律静态 import。**
  官方《动态加载》规格表中动态 import 支持的 API 形态只有 `@system.*` / `@ohos.*` /
  `@arkui-x.*`——`@kit.*` 是编译期 d.ts 别名，运行时无此模块名。v1.94 首版
  `NotePdfEngineDevice.renderPreviewPages` 写了 `await import('@kit.PDFKit')`，XT2 真机
  点 PDF 分享报 **「cannot read property PdfDocument of undefined」**（拿到的命名空间里
  `pdfService` 为 undefined）。修复 = kit 静态 import（与 `NotePdfExportDevice` 同模式，
  `import { pdfService } from '@kit.PDFKit'`），冷启动优化不受影响——设备层文件仍由
  服务层动态 import（`./NotePdfEngineDevice`），首次导出 PDF 才加载。防线断言：
  `tools/tests/test_pdf_engine.mjs`（禁语句形态 `await import('@kit.`）。
  ⚠️ 推论：`await import('@ohos.file.fs')` 合法（`@ohos.*` 在规格表内，v1.94 真机已跑通）。
- ✅ **🔴 2026-11-21 XT2 实测补记：`PdfMatrix` 的 width/height 单位是 point，不是归一化
  [0,1]。** API 参考明确「width, height 指定图像的宽度和高度，单位为 Points」，官方
  示例传 500×500 的页面区域（`matrix.width = 500`）。v1.94 首版预览渲染把
  `matrix.width/height` 误设为 1（当成归一化坐标），XT2 真机表现：`getAreaPixelMap`
  渲染 1 平方 point 的页面白边再拉满整张位图 → **预览缩略图全空白**（分享出去的 PDF
  本身正确）。修复 = matrix 覆盖整页：x/y 归零，宽高取 `PdfPage.getWidth()/getHeight()`
  （@since 5.0.0(12)，单位 point）；位图高度按页真实宽高比推算，不写死 A4 比例。
  防线断言：`tools/tests/test_pdf_engine.mjs`（禁 `matrix.width = 1`）。
- ✅ **🔴 2026-11-21 XT2 实测补记（二）：`getAreaPixelMap` 的 bitmap 宽高与 matrix 区域
  （point）1:1 映射，不缩放。** FAQ faqs-pdf-9 原文：bitmap 小于矩形区域 → 超出部分
  **被截断**；大于区域 → 不足部分**以空白填补**；`PixelOptions`（since 18）也只有
  isGray/drawAnnotations/isTransparent，**无缩放选项**。v1.94 二版预览 bitmap 传
  300×424 < 页面 595×842 → 预览只显示页面左半、右侧内容被截（XT2 实测与规则吻合）。
  正确做法：**bitmap = ceil(页面 point 尺寸)**（A4 → 595×842 px PNG，ceil 保证 ≥ 区域
  不截内容）；缩略图清晰度由弹窗侧缩放展示，PDF Kit 侧无法提分辨率。

## AE 组：expandSafeArea 与底部系统安全区（2026-11-13）

### AE1 ✅ 屏幕底部 80px 灰条 = 系统手势条窗口（SCBGestureNavBar），~~应用内容按规范不应使用~~（该断言 2026-11-13 被官方答复推翻，见 AE2）；根 Stack 已刻意把底色画进去（2026-11-13 模拟器实测 + 错误诊断复盘 + 同日官方答复更正）

来源：用户提问（设置与关于页「为什么没顶到屏幕下沿，底部一行灰色条没用上」），API26 x86_64
Huawei TripleFold 模拟器；`hidumper -s WindowManagerService -a '-a'` 窗口取证 +
`uitest dumpLayout` 组件树取证 + 修复前后逐像素对比。非 API24 / XT2 证据，真机验收时顺带回归。

- **窗口层事实（hidumper）**：应用窗口 `huaweiobsidian0` 本身就是全屏 `[0,0,3184,2232]`
  （无需 `setWindowLayoutFullScreen`）；系统手势条窗口 `SCBGestureNavBar` 为独立系统窗口
  `[0,2152,3184,80]`、ZOrd 2200 浮在应用之上，状态栏 `SCBStatusBar` `[0,0,3184,112]`、
  ZOrd 2202。中间的白色小横条是系统 home indicator。
- **布局层事实（uitest dumpLayout）**：ArkUI 安全区避让默认生效——全部页面（工作区与次级
  页面）的组件布局都落在 `[112,2152]`，没有组件延伸进底部 80px。
- **「灰条」的真身**：`Index.ets` build() 根 Stack（`.backgroundColor(bg_page)` +
  `.expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.BOTTOM])`，注释「页面底色延伸到
  系统底部手势安全区；交互控件仍按原窗口安全区排版」）**早就**把 bg_page 画进手势条区域
  ——灰条是刻意的沉浸式底色，不是没画到的窗口底色；里面不放交互内容是设计决策
  （避免被半透明手势条遮挡/误触），不是 bug。
- ⚠️ **错误诊断复盘（防止重蹈）**：曾误判「次级视图宿主缺 expandSafeArea → 底部露出窗口
  底色灰条」，给宿主 Column 补了 `.expandSafeArea(BOTTOM)`——**修复前后逐像素完全一致**
  （多模态识别的「安全区条带」描述有诱导性，先入为主不可信）。原因：根 Stack 已负责整页
  底色延伸，宿主层再加 expandSafeArea 对像素零影响，只会让次级页面的滚动视口多出 80px、
  内容可滑进手势条下面——与应用「控件按安全区排版」的设计相悖。该改动已回退。
- **结论**：~~回答「底部灰条为什么没用上」——那是系统手势导航条专属区域，任何页面都不该
  放内容~~（**2026-11-13 官方答复推翻**：UX 标准要求可滚动内容显示在导航条下方，见 AE2 与
  [qa/2026-11-13 存档](qa/2026-11-13_手势条区域应用内容延伸_API24.md)）；应用已把手势区染成
  页面底色保证视觉连续。若未来要做沉浸阅读（内容延伸到手势条下），必须整页统一改
  （含工作区），不能只改次级页面——该工程约束仍然成立。
- ⏭ 待真机回归：XT2 / API24 上 SCBGestureNavBar 的高度与融合行为（模拟器 80px ≈ 26vp）。

### AE2 ✅ 官方答复：底部导航条区域非系统独占，UX 标准要求可滚动内容显示在小白条下方，仅固定控件需避让（2026-11-13 官方问答 + 本机 SDK 复核）

来源：[qa/2026-11-13_手势条区域应用内容延伸_API24.md](qa/2026-11-13_手势条区域应用内容延伸_API24.md)
（用户质疑「其他应用没有底部空带」后向官方求证 5 问，答复推翻 AE1 的「应用内容按规范不应使用」；
关键声明已用本机 API 26 SDK 逐条复核，全部 ≤ 24）。

- ✅ **沉浸式布局下应用内容可以渲染到小白条下方**，系统 UI（含 `SCBGestureNavBar`）浮在应用
  内容之上；官方通用应用 UX 体验标准明确要求「应用内可滚动内容需要能显示在导航条下方」，
  底部固定控件/悬浮按钮向上避让——**推荐形态：可滚动内容铺满物理下沿（小白条浮于内容之上），
  仅固定交互控件避让**（备忘录等系统应用即此形态）。
- ✅ 取高度：`getWindowAvoidArea(AvoidAreaType.TYPE_NAVIGATION_INDICATOR)`（@since 11）→
  `bottomRect.height`（px，布局 px2vp）；动态更新注册 `on('avoidAreaChange')`（@since 9，回调
  `AvoidAreaOptions { type, area }`）。本应用主窗口已全屏（AE1 hidumper 实测），无需再
  `setWindowLayoutFullScreen(true)`（@since 9）/ `setImmersiveModeEnabledState(true)`（@since 12）。
- ✅ 小白条深浅可调：`setWindowSystemBarProperties`（@since 9）的 `navigationBarColor`（@since 7）/
  `navigationBarContentColor`（@since 8）；⚠️ 仅全屏主窗口生效（分屏/悬浮窗/自由多窗不立即生效、
  2in1 不生效），XT2 待实测。
- ❓ 三折叠各展开形态的导航条高度数值**未记载**，不得硬编码 26vp，以 `avoidAreaChange` 回调为准
  （模拟器 80px ≈ 26vp 仅 x86_64 API26 观测）。
- ⚠️ `AvoidArea.visible` 无实际含义，官方明确建议避免使用；全局悬浮窗/模态窗等系统窗口取避让区
  需先 `setSystemAvoidAreaEnabled(true)`（@since 18），主窗口无需。
- 📌 对本工程的意义：当前「交互内容布局止于安全区、底部留 26vp 底色空带」**不符合官方 UX 标准**，
  属可修的产品问题；落地（列表铺满 + 固定控件避让 + 指示条配色）需版本需求承接，改动范围 =
  整页统一（呼应 AE1 回退复盘：不能只改次级页面）。

### AE3 ✅ v1.57 落地实测：expandSafeArea 加在滚动容器上即可让内容穿小白条；「固定宽高禁用」约束至少对固定宽度不成立（2026-11-13，API26 模拟器）

> v1.57（需求池 Y-01）落地时三探针实验定论；防线测试
> [`tools/tests/test_nav_indicator_immersion.mjs`](../../tools/tests/test_nav_indicator_immersion.mjs)。

- ✅ **expandSafeArea 直接加在滚动容器（Scroll）上**：组件边界、滚动视口、滚动极值（maxScroll）
  三者都延伸到窗口物理下沿（实测 Scroll bounds `[0,319][3184,2232]`，安全区下沿 2152）；
  滚动时内容渲染于小白条之下（dump 实测文本 `[2163,2232]`、条带内 5882 内容像素）。
- ✅ **滚动容器可延伸越过父容器边界**：宿主 Stack / Column 止于 2152，其内 Scroll 延伸到 2232。
- ✅ **固定宽度不阻碍 BOTTOM 方向扩展**：`width(Size.sidebarW)`（固定 vp 宽）的侧栏 Scroll
  照样延伸到 2232（底色浸入实测 F5F6F8）⚠️ 与官方 FAQ（faqs-vision-7）「不能设置固定宽高尺寸」
  的字面表述冲突——至少「固定宽度」不阻碍 bottom 方向扩展，该约束按字面理解过严。
- ✅ `layoutWeight(1)` + `width('100%')` 的 Scroll 同样生效。
- ✅ ~~未解：工作区 nav Column（固定宽 + `.animation`）expandSafeArea 不生效~~（2026-11-13
  晚间探针定论：阻断点是**宿主的 `.clip(true)`**，固定宽度与动画均无关，见 AE4）。
- ✅ 末条让位链路：EntryAbility `avoidAreaChange` TYPE_NAVIGATION_INDICATOR 分支 + 启动时
  `getWindowAvoidArea` 补发初始值 → AppStorage `navIndicatorHeightPx`（**px**），页面侧
  `@StorageProp` + `px2vp` 消费（同 keyboardInsetPx / creasePx 口径：UIAbility 早期 px2vp
  可能异常）；内容底部 padding = 既有间距 + 避让高度，滚动到底时末条完整露出小白条上方
  （实测末条止于 1933 < 2152，条带内 0 内容像素残留）。

### AE4 ✅ v1.57 57.6 落地实测：`.clip(true)` 裁掉子组件 expandSafeArea 的条带延伸；Column 扩展只在绘制层、layout dump 不可见（2026-11-13，API26 模拟器）

> 工作区（三栏笔记视图）条带收尾（需求池 Y-02）；防线测试
> [`tools/tests/test_nav_indicator_immersion.mjs`](../../tools/tests/test_nav_indicator_immersion.mjs)
> 第 4 组断言。

- ✅ **宿主 `.clip(true)` 是 expandSafeArea 失效的真实阻断点**（AE3 未解项定论）：工作区
  多屏分支 Row / 单屏分支 Stack 带 `.clip(true)` 时，子列（含 expandSafeArea）的条带延伸
  整体被裁掉，条带回落到根 Stack 铺的 bg_page；移除两处 clip 后 nav Column（bg_navigation）
  与内容 Column（bg_card）的既有 expandSafeArea 立即生效——固定宽度、`.animation`、
  `.translate` 均非阻断原因。
- ✅ **`height('100%')` 不阻碍 BOTTOM 方向扩展**：根 Stack（`height('100%')` +
  expandSafeArea）自始生效，与官方 FAQ（faqs-arkui-1103）「设置固定宽高时扩展方向仅
  TOP/START，**百分比除外**」一致；AE1 观测的「根 Stack 生效、子列不生效」差异完全由
  clip 解释。
- ✅ **Column 的安全区扩展只在绘制层**：扩展后组件在 `ui layout` dump 的 bounds 仍止于
  安全区下沿（实测 2152），**像素采样是验证条带延伸的唯一可靠手段**（Scroll 例外，AE3
  实测其 bounds 本身延伸）。
- ✅ 遮罩（半透明压暗层）也要自带 `expandSafeArea`：单屏抽屉遮罩 Column 不带时条带内
  不被压暗（内容透过小白条区域高亮）；补 `expandSafeArea([SafeAreaType.SYSTEM],
  [SafeAreaEdge.BOTTOM])` 后压暗覆盖到物理下沿（实测条带内 (162,168,176) 一致）。
- ✅ 折叠/展开（宽度动画 + translate）在 clip 移除后无残影、无条带破相（连续截图实测）；
  侧栏滚动条带底色 bg_navigation、内容区 bg_card，与上方表面无缝衔接。
- 颜色 token 实测澄清：**bg_page=#E9EDF2、bg_navigation=#F5F6F8、bg_card=#FFFFFF**
  （`entry/src/main/resources/base/element/color.json`）；此前把 #F5F6F8 当 bg_page 是误读，
  条带内观测的 `#E9EDF1` ≈ bg_page（蓝通道 ±1 为渲染噪声）。
- 机制小结：布局默认止于安全区下沿；根 Stack expandSafeArea 铺 bg_page 兜底无内容页；
  有内容的表面由各分支自带的「背景色 + expandSafeArea」连续画进条带，宿主不得 clip。

### AE5 ✅ v1.57 57.7 落地实测：固定内容压条带只能 `.offset()`；`Area` 单位是 vp；expandSafeArea 只延伸渲染边界、**滚动范围仍止于布局区下沿**（2026-11-14，API26 模拟器）

> 工作区可见文字压到物理下沿（需求池 Y-03，状态条 / 钉底簇 / 连写条）；
> 防线测试同文件第 5、6 组断言。

- ✅ **固定内容压进条带的唯一途径是 `.offset()`**（AE4「布局不进安全区」的推论）：
  状态条 / 钉底簇 / 连写条卡 `.offset({ y: navClearanceVp })` 后渲染与**命中测试同步
  位移**（点击、像素采样均确认）；下移量一律取 `navIndicatorHeightPx` 动态值。
- ✅ **`onAreaChange` 回调的 `Area.height/width` 单位是 vp（非 px）**：消费处再包
  `px2vp` 即二次换算。实测事故：两行连写条实测高 51.5vp，首版按 `px2vp(chipH)` 当
  ~18vp 用且簇 offset 钳 0 → 回收站行被压进连写条后面（真机图像素复盘定位）。
- ✅ **expandSafeArea 对 List/Scroll 只延伸渲染边界，滚动范围仍止于布局区下沿**：
  dump 里 List bounds 显示延伸到物理下沿（[0,..,2232]），但**滚动到底时末条底 =
  布局区下沿 2152 − List 底 padding**（树 303px → 末条底 1849、章节 79.5px → 2072，
  均精确实测）——AE4「Scroll bounds 本身延伸」只对 dump 可见性成立，**滚动 extent
  不延伸**；让位公式不得再叠加 navClearance（叠了即多让一个条带高度 80px）。
- ✅ 实测几何（API26 模拟器，density **2.875**——以 nav 按钮 138px=48vp、appbar
  207px=72vp、树行缩进 46px=16vp、卡内缩 34px=12vp 四组精确吻合定标，纠正早前
  px2vp=2 的错误假设）：布局区底 2152px；条带 [2152..2232]；navIndicatorHeightPx=80
  → navClearanceVp≈27.83vp；Space.s1=4vp≈11.5px；锚点：树末条底 1849=簇顶 1860−s1、
  章节末条底 2072=连写条顶 2084−s1、连写条卡底 flush 2232。
- ⚠️ **expandSafeArea 的让位公式形态无关项**：树末条底 = 簇顶 − s1 对抽屉（簇贴物理
  下沿）与嵌入（簇在连写条上方）两形态都成立，但抽屉形态未在本模拟器实测
  （triplefold 模拟器 `emulator fold` 不改显示分辨率），待 XT2 真机验收。


## AF 组：分享接收（存入笔记，2026-11-13 官方答复 + 本机 SDK 声明核对）

> 需求池「系统分享：文本/链接存入笔记」的前置核实；发送方向已在 v0.8 落地，本组只管接收方向。
> 答复与复核全文见 [qa/2026-11-13_分享接收_API24.md](qa/2026-11-13_分享接收_API24.md)。

### AF1 ✅ 接收方 = 主 UIAbility skills 声明 want action + UTD 类型，无需新 ability（2026-11-13）

- 机制：`module.json5` 现有主 UIAbility 的 `skills` 数组追加一个 skill 对象——
  `actions: ["ohos.want.action.viewData", "ohos.want.action.sendData"]` +
  `uris: [{ scheme: "file", utd: <UTD 类型>, maxFileSupported: N }]`；action 常量本机
  SDK 核实（`@ohos.ability.wantConstant.d.ts` 行 171/195：`ACTION_SEND_DATA` /
  `ACTION_VIEW_DATA`）。
- ✅ **构建期 schema 实测（2026-11-13，v1.56 落码踩到）**：打包校验 schema
  （`toolchains/modulecheck/module.json`）的 `skills[].uris[]` 项 **`scheme` 必填**
  （`required: ["scheme"]`），不带 scheme 直接 BUILD FAILED
  （`must have required property 'scheme'`）——**文本/链接记录虽无文件 URI，声明也必须带
  `scheme`**，官方答复示例对文本/链接同样用 `"scheme": "file"` + `"maxFileSupported": 1`；
  补齐后构建通过。
- `utd` 需穷举可接收类型（`general.plain-text` / `general.hyperlink`，本机
  `udmf_meta.h` 行 81/95 核实；文件类以官方 UTD 文档为准）；`maxFileSupported`
  默认 0 = 不支持，须显式设置。
- 声明后应用**自动**出现在系统分享面板推荐区，无需 AGC 配置（⚠️ 未实测）。
- `ShareExtensionAbility`（分享详情页进阶形态）存在于 SDK，本应用不采纳。

### AF2 ✅ `systemShare.getSharedData(want)` 解析接收数据，since 4.1.0(11) ≤ API24（2026-11-13）

- 本机 `@hms.collaboration.systemShare.d.ts` 核实：`getSharedData(want: Want):
  Promise<SharedData>` @since 4.1.0(11)，失败抛 `1003703001 Parse data failed`。
- 返回的 `SharedData.getRecords()` 取 `SharedRecord[]`：`utd`（必填）、`content?`
  （**文本与链接内容都在这里**，content/uri 二选一）、`uri?`（文件 URI）、`title?` /
  `description?` / `extraData?`。**不要手动解析 `want.parameters`**——承载键名未记载。
- 仅记录数超限（1003703001）时官方 FAQ 建议降级从 `want.uri` 解析链接。
- `SharedData` 上限 500 条 / 总 200KB（IPC 限制）——与发送侧 200KB 文本上限同源。

### AF3 ✅ 生命周期：冷启动 onCreate / 运行中 onNewWant，launchType 推荐 singleton（2026-11-13）

- `singleton` / `specified`：已存在实例回调 `onNewWant(want)`；`multiton`：新建实例走
  `onCreate`。两处都要接 `getSharedData` 解析逻辑。本应用主 UIAbility 即 singleton，
  无需改动。

### AF4 ✅ 分享文件 URI 是临时授权：官方做法 = 立即拷贝进本应用沙箱，无需额外权限（2026-11-13）

- 授权随应用退出/设备重启失效；接收方不能长期操作宿主沙箱文件。
- 官方路径：`fileIo.openSync(record.uri, READ_ONLY)` → 拷贝到本应用沙箱 → 使用副本；
  无需新增权限（不触碰硬约束 13 例外）。
- 与仓库硬约束 10/15 的对齐：接收侧落盘均为**新建**文件（新笔记 / 新附件），可按新建
  路径选择写入方式，对齐既有附件导入「拷贝 → 校验 → 引用，失败清理半成品」链路；
  不修改既有笔记则无 AtomicFile 诉求。

### AF5 ⚠️ 未记载 / 待实测项（落码与验收补齐）

- ~~`module.json5` skills 中 `utd` / `maxFileSupported` 的构建期 schema 校验行为未验证~~
  → ✅ 已实测（2026-11-13，v1.56 落码）：`scheme` 必填，见 AF1 构建期 schema 实测。
- 面板推荐区排序、多记录（BATCH）在接收侧的表现未记载。
- 官方示例代码三处不可照抄：`AppStorage` 单值传参丢多文件、`closeSync` 后取 `path` 的
  顺序隐患、`copyFileSync` 无校验直拷——落码按本仓库约定重写（v1.56 已按本仓库约定实现）。
- 全链路（浏览器/相册分享 → 存入笔记）待模拟器 + XT2 实测后回填 ✅。

### AF6 ✅ 注册为系统 md 文件打开方式：`general.markdown` UTD + `viewData`/`FileOpen`（2026-11-19，v1.89 核实）
- 官方「拉起文件处理类应用（startAbility）」给出文件打开类应用的声明范式：
  `skills: [{ actions: ["ohos.want.action.viewData"], uris: [{ scheme: "file", type: <UTD 或 MIME>, linkFeature: "FileOpen" }] }]`；
  `linkFeature: "FileOpen"` 必填、大小写敏感；应用被拉起后从 `want.uri` 取待打开文件 URI。本应用主 UIAbility 即入口，无需新 ability。
- ✅ **本机 modulecheck schema 实测**（`sdk/default/hms/toolchains/modulecheck/module.json`）：`skills[].uris[]` 字段集 =
  `scheme`（`required: ["scheme"]`）/ `host` / `port` / `pathStartWith` / `path` / `pathRegex` / `type` / `utd` / `maxFileSupported` / `linkFeature`。
  与 AF1（sendData 分享用 `utd`）不同：文件打开范式用 `type` + `linkFeature`；两者字段不同但都在同一 schema 内。
- ✅ **markdown UTD 存在**：本机 `openharmony/native/sysroot/usr/include/database/udmf/udmf_meta.h:711` 定义
  `#define UDMF_META_MARKDOWN "general.markdown"` @since 12（≤ API24）。
  ⚠️ 与 AH2 所记「`uniformTypeDescriptor.d.ts` 177 项枚举无 markdown」不矛盾：那份是 ArkTS 侧声明枚举，native 头文件的 `general.markdown` 未列入该枚举；
  UTD 是系统统一类型 ID，`module.json5` 的 `type` 字段按 UTD 字符串填 `general.markdown`，不走 ArkTS 枚举。
  **结论**：`type: "general.markdown"` 为首选；不要凭社区说法填 `text/markdown` / `text/x-markdown`（非官方明文，构建期可能被拒）。
- 临时授权语义沿用 AF4：`want.uri` 是临时授权，应用退出 / 重启即失效；只读预览当次读一次即渲染，不拷进沙箱长期持有，零新增权限。
- ⚠️ 待验：真机文件管理器「打开方式」列表是否出现本应用、`.md` 是否正确匹配 `general.markdown`（schema 合法 ≠ 系统关联生效），由 XT2 实测回填 v1.89 §6。

## AG 组：TextDecoder 的 BOM 语义（2026-11-15，v1.70 BOM 误报修复核实）

### AG1 ⚠️ WHATWG 与 OHOS 文档对 `ignoreBOM` 默认行为的解释相反；用等价豁免兜底，不依赖任何一边

- 现象（模拟器 hilog 实证，2026-11-15）：带 UTF-8 BOM（U+FEFF，Windows 记事本等工具产物）的
  笔记经 ArkTS `BridgeCodec.encode` b64 下发到 Web，Web 侧 `new TextDecoder().decode(bytes)`
  按 WHATWG 默认**剥掉开头 BOM** → 编辑器内容比基线少 1 字符且无脏标，`flushSave` 误判
  「内容不一致」弹恢复窗（基线 716 字符 / 编辑器 715 字符，首个差异 U+FEFF vs U+23）。
- WHATWG / Node / Chromium 口径：`TextDecoder` 默认 `ignoreBOM:false` = **解码结果丢弃开头
  U+FEFF**；`{ignoreBOM:true}` 才保留。Node 22 实测：`new TextDecoder().decode(EF BB BF 23)`
  → `"#"`；`{ignoreBOM:true}` → `"\uFEFF#"`。
- OHOS `util.TextDecoder`（API 7+；`TextDecoderOptions` 自 API 11）官方文档两处自洽但与
  WHATWG 相反：属性表「ignoreBOM 为 false 表示**解码结果包含 BOM 标记**」+ 构造说明
  「默认为 false」→ 按 OHOS 文档，默认**保留** BOM。未上机验证（⚠️）。
- 落码决策：Web 侧三处解码改 `new TextDecoder('utf-8', { ignoreBOM: true })` 无损解码
  （`web/mdeditor/src/index.ts` / `web/mdpreview/src/index.ts` / `web/shared/codec.ts`）；
  ArkTS 侧 `BridgeCodec.decode` **不动**（OHOS 语义存疑），`Index.ets` 两处保存前校验改
  `isEditorTextEquivalent`（剥前导 U+FEFF + CRLF→LF）统一豁免——两种解释下带 BOM 笔记都
  不会误弹窗。已定决策见 [v1.70 需求文档](../releases/历史版本归档.md#v170-需求文档) 70.5。
- 附带结论：`TextEncoder`（两侧）把字符串里的 U+FEFF 原样编码，不剥离；桥接下发侧无此问题。

## AH 组：统一拖放（drag & drop，2026-11-16，v1.71 落码核实）

### AH1 ✅ `allowDrop` / `onDragEnd` 的 SDK 签名（API 24，本机 SDK 声明核对）

- `common.d.ts`（`/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/component/common.d.ts`）
  `DragEvent` 区（约 20727 / 20757 行）：
  - `onDragEnd(event: DragEvent, extraParams?: string)`——**拖拽源侧**收尾回调（成功 / 取消均触发），
    第二参数为 JSON 字符串；
  - `allowDrop(value: Array<UniformDataType> | null | Array<string>)`——**落点侧**声明可接收的数据类型，
    传 `null` 表示不接受任何落点（v1.71 用它关掉 Agent 引用树的落点能力，行为与未挂属性一致）。
- ~~自定义 MIME 字符串可直接作为 `allowDrop` 数组元素（`Array<string>` 分支），不必注册
  `UniformDataType`；本仓库 `application/x-yaoshi-note-ref`（v1.58 Agent 引用树先例）与
  `application/x-xt2-note`（原型）同此口径。~~
  **（2026-11-16 API26 模拟器实测推翻——签名上确实收 `Array<string>`，但自定义串永不匹配：
  拖拽 summary 恒归一为 `ApplicationDefinedType` 桶键，`allowDrop('application/x-yaoshi-note-ref')`
  落点必被拒，实测日志 `DragDropManager onDragEnd, target data is not allowed to fall into`。
  正确口径见 AH2。）**
- ⚠️ **`allowDrop` 是渲染绑定，不是事件回调**：值依赖状态时必须让该状态参与组件重渲染
  （LazyForEach 行必须把该状态编进键值，见 L 组 faqs-arkui-219 同坑）。v1.71 因此采用
  「常量接收 + 事件回调内过滤」策略：`allowDrop` 恒为常量数组，「自身 / 子孙不允许」等
  动态规则放 `onDrop` / `onDragEnter` 里判断——代价是系统落点徽标可能仍显示（外观小瑕疵），
  换取拦截逻辑一定生效。
- ⚠️ **同一次 drop 的多个 `onDrop` 触发顺序未记载**（行 → 容器是否都触发、先后、是否冒泡均无
  文档）：v1.71 不押注顺序，按 rank（目标优先级）合并 + `setTimeout(0)` 等全部到齐后执行一次。
- ⚠️ **`onDragEnter` 阶段读 `event.getData()` 可能抛「Data not found」**（拖拽框架只在 drop 前
  保证数据可见，官方 FAQ 口径）：会话源（拖的什么）应由拖拽源 `onDragStart` / `onDragEnd`
  回调自行记录传递，落点高亮判断不得依赖 drop 前读数据。

### AH2 ✅ UDMF 应用自定义拖拽类型的匹配机制（2026-11-16，API26 模拟器实测，v1.71 修复依据）

- **`ApplicationDefinedRecord` 的 summary 键恒为 `'ApplicationDefinedType'`，与
  `applicationDefinedType` 写什么无关**：实测两次（`'ApplicationDefined.yaoshi-note-ref'` 与
  官方示例值）日志均报 `require summary: ApplicationDefinedType-<字节数>`（字节数 = rawData
  的 byte 长度，129/160 分别对应两份 JSON payload）——类型串只影响 record 自身字段，
  不改变框架匹配用的 summary 桶键。
- **`allowDrop` 匹配按 summary 桶键比对**：`allowDrop(['ApplicationDefinedType'])` 即匹配
  应用自定义拖拽（官方 UDMF 文档 `ApplicationDefinedRecord` 示例同值）；写任意私有 MIME 串
  必然 `target data is not allowed to fall into`。v1.71 修复：三处 `NOTE_REF_MIME` 常量值
  统一改 `'ApplicationDefinedType'`，实测树内移动 / 栏落点 / 日志 0 条拒收。
- **细分过滤不放类型层**（桶键无区分度）：树内 / 栏落点靠拖拽会话状态（`dragSourcePath` /
  `treeDragPath`，外来拖拽为空串自然被拒——`canDropIntoDir` / `flushPendingDragMove` 已有
  空串守卫）；Agent 落点靠 `readNoteRefText` 解 `rawData` JSON 后的 `vaultId` 校验
  （`addReference:302` 拒不同库）。`applicationDefinedType` 仍按文档要求写
  `'ApplicationDefined.'` 前缀或官方示例值（setter 对非法值行为未记载，别传裸私有串）。
- SDK 依据：`unifiedDataChannel.d.ts:1206-1228`（`applicationDefinedType` 必须
  `ApplicationDefined.` 前缀、`rawData: Uint8Array`）；UTD 枚举
  （`uniformTypeDescriptor.d.ts`，177 项全 `general.*` / `openharmony.*`）**无**
  ApplicationDefined 成员——桶键 `'ApplicationDefinedType'` 不在 UTD 枚举里，只能以字符串
  形式进 `allowDrop`。
- 编解码：`util.TextEncoder().encodeInto(str)` → `Uint8Array`、
  `util.TextDecoder().decodeToString(u8)` → `string`（SDK 签名核对）。

### AH3 ✅ ArkWeb 原生接管 Web 区域拖放（2026-11-16，API26 模拟器实测，v1.71 修复依据）

- 拖拽悬停 / 落点到 Web 组件上方时，ArkWeb 原生接管拖放事件：AceDrag 日志落点
  `TargetNode is Web`，chromium 侧 `DragDrop event DRAG_ENTER SendDragEvent enter, send
  dragdata to chromium webId:1` + `allow_op = -1` 全拒——**栏根容器的 `onDrop` 收不到
  Web 区域的 drop**，v1.71 用户实测「拖笔记进栏打开」失效的第二个根因（悬停期间目标在
  Web depth24 / Column depth16 间翻转）。
- **修复模式「拖拽会话护盾」**：拖拽源 `onDragStart` 置位状态（`@State treeDragActive`），
  栏容器 `Stack` **末位**（z 序最高）条件挂载全尺寸透明 `Column`
  （`backgroundColor(Color.Transparent)` + `allowDrop` + `onDragEnter/Leave/Drop`），
  把 Web 区域的落点抢回来；`onDragEnd` 复位撤盾。实测落点 `TargetNode is Column`（不再是
  Web），右栏标题按拖入笔记切换。
- 不适用范围：护盾只为抢 Web 落点；纯原生落点（树行、Agent 落点 TextArea）不需要。
  Agent 落点无 Web 组件，无此问题。





## AI 组：CustomDialogController 的有效范围（2026-11-18，XT2 真机实测）

来源：官方文档「自定义弹窗 (CustomDialog)」原文（devecocli docs）+ XT2 真机（LAP-AL10，API24）实测。

### AI1 ✅ CustomDialogController 仅在作为 @CustomDialog/@Component struct 成员变量、且在 @Component struct 内部定义时赋值才有效——普通类里 new 出来的 open() 静默不显示

- **官方原文**：「CustomDialogController 仅在作为 @CustomDialog 和 @Component struct 成员变量，
  且在 @Component struct 内部定义时赋值才有效」。普通 TS 类（非 struct）里创建的控制器
  没有宿主组件，open() 不抛错、不显示、无日志——**完全静默失败**。
- **XT2 真机实测（2026-11-18）**：v1.53 53.7 的 model/SharePdfPreviewFlow（普通类）在
  open() 里 new 控制器。真机点「PDF 文档」后逐页捕获**全部成功**（临时打点显示 0.5s 内
  跑完：就绪→度量→水印→分页→快照 36ms→落盘），但预览弹窗不出现、无任何报错——用户
  感知为「点 PDF 分享后什么都没有」。因 53.7 的弹窗视觉/全链验收从未做（实施总清单 ⏭
  「模拟器 / API24 XT2 待用户」），该缺陷自上线起一直存在。
- **修复**：控制器移回 ShareFlowPanel（@Component struct）成员 sharePdfPreviewCtl，
  struct 内创建与 open；SharePdfPreviewFlow 只留会话状态（openSession）、合成
  （composePdf）与清理（cleanup）。修复后 XT2 真机全链路验收通过：PDF 分享 → 分页预览
  弹窗 → 分享 PDF → 文件预览 → 系统分享面板（Home.pdf）。
- **防回归**：	ools/tests/test_pdf_pagination.mjs 源级断言——普通类不得
  
ew CustomDialogController、不得组装弹窗 builder；struct 必须持控制器成员并在
  struct 内 open。
- **推论**：任何「控制器封装进 model 层普通类」的重构设想都不可行；弹窗控制器只能住
  struct。若要 model 层复用，只复用数据与回调，控制器留在组件层。


## AJ 组：ArkWeb 过滚动模式 overScrollMode（2026-11-19，本机 SDK 声明核对）

来源：AGC UX 2.1.5.3.3 补齐（v1.84 84.3 观察项 → v1.86），本机 API24 工具链
`ets/build-tools/ets-loader/declarations/web.d.ts` 声明核对 + devecocli docs
（ArkWeb Enums / FAQ）。

### AJ1 ✅ Web 组件 overScrollMode API 11+、默认 NEVER；嵌套滚动场景建议 NEVER

- **声明**（web.d.ts，行号为本机文件）：`overScrollMode(mode: OverScrollMode): WebAttribute`
  `@since 11`（≤ API24 ✅）；JSDoc 明确 **默认值 `OverScrollMode.NEVER`**——即 Web 组件
  默认**没有**过滚动（回弹）反馈，这是正文滚动到边界无动效的根因。
- **枚举**：`NEVER = 0`（关闭）；`ALWAYS = 1`（开启，「适用于需要增强滚动反馈的场景」）。
- **嵌套滚动警告**（SDK JSDoc 原文）：Web 参与 ArkUI 嵌套滚动时「web scrolling to the edge
  will prioritize triggering the overscroll bounce effect」，建议设 `NEVER` 避免影响滚动
  交接。本仓 4 类用户可见 Web（编辑器 / 预览 ×3 / 隐私政策 / spike 页）均 100% 填充自滚动、
  不在 ArkUI Scroll 内，警告不适用。
- **落码**（v1.86）：上述 6 处 `Web(` 加 `.overScrollMode(OverScrollMode.ALWAYS)`；
  GitBridgeView（1×1 隐形 git 引擎）豁免。

### AJ2 ⚠️ 未记载 / 待实测项：overScrollMode 对内层滚动器是否生效

- 两个 Web 包的滚动都发生在**内层元素**而非文档滚动器：mdeditor 是 `.cm-scroller
  { overflow-y: auto }`（CodeMirror 6 标准结构），mdpreview 是 `#content { overflow-y: auto }`
  （body `overflow: hidden`）。官方文档对 `overScrollMode` 的描述均以「页面 / Web 组件」为
  主语，**没有记载对 HTML 内层滚动容器是否同样产生过滚动反馈**。
- XT2 真机验证结论待回填：生效 → v1.86 86.1 关闭；不生效 → 回需求池评估 Web 侧方案
  （包内实现过界动效或改文档级滚动），不在 v1.86 强行展开。
- 另：`onOverScroll`（FAQ faqs-arkweb-40）只在滚到顶 / 底触发回调（yOffset 方向判别），
  是「检测边界」而非「反馈动效」，与 overScrollMode 不是一件事。

## AK 组：Web 组件结构性重挂与 WebviewController 悬挂（2026-11-19/20，v1.85 缺陷 #2 根因闭环）

来源：AGC 拒审 2.1.2.1（对外 1.10.0）引用的「删除笔记失败」弹窗复现：XT2 真机日志
`删除失败 code=-1 message=Init error. The WebviewController must be associated with a Web
compo`（17100001），Windows x86_64 模拟器 + 真机 hilog 归档交叉定位。

### AK1 ✅ 条件分支翻转会结构性销毁重建 Web 组件；旧 controller 悬挂调用抛 17100001

- **机制**（实测，CreateNWeb 日志）：组件树中包裹 Web 的自定义组件因条件分支翻转
  （本仓 `NoteWorkspaceShell` 的 `if (isSingleScreenLayout())`）被销毁重建 → Web 组件重建
  → 生成**新 WebviewController**（NWebId 严格递增不回收）。NWebId 随 app 进程死亡重置：
  实测同日多次冷启动 {1,4}→{1,4}→{1,4}→{1,2,3,4}；同进程内 1-4 先建、重挂后 5-8 递增。
- **悬挂调用**：桥接层仍持有旧 WebviewController 时调 `runJavaScript` 抛
  `17100001 Init error. The WebviewController must be associated with a Web component`。
  该错误是**同步 JS 异常**（Error 无数字 `code` 字段）——本仓 `toastRegistryError` 的
  `typeof err?.code === 'number' ? err.code : -1` 把它显示成 `code=-1`。
- **本案触发瞬态（最优假设，日志已被配额清理不可恢复）**：EntryAbility 早期生命周期
  `px2vp` 换算异常（官方 JSDoc 明确警告早期 UIAbility 阶段换算可能不准）→ 初始断点
  瞬态错误 → `windowSizeChange` 纠正 → 单屏分支翻转。启动后 41 秒内完成重挂
  （旧 web 1-4 于启动 1 秒内创建，5-8 在重挂时创建）。
- **排除项**：渲染服务携带旧 NWebId 的假说被排除——未 bind 的桥接实例对调用静默跳过
  （`impl === undefined` 守卫），不可能抛 17100001；只有「曾 bind 旧 impl 的桥」能抛。

### AK2 ✅ 修复模式：aboutToDisappear 解绑 + bind 空位重放（Editor/Preview 双文件统一）

- 桥接层（EditorBridge / PreviewBridge 同型）三要素：
  ① `aboutToDisappear()` 里 `bridge.unbind(boundImpl)`，**带所有权校验**
  （`this.impl === impl` 才清空）——防止旧组件销毁时误清掉后挂新组件的 impl；
  ② bind 重放条件用 `impl === undefined`（**不要**用「bind 过一次」标志位）——重建后的
  新组件实例必须能把初始内容重放进新 web；
  ③ 重复 ready 守卫用**组件级** `this.impl` 判重，不走桥接层状态。
- **隐藏不阻止创建**：`visibility(Hidden)` 的 Web 照常创建 / 加载 / ready（4 个 web 全部
  CreateNWeb）；`DEFAULT_EDITOR_EXPERIENCE='simple'` 下左编辑器 web 恒隐藏但仍参与 bind。
- **调用侧防御（审核缺陷直接对策）**：mutation 成功后的「清空视图」步骤（如删除笔记后
  `readAndPush('')`）与事务本体隔离、单独 try/catch——桥接异常只降级为日志，不再把
  已成功的删除误报成「删除失败」。

### AK3 ⚠️ 隐藏 Web 偶发不投递 ready（未记载，观察项）

- 实测（23:01 冷启动，4 web）：2 个隐藏编辑器 web 只有 1 个走完 ready（41.020 只出现
  一次「重复 ready」+ 41.794 一次「桥接已建立」），2 个预览只有 1 个 ready（41.861）。
- 官方未记载隐藏 Web 的 ready 投递保证。影响：依赖 ready 重放内容的隐藏 pane 可能保持
  空白直到切换显示后触发。与 AK1 修复叠加时，新组件 bind 永不发生则内容空白但**无报错**，
  不会再现 17100001。不计缺陷，持续观察。

## AL 组：键盘避让消费点的「窗口收窄 + inset」双计数（2026-11-20，v1.85 缺陷 #3）

来源：85.1 走查发现快切（QuickSwitcher，页面 Stack 内**内联** UtilityDialogShell）键盘态
塌缩成「标题 + 搜索框」（shell 实测 396px），scope / 表头 / 结果列表全部从布局树消失。

### AL1 ✅ 模拟器键盘弹起时 windowHeightVp 与 keyboardInsetPx 双发——消费点扣减须按宿主类型分叉

- **实测**（Windows x86_64 模拟器，API 26 镜像，1008×2232）：键盘弹起时页面容器被
  WM 收窄到键盘上缘（`windowSizeChange` 触发 → `windowHeightVp` **已不含键盘区**，
  实测 ≈454vp），**同时** `avoidAreaChange(TYPE_KEYBOARD)` 仍发布 903px 的
  `keyboardInsetPx`（与 L-21 第 1662 行 2026-11-08 记的「inset≈0」不同——当期镜像行为
  已变，消费点不能假设两者互斥）。
- **双计数**：`UtilityDialogShell.dialogMaxHeight`（v1.73 为 CustomDialog 引入）把
  `keyboardInsetVp` 从**已收窄的** `windowHeightVp` 里再扣一次：(454−301)×0.86≈132vp=396px，
  与塌缩实测完全吻合。内容列 `layoutWeight(1)` 分到 0 剩余 → 列表压没。
- **按宿主分叉（修复模式）**：键盘 inset 只该从「不受页面级避让的宿主」的高度里扣——
  `setKeyboardAvoidMode` 仅对页面生效（L-21「弹窗自成一系」），**CustomDialog 宿主需要
  扣**（v1.73 语义，19 个调用方维持）；**页面 Stack 内联宿主不扣**（容器已被避让收窄 /
  真机被 OFFSET_WITH_CARET 上抬）。落地：shell 增 `layoutAvoidsKeyboard` 参数（默认
  false），唯一内联调用方快切换传 true。验证：键盘态结果行 y=1067-1121 完整可见
  （键盘顶 1348），修复前同场景仅 396px 塌缩条。
- **残留（关联观察，未修）**：模拟器上 CustomDialog 宿主（如 Git 导入弹窗）键盘态同样
  存在双计数（窗口收窄 + inset 扣减）；自然高 < 塌缩限高的短弹窗不可见影响，Git 导入
  全流程实测可用。真机（OFFSET_WITH_CARET，窗口不收窄）无此问题。
- ⚠️ **真机待验**：XT2 / API 24 上内联快切键盘态——弹窗底部是否被键盘遮、inset 报值
  （L-21 第 1671 行既有待验项的一部分）。

### AL2 ✅ web 块聚焦键盘态不走 WM 收窄而是整页上移 transform；uitest dumpLayout 丢弃被裁剪节点（2026-11-20，v1.85 疑似缺陷 #4 排除）

来源：85.1 走查疑似缺陷 #4——简单模式 web 块（contenteditable）聚焦弹键盘后，
dumpLayout 里 Appbar / 笔记路径行 / 格式栏「集体消失」，root 报 [0,112][1008,1329]。
定性：**非缺陷，工具假象**。证据链（临时插桩 `paneFilePath` / `appbarHeightVp` /
`applySimpleTextFocus` + WMSKeyboard 日志 + 逐节点坐标核算，插桩已撤）：

- **页面按全窗 2232 布局不变，不重排**：聚焦后 `appbarHeightVp`（getter，依赖
  `breakpoint` / `windowHeightVp`）零调用 = 无重渲染 = `windowSizeChange` 未触发、
  `windowHeightVp` 未变；WMS `RaiseCallingSession newCallingSessionRect: [0 0 1008 2232]`
  会话不缩窗。**与 AL1 快切场景（ArkUI TextInput 聚焦，WM 收窄 + windowHeightVp≈454vp）
  同一模拟器实测机制不同**——分叉条件（输入类型 / 镜像行为变化）未定位 ⚠️，键盘 inset
  消费点两种机制都得防。
- **避让 = 整页上移 transform**（按光标位置，实测位移 301~405px 不等）：Appbar 上移到
  负 y 被裁、路径行恰好被裁、web 平移后与可视区求交 → 报告 [2,112][1006,1329]；
  root 报的 [0,112][1008,1329] 是避让后可视内容区，不是窗口尺寸。
- **uitest dumpLayout 丢弃被裁剪/被覆盖节点**：「消失」是工具假象——ed20 里格式栏报
  [2,112][1006,216]，正是布局位 [2,413][1006,517] 上移 301px 的结果，逐节点数字吻合；
  聚焦后 `paneFilePath('left')` 插桩仍返回 'README.md'（条件为真、节点在树上）。
  `visibility(Hidden)` 子树同样不进 dump（简单模式隐藏编辑器缺席）。**排查 UI「消失」
  不能只信 dumpLayout，须结合插桩 / 截像交叉验证。**
- **残留观察（未修，v1.46 46.10 边角）**：光标块靠下时上移量大（实测 405px），把 46.10
  用户裁定上移到内容区顶部的格式栏连同路径行一起顶出可视区——编辑中格式栏不可见 /
  不可达（截像 wz_dbg1.jpeg 像素确认）。46.10 解决了「栏底停靠被键盘盖住」但引入此
  边角；是否修（反补偿 / 换停靠策略）留需求池评估。⚠️ 真机同状态（API 24，
  OFFSET_WITH_CARET）待验，未验前不外推（✅ 2026-12-02 真机已验，见下条）。
- **真机实测（2026-12-02，XT2 LAP-AL10 / API 26，v2.16 16.1 spike，简单模式
  contenteditable 光标块靠下聚焦）**：真机同为整页上移 transform（非 WM 收窄），
  位移严格按光标：光标块靠下聚焦 → 上移量 ≈ 键盘弹起高度（用户观测「面板上来多少
  页就挪多少」，格式栏连同路径行整体被顶出可视区）；光标块靠上聚焦 → 整页完全不动
  （位移 0）。**分叉判据确认：`OFFSET_WITH_CARET` 位移 = 露出光标所需量，光标已在
  键盘上缘以上则为 0**——v2.16 候选 B（web 滚动优先消化位移，把光标行滚到可视区
  上部让系统位移归零）的成立前提在真机成立。位移未取 px 数值（选型不依赖具体量值），
  需要精确量级时插桩补测。AL1（WM 收窄）与 AL2（整页上移）的触发分叉条件仍未见
  全貌（真机 TextInput 聚焦未测），键盘 inset 消费点按「两种机制都得防」收敛。
  专业模式（mdeditor）链路真机未测，随 16.2 修复一起验证。

## AM 组：多 product 双包共存（2026-11-20，构建链路实测）

来源：真机同时保留应用市场线上包与开发调试包的需求（覆盖安装报 9568286）。
本组全部为本机构建实测（hvigor 5.x / API26 SDK），非官方问答结论。

### AM1 ✅ 根 build-profile 多 product：`dev` 只需覆盖 `bundleName`

- `"products"` 数组加 `{"name": "dev", "bundleName": "com.jxg.huaweiobsidian.dev"}`；
  `modules[].targets[].applyToProducts` 需为 default / dev 各加一条映射（target 名与
  product 名不必相同）。
- `dev` product **不要**配 `resource`（`resource.directories`）：其 `[0]` 会**替换**
  AppScope 资源目录（`process-resource.js` getAppResourceDir），直接 `$string:app_name`
  未定义编译失败。应用名覆盖走 AM2。
- hvigorfile 里探测当前 product **不能用 `process.argv`**（hvigor 走 daemon，argv 无 CLI
  参数）；官方读法是 `hvigorCore.getExtraConfig().get('product')`
  （`@ohos/hvigor`，find-target-product.js 同款）。

### AM2 ✅ 模块 target `resource.directories`：替换式语义 + 先列者优先 + 按名去重

- entry 模块 `build-profile.json5` 的 target 级 `resource.directories` 是**替换式**：
  不配则默认 `src/main/resources`；配了就要列全（覆盖目录在前，`./src/main/resources`
  在后）。路径相对 entry/、必须 `./` 开头、目录必须存在
  （validateTargetCustomizeResources）。
- **同名资源 restool 按名去重，先列目录优先**：devres 在前时 `EntryAbility_label`
  唯一绑定为「曜石笔记开发版」；字节级核验（module.json `labelId` ↔ resources.index
  字符串区 id 序）确认**无重复值歧义**。调换顺序则主目录值胜出。
- 构建目录与产物全按 product 分：`entry\build\<product>\outputs\<product>\entry-<product>-<signed|unsigned>.hap`、
  `BuildProfile.ets` 在 `entry\build\<product>\generated\profile\<product>\`。
  定位脚本不要跨 product 兜底（会把 default 旧产物误报给 dev）。

### AM3 ✅ `BuildProfile.PRODUCT_NAME` 是字面量类型；dev 包设置页隐藏检查更新

- 生成的 `PRODUCT_NAME` 常量是字面量类型（`'default'`），与 `'dev'` 直接 `!==` 比较报
  no-overlap 编译错；先赋给 `string` 成员再比较。
- dev 包不上 AGC，设置页「检查更新」组用 `productNameOfBuild !== 'dev'` 守卫隐藏。
- 签名分流：hvigorfile 按 product 选 `.local/dev-signing.json`（dev 包名单独申请的
  调试 p7b；调试 p7b 绑定 bundle-name，不能复用线上包的）。
  `-Product dev` 与 `-Release` 互斥（上架只有 default）。
- ⚠️ 真机双包并装 + 桌面名显示待用户完成 AGC 前置后验收。

## AN 组：华为云空间同步 = Core File Kit 端云文件协同（2026-11-21 官方答复 + 本机 SDK/文档库复核）

来源：需求池 C 节「华为云空间同步」API 24 前置核实（`open_questions.md` Q8 并列候选）。
答复与逐条复核证据见 [qa/2026-11-21_云空间端云文件协同_API24.md](qa/2026-11-21_云空间端云文件协同_API24.md)。

### AN1 ✅ 官方路径 = 端云文件协同，不是 Drive Kit

- HarmonyOS 应用接入华为云空间的官方路径是 **Core File Kit 端云文件协同**：笔记库放
  `context.cloudFileDir`（`/data/storage/el2/cloud`，@since 12，stage only），用基本文件接口读写，
  系统自动双向同步。Drive Kit 面向 Android/Web（⚠️ 答复口径，本机文档库无条目未复核）。
- 模块 `@ohos.file.cloudSync`（`@kit.CoreFileKit`，namespace @since 11）：`FileSync`（@since 12）
  管同步状态/触发，`CloudFileCache`（@since 11）管按需缓存。
- 接入配置：`AppScope/app.json5` 加 `"cloudFileSyncEnabled": true`（SDK modulecheck schema 含该键），
  用户在 设置→云空间 打开应用同步开关。**零新增权限**（不触发硬约束 13 例外）。
- ⚠️ `cloudFileSyncEnabled` 是全局开关，启用前评估对 git 同步库 / 外部库的意外行为。

### AN2 ✅ API 24 可用；环境与并发约束

- 指南门槛：SDK API 21+（API 24 满足）；设备 HarmonyOS 6.0.0.115+、云空间 6.0.0.300+（XT2 系统侧
  满足，云空间版本装机确认 ❓）。
- `FileSync.start()` **仅支持有限并发，调用频率过高会导致整机异常**（限值未记载 ❓），不可高频触发。
- `CloudFileCache.start` 并发 ≤10；`startBatch`（@since 20）单批 URI ≤400、超限抛 22400004 ——
  千级文件库首次全量下行要分批。
- `getCachedTotalSize` / `cleanAllFileCache` @since 26.0.0：**API 24 不可用**，空间管理功能需门禁或砍。

### AN3 ✅ 读写语义：本地缓存 + 自动双向同步；Location 三态

- 写入完成 / 目录创建成功后自动触发上云，无需显式上传；断网本地读写不受影响（错误
  `NETWORK_UNAVAILABLE`=1，电量低 10% 停同步，云端不足上行失败云端无记录）。
- Location（`fileIo.statSync` 读）：1=仅本地未上云、2=仅云端（本地仅元数据）、3=本地+云端。
  **下行新文件 Location=2，必须 `CloudFileCache.start(uri)` 缓存到本地才能读内容** —— 打开附件
  链路要处理「缓存中 / 失败」态。

### AN4 ❓ 多设备冲突未记载 —— 产品必须自防

- 双端同改一文件的冲突策略、冲突回调、保留策略、版本历史开放接口**全部未记载**
  （`22400007` 历史版本错误码存在于 d.ts @since 20，但对三方应用可用性无法确认）。
- 与 git 路线的本质差异：无版本历史语义。落码不押宝平台合并；排期前双机同改实测（⏸），
  产品侧预防（拉齐后写入、多端勿同时编辑提示）由版本需求承接。

### AN5 ❓ 未核实残留（排期前补齐）

- AGC 开通服务 / 上架审核前置（文档未记载，AGC 控制台实测）；
- 文件数量 / 单文件大小限制；用户是否开通云空间无检测接口（只能靠 `FileSync` progress 的
  `ErrorType` / 22400001 间接判断）。
- 与既有决策不冲突：git（libgit2）与本地目录候选保留，本组只把「华为云空间」候选从
  「API 24 待核实」收敛为「能力存在 ✅ + 冲突与前置 ❓」。

### AN6 ⚠️ 引导用户跳「系统云空间设置」：无代开 API，三档降级 want（2026-12-10 SDK 核实 + 社区资料待真机）

- 无应用可调用的「代开本应用云同步开关」接口（承接 AN5）；官方适配指导的体验口径是**提示并
  引导用户自己跳转**到系统云空间页打开。问答存档：
  [qa/2026-12-10_云空间设置引导跳转_API26.md](qa/2026-12-10_云空间设置引导跳转_API26.md)。
- ✅ SDK 已核实（API 26 d.ts）：`UIAbilityContext.openLink(link, options?)` @since 12；自定义
  scheme 必须 `OpenLinkOptions.appLinkingOnly: false`（true 只走 https App Linking，深链不处理）；
  `startAbility(want)` @since 9；无处理器时 `openLink` 抛 **16000019**（无匹配 ability）/
  16000001（ability 不存在）。旧 `@ohos.ability.wantConstant` 已 deprecated，新
  `@ohos.app.ability.wantConstant` 的 Action 枚举已无应用详情页常量 → **want 一律用字面包名/
  ability 字符串，禁止引用废弃常量**。运行时包名取 `bundleManager.getBundleInfoForSelfSync().name`
  （双包共存，禁止硬编码 `com.jxg.huaweiobsidian[.dev]`）。
- ⚠️ 目标字面量来自华为开发者社区 / 论坛转载，未经 XT2 真机坐实（38.6 探针回填），按固定
  降级链逐档 try/catch：
  1. deeplink 档 `openLink('hicloud://cloudDrive/getInfo?path=MainActivity', { appLinkingOnly: false })`；
  2. 云空间 App 档 `startAbility({ bundleName: 'com.huawei.hmos.clouddrive', abilityName: 'MainAbility' })`；
  3. 系统设置档 `startAbility({ bundleName: 'com.huawei.hmos.settings',
     abilityName: 'com.huawei.hmos.settings.MainAbility', uri: 'application_info_entry',
     parameters: { pushParams: <本应用包名> } })`；三档全失败 → toast 手动路径
     「系统设置 → 华为账号 → 云空间」。
- 落码：纯逻辑收口 `entry/src/main/ets/model/CloudSystemSettings.ets`（零 @kit / 零 UI，
  node vm 单测），设备侧调用在 `Index.ets` `openSystemCloudSettings()`；触发点两处——设置页
  Toggle 翻 ON 立即引导、云同步页未开启态次按钮「去系统云空间开启」（id
  `cloud-open-system-settings`，纯渲染组件经回调由装配层注入，不直接 import @kit）。
- 待真机回填：三档可达性与落地页、dev 包深链行为、未登录 / 未装云空间 App 的实际错误码。

## AO 组：应用静态快捷方式（长按图标 / X 键，2026-11-21 本地官方文档库核实）

来源：需求池 D 节「应用图标长按静态快捷方式」（[v2.0](../releases/历史版本归档.md#v20-需求文档) 前置核实）。
本机 `devecocli docs` 官方文档库：《创建应用静态快捷方式》《FAQ·应用静态快捷方式如何接入X键》。

### AO1 ✅ 静态快捷方式 = 声明式配置；桌面最多展示 4 条

- 配置法：`resources/base/profile/shortcuts_config.json`
  （`shortcutId` / `label`(`$string`) / `icon`(`$media`) / `wants[{bundleName, moduleName,
  abilityName, parameters}]`）+ `module.json5` `abilities[].metadata`
  `{"name": "ohos.ability.shortcuts", "resource": "$profile:shortcuts_config"}`。
- 安装后长按桌面图标，图标上方弹出静态快捷方式；**桌面展示上限 4 条**（文档明写）。
- `wants[].parameters` 随 Want 到达目标 ability 的 `onCreate` / `onNewWant`（`want.parameters`）。
- 管理能力（本版不用）：`shortcutManager` 模块管理快捷方式；`setShortcutVisibleForSelf`
  隐藏 / 展示；AGC「应用内快捷方式」pin 加桌另算（上限 2，API 24 起有 remove / get）。

### AO2 ⚠️ wants[].bundleName 硬编码 × dev 双包共存

- 官方配置 wants 必带 `bundleName`；双包共存（AM 组）下 dev 包 bundleName 不同，
  同一份 profile 会把 dev 包的快捷方式指到线上包。
- 方案：`entry/src/devres` 按资源名覆盖（先列者优先）追加 dev 版 `shortcuts_config.json`
  （dev bundleName）——**profile JSON 是否同 `string.json` 一样被 restool 按名去重未实测**，
  以 dev product 构建解包核实；不生效则 dev 包快捷方式接受指向线上包或直接砍掉（⏸）。

### AO3 ✅ X 键九宫格自动接入静态快捷方式（应用侧零代码）

- 官方 FAQ：X 键编辑界面会显示应用的静态快捷方式（**不限数量**），可点击添加至 X 键
  九宫格面板，之后单击 X 键呼出九宫格一键直达；X 键双击 / 长按列表只对部分应用开放。
- 前提 = 应用创建了自己的静态快捷方式；XT2 设备实测归用户。

### AO4 ✅ shortcuts[].icon 规格：$media 资源索引；对齐系统功能入口 = 透明 24×24vp SVG；icon 可缺省（2026-11-21 官方答复）

来源：[qa/2026-11-21_桌面快捷方式icon规格_API24.md](qa/2026-11-21_桌面快捷方式icon规格_API24.md)
（用户转交官方 Agent 答复；《创建应用静态快捷方式》/ shortcutManager 本机文档库复核互证）。
背景：v2.0 落地时长按弹层 icon 直接复用完整应用启动图标 → 显示成「应用图标」而非
系统应用（备忘录「新建便签」）那种功能入口小图标，故核实 icon 规格。

- ✅ 取值：资源文件的索引（官方示例均 `$media:xxx`）；推荐分层图标——前景 = 显示
  450×450px / 资源 1024×1024px 透明图层，背景 = 1024×1024px。
- ✅ 设计规范两格式：**SVG 优先**（透明背景、图标资源 24×24vp）；或 **PNG**
  1024×1024px 正方形、无需圆角（系统做最大圆角遮罩裁切，开发者不自行裁）。
- ✅ icon **可缺省**（shortcuts 标签说明「缺省值为空」）。
- ❓ 是否需按密度出多套资源、是否支持 `$symbol` 系统符号图标：均未记载（示例均 `$media`）。
- ❓ 长按弹层对 icon 的圆角/底容器/统一缩放处理、弹层与 X 键九宫格显示规格是否一致：
  均未记载。
- ❓ 系统应用（备忘录等）快捷方式图标资源、icon 缺省时弹层/九宫格展示效果：均未记载
  （缺省展示真机验证）。
- ⚠️ **实操结论（归 v2.0 图标选型，已落地 2026-11-22）**：复用完整应用启动图标 = 弹层显示
  应用图标；要对齐系统应用功能入口风格，应提供**透明背景 24×24vp 单色 SVG 线性图标**
  （HarmonyOS Symbol 风格：主题物 22×22vp 区间、描边 1.5vp 圆头终点）
  或 1024×1024px 透明前景 PNG，不用完整应用图标。
  落地：`entry/src/main/resources/base/media/shortcut_new_note.svg` / `shortcut_search.svg`
  （24×24 透明 SVG，字形同 `Icons.ets` `P_NOTE` / `P_SEARCH`，描边 2 / 圆头 / 品牌蓝
  `#007dff`，随 App 图标体系保持风格统一）；弹层深浅色可见性归 XT2 真机验收。
- ✅ 周边复核：shortcutManager 首批接口 API 20（本机文档库）；shortcuts `visible`
  子标签 API 20 起、`getAllShortcutInfoForSelf` API 20 起（答复转述 + 文档库互证）；
  上限 4 条（《创建应用静态快捷方式》原文，与 AO1 互证）。

## AP 组：关系图谱图渲染路线（2026-11-22 本机 SDK 声明核对）

来源：用户转贴 AI 答复（自标「内容由 AI 生成，仅供参考」）+ 本机 SDK 声明核对。
背景：v2.4 关系图谱设计稿完成，原生实现前需收口图渲染路线。**结论：无现成图谱组件，需自绘。**

### AP1 ✅ Canvas / CanvasRenderingContext2D 是首选自绘方案

- Canvas 组件 + `CanvasRenderingContext2D`（`@since 8`）已在本仓 v1.63 启动页噪点落地（[U2/U3](#u2-启动页循环动效与氛围层-api-声明核对2026-11-13v163)），`fillStyle` / `arc` / `fillRect` / `fillText` / `clearRect` 等 2D 绘制接口 API ≤ 24。
- 力导向图 = 节点圆 + 连线 + 文本，全部是 CanvasRenderingContext2D 基础能力，可直接实现；`onTouch` 触点与节点坐标做距离判断即可点击 / 拖拽（标准做法，无额外 API 依赖）。

### AP2 ✅ 性能升级备选组件 API ≤ 24 均可用（本机 SDK 声明核对）

| 组件 | `@since` | SDK 出处 |
| --- | --- | --- |
| XComponent（高性能自绘 Surface） | 8（Surface 相关选项 12） | `component/xcomponent.d.ts` |
| RenderNode（动态节点树） | 11 | `api/arkui/RenderNode.d.ts` |
| OffscreenCanvas（离屏渲染） | 12 | `component/canvas.d.ts` |
| NodeContainer / NodeController | 8 | `component/node_container.d.ts` |

- ⚠️ `NodeContainer` 卸载销毁是 **Web 节点**的结论（[B2](#b2-隐藏的计算型-web-组件--常驻用-visibilityhidden不要用-nodecontainer-卸载)）；普通节点树管理用途不同，不沿用该结论。

### AP3 ✅ OffscreenCanvas 离屏渲染主链路已按 SDK d.ts 坐实（2026-12-10 图谱卡顿修复落码）

- ~~「独立线程离屏渲染」完整链路未逐条坐实~~（2026-12-10 更新）：主线程离屏缓存链路（不含 worker 转移）已按本机 API 26 SDK 声明逐条核实（`sdk/default/openharmony/ets/component/canvas.d.ts`，全部 `@since 8`，远低于兼容下限 API 26）：
  - `new OffscreenCanvas(width: number, height: number)`；实例属性 `width` / `height` 可读写。
  - `offscreen.getContext('2d', options?: RenderingContextSettings): OffscreenCanvasRenderingContext2D` —— 返回类型声明**不含 undefined 联合**，但官方文档注明可能失败；调用侧按「`const octx: T | undefined = …` 收窄 + 判空回落直接绘制」落码，编译与运行时都安全。
  - `OffscreenCanvasRenderingContext2D extends CanvasRenderer`：`globalAlpha` / `fillStyle` / `createRadialGradient` / `fillRect` / `arc` 等绘制方法齐全（继承 CanvasRenderer 公共渲染面）。
  - `offscreen.transferToImageBitmap(): ImageBitmap`；`CanvasRenderingContext2D.drawImage(image: ImageBitmap | PixelMap, dx, dy, dw, dh)` 五参重载接受 ImageBitmap。
  - `ImageBitmap` 为全局类型（无需 import），与 `OffscreenCanvas` / `OffscreenCanvasRenderingContext2D` 一样在组件 d.ts 全局声明。
- ⚠️ **运行时性能收益未测**：声明级 ✅；真机帧率对比待图谱卡顿修复验收时一并记录。
- ❓ **未覆盖**：`transferToImageBitmap` 后旧画布内容是否清空（本次实现每次 miss 都新建 OffscreenCanvas，不依赖该语义）；worker 转移 / 独立线程渲染仍未核实（当前方案全部在主线程，不涉及）。
- 落码位置：`KnowledgeGraphPage.renderBackgroundBitmap`（背景整层缓存）/ `glowSpriteOf`（星核柔光 sprite），miss / getContext 失败一律回落原直接绘制路径，视觉不变。

### AP4 ❓ 「Canvas 宽/高超 8000px 性能下降、官方推荐改 RenderNode」为 AI 转述，官方文档未坐实

- 与硬约束 12（Web 组件 7680px 物理像素）是**两个不同对象**，不混用；图谱画布尺寸跟随窗口、首期大概率碰不到该上限，但结论未坐实前不写进「已定」。

### AP5 ✅ 滚轮 / 触控板走组件通用 `.onAxisEvent`（2026-12-05 v2.13 13.7 落码，本机 API 26 SDK 声明核对）

- ~~「ArkUI Canvas 无滚轮事件」~~（v2.13 原生首版验收记录曾据此把 13.7 滚轮缩放延后；2026-12-05 推翻）：滚轮**不是 Canvas 专属能力，而是所有组件的通用事件** `onAxisEvent(callback: Callback<AxisEvent>)`，`@since 17`、stagemodelonly（`component/common.d.ts:18727`）。
- `AxisEvent`（`extends BaseEvent`，`@since 17`，`component/common.d.ts:9722`）关键字段，本机 SDK 逐条核对：
  - `x` / `y`：**组件坐标系**光标位置（vp，`@since 17`）——光标锚点缩放的锚就用它；另有 `displayX/Y`（应用屏幕坐标系，17）、`windowX/Y`（窗口坐标系，17）、`globalDisplayX/Y`（全局坐标系，20）。
  - `scrollStep?: number`：**仅鼠标滚轮事件携带**（注释原文 "Only the mouse wheel is supported. The value ranges from 0 to 65535."，`@since 17`）；文档未写方向 / 符号语义（见下 ⚠️）。
  - `getVerticalAxisValue()` / `getHorizontalAxisValue()`：轴位移（vp，有符号，`@since 17`）——滚轮方向与触控板双指平移都读它。
  - `getPinchAxisScaleValue()`：触控板双指捏合比例（当前距离 / 初始距离，默认 0，`@since 21`）；v2.13 未接入（13.7 需求外，画布双指捏合仍走既有 onTouch）。`hasAxis(AxisType)` `@since 22`。
  - `action: AxisAction`：枚举 `NONE=0 / BEGIN=1 / UPDATE=2 / END=3 / CANCEL=4`（`component/enums.d.ts`；注意**单 L，成员名是 `CANCEL` 不是 `CANCELED`**）。
- ⚠️ **滚轮方向语义未实测**：`scrollStep` 声明值域 0–65535（无符号位语义），方向未记载。13.7 按「方向 = `getVerticalAxisValue()` 符号（向下滚 = 正 = 缩小），`scrollStep` 只当档数（钳 `wheelStepMax=3`）」落码；API26 模拟器 / XT2 验收时核对方向，若反了只翻符号。触控板双指平移按轴值同号平移（horiz → panX、vert → panY）。
- 落码位置：`KnowledgeGraphPage.onStageAxis`（滚轮 `zoomAt(event.x, event.y, …)` 光标锚点缩放 + 触控板平移；`AxisAction.CANCEL` 忽略；缩放按钮改经 `zoomAt` 画布中心锚点委托），验收记录见 [v2.13 §6.2](../../releases/v2.13/需求文档.md)。

### 方向收口（原生实现前）

- 首选 **Canvas + 力导向**（与 repo 现有 Canvas 用法一致，成本最低）。
- 性能升级备选：节点数百以上 → 力模拟放 TaskPool 或 OffscreenCanvas（AP3 先核实）；极大数据量 / 复杂手势 → XComponent / RenderNode。
- 原生实现前：力导向 + `onTouch` 命中做 **spike**（沿用 v1.94 PDF spike / v0.2 WebView spike 先例），通过后再开原生版。

---

## AQ 组：Core Vision Kit 图片 AI（文字识别 / 图像超分 / 文搜图，2026-12-01 本地官方文档库核实）

> 背景：2026-12-01 兼容下限从 API 24 提到 API 26（用户拍板）后，系统级图片 AI 能力解禁（AGENTS.md 硬约束 2）。来源为本机官方文档库（API 参考 + 开发指南），未经官方 Agent 问答；运行时表现未验证。分配 [v2.15](../../releases/v2.15/需求文档.md)。

### AQ1 ✅ textRecognition（通用文字识别 / OCR）——`@since 4.0.0(10)`，API 24 起即可用

- `@kit.CoreVisionKit` 的 `textRecognition`，`SystemCapability.AI.OCR.TextRecognition`，**仅 Stage 模型**。
- 语言：简体中文 / 英文 / 日文 / 韩文 / 繁体中文；**印刷体为主、手写弱**；单图文本 ≤ 10000 字符；拍摄倾角 < 30°。
- 输入 `VisionInfo.pixelMap`：**仅支持 RGBA_8888 的 PixelMap**；图像 100px < 高 < 15210px、100px < 宽 < 10000px、高宽比 ≤ 10:1，建议 720p 以上。
- 输出 `TextBlock` → `TextLine` → `TextWord` 三级，每级带 `value` 与 `cornerPoints` 顺时针外框坐标；`TextRecognitionConfiguration.isDirectionDetectionSupported` 默认 true（朝向检测，可关省性能）。
- ~~分析器模式：`TextRecognitionAnalyzer.create()` / `destroy()` 生命周期配对~~（**2026-12-01 按本机 SDK `@hms.ai.ocr.textRecognition.d.ts` 修正**：**无 Analyzer 类**，是 namespace 函数式 API——`textRecognition.init()`（`@since 12`）→ `recognizeText(visionInfo: VisionInfo, config?: TextRecognitionConfiguration)` → `release()`；与旧版 analyzer 模式（`create()/destroy()`，API 9 已废弃）不同，勿混用）。
- 错误码（d.ts 声明）：`200` 参数校验失败/超时、`1001400001` 内存不足、`1001400002` 引擎加载失败。init/recognizeText/release 均 Promise。

### AQ2 ✅ textSearchImage（通过文本搜索图片，系统级文搜图）——`@since 26.0.0`

- `@kit.CoreVisionKit` 的 `textSearchImage`，**仅 Stage 模型**；下限提升前不可用，提升后解禁。
- 接入模型（官方开发指南 + 本机 SDK `@hms.ai.vision.textSearchImage.d.ts`，2026-12-01 核）：`init()` 初始化 → `insertImage(imagePath, scope)` 将图片特征插入系统数据库（imagePath 为**沙箱绝对路径**，scope 由应用自定义，可按库分域）→ `search(query, scope, topKey?)` 返回图片沙箱路径 + 作用域 + **相似度**列表 → `deleteImage(imagePath, scope)` 单图删除、`clearData()` **清全部**。
- **SDK 实测约束（d.ts 声明，2026-12-01）**：scope **1-32 位、仅字母数字**——本工程 vaultId（`vault-<ts>-<n>` 含连字符）必须映射：`vaultId.replace(/[^a-zA-Z0-9]/g, '')` ≈ 20 字符，格式固定可逆；imagePath 1-128 字符；`topKey` 0-100 默认 100；相似度取值 [-1, 1]（`TextSearchResult.imageInfo.similarity`）。
- 错误码（d.ts 声明）：`1013100001` 图片路径无效、`1013100002` 服务异常、`1013100003` 能力更新（`clearData()` 后重试）。
- 图片约束：100px < 高/宽 < 10000px，高宽比 ≤ 10:1，建议 720p 以上。
- ⚠️ 未核实项（文档/SDK 均无法核实，**XT2 真机验收项**）：索引是否跨 init 会话持久、重复 insert 幂等性、init 时机与耗时、`search` 无结果时的返回形态、1013100003 的实际表现。设计需容忍「索引每次冷启动重建」与「索引跨会话持久」两种情况。

### AQ3 ✅ imageSuperResolution（图像超分）——`@since 26.0.0`

- `@kit.CoreVisionKit` 的 `imageSuperResolution`（本机 SDK `@hms.ai.vision.imageSuperResolution.d.ts`，2026-12-01 核）：**`ImageSRAnalyzer.create()` → `Promise<ImageSRAnalyzer>`**（静态方法）→ `process(request: visionBase.Request)` → `Promise<visionBase.Response>`，`Response.pixelMap` 为增强结果（`visionBase.Response` 其余字段可空）→ `destroy()` 释放。与 OCR 不同，这一能力**保留 Analyzer 实例模式**。
- 约束：16px < 高/宽 < 2048px，高宽比无要求；**官方建议处理 1024×1024 以下**，高分辨率可能出现处理超时。输入仅支持 RGBA_8888 PixelMap。
- 错误码（d.ts 声明）：`1018700001`（参数错误 / 超时 / 内存不足 / 引擎异常统一码）。

### AQ4 ⚠️ Kit 级边界（三能力共用，影响验收方式）

- **Core Vision Kit 不支持模拟器**（官方约束表明写）——本地验证止步构建 + 纯逻辑单测，识别 / 检索 / 超分**效果验收只能 XT2 真机**（用户执行）。
- **仅中国境内可用**（香港 / 澳门 / 台湾除外）——App 面向国内市场不受影响，不做地区判断逻辑，记录在案。
- **不支持同一用户并发调用同一特性**：同进程同一特性同时多次调用返回系统繁忙错误；不同进程调用同一特性排队。应用侧需串行化（同一特性一次一张图）。
- 官方约束未列权限要求，预期**零新增权限**；落码前核 `module.json5`。

---

## AR 组：平行视界（EasyGo，2026-12-01 本地官方文档库核实；**同日用户拍板不做，仅存档**）

> 背景：用户提出「平行视界」需求，评估迁移路径后**同日拍板不做**——本工程已自绘 sm/md/lg 多栏，非该方案的目标场景（见下方 AR3），需求池条目已删、决策已录 `open_questions.md`。本组结论保留为机制存档，防止日后重复调研；来源为本机官方文档库「最佳实践/多设备界面开发/兼容方案/平行视界」（`devecocli docs read bpta-easygo-parallel`），未经官方 Agent 问答；运行时表现未验证。

### AR1 ✅ 定位与触发条件 —— 系统级**兼容方案**，面向「未适配分栏布局」的应用

- 官方原文定位：「针对应用在**未适配分栏布局**的场景下，通过标准化配置实现宽屏、大屏设备分栏显示的系统级兼容方案」；自 API 23 起支持开发者自配置。
- 分栏 = 一个窗口内同时显示两个页面（左右两页，默认 1:1）；两种路由模式：**导航模式**（左主页固定，mode=1 默认）与**购物模式**（右推左展示栈顶/次栈顶，mode=0，API 26 起）。
- 触发窗口：宽窗 `wideWindowMode`（≥600vp 且 宽/高 > 1.2）、方窗 `squareWindowMode`（≥600vp 且 高/宽 ≤1.2、宽/高 ≤1.2）——XT2 双屏 709vp / 三屏 1061vp 均命中。
- 配置链路：`resources/base/profile/easy_go.json`（文件名可自定）+ `module.json5` 增 `easyGo` 字段指向它；**仅 entry 模块可配，配置后应用级生效**。
- 设备层两级结构：`common` / `phone` / `tablet`（自由多窗模式下 tablet 暂不支持；phone/tablet 配置后 common 对应失效）。

### AR2 ✅ 配置字段要点（router 与 navigation 两种路线）

- `wideWindowMode` / `squareWindowMode` 取值：`navigationSplit`（须配 `navigationSplitOptions`）/ `routerSplit`（须配 `routerSplitOptions`）/ **`original`（显式关闭兼容运行行为）**。
- 共通字段：`homePage`（router 路由配 main_pages 绝对路径如 `"pages/Index"`；Navigation 路由配 NavDestination name 或 `"navBar"`）、`relatedPage`（关联页，须先有 homePage，不支持传参）、`fullScreenPages`（全屏退出分栏的页面数组）、`enableReducedContainerSize`（**虚拟容器**：分栏时 lpx / 横向断点 / 窗口宽 / 屏幕宽按右页尺寸缩小计算，默认 false）、`supportLandscapeFullscreen`（默认 true）、`enableInSplitScreen`（分屏内保持平行视界，API 26 起）、`mode` / `pagePairs` / `transPages` / `splitDividerColor` / `drawableRectHook`（均 API 26 起）、`dialogSupportSplit`。
- 运行时判断：`UIContext.isEasySplit()`（**API 24 起**）返回 boolean——静态配置无法预知运行时分栏态（窗口形态 + 配置共同决定），断点相关逻辑必须运行时查询。
- 已知行为限制：系统会屏蔽部分自定义转场（router 路线全屏蔽；navigation 主页↔二级页跳转屏蔽）；组件复用场景左右两页共用同一 UI 资源（如 NodeContainer）会只在一页显示；页面级方向策略（NavDestination.preferredOrientation）不生效，须用窗口级 `setPreferredOrientation()`。

### AR3 ⚠️ 对本工程的适配结论 —— 非目标场景（2026-12-01 用户拍板不做）

- **本工程已自绘 sm/md/lg 多栏**（断点 600/840，硬约束 3/5），不属于「未适配分栏布局」的目标场景；开启平行视界会与自绘分栏**叠加冲突**（系统切左右两页，Index 在 md/lg 又画多栏）。
- 现役路由为 **router 多 @Entry 页**：`pages/Index`（主工作区）+ `pages/ApplicationBackupRecoveryPage`（备份恢复，独立 windowStage 加载）+ `pages/ExternalDirProbePage`（v1.5 临时核实页）+ `pages/MarkdownFileOpenPage`（md 打开预览）——无「左列表右详情」可分的路由对；`SyncPage.ets` 是未注册 main_pages 的遗留死代码。
- 若走开启路线：`routerSplit` + `homePage: "pages/Index"` + 工具页入 `fullScreenPages`；主要适配成本在断点——`windowSizeChange` 按整窗宽计算，Index 被置于左半屏时 md/lg 判定与实际半宽不符，需 `enableReducedContainerSize: true`（虚拟容器）或 `isEasySplit()` 运行时修正，成本 M。
- 若走关闭路线：仅配 `wideWindowMode`/`squareWindowMode` = `original`，防御市场 / 云端误配兼容方案，成本 S。⚠️ 未核实项：华为云侧是否会为「已上架未配置 easyGo」的应用远程下发平行视界（EMUI 时代惯例，HarmonyOS NEXT 行为未记载）——这是是否值得做显式关闭的唯一动因。

---

## AS 组：剪贴板图片粘贴与 cameraPicker 拍照（2026-12-02 v2.14 前置 spike，本地官方文档库核实；v2.14 已落码，2026-12-03 XT2 真机首验暴露缺陷由 v2.20 修复）

> 背景：[v2.14](../../releases/v2.14/需求文档.md) 14.1 要求先裁定粘贴路线再落码。来源为本机官方文档库（API 参考 + ArkWeb 剪贴板开发指南 + cameraPicker 指南/FAQ），未经官方 Agent 问答；运行时表现未验证。**2026-12-02 用户拍板本版暂停**，结论先存档，恢复落码时以本组为准。

### AS1 ✅ pasteboard 读取方向的权限管控（Route B 否决依据）

- 读取接口均 `@since 9`：`SystemPasteboard.getData()`（Promise）/ `getDataSync()`、记录类型 `MIMETYPE_PIXELMAP`（`'pixelMap'`）、`PasteDataRecord.pixelMap`。
- **读取需权限**（API 参考明写）：「应用使用自定义控件访问剪贴板内容需申请访问剪贴板权限…需要权限： `ohos.permission.READ_PASTEBOARD`」——**本工程 Web 编辑器属自定义控件，走原生读取必须声明该 user_grant 权限**。
- 免权限路线只有安全控件：粘贴控件（`paste_button`）由用户点击授权当次粘贴，或系统级粘贴菜单。
- **裁定**：v2.14 需求 14.1 的 **Route B（paste 事件触发 + 原生 `getData()` 取 pixelMap 编码落库）否决**——需要 `READ_PASTEBOARD`，违反硬约束 13 零新增权限。

### AS2 ⚠️ ArkWeb 内用户粘贴手势的免权限链路（Route A 依据；真机待验项）

- ArkWeb 剪贴板指南：**编程式读取全部要权限**——`WebviewController.paste()` / `pasteAndMatchStyle()`、页面内 W3C 异步 `read()` / `readText()` 均标注需 `READ_PASTEBOARD`。
- **用户粘贴手势不在权限管控清单**：长按系统粘贴菜单、外接键盘 Ctrl+V 由 ArkWeb 内部处理并派发页面 `paste` 事件（本工程文本粘贴 [v1.7](../../releases/历史版本归档.md#v17-需求文档)、TSV [v1.14](../../releases/历史版本归档.md#v114-需求文档) 一直在用、真机已验）。
- **裁定**：**Route A（Web 侧 `paste` 事件从 `clipboardData` 取图片字节 → base64 经既有桥传原生 → 落库管线）为唯一路线**，简单 / 专业两模式同路（mdpreview 直代理方法、mdeditor `postMessage` JSON 事件，与既有 `onEditableContentChange` 整文 base64 传输同构）。
- ⚠️ **XT2 真机验收项**：系统剪贴板为 PixelMap（图库「复制图片」、截图复制）时，ArkWeb `paste` 事件 `clipboardData` 是否携带图片数据（`files` / `items` 的 image/* 项）未记载、模拟器不可靠——设计须兜底：无图片项时回落纯文本 / TSV 既有行为，行为零变化。
- 既有事实（无需重验）：用户手势粘贴文本免权限已在生产验证；本组不引入 `READ_PASTEBOARD`，模拟器/文档均无法替代真机对图片项的验证。

### AS3 ✅ cameraPicker 拍照（14.6 落码依据）

- `@ohos.multimedia.cameraPicker` 的 `pick(context, [PickerMediaType.PHOTO], PickerProfile): Promise<PickerResult>`，`@since 11`；**官方指南/FAQ 确认无需相机权限**；必须在 UIAbility 内调用（传 `context`）。
- `PickerProfile.saveUri` 可选：**传入时目标文件必须已存在且可写（需预建空文件）**，照片不进公共媒体库、`resultUri` 即该路径；不传则自动存公共媒体库（回退路线，见 v2.14 §3 14.6）。
- `PickerResult.resultCode`：`0` 成功 / `-1` 失败；取消同样返回 `-1`。
- 拍摄格式为 JPEG（FAQ 明写不支持 HEIF）→ 附件扩展名固定 `.jpg`。
- ⚠️ XT2 真机验收项：宽屏展开态启动 picker 后折叠会被自动推后台（SDK 注释记载），回前台恢复行为照实记录。
- **落码核实（2026-12-02 实现，v2.14）：** 与拟议设计一致——`saveUri` 指向应用沙箱
  `cacheDir` 临时空文件（`fileIo.openSync(path, READ_WRITE | CREATE)` 预建后 `closeSync`），
  URI 由 `fileUri.getUriFromPath(tempPath)` 生成；拍摄确认（`resultCode === 0`）→
  `statSync` 校验非空 → `READ_ONLY` 打开 `readSync` 读字节 → `NoteImageService.importInMemoryImage`
  走 v1.3 内存管线落库（沙箱 / 外部库统一）→ 插引用 → `finally` 清理临时文件。
  SDK 声明补充核实：`pick(context, mediaTypes, pickerProfile)` 的 **profile 形参必填**
  （无两参重载），`PickerProfile` 必须给 `cameraPosition`（用
  `camera.CameraPosition.CAMERA_POSITION_UNSPECIFIED` 占位）；`@kit.CameraKit`
  同时导出 `camera` 与 `cameraPicker` 两个命名空间，`cameraPosition` 枚举在 `camera`
  命名空间下。`saveUri` 无法直写外部授权目录，对两种库形态统一「先落沙箱临时、再进库」。
- **⚠️ 真机实测两个坑（2026-12-03 XT2 首验暴露，v2.20 修复）：**
  1. **`new cameraPicker.PickerProfile()` 后逐属性赋值在真机上抛
     `Cannot assign to read only property`（code -1）**——系统 abc 类实例属性只读，
     点击后 1ms 内同步抛错、相机根本拉不起来；**编译期、模拟器、静态检查均不可见**
     （模拟器实例属性可写）。官方开发指南（faqs-camera-58 / cameraPicker 指南）用的都是
     **带类型标注的对象字面量**，照抄即可。d.ts 位置：
     `sdk\default\openharmony\ets\api\@ohos.multimedia.cameraPicker.d.ts`（`PickerProfile`
     38-60 行：`cameraPosition` 单值、`saveUri?`、`videoDuration?`）。
  2. **`fileIo.readSync(fd, buffer)` 形参必须是 `ArrayBuffer`**——传 `Uint8Array`
     TS 能编过（结构兼容），真机 native 层抛 EINVAL
     `13900020 Invalid argument. Read failed. Invalid arraybuffer or options.`。
     正确形态：`new ArrayBuffer(stat.size)` 传入，用返回值截取
     `new Uint8Array(buffer, 0, read)`（顺带防短读）。全仓其余 readSync/writeSync
     调用点均已正确传 `.buffer`，坏点只有拍照链路这一处（v2.20 修复）。
  3. 真机实测：`resultCode === 0` 拍摄确认、`saveUri` 直写沙箱 cacheDir 预建文件
     可用；取消 / 失败返回 `-1`。相机拉起与拍照确认（22:44:02→22:44:13）在
     PickerProfile 修复后真机验证通过；照片落库链路随 v2.20 验收。

## AT 组：ArkWeb 软键盘删除键的事件双派发（2026-12-03 XT2 真机实测）

> 背景：[47fc3af 修复](../../web/mdpreview/src/index.ts)（简单模式列表标记删不掉）定位期间，
> 用临时 `[bsdbg]` 诊断通道（Web console → `PreviewWebView.onConsole` 按 `[bsdbg] ` 前缀转发
> hilog，只记事件元数据严禁笔记内容）在 XT2 真机上逐事件取证。诊断代码已定位完成即回退
> （74c7d2e + revert 7702ea2），结论存档于此。

### AT1 ✅ 一次删除键同时派发 keydown 与 beforeinput（XT2 真机，API 26）

- 软键盘删除键**一次按下**，ArkWeb 在 contenteditable 内先后派发两条事件：
  `keydown`（`event.key === 'Backspace'`）→ `beforeinput`
  （`event.inputType === 'deleteContentBackward'`）；松开再派发 `keyup`（`key === 'Backspace'`）。
- 与 Chromium 桌面行为一致（ArkWeb 内核同源），**文档未明写、真机坐实**。
- **含义**：在 Web 层拦截 / 改写删除行为时，`keydown` 与 `beforeinput` 两条链**都会到达**——
  只挂一条的「拦截后 return」方案不会让另一条凭空消失；两条链的放行/拦截判定必须一致，
  否则出现「零反应」或「删两次」。本工程守卫最终只挂 `beforeinput`
  （`deleteContentBackward` / `deleteByCut` 等 inputType 分派），`keydown` 链不拦、
  天然幂等（`beforeinput` 拦截后 `keydown` 的默认行为不再产生 DOM 变更）。
- 光标贴在列表标记起点时 `deleteContentBackward` **照常派发**（守卫判定可用，
  HIT 时 `preventDefault()` 生效，真机 21:54 hilog 序列坐实）。

## AU 组：弹簧曲线与组件转场（2026-12-06，v2.26 前置核实，本机 API 26 SDK 声明核对）

> 背景：华为《通用应用 UX 体验标准》要求页面转场采用淡入淡出、不应单帧直接切换 / 左右平移 / 上下位移，曲线优先弹簧曲线。来源为本机 DevEco Studio 26.0.0.851 的 API 26 SDK d.ts 声明（`sdk/default/openharmony/ets/`），非官方 Agent 问答；运行时观感未验证，XT2 真机目视随 v2.26 验收。

### AU1 ✅ 三条弹簧曲线 API（均低于 API 26 兼容下限，可直接用）

- 源文件 `ets/api/@ohos.curves.d.ts`：
  - `curves.springMotion(response?: number, dampingFraction?: number, overlapDuration?: number): ICurve`（:371，`@since 9`，syscap `ArkUI.Full`，crossplatform 10 / atomicservice 11）。默认 response=0.55s、dampingFraction=0.825、overlapDuration=0；dampingFraction 0=无阻尼、0~1 欠阻尼（有过冲）、1 临界阻尼、>1 过阻尼。d.ts 注释建议自定义动画用此函数。
  - `curves.responsiveSpringMotion(response?: number, dampingFraction?: number, overlapDuration?: number): ICurve`（:398，`@since 9`）。默认 response=0.15、dampingFraction=0.86、overlapDuration=0.25；注释建议**保留默认参数**，作为跟手类动画使用。
  - `curves.interpolatingSpring(velocity, mass, stiffness, damping): ICurve`（:438，`@since 10`，`@stagemodelonly`），物理四参（初速度 / 质量 / 刚度 / 阻尼），质量刚度阻尼 ≤0 时按 1 处理。
- 旧 `curves.spring(velocity, mass, stiffness, damping): string`（:338，`@since 7`）已 **deprecated since 9**，useinstead `springCurve`——新代码禁用。
- **关键语义（d.ts 明写）**：弹簧曲线时长由物理参数与前一速度决定，`animation` / `animateTo` / `pageTransition` 里的 **`duration` 参数对三种弹簧曲线均不生效**（`AnimateParam.duration` 注释第 5 条，common.d.ts:3416）；不可 normalize，不能用 `ICurve.interpolate()` 取插值。因此挂弹簧的动画不要再依赖固定时长做时序编排。

### AU2 ✅ 弹簧 ICurve 可挂到属性动画与 TransitionEffect

- `AnimateParam.curve`（`ets/component/common.d.ts:3447` 起）注释「advised to specify the curve using the **Curve** or **ICurve** type」——`springMotion()` 返回的 ICurve 可直接用于 `.animation({ curve })`、`animateTo({ curve })`。
- `TransitionEffect.animation(value: AnimateParam): TransitionEffect`（common.d.ts:5504，`@since 10`，stagemodelonly）存在，故组件级转场可写 `TransitionEffect.opacity(0).animation({ curve: curves.springMotion() })`；注释限定 `AnimateParam.onFinish` 在该入口不生效，`combine` 链上一个 effect 的 animation 设置作用于其后的 effect。
- `TransitionEffect` 其余静态工厂（common.d.ts:5318–5517，均 `@since 10`）：`IDENTITY` / `OPACITY` / `SLIDE` / `SLIDE_SWITCH` / `translate` / `rotate` / `scale` / `opacity(alpha)` / `move(edge)` / `asymmetric(appear, disappear)` / `combine`。纯淡入淡出 = `TransitionEffect.OPACITY` 或 `TransitionEffect.asymmetric(TransitionEffect.opacity(0), TransitionEffect.opacity(0))`，与现 `ShareNoteDialog.ets:228-230` 同构。

### AU3 ⚠️ 本工程转场整改的边界（结合 AR2 与路由现状）

- AR2 已载：系统会屏蔽部分自定义转场（router 路线全屏蔽；navigation 主页↔二级页跳转屏蔽）。本工程无 router 页面跳转（`SyncPage.ets` 是未注册死代码，见 AR3），真实整页装载走 `windowStage.loadContent`（`EntryAbility.ets:181/249`、`MarkdownViewAbility.ets:69`），窗口级加载层无法做应用内转场。
- 因此 v2.26 的「淡入淡出」整改面限定在**单页内组件级转场**：① `Index.ets` 顶层 `topView` 条件渲染的单帧硬切换改 opacity TransitionEffect；② 抽屉 / 遮罩等组件动效曲线由 `Curve.EaseInOut` / 贝塞尔 `navCurve` 换弹簧（保留位移还是改纯淡入，按需求文档取舍——抽屉开合是组件运动非页面转场）；③ 弹窗体系（CustomDialogController / bindSheet）走系统组件自带转场，主张为「系统转场」不自定义。
- ⚠️ 弹簧曲线真机观感（过冲幅度、响应速度、与 `reduceMotion` 组件入参的配合）无文档承诺，XT2 目视验收；系统「减少动态效果」偏好仍按 U1 保持 ❓ 未核实，本版不接入系统偏好，只沿用组件级 `reduceMotion` 入参。

## AV 组：系统栏显隐与顶部状态栏融合（2026-12-08，v2.33 沉浸阅读前置核实，本机 API 26 SDK 声明核对）

> 背景：v2.33 沉浸阅读 / 场景级沉浸要「隐藏或融合状态栏与小白条」。AE 组只覆盖底部手势条（TYPE_NAVIGATION_INDICATOR）与 `expandSafeArea`，顶部状态栏内容色与整屏显隐接口未核实。来源为本机 DevEco Studio SDK `26.0.0.105`（apiVersion 26）的 `sdk/default/openharmony/ets/api/@ohos.window.d.ts` 声明，非官方 Agent 问答；全部接口 `@since ≤ 12`，满足 API 26 兼容下限。运行时行为（尤其分屏 / 悬浮窗 / 三折叠三形态）未验证，XT2 真机随 v2.33 验收。主窗口已全屏，见 AE1 hidumper 实测。

### AV1 ✅ 系统栏显隐：setWindowSystemBarEnable（@since 9）

- 签名（window.d.ts:4609 / 4631）：`setWindowSystemBarEnable(names: Array<'status' | 'navigation'>): Promise<void>`，另有 callback 重载。
  - `names` 为**要保留显示**的系统栏集合：传 `[]` 同时隐藏状态栏（status）与导航条（navigation）；传 `['status']` 只显状态栏、隐导航条；传 `['status','navigation']` 全显（恢复）。
  - 沉浸阅读隐藏两栏 = `setWindowSystemBarEnable([])`；退出恢复 = `setWindowSystemBarEnable(['status','navigation'])`。
- 这是显隐系统栏的**首选接口**。`setImmersiveModeEnabledState(enabled: boolean): void`（:8398，@since 12）是另一条整屏沉浸开关，但 d.ts 注释把它与 `setWindowLayoutFullScreen` 并列描述、语义更粗；本工程主窗口本就全屏（AE1），无需用它做布局，显隐精确控制走 `setWindowSystemBarEnable`。

### AV2 ✅ 状态栏内容色（深浅图标）：setWindowSystemBarProperties（@since 9 方法 / 字段更早）

- `SystemBarProperties`（window.d.ts:440 起）状态栏三字段：
  - `statusBarColor?: string`（@since 6）状态栏背景色，hex RGB/ARGB。
  - `isStatusBarLightIcon?: boolean`（@since 7）图标是否高亮（浅色），默认 false。
  - `statusBarContentColor?: string`（@since 8）状态栏**文字 / 图标内容色**，hex；d.ts 明写「设置后 `isStatusBarLightIcon` 失效」。v2.33「图标深浅跟随所在表面（默认 --ink、星图 --graph-ink）」用此字段。
- 方法 `setWindowSystemBarProperties(props: SystemBarProperties): Promise<void>`（:4713，@since 9；旧名 `setSystemBarProperties` 已 deprecated since 9，useinstead 之，新代码禁用旧名）。
- 导航条对应字段（AE2 已载）：`navigationBarColor`（@since 6）/ `isNavigationBarLightIcon`（@since 7）/ `navigationBarContentColor`（@since 8）。
- ⚠️ **仅全屏主窗口生效**：AE2 已载分屏 / 悬浮窗 / 自由多窗不立即生效、2in1 不生效，XT2 待实测；状态栏字段同组同源，预期同样限制，落地时按实际窗口形态降级（非全屏主窗口不强改内容色）。

### AV3 ✅ 状态栏高度取避让区，不写死，无独立状态栏枚举

- `AvoidAreaType`（window.d.ts:153 起）**没有独立的「状态栏」枚举**：
  - `TYPE_SYSTEM = 0`（@since 7）：系统默认区，d.ts 注释「包含状态栏与三键导航栏」——顶部状态栏高度取它的 `topRect`。
  - `TYPE_CUTOUT = 1`（@since 7）：刘海 / 挖孔区。
  - `TYPE_NAVIGATION_INDICATOR = 4`（@since 11）：底部小白条（AE2 已用，OpenHarmony 设备不支持三键导航语义）。
  - `TYPE_FLOAT_NAVIGATION = 5`（@since **26**）：浮动导航区，本版不用，仅记录存在。
- 取数：`getWindowAvoidArea(type: AvoidAreaType): AvoidArea`（:4323，@since 9，同步）；`AvoidArea`（:797）含 `topRect / bottomRect / leftRect / rightRect: Rect`（@since 7），状态栏高度 = `getWindowAvoidArea(TYPE_SYSTEM).topRect.height`（px，`px2vp` 换算）。
- 动态更新：`on('avoidAreaChange', Callback<AvoidAreaOptions>)`（:5444，@since 9）/ `off`（:5466）；EntryAbility 现有 TYPE_NAVIGATION_INDICATOR 分支（AE3 末条）同链路加 TYPE_SYSTEM 分支即可。三折叠各形态状态栏高度❓未记载，严禁硬编码原型的 28px，以回调实测为准。
- 另有 `getWindowAvoidAreaIgnoringVisibility(type)`（:4277）可在系统栏隐藏时仍取其几何，需要「隐藏后预留 / 还原高度」时评估。

### AV4 ✅ 工程边界与待实测

- 顶部状态栏融合**不需要新窗口接口**：主窗口已全屏（AE1），做法同 AE3——各页面根容器 / 滚动容器 `expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.TOP])` 让表面底色延伸到状态栏后方，交互控件仍按 `TYPE_SYSTEM.topRect` 避让；注意宿主 `clip(true)` 会阻断延伸（AE3 已载底部同源坑）。
- 隐藏系统栏后，ArkWeb 预览（沉浸正文）的网页内边距要随显隐同步，避免首行被复出的状态栏遮挡（设计 §5）。
- ❓ **无独立的系统栏显隐变化事件**：d.ts 无 `on('systemBar…')`，显隐由 App 自身调用驱动，状态在应用内维护；系统侧手势临时唤出系统栏时只能靠 `avoidAreaChange` 间接感知。
- ❓ 待 XT2 / API26 真机：`setWindowSystemBarEnable([])` 在三折叠 single/double/triple 三形态的实际效果与动画、复出手势、分屏 / 悬浮窗降级、`statusBarContentColor` 在深浅色与星图表面的实际呈现。模拟器可验调用不报错，证据不外推真机。

### AV5 ✅ 默认安全区避让与 expandSafeArea 的分工，及「双重避让」坑（2026-12-11，v2.42 真机 dump 实测）

- **实测来源**：XT2 真机（LAP-AL10，单屏形态，窗口 `[0,0,1140,2442]`，密度≈3px/vp）`hdc uitest dumpLayout` + `hidumper` 取证；系统状态栏窗口高 **117px**（39vp），应用内容根布局边界默认从 **y=117** 起（连续四层无 id 容器同起点）。
- **结论 1（两套机制独立叠加）**：全屏主窗口（AE1）下 ArkUI 仍对组件树做**默认安全区布局避让**——未特殊处理的组件，布局上沿自动从系统安全区内沿（TYPE_SYSTEM topRect 底边）开始；`expandSafeArea([SafeAreaType.SYSTEM],[TOP,BOTTOM])` 只把**绘制层**表面底色延伸进状态栏后方，**不移动布局边界**。故 ui layout dump 的 bounds 止于 y=117，但像素采样可见铺色已到物理顶——验证铺色必须看截图 / 像素，dump 只反映布局。
- **结论 2（双重避让坑，v2.34→v2.42 修复根因）**：在默认避让之上若再给控件手动叠加同方向的 `TYPE_SYSTEM.topRect` 高度（padding/margin/height），控件会被下推**两次**一个状态栏高度。实测 Appbar 容器 `[0,117][1140,402]`（高 285px）、汉堡按钮顶 y=245px，而单默认避让下按钮顶应≈129px，偏差 116px≈117px 一个状态栏。
- **修复范式（v2.42）**：手动 clearance 条件化——App 主动 `setWindowSystemBarEnable([])` 隐藏系统栏后默认避让回收（布局上沿回物理顶，具体 topRect 变化待本版复测确认），此时才需要手动下让；系统栏常显时手动值返回 0，交给默认安全区单独负责。沉浸意图由 `SystemBarController` 经端口回调发布 AppStorage 键 `systemBarsImmersive`（仅 `hidden` 档为 true，`full`/`statusOnly` 均 false），页面 `@StorageProp` 门控。
- ✅ **v2.42 真机复测（2026-12-11，XT2 单屏，HAP 99f5c47a）已回填①②的 Appbar 部分**：
  ① 待补沉浸态 topRect 时序；② 修复后 dump 实测——`ContainerModalStack` 应用内容根仍从 **y=117** 起（默认避让不变），`workspace-navigation-button` 汉堡按钮 `[24,128][168,272]`（顶 **y=128**，修复前 245，回落 117px 恰为一个状态栏，命中目标 ≈129±6），`workspace-more-button` 同高 `[972,128][1116,272]`，Appbar 行内库名 Text y=179、Agent 按钮 y=140，全部位于安全区内不被状态栏图标压住；③ 三形态与图谱 / 看图器沉浸态待续测。
- 旧待实测（保留）：`setWindowSystemBarEnable([])` 后 `getWindowAvoidArea(TYPE_SYSTEM).topRect.height` 是否归零、`avoidAreaChange` 是否回调及时序；修复后图谱顶栏与沉浸浮层位置；三形态（single/double/triple）常显顶栏位置与铺色连续性。

## AW 组：Canvas 渲染上下文的线帽 / 连接样式是字符串联合，不是 LineCapStyle 枚举（2026-12-09，v2.35 35.5 编译实测，本机 API 26 SDK 声明核对）

> 背景：35.5 反链热边需要圆头点线流，按图形 Shape 组件（`Icons.ets` 的 `.strokeLineCap(LineCapStyle.Round)`）的经验在 Canvas `CanvasRenderingContext2D` 上写 `ctx.lineCap = LineCapStyle.Round`，ArkTS 编译直接报 `10505001 Type 'LineCapStyle' is not assignable to type 'CanvasLineCap'`（3 处）。来源为本机 DevEco Studio SDK `26.0.0.105` 的 `sdk/default/openharmony/ets/component/canvas.d.ts` 声明与一次失败 + 一次通过的构建对照。

### AW1 ✅ Canvas 上下文用字符串字面量联合类型，枚举名属于 ArkUI 组件属性层

- `canvas.d.ts:70` 声明：`declare type CanvasLineCap = "butt" | "round" | "square";`，`:1997` `lineCap: CanvasLineCap;`——Canvas 2D 上下文（`RenderingContextSettings` 配套的 `CanvasRenderingContext2D`）沿用 W3C Canvas 风格，线帽赋**字符串字面量**：`ctx.lineCap = 'butt' | 'round' | 'square'`。
- `LineCapStyle`（枚举成员 `Butt / Round / Square`）是 ArkUI 通用绘制属性枚举，只用于组件链式属性如 `.strokeLineCap(LineCapStyle.Round)`（见 `entry/src/main/ets/common/Icons.ets:388` Path/Shape 场景），与 Canvas 上下文类型不兼容，互不可赋值。
- 同族区分（同一 W3C 风格，canvas.d.ts 内均为字符串联合，非枚举）：`CanvasLineJoin = "miter"|"round"|"bevel"`、`CanvasTextAlign = "left"|"right"|"center"|"start"|"end"`、`CanvasTextBaseline`、`CanvasDirection` 等；在 Canvas 上下文上写这些属性一律用字符串，不要凭组件层枚举名猜（硬约束 18 的又一实例：同名概念两套类型）。
- 实测修复：`KnowledgeGraphPage.ets` 热边分支 `ctx.lineCap = 'round'`（反链点线）/ `'butt'`（出链实线与复位）后 BUILD SUCCESSFUL。
- ❓ 待真机：圆头在 2.6px 细点线（dash `.001/.03` 比例制）下的实际点形观感、与 Butt 实线流的视觉差异，XT2 随 35.5 验收目视。

## AX 组：ArkWeb 内核预热 `WebviewController.initializeWebEngine()`（2026-12-11，冷启动性能优化 §8，本机 API 26 SDK 声明核对）

> 背景：v2.43 让跳过启动页即提前挂载工作区 Web（§7），但首个 NWeb 创建时才付的 ArkWeb 内核 DLL 加载 + 全局初始化（冷启动文档 §1 实测内核初始化 + 渲染进程 fork 合计约 1.5s）仍在点击之后。核对本机 DevEco Studio SDK `26.0.0.105` 的 `sdk/default/openharmony/ets/api/@ohos.web.webview.d.ts`，找官方的内核预加载入口。

### AX1 ✅ 静态方法签名、起始版本与三条 JSDoc 硬约束

- 归属：`declare namespace webview` 内 `class WebviewController`（d.ts:2744）的**静态方法** `static initializeWebEngine(): void`（d.ts:2765）。工程侧 `import { webview } from '@kit.ArkWeb'`（`@kit.ArkWeb.d.ts` 仅 `import webview from '@ohos.web.webview'; export { webview };`），调用形式固定为 `webview.WebviewController.initializeWebEngine()`。
- 起始版本：**@since 9**（atomicservice @since 11），API 26 下限内可用，无版本解禁问题。
- JSDoc 原文三条约束：①「Loads the DLL file of the web engine. This API can be called before the Web component is initialized to improve the startup performance. The frequently visited websites are automatically pre-connected.」②「**cannot be called in an asynchronous thread. Otherwise, the system breaks down.**」——只能主线程调，进 TaskPool / Worker 会崩；③「takes effect globally and needs to be called only once in an application lifecycle.」——全局一次。
- 落点：`EntryAbility.onWindowStageCreate` 在 `windowStage.loadContent(...)` 之后用主线程 `setTimeout(0)` 进入 `preheatWebEngine()`，布尔守卫 `webEnginePreheatStarted` 保证一次，整体 try-catch（失败回退到建 Web 组件时内核自行初始化，不阻断启动）。不创建任何 Web 组件、不产生 surface，故不回退 §2 延迟挂载换来的首帧收益。

### AX2 ✅ 同族两个静态 API 本仓不采用的理由（d.ts 同文件核对）

- `WebviewController.setLazyInitializeWebEngine(lazy: boolean): void`（d.ts:1483，@since 22）：仅控制调 `CookieManager` 时是否延后内核初始化（lazy=true 时等 Web 组件创建或 `initializeWebEngine`）。本仓没有在 Web 组件创建前用 CookieManager 的链路，无需引入。
- `WebviewController.prepareForPageLoad(url, preconnectable, numSockets): void`（d.ts:3843，@since 10）：网络预连接 / socket 预建，针对远端 URL。本仓编辑器 / 预览页面走 `resource://rawfile/` 本地协议（见 B 组 ArkWeb 跨域条目），无网络预连接收益，不采用。

### AX3 ❓ 真机收益待复测

- SDK 只声明「提升启动性能」，未给毫秒数。预热把多少内核初始化成本真正移出「点击跳过 → 内容可见」空窗，需 XT2 真机 SmartPerf / 体感复测；模拟器（x86_64）内核加载耗时不外推真机。该预热是独立可回退增量，删除 `preheatWebEngine` 调用即恢复 §7 行为。

## AY 组：bindMenu / bindContextMenu 的触发语义与定位能力（2026-12-12，v2.49 笔记内图片跟手浮条前置核实，本机 API 26 SDK `26.0.0.105` 声明核对）

> 背景：v2.49 要在简单模式编辑态点按正文图片时弹「跟手浮条」（查看 / 替换 / 删除 / 更多），用户明确要求「尽量用上鸿蒙的跟手展示」。核实 ArkUI 菜单类通用属性是否比现有 `bindPopup` 锚点体系更合适。核对文件：`sdk/default/openharmony/ets/component/common.d.ts`、`component/enums.d.ts`。

### AY1 ✅ bindContextMenu 只响应长按 / 右键，不响应轻点

- `common.d.ts:21495` 声明 `bindContextMenu(content: CustomBuilder, responseType: ResponseType, options?: ContextMenuOptions): T`（@since 8）；`enums.d.ts:2979` `declare enum ResponseType { RightClick, LongPress }`，JSDoc 原文：RightClick = "Shows the shortcut menu by right-clicking the text"，LongPress = "The menu is displayed when the component is long-pressed"。**两个成员都不是轻点（tap/click）**——本需求触发手势是点按，直接绑 `bindContextMenu` 不会在点击时弹出。
- @since 12 重载 `bindContextMenu(isShown: boolean, content: CustomBuilder, options?)`（common.d.ts:21562）虽可用布尔状态手动控制显隐，但此时它只是「带 ContextMenu 样式的受控弹层」，触发时机仍要自己在 onClick 里翻转 isShown，并未省掉手势处理；且其定位走 `ContextMenuOptions` / `Placement`，与下面 AY2 的限制相同。
- 另有 `bindContextMenuWithResponse`（:21526，@since 23）与 `bindContextMenuByResponseType`（:21511）同族，仍以 ResponseType 为入参，语义不变。

### AY2 ✅ bindMenu 是组件级静态菜单，锚点是组件本身而非任意坐标

- `common.d.ts:21466` `bindMenu(content: Array<MenuElement> | CustomBuilder, options?: MenuOptions)` 与 :21480 @since 11 的 `bindMenu(isShow, content, options?)` 重载；JSDoc（:14951-14952）明确默认 `Placement.BottomLeft`——相对**绑定它的那个组件**摆放。
- 本需求的浮条锚点是 Web 组件内部一张图片的 `getBoundingClientRect()`（Web 是单一 ArkUI 组件，图片不是 ArkUI 节点），没有可绑定的图片级组件；要贴图片边缘仍需像现有块浮条那样插 Blank 锚位 + 手动几何换算，`bindMenu` 提供的组件相对定位帮不上忙，反而失去现有 `calculateAnchoredPopupLayout` 的键盘避让 / 上下翻转 / 越界夹取能力。

### AY3 结论（v2.49 采用）

- 笔记内图片跟手浮条**不引入** `bindMenu` / `bindContextMenu`，沿用 v1.18 块浮条已验证的 `bindPopup` + Blank 锚位 + `calculateAnchoredPopupLayout` 体系（`PreviewBlockToolbarAnchor.ets`、`Index.ets` 块表格浮条链路），新场景只复用不新造。
- 鸿蒙「跟手」在本场景的正确落法 = 图片点击几何（viewport 坐标经 webAreaVp 换算）驱动锚位 + popup 自动翻转夹取 + 键盘 inset 避让，而不是菜单组件；删除确认仍用 `promptAction.showDialog`（中心对话框，破坏性动作不强求贴手，保证取消焦点安全）。
- 全仓 grep 确认 `onContextMenuShow` 在 SDK d.ts 中无声明（无此公开事件，不可凭记忆使用，硬约束 18）。
- ❓ 待真机：popup 锚点在三折叠单屏 / 双屏 / 三屏各形态与软键盘弹起时的夹取表现，随 v2.49 XT2 目视验收回填。

## AZ 组：v2.66 鸿蒙原生能力进化前置核实（2026-12-18，本机 DevEco SDK d.ts 声明核对）

> 来源：`/Applications/DevEco-Studio.app/Contents/sdk/default/{openharmony,hms}/ets` 的 d.ts 声明逐条 grep（`@since` 取声明上方最近一条 JSDoc）。**只核对了接口存在、起始版本与 `@permission` 标注**；运行时行为、XT2 表现一律 ❓，随对应原生版本实测回填。服务 [v2.66 需求文档](../releases/v2.66/需求文档.md)（设计稿版）。

### AZ1 ✅ 外观主题三态：`ApplicationContext.setColorMode`（@since 11，无权限）

- `application/ApplicationContext.d.ts:326` `setColorMode(colorMode: ConfigurationConstant.ColorMode): void`，@since 11，无 `@permission` 标注。
- 「跟随系统」= 传 `COLOR_MODE_NOT_SET`（❓ 枚举值名以 `@ohos.app.ability.ConfigurationConstant` 为准，落码时再核）；现有深浅回调见 本文件 P1。
- ❓ 设置后 Web 预览 / 编辑器的 `prefers-color-scheme` 是否同步翻转未记载，原生版本须实测；现有 `appThemeForColorMode` 只读系统值，需改为「用户选择优先」。

### AZ2 ✅ 外接键盘快捷键：`keyboardShortcut`（@since 10）+ `onKeyEvent`

- `component/common.d.ts:21908` `keyboardShortcut(value: string | FunctionKey, keys: Array<ModifierKey>, action?: () => void)`，@since 10，组件通用属性。
- 编辑器 / 预览在 ArkWeb 内，Web 获得焦点时按键先进 Web；Web 内 CodeMirror 自身绑定（Ctrl+B / I / Z）与 ArkUI `keyboardShortcut` 的优先级 ❓ 未记载，原生须实测，冲突时以 Web 内处理为准、ArkUI 侧只绑全局导航类快捷键。
- 现有仓内 `onKeyEvent` 仅用于弹层 / 分隔条局部键盘操作（L-12 / L-13 / L-14），无全局快捷键先例。
- v2.68 落码补充（2026-12-19，本机 API 26 声明与官方指南核对）：同一组件支持链式注册多个 `keyboardShortcut`，键名字符串区分大小写；`FunctionKey` 无 Enter，故 `Ctrl+Shift+Enter` 走根 `onKeyEvent` 的 `KEYCODE_ENTER` + `getModifierKeyState(['Ctrl','Shift'])`。组件无需自身获焦、挂到获焦窗口树即可（文档口径）；全局快捷键优先于同组件 `onKeyEvent`，键盘事件按焦点沿组件树分发。Web 获焦时原生与 CodeMirror 的实际优先级仍 ❓，须在 XT2 上用外接键盘验收，不能从声明推断。v2.68 的 Node 源级测试 / 签名构建不证明按键已在设备触达。

### AZ3 ✅ 选区菜单扩展：Web `editMenuOptions`（@since 12）/ `selectionMenuOptions`（@since 12）/ `bindSelectionMenu`（@since 13）

- `component/web.d.ts:7662` `editMenuOptions(editMenu: EditMenuOptions)` @since 12；`EditMenuOptions.onCreateMenu(menuItems: Array<TextMenuItem>): Array<TextMenuItem>`（`text_common.d.ts:1413`，@since 12）可在系统默认菜单项后追加自定义项。
- `web.d.ts:7586` `selectionMenuOptions` @since 12；`web.d.ts:7688` `bindSelectionMenu` @since 13。
- 设计取舍：**优先 `editMenuOptions` 扩展系统选区菜单**（视觉、手柄、翻转与无障碍跟系统一致），而不是自绘浮条；自绘只作 ❓ 降级（若扩展项在 XT2 上不显示或数量受限）。与 v1.18 块浮条互斥规则见 v2.66 §66.3。

### AZ4 ✅ 朗读：CoreSpeechKit `textToSpeech.createEngine`（@since 4.1.0(11)，无权限）；SpeechKit `TextReader` ❌ 本工程不用

- `hms/ets/api/@hms.ai.textToSpeech.d.ts:40` `createEngine` @since 4.1.0(11)，文件内无 `@permission` 标注 → 前台朗读可零新增权限。
- `@hms.ai.textReader.d.ets:38` `TextReader.init` 标注 `@permission ohos.permission.KEEP_BACKGROUND_RUNNING`（@since 5.0.0(12)）——**新增权限违反硬约束 13**，且系统听筐面板形态不可控，本工程不采用。
- 推论：朗读只在前台进行，切后台即暂停（与 本文件 N1 「不开假后台」一致）；❓ 中文音色、离线可用性、单次文本长度上限未核，原生版本实测。

### AZ5 ✅ 桌面服务卡片：Form Kit `FormExtensionAbility` + `formBindingData`（@since 9，无权限）

- `@ohos.app.form.FormExtensionAbility.d.ts:48` `declare class FormExtensionAbility`；`@ohos.app.form.formBindingData.d.ts:48` `createFormBindingData` @since 9；`formProvider` 文件无 `@permission` 标注。
- 卡片跳转沿用静态快捷方式的 want 参数语义（本文件 AO1 `yaoshi_shortcut`），dev 双包的 bundleName 问题同 本文件 AO2。
- 隐私：卡片显示笔记标题属于本机桌面展示，不涉及埋点（硬约束 16 不受影响）；v1.60 库门禁锁开启时卡片不得显示标题。❓ 卡片刷新频率上限、ArkTS 卡片可用组件子集、三折叠展开态桌面网格列数均未核。

### AZ6 ✅ 候选能力声明核对（未进 v2.66，供需求池引用）

| 能力 | 接口（d.ts 位置） | 起始 | 权限 | 结论 |
| --- | --- | --- | --- | --- |
| 附件系统预览（PDF / Office / 音视频） | `@hms.filemanagement.filepreview.d.ts:63` `openPreview` | 4.1.0(11) | 无标注 | ✅ 可零权限接入，待立项 |
| 语音输入转文字 | `@hms.ai.speechRecognizer.d.ts:35` `createEngine` | 4.1.0(11) | ❓ 需麦克风权限（未在 d.ts 标注，平台规则要求） | ⚠️ 新增权限需用户拍板（硬约束 13） |
| 生物识别解锁库门禁 | `@ohos.userIAM.userAuth.d.ts:1889` `getUserAuthInstance` | 10 | `ACCESS_BIOMETRIC` | ⚠️ 新增权限需用户拍板 |
| 手写批注 | `@hms.stylus.HandwriteComponent.d.ets:45` `HandwriteComponent` | 5.0.0(12) | 无标注 | ❓ 产物格式与 Markdown 关系未定 |
| 实体识别 / 分词（自动标签候选） | `@hms.ai.nlp.textProcessing.d.ts:147` `getEntity` / `:129` `getWordSegment` | 5.0.0(12) | 无标注 | ❓ 端侧、内容不出设备，价值待评估 |
| 碰一碰分享 | `@hms.collaboration.harmonyShare.d.ts:456` `on` | 5.0.0(12) | ❓ 未核 | ❓ |
| 跨端接续 | `@ohos.app.ability.UIAbility.d.ts` `onContinue` | ≤26 | ❓ 未核 | ❓ 后置 |
| 右键 / 长按上下文菜单 | `common.d.ts:14953` `bindContextMenu` | 26.0.0 | 无 | ✅ 可用于鼠标右键菜单（AY1 已核语义） |
| UI Design Kit 组件 | `@hms.hds.HdsSnackBar` / `HdsActionBar`（@since 6.0.0(20)）、`hdsMaterial`（@since 6.1.0(23)） | ≤26 | 无 | ✅ 存在；本仓仍自绘（J-1 风格结论不变） |

## BA 组：外观主题三态的真实系统明暗源（2026-12-18，v2.67 实现中核实）

### BA1 ✅ `uiAppearance.getDarkMode()`：独立的系统深浅色查询（@since 20，无权限）

- 本机 API 26 SDK 的 `ets/api/@ohos.uiAppearance.d.ts:28-71` 声明 `uiAppearance.DarkMode`（`ALWAYS_DARK = 0`、`ALWAYS_LIGHT = 1`）与 `getDarkMode(): DarkMode`，均为 `@since 20`；文件内无 `@permission` 标注（API 19 及以前的系统接口限制已不适用于当前 API 26 下限）。`@kit.ArkUI.d.ts` 确实导出 `uiAppearance`，导入方式 `import { uiAppearance } from '@kit.ArkUI';`。
- 本机 d.ts 注释为「Obtains the current system dark mode configuration」；官方 API 参考（2026-12 版）标注 Phone 20+ / Tablet 20+ / PC 2in1 20+，返回值是「系统当前的深色模式配置」，错误码 500001 为内部错误。来源：[`@ohos.uiAppearance`](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/js-apis-uiappearance)、[OpenHarmony API 声明](https://github.com/openharmony-rs/openharmony-docs/blob/e42bd18a89ff75e48e3effdf3d58748376c2caec/zh-cn/application-dev/reference/apis-arkui/js-apis-uiappearance.md)。
- ✅ 工程结论：`AppTheme.readSystemAppTheme(fallback)` 统一从该接口读取真实系统明暗；`setColorMode` 会带应用级覆盖，不能把 `context.config.colorMode` / 回调参数当作唯一真源。首帧前、回前台、系统回调、设置切换与只读 Markdown 入口都用该接口；异常时退回已有系统追踪值（再退 `context.config.colorMode`，最后回 `light`），读取失败不阻断启动。
- ⚠️ SDK 声明 / 官方文档核对，不等于 API 26 设备实测：XT2 上 `setColorMode` 固定浅/深色后 `getDarkMode()` 是否仍返回真实系统配置、以及 `onSystemConfigurationUpdated` 在该状态下的回调行为，待真机主题切换回归回填。P1 的 API 24 下限记述保留作历史；本工程现行下限为 API 26。
