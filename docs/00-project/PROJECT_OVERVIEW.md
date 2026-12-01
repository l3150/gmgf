# 项目概览

## 目标与边界

GMGF 面向 Godot 4.x、GDScript 和早期单机游戏，建设可在卡牌、修仙 RPG、肉鸽、生存与策略项目之间复用的模块库、项目装配入口与开发协议。应用层保留自己的游戏流程、规则和表现。开发者与 Agent 都通过能力索引、模块契约、任务包和测试证据工作。当前仓库是独立试验，交付目标见[章程](PROJECT_CONSTITUTION.md)。

本轮架构和 Phase 1 规格是评审提议。阶段授权与重大取舍以 [ADR 索引](../05-adr/README.md)记录的确认状态为准。

## 仓库结构

`GMGF/` 指当前仓库根。从基线 §3 与第五部分采用以下布局。Phase 0 交付根 `AGENTS.md`、`docs/PROJECT_STATUS.md` 及文档分区。Phase 1 仅按任务创建所需的 `addons/gmgf/`、`examples/minimal_demo/`、`tests/` 和根 Godot 工程入口；后续内容使用各自目录。

| 位置 | 职责 |
|---|---|
| `addons/gmgf/{core,services,gameplay,components,contracts,shared,editor}/` | 框架可分发边界，编辑器功能单独组织 |
| `examples/` | 消费者示例与阶段 Demo |
| `tests/{unit,integration,compatibility,performance}/` | 各类验证与夹具 |
| `tools/` | 有实际用途时添加的离线开发工具 |
| `docs/00-project/` 至 `docs/05-adr/` | 项目、架构、规范、开发、模块、决策，按职责维护 |
| `docs/PROJECT_STATUS.md` | 跨会话进度入口，与现有 README 对齐 |

## 文档导航

- 目标、治理与阶段门槛见[章程](PROJECT_CONSTITUTION.md)和[路线图](ROADMAP.md)。
- 边界、运行契约和架构问题见[系统架构](../01-architecture/SYSTEM_ARCHITECTURE.md)和[架构审查](../01-architecture/ARCHITECTURE_REVIEW.md)。
- 工程规则从[工程规范](../02-standards/ENGINEERING_STANDARD.md)进入。能力与模块规格从[模块索引](../04-modules/MODULE_INDEX.md)进入。
- 计划从[实施计划](../03-development/DEVELOPMENT_PLAN.md)进入。待决问题集中在 [ADR 索引](../05-adr/README.md)。
- [正式设计基线](../GMGF-DESIGN-BASELINE.md)与[模块复用设计笔记](../MODULAR-DESIGN-NOTES.md)供追溯。
