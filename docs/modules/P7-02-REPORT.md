# P7-02 Runtime Inspector 门禁报告

## 开工证据

此前 P7-01F 的 `bench`、`all` 与 `compat` 分别通过 123、1749 和 10 条断言。改动前运行独立 `inspector` 命令，退出码为 1。原始输出如下。 [P7-01F 门禁结果](../03-development/BENCHMARK.md#p7-01f-门禁结果)

```text
FAIL 未知 suite：inspector
SUMMARY suite=inspector pass=0 fail=1 skip=0
```

## 验证

验证环境为 Windows 和 Godot `4.5.stable.official.876b29033`。下列四条命令均退出 0。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=inspector
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

```text
SUMMARY suite=inspector pass=89 fail=0 skip=0
SUMMARY suite=all pass=1838 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

`inspector` 实测容量 200 时写入 250 条，保留序号 51–250，覆盖 50 条。显式传入 20 个时间戳期间时钟调用次数为 0。同一秒内 10 条计为 10，两秒前 10 条计为 0。真实总线发布使观察记录从 0 增至 1，解除订阅后再次发布，记录总量仍为 1。面板刷新前后的完整快照及时间线相同，解绑与 model 释放均显示占位。

`all` 增加了 89 条通过断言。输出中的入树前绝对路径查找、模块构造和订阅者断言错误来自原有故障探针。内含的两个基准进程都输出了 11 项，并保留了独立 UTC 归档。真实 model 写入耗时为 1.23028 和 1.21457 µs/次，低于 500 µs/次上限。 [基准复测](../03-development/BENCHMARK.md#p7-02-runtime-inspector-复测)

使用临时 SceneTree 脚本在 OpenGL 3 兼容渲染窗口实例化面板，读取 480 × 300 的视口 PNG。人工检查可见四个中文标题、模块数 7、每秒 5 条、异常数 1 和五条完整的时间线文字。预览进程退出 0，启动日志包含 Godot 的手柄按钮索引越界提示。仓库内的 Demo 截图留到 P7-03。

## 交付

- 新增 model 与 panel。model 支持注入单调时钟，速率基于仍保留在环形缓冲内的窗口记录。panel 持有查询，调用方负责保留 model 并控制刷新。 [核心规格](../04-modules/CORE_SPEC.md#p7-02-runtime-inspector)
- 新增 `inspector` 套件，共 89 条断言。测试接线复用 `GmgfEventBus.subscribe()`，由调用方解除订阅。runner 增加套件注册。
- `inspector_record` 负载切换至真实 model。 [最新报告](../evidence/bench/latest.json)
- 本次新增公开类型 `GmgfInspectorModel` 和 `GmgfInspectorPanel`。原有接口、事件、存档协议和性能门槛继续适用。启用通过调用方显式装配。

| 改动路径 | 内容 |
|---|---|
| `addons/gmgf/core/diagnostics/inspector_model.gd` | 运行诊断计数、时钟与环形缓冲 |
| `addons/gmgf/debug/inspector_panel.gd` | 代码构造的只读显示 |
| `tests/unit/inspector/`、`tests/support/inspector_fixtures/` | 无头套件与事件订阅夹具 |
| `tests/run.gd` | 注册 `inspector` |
| `tests/support/bench_fixtures/workloads.gd` | 真实 model 基准负载 |
| `docs/evidence/bench/{latest,20261203-103408,20261203-103434}.json` | 最新结果及两轮归档 |
| `docs/03-development/BENCHMARK.md`、`docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`、`docs/modules/P7-02-REPORT.md` | 性能、契约、状态及交付记录 |

P7-02 无未完成项或待决事项。真实 Demo 接线与阶段截图的下一入口为 P7-03，待项目负责人另行派发。
