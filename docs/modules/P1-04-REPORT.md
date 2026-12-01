# P1-04 领域事件验收

2026-12-02，执行人 Codex。证据对应当前工作区。环境为 Windows x64（10.0.26300）、PowerShell 和锁定的控制台引擎 `Godot 4.5.stable.official.876b29033`。

## 实现前证据

按下方命令运行 `events`，输出 `FAIL 未知 suite：events` 并退出 1。同一工作区的 `all` 基线退出 0。

```text
SUMMARY suite=events pass=0 fail=1 skip=0
SUMMARY suite=all pass=217 fail=0 skip=0
```

## 接口与行为

- 新增 `GmgfEvent`、`GmgfEvents`、`GmgfEventBus`。测试宿主通过 P1-03 已有的服务装配接口将总线注入计数模块。直接调用计数模块的写入方法，订阅者读到已提交的完整整数与同值 payload。
- P1-06F 明确事件名的归属。addon 中的 `GmgfEvents` 定义 `core.module_ready` 和 `core.module_stopped`。宿主事件由宿主声明，最小演示在 `DemoEvents` 中定义 `demo.action_completed`。见 [P1-06F 验收](../03-development/P1-06-REPORT.md#修订单-p1-06f)。
- 同一总线的重入请求立即返回 `ERR_BUSY`，在 trace 中记录诊断。作用域初始启用，可暂停和恢复原订阅。容量固定为 32 条，每条记录只包含定位信息。广播中新增订阅从下一次发布起生效，尚未执行的订阅以调用前的移除和禁用状态为准。
- 订阅者是已提交事实的观察者。某个订阅者失败时，领域写入已经完成，其他观察者仍需要收到该事实。因此总线为失败 token 记录诊断，继续派发，并返回 `OK`。固定引擎可在断言失败时中断回调并返回默认值，故同时检查同步脚本错误日志和返回码。
- 运行依赖为 Godot 原生 API。现有调用者无需迁移配置或存档。订阅者负责保存和释放 token，并按只读约定使用共享的事件与 payload。API 与清理责任见[核心规格](../04-modules/CORE_SPEC.md#p1-04-领域事件)。

## 实际门禁

```powershell
$gmgfGodot = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $gmgfGodot --headless --path C:/dsh/gmgf --import
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=events
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

三条命令均退出 0。导入无错误。两个 suite 均通过子进程验证实际的 `SCRIPT ERROR: Assertion failed: P1-04 subscriber assertion`。该子进程的 4 项检查通过，退出 0。聚合日志还包含 P1-01 离树绝对路径探针和 P1-03 构造错误夹具的预期日志。

验证范围为锁定的 Windows 引擎无头运行。演示模块的接线与 UI 验证由 P1-05 验收，其他平台和独立宿主未在本包执行。

## 交付

改动文件

- 新增 `addons/gmgf/core/events/event.gd`、`addons/gmgf/core/events/event_bus.gd`、`addons/gmgf/core/events/events.gd`，以及各自的 `.gd.uid`。
- 新增 `tests/support/fixtures/event_fixture.gd`、`tests/unit/events/events_suite.gd`、`tests/unit/events/script_error_check.gd`，以及各自的 `.gd.uid`。在 `tests/run.gd` 注册 `events`。
- 更新 `docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`，新增 `docs/modules/P1-04-REPORT.md`。

新增 suite 为 `events`（55 项断言）。

门禁输出

```text
SUMMARY suite=events pass=55 fail=0 skip=0
SUMMARY suite=all pass=272 fail=0 skip=0
```

未完成事项为无。

待决事项为无。

下一入口为 [P1-05 任务单](../../tasks/P1-05.md)。
