# 规则权威来源表与冲突报告

盘点日期 2026-12-05。范围：`AGENTS.md`、`docs/00-project/PROJECT_CONSTITUTION.md`、`docs/02-standards/**`、`docs/PHASE*-CONTRACT.md`、`tools/run_features.sh`、`tools/gate.sh`、`tools/feature_status.py`、`docs/features/F0*.{json}` 与 `F0*-SPEC.md`。

本文件只做盘点与判定，不修改任何规则。改法见 `02-AGENTS-DRAFT.md`、`03-ENGINEERING-STANDARD-EXTENSION.md`。

---

## 一、八个载体实际在管什么

| 载体 | 行数 | 它实际管的事 | 性质 |
|---|---|---|---|
| `AGENTS.md` | 18 | 入场读什么、哪些改动要授权、交付要记录什么 | **入口与权限**（指路型） |
| `docs/00-project/PROJECT_CONSTITUTION.md` | 18 | 使命与成功标准、6 条工程原则、谁批准什么 | **永久原则** |
| `docs/02-standards/ENGINEERING_STANDARD.md` | 17 | 实施流程、Git 工作流、代码审查与合并，并指路到 6 份子规范 | **工程规则唯一权威** |
| `docs/02-standards/TESTING_STANDARD.md` | 27 | 测试层次、执行命令、证据要求、兼容与性能 | **测试唯一权威** |
| `docs/02-standards/AI_AGENT_PROTOCOL.md` | 13 | 角色、并行与交接、完成报告指向 `AGENTS.md` | **Agent 协作** |
| `docs/PHASE8-CONTRACT.md` | 40 | 8 条「不能破的」+ 8 个服务的最小接口形状 | **历史阶段快照**（Phase 8 收敛时冻结） |
| `tools/run_features.sh` | 132 | 真正派活给 codex 的 prompt：禁 commit、+20、compat 绿、五项 SUMMARY | **当前执行策略**（机器可执行） |
| `tools/gate.sh` / `tools/feature_status.py` | 52 / 206 | 门禁命令与状态机：`start/await/accept/reject/audit`，`accept` 才写 baseline | **当前执行机制** |
| `docs/features/F0*-SPEC.md` + `F0*.json` | 每条 60–110 | 单条 Feature 的允许路径、验收标准、专项禁令 | **一次性约束**（随 Feature 关闭失效） |

关键判断：**「永久原则」「当前策略」「历史快照」三层混在同一个层级上被引用**，读者（人或 agent）无法区分哪条还有效。这是多份真相的根源，不是措辞问题。

---

## 二、冲突与重复清单（12 条，均带位置）

### C1 完成定义有三个版本，且没有一个写全（严重）

| 位置 | 原文要点 |
|---|---|
| `AGENTS.md:18` | 交付 = 记录命令/环境/结果/未执行项 + 更新契约与状态页 + 交接七项 |
| `AI_AGENT_PROTOCOL.md` 「完成报告」 | 按 `AGENTS.md` 更新 `PROJECT_STATUS.md`，报告清点改动、接口变化、证据、兼容影响 |
| `tools/run_features.sh:64-66` | 必须 `all fail=0` 且 pass 比基线多 ≥20、`compat fail=0` |
| `tools/feature_status.py:cmd_await/cmd_accept` | 实现完只能 `await`，`done` 必须由外部复核后 `accept` |

四段合起来才是真的完成定义，但没有任何单一文件写出这四段。**读 `AGENTS.md` 的人会以为交报告即完成。** GPT 草案 §12 若加进来，会变成第五个版本。

### C2 绝对条数与相对门槛并存

- `PHASE8-CONTRACT.md:7`：「`--suite=all` 的 **1901** 条一条不许少」
- `docs/04-modules/SERVICE_CORE_SPEC.md:50`：贴 `pass=1901`
- `F050-SPEC.md:134`：`all ≥ 3653`；`F059-SPEC.md:81`：基线 4037；`F060-SPEC.md:60`：≥ 4111 + 20
- 现行门槛（`run_features.sh`）：`base + 20`，`base` 由 `docs/evidence/feature-baseline.json` 提供

绝对数字散落 5 处，每推一条 Feature 就过期一批。**只有 `feature-baseline.json` + `run_features.sh` 是活的**，其余是历史快照。

### C3 保护文件清单三处不同，且有一处指向另一个脚本

| 位置 | 清单 |
|---|---|
| `PHASE8-CONTRACT.md:9` | `tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 协议段 |
| `run_features.sh` prompt | 「守门文件不许改」但**不列清单** |
| `AGENTS.md` | **完全没有**这回事 |

而且 `tools/run_phase1_gate.sh` 仍在（Phase 1 遗留），当前门禁是 `tools/gate.sh`——**清单指向的脚本已经不是现行入口**。

### C4 提交权三种说法

- `AGENTS.md:6`：「实现授权及后续 Git 操作由项目负责人另行给出」
- `ENGINEERING_STANDARD.md`「Git 工作流」：一任务一短分支、保护 `main`、`feature/<task>-<scope>`
- 实际：**干线直推 `main`，codex 禁 commit，由 `run_features.sh` 在门禁通过后提交**

### C5 分支 + 代码审查流程 vs 单人自动队列

`ENGINEERING_STANDARD.md`「代码审查与合并」要求集成人核对差异、合并后冒烟、失败回退。实际没有 PR、没有第二个账号，`main` 直接推进，复核由 Hermes 在本地跑。**规则描述的是一个不存在的组织形态。**

### C6 测试命令已跑不通（会让 agent 直接踩空）

`TESTING_STANDARD.md`「执行和证据」给的是：

```powershell
& $gmgfGodot --headless --path . --script res://tests/run.gd -- --suite=all
```

实际可用的是 `-s res://tests/run.gd -- --suite=<name>`，且套件名是 `compat` 不是 `compatibility`，入口还有 `--import` 这一步。照抄规范会得到一条报错命令。

### C7 分层规则漏了 editor 层

- 宪法第 2 条：框架在内侧、项目在外侧
- `PHASE8-CONTRACT.md` 第 4/8 条：只约束 `core/service/**`
- 实际存在第五层 `addons/gmgf/editor/**`（F053–F060），依赖 `core` 的 config/dependency/schema，反向禁止——**没有任何一条规则覆盖它**

### C8「断言只准加不准减」没有仓内权威文本

只在 `run_features.sh` 的 prompt 和技能里。`AGENTS.md:18` 只有「禁止通过删改断言…使任务通过」，没有可判定标准（净增 ≥20、期望值不许改）。prompt 一改，规则就消失了。

### C9 数据权威只有原则，没有判定方法

宪法第 3 条「所有可修改状态拥有明确写入者与作用域」是原则级。`PHASE8` 第 6 条只管服务释放。**没有任何文件说明「怎样才算证明了唯一写入者」**——当前 health 的「先提交再通知」只能证明通知顺序（这一点你的判断是对的，见 `04-F061-DESIGN.md` F063）。

### C10 事件总线重入：规则有，跨模块用例没有

`TESTING_STANDARD.md` 集成层写了「订阅释放及重入」。实际实现是**拒绝重入**（`ERR_BUSY`），断言在 `tests/unit/events/events_suite.gd:69-85`（单总线、同模块）。**没有跨模块场景**，也没有「被拒事件是否可观测」的口径。

### C11 时间源：已有约束，但只覆盖服务

`PHASE8-CONTRACT.md` 第 5 条（D37）要求 `time` 可注入时钟，已进断言。实测全仓只有两处读真实时钟：`core/service/time/time_service.gd:53`、`core/diagnostics/inspector_model.gd:17`（后者本身是注入点）。**玩法层目前没有读时钟的代码，规则要防的是将来。**

### C12 `AGENTS.md` 与状态页都已过期

- `AGENTS.md:6`：「当前 Phase 0 任务单…的离线、只写文档、禁止提交和独立仓约束**适用于本次交付**」——Phase 0 早完成，现在是 v0.4.1、60 条 Feature。
- `docs/PROJECT_STATUS.md` 开头：`截至 2026-12-04：49 条 Feature 全部交付…all 3633/0`——与最新节「F060 待复核 / 4149」矛盾。

### 重复但可接受的（不必合并）

- 「破坏性变更需批准」出现在宪法 6、`VERSIONING_STANDARD.md`、`ENGINEERING_STANDARD.md` 审查段三处——**这是同一规则在不同视角的入口，应保留但统一指向宪法**。
- 每条 `F0*-SPEC.md` 重述「零第三方依赖 / 不联网 / 不 commit」——**一次性约束，随 Feature 关闭失效，允许重复**，但不能反哺成通用规则。

---

## 三、规则权威来源矩阵

原则：**一条规则只能有一个写正文的地方，其他位置只能指路（给路径 + 节名），不得复制正文。**

| # | 规则 | 唯一权威 | 其他位置现状 → 应改为 | 性质 | 可机检 |
|---|---|---|---|---|---|
| 1 | 使命与成功标准（两个消费者才算复用） | 宪法「使命与成功标准」 | — | 永久 | 否 |
| 2 | 依赖方向（框架内 / 项目外） | 宪法「工程原则 2」 | 草案 §2、`MODULE_STANDARD` → 指路 | 永久 | **F061** |
| 3 | 分层清单（core / service / gameplay / kits / editor / examples） | `ENGINEERING_STANDARD` 新节 | 现在无人写 → 新建 | 永久 | **F061** |
| 4 | 状态有唯一写入者 | 宪法「工程原则 3」 | 草案 §3 → 指路 | 永久 | **F063** |
| 5 | 事件 = 已发生的事实；请求返回可判结果 | 宪法「工程原则 3」 | 草案 §4、`ENGINEERING_STANDARD` → 细化一次 | 永久 | 部分 |
| 6 | 重入拒绝策略与可观测 | `ENGINEERING_STANDARD` 新节 | 现在只在实现里 → 上收 | 永久 | **F062** |
| 7 | 提交边界：验证 / 提交 / 通知 / 失败处理 | `ENGINEERING_STANDARD` 新节 | 草案 §5 → 指路 | 永久 | 部分 |
| 8 | 生命周期：所有者、借用不关闭、清理 | `ENGINEERING_STANDARD` 新节 | 草案 §6 → 指路 | 永久 | 部分 |
| 9 | 时间域与可注入 | `ENGINEERING_STANDARD` 新节 | `PHASE8` 第 5 条是历史快照 → 指路 | 永久 | **F061/F064** |
| 10 | 随机可播种 / 快照 / 重放 | 同上 | `PHASE8` 第 5 条 | 永久 | 已有 |
| 11 | 存档：提交边界、稳定 ID、恢复顺序、派生不重复应用 | `ENGINEERING_STANDARD` 新节 | 草案 §8 → 指路 | 永久 | 部分 |
| 12 | 配置四层（模块/能力/策略/数据）与生效时机 | `ENGINEERING_STANDARD` 新节 | 草案 §9 → 指路 | 永久 | 部分 |
| 13 | 兼容性新增 vs 破坏性变更的分级 | `ENGINEERING_STANDARD` 新节 + 宪法 6 指路 | 草案 §11 → 指路 | 永久 | 否（审查项） |
| 14 | 引擎版本锁定 | `VERSIONING_STANDARD` + `gate.sh` | README 状态块引用 | 当前策略 | CI 跑 |
| 15 | 测试层次与证据要求 | `TESTING_STANDARD` | 草案 §10 → 指路 | 永久 | 部分 |
| 16 | **门禁数值：`all ≥ base+20`、`compat` 必须绿** | `run_features.sh` + `feature-baseline.json` | 各 SPEC 写死数字 → 改指路 | **当前策略（可替换）** | 是 |
| 17 | **完成定义：`await` → 独立 `accept` 才算 done** | `feature_status.py` + `feature-list.json` | `AGENTS.md` / `AI_AGENT_PROTOCOL` 描述不符 → 改写 | **当前策略** | 是 |
| 18 | 实现者禁 commit / push / 建分支 | `run_features.sh` prompt | `AGENTS.md` 未写 → 补一条红线 | 当前策略 | 否 |
| 19 | 断言只加不减、期望值不许改 | `run_features.sh`（现值只有净增≥20） | `AGENTS.md` 措辞模糊 → 给可判定标准 | 当前策略 | 部分（可扫） |
| 20 | 保护文件清单 | `ENGINEERING_STANDARD` 新节 + `tools/guard_manifest.json`（G-001） | `PHASE8:9` 过期 → 指向新清单 | 当前策略 | **G-001** |
| 21 | 引擎耦合禁令（`get_tree`/`AudioServer`/`res://`…） | `PHASE8:11`（历史） → 迁到 `ENGINEERING_STANDARD` 分层节 | 现在只靠历史文件 | 永久 | 已有断言 |
| 22 | 服务只是机制、不含玩法数值 | `PHASE8:13`（历史） | 同上 | 永久 | 已有断言 |
| 23 | 引擎与平台矩阵 | `TESTING_STANDARD` | — | 永久 | CI |

---

## 四、给修订的三条硬约束

1. **`feature-baseline.json` 是唯一活数字**。任何文档（含 SPEC、README、CONTRACT）不得再写「必须 ≥ 具体数字」，只能写「≥ baseline + 20」并指路到 `run_features.sh`。历史快照区可以保留旧数字，但必须标注「历史快照，不代表当前门槛」。
2. **完成定义只允许存在一处**：`feature_status.py` 的状态机 + `run_features.sh` 的门禁数值。文档只能描述这两者的行为，不能给出第三套（这正是草案 §12 必须被删掉的原因）。
3. **`AGENTS.md` 不写架构条文**。它只保留：资料入口、授权边界、五条执行红线、交付记录要求。架构条文进 `ENGINEERING_STANDARD.md`；可机检的进断言。
