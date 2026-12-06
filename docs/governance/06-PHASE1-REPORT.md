# 阶段一执行报告（2026-12-06）

> 依据：本轮第二轮审查意见 §一、§二。只改文档，未改任何代码、未启动 F061–F064、未改动门禁数值。
> 上一轮分析基线提交：`5804b6c`。本轮提交：见 `git log -1`。

## 一、实际改动

```
22 files changed, 707 insertions(+), 29 deletions(-)
```

| 文件 | 变化 | 内容 |
|---|---|---|
| `AGENTS.md` | 18 → 50 行（重写） | 删 Phase 0 过期约束；恢复章程入口并置于第一位；权限改为三条件并列；新增 6 条红线；门禁数值指向执行策略，不在此维护 |
| `docs/02-standards/ENGINEERING_STANDARD.md` | 17 → 147 行（3 节 → 13 节 + 附录） | 加状态标注表；Git 工作流拆「当前形态 / 计划形态(PLANNED)」；新增 §4 分层依赖、§5 数据所有权、§6 通信与事务、§7 生命周期、§8 时间与随机、§9 存档、§10 配置分层、§11 API 三级、§12 保护文件与治理机制、§13 提案与未落地架构 |
| `docs/02-standards/TESTING_STANDARD.md` | 27 → 30 行 | 命令修正为实测可用形态（`--import`、`-s`、`suite=compat`）；套件名以 `tests/run.gd` 注册表为准；补 `bash tools/gate.sh` 一键门禁 |
| `docs/02-standards/AI_AGENT_PROTOCOL.md` | 13 → 15 行 | 删「多个角色可由同一 Agent 分阶段承担」；完成报告改指向 `feature_status.py` 状态机与测试证据 |
| `docs/PROJECT_STATUS.md` | +3/−1 | 顶部旧汇总标注 HISTORICAL，数字原样保留 |
| `docs/PHASE1..8-CONTRACT.md` | 各 +6 行 | 全部加 HISTORICAL 横幅（不改任何原始数值） |
| `TASK-P0.md` | +6 行 | 标注「只适用于 Phase 0 当次交付，不得套用当前任务」 |
| `docs/00-project/PROJECT_CONSTITUTION.md` | 1 行 | 「Phase 0 的批准…」→「阶段开工与授权的批准…」（规则不变，去 Phase 0 专属措辞） |
| `docs/05-adr/ADR-0005-gate-integrity.md` | 新增 51 行 | 门禁完整性决策、三层区分、信任根与限制 |
| `docs/05-adr/README.md` | +1 行 | 索引加 ADR-0005 |
| `docs/governance/G-001/README.md` | 新增 58 行 | G-001 A/B/C 边界、顺序、自身验收标准 |
| `docs/governance/G-001/G-001A-SPEC.md` | 新增 107 行 | 保护清单、manifest schema、9 项检查、A 组 5 条反向测试 |
| `docs/governance/G-001/G-001B-SPEC.md` | 新增 113 行 | 状态迁移图、11 项 accept 校验、baseline 结构、中断恢复、B 组 5 条 |
| `docs/governance/G-001/G-001C-SPEC.md` | 新增 119 行 | 候选快照、证据 schema、失效规则、CI 一致、三层区分、C 组 4 条 |
| `docs/governance/README.md` | +8 行 | 补第二轮交付导航 |

## 二、逐条对应你的十点（AGENTS.md）

| # | 你的要求 | 落点 |
|---|---|---|
| 1 | 删除 Phase 0 过期约束 | 旧第 6 行整句删除；`TASK-P0.md` 另加 HISTORICAL 横幅，防止别处再被套用 |
| 2 | 恢复章程明确入口 | 入场顺序第 1 条，并写明「约束的最高来源」 |
| 3 | 保留指路型 | 全文无架构条文；规则正文只在 ENGINEERING_STANDARD，AGENTS 只给路径 |
| 4 | 删「清单以外都可改」 | 改为**三条件同时满足**（授权范围 + 不在未授权保护范围 + 不违反章程与正式规范） |
| 5 | 不得削弱断言获得通过 | 红线 4，并写明「不许改既有期望值」 |
| 6 | 规格变更导致的语义修正允许 | 红线 4 后半：须给依据（规格条款 + 差异说明）并接受独立审查 |
| 7 | 门禁通过 ≠ 验收完成 | 红线 2 加粗原文 |
| 8 | 保留 await / 独立复核 / accept / 调度侧提交 | 红线 1、2 明写；§3 角色分离写明同一 Feature 实现与验收不同人 |
| 9 | 门禁数值以正式策略为准 | 红线 3，指明 `run_features.sh` + `feature-baseline.json`，其他文档不独立维护 |
| 10 | 冲突不得选宽松方 | 红线 6：停下、记录两处位置、交项目负责人 |

## 三、门禁实测（本轮真实输出）

```
4.5.stable.official.876b29033
[import] exit=0
[all] exit=0 SUMMARY suite=all pass=4149 fail=0 skip=0
[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0
GATE OK
```

与改动前一致：**4149/0、10/0**。文档改动没有让任何断言变红，也没有降低门槛。

## 四、ENGINEERING_STANDARD 的扩展口径（修正上一轮方案）

上一轮我写「3 节 → 9 节」，实际落地是 **13 节 + 附录**，原因：把你的清单（通信、数据所有权、生命周期、事务、时间、随机、存档、配置、API 兼容）逐项独立成节，不合并成「数据与生命周期」这类复合标题，否则一条规则仍会落在两处需要解释的位置。差异在此更正，以本文为准。

状态标注用法：

- **ACTIVE**：分层依赖、数据所有权、通信与事务、生命周期、时间与随机、存档、配置、API 三级、保护文件清单
- **PLANNED**：Git 工作流的多分支形态；§12.2 的 G-001 治理机制
- **PROPOSED**：组合层（Composition Layer）、SaveCoordinator、CharacterRuntime——已核实仓内**零提及**（`grep` 无命中），只作为讨论名保留，明确写「不构成约束、不作验收依据」
- **HISTORICAL**：`PHASE1–8-CONTRACT`、各已关闭 `F0xx-SPEC`

## 五、没做的事（明确说明）

1. 未改任何 `.gd` / `.py` / `.sh`；未改 `docs/evidence/feature-baseline.json`。
2. 未启动 F061–F064，未创建 F061 JSON/SPEC。
3. 未实现 G-001 任何代码——按你的要求，先交文件清单/状态迁移/兼容影响/ADR/验收测试/失败恢复，等批准。
4. 未修改历史证据里的任何数值（`PROJECT_STATUS` 顶部、八份 CONTRACT 的条数均原样）。
5. 未推远端（等你确认后一起推）。

## 六、遗留与下一步

- **待你批准**：G-001A/B/C 三份 spec 与 ADR-0005 的方向、文件清单、反向测试覆盖是否足够。
- **批准后**：按 A → B → C 顺序实施，每步独立验收；全部反向测试（11 条）必须能在旧实现上复现失败。
- **已知缺口仍在**：保护文件机器校验为零（G-001A 解决前半）、`accept` 可绕过 `await`（G-001B 解决）、证据不绑定代码（G-001C 解决）。这三条在 G-001 落地前**依然成立**，不得据本文件认为已修复。
