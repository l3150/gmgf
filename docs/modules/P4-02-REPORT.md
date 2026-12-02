# P4-02 并行状态域交付报告

## 开工取证

Windows NT 10.0.26300.0，Godot `4.5.stable.official.876b29033`。仓库 HEAD 为 `83f15c0`，工作区已有 P4-01 实现和测试。修改前通过 `tests/run.gd` 分别运行 `parallel`、`hfsm` 和 `all`，退出码分别为 1、0、0。

```text
FAIL 未知 suite：parallel
SUMMARY suite=parallel pass=0 fail=1 skip=0
SUMMARY suite=hfsm pass=99 fail=0 skip=0
SUMMARY suite=all pass=969 fail=0 skip=0
```

## API 与兼容

`GmgfParallelMachine` 持有命名的独立根机，按登记顺序启动、推进及停止。域的注册、查询、请求、路径与诊断见 [核心规格](../04-modules/CORE_SPEC.md#p4-02-并行状态域)。登记与启动由调用方显式执行，沿用现有状态机、结果和诊断类型。

启动先校验映射形状。映射有效后始终尝试启动所有域，成功域可继续运行。停止及推进同样尝试全部域，汇总时每条错误以 `domain_failed` 标记并保留原码及域内位置。单域停止后保留域名，活动路径为 `&""`。停机回调故障沿用 Phase 3 语义，保留失败域的来源和原队列，撤销原 token。

普通和物理帧沿用各自的机器驱动。机器新增 `last_errors()`，读取最近一轮根机驱动的原生诊断数组副本。token 保留 `int` 签名与本机有效性校验，签发改用跨机器唯一的递增序列。并行域登记后的转换记录含域内 `path` 和原六字段，独立普通机继续产出六字段记录。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=parallel
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=hfsm
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

五条命令均退出 0。聚合通过数增加 118，与新增套件的断言数一致。故障验证子进程执行 25 条断言并捕获恰好四条预期脚本错误，覆盖守卫、普通更新、物理更新和退出。聚合日志中的两条脚本错误来自既有 Phase 1 故障夹具。独立兼容门禁通过，FSM 业务状态名和宿主引用扫描零命中。测试环境为 Windows 无头运行，其他平台、图形窗口及导出包未验证。

```text
PASS 西域三次转换后的双域活动路径，实际为 { &"west": &"b", &"east": &"a" }
PASS 普通帧实际更新顺序及调用次数，实际为 [&"west.a", &"east.a"]
PASS 物理帧实际更新顺序及调用次数，实际为 [&"west.a", &"east.a"]
PASS 守卫故障帧东域 tick 计数 0 → 1，实际为 1
PASS 并行停止恰好汇总一条退出诊断，实际为 [[&"domain_failed", "west.a"]]
```

## 交付

改动文件

- `addons/gmgf/core/fsm/parallel_machine.gd` 及其 `.gd.uid`
- `addons/gmgf/core/fsm/state_machine.gd`
- `tests/support/parallel_fixtures/domain_pair.gd` 及其 `.gd.uid`
- `tests/support/parallel_fixtures/callback_error_check.gd` 及其 `.gd.uid`
- `tests/unit/parallel/parallel_suite.gd` 及其 `.gd.uid`
- `tests/run.gd`
- `docs/04-modules/CORE_SPEC.md`
- `docs/PROJECT_STATUS.md`
- `docs/modules/P4-02-REPORT.md`

新增 suite 为 `parallel`（118 条）。

门禁输出原文

```text
SUMMARY suite=parallel pass=118 fail=0 skip=0
SUMMARY suite=all pass=1087 fail=0 skip=0
SUMMARY suite=hfsm pass=99 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成项为无。待决事项为无。下一入口是项目负责人复核 P4-02。
