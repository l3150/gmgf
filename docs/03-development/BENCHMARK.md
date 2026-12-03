# GMGF 性能基准

## 复测

在仓库根目录用 PowerShell 依次执行。每次 CLI 运行按项打印 `BENCH` 行，并写入 [latest.json](../evidence/bench/latest.json) 及同内容的 UTC 时间戳快照 `YYYYMMDD-HHMMSS.json`。独立 `bench` 和聚合 `all` 都会各启动两个无头基准进程，每次运行都会更新报告。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tools/bench.gd
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=bench
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

每项执行三轮，以 `Time.get_ticks_usec()` 记录耗时，取中位数。JSON 的 `ms` 是一轮的总时间，`per_op_us` 是该轮每次操作的平均微秒数。普通夹具装配和临时文件清理在计时之外。冷启动包含读取 Profile、宿主配置、预检与五模块启动，Profile 绕过 Godot 资源缓存，系统文件缓存照常工作。

## 本机实测

环境为**这台机器 + Godot 4.5 + 无并发负载**。命令串行执行，测量期间没有并行运行其他基准或施加压力负载。机器使用 AMD Ryzen 5 5600（6 核、12 线程）、Windows 11 专业工作站版（10.0.26300）、NTFS 和 Godot `4.5.stable.official.876b29033`。这些数字受机器、系统缓存、存储和后台活动影响，不能直接搬到别的机器。对照历史快照时应保持引擎、夹具、迭代数和负载条件一致。

下表取自全量门禁的第二次基准，采集于 2026-12-03 10:12:17 UTC。 [原始快照](../evidence/bench/20261203-101217.json)

| 指标 | 一次操作 | 每轮次数 | 中位数（ms） | 每次（µs） |
|---|---|---:|---:|---:|
| `host_start` | 读取五模块 Profile，装配新宿主并 `start()` | 1 | 0.78 | 776.00 |
| `service_resolve` | 用 `GmgfServiceRegistry.get()` 查询已登记对象 | 100000 | 67.32 | 0.67 |
| `event_publish` | 发布一条空载荷事件并同步交给一名订阅者 | 100000 | 669.10 | 6.69 |
| `fsm_tick` | 在两个状态间通过 `request()` 与 `flush()` 切换一次 | 100000 | 7385.69 | 73.86 |
| `hfsm_convert` | 根机请求触发器，由两层 HFSM 的内层优先转换 | 10000 | 1085.25 | 108.53 |
| `parallel_tick` | 为两个已启动的状态域各推进一次 | 10000 | 445.86 | 44.59 |
| `stack_push_pop` | 压入覆盖状态再弹出，恢复原栈顶 | 10000 | 850.82 | 85.08 |
| `bt_tick` | 推进七层 Sequence 加一个 Action 的八层行为树 | 10000 | 162.42 | 16.24 |
| `data_load` | 重读一份 JSON、校验顶层 Schema 和 1000 条整数定义 | 100 | 65.00 | 650.01 |
| `save_roundtrip` | 把单模块快照写入新槽位，再读取并核对值 | 100 | 329.92 | 3299.23 |
| `inspector_record` | 在模块上下文中追加一条 `GmgfDiagnostic`，保留最近 32 条 | 100000 | 230.43 | 2.30 |

`data_load` 每次只清除本夹具的加载缓存，整个 1000 条批次计为一次操作。`save_roundtrip` 在隔离的 `user://` 临时目录读写真实文件，新槽位走首次写入路径。表中的 `inspector_record` 是 P7-01 的诊断列表负载，真实 model 的数据见本页 P7-02 结果。

## 上限为什么分档

纯内存逻辑沿用 D33 的 500 µs 宽松上限。批量解析、校验和磁盘 I/O 的单次操作成本更高，P7-01F 按操作类型设置上限，用来发现明显退化。

| 操作 | 每次耗时上限 | 依据 |
|---|---:|---|
| 纯内存逻辑 | 500 µs | 查询、事件派发和状态推进等内存操作 |
| `data_load` | 5,000 µs | 读取 JSON，解析并校验 1,000 条定义 |
| `save_roundtrip` | 20,000 µs | 写临时文件、提交存档、读回及校验的磁盘 I/O |
| `host_start` | 仅记录 | 冷启动包含资源读取和装配，缓存状态会影响耗时 |

有上限的操作须严格低于对应值。断言日志打印实际使用的上限，每轮 `BENCH_GATE` 打印最慢门禁项的名称和耗时，另列冷启动耗时。

本机一次 `save_roundtrip` 约 2.6 ms。90 fps 的单帧预算约 11 ms，一次同步存读档就占约 24%。加上每帧的渲染和游戏逻辑，以及磁盘耗时的波动，每帧存档不可行。

## P7-01 原始门禁结果

实施前导入退出 0，并取得 `SUMMARY suite=all pass=1626 fail=0 skip=0`。当时运行 `--suite=bench` 返回 `FAIL 未知 suite：bench`，退出 1。

| 命令 | 退出码 | 结果 |
|---|---:|---|
| `--import` | 0 | 导入通过 |
| `-s res://tools/bench.gd` | 0 | 输出完整 11 项，写入最新报告与归档 |
| `--suite=bench` | 1 | 两次均由 `save_roundtrip` 超过 500 µs 触发失败 |
| `--suite=all` | 1 | 原有 1626 条通过，新增门禁中两次存读档和一次数据加载超限 |

```text
SUMMARY suite=bench pass=118 fail=2 skip=0
SUMMARY suite=all pass=1743 fail=3 skip=0
```

附加兼容验证使用同一 runner 的 `--suite=compat`，退出 0，输出 `SUMMARY suite=compat pass=10 fail=0 skip=0`。

两组 suite 各自连续运行两次均得到 11 项，名称集合 `diff = 0`，每次最新报告均与对应的独立 UTC 归档一致。冷启动仅记录耗时。

| 验证 | 轮次 | 冷启动（ms） | 数据加载（µs/次） | 最慢项 `save_roundtrip`（µs/次） | 证据 |
|---|---:|---:|---:|---:|---|
| `bench` | 1 | 0.876 | 379.98 | 2808.18 | [快照](../evidence/bench/20261203-101015.json) |
| `bench` | 2 | 0.505 | 389.12 | 2639.90 | [快照](../evidence/bench/20261203-101105.json) |
| `all` | 1 | 0.531 | 463.89 | 2712.09 | [快照](../evidence/bench/20261203-101144.json) |
| `all` | 2 | 0.776 | 650.01 | 3299.23 | [快照](../evidence/bench/20261203-101217.json) |

以上结果使用修正前的固定 500 µs 门禁。其他机器、引擎版本和并发负载下的表现未验证。

## P7-01F 门禁结果

2026-12-03 在同一台 Windows 11 机器上以 Godot `4.5.stable.official.876b29033` 串行运行本页的三个套件命令。

| 套件 | 退出码 | 通过 | 失败 | 跳过 |
|---|---:|---:|---:|---:|
| `bench` | 0 | 123 | 0 | 0 |
| `all` | 0 | 1749 | 0 | 0 |
| `compat` | 0 | 10 | 0 | 0 |

`all` 中的引擎错误来自原有的入树前路径查找、构造回滚和订阅者错误探针，相关断言均通过。

`bench` 和 `all` 各复测两轮，均有 11 项且名称集合 `diff = 0`。四轮 `BENCH_GATE` 的最慢门禁项均为 `save_roundtrip`。`bench` 两轮耗时 2,477.44 和 2,616.73 µs，`all` 两轮耗时 2,409.96 和 2,268.76 µs。

边界探针确认耗时达到 500、5,000 和 20,000 µs 时，对应档位均报失败并打印上限，低于各自上限时通过。冷启动在探针中取 30,000 µs，仍仅记录。

## P7-02 Runtime Inspector 复测

`inspector_record` 现在测量 `GmgfInspectorModel.record_event()`。每轮新建默认容量 200 的 model，在计时区内记录 100,000 条带引擎时间戳的事件，覆盖满环后继续写入。计时结束后核对累计写入数。其余指标、三轮取中位数和分档上限沿用现有门禁。

2026-12-03 在 Windows 上用 Godot `4.5.stable.official.876b29033` 运行 `--suite=all`，其中两个独立基准进程均退出 0。两次均得到完整 11 项，名称集合 `diff = 0`，每份运行报告与对应的 UTC 归档一致。

| 基准进程 | `inspector_record` 中位数（ms） | `inspector_record`（µs/次） | 最慢门禁项 `save_roundtrip`（µs/次） | 归档 |
|---|---:|---:|---:|---|
| 1 | 123.028 | 1.23028 | 2,729.64 | [10:34:08 UTC](../evidence/bench/20261203-103408.json) |
| 2 | 121.457 | 1.21457 | 2,738.94 | [10:34:34 UTC](../evidence/bench/20261203-103434.json) |

两次 Inspector 记录都低于 500 µs/次。第二次报告写入 [latest.json](../evidence/bench/latest.json)。P7-01 的同名指标使用了不同的写入路径，历史数据保留供查证。
