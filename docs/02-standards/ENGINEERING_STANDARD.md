# 工程开发与审查规范

> 本文件是**工程规则的唯一权威**。其他文件只能指路（路径 + 节名），不得复制正文。
>
> **完成标准不在本文件。** 唯一权威是 `tools/feature_status.py` 的状态机、`tools/run_features.sh` 的门禁判定与 `docs/evidence/feature-baseline.json` 的当前基线。本文件只描述行为，不另立门槛。

## 状态标注

| 标注 | 含义 | 是否构成约束 |
|---|---|---|
| ACTIVE | 现行规范，已实现或已在执行 | 是 |
| PLANNED | 已批准、尚未实现；落地并验收后改标 ACTIVE | 否（落地前不得作为验收依据） |
| PROPOSED | 未批准的架构提案，讨论中 | 否 |
| HISTORICAL | 历史快照，保留原始数值 | 否 |

**同一节内可以按条标注**：一节整体 ACTIVE 不代表其中每条都是 ACTIVE，反之亦然。典型例子：EventBus 当前的 `ERR_BUSY` 重入契约是 ACTIVE，而「被拒绝发布的计数」还未实现，属 PLANNED（F062A）。出现同节混排时，逐条标注到句末，不留模糊。

**HISTORICAL 不等于全部失效。** `docs/PHASE1-CONTRACT.md`～`PHASE8-CONTRACT.md` 与已关闭的 `F0xx-SPEC.md` 里，三类内容要分开看：

| 内容 | 性质 | 处理 |
|---|---|---|
| 当时的条数、清单、命令、截图 | HISTORICAL 快照 | 保留原值，不作当前门槛 |
| 当时写下的、至今未被替代的行为契约（错误码、边界条件、释放语义等） | **仍然有效** | 继续遵守；被新规格替代时才失效，并注明替代者 |
| 当时的一次性交付条件（如「本次只许改某目录」） | HISTORICAL，范围限定 | 只对该次任务有效，不得套用到别的任务 |

## 1 实施流程（ACTIVE）

开工时核对授权、任务允许路径、上游验收和相关 ADR。检索[模块索引](../04-modules/MODULE_INDEX.md)并核对 Godot 原生能力。明确契约及错误路径，再实现一条从正常入口可执行的切片。业务请求提供可判断的成功或失败。配置、模板及公开接口随代码更新。按[测试规范](TESTING_STANDARD.md)保留命令及日志证据。

本文件管理工作流程。详见 [GDScript](CODING_STANDARD.md)、[模块交付](MODULE_STANDARD.md)、[版本](VERSIONING_STANDARD.md)与 [Agent 协作](AI_AGENT_PROTOCOL.md)。

## 2 Git 工作流（ACTIVE）

**当前形态：单人 + 自动队列。** `main` 是干线。实现者（Codex / DSH）不 `commit`、不建分支、不 `push`；调度侧在门禁通过后提交，提交采用 `type(scope): subject`，批次保持可理解与可回滚。需要撤销时用 `git revert`，不改写已推送历史。

**计划形态（PLANNED，未启用）：** 多人并行时一任务一短分支（`feature/<task>-<scope>`…）、保护 `main`、按路径分配独立 worktree、集成人合并。**不得把计划形态当作现状描述。**

## 3 代码审查与合并（ACTIVE）

- **架构轴**：依赖方向、原生能力重用、所有权、安全关闭、公共面与新抽象成本。已接受 ADR 与破坏性契约变更要求项目负责人批准。
- **行为轴**：沿入口跑正常路径和失败路径，检查配置边界、释放、重试和旧契约。用测试证据判断问题是否解决。标注阻断问题、其依据、所属任务和复现方式。
- **角色分离**：同一 Feature 的实现与验收不得由同一执行者承担。作者处理阻断项并重新验证；复核者独立重跑门禁并核对差异、文档与兼容影响。流程级角色分离**不等于**身份认证，界限见 §12。

## 4 分层与依赖方向（ACTIVE）

| 层 | 路径 | 允许依赖 |
|---|---|---|
| 核心机制 | `addons/gmgf/core/**` | 仅 `core` |
| 服务 | `addons/gmgf/core/service/**` | 仅 `core`（另受引擎耦合禁令约束） |
| 玩法 | `addons/gmgf/gameplay/**` | `core`、`gameplay` |
| 扩展包 | `addons/gmgf/kits/**` | `core`、`gameplay`、`kits` |
| 编辑器工具 | `addons/gmgf/editor/**` | `core`、`editor` |
| 宿主与样例 | `examples/**` | 以上全部 |
| 测试与工具 | `tests/**`、`tools/**` | 以上全部 |

- 任何 `addons/**` 不得依赖 `examples/**` 或 `tests/**`。路径字符串形态由 `compat` 断言；类型、`extends`、资源引用形态由依赖扫描覆盖（PLANNED：F061）。
- 引擎耦合禁令：`core/service/**` 禁 `get_tree`、`AudioServer`、`Input.`、`ResourceLoader`、`SceneTree`、`res://`。
- **依赖方向**（谁能引用谁）、**实例构造权限**（服务之间不得直接 `new()` 对方，通过注入或事件协作）与**数据所有权**（§5）是三条独立规则，不得互相替代。

## 5 数据所有权（ACTIVE）

- 每项可变业务状态有唯一权威来源，权威按**实体 + 状态 + 组件实例**界定，不按全仓字段名界定。
- 派生值可从权威数据重算，不得各自缓存后再各自更新。最大生命这类派生计算与当前生命这类状态转换分别验证，不混为一个推导式。
- UI 缓存、事件快照、存档快照是展示或传输的副本，**不是第二份业务权威**。
- 一致性以正式业务提交边界为准，不要求所有异步消费者在同一帧更新。
- 证明方式需三条同时具备：唯一写入者（实体范围内）、可重算（独立重算 == 运行时值）、组合场景（多组件协作后消费者看到一致值）。反向场景（注入影子权威、重复应用修改器、错误同步）必须能被检测到。

## 6 通信与事务（ACTIVE）

- 查询与请求走有类型的公开接口，返回可判断的成功/失败；关键业务不得静默忽略失败。
- 事件表达已经发生的事实；请求用方法调用或命令对象表达。
- 共享事件总线在派发期间拒绝重入（当前返回 `ERR_BUSY`）。拒绝必须**可观测**（调用方拿到错误，且有可断言的计数或诊断）。不得依赖未验证的事件顺序完成关键事务。
- 多组件操作明确四段：验证 → 提交 → 通知 → 失败处理。不得在观察者已读取中间状态后盲目回滚。

## 7 生命周期（ACTIVE）

每个运行时对象有明确所有者；借用共享服务的组件不得自行关闭它。订阅、定时器、命令与临时资源在所有者生命周期内释放，释放后不得再持引用。关闭操作处理失败结果，不得吞掉。

## 8 时间与随机（ACTIVE）

- 规范限定于**模拟作用域**：同一模拟作用域、同一时间域内有一个明确的权威时间来源；不同世界、战斗实例、秘境、回放环境可以拥有独立时钟。
- 三个时间域：真实时间、游戏时间、回合/逻辑时间。同一域同源，**跨域不得混算**；转换点必须显式。
- 玩法层读时间必须通过可注入的时钟；`Time.get_ticks_*` / `OS.get_ticks_*` 只允许出现在适配层（`core/service/time`、`core/diagnostics`、`editor`、`examples`）。
- 周期任务写明错过周期时的策略（补跑 / 丢弃 / 累积）。需要确定性的逻辑使用可播种、可快照、可重放的随机流。

## 9 存档（ACTIVE）

在一致的提交边界收集快照，不在两个提交之间取。只存稳定 ID 与可恢复数据，不存运行时实例 ID、`Callable`、临时句柄。恢复按依赖顺序执行；派生属性恢复后重算，不得重复应用。

## 10 配置分层（ACTIVE）

| 层 | 例子 | 生效时机 |
|---|---|---|
| 模块开关 | 某模块是否装配 | 装配时 |
| 能力开关 | 某能力是否提供 | 启动时 |
| 策略 | 排序、选择、排序算法 | 构造时 |
| 数据 | 数值表、定义 | 加载 / 热重载时 |

每项配置写明生效时机。**不得把运行时布尔开关解释为模块热插拔能力。**

## 11 API 变更分级（ACTIVE）

| 类型 | 定义 | 流程 |
|---|---|---|
| 兼容性新增 | 新增方法、字段、信号、模块；既有签名与语义不变 | Feature 授权范围内自动执行，不逐次审批；交付须含「旧调用方式仍可用」的断言 |
| 行为修正 | 修复缺陷导致输出变化 | 写明影响面与旧行为差异，接受独立审查 |
| 破坏性变更 | 删改签名、改事件或存档字段语义、改稳定 ID / 路径 / 默认值 | 项目负责人批准 + ADR + 迁移说明，不得混在普通 Feature 里 |

## 12 保护文件与治理机制

### 12.1 保护范围的原则（ACTIVE）

三类保护方式，各有不同强度：

| 类别 | 含义 | 改动方式 |
|---|---|---|
| `STATIC_PROTECTED` | 门禁、测试宿主、状态机、调度器、CI、章程、AGENTS、工程与测试规范、任务规格与验收记录 | 仅专项治理授权，改后重建清单并形成新的治理提交 |
| `TASK_FROZEN` | 单条 Feature 的规格与允许路径 | 任务 `start` 时冻结（`spec_digest` + `base_commit`），执行期间不可改 |
| `CONTROLLED_MUTABLE` | `docs/evidence/**`、`feature-list.json`、`feature-baseline.json`、`PROJECT_STATUS.md` | 只允许规定的状态转换与事务写入，不设永久静态哈希 |

**具体清单以机器清单为权威**：`tools/governance/guard_manifest.json`（G-001A 起）。本文件只写原则与授权规则，不再复制完整文件列表——复制会立刻产生第二份真相。

原则（不随清单变动）：

- 普通 Feature 不得修改保护范围内的文件；需要时停下申请专项授权。
- 任务规格在冻结后修改，视为更换授权，须重新冻结并留痕。
- `gitignore` 不等于授权：被忽略的路径也必须显式列入允许清单。
- 清单自身、封印文件、检查器都是治理对象；改动它们属治理提交，不做「顺手修一下」。

### 12.2 治理机制（G-001A/B/C，ACTIVE）

实现在 `tools/governance/` 与 `tools/feature_status.py`，状态以 `docs/governance/G-001/STATUS.md` 为准：

- **保护与范围（A）**：`check_guard.py` 的 `verify / scope / status / freeze / baseline / seal / history`；清单覆盖保护文件与目录、`tests/run.gd` 协议段与注册完整性；`start` 冻结任务授权（`base_commit` / `allowed_paths` / `spec_digest`）。
- **状态机与事务（B）**：`accept` 必须已有 `await`、独立审查记录与本次独立运行的证据；门槛数字只从 `policy.json` 读；验收是带 `tx_id` 的事务，有未完成 intent 时整个队列暂停，`recover --resume/--rollback` 幂等。
- **证据（C）**：`gate_evidence.py produce` 跑现有 `bash tools/gate.sh`，记录运行前后的内容指纹、三段退出码、SUMMARY 原文与 guard 结论，原始日志归档；`compare` 比对本地与 CI 的内容/策略/检查器/引擎/命令/结果。

流程不变：实现者只交付候选变更与报告，`await`、独立门禁、`accept` 与正式提交都在调度侧。

限制必须如实记录：

- 若 `guard_manifest.json` 与 `check_guard.py` 与被保护文件处于同一可写信任范围，**不能证明真正的安全隔离**；可信快照的来源、保存位置与验证者必须在 ADR 中写明。
- `implemented_by != accepted_by` 只证明记录中的角色不同，**不代表身份认证**。
- 当前环境若无操作系统级权限隔离，**不得宣称已实现不可绕过的安全边界**。
- 治理机制修改自身也需要授权，不得由普通 Feature 顺带完成。
- 信任根不是 `origin/main`（那只是本地远端跟踪引用），而是**明确批准的 `trusted_governance_commit`**：清单与封印提交到该提交后，CI 与独立审查者用它比对候选代码。
- 本机制提供流程级完整性与可追溯性，**不提供系统级隔离**；不启用沙箱、不降低 Codex / DSH 默认工具权限。

## 13 提案与未落地架构（PROPOSED）

以下名称只存在于讨论中，仓库内**没有实现**，不构成任何约束，也不得作为验收依据：组合层（Composition Layer）、SaveCoordinator、CharacterRuntime 等。

提案转正路径：写 ADR → 项目负责人批准 → 实施 → 独立验收 → 在本文改标 ACTIVE。未走完这条路径的一律保持 PROPOSED。

## 附录 文档地图

| 文件 | 管什么 |
|---|---|
| `AGENTS.md` | 入口、权限、红线、交付（不含架构条文） |
| 本文件 | 工程规则唯一权威 |
| [TESTING_STANDARD](TESTING_STANDARD.md) | 测试层次、命令、证据 |
| [MODULE_STANDARD](MODULE_STANDARD.md) | 模块公共面与交付物 |
| [CODING_STANDARD](CODING_STANDARD.md) | GDScript 风格 |
| [VERSIONING_STANDARD](VERSIONING_STANDARD.md) | 版本与兼容承诺 |
| [AI_AGENT_PROTOCOL](AI_AGENT_PROTOCOL.md) | 角色、并行、交接 |
| `docs/00-project/PROJECT_CONSTITUTION.md` | 使命与原则（最高来源） |
| `docs/05-adr/**` | 重大取舍记录 |
| `docs/features/F0*.json` | 单条 Feature 的允许路径与验收标准（HISTORICAL 于关闭后） |
