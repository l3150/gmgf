# 游戏标签管理（F020）

`GmgfTagRegistry` 持有标签定义，`GmgfTagSet` 持有单个对象的运行时挂载。调用方按需创建注册表，并给每个需要标签的对象显式注入同一注册表。各集合独立应用互斥约束。调用方决定哪些标签和互斥组可用。模块依赖 Godot 的 `RefCounted` 与 `GmgfResult`，按需实例化即启用。

| API | 行为 |
|---|---|
| `GmgfTagRegistry.register_tag(tag_id: StringName, group_id: StringName = &"") -> GmgfResult` | 注册定义，成功值为标签 ID。标签和非空组名由一或多个以 `.` 相隔的标识符组成，区分大小写。默认空组表示可与任意不同标签共存。重复定义返回 `duplicate_tag` 并保留原定义，无效 ID 返回 `invalid_tag` 或 `invalid_group`。 |
| `GmgfTagRegistry.exclusive_group(tag_id: StringName) -> GmgfResult` | 成功值为显式组名或空名，未注册返回 `unknown_tag`。 |
| `GmgfTagSet.new(registry: GmgfTagRegistry)` | 创建空集合，持有注入的注册表引用。传入 `null` 时，写入返回 `disposed`。 |
| `attach(tag_id: StringName) -> GmgfResult` | 挂载已注册的标签。成功值为标签 ID，重复挂载返回 `already_attached`，同一集合已有相同非空组的成员时返回 `exclusive_conflict`。互斥组按定义显式指定，独立于标签层级。 |
| `detach(tag_id: StringName) -> GmgfResult` | 移除显式挂载并释放组占用。成功值为标签 ID，未挂载返回 `not_attached`。 |
| `has_exact(tag_id: StringName) -> bool` | 查询指定标签是否显式挂载。 |
| `matches(query_id: StringName) -> bool` | 查询指定标签或其任意后代是否挂载。按 `.` 分段匹配，允许查询未注册的祖先。 |
| `tag_ids() -> Array[StringName]` | 按成功挂载顺序返回显式标签的数组副本。 |

`GmgfTagSet.dispose()` 清空挂载、释放注册表引用并永久关闭写入。`GmgfTagRegistry.dispose()` 清空定义并永久关闭定义查询和注册，仍持有它的集合可查询和移除已有挂载。两种 `dispose()` 均可重复调用。调用方在对象结束时释放集合，在定义作用域结束时释放注册表。标签定义和挂载均为内存状态。

`tags` 套件的 `F020-A1`、`F020-A2`、`F020-A3` 分别覆盖重复注册、层级查询和同组互斥。释放测试通过弱引用检查集合释放前后的注册表存活情况。
