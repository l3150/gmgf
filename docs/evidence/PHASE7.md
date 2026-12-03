# Phase 7 门禁证据

## P7-03 开工基线

导入退出 `0`。独立 `inspector` 通过 89 条，P7-02 的聚合门禁已通过 1838 条。证据目录只有 `idle.png`、`move.png`、`hit.png`。独立 `integration7` 退出 `1`，输出如下。 [P7-02 门禁报告](../modules/P7-02-REPORT.md)

```text
FAIL 未知 suite：integration7
SUMMARY suite=integration7 pass=0 fail=1 skip=0
SUMMARY suite=inspector pass=89 fail=0 skip=0
```

## P7-03F 门禁与场景观察

2026-12-03 在 Windows build 26300 离线运行，CPU 为 AMD Ryzen 5 5600，GPU 为 AMD Radeon RX 6750 GRE 10GB，引擎为 Godot `4.5.stable.official.876b29033`。截图使用 OpenGL 3.3 Compatibility 和 Git Bash 5.3.15。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration7
& $G --headless --path $p7VerificationProject -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
bash tools/capture_visual.sh
```

导入、三个套件和截图脚本均退出 `0`。`$p7VerificationProject` 指向包含相同源码、测试和截图的全新导入副本，聚合套件在此副本运行，保留工作区原有的快照与 `latest.json`。聚合套件的无头 Demo 验证了截图跳过诊断，并成功推进原有三步动画序列。

`all` 中的 `/root` 入树前查询、`BrokenModule._init` 和订阅者断言错误来自原有故障探针。聚合通过数由 1890 增至 1901。内置基准的两轮最慢门禁项均为 `save_roundtrip`，分别为 `2645.75` 和 `3046.73 µs/次`。

```text
SUMMARY suite=integration7 pass=63 fail=0 skip=0
SUMMARY suite=all pass=1901 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

`integration7` 在 `960 × 600` 视口实例化真实 Demo，直接比较面板标签、model 和 `start_result.started.size()`。默认 Profile 启动三个模块，覆盖 `vis.score=false` 后启动两个，仍可提交移动状态。集成测试检查状态与计分通知都进入时间线、源码不存在数字字面量计数、退出场景撤销服务及两条订阅。静止、右移和受击三帧的面板与角色矩形均不相交。

```text
INFO module_count expected=3 displayed=3 model=3 host_started=3
INFO 静止 panel_rect=[P: (514.0, 16.0), S: (430.0, 252.0)] character_rect=[P: (454.0, 298.0), S: (52.0, 52.0)]
INFO 向右移动 panel_rect=[P: (514.0, 16.0), S: (430.0, 252.0)] character_rect=[P: (504.4167, 298.0), S: (52.0, 52.0)]
INFO 受击 panel_rect=[P: (514.0, 16.0), S: (430.0, 252.0)] character_rect=[P: (448.0, 298.0), S: (52.0, 52.0)]
INFO timeline topics=[&"vis.state_changed", &"vis.score_changed"]
INFO literal set_module_count matches=[]
INFO module_count expected=2 displayed=2 model=2 host_started=2
```

在临时副本中追加缺少工厂的模块 `vis.unbound`，Demo 打印 `invalid_factory` 后以 `1` 退出，Inspector 未启动。将临时副本的模块数改回字面量 `3`，`integration7` 打印命中行，双模块 Profile 的读数对比和源码扫描各失败一次，套件以 `1` 退出。

聚合门禁从副本原有 26 份快照开始，写入两份新快照后只留下按 UTC 文件名排序的最近 10 份。`latest.json` 与最新快照逐字节相同，额外放入的 `notes.json` 保留。

`bash -n tools/run_phase7.sh` 退出 `0`。在隔离目录用模拟命令从包 03 启动门禁，预置历史 `bench`、`inspector` 日志，并让 `all` 首次失败、复跑成功。末尾只汇总本轮的 `integration7`、`all`、`compat`，其中 `all` 显示本轮复跑结果。

## 窗口截图

两个窗口均运行 `idle,move,hit` 序列。前三张在 `480 × 270` 下重拍，SHA-256 与开工前一致。第二个窗口以 `960 × 600` 显示 Inspector，在 `hit` 连续匹配 12 帧后从真实视口写出 `inspector.png`。脚本核对本轮四个写出标记，四张均非空且 SHA-256 互异。

| 截图 | 字节数 | SHA-256 |
|---|---:|---|
| [idle.png](visual/idle.png) | 18514 | `773eaecf8eaf1cd8737b6cbea9f8b03fc8d513d32505be95bd3a2589a7094943` |
| [move.png](visual/move.png) | 18523 | `59bf50dc471c5f769cb5f4a41bb803ab866e804cf43097cfe6c0e27b7ac2d97d` |
| [hit.png](visual/hit.png) | 18369 | `2be23ffcbad09f6dd032e5b8e511987a01863ea972d5a8c5072fdd638d63d428` |
| [inspector.png](visual/inspector.png) | 48264 | `4693599aec559cf066fb96b0722cf5717adf9c7747b98d836231a6289e8f767a` |

第四张图里，面板在右上，红色角色完整显示在轨道上方。实际写图时执行重叠检测并记录以下坐标。

```text
VISUAL_INSPECTOR panel_rect=[P: (514.0, 16.0), S: (430.0, 252.0)] character_rect=[P: (455.0, 298.0), S: (52.0, 52.0)] overlap=false
```

逐行读图，先读左上 HUD，再读右上 Inspector，最后读底部键位。

```text
HFSM 路径  battle.round.active
反应栈  move → hit
分数  1
动画节点  hit
运行模块  3
事件每秒  4
异常  0
事件追踪
1  vis.state_changed  VisualDemo
2  vis.state_changed  VisualDemo
3  vis.score_changed  VisualDemo
4  vis.state_changed  VisualDemo
← / → 移动    空格 受击    回车 切换战斗
```

| Inspector 区块 | 本次证据 |
|---|---|
| 运行模块 | 模块数唯一来源为宿主成功启动后的 `start_result.started.size()`。默认启动战斗、反应和计分模块。 |
| 事件每秒 | 截图时最近一秒观察到 `4` 条事件。 |
| 异常 | 本次正常序列显示 Demo 的异常计数为 `0`。Demo 的失败出口负责向 model 记数。 |
| 事件追踪 | 序号 `1–4` 对应初始状态 `active`、移动状态 `move`、移动计分变为 `1` 和受击状态 `hit`。 |

这张静态截图和本次短时基准未验证帧率、长时间运行内存或多分辨率下的面板布局。

## P7-03 空载与真实 Demo 并发基准

同一台机器依次运行空载 1、带载 1、空载 2、带载 2。四轮均使用未改动的 `tools/bench.gd`，每项取三次样本的中位数。空载时无 Demo 进程。带载时另一个 Godot 进程运行实际的 `960 × 600` OpenGL Demo，每帧推进原动画树、刷新 Inspector，并在状态变化时通过真实 EventBus 写入 model。第一组 `idle,move,hit` 完成后开始测量，并检查每轮结束时 Demo 进程仍在运行且序列继续推进。

`$benchProject` 指向本次测量用的已导入临时项目，包含仓库原样的 `project.godot`、`addons/`、`examples/minimal_demo/`、`tests/support/bench_fixtures/` 和 `tools/bench.gd`，四轮使用同一份副本。脚本自动生成 JSON 到临时项目，实测数字抄录于此。聚合门禁的内置基准也生成了两份 JSON 临时归档，门禁结束后恢复了工作区原有的基准归档和 `latest.json`。

带载时在独立进程启动 Demo。以下命令中的 `--max-fps` 是窗口运行配置，基准计时来自单独的无头进程。

```powershell
$sequence = ((@('idle', 'move', 'hit') * 150) -join ',')
& $G --path C:/dsh/gmgf --display-driver windows --rendering-driver opengl3 `
    --resolution 960x600 --position 0,0 --disable-vsync --max-fps 60 `
    res://examples/visual_demo/main.tscn -- "--sequence=$sequence"
```

```powershell
& $G --headless --path $benchProject -s res://tools/bench.gd
```

四轮 `bench.gd` 均退出 `0`，指标名称与迭代数逐项一致，所有值均为正。两轮带载分别耗时 `25.44 s` 和 `25.38 s`，Demo 在两轮中均从第 `3` 步推进到第 `78` 步。窗口日志确认 OpenGL 渲染和 1 个 Inspector 订阅，同时记录了 P7-02 预览已有的 Godot 手柄按钮索引越界提示。 [P7-02 预览记录](../modules/P7-02-REPORT.md)

四个耗时列的单位为 `µs/次`，列头时间为 2026-12-03 UTC。

| 指标 | 每样本迭代数 | 空载 1 `10:50:53Z` | 带载 1 `10:51:20Z` | 空载 2 `10:51:47Z` | 带载 2 `10:52:14Z` |
|---|---:|---:|---:|---:|---:|
| `host_start` | 1 | 558.00 | 526.00 | 565.00 | 528.00 |
| `service_resolve` | 100,000 | 0.52 | 0.53 | 0.52 | 0.52 |
| `event_publish` | 100,000 | 5.92 | 6.19 | 5.96 | 6.00 |
| `fsm_tick` | 100,000 | 51.65 | 53.72 | 52.48 | 53.93 |
| `hfsm_convert` | 10,000 | 63.73 | 67.60 | 64.30 | 66.62 |
| `parallel_tick` | 10,000 | 32.55 | 34.18 | 32.26 | 32.53 |
| `stack_push_pop` | 10,000 | 65.16 | 67.93 | 66.69 | 66.53 |
| `bt_tick` | 10,000 | 10.42 | 10.81 | 10.19 | 10.61 |
| `data_load` | 100 | 426.00 | 363.65 | 415.59 | 388.59 |
| `save_roundtrip` | 100 | 2816.20 | 2673.13 | 2607.54 | 2725.16 |
| `inspector_record` | 100,000 | 1.18 | 1.20 | 1.20 | 1.19 |

四轮最慢门禁项均为 `save_roundtrip`，依次为 `2816.20`、`2673.13`、`2607.54`、`2725.16 µs/次`，均低于 `20,000 µs/次`。纯内存项均低于 `500 µs/次`，`data_load` 均低于 `5,000 µs/次`，`host_start` 只记录。

`fsm_tick` 带载比配对空载慢约 `4.0%` 和 `2.8%`，`hfsm_convert` 慢约 `6.1%` 和 `3.6%`。并发 Demo 执行状态推进、事件发布和界面刷新，与基准进程共享 CPU 调度与缓存。`save_roundtrip` 在两组对比中一快一慢，文件系统缓存和系统 I/O 波动也会影响短时采样。`inspector_record` 的四个结果在 `1.18–1.20 µs/次`。这些结果描述两进程同时运行时的微基准表现，单独的面板刷新耗时本轮未测。

## P7-03F 交付

| 路径 | 交付内容 |
|---|---|
| `examples/visual_demo/main.gd`、`examples/visual_demo/modules/` | 按 Profile 装配三个模块，从启动结果取模块数，在提交后发布状态与计分通知。 |
| `tests/integration/p7/` | `integration7` 从 52 增至 63 条。 |
| `tools/run_phase7.sh`、`tools/bench.gd` | 汇总当前包检查过的日志，基准成功写完后仅保留最近 10 份时间戳快照。 |
| `docs/evidence/visual/` | 以现有截图脚本重拍四张图，复核最新 Inspector 的实际文字和布局。 |
| `docs/evidence/PHASE7.md`、`docs/PROJECT_STATUS.md` | 证据及状态记录。 |

`module_profile` 在 Demo 入树时生效，默认 Profile 声明的三个模块各持有本轮运行的一个服务，模块之间无依赖或独立配置。战斗和反应模块分别提供 `GmgfStateMachine` 和 `GmgfStackMachine`，均随宿主启动和停止。计分模块提供 `add_point()` 与 `value()`，停用时禁止写入。Profile 可关闭计分，HUD 分数显示 `0`。缺少必需服务时，或宿主配置、启动失败时，Demo 打印诊断并退出。

`vis.state_changed` 携带已提交的 `state`，取代 Demo 原有的 `visual.state_changed`。新增 `vis.score_changed` 携带已提交的 `score`。两者均在 HUD 更新后从 Demo 的 EventBus 发布，Inspector 仅记录接收的事件。退出场景时，Demo 取消订阅并由宿主撤销入口与回收模块。下一入口为 Hermes 与项目负责人复核 P7-03F 门禁和截图。
