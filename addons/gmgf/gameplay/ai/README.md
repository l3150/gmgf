# F042 感知快照与决策节流

宿主为每个独立决策者按需创建 `GmgfAiDecision`，在同一线程装配和推进。组件依赖 Godot `RefCounted`、Phase 5 的 `GmgfBehaviorTree` 和 `GmgfResult`。宿主采集感知数据并传入单调的整数微秒时间。树节点只从黑板读取感知，根据宿主规则选择稳定的决策 ID。宿主接收返回值后可执行选中的行动。

| API | 行为 |
|---|---|
| `configure(root: GmgfBTNode, interval_usec: int) -> GmgfResult` | 安装独占的行为树根并启用组件。`interval_usec` 是两次决策启动之间的最短时长，`0` 关闭节流。空根或负间隔返回 `invalid_configuration`，装配失败时透传原树的错误码。配置失败可重试，已配置返回 `already_configured`。 |
| `advance(now_usec: int, perception: Dictionary) -> GmgfResult` | 首次调用立即启动决策。到达间隔后，启动新决策并复制当前感知。节流期间返回成功且 `value == null`。上次返回 `RUNNING` 时，继续推进原黑板和快照，直至取得终态。每次调用最多推进树一次。 |
| `dispose() -> Error` | 卸下树、释放节点和回调引用、清空黑板并永久关闭组件。可重复调用。同步回调内调用返回 `ERR_BUSY`，在回调结束后可重试。 |

### 感知与黑板

叶子通过 `context[GmgfAiDecision.PERCEPTION]` 读取快照，保留该键供组件使用。支持文本键 `String` 或 `StringName` 的字典、数组以及 `null`、布尔值、整数、有限浮点数和文本值，容器嵌套最多 32 层。字典和数组逐层复制并设为只读。宿主可以继续修改采集数据。续跑期间仍读取首次启动的快照。叶子可在黑板写入本次决策的临时进度，终态后组件清空黑板。

`advance()` 在未配置、已释放或树回调重入时分别返回 `unconfigured`、`disposed` 或 `decision_busy`。负时间、时间倒退和启动时的非法感知分别返回 `invalid_time` 或 `invalid_perception`。这些失败保留上一次成功推进的状态。节流跳过时仍会记录收到的时间，用于后续单调性检查。

### 决策记录

每次实际推进返回独立的字典值，字段为 `started_at_usec`、`tick_at_usec`、`status` 和 `decision_id`。`status` 沿用 `GmgfBTStatus`。`RUNNING` 的 ID 为空。终态时可通过 `context[GmgfAiDecision.DECISION_ID]` 返回 `StringName` 或 `String`，未填写时为空字符串名。非法 ID 返回 `invalid_decision_id`，已经执行的推进计入节流。宿主可以按顺序保存并播放记录，原生 `var_to_bytes()` 和 `bytes_to_var()` 可保留字段类型。记录存储、行动执行和行为树回调的确定性由宿主负责。

用 `--suite=ai` 复核 `F042-A1` 感知快照隔离、`F042-A2` 节流期间跳过和 `F042-A3` 决策结果记录及恢复。
