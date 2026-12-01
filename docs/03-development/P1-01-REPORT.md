# P1-01 引擎基线与门禁验收

2026-12-02，执行人 Codex。验证环境为 Windows x64（系统版本 10.0.26300）、PowerShell 和已批准的 Godot Windows x64 控制台版 `4.5.stable.official.876b29033`。工件为本次工作区改动。

## 实现前证据

仓库中 `project.godot` 与 `tests/run.gd` 均不存在。固定二进制的 `--version` 返回 `4.5.stable.official.876b29033`，退出 0。

- `--headless --path C:/dsh/gmgf --import` 输出 `Error: Can't run project: no main scene defined in the project.`，随后等待 Windows 提示框。结束该次引擎进程后，控制台包装程序返回 `-1`。
- `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=probe` 输出 `ERROR: Attempt to open script 'res://tests/run.gd' resulted in error 'File not found'.`，退出 1，未生成 `SUMMARY`。

## 实际运行

```powershell
$gmgfGodot = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $gmgfGodot --version
& $gmgfGodot --headless --path C:/dsh/gmgf --import
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=probe
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=failcheck
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=unknown
& $gmgfGodot --headless --path C:/dsh/gmgf --quit-after 2
& $gmgfGodot --headless --path C:/dsh/gmgf --check-only -s res://addons/gmgf/plugin.gd
```

| 操作 | 退出码 | 实际结果 |
|---|---:|---|
| 导入 | 0 | 首次导入前 `.godot/` 不存在。最终修订后再次导入成功。 |
| `probe` | 0 | 24 项断言通过。仅出现离树绝对路径探针预期的两条引擎诊断。 |
| `failcheck` | 1 | 字符串长度实际为 4，故意声明期望值 5，产生 1 项失败。 |
| 显式 `all` 与缺省参数 | 0（两次） | 两次均以 `SUMMARY suite=all pass=24 fail=0 skip=0` 结束。 |
| 未知套件 | 1 | `SUMMARY suite=unknown pass=0 fail=1 skip=0` |
| 主场景启动 | 0 | `GMGF 占位主场景已就绪` |
| 插件脚本语法检查 | 0 | 通过。 |

初跑时，类型化数组拼接触发 `SCRIPT ERROR: Trying to assign an array of type "Array" to a variable of type "Array[String]".`，Godot 中断该探针后仍执行其他探针。加入脚本错误计数后，以同一错误验证了 `SUMMARY suite=probe pass=22 fail=1 skip=0` 和退出码 1。随后保留原有期望序列，用类型化数组的副本追加期望项，最终跑完全部 24 项断言。

## 引擎观测

| 探针 | 断言数 | 观测 |
|---|---:|---|
| 资源往返 | 6 | 保存到唯一的 `user://` 路径，忽略缓存重新加载后，保存前后的原生 `get_class()` 均为 `Resource`，加载实例 `is ProbeResource` 为 `true`。导出字段 `label="资源往返"` 和 `count=17` 保留。临时文件清理返回 `OK`。 |
| 信号同步 | 2 | 连接返回 `OK`，监听计数从发射前的 0 增加到 `emit()` 返回时的 1。 |
| 场景树回调与释放 | 5 | `["child_ready", "parent_ready"]`。请求释放后，`queue_free_returned` 先于 `parent_tree_exited`，后者先于 `next_process_frame`。返回时父节点在删除队列，下一帧开始时父子均已释放。 |
| 动态场景 | 7 | 实例带预期脚本。入树前场景导出值为 42，`_ready` 尚未运行。相对路径 `get_node("LocalChild")` 成功，绝对路径 `get_node("/root")` 返回空。入树时顺序为 `["instantiate_returned", "add_child_called", "ready", "add_child_returned"]`，此后绝对路径解析到树根。 |
| 绑定工厂 | 2 | 工厂收到和返回的对象均通过 `is FactoryBinding` 检查，且均为绑定时传入的同一实例。 |
| 无头模式 | 2 | `DisplayServer.get_name()=headless`，`OS.has_feature("headless")=false`。 |

离树绝对路径验证保留了这两条原生错误，普通探针仍以 0 退出。

```text
ERROR: Can't use get_node() with absolute paths from outside the active scene tree.
ERROR: Node not found: "/root" (absolute path attempted from "DynamicProbe").
```

本包建立了 `--suite=<name>`、单行 `SUMMARY` 和退出码协议。应用入口为占位主场景，插件仅提供元数据和空壳。工程无 Autoload、框架模块、开关或第三方依赖。兼容证据覆盖此次 Windows x64 固定二进制的无头运行。图形界面及其他平台未执行。

## 交付

改动文件

- 工程配置 `project.godot`、`.gitignore`。
- 插件占位 `addons/gmgf/plugin.cfg`、`addons/gmgf/plugin.gd`。
- 主场景 `examples/minimal_demo/main.tscn`、`examples/minimal_demo/main.gd`。
- 门禁入口 `tests/run.gd`。
- 探针 `tests/unit/probe_suite.gd`、`tests/unit/probe_intentional_fail.gd` 及两份同名 `.gd.uid`。
- 夹具 `tests/support/probe_dynamic.tscn`、`tests/support/probe_dynamic.gd`、`tests/support/probe_resource.gd`、`tests/support/probe_tree_node.gd` 及三份同名 `.gd.uid`。
- 交接 `docs/PROJECT_STATUS.md`、`docs/03-development/P1-01-REPORT.md`。

新增 suite：`probe`（24 项），`all`（当前聚合 24 项）。`failcheck` 为独立入口（1 项预期失败）。

门禁输出

```text
SUMMARY suite=probe pass=24 fail=0 skip=0
SUMMARY suite=failcheck pass=0 fail=1 skip=0
```

`probe` 退出码 0，`failcheck` 退出码 1，导入退出码 0。

未完成：无。下一入口为 [P1-02](../../tasks/P1-02.md)。

待决事项：无。
