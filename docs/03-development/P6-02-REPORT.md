# P6-02 可见 Demo 门禁报告

## 开工基线

在 Windows 10.0.26300、Godot `4.5.stable.official.876b29033` 上离线运行。实现前，导入退出 `0`，`animtree` 和 `all` 均退出 `0`。当时 Demo 场景、截图脚本、`tests/unit/visual/` 均不存在，`visual` 报「未知 suite」并退出 `1`。

```text
SUMMARY suite=animtree pass=69 fail=0 skip=0
SUMMARY suite=all pass=1561 fail=0 skip=0
SUMMARY suite=visual pass=0 fail=1 skip=0
```

## 操作与契约

打开 `res://examples/visual_demo/main.tscn` 即可运行。左右方向键选择并保持对应方向的循环移动，每次从静止进入移动加 1 分。空格压入受击层，0.6 秒后恢复受击前的动作。回车在 `battle` 和 `standby` 间切换，退出战斗会清空受击栈，重新进入时以 `battle.round.active` 和 `idle` 开始。

场景实例持有 HFSM、临时动作栈、分数和动画桥。底层回合路径在移动和受击时保持 `battle.round.active`，HUD 显示覆盖后的表现路径。每帧由场景推进状态机并提交路径，再由 `GmgfAnimationBridge` 交给 `GmgfAnimationTreeSink`。场景退出时解除桥接并停止两台机器。三个动画的位移、缩放和颜色均来自场景内原生轨道。框架公共 API、功能开关、存档格式和第三方依赖均无变化。

从仓库根运行 `bash tools/capture_visual.sh`。脚本用 Windows / OpenGL3 启动 480×270 窗口，按 `idle,move,hit` 驱动。每步以固定的 1/60 秒推进，原生播放节点连续匹配 12 帧后，在该帧绘制完成时保存到 `docs/evidence/visual/`。脚本逐张打印路径和字节数。Godot 失败时，脚本打印并传递退出码，同时输出 stderr。无头模式报告 `VISUAL_CAPTURE skipped display=headless reason=window_required`，随后继续执行状态序列。

## 执行证据

```bash
G=C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe
"$G" --headless --path C:/dsh/gmgf --import
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=visual
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
bash -n tools/capture_visual.sh
G=/nonexistent/godot bash tools/capture_visual.sh
```

- 导入、`visual`、`all` 和 Bash 语法检查均退出 `0`。故意传入不存在的 Godot 路径时，脚本打印 `Godot 截图失败，exit=127` 及实际 stderr `/nonexistent/godot: No such file or directory`，退出 `127`。
- `all` 的两条 `SCRIPT ERROR` 分别来自 P1-03 的故意失败构造夹具和 P1-04 的故意失败订阅者夹具。最终汇总为 `fail=0`。
- 推进各 10 帧后，角色的 `position.x` 在 `idle` 为 `0.000`，在 `move` 为 `41.250`。受击首帧变红，横向偏移 `-6.000`。移动中受击时播放节点为 `hit`，栈为 `[move, hit]`。第 35 帧栈深仍为 2，第 36 帧即使再次请求受击也会按时恢复为 `move`，栈深回到 1。从静止受击则恢复 `idle`。
- 真实无头子进程报告跳过截图，依次确认 `idle`、`move`、`hit` 节点各稳定 12 帧，退出 `0`。Demo 目录只有 `main.gd`、`main.gd.uid`、`main.tscn`。
- 首跑 `visual` 为 `pass=53 fail=5`。引擎在受击首帧仍采样时间零，于是给时间零关键帧增加了初始偏移。Windows 子进程输出的中文在 `OS.execute` 捕获时发生转码，改用 ASCII 日志字段核验四条无头输出断言。修复均在 Demo 与新套件内完成。

## 交付

- 改动文件
  - `examples/visual_demo/main.tscn`、`main.gd`、`main.gd.uid`
  - `tools/capture_visual.sh`
  - `tests/unit/visual/visual_suite.gd`、`visual_suite.gd.uid`
  - `tests/run.gd` 的 `visual` 注册
  - `docs/03-development/P6-02-REPORT.md`、`docs/PROJECT_STATUS.md`
- 新增 suite 为 `visual`，共 58 条断言。
- 门禁原文

  ```text
  SUMMARY suite=visual pass=58 fail=0 skip=0
  SUMMARY suite=all pass=1619 fail=0 skip=0
  ```

- 未完成项为任务单留给 P6-03 和项目负责人的窗口截图及人工看图。实际窗口 PNG 写出是下一入口。
- 待决事项无。
