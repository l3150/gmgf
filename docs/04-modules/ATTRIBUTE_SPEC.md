# F023 属性与修改器

`gameplay.attribute` 为单个所有者维护基础值、修改器和派生值。调用方按需创建 `GmgfAttributeSet`，显式传入 `GmgfAttributeDefinition`，并在作用域结束时调用 `dispose()`。每个属性集复制定义中的数值和边界，独立维护运行时状态，默认拥有一个 `GmgfEventBus`。调用方通过类型化 API 推进操作。预设属性、上下限与数值由调用方提供。装配时可通过 `bind_events(bus)` 注入共享总线。 [F049 注入契约](../../addons/gmgf/gameplay/event_bus_injection/README.md)

## 接口

| 接口 | 行为 |
|---|---|
| `declare(definition: GmgfAttributeDefinition) -> Error` | 声明 `id`、`default_value`、`minimum`、`maximum`。ID 必须非空，最小值和最大值必须有限且有序。默认值须位于闭区间内。数值字段默认均为 `0.0`。 |
| `set_base(attribute_name: StringName, value: float) -> Error` | 写入有限且在闭区间内的基础值。基础值变化后重新计算派生值。 |
| `add_modifier(attribute_name: StringName, id: StringName, operation: Operation, amount: float) -> Error` | 登记非空且在该属性内唯一的 ID。操作为 `ADD`、`MULTIPLY` 或 `OVERRIDE`，操作数必须有限。覆盖值须位于闭区间内。 |
| `remove_modifier(attribute_name: StringName, id: StringName) -> Error` | 移除指定修改器，从当前基础值重新计算。 |
| `get_value(attribute_name: StringName) -> float` | 返回派生值，属性不存在时返回 `NAN`。 |
| `explain(attribute_name: StringName) -> Dictionary` | 返回 `base`、`minimum`、`maximum`、`steps`、`unclamped_value` 和 `value` 的副本。每步包含 `id`、`operation`、`amount` 和 `result`。属性不存在时返回空字典。 |
| `snapshot() -> Dictionary[StringName, float]` | 返回所有属性派生值的独立副本，供运行时比较。 |
| `subscribe_changed(callback: Callable) -> int`、`unsubscribe_changed(token: int) -> bool` | 回调接收一个只读 `GmgfEvent`。订阅失败返回 `0`，令牌仅在当前实例有效。取消订阅返回令牌是否存在。 |
| `dispose() -> Error` | 永久关闭并释放属性状态、总线引用和自身订阅。重复调用安全。 |

越界的默认值、基础值或有限覆盖值返回 `ERR_PARAMETER_RANGE_ERROR`。空 ID、无效边界、非法操作或非有限修改器操作数返回 `ERR_INVALID_PARAMETER`。重复声明或重复修改器返回 `ERR_ALREADY_EXISTS`。修改未知属性或移除未知修改器返回 `ERR_DOES_NOT_EXIST`。关闭后，声明和写入返回 `ERR_UNAVAILABLE`。

## 计算与事件

从基础值依次执行加算、乘算、覆盖。同类按区分大小写的 ID 字典序执行，多个覆盖同时存在时以最后一个覆盖值为准。全部操作完成后将结果钳制到闭区间。浮点中间溢出在轨迹中保留为有符号无穷值，后续覆盖或零乘数仍可产生有限值。每次计算都从基础值开始，因此移除全部修改器可精确还原到当前基础值。

派生值发生改变时同步发布一次 `attribute_changed`，包含 `attribute_name: StringName`、`old_value: float` 和 `new_value: float`。订阅者可查询已提交的派生值和轨迹。初始化、拒绝的写入和派生值未变的操作保持静默。通知期间重入声明、写入或释放返回 `ERR_BUSY`，通知完成后可再次调用。

## 验收入口

在项目根目录运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=attribute`。日志按 `F023-A1` 至 `F023-A4` 分别打印叠加与复算、越界码与状态、快照精确恢复、事件次数与载荷的实测值。释放用例通过弱引用检查订阅者捕获对象的持有关系。 [属性套件](../../tests/unit/attribute/attribute_suite.gd)
