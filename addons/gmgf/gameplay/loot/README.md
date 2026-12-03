# F033 掉落与奖励

宿主为每张掉落表创建一个 `GmgfLoot`，注入 `GmgfRandomService`。表和条目是可共享的 `Resource`，组件配置时复制稳定物品 ID、数量和权重。组件由宿主按需启用，在同一线程同步抽取。宿主可以把结果条目的 `item_id` 和 `quantity` 传给 `GmgfInventory.add()`，并按该容器的结果处理容量和物品声明。

`GmgfLootTableDefinition.entries` 默认为空数组。每个 `GmgfLootEntry` 提供 `item: GmgfItemDefinition`、正整数 `quantity`（默认 `1`）、`guaranteed`（默认 `false`）和 `weight`（默认 `1.0`）。必掉条目的权重被忽略。可选条目接受有限的非负权重，其中 `0.0` 禁用该条目。

| 接口 | 行为 |
|---|---|
| `configure(definition: GmgfLootTableDefinition, random: GmgfRandomService) -> Error` | 一次性配置表和随机流。空表有效。缺少定义、随机流、条目或物品定义，物品 ID 为空、数量非正或可选权重非法时，返回 `ERR_INVALID_PARAMETER`，修正后可重试。已配置实例返回 `ERR_ALREADY_IN_USE`，已释放实例返回 `ERR_UNAVAILABLE`。 |
| `roll() -> Array[Dictionary]` | 按声明顺序返回全部必掉条目，再按相对权重抽取至多一个可选条目并追加。每个条目包含 `item_id: StringName` 和 `quantity: int`，同 ID 的多个条目各自保留。返回的数组和条目独立可修改。空表、未配置及释放后返回 `[]`。 |
| `dispose() -> void` | 清空配置、移除对借用随机服务的引用并永久关闭抽取器。重复调用安全，宿主持有的随机服务可继续使用。 |

每次抽取使用同一配置，已选条目可以再次命中。存在有效可选项时消耗一个随机字。没有有效可选项时保持随机流状态。随机服务先于组件释放时，抽取仍返回必掉项。相同掉落定义、Godot 版本和随机流状态可重现相同结果。宿主可用 `GmgfRandomService.snapshot()` 与 `restore()` 重放。新增接口使用运行时数据，兼容既有调用与存档。

使用 `--suite=loot` 复核。`F033-A1` 打印必掉条目和数量，`F033-A2` 打印两个同种子随机流的完整掉落序列，`F033-A3` 打印空表配置与两次空抽结果。
