# P1-05 计分 Demo 验收

2026-12-02，Codex 在 Windows x64 10.0.26300.0、PowerShell 和 Godot `4.5.stable.official.876b29033` 下验证当前工作区。

## 实现前证据

执行下方的 `demo` 门禁命令，报告未知 suite 并退出 1。已有的 `all` 基线退出 0。

```text
FAIL 未知 suite：demo
SUMMARY suite=demo pass=0 fail=1 skip=0
SUMMARY suite=all pass=272 fail=0 skip=0
```

## 接口与行为

- `GmgfFeatureConfig` 记录调用方默认值、Profile 布尔覆盖和运行期覆盖的来源。Demo 布尔开关只在装配时接线，运行期覆盖即时影响查询。
- `demo.score` 与 `demo.action` 随宿主激活并登记，场景从宿主入口调用。宿主优先把 `demo.score` 解析成模块 ID，Demo 装配根在工厂间传递类型化计分实例，并注入场景专用的 EventBus。装配根在宿主启动返回后清理工厂的临时计分引用。
- P1-06F 将完成事件常量归入宿主的 `DemoEvents.ACTION_COMPLETED`。动作模块发布、场景订阅的事件名均为 `demo.action_completed`。见 [P1-06F 验收](../03-development/P1-06-REPORT.md#修订单-p1-06f)。
- Profile 可用 `module_configs["demo.action"]` 覆盖分值和完成提示。测试验证覆盖值 5 进入计分和事件 payload。关闭提示后观察者取得全新总线的首个 token，确认装配时完成提示订阅数为 0，trace 仍记录一次完成事件。
- 两个宿主对同一计分清单分别构造实例。测试将两份实例从 0 加到 4 和 7，并比较清单的 `id`、`version`、`provides`、`requires`、`enabled` 及 `score` 快照。清单字段一致，`score` 前后均为空。
- 使用既有 Profile 和 Host 接口，兼容现有装配调用。运行依赖为 Godot 原生 API，调用方无需迁移配置或持久化数据。接口、失败路径与清理责任见[计分 Demo 规格](../04-modules/CORE_SPEC.md#p1-05-计分-demo)。

## 图形窗口点击

使用同版本 Godot 图形程序执行 `--path C:/dsh/gmgf --resolution 700x480 --position 96,96`。截图确认「完成动作」按钮位置后，将 Win32 鼠标按下和抬起消息发送到 GMGF 游戏窗口的客户区坐标 `(350, 259)`，逐次核对窗口截图。

| 操作 | 窗口显示 |
|---|---|
| 启动 | 分数 `0`，状态区为空 |
| 第一次点击「完成动作」 | 分数 `3`，显示「动作已完成」 |
| 第二次点击「完成动作」 | 分数仍为 `3`，显示「无法重复计分」 |

这是对真实图形窗口的合成鼠标输入。无头 suite 另用 `button.emit_signal("pressed")` 验证场景接线，并验证关闭提示的 Profile。

## 实际门禁

```powershell
$gmgfGodot = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $gmgfGodot --headless --path C:/dsh/gmgf --import
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=demo
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

三条命令均退出 0。导入和 `demo` 无错误。聚合测试保留了已有的离树绝对路径、构造错误和订阅者脚本错误探针日志。

## 交付

改动文件

- 新增 `addons/gmgf/core/config/feature_config.gd` 及其 `.gd.uid`。
- 更新 `examples/minimal_demo/main.gd` 和 `main.tscn`。新增同目录的 `default_profile.tres`、`complete_action.tres`，以及 `modules/` 下的 `score.gd`、`action.gd`、`action_definition.gd`、`action_result.gd`、对应的 `.gd.uid` 和两份清单 `score.tres`、`action.tres`。
- 新增 `tests/integration/demo/demo_suite.gd` 及其 `.gd.uid`。在 `tests/run.gd` 注册 `demo`。
- 更新 `docs/PROJECT_STATUS.md`、`docs/04-modules/CORE_SPEC.md`、`docs/04-modules/MODULE_INDEX.md`、`docs/01-architecture/FEATURE_SYSTEM.md`，新增本报告。

新增 suite 为 `demo`（48 项断言）。

门禁输出

```text
SUMMARY suite=demo pass=48 fail=0 skip=0
SUMMARY suite=all pass=320 fail=0 skip=0
```

未完成事项为无。

待决事项为无。

验证范围为锁定的 Windows 引擎。关闭提示的 Profile 已通过无头验证。下一入口为项目负责人独立复核本包门禁。
