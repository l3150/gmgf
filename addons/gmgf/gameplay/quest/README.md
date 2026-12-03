# F035 任务与条件

宿主按需为每个所有者的每条任务创建一个 `GmgfQuest`，在同一线程调用。组件依赖 Godot 的 `Resource`、`RefCounted` 和信号，可独立装配。宿主负责转发已提交的领域事实，启用时创建并接线，停用时解除自己的接线并调用 `dispose()`。

`GmgfQuestDefinition` 提供稳定 ID、`repeatable`（默认关闭）和至少一个 `GmgfQuestObjectiveDefinition`。同一任务的目标 ID 必须唯一。每个目标匹配一个非空事件名和可选的对象 ID。对象 ID 留空时匹配该主题下的任意对象。目标数量为正整数，默认为 1。配置成功后，任务使用复制的标量配置和独立进度。

| API | 行为 |
|---|---|
| `configure(definition: GmgfQuestDefinition) -> Error` | 核对整份定义后进入 `AVAILABLE`。空定义、必填字段缺失、目标 ID 重复或数量非法返回 `ERR_INVALID_PARAMETER`，可修正后重试。重复配置返回 `ERR_ALREADY_IN_USE`。 |
| `accept() -> Error` | 从 `AVAILABLE` 进入 `ACTIVE`。进行中或已完成时返回 `ERR_BUSY`。 |
| `report_event(event_id: StringName, event_name: StringName, subject_id: StringName = &"", amount: int = 1) -> Error` | 接收事实，给每个匹配的未达标目标增加数量，最多增加到各自目标值。全部达标后同步进入 `COMPLETED`。空事件 ID、空事件名或非正数量返回 `ERR_INVALID_PARAMETER`。已计数事件重报和进行中的无匹配事件均返回 `OK`。新事件在可接取或已完成时返回 `ERR_BUSY`。 |
| `state() -> State`、`progress(objective_id: StringName) -> int` | 查询当前状态和指定目标的进度。未知目标返回 0。 |
| `reset() -> Error` | 已完成的重复任务清零全部目标，回到 `AVAILABLE`。一次性任务返回 `ERR_UNAVAILABLE`。重复任务尚未完成或正在通知时返回 `ERR_BUSY`。 |
| `completed(quest_id: StringName)` | 每轮完成时同步发送一次。监听器可以读取已提交的状态与进度。 |
| `dispose() -> Error` | 清除目标、计数记录和信号连接，永久进入 `DISPOSED`。可重复调用。完成通知期间返回 `ERR_BUSY`。 |

`accept()`、`report_event()`、`reset()` 在配置前返回 `ERR_UNCONFIGURED`。释放后，配置和上述写入均返回 `ERR_UNAVAILABLE`，进度查询返回 0。

事件 ID 由宿主按事实分配，同一事实的每次投递使用相同 ID。ID 在单个任务实例的寿命内唯一。使用事件总线时，宿主从载荷取稳定 ID。总线每次发布都会产生新序号。组件仅记录改变了进度的 ID，重置时保留这些 ID，防止旧事实在再次接取后计入。记录随实例寿命中已计数的不同事实数量增长，释放时全部清除。宿主负责奖励、展示和持久化。现有事件及存档协议继续适用。

`--suite=quest` 的 F035-A1 至 F035-A3 依次打印自动完成、同一事实重复投递和重置后可接取的实测值。
