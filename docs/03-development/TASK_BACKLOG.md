# 任务清单

## Phase 1 任务包

状态统一在[项目状态](../PROJECT_STATUS.md)维护。以下路径为实现授权后的包边界。每包还可更新对应文档、契约和状态。共享的 `tests/run.gd` 按顺序由当前任务负责人更新，生命周期与配置的破坏性变化按 [AGENTS.md](../../AGENTS.md) 提请审批。

| ID | 目标与前置 | 允许路径 | 交付物 | 独立验收 |
|---|---|---|---|---|
| P1-01 | 离线建立可导入、可启动的引擎基线。前置为 D01–D07 和开工授权 | 根 `project.godot`、必要的 `.gitignore`、`examples/minimal_demo/`、`tests/run.gd`、`tests/integration/` | 最小主场景和 no-op 使用路径、runner、可重复的引擎探针和版本证据 | 运行 `probe`，核对资源反序列化、回调／释放顺序、导入与故意失败码。A01 |
| P1-02 | 从安装清单和 Profile 得出可靠启动计划。前置 P1-01 | `addons/gmgf/core/{config,dependency,module_manager,diagnostics}/`、`tests/unit/`、共享 runner | 最小类型化协议、解析器、结构化错误及零构造预检夹具 | 单跑 `assembly`，覆盖稳定排序、提供者单启与无效图全部错误。A02 |
| P1-03 | 用预检产物启动、注入和回收两模块。前置 P1-02 | `addons/gmgf/core/{bootstrap,module_manager,diagnostics}/`、`tests/integration/`、共享 runner | 装配根、显式工厂绑定、生命周期夹具及失败注入 | 单跑 `lifecycle`，核对公开入口、逆序回滚、异常和重复停止及重启。A03 |
| P1-04 | 用关闭可见的功能开关验收完整 Demo。前置 P1-03 | `examples/minimal_demo/`、`tests/unit/`、`tests/integration/`、共享 runner | 宿主模块、Resource、场景驱动、类型化完成通知和行为测试 | 单跑 `demo`，现场启动主场景，验收默认、覆盖、关闭、拒绝及状态隔离。A04、A05 |
| P1-05 | 确认打包边界和完整验收证据。前置 P1-04，依赖 P1-01～04 的工件 | `tests/compatibility/`、共享 runner、发布说明所需的 Markdown 与经批准的版本标记 | 临时宿主夹具、addon-only 复制及运行脚本、聚合证据与交接 | 单跑 `compatibility`，再跑 `all`，审查包内容、版本及失败输出。A06、A07 |

每包可在上游已验收的基线上单独完成并验收。依赖图、生命周期与 Demo 集成使用各自夹具；后续包的未完成代码不参与本轮验证。单独关闭是指从 Profile 去掉 `demo.action` 后提供者照常工作。框架装配能力为 MVP 必需入口。

## 后续候选

- Phase 2 选择一类内容，先实现一条从输入校验、ID 查询到消费的完整路径。
- Phase 3 选择一次有结果的伤害结算，再用两种实际公式判断策略或管线需求。
- Phase 4–8 按[路线图](../00-project/ROADMAP.md)提出独立任务包，在阶段授权前维持候选状态。
