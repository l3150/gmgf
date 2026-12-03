# F038 制作与配方

宿主传入 `GmgfRecipeDefinition` 和已配置的 `GmgfInventory`，在背包所属线程同步调用 `GmgfCrafting.craft(recipe, inventory) -> GmgfResult`。宿主按需调用以启用制作。配方仍由宿主持有，库存由背包持有。调用结束即释放临时引用，模块无独立生命周期。

| 配方字段 | 约束 |
|---|---|
| `ingredients: Dictionary[StringName, int]` | 至少一种材料。每个键为非空的物品 ID，每个值为本次需要的正整数数量。 |
| `product_id: StringName` | 一个非空的产物 ID，须在接收产物的背包中声明。可与材料共用 ID。 |
| `product_quantity: int` | 产物的正整数数量，默认 `1`。 |

一次调用执行一次配方。先核对制作前库存，再按材料 ID 的文本字典序扣料，最后按背包的堆叠和槽位规则入库。扣料腾出的槽位可用于产物。`ok=true` 时，`value` 为独立的 `Dictionary[StringName, int]`，包含产物 ID 和本次入库数量。宿主可据此更新表现或发布通知。

| 失败码 | 行为 |
|---|---|
| `missing_field` | 配方、背包、材料表或物品 ID 缺失。 |
| `out_of_range` | 材料或产物数量非正，或背包中的产物总量将超出整数范围。 |
| `insufficient_materials` | 以制作前库存计算全部缺口，背包保持原样。`value` 为独立的 `Dictionary[StringName, int]`，只含不足的物品 ID 及其差额。`message` 按 ID 的文本字典序列出缺口。 |
| `capacity_exceeded`、`item_not_declared` | 背包拒绝产物入库，本次扣料同步撤销，保留原物品数量和槽位顺序。 |
| `inventory_restore_failed` | 恢复步骤违背背包公共操作契约时报告原始拒绝及恢复失败原因。 |

制作依赖现有的背包 `quantity()`、`snapshot()`、`remove()` 和 `add()` 以及 `GmgfResult`。背包的叠放与逆序移除规则支持重放已变化的槽位。调用方遵循背包的单线程写入约定。既有调用、事件和存档协议兼容。

运行 `--suite=crafting` 复核 `F038-A1`、`F038-A2` 和 `F038-A3`。套件同时验证槽位恢复、修正后重试、数量溢出和引用释放。
