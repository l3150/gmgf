# 模块能力索引

## 使用方法

按能力词或模块 ID 搜索，确认状态、公开规格和适用阶段，再决定复用或提议新模块。表中「Phase 1」表示规划交付，「原生」表示项目可直接使用 Godot 功能，「候选」表示等待需求与契约确认。当前均为文档状态。基线 §4 的优先级仅作来源，执行顺序以[路线图](../00-project/ROADMAP.md)为准。Phase 1 的规范依赖边见[依赖管理](../01-architecture/DEPENDENCY_MANAGEMENT.md)，后续潜在输入用于评审而非装配。

## 核心能力

| ID | 能力 | 阶段或处置 | 路径 |
|---|---|---|---|
| `core.bootstrap` | 宿主装配、发布入口与停止 | Phase 1，[核心规格](CORE_SPEC.md) | |
| `core.module_manager` | 清单、实例所有权、生命周期 | Phase 1，[核心规格](CORE_SPEC.md) | `addons/gmgf/core/manifest` |
| `core.config` | Profile、模块配置与可追溯的功能开关 | Phase 1，[功能开关](../01-architecture/FEATURE_SYSTEM.md) | |
| `core.diagnostics` | 启动诊断与失败位置 | Phase 1，[核心规格](CORE_SPEC.md) | |
| `core.service_registry` | 服务登记、可见性与注入 | Phase 1 用私有装配索引和显式注入 | `addons/gmgf/core/registry` |
| `core.event_bus` | 跨领域结果通知 | Phase 1 直接用 Signal，事件路由为候选 | `addons/gmgf/core/events` |
| `core.state_machine` | 普通状态机、守卫、请求队列、异步进入 token、层级和并行域 | Phase 3–4，[普通状态机](CORE_SPEC.md#p3-01-普通状态机)、[层级状态机](CORE_SPEC.md#p4-01-层级状态机)、[并行状态域](CORE_SPEC.md#p4-02-并行状态域) | `addons/gmgf/core/fsm` |
| `core.presentation` | 批量将已提交的路径映射为动画 sink 调用 | Phase 5，[动画桥契约](CORE_SPEC.md#p5-03-动画桥与战斗决策) | |
| `core.command` | 操作请求、提交校验、FIFO 交付与身份诊断 | F019，[操作请求协议与验收入口](../../addons/gmgf/core/command/README.md) | |
| `core.tags` | 标签定义、层级匹配和集合内互斥 | F020，[标签契约与验收入口](../../addons/gmgf/core/tags/README.md) | |
| `core.scheduler` | 游戏时间驱动的延迟、周期、暂停和取消 | F021，[调度契约与验收入口](../../addons/gmgf/core/scheduler/README.md) | |
| `core.capability` | Profile 启动前的能力声明、匹配及诊断 | F022，[能力契约](CORE_SPEC.md#f022-能力声明与匹配) | |
| `core.dependency` | Profile 依赖解析与启动顺序（拓扑排序、环与缺依赖报错） | 已交付，`GmgfDependency.plan()` 自测见 `tests/unit/assembly` | `addons/gmgf/core/dependency` |
| `core.lifecycle` | 模块实例的创建、启动、停止与上下文对象 | 已交付，自测 `tests/unit/lifecycle` | `addons/gmgf/core/lifecycle` |
| `core.result` | 统一错误结果与诊断码（替代 bool） | 已交付，全部模块的返回值类型，随各套件覆盖 | `addons/gmgf/core/result` |
| `core.ai` | 行为树：组合、条件、冷却、反转、重复 | 已交付，自测 `tests/unit/ai`、`tests/unit/bt` | `addons/gmgf/core/ai` |
| `demo.score` | 计分持有、累加、查询和快照还原 | Phase 2 宿主模块，[数据驱动计分与存档](CORE_SPEC.md#p2-04-数据驱动计分与存档) | `examples/minimal_demo/modules` |
| `demo.action` | 查询定义、完成一次动作并通知 | Phase 2 宿主模块，依赖 `demo.score`，[数据驱动计分与存档](CORE_SPEC.md#p2-04-数据驱动计分与存档) | `examples/minimal_demo/modules` |
| `demo.phase` | 驱动演示流程、校验延迟计分及导出状态快照 | Phase 3 宿主模块，依赖 `demo.score`，[流程与存档契约](CORE_SPEC.md#p3-03-演示流程与存档) | `examples/minimal_demo/modules` |
| `demo.battle` | 驱动战斗回合层级和临时受击栈 | Phase 4–5 宿主模块，依赖 `demo.phase`，[战斗与并行存档契约](CORE_SPEC.md#p4-03-战斗层级并行与存档)、[受击栈契约](CORE_SPEC.md#p5-03-动画桥与战斗决策) | `examples/minimal_demo/modules` |
| `demo.ai` | 读取动作定义并以行为树推进单次计分决策 | Phase 5 宿主模块，依赖 `demo.battle`、`demo.score`，[决策契约](CORE_SPEC.md#p5-03-动画桥与战斗决策) | `examples/minimal_demo/modules` |

## 通用服务

| ID | 能力 | 处置及潜在输入 | 路径 |
|---|---|---|---|
| `service.data` | 定义加载、校验和索引 | Phase 2 公共 API 由宿主持有，[加载与索引契约](CORE_SPEC.md#p2-02-定义加载与索引) | `addons/gmgf/core/data` |
| `service.save` | 存档、备份、回读和迁移 | Phase 2 公共 API 接收模块快照，[存档契约](CORE_SPEC.md#p2-03-存档与迁移协调) | `addons/gmgf/core/save` |
| `service.audio` | 声道预算、优先级抢占、总线音量和渐变 | Phase 8 P8-04，[音频服务契约](SERVICE_HOST_SPEC.md#音频服务) | |
| `service.scene` | 场景切换计划、过渡状态、取消和失败回传 | Phase 8 P8-04，[场景服务契约](SERVICE_HOST_SPEC.md#场景服务) | |
| `service.input` | 动作与按键映射、冲突检查、外部按键快照和轴计算 | Phase 8 P8-03，[输入映射契约](SERVICE_IO_SPEC.md#输入映射) | |
| `service.time` | 可注入时钟、暂停、倍速、一次与周期计时 | Phase 8 P8-01，[时间服务契约](SERVICE_CORE_SPEC.md#时间服务) | |
| `service.localization` | 查表、语言回退、占位符替换与缺键诊断 | Phase 8 P8-03，[本地化契约](SERVICE_IO_SPEC.md#本地化) | |
| `service.pool` | 有界对象复用、借还和未归还诊断 | Phase 8 P8-02，[对象池契约](SERVICE_STATE_SPEC.md#对象池) | |
| `service.settings` | 有类型的设置、默认值、脏标记和快照 | Phase 8 P8-02，[设置服务契约](SERVICE_STATE_SPEC.md#设置服务) | |
| `service.random` | 可播种的独立随机流、快照与重放 | Phase 8 P8-01，[随机服务契约](SERVICE_CORE_SPEC.md#随机服务) | |

## 玩法能力

| ID | 能力 | 潜在依赖或输入 |
|---|---|---|
| `gameplay.attribute` | 基础属性、可追溯的派生值和修改器 | F023，依赖领域事件总线，[属性规格与验收入口](ATTRIBUTE_SPEC.md) |
| `gameplay.health` | 属性上限、生命变化、死亡和复活 | F024，显式注入属性集，[生命契约与验收入口](../../addons/gmgf/gameplay/health/README.md) |
| `gameplay.combat` | F025 的四阶段伤害结算、阶段拦截与提交后结果事件 | 显式传入生命组件及可选规则，[战斗规格与验收入口](COMBAT_SPEC.md) |
| `gameplay.ability` | 施放前目标与余额检查、提交扣费及游戏时间冷却 | F027，显式注入时间服务和可选目标校验器，[技能契约与验收入口](../../addons/gmgf/gameplay/ability/README.md) |
| `gameplay.effect` | 同源持续效果合并、游戏时间到期及结束通知 | F026，显式注入时间服务，[效果契约与验收入口](../../addons/gmgf/gameplay/effect/README.md) |
| `gameplay.event_bus_injection` | 汇集属性、生命、伤害与效果通知 | F049，由宿主显式注入领域事件总线，[注入契约与验收入口](../../addons/gmgf/gameplay/event_bus_injection/README.md) |
| `gameplay.turn` | 常规与额外回合、跳过、插入行动和轮次 | F028，显式配置参与者顺序，[回合契约与验收入口](../../addons/gmgf/gameplay/turn/README.md) |
| `gameplay.card` | 卡牌实例、牌库、手牌、弃牌堆与可播种洗牌 | F029，显式注入随机服务，[卡牌契约与验收入口](../../addons/gmgf/gameplay/card/README.md) |
| `gameplay.inventory` | 物品存放、堆叠和槽位容量 | F030，显式声明物品定义，[背包契约与验收入口](../../addons/gmgf/gameplay/inventory/README.md) |
| `gameplay.equipment` | 类型化装备槽、加成应用及穿脱变化明细 | F031，依赖属性集及物品定义，[装备契约与验收入口](../../addons/gmgf/gameplay/equipment/README.md) |
| `gameplay.progression` | 累计经验曲线、多级升级通知和成长属性明细 | F032，宿主提供成长定义并按需注入属性集，[成长契约与验收入口](../../addons/gmgf/gameplay/progression/README.md) |
| `gameplay.loot` | 必掉奖励、可选加权抽取与掉落重放 | F033，使用物品定义并显式注入随机流，[掉落契约与验收入口](../../addons/gmgf/gameplay/loot/README.md) |
| `gameplay.currency` | 独立的多币种整数余额、入账和原子支付 | F034，显式登记货币定义，[货币契约与验收入口](../../addons/gmgf/gameplay/currency/README.md) |
| `gameplay.quest` | 事件驱动的目标进度、自动完成和重复接取 | F035，宿主提供任务定义和已提交的领域事实，[任务契约与验收入口](../../addons/gmgf/gameplay/quest/README.md) |
| `gameplay.shop` | 商品报价、库存与原子买卖 | F036，逐笔传入背包与钱包，[商店契约与验收入口](../../addons/gmgf/gameplay/shop/README.md) |
| `gameplay.dialogue` | 对话图、条件分支与结束关闭 | F037，宿主传入对话定义、条件值和本地化服务，[对话契约与验收入口](../../addons/gmgf/gameplay/dialogue/README.md) |
| `gameplay.crafting` | 配方扣料、缺口报告与确定性产出 | F038，显式传入配方与背包，[制作契约与验收入口](../../addons/gmgf/gameplay/crafting/README.md) |
| `gameplay.spawn` | 按时间与在场上限生成波次并查询进度 | F039，宿主提供 PackedScene、推进时间并放置生成节点，[生成契约与验收入口](../../addons/gmgf/gameplay/spawn/README.md) |
| `gameplay.achievement` | 统计累加、阈值成就与快照恢复 | F040，宿主配置阈值并显式输入增量，[成就契约与验收入口](../../addons/gmgf/gameplay/achievement/README.md) |
| `gameplay.faction` | 独立的双向阵营关系、范围钳制与纯敌对判定 | F041，显式注入 F020 标签注册表，[阵营契约与验收入口](../../addons/gmgf/gameplay/faction/README.md) |
| `gameplay.ai` | 感知快照、决策节流与回放记录 | F042，按需装配 [Phase 5 行为树](CORE_SPEC.md#p5-02-行为树基础件)，由宿主传入感知数据和整数时间戳。[AI 决策契约与验收入口](../../addons/gmgf/gameplay/ai/README.md) |

表中已标明交付阶段的能力可按对应契约使用。其余玩法条目按任务包引入。

## 类型扩展

| ID | 能力 | 交付与证据 |
|---|---|---|
| `kit.cardkit` | 按参与者组合牌堆、回合、技能费用与效果结算 | F043，宿主按 Profile 装载，[CardKit 契约与验收入口](../../addons/gmgf/kits/cardkit/README.md) |
| `kit.rpgkit` | 组合角色装备、成长、等级门槛技能与任务交付 | F044，宿主按 Profile 装载，[RPGKit 契约与验收入口](../../addons/gmgf/kits/rpgkit/README.md) |
| `kit.roguelikekit` | 生成随机房间路线、选择房间奖励并将局内成长兑换至局外钱包 | F045，宿主按 Profile 装载，[RoguelikeKit 契约与验收入口](../../addons/gmgf/kits/roguelikekit/README.md) |
| `kit.survivalkit` | 游戏时间驱动的饱食度、天气条件采集、背包制作和单格建造 | F046，宿主按 Profile 装载，[SurvivalKit 契约与验收入口](../../addons/gmgf/kits/survivalkit/README.md) |
| `kit.cultivationkit` | 修炼累积、境界突破、失败扣除修为及功法和灵根的属性明细 | F047，宿主按 Profile 装载，[CultivationKit 契约与验收入口](../../addons/gmgf/kits/cultivationkit/README.md) |
| `kit.strategykit` | 四向网格寻路、单位占用、行动点与战术回合 | F048，宿主按 Profile 装载，[StrategyKit 契约与验收入口](../../addons/gmgf/kits/strategykit/README.md) |

各候选扩展包提取需有实际复用证据。

## F053 模块目录比对

`GmgfModuleCatalogModel.scan(project_root)` 读取本索引，返回 `ok`、`modules`、`doc_only`、`dir_only` 和 `problems`。每条记录含 `id`、`category`、`status`、`path` 和 `exists`。阶段或处置保留表格原文，类别取 ID 的首段。

路径相对于调用方传入的工程根。空路径单元格按类别和 ID 推导，对应 `addons/gmgf/core/`、`addons/gmgf/core/service/`、`addons/gmgf/gameplay/` 或 `addons/gmgf/kits/`。表里的显式路径优先。宿主示例多条记录可共用目录。磁盘清单只枚举上述四个类别目录的直接子目录，跳过点目录和服务容器本身。

`modules` 保留文档行序，`module_ids()` 和两类差异按字符串字典序返回，`module_count()` 返回文档行数。差异可与 `ok=true` 同时出现。工程根不存在、索引不可读、模块表为空或目录路径无效时返回 `ok=false` 并报告原因。模型只持有最近一次扫描的 ID。
