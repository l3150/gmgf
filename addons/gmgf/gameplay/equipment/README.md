# F031 装备与装备槽

`GmgfEquipmentSet` 管理单个所有者的装备槽。调用方按需创建组件并注入同一所有者的 `GmgfAttributeSet`，在作用域结束或停用时调用 `dispose()`。操作在同一线程同步完成。组件依赖现有属性集、物品定义及 `GmgfResult`，由调用方负责背包物品的取得和归还。

`GmgfEquipmentDefinition` 继承 `GmgfItemDefinition`，可用相同的物品 ID 声明到背包。装备定义另含 `slot_type: StringName` 和 `bonuses: Dictionary[StringName, float]`。槽位和装备类型均由调用方声明。加成默认是空字典，有限的正数、负数及零均作为属性集的加算修改器。穿戴时复制装备 ID 和加成，运行时槽位由组件持有。

| 接口 | 行为 |
|---|---|
| `GmgfEquipmentSet.new(attributes: GmgfAttributeSet)` | 注入属性集。注入空引用时组件处于关闭状态。 |
| `declare_slot(slot_id: StringName, accepted_type: StringName) -> GmgfResult` | 声明一个初始为空的槽位，成功返回槽位 ID。两个参数必须非空。 |
| `equip(slot_id: StringName, definition: GmgfEquipmentDefinition) -> GmgfResult` | 类型精确匹配时穿戴装备或替换原装备。先校验新加成，再更新属性与槽位。 |
| `unequip(slot_id: StringName) -> GmgfResult` | 移除该槽位装备和对应修改器。属性集用当前基础值及剩余修改器重新计算派生值。 |
| `equipped_item(slot_id: StringName) -> StringName` | 返回装备 ID。未知或空槽位返回空 ID。 |
| `snapshot() -> Dictionary[StringName, StringName]` | 返回槽位到装备 ID 的独立副本，包含空槽位。 |
| `dispose() -> GmgfResult` | 移除组件的修改器，清空槽位，释放属性集引用并永久关闭。成功返回空值。重复调用安全。 |

成功的穿戴或脱下返回 `slot_id`、`old_item_id`、`new_item_id` 和 `attribute_changes`。装备 ID 为空表示对应时点槽位为空。变化明细按属性 ID 的字典序排列，记录每个受影响属性的 `attribute_name`、`old_value` 和 `new_value`，包含因钳制或相同加成而数值未变的属性。结果返回时，属性和装备槽都已更新。

每个所有者的属性集由一个装备组件管理装备加成。修改器 ID `equipment:<slot_id>` 由该组件保留。属性集以现有的逐属性、逐写入方式同步通知，在替换同一属性的加成时可先通知移除、再通知加入。属性回调期间，装备查询返回最近一次完成操作的槽位状态。调用方通过装备操作的返回值读取整次变化。

失败结果提供稳定的 `code` 和定位说明。类型不符返回 `slot_type_mismatch`，未知、重复、空槽位分别返回 `slot_not_found`、`slot_already_declared`、`slot_empty`。缺少必填字段返回 `missing_field`，空属性 ID 或非有限加成返回 `out_of_range`，未知属性和修改器 ID 冲突分别返回 `attribute_not_found` 和 `modifier_conflict`。装备写入期间重入、属性回调期间遇到属性集写入锁均返回可重试的 `busy`。关闭后写入返回 `disposed`，其他属性写入错误返回 `attribute_write_failed` 和原始错误号。

F031 使用现有属性、物品及结果契约。组件状态仅用于运行时查询。验收入口是 `--suite=equipment`，日志中的 F031-A1 至 A3 打印类型拒绝、属性还原和同槽替换的实际结果。
