# 项目路线图

## 阶段与门槛

| 阶段 | 目标 | 退出证据 |
|---|---|---|
| Phase 0 | 架构审查、文档与后续任务准备 | 文档互链、风险与待决项可追溯，提交项目负责人审阅 |
| Phase 1 | 最小框架闭环，暂定内部目标 0.1.0 | 双模块装配、逆序清理、显式业务调用、配置开关和独立宿主冒烟 |
| Phase 2 | 由首个具体项目需求驱动的数据加载、领域通信和流程 | 一类内容经过校验和索引并服务一个可运行交互，有第二种状态流程需求时提取共用 FSM |
| Phase 3 | 属性、生命与伤害的基础路径 | 两个实体可结算、拒绝无效请求并触发结果通知 |
| Phase 4 | 卡牌实战夹具或独立样例 | 从起局到结算可重复执行 |
| Phase 5 | 成长与持久化 | 奖励、保存、重开与旧档迁移可验证 |
| Phase 6 | 异类型项目验证 | 固定同一框架版本，记录卡牌和实时玩法两个项目的源码一致性与适配差异 |
| Phase 7 | 编辑器辅助 | 已稳定的模块可浏览与校验，游戏运行无编辑器依赖 |
| Phase 8 | 稳定发布 | 公共 API、引擎兼容矩阵、升级指南与发布验证齐备 |
| Phase 9 | 执行层 V1：Action / Runner / Outcome、拦截与记录、CommandQueue Consumer 接缝与真实 Demo | 新增 11 套件（累计 87）、`all` 断言 4360→≥4560、`examples/exec_demo` 真跑通过、`F068`–`F073` 六个 Feature 全部验收；`G-016` 治理修复先于首个 Feature |

## Phase 9 执行层（2026-12-10 追加）

**规划依据**：`GMGF-EL-006`（Phase 9 规划包，8 份文档）+ `GMGF-EL-007`（Owner 裁决 D-01～D-10）。
**技术契约**：`EXECUTION-LAYER-SPEC-V1.0.md`（`APPROVED`，10 份 ADR 全 `ACCEPTED`）。本阶段不改该契约；若实施中发现必须改条款，按「批准后改动登记」程序上报，不静默修改。

### 阶段拆分（V1 = EL-0～EL-3）

| 阶段 | 范围 | Feature |
|---|---|---|
| EL-0 | 工程基线、契约与 ADR 接入 | 不占号（前置门） |
| EL-1 | Action、Runner、Context、Outcome | `F068`、`F069` |
| EL-2 | Interceptor、Recorder | `F070`、`F071` |
| EL-3 | CommandQueue Consumer 接缝、真实 Demo | `F072`、`F073` |
| EL-4 | V2 扩展能力 | 本阶段不实施 |
| EL-5 | 高级调度、工具与后续扩展 | 本阶段不实施 |

### 硬约束

1. **`G-016` 先于一切**：TD-08 已复现（`check-paths` 对未入册的已验收 Feature 返回 `SCHEMA_INVALID`）。`G-016` 通过并完成专用重封印之前，`F068` 不得 `start`，本阶段任何 Feature 不得创建。
2. **不扩大 V1 范围**：`ABORT_SUBTREE`/`ABORT_ALL`、记录持久化、拦截器注册表、墙钟看门狗、多线程评估均属 V2；V1 不承诺事务回滚。
3. **真实 Demo**：新建 `examples/exec_demo/`，调用既有 `GmgfDamagePipeline` 结算；不改造 `examples/rogue_demo/`，不另造战斗/卡牌系统。
4. **零改动面**：`GmgfCommand`、`command_queue.gd`、`damage_pipeline.gd` 不改（`D-03` Action ID + 解析表）。

### 退出证据

- 套件 `76→87`（+11），`all` 断言 `4360→≥4560`，`compat` 不回退（`≥10`）。
- 六个 Feature 各自 `check-paths ok`、`verify --require-sealed` 保持 `sealed`、`audit OK`。
- `examples/exec_demo` 以 `Godot --headless` 真跑输出 `SUMMARY` 且 `exit 0`。
- 全阶段结束后补一份 V1 收口记录（范围 / 证据 / 遗留项）。

## 来源编号对照

基线 §4 的 P0–P3 表示原始模块优先级，基线第四部分的 Phase 0–8 表示建设里程碑。本仓以 `P1-01` 等两位编号表示任务包。原 Phase 0 运行工程和测试入口移入 P1-01，原 Phase 1 的八项按可验收结果合并，原 Phase 2 的定义、信号和状态仅在 Phase 1 用样例级代码证明边界。完整服务与玩法仍由后续阶段按实际需求推进。
