# F027 技能与能力释放

`GmgfAbilitySet` 为一个施放者维护技能冷却和整数资源余额。启用时由宿主按需创建组件，注入 `GmgfTimeService` 和可选的目标校验器，设置初始余额。宿主推进游戏时间，并根据成功结果调用自己的伤害或效果结算。停用时释放组件。余额与冷却属于该组件的运行时状态。

## 配置与调用

`GmgfAbilityDefinition` 是可共享的 `Resource`。`id: StringName` 必填，同一施放者内相同 ID 共用冷却。`cooldown_seconds: float` 默认 `0.0`，允许有限的非负秒数。`requires_target: bool` 默认 `false`，允许无目标施放。有目标时通过宿主校验器确认目标有效。`costs: Dictionary[StringName, int]` 默认为空，键为非空资源 ID，每个配置消耗须为正整数。

| 接口 | 行为 |
|---|---|
| `GmgfAbilitySet.new(time: GmgfTimeService, validate_target: Callable = Callable())` | 注入由宿主管理的游戏时钟和同步校验函数。校验函数接收 `(ability_id: StringName, target_id: StringName)` 并返回 `bool`。 |
| `set_balance(resource_id: StringName, amount: int) -> Error` | 设置非负余额，以便宿主初始化或补充资源。 |
| `balance(resource_id: StringName) -> int` | 返回当前余额。未知资源返回 `0`。 |
| `try_cast(definition: GmgfAbilityDefinition, target_id: StringName = &"") -> GmgfAbilityResult` | 提交一次同步释放请求，成功时同时扣除全部配置消耗并设置冷却。 |
| `remaining_cooldown(ability_id: StringName) -> float` | 返回剩余游戏秒数。已到期或无冷却时返回 `0.0`，并清除该 ID 的过期记录。 |
| `dispose() -> Error` | 清空冷却和余额，解除校验器和时钟引用并永久关闭组件。可重复调用。宿主在关闭时钟前释放组件。 |

释放按定义、当前冷却、目标、余额、截止时间的顺序检查。已支付数值与冷却截止时间在返回成功前生效。失败保留余额和仍有效的冷却。消耗配置和余额均按资源 ID 的文本字典序检查，并返回各自检查中的首项错误。定义的变更在后续请求生效，现有冷却沿用已提交的截止时间。暂停和倍速沿用注入的游戏时间，零秒冷却允许立即重试。

`GmgfAbilityResult` 包含 `status: Error`、`reason: StringName`、`remaining_seconds: float` 和 `resource_id: StringName`。成功返回 `OK`、空原因和已设置的冷却秒数。冷却拒绝返回 `ERR_BUSY`、`cooldown` 和剩余游戏秒数。`invalid_cost` 与 `insufficient_balance` 会提供触发失败的资源 ID。其余失败的 `remaining_seconds` 为 `0.0`。

| 失败原因 | 触发条件 |
|---|---|
| `invalid_definition`、`invalid_cooldown`、`invalid_cost` | 定义缺失，或技能 ID、冷却、消耗配置无效。 |
| `target_required`、`invalid_target` | 必填目标缺失，或校验函数回报目标无效。 |
| `invalid_target_validator`、`invalid_target_response` | 有目标但校验函数缺失、无效或参数数量错误，或返回值类型有误。 |
| `insufficient_balance` | 至少有一项资源余额不足。 |
| `cooldown_out_of_range` | 当前游戏时间无法表示配置要求的截止时间。 |
| `missing_time`、`disposed`、`busy` | 时钟缺失、组件已关闭，或目标校验期间重入。 |

目标校验函数同步判断目标，期间允许查询组件。重入释放、余额写入和组件关闭均返回 `ERR_BUSY`。`set_balance()` 对空 ID 或负余额返回 `ERR_INVALID_PARAMETER`，组件关闭后返回 `ERR_UNAVAILABLE`。

三条验收以 `--suite=ability` 运行。F027-A1 至 A3 分别打印剩余游戏秒数、非法目标的余额及成功后的冷却和扣除值。
