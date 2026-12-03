# F034 货币与支付

宿主按需为每个所有者创建一个 `GmgfWallet`，在同一线程同步调用，停用时调用 `dispose()`。钱包仅依赖核心 `GmgfResult`，币种由宿主提供的 `GmgfCurrencyDefinition` 资源决定。资源只含稳定的 `id: StringName`，可由多个钱包共享。余额以该币种的最小单位计为非负整数，每个钱包独立记账。

| 接口 | 行为 |
|---|---|
| `declare(definition: GmgfCurrencyDefinition) -> GmgfResult` | 登记具有非空 ID 的定义，初始余额为零。成功结果的 `value` 为登记的 ID。钱包只复制 ID。 |
| `credit(currency_id: StringName, amount: int) -> GmgfResult` | 给已登记币种入账正整数。成功结果的 `value` 为新余额。 |
| `pay(costs: Dictionary[StringName, int]) -> GmgfResult` | 接收至少一个币种，每项费用为正整数。按币种 ID 的文本字典序校验，遇到首项错误即返回，全部满足后一次扣减。成功结果的 `value` 为独立字典，按相同顺序包含本次扣款币种的扣款后余额。 |
| `balance(currency_id: StringName) -> int` | 查询单币种余额，未知币种及释放后的查询返回零。 |
| `snapshot() -> Dictionary[StringName, int]` | 返回所有已登记币种的运行时余额副本，含零余额。 |
| `dispose() -> void` | 清空余额与登记并永久关闭钱包。可重复调用。 |

失败结果的 `ok` 为 `false`，余额与登记保持原状。

| 失败码 | 条件 |
|---|---|
| `missing_field` | 缺少有 ID 的定义，或支付清单为空。 |
| `currency_already_declared` | 重复登记同一 ID。 |
| `currency_not_declared` | 入账或支付使用未登记的币种。 |
| `out_of_range` | 入账或扣款数量非正，或入账后的余额超出有符号 64 位整数范围。 |
| `insufficient_balance` | 某币种余额不足，`message` 包含币种 ID、请求金额和可用余额。 |
| `disposed` | 钱包释放后仍尝试登记、入账或支付。 |

宿主根据支付结果继续应用流程。余额副本用于运行时查询，既有 API、事件和存档协议均兼容。

`--suite=currency` 的 `F034-A1` 至 `F034-A3` 打印单币种拒绝、多币种整笔拒绝和成功精确扣减的实测值。
同套件的 `F034-D1` 至 `F034-D4` 验证反序请求的错误文本和三币种的全部六种请求顺序。`--suite=currency_source` 递归扫描 addon 的 GDScript 源码，检查显式声明为 `Array[StringName]` 的接收者是否直接调用 `.sort()`。
