# F047 CultivationKit

CultivationKit 管理一位角色的待用修为、境界、功法与灵根。修炼用 F027 技能组件结算功法消耗和冷却，突破成功后提交 F032 成长，灵根、功法和境界成长共享 F023 属性集。宿主提供数值配置，并决定何时修炼、每次增加多少修为以及何时尝试突破。

## 装配与释放

在包含 `service.time` 和 `service.random` 的 Profile 中加入模块清单，并绑定工厂。启动成功后，通过 `result.entry.get_service(GmgfCultivationKitModule.SERVICE_NAME) as GmgfCultivationKit` 取得会话。

```gdscript
profile.modules.append(GmgfCultivationKitModule.manifest())
factories[GmgfCultivationKitModule.MODULE_ID] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfCultivationKitModule.new(context)
```

模块 ID 为 `kit.cultivationkit.module`，发布服务为 `kit.cultivationkit`。省略该模块或将其 Profile override 设为 `false` 均可关闭。启用时缺少任一依赖会使宿主预检失败。也可通过 `GmgfCultivationKit.new(time, random)` 直接注入由调用方管理的服务。会话期间依赖须保持可用，宿主在同一线程同步调用并推进游戏时钟。共享随机流的结果取决于种子和调用顺序，成功率为 0 或 1 的尝试不消耗随机样本。

每次启动发布一份独立会话。`host.stop()` 撤销服务入口、清空会话并释放对时钟和随机服务的引用。直接使用时由调用方执行 `dispose()`，可重复调用。会话只保存在运行期内存中，宿主管理表现与持久化。

## 配置

- `GmgfCultivationDefinition.realm_ids` 与 `progression.experience_thresholds` 等长。境界 ID 须非空且唯一。累计阈值从 0 开始严格递增，相邻阈值之差是突破所需的修为。`progression.growth_by_level` 沿用 F032 的等级索引。
- `breakthrough_chances` 和 `failure_losses` 各有一项对应一段境界转换。下标 0 对应第一境界到第二境界。概率须为 `[0, 1]` 内的有限值，损失须为 `1` 至该段修为门槛之内的整数。
- `GmgfCultivationRootDefinition` 提供灵根 ID 与加法属性修正。`GmgfCultivationTechniqueDefinition` 提供加法属性修正和一份无需目标的 `GmgfAbilityDefinition`，其 ID、消耗和冷却用作功法配置。修正值须有限，引用的属性须先声明。每个会话在启动时配置一个灵根和一门功法，全会话使用该配置。

## 会话接口

| API | 行为 |
|---|---|
| `start(attributes: Array[GmgfAttributeDefinition], definition: GmgfCultivationDefinition) -> Error` | 校验整份配置并建立独立运行状态，角色从首个境界、零修为与零余额开始。失败可修正后重试，成功后重复启动返回 `ERR_ALREADY_IN_USE`。 |
| `set_balance(resource_id, amount) -> Error`、`balance(resource_id) -> int` | 设置和查询 F027 资源余额。未知资源余额为 0。 |
| `cultivate(amount: int) -> GmgfAbilityResult` | 数量须为正整数。按 F027 扣费并开始冷却后，增加修为至当前门槛，溢出的修为舍弃。修为已满返回 `breakthrough_ready`，最终境界返回 `max_realm`，无效数量返回 `invalid_amount`。拒绝时保留修为和余额。 |
| `attempt_breakthrough() -> GmgfResult` | 修为未满返回 `insufficient_points`，最终境界返回 `max_realm`，两者均不消耗随机样本。有效尝试完成结算后 `ok` 为 `true`，结果含 `advanced`、`previous_realm`、`realm`、`points_before` 和 `points_after`。升境时 `advanced` 为 `true`，修为清零并应用成长加成。突破失败时 `advanced` 为 `false`，扣除配置的修为，境界停在原处，补足修为后可再试。 |
| `realm() -> StringName`、`cultivation_points() -> int`、`breakthrough_threshold() -> int` | 查询当前境界、待用修为和当前门槛。最终境界的门槛为 0。 |
| `attribute_value(attribute_id) -> float`、`explain_attribute(attribute_id) -> Dictionary` | 查询实际属性值及 F023 计算明细副本。来源分别为 `root:<灵根 ID>` 和 `technique:<功法 ID>`，境界成长使用 F032 的来源。未知属性返回 `NAN` 和空字典。 |

启动前的写入返回 `ERR_UNCONFIGURED` 或 `unconfigured`，释放后返回 `ERR_UNAVAILABLE` 或 `disposed`。处于这两种状态时，境界为空 ID，修为、门槛和余额为 0，属性查询等同于未知属性。新增契约仅由 CultivationKit 发布，兼容既有玩法 API、事件和存档格式。

## 验收

运行 `--suite=cultivationkit`。`F047-A1-breakthrough-success`、`F047-A1-breakthrough-failure` 和 `F047-A1-retry-success` 打印境界与修为结算，`F047-A2-modifier-sources` 打印灵根和功法的修正来源与实际属性。套件也覆盖可选装配、配置校验、消耗冷却、固定种子、停机与引用释放。
