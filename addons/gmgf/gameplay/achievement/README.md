# F040 成就与统计

宿主为每个统计所有者创建一个 `GmgfAchievement`，在同一线程配置和调用。每个 `GmgfAchievementDefinition` 有非空且唯一的成就 `id: StringName`、非空的 `statistic_id: StringName` 和正整数 `threshold`，阈值默认 `1`。配置会复制定义的字段，同一个统计 ID 可关联多个成就。组件依赖 Godot 原生 `Resource`、`RefCounted` 和信号。宿主按需接线，可用 F005 总线转发已提交的解锁通知。

| API | 行为 |
|---|---|
| `configure(definitions: Array[GmgfAchievementDefinition]) -> Error` | 原子验证并启用。空列表启用纯统计。配置非法返回 `ERR_INVALID_PARAMETER`，可以重试。配置成功后再次调用返回 `ERR_ALREADY_IN_USE`。 |
| `increment(statistic_id: StringName, amount: int = 1) -> Error` | 累加非空统计 ID 的正整数增量。每次成功调用计入一次，宿主负责避免重复输入。空 ID 或非正增量返回 `ERR_INVALID_PARAMETER`，超过 64 位有符号整数上限返回 `ERR_PARAMETER_RANGE_ERROR`。 |
| `count(statistic_id: StringName) -> int` | 查询计数，缺省为 `0`。 |
| `is_unlocked(achievement_id: StringName) -> bool` | 已登记且对应计数达到阈值时返回 `true`。 |
| `unlocked(achievement_id: StringName)` | 成功累加从阈值以下跨至阈值或以上时同步通知一次。计数先提交，一次累加命中的多个成就按定义顺序通知。后续累加保持达成状态。 |
| `snapshot() -> Dictionary` | 返回独立的纯数据副本，形状为 `{"counters": [{"id": "stat", "count": 3}]}`，行按统计 ID 的字符串字典序排列。零计数通过缺省表达。 |
| `restore(checkpoint: Dictionary) -> Error` | 整体替换计数并静默恢复达成状态。空列表会清除计数。快照行须含非空 `String` ID 和正 `int`，重复 ID 或非法行返回 `ERR_INVALID_DATA`，旧状态保留。 |
| `dispose() -> Error` | 清除配置、计数和信号连接，永久关闭该实例。可重复调用。 |

省略配置即可停用功能。配置前，累加和恢复返回 `ERR_UNCONFIGURED`。释放后，配置、累加和恢复返回 `ERR_UNAVAILABLE`，查询返回空状态。通知期间，累加、恢复和释放返回 `ERR_BUSY`。宿主在释放时还应解除自己建立的外部订阅。

快照以计数为准。宿主用同一套成就定义加载检查点，可将快照作为现有 `GmgfSaveManager` 的模块数据保存。倒回阈值以下的检查点也会倒回达成状态，后续重新达标时再次通知。宿主负责定义版本、存档位置及跨检查点仍需保留的外部奖励记录。

运行 `--suite=achievement` 复核 `F040-A1` 单次解锁、`F040-A2` 未达阈值及 `F040-A3` 快照恢复。套件同时检查存档整数保真、重入、失败原子性与引用释放。
