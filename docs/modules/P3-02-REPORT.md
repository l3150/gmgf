# P3-02 异步失效与运行期生命周期交付报告

## 开工取证

Windows NT 10.0.26300.0，Godot `4.5.stable.official.876b29033`，仓库基线 `f7c99d8` 加已存在的 P3-01 工作区改动。开工前导入退出 0。`fsm_async` 尚未注册并退出 1，`fsm` 和 `all` 均退出 0。

```text
FAIL 未知 suite：fsm_async
SUMMARY suite=fsm_async pass=0 fail=1 skip=0
SUMMARY suite=fsm pass=120 fail=0 skip=0
SUMMARY suite=all pass=727 fail=0 skip=0
```

## 公共契约与兼容

`GmgfStateMachine` 新增 `issue_token()`、`active_token()` 和 `is_token_valid()`。计数器由机器实例持有。状态在 `enter()` 内捕获候选值，进入的同步部分通过后才提交，退出前撤销。调用方继续显式驱动 `tick()` 和 `physics_tick()`。更新错误以 `state_error` 记录回调位置，下一帧继续运行。守卫脚本错误按拒绝处理，结果码为 `state_error`。配置开关、依赖、事件与存档协议均无变更。见 [核心规格](../04-modules/CORE_SPEC.md#p3-02-异步失效与运行期生命周期)。

任务单第 10 项要求退出报错后切到目标，与 Phase 3 契约第 8 条及已有 P3-01 断言冲突。根据任务授权的优先级，本包保留来源和错误诊断，撤销退出前的 token，并验证修复回调后能再次切换。失败的 `stop()` 也撤销 token，保留已提交状态及原队列。错误导致旧 token 撤销后，下一次成功的进入才会发布新 token。已有 P3-01 断言与夹具均保留。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm_async
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

最终五条命令均退出 0。两个两帧等待用例均观测到回调恢复。提前退出的用例打印拦截日志且分数为 0，持续运行的对照组加到 3 分。连续 100 次转换观察到 `min=5 max=104`，相邻进入逐次验证旧值失效。错误隔离子进程捕获预期的 7 条脚本断言错误，并执行 24 条验证断言，主入口仍会判定意外脚本错误为失败。核心 FSM 目录的宿主路径和业务状态名字面量扫描零命中。

首轮新增套件实际收到 24 条子进程验证结果，计数校验写为 23，汇总 `pass=85 fail=1`。把计数校验收紧到实际编写的 24 条后通过。验证范围为 Windows 无头运行和独立宿主。图形窗口、导出包和其他平台未运行。

执行期间，工作区出现并行提交 `61db799`，只新增 `examples/video/rollback_trace.gd`。本包保留该脚本及原有改动，并清理本次导入为该脚本生成的范围外 UID。本包改动留在工作区。

## 交付

改动文件：`addons/gmgf/core/fsm/{state,state_machine}.gd`、`tests/support/fsm_async_fixtures/{awaiting_state,runtime_state,runtime_error_check}.gd`、`tests/unit/fsm_async/fsm_async_suite.gd` 及四个新测试脚本的 `.gd.uid`、`tests/run.gd`、`docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`、`docs/modules/P3-02-REPORT.md`。

新增 suite：`fsm_async`（86 条）。

门禁输出：

```text
SUMMARY suite=fsm_async pass=86 fail=0 skip=0
SUMMARY suite=all pass=813 fail=0 skip=0
SUMMARY suite=fsm pass=120 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成：按 Phase 3 契约验收的范围内无。任务单第 10 项的切换行为采用上文所述的契约优先口径。

待决事项：无。

下一入口：项目负责人复核 P3-02。
