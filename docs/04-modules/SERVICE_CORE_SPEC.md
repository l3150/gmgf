# P8-01 确定性服务

## 随机服务

`GmgfRandomService` 持有独立的 Godot `RandomNumberGenerator`。每个实例拥有自己的种子、随机状态和整数记录。缺省种子为 0。

| 公共接口 | 行为 |
|---|---|
| `new(seed_value: int = 0)`、`seed_with(seed_value: int)` | 播种并重置消耗计数和记录。 |
| `next_int(min_incl: int, max_incl: int) -> int` | 支持 GDScript 64 位整数的闭区间，倒序端点自动交换。相等端点直接返回。 |
| `next_float() -> float`、`chance(p: float) -> bool` | 浮点抽样范围为 `[0, 1)`。非正概率及 NaN 返回 `false`，不小于 1 返回 `true`，这些边界不消耗随机状态。 |
| `range_float(a: float, b: float) -> float` | 从两个有限端点之间抽取。倒序端点自动交换，相等端点直接返回，非有限端点返回 0。 |
| `pick(array: Array) -> Variant` | 空数组返回 `null`，单项数组直接返回该项。 |
| `pick_weighted(entries: Array[Dictionary]) -> Variant` | 从带 `value` 和有限正数 `weight` 的项中按权重选择。零权重、无效项和缺失字段会跳过。没有有效项时返回 `null`，消耗计数不变。 |
| `snapshot() -> Dictionary`、`restore(saved: Dictionary) -> Error` | 快照复制 `seed`、`state`、`draws`、`results`。按种子、状态的顺序恢复，计数和整数记录也回到快照位置。非法结构返回 `ERR_INVALID_DATA`，保持原状态。 |
| `replay_log() -> Array[int]`、`replay(record: Array[int]) -> bool` | 记录只包含 `next_int()` 的结果，导出的是副本。使用相同种子或快照按原顺序重跑全部调用，再用 `replay(record)` 比较记录。校验本身没有消耗。 |
| `draws() -> int` | 返回当前随机流自播种以来累计消耗的 32 位随机字数。恢复快照时从记录的计数继续，宽区间和拒绝采样可能消耗多字。 |
| `dispose()` | 释放随机发生器并清空记录。重复释放安全，旧实例无法恢复，调用 `restore()` 返回 `ERR_UNAVAILABLE`。 |

重放按锁定的 Godot 4.5 版本及相同调用参数验证。快照是同版本运行时值，整数结果记录随 `next_int()` 调用增长，播种或释放时清空。

## 时间服务

`GmgfTimeService` 由调用方推进。游戏时间以秒为单位，从 0 起步。真实时间沿用注入时钟的时间基准，缺省基准为 `Time.get_ticks_usec()`。

| 公共接口 | 行为 |
|---|---|
| `new(clock: Callable = Callable())`、`set_clock(clock: Callable) -> Error` | 时钟为无参 Callable，返回微秒整数。传入空 Callable 使用默认时钟。设置时不读取时钟，非法 Callable 返回 `ERR_INVALID_PARAMETER`。 |
| `real_time() -> float`、`clock_calls() -> int` | 读取时钟并将微秒换算为秒，暂停和倍速不影响读数。计数累计实际读取次数，换钟保留计数。失效时钟、非法返回值及释放后读数为 0。 |
| `advance(delta_sec: float) -> Error`、`game_time() -> float` | 显式推进，游戏时间增量为 `delta_sec * scale`。推进过程不采样时钟。负数、非有限进量或溢出返回 `ERR_INVALID_PARAMETER`。 |
| `pause()`、`resume()`、`is_paused() -> bool`、`set_scale(value: float) -> Error` | 暂停冻结游戏时间及两类计时器。恢复后从原游戏时间继续。倍速缺省为 1，非正或非有限的值返回 `ERR_INVALID_PARAMETER`，保留已设倍速。 |
| `after(sec: float, callback: Callable) -> int`、`every(sec: float, callback: Callable) -> int` | 登记无参回调，生成实例内唯一的正整数句柄。单次时长可为 0，周期须为正。非法时长、回调或超出浮点可表示范围时返回 0。 |
| `cancel(handle: int) -> bool`、`pending() -> int` | 取消仍有效的句柄并返回是否删除。待触发数量包含仍有下一次的周期计时器。单次计时器在进入回调前即移除。 |
| `dispose()` | 清空待触发计时器，释放时钟与回调引用，使旧句柄永久失效。重复释放安全。 |

每次推进先提交游戏时间，再按截止时间补发已到期的计时器，同一截止时间按句柄递增处理。周期从上次截止时间计算下次截止时间，按浮点游戏时间比较。无法表示更晚截止时间时结束该周期。回调创建的计时器以已提交的游戏时间为起点，从下一次 `advance()` 起参与派发。允许 `advance(0.0)` 派发已经到期的任务。单个服务的回调嵌套深度上限是 **1**，回调内再次 `advance()` 返回 `ERR_BUSY`。回调内取消、暂停或释放立即作用于后续派发。

## 宿主装配和所有权

- 通过 `GmgfRandomModule.manifest()` 和 `GmgfTimeModule.manifest()` 取得供 Profile 使用的清单。清单 ID 为 `service.random.module` 和 `service.time.module`。消费者在 `requires` 使用 `service.random` 或 `service.time`，宿主据此向工厂注入实例。
- 宿主工厂给两个模块壳注入 `GmgfServiceModuleRegistry`。它继承 `GmgfServiceRegistry`，提供按名称和实例匹配的 `unregister()`。工厂也可注入初始种子或时钟。模块激活时登记，宿主沿用 `services()` 核对清单并在启动成功后统一发布。
- Profile 可独立禁用两个模块。停用只撤销本模块的登记并释放当前服务。重复登记返回原登记错误，原有服务仍有效。释放模块时还清除登记表和时钟引用。两个服务各自持有状态，无相互依赖。

## P8-01 交付记录

状态为门禁通过，待项目负责人复核。环境为 Windows NT 10.0.26300.0、Godot `4.5.stable.official.876b29033`。开工前同一环境运行独立套件与全量门禁，确认新增套件尚未注册，Phase 7 基线全绿。

```text
SUMMARY suite=svc_core pass=0 fail=1 skip=0
SUMMARY suite=all pass=1901 fail=0 skip=0
```

基线退出码依次为 1、0。交付复测使用以下命令，四条均退出 0。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=svc_core
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

```text
SUMMARY suite=svc_core pass=126 fail=0 skip=0
SUMMARY suite=all pass=2027 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

| 检查 | 实测 |
|---|---|
| 同种子 100 次整数重放 | 两组相同，前十个均为 `[5, 4, 2, 5, 6, 6, 1, 3, 2, 3]` |
| 不同种子 | 前五个为 `[5, 4, 2, 5, 6]` 和 `[1, 5, 6, 1, 3]` |
| 快照前后续取 | 两组均为 `[3, 5, 3, 2, 6]` |
| 固定种子的 1000 次闭区间抽样 | 最小 0、最大 100，覆盖 101 个不同整数，达到 90 的门槛 |
| 权重 `[1, 3]` 抽取 10000 次 | 25.20% / 74.80%，符合 ±3 个百分点容差 |
| 随机字消耗 | 单字、双字、全宽、浮点各抽一次共 6 字，拒绝采样另与原生状态对照 |
| 显式推进和暂停 | `clock_calls=0`。游戏秒数为 1、1、2，暂停期间真实时间从 2 秒到 12 秒 |
| 倍速与非法输入 | 两倍速推进 1 秒增加 2 秒，零和负数均返回 `ERR_INVALID_PARAMETER`（31） |
| 单次和周期计时 | 单次三阶段累计触发数 0、1、1，0.5 秒周期推进 1.6 秒触发 3 次 |
| 取消与嵌套 | 待触发数从 2 到 1 再到 0。嵌套实测深度 1，与上限一致 |
| 释放与宿主 | 弱引用证实释放 RNG、时钟和回调捕获对象，旧句柄失效。宿主启动后能解析并向消费者注入两项服务，分别关闭任一模块也能正常启停 |

首次释放测试的登记栈帧仍持有临时 Callable，弱引用检查失败。改用独立栈帧构造夹具，返回后由服务持有捕获对象，原有释放前后断言均通过。全量套件中的 P1 引擎探针和故障注入照常输出预期诊断。全量测试写入的基准归档已移到临时目录，原有基准文件已还原。

改动包含随机和时间两组服务脚本与模块壳、`service_module_registry.gd`、`tests/unit/svc_core/` 下三份测试脚本及对应的 Godot UID。`tests/run.gd` 增加 `svc_core` 注册，模块索引指向本契约。模块使用既有 Profile 开关和宿主 API，无新增第三方依赖或存档协议变更。

P8-01 未完成项和待决事项均为无。跨引擎版本快照和其他平台未验证。下一入口为项目负责人使用上面的门禁命令复核 P8-01。
