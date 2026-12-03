# 操作请求协议（F019）

`GmgfCommandQueue` 负责校验请求结构、按提交顺序交付命令和保留诊断。调用方拥有队列，在自己的同步执行路径上显式调用 `tick()`，并在结束时释放队列。每个队列有独立的序号和诊断，可按会话或玩法域直接创建；按需实例化即启用。队列仅依赖 `GmgfResult`，不需要模块清单、配置或场景树。

| API | 行为 |
|---|---|
| `GmgfCommand.new(action, submitter, target)` | 三个参数均为 `StringName`，分别指定操作、提交者与目标的稳定 ID。 |
| `submit(command: GmgfCommand) -> GmgfResult` | 提交时复制三个 ID。空命令返回 `invalid_command`，任一 ID 为空或全是空白时返回 `missing_field`，消息中标出字段。失败不入队。成功的 `value` 为提交序号，从 1 起按提交尝试递增。 |
| `tick(consume: Callable) -> GmgfResult` | 同步逐条交付本次 tick 开始前已入队的命令。消费者接收一个 `GmgfCommand` 并返回 `GmgfResult`。`value` 为交付次数，包含消费者已拒绝的命令。交付后记录消费者结果码，返回类型错误记为 `invalid_consumer_result`。已交付命令不自动重试。 |
| `pending_count() -> int` | 返回尚未交付的命令数。 |
| `diagnostics() -> Array[Dictionary]` | 按发生顺序返回最近 32 条记录的独立副本。字段为 `sequence`、`action`、`submitter_id`、`target_id`、`stage` 和 `code`。阶段为 `accepted`、`rejected` 或 `consumed`，同一提交的记录共享序号。 |
| `dispose() -> void` | 永久关闭当前实例并清空待处理命令和诊断。可重复调用。关闭后的 `submit()` 与 `tick()` 返回 `disposed`。 |

消费者内新提交的命令在下一次 tick 交付，嵌套 tick 返回 `busy`。消费者不可调用或参数个数不等于 1 时返回 `invalid_consumer`，尚未交付的命令保留原顺序。消费者内释放队列会中止本次批次，外层 tick 返回 `disposed`。消费者仅在 tick 调用期间被使用。

操作是否受支持、ID 的解析和领域规则由调用方处理。消费者可以显式调用领域 API，领域所有者可以在操作提交后发出结果通知。命令和诊断均为运行时数据。

仓库测试套件 `command` 中，断言前缀 `F019-A1` 对应提交校验，`F019-A2` 对应 FIFO 与重入，`F019-A3` 对应身份诊断。
