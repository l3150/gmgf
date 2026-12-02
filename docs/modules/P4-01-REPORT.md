# P4-01 层级状态机交付报告

## 开工取证

仓库基线为 `83f15c0`。Windows NT 10.0.26300.0，Godot `4.5.stable.official.876b29033`。修改前用相同 runner 运行 `all` 和 `hfsm`，分别退出 0 和 1。

```text
SUMMARY suite=all pass=870 fail=0 skip=0
FAIL 未知 suite：hfsm
SUMMARY suite=hfsm pass=0 fail=1 skip=0
```

## 行为与兼容

新增 `GmgfState.child_machine()`、`set_child_machine(machine, initial_child)` 及 `GmgfStateMachine.active_path()`。根机驱动同类型的子机，父先进入、子先退出。最深活动层优先匹配请求，子机队列先消化。根机历史收集本树的提交记录，`path` 取发生转换的层级上的目标点路径。实际行为见 [核心规格](../04-modules/CORE_SPEC.md#p4-01-层级状态机)。

空或不存在的子初始 ID 在父状态 `enter` 前以 `unknown_child` 拒绝，启动时不留活动状态或退出回调。重复挂接返回 `child_already_running`。所属父状态未启动子机时，子机请求返回 `parent_unavailable`。子机 `enter` 抛错时，父状态继续提交，调用结果为成功并携带 `state_error`。守卫抛错拒绝转换并保留整条活动分支。

Phase 3 的现有断言比较完整的六字段字典。为保留 870 条断言和既有调用契约，层级机的转换记录加 `path`，纯普通 FSM 的记录和 `GmgfTransition.materialize()` 继续使用六字段。新增能力通过挂接子机启用，沿用原结果与诊断类型。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=hfsm
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

四条命令均退出 0。独立 `hfsm` 通过 99 条，其中子进程执行 18 条断言并捕获预期的 6 条脚本错误。聚合运行的引擎错误行与基线一致，来自 Phase 1 的探针及故障夹具。兼容宿主门禁通过，FSM 业务状态名和 addon 宿主引用扫描均为零命中。测试机以外的平台、图形窗口及导出包未运行。

```text
PASS 两层实际进入顺序，实际为 ["p.enter", "c.enter"]
PASS 两层实际退出顺序，实际为 ["p.enter", "c.enter", "c.exit", "p.exit"]
PASS 内层实际转换记录与选中 path，实际为 [{ "from": &"c", "to": &"d", "trigger": &"go", "guard": <anonymous lambda>(lambda), "priority": 2, "context": "inner", "path": &"p.d" }]
PASS 父层实际转换记录，来源为父状态 ID，实际为 [{ "from": &"p", "to": &"z", "trigger": &"leave", "guard": <anonymous lambda>(lambda), "priority": 0, "context": "outer", "path": &"z" }]
PASS 冒泡实际回调顺序，实际为 ["d.exit", "p.exit", "z.enter"]
PASS 同批实际路径显示子机队列先消化，实际为 [&"p.d", &"z"]
PASS 三层实际进入顺序，实际为 ["p.enter", "c.enter", "g.enter"]
PASS 三层活动路径与根机历史路径，实际为 [&"p.c.g", [&"p.c.g"]]
PASS 三层实际退出顺序，实际为 ["g.exit", "c.exit", "p.exit"]
```

## 交付

改动文件

- `addons/gmgf/core/fsm/state.gd`
- `addons/gmgf/core/fsm/state_machine.gd`
- `tests/support/hfsm_fixtures/branch.gd` 及其 `.gd.uid`
- `tests/support/hfsm_fixtures/callback_error_check.gd` 及其 `.gd.uid`
- `tests/unit/hfsm/hfsm_suite.gd` 及其 `.gd.uid`
- `tests/run.gd`
- `docs/04-modules/CORE_SPEC.md`
- `docs/PROJECT_STATUS.md`
- `docs/modules/P4-01-REPORT.md`

新增 suite 为 `hfsm`（99 条）。

门禁输出原文

```text
SUMMARY suite=hfsm pass=99 fail=0 skip=0
SUMMARY suite=all pass=969 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成项为无。待决事项为无。下一入口是项目负责人复核 P4-01。
