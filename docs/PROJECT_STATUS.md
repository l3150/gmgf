# GMGF 项目状态

## 当前状态

更新日期为 2026-12-02。**Phase 1 收口受阻**。P1-01 至 P1-05 已验收，历史门禁见 [PHASE1-LEDGER](evidence/PHASE1-LEDGER.md)。P1-06 的独立宿主已完成导入、计分与释放，addon 的 `demo.` 禁用片段扫描失败。引擎锁定 Godot 4.5.stable.official.876b29033。阶段范围及 ServiceRegistry、EventBus 的纳入决定见 [D01–D08](05-adr/DECISIONS-D01-D08.md)。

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
| P1-06 | 进行中 | 独立宿主 `compat` 9 项通过、1 项失败，聚合 `all` 329 项通过、1 项失败。阻塞来自 addon 中现有的 `GmgfEvents.ACTION_COMPLETED` 值 `demo.action_completed`。见 [Phase 1 证据](evidence/PHASE1.md)。 |
| P1-06F | 进行中 | Demo 已接入宿主事件常量，`demo` 48 项通过。迁移范围外的测试夹具引用后才能移除 core 常量。见 [修订单报告](03-development/P1-06-REPORT.md#修订单-p1-06f)。 |

实施包状态使用未开始、进行中、已验收、已放弃。额外的待评审用于阶段门。受阻时保留包状态并记录原因和解除条件。通过命令、实际可观察输出或人工验收记录证明状态变化。

## 接力说明

P1-06F 已明确完成事件归属 Demo 宿主。下一入口为确认 `tests/support/fixtures/event_fixture.gd:26` 的单行改动授权、移除 core 常量和复跑 P1-06 门禁。项目负责人随后独立复核门禁并确认阶段收口。详见 [修订单报告](03-development/P1-06-REPORT.md#修订单-p1-06f)。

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


## Phase 2（已授权开工 2026-12-02）

范围（D09–D14）：Schema 校验 + 结果类型、DataLoader/DataRegistry、SaveManager（备份/校验和/迁移协调/未知模块保留）、数据驱动 Demo 端到端。四包顺序派发，脚本 `tools/run_phase2.sh`，账本 `docs/evidence/PHASE2-LEDGER.md`。不做通用 FSM（D14）。

硬约束：Phase 1 的 330 条断言不缩水、`compat` 保持绿、addon 不许出现宿主引用。
