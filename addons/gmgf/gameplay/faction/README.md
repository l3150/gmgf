# F041 阵营与关系

宿主为每个需要独立关系状态的世界按需创建 `GmgfFaction`，在同一线程配置和调用。宿主将阵营 ID 登记为 F020 `GmgfTagRegistry` 中的标签，并显式注入该注册表。关系按完整 ID 和方向保存。标签层级、互斥分组和同阵营都采用同样的精确配对规则。依赖为 Godot 的 `RefCounted`、F020 标签注册表和 `GmgfResult`。

| API | 行为 |
|---|---|
| `configure(registry: GmgfTagRegistry, minimum: int, maximum: int) -> Error` | 启用空关系表。区间包含上下限和中立值 `0`。空注册表或区间排除 `0` 时返回 `ERR_INVALID_PARAMETER`，可重试。重复配置返回 `ERR_ALREADY_IN_USE`，释放后返回 `ERR_UNAVAILABLE`。 |
| `set_relation(source_id: StringName, target_id: StringName, value: int) -> GmgfResult` | 写入指定方向，返回钳制后存储的整数。两个 ID 均须已登记。未登记或空 ID 直接返回 F020 的 `unknown_tag`，注册表或关系表已释放时返回 `disposed`。未配置时返回 `unconfigured`。失败时保留已有数据。 |
| `get_relation(source_id: StringName, target_id: StringName) -> int` | 读取指定方向，缺省为中立值 `0`。未配置或释放后同样返回 `0`。若宿主先释放注册表，已经写入的关系仍可读到关系表释放时。 |
| `GmgfFaction.is_hostile(relation: int, hostile_below: int) -> bool` | 纯比较。关系值严格低于宿主给定的阈值时返回 `true`，等于阈值时返回 `false`。使用 `GmgfFaction.is_hostile(factions.get_relation(source_id, target_id), threshold)` 判定指定方向。 |
| `dispose() -> void` | 清空所有关系，解除注册表引用并永久关闭实例。可重复调用。注册表继续由宿主管理。 |

省略创建或配置即可停用组件。关系值为内存状态，宿主负责配置上下限和敌对阈值。该组件可独立接入现有宿主，兼容已有 API、事件及存档协议。

运行 `--suite=faction` 复核 `F041-A1` 双向独立、`F041-A2` 上下限钳制和 `F041-A3` 随关系变化的敌对判定。额外断言覆盖配置失败、边界、隔离和释放。
