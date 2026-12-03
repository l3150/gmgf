# F032 经验、等级与成长

`GmgfProgression` 管理单个所有者的经验与等级。宿主创建组件，传入 `GmgfProgressionDefinition` 和已声明成长属性的 `GmgfAttributeSet`，并在停用或作用域结束时调用 `dispose()`。只使用经验和等级时可省略属性集。所有操作在同一线程同步完成。

`experience_thresholds: PackedInt64Array` 是累计经验曲线，从等级 1 的 `0` 开始严格递增，曲线长度即满级。默认 `[0]`。`growth_by_level: Dictionary[int, Dictionary]` 默认为空，键是达到的等级，可配置等级 2 至满级。每级内的键是属性 ID，值是有限的整数或浮点增量，允许负数。组件配置成功时复制曲线和加成。宿主定义阈值与加成数值。

| 接口 | 行为 |
|---|---|
| `configure(definition: GmgfProgressionDefinition, attributes: GmgfAttributeSet = null) -> Error` | 成功后从 1 级、0 经验开始。非法曲线或加成为 `ERR_INVALID_PARAMETER`，配置等级越界为 `ERR_PARAMETER_RANGE_ERROR`，成长属性未声明或缺少属性集为 `ERR_DOES_NOT_EXIST`，重复配置为 `ERR_ALREADY_IN_USE`。配置失败后可重试。 |
| `grant_experience(amount: int) -> Error` | 接受非负经验，在满级阈值截断，零经验和满级追加成功且保持现状。负经验为 `ERR_PARAMETER_RANGE_ERROR`。升多级时一次检查所有待写入的属性与修改器 ID，缺少属性为 `ERR_DOES_NOT_EXIST`，ID 被占用为 `ERR_ALREADY_EXISTS`，两种情况均保留整笔操作前的状态。 |
| `experience() -> int`、`level() -> int`、`max_level() -> int` | 查询累计经验、当前等级和满级。配置前及释放后均为 `0`。 |
| `attribute_changes_at(target_level: int) -> Array[Dictionary]` | 返回该次升级各项属性的前后派生值，字段为 `attribute_name`、`old_value` 和 `new_value`。返回独立副本，按属性 ID 字典序排列。未达到该级或该级没有成长时返回空数组。若钳制或覆盖使派生值不变，仍记录该次加成的实测值。 |
| `subscribe_level_up(callback: Callable) -> Error`、`unsubscribe_level_up(callback: Callable) -> bool` | 回调接收一个 `reached_level: int`。无效回调为 `ERR_INVALID_PARAMETER`，重复订阅为 `ERR_ALREADY_EXISTS`，取消订阅返回是否移除连接。 |
| `dispose() -> Error` | 移除组件仍持有的属性修改器，释放属性集与订阅并清空运行状态。重复释放安全。 |

每级成长通过 `GmgfAttributeSet` 的加算修改器生效，继承属性集的叠加、覆盖和钳制规则。每个属性集装配一个成长组件，保留 `progression:` 前缀给该组件。多级成长按等级由低到高应用，整笔经验和属性结果提交后，再按同一顺序逐级通知一次。升级回调可查询整笔最终等级和任意已达等级的成长记录。在同步升级回调中重复发经验或释放返回 `ERR_BUSY`。属性集仍按原契约逐项通知，属性通知期间发起的成长修改或清理可在回调结束后重试。未配置时发经验、关闭后配置、发经验或订阅返回 `ERR_UNAVAILABLE`。

在仓库的无头测试入口选择 `--suite=progression` 复核。套件打印多级升级、满级与实际属性前后值的 `F032-A1` 至 `F032-A3` 断言。
