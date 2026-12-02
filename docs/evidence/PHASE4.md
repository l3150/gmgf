# Phase 4 门禁证据

2026-12-02 在 `C:/dsh/gmgf` 离线执行 P4-03。环境为 Windows NT 10.0.26300.0、Godot `4.5.stable.official.876b29033`、Git Bash `5.2.37(1)-release`。PowerShell 使用以下锁定路径。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
```

## 开工取证

```powershell
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=parallel
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

```text
FAIL 未知 suite：integration4
SUMMARY suite=integration4 pass=0 fail=1 skip=0
SUMMARY suite=parallel pass=118 fail=0 skip=0
SUMMARY suite=integration3 pass=56 fail=0 skip=0
SUMMARY suite=all pass=1087 fail=0 skip=0
```

首条按预期退出 1，证明 `integration4` 尚未注册。其余三条退出 0，P4-02 达到 `parallel >= 35` 和 `all >= 950` 的前置要求。 [P4-02 门禁报告](../modules/P4-02-REPORT.md)

新增套件首次运行得到 `SUMMARY suite=integration4 pass=58 fail=4 skip=0`。四处失败为战斗信封、流程信封、分数信封和禁用后保留的战斗信封。Godot 原始 JSON 解码将数值读成浮点，字典比较区分整数与浮点类型。已修正新用例中字典的预期解码类型，字段、数值、路径和 SaveManager 实际还原均接受验证。既有用例及 `addons/gmgf/**` 无改动。

## 最终门禁

```bash
bash tools/run_phase1_gate.sh
```

```text
[import] exit=0
[all] exit=0
SUMMARY suite=all pass=1152 fail=0 skip=0
[make_host] exit=0
[compat] exit=0
SUMMARY suite=compat pass=10 fail=0 skip=0
Phase 1 gate exit=0
```

引擎导入、聚合测试、独立兼容宿主生成和运行均通过。聚合日志含前序探针 `DynamicProbe` 的两个引擎错误，以及 P1-03 `BrokenModule._init` 和 P1-04 `subscriber assertion` 的预期故障。 [Phase 1 既有证据](PHASE1.md)

```powershell
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3
```

```text
SUMMARY suite=integration4 pass=64 fail=0 skip=0
SUMMARY suite=all pass=1152 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
SUMMARY suite=integration3 pass=56 fail=0 skip=0
```

四条独立命令均退出 0。`integration4` 超过 20 条，`all` 超过 970 条，聚合运行在 `integration4` 之前已有 1087 条通过。独立兼容门禁全绿，`integration3` 的 56 条断言原样通过。 [A16–A19 验收标准](../03-development/ACCEPTANCE_CRITERIA.md#phase-4-验收清单)

## 集成输出节选

```text
PASS all 在 integration4 前通过 1087 条，要求至少 950 条
PASS 装配后的两域路径，实际 { &"battle": &"battle.round.prepare", &"phase": &"idle" }
PASS 无档启动进入顺序，实际 ["battle.enter", "round.enter", "prepare.enter"]
PASS power=3 推进诊断码，实际 ok
PASS power=1 的并行与原生诊断码，实际 [&"domain_failed", &"guard_rejected"]
PASS 内层优先选中的转换记录，实际 { "from": &"active", "to": &"resolve", "trigger": &"resolve", "guard": null::null, "priority": 0, "context": <null>, "path": &"battle.round.resolve" }
PASS 各层都无法处理的触发器明确拒绝，实际 no_matching_transition
PASS 冒泡生命周期顺序，实际 ["active.exit", "round.exit", "ended.enter"]
PASS 场景退树由最深状态向父层依次退出，实际 ["resolve.exit", "round.exit", "battle.exit"]
PASS 场景普通帧驱动战斗入队请求和一次流程更新，实际 [&"battle.round.active", 1]
PASS 子进程恰好产生一条预期脚本错误，实际 [1, 1]
PASS 汇总诊断定位到战斗域及原生 guard 错误，实际 [[&"domain_failed", "battle.battle", "[state_error] guard 回调发生引擎或脚本错误"]]
PASS 故障帧两域实际状态，实际 { &"battle": &"battle.round.active", &"phase": &"finished" }
PASS 故障帧流程实际 tick 计数 1 → 2，实际 1
PASS 故障帧后存档 demo.battle 信封和最深路径，实际 { "data": { "state": "battle.round.active" }, "schema_version": 1.0 }
PASS 战斗快照仅有字符串状态字段
PASS 新宿主读档后的两域路径，实际 { &"battle": &"battle.round.active", &"phase": &"finished" }
PASS 读档 battle、round、active enter 次数，实际 [1, 1, 1]
PASS 读档 prepare、resolve enter 次数，实际 [0, 0]
PASS 还原后的 resolve 可达，实际 battle.round.resolve
PASS FSM 业务名字面量扫描命中 0 处 []
PASS addon 宿主引用扫描命中 0 处 []
```

故障子进程在真实战斗域的根机登记一个带断言的守卫。它以 Phase 3 旧档起步，从 `prepare` 进入 `active`，随后在故障帧将流程从 `acting` 推进到 `finished`。进程退出后，主测试从同一临时槽读取两份状态快照并启动全新宿主。故障子进程输出由主测试验明恰好含一条预期脚本错误并回收 9 条断言。测试还覆盖关闭战斗后原流程独立还原、保留未知模块快照、无效最深路径诊断和原档保留。

## 交付

- 宿主文件为 `examples/minimal_demo/main.gd`、`battle_demo.tscn`、`battle_profile.tres`、`modules/battle.gd`、`modules/battle.gd.uid`、`modules/battle.tres` 和 `modules/phase.gd`。
- 新增 `integration4`，独立运行 64 条，聚合运行 65 条，其中一条核对前序通过数。文件为 `tests/integration/p4/integration_suite.gd`、`guard_fault_check.gd` 和对应 `.uid`，以及 `low_power.json`。`tests/run.gd` 只增补套件注册。
- 文档文件为 `docs/evidence/PHASE4.md`、`docs/03-development/ACCEPTANCE_CRITERIA.md`、`docs/04-modules/CORE_SPEC.md`、`docs/04-modules/MODULE_INDEX.md` 和 `docs/PROJECT_STATUS.md`。
- 新场景配置启用 `demo.battle`，清单声明 `demo.phase` 配对依赖，动作定义索引由宿主注入。战斗域默认用 `battle_demo` 槽位。原计分和流程配置沿用原有行为。`demo.phase` 新增并行登记和普通更新计数入口，既有状态图、计分和存档协议保留。 [宿主接口及兼容契约](../04-modules/CORE_SPEC.md#p4-03-战斗层级并行与存档)
- 本包门禁与交付项已完成。图形窗口手工交互及其他平台未验证。Stack FSM、Animation 状态机和行为树未实施。下一入口为项目负责人复核 Phase 4，无新增架构待决事项。
