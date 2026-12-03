# F039 生成与波次

宿主为每次遭遇创建 `GmgfSpawn`，传入按顺序排列的 `GmgfSpawnWave` 和正整数在场上限 `max_active`。组件依赖 Godot 原生 `PackedScene` 和框架的通用 `GmgfResult`，由宿主在主线程显式启用和推进。宿主接管返回的未入树节点，负责设置位置、加入场景和销毁。跳过 `start()` 或执行 `dispose()` 后，推进返回空数组。

| 波次字段 | 约束 |
|---|---|
| `scene: PackedScene` | 必须可实例化，按只读资源共享。 |
| `count: int` | 本波要生成的单位数，默认 `1`，必须为正数。 |
| `delay_usec: int` | 本波开始前等待的整数微秒数，默认 `0`，必须非负。首波从启动开始等待，后续波次从前一波发完时开始等待。 |

`advance()` 按宿主提供的时间增加进度，到达等待边界时即可生成。同一次调用可以生成多个到期波次。满额时保留尚未生成的数量，到期后仍满额则丢弃超出的时间。退役或销毁在场单位后可用 `advance(0)` 继续生成到期的单位。最后一波发完时立即完成，宿主仍可退役尚在场的单位。

| API | 结果 |
|---|---|
| `start(waves: Array[GmgfSpawnWave], max_active: int) -> GmgfResult` | 处于 `IDLE` 时验证整份配置并复制波次字段。成功后进入 `RUNNING`，空计划直接进入 `COMPLETED`。再次启动前须释放本轮。 |
| `advance(delta_usec: int) -> GmgfResult` | 成功时 `value` 为按波次顺序排列的独立 `Array[Node]`。实例化失败时释放本次未交付的节点，并保留推进前的波次进度和倒计时。 |
| `release(unit: Node) -> bool` | 首次退役本轮在场单位返回 `true`，由宿主管理节点。已销毁的节点自动腾出名额。 |
| `state() -> State` | 查询 `IDLE`、`RUNNING` 或 `COMPLETED`。 |
| `wave_count() -> int`、`completed_waves() -> int` | 查询总波数及已发完的波数。 |
| `spawned_in_wave() -> int`、`remaining_usec() -> int` | 查询当前波已发数量及距离可生成的剩余等待时间。每发完一波，当前波已发数量清零。 |
| `active_count() -> int` | 查询尚未退役或销毁的已生成单位数。 |
| `dispose() -> bool` | 清空计划、场景资源引用、节点追踪及进度，回到 `IDLE`。已交付节点继续由宿主管理。 |

配置缺少波次或场景时返回 `missing_field`，数量、上限和时间超界时返回 `out_of_range`，场景无法实例化时返回 `invalid_scene`。重复启动或从实例化过程重入 `advance()` 返回 `invalid_state`。实例化过程中重入 `release()` 或 `dispose()` 返回 `false`。现有玩法调用、事件、存档格式和宿主配置兼容。

运行 `--suite=spawn` 复核 `F039-A1` 生成量和在场上限、`F039-A2` 间隔及 `F039-A3` 完成状态。套件也验证显式时间推进、共享定义隔离与释放。
