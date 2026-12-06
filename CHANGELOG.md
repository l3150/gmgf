# 更新日志

本仓从零长出，没有向后兼容包袱，版本号只用于标记**可交接的里程碑**。

## v0.5.0 — 2026-12-06

设计文档里剩下的三个 Feature 全部落地，验收全部由审查侧独立跑门禁 + 独立探针，不看实现者自述。

```
F061  依赖扫描      all 4198 → 4202   dependency 53   独立探针：10 种引用形态
F062  事件总线      all 4202 → 4261   events_cross 59 独立探针：10 组语义
F063  数据所有权    all 4261 → 4301   health_ownership 40  独立探针：8 组语义
compat 全程 10/0
```

治理机制在这三仗里被真问题打了三次，都当场修：

- **R3**：`start` 冻结出空 `allowed_paths`（等于什么都没授权，实现者跑完一轮才发现）；`scope` 把状态机自写文件与 Godot 自动产物（`*.uid`、不入库视频）判成越界。
- **R4**：runner 把 MSYS 路径 `/c/…` 传给 Python，`abspath` 变成 `C:\c\…`，授权文件永远找不到。
- **R5**：guard 把新增测试套件的 `const XxxSuite = preload(...)` 管线行判成「协议外未授权修改」。修法不是放宽：残差忽略空行与管线行，但既有 preload 被**替换或删除仍然拒绝**，新增三条用例（A6c 放行 / A6d 替换必失败 / A6e 删除必失败）。

治理测试：**A 32 / B 28 / C 9 = 69 用例**。

### 实现路线的一处调整

codex 在 F061 上连败两次（第二次零文件改动、重复报告完成），按「同一问题连续两次修复失败即停」改派 dsh；dsh 在 F061 修复、F062、F063 上一共三次交付全部一次合格，自报数字与审查侧实跑逐字一致。后续默认走 dsh。

### 一处诚实的边界

F063 的「唯一写入者」是**文本级静态扫描**：能抓 `_health =` 出现在别的模块、能抓 reader 自己写状态，抓不到运行期用反射或字符串属性名动态写值。所以它是流程级完整性证明，不是系统级隔离。

## v0.4.1 — 2026-12-05

推到远端，CI 第一次真跑。**红的**，而且红得有价值：三个只有 Linux 才暴露的问题。

```
本地（Windows）  all 4149/0   compat 10/0
第一次 CI        all 4138/2   compat 0/1
修完 CI          all 4149/0   compat 10/0   ← 与本地逐字一致
```

### 1. 引擎路径写死了 Windows（真 bug）

`compat_suite.gd` / `compat_runner.gd` 里是 `OS.get_executable_path().get_basename() + "_console.exe"`。
Linux 的可执行文件叫 `godot`，拼出来是 `godot_console.exe`——不存在，独立宿主起不来，
于是两条断言（`独立宿主退出协议不符`、`all 在 integration3 前通过 803 条`）同时红。

改成：Windows 且 `_console.exe` 存在才用，否则用当前可执行文件。

### 2. Python 解释器名写死（真 bug）

`OS.execute("python", …)`。Ubuntu 上通常只有 `python3`。改为按平台探测，`python3` 优先。

### 3. CI 上只看到数字，看不到原因（自己的工具问题）

`gate.sh` 失败时只打 `[all] pass=4138 fail=2`，一行 FAIL 都不打——所以第一次 CI 红了我完全不知道是哪两条。
改成失败时把 `FAIL` 行和 `SCRIPT ERROR` 打出来。**这条是给未来的自己省一次往返。**

### 顺带

- `fetch-depth: 0`（`F050-A12` 要 `git show 7bfb442`、`F052-A12` 要 `git log --grep`，浅克隆必假红）
- `actions/checkout@v5`
- 并发取消（同分支连推不排队）

### 意义

从这一版起，「4149 条断言全绿」不再只是本机结论：**Ubuntu + Godot 4.5.stable.official.876b29033 上逐字相同**。
仓库 https://github.com/l3150/gmgf（私有）。

## v0.4.0 — 2026-12-05

编辑器工具从"能看"变成"能用"。v0.3.0 交付的 8 个面板有一个致命缺口：**真编辑器里全是占位文本**。

```
all    4149 / 0        （+112）
compat   10 / 0
72 个测试套件 · 新增 editor_wiring / editor_cache
```

### F059 把面板接到真实数据（`40f6c82`）

v0.3.0 的 8 个面板只有 `refresh(model)`，而 `plugin.gd` 从不调用它——没人喂数据，界面上只有
`Awaiting model data`。64 条断言全绿，因为**断言验证的是分层，不是可用性**。

修法：新增模型层 `addons/gmgf/editor/panel_feed.gd`，负责打开 Profile、扫索引、算装配与依赖图、跑数据校验，
然后 `push_to(docks)` 一次刷 8 块；`plugin.gd` 仍然 40 行、零文件读取、零业务逻辑。

钉住这个缺口的断言：

- 8 个面板**逐个**都不许等于占位文本（不是只看第一个）
- 从面板文字正则抠出的 `Modules: N` 必须等于索引行数（证明数字不是硬编码）
- `plugin.gd` 源码里必须出现 `panel_feed`（证明线真的接了）

自查实测：`Modules: 58 / Index only: 0 / Disk only: 0`、`Installed: 3`、`Ordered: 3 / Services: 3`、
`Nodes: 3 / Edges: 0 / Layers: 1`、`Files: 5 / Problems: 0`。

### F060 刷新不再拉起引擎进程（`14ce4c3`）

F059 为了在编辑器里读 Profile 声明，用 `OS.execute()` 拉起一个 headless 引擎子进程。
但 `filesystem_changed` 直连刷新——**每保存一个文件就多一个进程，卡 1–3 秒**，临时目录还不删。

修法：Profile 声明按 `路径 + mtime + 大小` 缓存；`plugin.gd` 复用同一个 feed 实例让缓存跨刷新生效；
临时目录靠 `DirAccess.create_temp` 的自动回收（已用探针实测：持有 `true` → 释放 `false`）。

关键设计：**读取器可注入**（`runtime_reader: Callable` + `read_count()`）。没有这个缝，这段代码在无头门禁里一行都测不到，只能靠人在编辑器里数。

### 点检清单（`064ea58`）

`docs/EDITOR-TOUR.md`：怎么开工程、怎么启用插件、8 个面板各该显示什么数字、三个让它动起来的练习（弄坏一个 JSON / 删一个模块 / 换 Profile）、以及报错怎么记。

### 仍未做

- 编辑器模式的真子进程路径（`is_editor_hint()` 分支）只能靠注入缝间接覆盖
- 面板刷新没有做防抖：连续保存 N 次会跑 N 次索引扫描（扫描很便宜，Profile 读取已缓存）
- 没有人在真编辑器里点过这 8 个面板（`docs/EDITOR-TOUR.md` 就是为这个写的）

## v0.3.0 — 2026-12-05

Phase 7 要求的 8 项编辑器工具补齐。`plugin.gd` 从 2 行空壳变成真正的 EditorPlugin。

```
all    4037 / 0        （+270）
compat   10 / 0
70 个测试套件 · 新增 editor_catalog / editor_profile / editor_graph / editor_feed / editor_data / editor_dock
```

### 8 个工具

| 工具 | 数据来源 | 关键能力 |
|---|---|---|
| 模块浏览 | `docs/04-modules/MODULE_INDEX.md` × `addons/gmgf/**` | **双向比对**：文档有磁盘无、磁盘有文档无，两个方向都报 |
| 模块安装 | catalog → `GmgfProfile.modules` | 重复安装拒绝、卸载保留覆盖项、save→open 往返全等 |
| 项目装配 | `GmgfDependency.plan()` | 启动顺序直接取拓扑序、服务冲突、缺依赖、能力缺口 |
| 配置编辑 | profile 的 `name` / `overrides` | 只认已声明模块；拼错的覆盖键单独报出 |
| 依赖图 | plan 的声明边 | 分层 + **环检测**（A→B→A、自依赖都有正向对照） |
| 事件监控 | 复用 `GmgfInspectorModel` | 环形缓冲不重写；过滤、暂停仍计数、注入时钟算 eps |
| 状态机监控 | `history()` / `active_path()` | 幂等轮询（不重复记同一转换）、guard 拒绝进 errors |
| 数据验证 | 复用 `core/data/schema` | 坏语法报行号、缺字段、类型错、深层 `a.b[2].c` |

### 架构：一层能测，一层只能看

- **模型层** `addons/gmgf/editor/*_model.gd`（`RefCounted`）：纯逻辑，headless 可断言，路径由调用方传入，零 `res://` 字面量、不碰 `EditorPlugin`
- **面板层** `*_dock.gd`（`Control`）：只把模型给的字符串和数字摆上去，**零数字字面量、零文件读取**（有源码扫描断言）
- `plugin.gd` 限死 32 行、8 次 `add_control_to_dock`，不许有业务逻辑

理由：编辑器 UI 在 headless 门禁里跑不了。逻辑写进面板就等于这 8 项一条都测不了，只能是「看起来有」。

### 第一次跑就揪出 4 处索引缺口

模块浏览对真实仓库跑出 `Disk only: 4`——`core.ai`、`core.dependency`、`core.lifecycle`、`core.result` 四个真实模块从未登记进 `MODULE_INDEX.md`（索引里只写了设计期的名字：`core.module_manager`、`core.event_bus` 等）。补 4 行后重拍：58 个模块、双向差异 0。**工具的价值第一次运行就兑现了。**

### 截图

`tools/capture_editor.sh` 用 `--rendering-driver opengl3` 起真窗口，把 8 个面板摆一屏拍三张（基线 / 扩展装配 / 验证告警），1280×720，sha256 互异。三张图彼此自洽：加一个 `preview.report` 模块 → 装配阻断、状态机 `blocked`、事件 `validation.failed`、数据面板列出 2 条真实诊断。

### 仍未做

- CI 未在真实远端跑过（仓库无 remote）
- 编辑器工具只做过「无头断言 + 真窗口截图」，没做过人工在 Godot 编辑器里点一遍

## v0.2.0 — 2026-12-04

第一局能真打完的牌局跑通了。这一版不动玩法设计，只做**装配验收**：用框架自己组一局游戏，缺口出在哪儿就补哪儿。

```
all    3767 / 0        （+134）
compat   10 / 0
64 个测试套件 · 新增 cardkit_draw_for / carddemo / health_heal
```

### 新增

- **`examples/card_demo/`**：一局完整的卡牌对战（挑牌、能量、抽牌、受伤治疗、敌人回合、胜负、重开）。零美术，纯 `Control`；**逻辑层 `match.gd` 不进场景树**，UI 只读 `status()`。玩法数值（30 血、3 能量、6 点伤害、12 张牌组）全部在 `data/*.json`，四个 `.gd` 里除 0/1 外零数字字面量（有扫描断言 + 违规样本对照）。
- **`kit.cardkit.draw_for(参与者)`**：宿主能在不推进回合的情况下给双方发初始手牌。`draw()` 改为 `return draw_for(current_participant())`，语义未变。
- **`health.heal(amount, source_id)`**：活着的人可以回血了。原地生效、裁剪到上限、零值与死亡期静默、非法值拒绝、发一次带 `source_id` 的 `HEALTH_CHANGED`。

### 两个真缺口（都是"机制只有减法"）

- **发不出双方手牌**：`draw()` 内部写死只给 `current_participant()` 抽牌。要满足"双方各 5 张、仍是第 1 轮"，宿主只剩两条歪路——用 `end_turn()` 转一圈（回合数变 2，显示是假的）或从外部塞手牌（`hand_cards()` 只返回副本）。两条都是伪造状态。
- **活人不能回血**：`health` 有扣血、有复活死者、有改上限，唯独没有治疗。demo 最初的绕法是"销毁旧组件 + 按新血量造一个"——测试全绿，但旧订阅全部失联、这次变更**不发 `HEALTH_CHANGED`**（成就/日志/UI 绑定收不到）、外部持有的引用读到空。判据：**demo 里任何"重建对象来实现一次状态变更"的代码，都等于框架缺一个动作 API。**

### 一条测试设计教训

上一轮 demo 里有一条断言 `F050-A3-mend-releases-old-component`：断言治疗后旧组件变成 `NAN`。它是**把缺口写成了契约**——缺口补上后它必然红，而且看起来像回归。同类还有 `git diff HEAD -- addons/` 为空（只要后续 Feature 合法改框架就永久假红）。

改法：把断言**反写**成新契约（组件实例不变、旧引用读到新血量），而不是删掉；把"工作区干净"改成"某一提交本身没碰 addons"这种永久成立的历史事实。断言数不减。

### 已知边界

- `card_demo` 只有 5 种卡、一个按固定优先级出牌的敌人。它是**验收样本**，不是可玩的游戏。

## v0.1.0 — 2026-12-04

框架完成，游戏内容尚未开始。以下数字全部可用 `bash tools/gate.sh` 复现。

```
all    3633 / 0
compat   10 / 0
63 个测试套件 · addon 10,270 行 · 测试 16,446 行
```

### 交付内容

- **core 19 个模块**：模块清单与依赖解析、生命周期、事件总线、数据加载与存档、普通 FSM / HFSM / 并行域 / 栈机 / 行为树 / 动画桥、调度器、标签、能力声明、操作请求协议、运行时 Inspector、8 个 `service.*` 服务（random / time / settings / pool / input / localization / audio / scene）。
- **gameplay 21 个模块**：属性、生命、战斗、效果、装备、背包、技能、回合、卡牌、成长、掉落、货币、任务、商店、对话、制作、生成、成就、阵营、AI 决策、事件总线注入。
- **6 个扩展包**：cardkit / rpgkit / roguelikekit / survivalkit / cultivationkit / strategykit。每个包只做装配与胶水，核心模块零改动。
- **证据**：`docs/evidence/` 下 5 张运行时截图（HUD / Inspector / 服务演示）、11 份性能基准快照、各阶段验收文档。

### 设计上的硬约束（都有断言守着）

- **机制不含规则**：核心与 gameplay 模块里不出现具体数值与玩法字面量，规则一律走 `.tres`/`.json` 声明。
- **确定性**：随机可播种/快照/重放，时间可注入，`core/service/**` 禁止出现引擎符号（源码扫描进断言）。
- **释放即干净**：每个服务 `dispose()` 后不持引用，对象池报未归还数。
- **AI 不得自评通过**：任务状态只能由独立复核方写入 `done`。

### 修复的真 bug

- **`StringName` 排序不是字典序**：`Array[StringName].sort()` 按内部驻留指针排序，表现是「单跑该套件绿、跑全量 `all` 红」，跨进程不稳定。位置：`wallet.gd`、`ability_set.gd`。改为按 `String(a) < String(b)` 排序，并加了带正向对照的源码扫描断言（先塞违规样本证明扫描器有效，再全仓 0 命中）。
- **玩法组件各建一条私有事件总线**：`attribute`/`health`/`combat`/`effect` 各自 `GmgfEventBus.new()`，全局总线在玩法层被架空，宿主无法汇总。补一层可注入的转发壳，不注入时行为与事件编号完全不变（有反向断言）。
- **门禁自己产生脏改动**：`all` 每次跑会启动基准子进程往 `docs/evidence/bench` 写快照，而调度器是「门禁通过即提交」，等于把基准噪音塞进历史。基准改为可 `--out=` 注入，套件内写 `user://`。
- **HUD 显示拼接路径**：演示层曾把状态名拼成展示字符串，改为只显示真实状态路径与真实来源数字，并加反向断言禁止拼接。

### 已知边界

- 只在 **Windows 11 + Godot 4.5 headless** 上验证过；`.github/workflows/gate.yml` 是照同一条命令写的，**未在真实 CI 跑过**（本仓无远端）。
- 性能基准是单机相对值，不构成跨机器承诺。
- 框架面向「宿主装载模块」的用法，宿主本身（存档持久化、真实场景、多人同步）不在本仓范围。
