# P8-04 音频与场景服务

## 音频服务

`GmgfAudioService` 按实例持有声道、总线音量、渐变和抢占计数。构造函数接受可选的 `GmgfAudioSink`。宿主实现 `play(id)`、`stop(id)`、`set_volume(bus, value)` 和 `set_muted(bus, muted)`。本服务驱动播放、停止和线性音量。

| 公共 API | 行为 |
|---|---|
| `set_budget(max_voices: int) -> Error` | 默认预算为 1。非正数返回 `ERR_INVALID_PARAMETER`。缩减时立即停止多余声道，先移除最低优先级，并列时先移除最早接纳的声道。预算缩减不计入播放抢占次数。 |
| `play_oneshot(id: StringName, priority: int = 0) -> Dictionary` | 接纳时返回 `ok=true`。预算满时，优先级严格高于当前最低值才接纳，先停止被替换的声道，再播放新请求。最低优先级并列时按接纳顺序选择。结果中的 `preempted` 为被替换的 ID，未替换时为空。空 ID 或未获接纳时返回 `ok=false`，不发 sink 命令。 |
| `active_voices() -> Array[Dictionary]`、`preemptions() -> int` | 返回按接纳顺序排列的独立 `{id, priority, seq}` 快照，或查询累计的播放抢占次数。每次接纳占用一个逻辑声道，直到被停止或替换。 |
| `set_bus_volume(bus: StringName, value: float) -> Error` | 空总线或非有限、超出闭区间 `[0, 1]` 的音量返回 `ERR_INVALID_PARAMETER`。有效设置结束该总线当前渐变并立即发送 `set_volume`。 |
| `fade(bus: StringName, to: float, seconds: float) -> int` | 从该总线的当前音量线性渐变。未设置的总线从 1.0 开始。新计划替换同一总线的旧渐变，各总线独立推进。时长为零时立即设置，负时长、非有限时长或无效目标返回句柄 0。 |
| `tick(delta: float)`、`cancel_fade(handle: int) -> bool` | 仅正数有限步长推进渐变。取消有效句柄时保留本次音量并返回 `true`。已完成、已取消或已被替换的句柄返回 `false`。 |
| `stop_all()`、`dispose()` | `stop_all` 按接纳顺序为每个声道发送一次 `stop` 并清空声道。释放时一并清理渐变和音量，释放 sink。释放后配置返回 `ERR_UNAVAILABLE`，播放和渐变请求被拒。 |

## 场景服务

`GmgfSceneService` 按实例持有一个单次计划和最近结束的结果。构造函数接受可选的 `GmgfSceneSink`。宿主实现 `fade(alpha)` 与 `swap_scene(target)`，并在交换失败时调用 sink 的 `on_swap_failed(reason)`。失败报告在 `swapping` 状态生效。宿主可在交换调用内报告，或在下一次正数步长使服务进入淡入前报告。

| 公共 API | 行为 |
|---|---|
| `plan(target: StringName, fade_out: float = 0.3, fade_in: float = 0.3) -> Error` | 在空闲时登记或替换目标和两段时长。空目标、负时长、非有限时长返回 `ERR_INVALID_PARAMETER`，保留原计划。正在过渡时返回 `ERR_BUSY`。 |
| `begin() -> Error` | 持有计划时从 `idle` 进入 `requesting`。非空闲返回 `ERR_BUSY`，没有计划返回 `ERR_UNCONFIGURED`。 |
| `tick(delta: float)`、`state() -> StringName` | 正数有限步长推进当前阶段。成功路径依次经过 `requesting → fading_out → swapping → fading_in → idle`。淡出时可见度从 1 到 0，进入 `swapping` 时交换一次。下次推进进入淡入，可见度从 0 到 1。交换失败时立即恢复可见度并返回空闲。 |
| `cancel() -> Error` | `requesting` 或 `fading_out` 可取消，淡出中取消会恢复可见度。空闲时返回 `ERR_DOES_NOT_EXIST`，交换或淡入中返回 `ERR_BUSY`。 |
| `result() -> Dictionary` | 返回最近完成、取消或失败的 `{ok, reason, target, elapsed}` 副本。成功的 `reason` 为空，取消时为 `cancelled`，交换失败保留宿主原因。耗时为两段淡变实际推进的总时长，超出该段的步长截断。首次过渡结束前原因是 `not_started`。 |
| `dispose()` | 清理未完成的计划和过渡。若已开始淡出，恢复可见度。断开失败通知并释放 sink。释放后规划、开始和取消返回 `ERR_UNAVAILABLE`。 |

## 宿主装配与回收

- 将 `GmgfAudioModule.manifest()`、`GmgfSceneModule.manifest()` 加入 Profile，并注册工厂。模块 ID 分别为 `service.audio.module`、`service.scene.module`。宿主启动后从入口解析 `service.audio`、`service.scene`。
- 工厂注入现有的 `GmgfServiceModuleRegistry` 和各自的可选 sink。空 sink 下两项服务照常判断和推进。服务由各自模块持有，由调用方驱动 `tick`。
- 两项服务各自支持 Profile overrides 禁用，互无模块依赖。停用时撤销登记并释放当轮服务。模块壳可再次激活，使用原注入配置创建新服务。释放模块壳时一并释放登记表和 sink。
- 此包新增两个可选模块及其公共 API，沿用现有宿主开关，无新增依赖或存档迁移。

## P8-04 交付记录

验证环境为 Windows 11 10.0.26300 和 Godot `4.5.stable.official.876b29033`。实现前 `svc_host` 未注册并退出 1，P8-03 的 `svc_io` 和聚合基线均退出 0。

```text
SUMMARY suite=svc_host pass=0 fail=1 skip=0
SUMMARY suite=svc_io pass=141 fail=0 skip=0
SUMMARY suite=all pass=2303 fail=0 skip=0
```

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=svc_host
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

四条门禁均退出 0，导入无错误或警告。聚合断言从 2303 增至 2451。聚合门禁结束后清理本轮基准归档，逐字节核对已恢复的 11 个既有基准文件。

```text
SUMMARY suite=svc_host pass=148 fail=0 skip=0
SUMMARY suite=all pass=2451 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

| 检查 | 实测 |
|---|---|
| 预算和抢占 | 预算 2 下同级第三个请求 `ok=false`，声道仍为 2，调用为 `play(one), play(two)`。优先级 5 在优先级 1、2 已占满时触发 `stop(two), play(high)`。随后同级请求 `ok=false`，抢占计数为 2 → 2。缩到 1 后，新高优先级请求触发 `stop(next), play(urgent)`。 |
| 音量和收尾 | `set_volume(master, 0.5)` 送达，1.5 返回 31。0.5 秒渐变的五个音量是 `[0.4, 0.3, 0.2, 0.1, 0.0]`。停止所有声道发送两个 `stop` 并清空列表。空 sink 时 `ok=true`，活动声道为 1。 |
| 场景过渡 | 状态为 `[requesting, fading_out, swapping, fading_in, idle]`，交换恰好 1 次，可见度为 `[1.0, 0.5, 0.0, 0.5, 1.0]`。空 sink 跑出相同状态序列。 |
| 场景错误和取消 | 非空闲 `begin()` 和交换中 `cancel()` 均返回 44。淡出中取消返回 0，回到 `idle`，没有交换调用。交换失败返回 `ok=false`、`reason=missing_destination`。步长 0 和 -0.1 均保持 `requesting`。 |
| 装配与释放 | 两项服务可从同一宿主入口解析，均可独立禁用。弱引用确认旧服务、sink 和登记表可释放，场景失败通知连接被撤销。 |
| D36 静态扫描 | 覆盖服务目录全部 19 个脚本。临时注入一个禁用字面量时，日志打印 `FAIL D36 res://addons/gmgf/core/service/scene/scene_sink.gd:23 命中 AudioServer`，套件退出 1。恢复源文件后扫描通过。 |

改动包括 `addons/gmgf/core/service/audio/`、`addons/gmgf/core/service/scene/`、`tests/unit/svc_host/` 和 `tests/support/svc_host_fixtures/` 下的脚本及 UID，`tests/run.gd` 的 `svc_host` 注册，本规格和模块索引。项目状态页位于任务允许路径之外，P8-04 状态记录在本规格。

本次验证覆盖锁定的 Windows 无头环境以及记录型 sink。其他平台、真实音频输出和真实场景加载未执行。P8-04 门禁通过，包内无未完成项及待决事项，下一入口是项目负责人复核本包。
