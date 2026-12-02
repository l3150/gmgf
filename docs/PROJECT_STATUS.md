# GMGF 项目状态

## 当前状态

更新日期为 2026-12-02。**Phase 2 四个任务包均通过门禁**。P2-04 的 `integration2` 独立通过 42 条，`all` 从 564 增至 607，独立 `compat` 通过 10 条，失败数均为 0。引擎锁定 Godot 4.5.stable.official.876b29033。 [Phase 2 门禁证据](evidence/PHASE2.md)

Phase 0 已校验 35 份交付文档、92 处相对链接（含 3 个章节锚点）、任务／验收／决策编号和逐文件 diff 空白。两份输入的 SHA-256 与任务开始时一致。Git 暂存区为空，文档作为未跟踪文件留在工作区。逐文件查看补丁可用 `git diff --no-index -- /dev/null <文件>`。

## 任务进度

| 任务 | 状态 | 行动或证据入口 |
|---|---|---|
| Phase 0 文档交付 | 待评审 | [架构审查](01-architecture/ARCHITECTURE_REVIEW.md)、[文档验收](03-development/ACCEPTANCE_CRITERIA.md) |
| P1-01 | 已验收 | 导入和启动通过，`probe` 24 项通过，`failcheck` 按预期退出 1。见[验收报告](03-development/P1-01-REPORT.md) |
| P1-02 | 已验收 | 导入通过，`assembly` 107 项、`all` 131 项通过。见[验收报告](modules/P1-02-REPORT.md) |
| P1-03 | 已验收 | 导入通过，`lifecycle` 86 项、`all` 217 项通过。见[验收报告](modules/P1-03-REPORT.md) |
| P1-04 | 已验收 | 导入通过，`events` 55 项、`all` 272 项通过。见[验收报告](modules/P1-04-REPORT.md) |
| P1-05 | 已验收 | 导入通过，`demo` 48 项、`all` 320 项通过，图形窗口点击已核对。见[验收报告](modules/P1-05-REPORT.md) |
| P1-06 | 已验收 | `280b21c` 记录 Phase 1 收口，`compat` 10 项通过，`all` 330 项通过。历史失败见 [Phase 1 证据](evidence/PHASE1.md)。 |
| P1-06F | 已验收 | `280b21c` 将宿主事件名移出核心，P2-01 开工前复跑 `all` 330 项通过。 |
| P2-01 | 已验收 | 新增 `GmgfResult` 和 `GmgfSchema`，`schema` 52 项、`all` 382 项、`compat` 10 项通过。见 [门禁报告](modules/P2-01-REPORT.md)。 |
| P2-02 | 已验收 | 新增 `GmgfDataLoader` 和 `GmgfDataRegistry`，`data` 64 项、`all` 446 项、`compat` 10 项通过。见 [门禁报告](modules/P2-02-REPORT.md)。 |
| P2-03 | 已验收 | 新增 `GmgfSaveManager`，`save` 118 项、`all` 564 项、`compat` 10 项通过。见 [门禁报告](modules/P2-03-REPORT.md)。 |
| P2-04 | 已验收 | Demo 验证真实 JSON 驱动计分、存档及跨实例还原，四条门禁均退出 0。见 [门禁证据](evidence/PHASE2.md)。 |

实施包状态使用未开始、进行中、已验收、已放弃。额外的待评审用于阶段门。受阻时保留包状态并记录原因和解除条件。通过命令、实际可观察输出或人工验收记录证明状态变化。

## 接力说明

下一入口是项目负责人复核 P2-04 和 Phase 2 阶段门禁。本轮无遗留实现项。记录覆盖 Windows 无头场景与真实存档，图形窗口交互和导出包未复测。 [A08–A11 验收入口](03-development/ACCEPTANCE_CRITERIA.md#phase-2-验收清单)

## 变更记录

| 日期 | 变化 | 下一步 |
|---|---|---|
| 2026-12-02 | Phase 0 建立项目治理、架构设计与审查、工程规范、模块索引、任务包和 ADR | 项目负责人评审并决定是否启动 Phase 1 |
| 2026-12-02 | P1-01 建立 Godot 工程、占位主场景和无头门禁，通过 24 项引擎探针及故意失败验证 | 按任务单接续 P1-02 |
| 2026-12-02 | P1-02 交付显式清单、启用覆盖、依赖图排序和诊断，通过独立及聚合门禁 | 按任务单接续 P1-03 |
| 2026-12-02 | P1-03 交付模块宿主与服务登记，验证原子发布、失败回滚和重新启动 | 按任务单接续 P1-04 |
| 2026-12-02 | P1-04 交付同步 EventBus，验证提交后通知、作用域开关、重入拒绝、订阅者错误隔离与有界 trace | 按任务单接续 P1-05 |
| 2026-12-02 | P1-05 交付计分 Demo 与 FeatureConfig，通过独立、聚合和图形窗口验收 | 项目负责人独立复核 P1-05 门禁 |
| 2026-12-02 | P1-06 交付临时宿主、严格路径扫描与离线阶段门禁。现有 Demo 事件名命中扫描 | 项目负责人决定事件归属和兼容处理 |
| 2026-12-02 | P1-06F 完成宿主事件归属修正，Phase 1 收口 | 按任务单接续 P2-01 |
| 2026-12-02 | P2-01 交付结果类型和声明式 Schema，独立及聚合门禁通过 | 等待派发 P2-02 |
| 2026-12-02 | P2-02 交付一次解析缓存、可定位诊断和批量定义索引，独立及聚合门禁通过 | 等待派发 P2-03 |
| 2026-12-02 | P2-03 交付存档校验、覆盖备份、未知模块保留及迁移协调，独立及聚合门禁通过 | 等待派发 P2-04 |
| 2026-12-02 | P2-04 交付数据驱动计分、存读档和端到端断言，独立及聚合门禁通过 | 项目负责人复核 Phase 2 |


## Phase 2（已授权开工 2026-12-02）

范围（D09–D14）：Schema 校验 + 结果类型、DataLoader/DataRegistry、SaveManager（备份/校验和/迁移协调/未知模块保留）、数据驱动 Demo 端到端。四包顺序派发，脚本 `tools/run_phase2.sh`，账本 `docs/evidence/PHASE2-LEDGER.md`。不做通用 FSM（D14）。

硬约束：Phase 1 的 330 条断言不缩水、`compat` 保持绿、addon 不许出现宿主引用。


## Phase 3（已授权开工 2026-12-02）

范围（D15–D18）：普通 FSM（状态基类、六字段转换表、请求入队与统一消化、当前状态只读、异步 token 失效）、与模块/数据/存档集成。三包顺序派发，脚本 `tools/run_phase3.sh`，账本 `docs/evidence/PHASE3-LEDGER.md`。不做 HFSM/Parallel/Stack/Animation（D15）。

硬约束：Phase 1+2 的 607 条断言不缩水、`compat` 保持绿、addon 无宿主与业务状态名。
