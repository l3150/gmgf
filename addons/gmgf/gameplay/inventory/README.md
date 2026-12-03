# F030 背包与物品容器

`GmgfInventory` 为单个所有者维护有容量上限的物品堆叠。调用方按需创建容器、显式设置容量并声明物品定义。容器仅依赖核心 `GmgfResult`，通过调用方的实例所有权管理启用和释放。所有操作由调用方在同一线程同步执行。

## 配置与 API

| 接口 | 行为 |
|---|---|
| `configure(slot_capacity: int) -> GmgfResult` | 为单个实例一次性设置非负槽位容量，成功返回容量。每个堆叠占用一格。容量必须显式设置，零容量可声明物品。 |
| `declare(definition: GmgfItemDefinition) -> GmgfResult` | 复制物品定义的 `id: StringName` 和 `stack_limit: int`，成功返回 ID。ID 必须非空且在容器内唯一。堆叠上限为正整数，默认为 1。 |
| `add(item_id: StringName, amount: int) -> GmgfResult` | 整笔添加正整数数量。按槽位顺序填充同 ID 的已占槽位，再把新堆叠追加到末尾。成功返回添加数量。 |
| `remove(item_id: StringName, amount: int) -> GmgfResult` | 整笔移除正整数数量。从后向前扣减同 ID 的堆叠，移除空槽并保持其余槽位的相对顺序。成功返回移除数量。 |
| `capacity() -> int`、`used_slots() -> int`、`quantity(item_id: StringName) -> int` | 查询容量、当前占用格数和同 ID 的总数量。配置前或释放后返回 0。 |
| `snapshot() -> Array[Dictionary]` | 按槽位顺序返回运行时查询副本，条目包含 `item_id: StringName` 和 `quantity: int`。 |
| `dispose() -> void` | 永久关闭实例并清空堆叠及已复制的声明。可重复调用。 |

失败结果包含 `ok=false`、机器可读的 `code` 和可显示的 `message`，原库存保持原状。

| 失败码 | 条件 |
|---|---|
| `capacity_exceeded` | 添加请求需要的新槽位超过空闲槽位，说明中包含两项数量。 |
| `item_not_declared`、`item_already_declared` | 添加未声明的物品，或重复声明已有 ID。 |
| `item_not_found`、`insufficient_quantity` | 移除库存为零的物品，或移除数量超过现有库存。 |
| `out_of_range`、`missing_field` | 容量为负、堆叠上限或操作数量非正、添加后单品总量超出整数范围，或物品定义缺少 ID。 |
| `not_configured`、`already_configured`、`disposed` | 配置前尝试写入、重复配置，或释放后尝试配置或写入。 |

## 验收入口

`inventory` 套件的 F030-A1 至 A3 分别输出容量拒绝、堆叠跨格和移除缺项的实测值。套件也覆盖整笔拒绝、顺序重放、实例隔离和释放。
