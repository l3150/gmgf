# F026 持续效果

调用方为每个启用持续效果的实体创建一个 `GmgfEffectSet(time: GmgfTimeService)`，显式注入由宿主推进的游戏时钟。容器拥有运行时层数和计时器，默认使用私有 `GmgfEventBus` 通知到期结果。未启用效果的实体可省略容器。效果的属性修改、生命变化和周期性业务行为由调用方定义。装配时可通过 `bind_events(bus)` 注入共享总线。 [F049 注入契约](../event_bus_injection/README.md)

## 定义与叠加

`GmgfEffectDefinition` 是可共享的 `Resource`。调用方提供非空 `id`、有限正数 `duration_seconds`、正整数 `max_stacks`。时长默认 `0.0`，必须填写后才能应用。层数上限默认 `1`。

每个实体内以 `(id, source_id)` 识别一项效果。首次应用得到一层。重复应用增加一层至上限，并从当前游戏时间起刷新整项时长。上限为一时只刷新时长。不同定义或来源分别计时。存续期间同一项的配置值固定，容器只保存值。原截止时间的计时器在刷新成功后取消。

## 类型化入口

| 接口 | 行为 |
|---|---|
| `apply(definition: GmgfEffectDefinition, source_id: StringName) -> Error` | 成功提交应用后返回 `OK`。来源 ID 必须非空。 |
| `active_count() -> int` | 当前效果项数。 |
| `stack_count(effect_id: StringName, source_id: StringName) -> int` | 当前层数。查无此项时返回 `0`。 |
| `remaining_time(effect_id: StringName, source_id: StringName) -> float` | 剩余游戏秒数。查无此项时返回 `0.0`。 |
| `subscribe_ended(callback: Callable) -> int`、`unsubscribe(token: int) -> bool` | 同步接收一个按只读契约消费的 `GmgfEvent`。令牌作用域为当前容器，订阅失败返回 `0`。 |
| `dispose() -> Error` | 静默清除效果，取消自有计时器，释放自身订阅、总线引用与时钟引用。可重复调用。时钟由宿主管理，宿主须先释放效果容器。 |

无效定义或来源返回 `ERR_INVALID_PARAMETER`，同一项尚存续且收到冲突定义时返回 `ERR_ALREADY_IN_USE`，截止时间超出浮点可表示范围时返回 `ERR_PARAMETER_RANGE_ERROR`。缺少时钟返回 `ERR_UNCONFIGURED`，时钟拒绝调度或容器已释放时返回 `ERR_UNAVAILABLE`。通知期间重入应用或释放返回 `ERR_BUSY`。失败的应用保留已有层数与计时器。

## 游戏时间与通知

宿主调用 `time.advance(delta_seconds)` 即可推进全部已注入该时钟的容器。暂停冻结剩余时间与计时回调，恢复后继续按游戏倍速推进。计时器沿用时间服务的确定性派发顺序。截止时间相同的计时器按登记顺序处理。

到期回调先移除效果，再发布一次 `effect_ended`。事件载荷包含 `effect_id: StringName`、`source_id: StringName`、结束时的 `stack_count: int` 和计划截止的游戏时间 `expires_at: float`。订阅者可以查询移除后的状态。该生命周期结束后可重新应用同一效果。

F026 新增独立容器与结束事件，沿用现有服务与事件契约。启用通过按需创建容器完成，组件状态限于运行期。`effect` 套件的 F026-A1 至 A3 分别打印叠加、结束事件与暂停的实测值。
