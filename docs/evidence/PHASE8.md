# Phase 8 交付证据

## P8-05F Inspector 服务行与截图

P8-05 的两条 Inspector 可见性断言只检查面板是否存在且可见。示例虽然构造了临时标签，框架 model 和 panel 仍缺少服务字段及服务行。原来的截图脚本也只启动 VisualDemo，ServiceDemo 的截图留在测试证据目录。

现在框架面板在「异常」下、「事件追踪」上读取快照的 `services` 字段，显示 `服务  N`。两个 Demo 每帧按八个 Phase 8 服务名逐一查询。ServiceDemo 查询模块登记表，VisualDemo 查询宿主发布入口。只有查询成功的名称才计数。Model 的 `set_service_count(count)` 将负数钳到 0，`service_count()` 和 `snapshot()["services"]` 返回同一计数，`clear()` 将其归零。

`integration8` 断言两个真实场景的 Label 文本逐字等于 `服务  8` 和 `服务  0`。用禁用场景模块的 Profile 重启 ServiceDemo 的宿主后，同一 Label 经场景帧回调更新为 `服务  7`。套件还检查服务行可见性、排版顺序及其与角色在视口坐标中的 Rect2，以及 `examples/**` 内两种计数 setter 的数字字面量。原有 `integration7` 的整面板相交断言和模块数字面量断言一并复跑。VisualDemo 默认 Profile 的 SHA-256 仍为 `6eb5efe97322515cc2f49093b1b77c280061c3cb3777c10cf6831b661c5ab43b`，实际启动三个模块。

Windows 11 10.0.26300、Godot `4.5.stable.official.876b29033`、AMD Radeon RX 6750 GRE。实际运行 `bash tools/capture_visual.sh` 退出 0。脚本用窗口模式和 `--rendering-driver opengl3` 生成证据，校验当前运行的保存日志、PNG 数量、字节数和 SHA-256。两张 960 × 600 截图均已目视核对。 [ServiceDemo](visual/service_demo.png) · [VisualDemo Inspector](visual/inspector.png)

```text
CAPTURE_SUMMARY pngs=5 unique_sha256=5 min_bytes=18369 service_demo_bytes=57653
service_demo.png sha256=37e48192d6c5cd3485c5099b61ab53d99b8dc5a601f7c91df7040628e9936715
inspector.png sha256=d64c43760c1daed91fa9e49e440e4d061d0b65aea0d161ac56720489b1b93b2f
```

[ServiceDemo 截图](visual/service_demo.png)中的面板五行文字如下。

```text
运行模块  8
事件每秒  0
异常  0
服务  8
事件追踪
```

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
bash tools/capture_visual.sh
foreach ($suite in 'integration8', 'all', 'compat', 'visual', 'inspector', 'integration7') {
    & $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- "--suite=$suite"
}
```

导入退出 0，日志没有错误或警告。六个套件均退出 0。验证覆盖上述 Windows 环境。

```text
SUMMARY suite=integration8 pass=101 fail=0 skip=0
SUMMARY suite=all pass=2557 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
SUMMARY suite=visual pass=65 fail=0 skip=0
SUMMARY suite=inspector pass=94 fail=0 skip=0
SUMMARY suite=integration7 pass=63 fail=0 skip=0
```

## P8-05 八个服务同宿主

独立场景 [Service Demo](../../examples/service_demo/main.tscn) 用真实 `GmgfModuleHost` 启动八个 `service.*` 模块，从同一发布入口解析八个服务。两种 sink 实现位于示例内，只打印并记录收到的命令。全部是机制，没有一行业务规则。

`service.random` 提供可播种的随机流、快照与重放。种子 42 下 `next_int(1, 10)` 返回 `10`，断言结果落在闭区间且与屏幕一致。本次集成未检验分布或重放长序列。

`service.time` 提供可注入时钟和游戏计时。断言 `advance(0.25)` 推进游戏时间到 `0.25`。本次集成未覆盖物理帧同步或真实时钟漂移。

`service.settings` 管理类型化设置、默认值和快照。声明布尔键后，断言 `get` 返回默认值 `true`。本次集成未覆盖用户设置落盘。

`service.pool` 管理容量受限的对象借还。`acquire` 返回对象，显示 `true`，归还后断言 outstanding 为 `0`。本次集成未覆盖场景节点池化。

`service.input` 提供输入映射与纯轴计算。断言模拟轴值 `0.5` 经缺省死区 `0.2` 得到 `0.375`。本次集成未读取设备。

`service.localization` 管理语言表、回退和占位符。登记中文表后，断言 `t` 返回「服务已就绪」。本次集成未覆盖复数规则、字体和双向文本。

`service.audio` 管理逻辑声道与宿主命令。断言 `play_oneshot` 返回 `true`，假 sink 收到一次 `play(sample)`，关停时收到一次 `stop(sample)`。本次集成未输出音频。

`service.scene` 管理场景计划和过渡。断言 `plan` 返回 `OK`，四步推进使假 sink 收到一次 `swap_scene(sample)`，结果保留目标并回到 `idle`。本次集成未加载或替换引擎场景。

八个服务的宿主入口对象与模块登记对象逐一相同。测试记录真实模块的 `dispose` 为 `time → settings → scene → random → pool → localization → input → audio`，与 `started` 反序相同。关停后两处入口剩余服务数均为 `0`，八个服务的弱引用均失效，场景 sink 的失败通知连接也已撤销。D36 扫描覆盖 19 个服务脚本，禁用字面量和跨服务直接构造均无命中，两个示例的 `set_service_count(<数字>)` 扫描也无命中。

可见 Demo 的 Profile 实测启动 `3` 个模块，字节 SHA-256 为 `6eb5efe97322515cc2f49093b1b77c280061c3cb3777c10cf6831b661c5ab43b`。Inspector 只读取 Profile 声明且可从发布入口解析的 `service.*` 服务。禁用场景服务的夹具显示 `服务 7`，关停后刷新显示 `服务 0`。

## 窗口截图

Windows 11 10.0.26300，Godot `4.5.stable.official.876b29033`，OpenGL 3.3 Compatibility，AMD Radeon RX 6750 GRE。两张图均为 960 × 600 的真实窗口视口截图。

| 截图 | 实际读数及画面 | SHA-256 |
|---|---|---|
| [visual_demo](../../tests/integration/p8/evidence/visual_demo.png) | `运行模块 3`、`服务 0`、`事件每秒 4`、`异常 0`。时间线三行 `vis.state_changed`、一行 `vis.score_changed`。左侧有 `HFSM 路径 battle.round.active`、`反应栈 move → hit`、`分数 1`、`动画节点 hit`。面板与红色角色未重叠。 | `94f2ce8b5a7be714d4632a6a284b093f1d4ccb42073cd84791ae2f7397888160` |
| [service_demo](../../tests/integration/p8/evidence/service_demo.png) | `运行模块 8`、`服务 8`、`事件每秒 0`、`异常 0`。窗口左侧显示上述八项结果，以及 `假音频 play 1 次`、`假场景 swap_scene 1 次`。 | `6a1ec18fde60823b5b59361afc5e9520d93d6902ac03f3532c7fd9070683a7c7` |

`bash tools/capture_visual.sh` 重新生成四张 PNG 并检查非空与 SHA-256 互异，退出 0。将本轮 `inspector.png` 放入 P8 的证据目录后恢复 Phase 6/7 的既有截图文件。Service Demo 用 `--capture=<绝对路径>` 在绘制结束后保存 PNG，退出 0。

Service Demo 重拍两次的 SHA-256 相同。Godot 窗口模式在两个 Demo 中均记录 `core/input/input.cpp:1304` 的 `JoyButton::MAX` 索引越界诊断，窗口退出码均为 0。该诊断出自引擎输入层，截图、无头服务调用及门禁照常完成。

## 门禁

实现前 `integration8` 未注册，退出 1。其余两条前置门禁退出 0。

```text
SUMMARY suite=integration8 pass=0 fail=1 skip=0
SUMMARY suite=svc_host pass=148 fail=0 skip=0
SUMMARY suite=all pass=2451 fail=0 skip=0
```

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration8
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=visual
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration7
bash tools/capture_visual.sh
$png = 'C:/dsh/gmgf/tests/integration/p8/evidence/service_demo.png'
& $G --path C:/dsh/gmgf --display-driver windows --rendering-driver opengl3 --resolution 960x600 --position 0,0 res://examples/service_demo/main.tscn -- "--capture=$png"
```

导入无错误或警告，下列套件均退出 0。聚合原有故障注入诊断与基线一致。

```text
SUMMARY suite=integration8 pass=88 fail=0 skip=0
SUMMARY suite=all pass=2539 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
SUMMARY suite=visual pass=65 fail=0 skip=0
SUMMARY suite=integration7 pass=63 fail=0 skip=0
```

另在临时副本中注入 `AudioServer`、跨服务 `GmgfSettingsService.new()` 和 `set_service_count(0)` 三个源码样本，三种扫描均定位到文件，前两种同时定位行号。故障注入退出 1，恢复源码后退出 0。

```text
SUMMARY suite=integration8 pass=85 fail=3 skip=0
SUMMARY suite=integration8 pass=88 fail=0 skip=0
```

## 启动基准

在同一台 Windows 11 10.0.26300、Ryzen 5 5600 和 Godot 4.5 机器上顺序执行三次 `tools/bench.gd`。每次各测三轮取中位数，11 项指标名称一致且均有值。计时从 Profile 加载开始，在宿主 `start()` 返回时结束，另行检查关停成功。

| 负载 | `host_start` 中位数 | UTC |
|---|---:|---|
| 原有 5 个占位模块 | 523 µs | `2026-12-03T12:35:19Z` |
| 8 个服务模块，第 1 次 | 743 µs | `2026-12-03T12:35:44Z` |
| 8 个服务模块，第 2 次 | 774 µs | `2026-12-03T12:36:08Z` |

八服务版本的启动量从五个占位模块增加到八个服务模块，还包含实际服务实例构造、模块登记和宿主发布。三轮都打印 `BENCH_HOST_PROFILE modules=8 services=8`。第二次八服务报告已原样保存至 `latest.json`。该次最慢的纯内存门禁项是 `stack_push_pop`，65.61 µs/次。`data_load` 和 `save_roundtrip` 分别是 373.56 和 2627.72 µs/次。 [基准报告](bench/latest.json)

`tools/bench.gd` 和 Phase 7 的五模块夹具位于任务允许路径之外。下列复测在临时项目中执行原基准，然后仅把临时基准脚本的负载入口指向 P8 夹具，沿用其余十项负载和报告格式。各轮命令实测退出 0。归档清理只作用于临时副本。

```powershell
$benchProject = Join-Path $env:TEMP ('gmgf-p8-bench-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $benchProject | Out-Null
Copy-Item -LiteralPath addons,docs,examples,tests,tools,project.godot -Destination $benchProject -Recurse
& $G --headless --path $benchProject --import
& $G --headless --path $benchProject -s res://tools/bench.gd
$benchScript = Join-Path $benchProject 'tools/bench.gd'
$source = Get-Content -Raw -Encoding utf8 -LiteralPath $benchScript
$source.Replace('res://tests/support/bench_fixtures/workloads.gd', 'res://tests/integration/p8/bench_workloads.gd') |
    Set-Content -Encoding utf8NoBOM -NoNewline -LiteralPath $benchScript
& $G --headless --path $benchProject -s res://tools/bench.gd
& $G --headless --path $benchProject -s res://tools/bench.gd
```

## 交付

- 改动路径为 `examples/service_demo/`，`examples/visual_demo/main.gd` 与 `service_inspector.gd`，`tests/integration/p8/`，`tests/run.gd` 的 `integration8` 注册，`docs/evidence/PHASE8.md`、`docs/evidence/bench/latest.json` 与 `docs/PROJECT_STATUS.md`。
- 新增 `integration8` 共 88 条。新增示例截图参数 `--capture=<绝对路径>`。框架无公共 API、全局开关、外部依赖或存档变化，兼容门禁通过。
- 包内未完成项和待决事项均无。验证环境限上述 Windows 和锁定引擎。真实音频、场景加载及设备输入不在本包范围内。下一入口为项目负责人复核 P8-05。
