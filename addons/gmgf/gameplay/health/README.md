# F024 生命与死亡状态

`GmgfHealthComponent` 为单个实体维护当前生命、已提交的生命上限和死亡状态。调用方按需创建 `RefCounted` 组件，显式注入该实体的 `GmgfAttributeSet`，并指定已声明的上限属性 ID 和初始生命值。组件依赖 `gameplay.attribute` 的公开派生值查询，默认使用私有 `GmgfEventBus`。组件随实体启用，作用域结束时由调用方释放。装配时可通过 `bind_events(bus)` 注入共享总线。 [F049 注入契约](../event_bus_injection/README.md)

## 类型化入口

| 接口 | 行为 |
|---|---|
| `configure(attributes: GmgfAttributeSet, maximum_attribute: StringName, initial_health: float) -> Error` | 读取派生上限并一次性配置。上限必须有限且非负，初始值须位于 `[0, 上限]`。初始值为零时从死亡状态开始。配置保持静默。 |
| `current_health() -> float`、`maximum_health() -> float`、`is_dead() -> bool` | 读取已提交状态。当前值等于零时死亡。配置前和释放后数值为 `NAN`，死亡查询返回 `false`。 |
| `apply_damage(amount: float, source_id: StringName) -> Error` | 扣除有限的非负量，最低归零。零扣血和死亡期间的合法扣血返回 `OK` 并保持静默。 |
| `heal(amount: float, source_id: StringName) -> Error` | 给存活实体增加有限的非负生命量，最多补至已提交上限。当前值增加时发布一次 `HEALTH_CHANGED`。零值、满血和死亡期间的合法治疗返回 `OK` 并保持静默。 |
| `revive(value: float, source_id: StringName) -> Error` | 仅在死亡时可用。有限的指定值必须大于零且至多为已提交上限。成功后生命值精确等于指定值。 |
| `refresh_maximum(source_id: StringName) -> Error` | 上限属性变化后由调用方显式同步。上限降低时裁剪当前值，上升时保留当前值。当前值随裁剪降至零时进入死亡。 |
| `subscribe(event_name: StringName, callback: Callable) -> int`、`unsubscribe(token: int) -> bool` | 同步接收一个 `GmgfEvent`，按只读契约消费。订阅失败返回 `0`。令牌作用域为当前组件，退订返回令牌是否存在。 |
| `dispose() -> Error` | 永久关闭并释放属性引用、总线引用与自身订阅。可重复调用。属性集的生命周期由其所有者管理。 |

无效属性绑定、扣血量或治疗量返回 `ERR_INVALID_PARAMETER`。找不到上限属性或属性集已关闭时，配置或同步返回 `ERR_DOES_NOT_EXIST`。数值越界返回 `ERR_PARAMETER_RANGE_ERROR`，重复配置或存活时复活返回 `ERR_ALREADY_IN_USE`。未配置时写入返回 `ERR_UNCONFIGURED`，释放后配置和写入返回 `ERR_UNAVAILABLE`。通知期间重入配置、写入或释放返回 `ERR_BUSY`。拒绝的操作保留已有状态和事件计数。

## 事件

生命或上限实际变化时，组件先提交两项数值，再同步发布 `HEALTH_CHANGED`（`health_changed`）。载荷包含 `old_health: float`、`current_health: float`、`old_maximum_health: float`、`maximum_health: float` 和 `source_id: StringName`。

进入死亡时随后发布一次 `DIED`（`entity_died`），清除死亡状态时随后发布一次 `REVIVED`（`entity_revived`）。两种事件均携带提交后的 `current_health`、`maximum_health` 与本次操作的 `source_id`。调用方提供稳定来源 ID，空 ID 表示未指定来源。组件可独立完成状态提交，订阅者只观察结果。

F024 新增组件级 API 和事件。既有属性、存档和宿主装配契约兼容。组件的初值和上限属性 ID 由调用方显式提供。

## 验收入口

`health` 套件的 F024-A1 至 A3 打印归零、死后静默和精确复活的实测状态及事件。套件同时检查属性上限同步和释放前后引用。

`health_heal` 套件的 F052-A1 至 A12 打印治疗值、既有事件载荷、重入结果、上限变化、扣血与治疗的交替序列，以及卡牌 Demo 原组件身份与订阅所见结果。
