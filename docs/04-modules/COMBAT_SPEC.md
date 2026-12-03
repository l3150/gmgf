# F025 伤害与战斗结算

`gameplay.combat` 由调用方按战斗作用域创建 `GmgfDamagePipeline`。调用方显式提供目标 `GmgfHealthComponent`，由生命组件持有生命值和死亡状态。调用方按需从属性或已播种的随机源取值，再提供命中输入和结算规则。作用域结束时由创建者释放管线，生命组件由其原有所有者管理。

## 调用与阶段

创建 `GmgfDamageRequest(source_id: StringName, target_id: StringName, base_damage: float, hit: bool)`，然后调用 `resolve(target, request, calculate = Callable(), modify = Callable(), intercept = Callable()) -> GmgfDamageResult`。来源与目标 ID 由调用方提供，用于归属和观测。目标实例由 `target` 决定。基础伤害及计算结果都须为有限非负数。

| 阶段 | 输入和拦截点 | 成功时记录的值 |
|---|---|---|
| `HIT` | 读取请求的命中布尔值并检查拦截，再处理未命中 | `hit` |
| `CALCULATE` | `calculate(base_damage)`，取得并校验计算值后检查拦截 | `calculated_damage` |
| `MODIFY` | `modify(calculated_damage)`，取得并校验修正值后检查拦截 | `modified_damage` |
| `APPLY` | 用修正值检查拦截，再调用 `target.apply_damage` | `application` 含 `requested_damage`、`health_before`、`health_after`、`applied_damage` |

计算和修正回调接收一个 `float`，可返回 `float` 或 `int`。缺省时直接传递输入值。可选 `intercept(stage, value) -> StringName` 在每个已到达阶段按表中顺序执行，接收命中布尔值、计算值、修正值或待应用伤害。空 ID 放行，非空 ID 拦截并返回该原因。回调由调用方为本次结算提供，必须同步、无副作用，且随其输入确定。相同请求、目标初始状态及规则输入得到完全相同的结果快照。

`GmgfDamageResult` 包含 `status: Error`、`reason: StringName`、`stopped_stage: Stage`、请求 ID 和基础伤害，以及 `stage_values`。`snapshot()` 返回独立值副本。拦截或未命中返回 `ERR_SKIP`、停止阶段和拦截原因或 `miss`，保留目标生命和已取得的中间值。无效请求、回调参数数量或回调返回值分别以 `invalid_request`、`invalid_callback`、`invalid_damage` 或 `invalid_interception` 定位。未配置或已释放的目标返回 `target_unavailable`。生命写入拒绝时保留其原始错误码并返回 `health_rejected`。生命组件接受的零伤害、死亡目标与过量伤害均按其已有公开契约处理，实际扣血取提交前后的差值。

## 结果事件与清理

每次成功结算在生命提交后同步发布一次 `damage_resolved`，载荷包含完整结算快照。未命中、拦截及其他失败保持静默。`subscribe(callback)` 接收一个只读 `GmgfEvent`，返回本管线内的订阅令牌，失败时返回 `0`。`unsubscribe(token)` 返回是否移除订阅。规则执行和通知期间，对同一管线重入结算或释放返回 `ERR_BUSY`。

`dispose()` 永久关闭管线并释放总线引用和自身订阅，可重复调用。每次结算仅在调用期间持有请求、目标和规则回调。调用方独立创建和释放各管线实例。F025 新增组件级 API 和事件，复用既有生命 API 与领域事件总线，兼容既有调用和存档。

管线默认使用私有总线，装配时可通过 `bind_events(bus)` 注入共享总线。 [F049 注入契约](../../addons/gmgf/gameplay/event_bus_injection/README.md)

## 验收入口

`combat` 套件的 F025-A1 比较完整快照，F025-A2 覆盖四个阶段的拦截原因、生命值和停止顺序，F025-A3 比较事件全量中间值并验证提交时序。
