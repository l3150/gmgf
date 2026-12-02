# Phase 3 门禁证据

2026-12-02 在 `C:/dsh/gmgf` 执行 P3-03。环境为 Windows NT 10.0.26300、Godot `4.5.stable.official.876b29033` 和 Git Bash `5.2.37(1)-release`。工程及兼容宿主均以锁定引擎离线验证。PowerShell 中的 `$G` 为以下程序。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
```

## 开工取证

```powershell
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm_async
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3
```

```text
SUMMARY suite=fsm_async pass=86 fail=0 skip=0
SUMMARY suite=all pass=813 fail=0 skip=0
FAIL 未知 suite：integration3
SUMMARY suite=integration3 pass=0 fail=1 skip=0
```

前两条退出 0，分别超过 35 和 687 的开工门槛。第三条按预期退出 1，证明当时尚无该 suite。首次编写 suite 后，Godot 拒绝直接比较 `PackedStringArray` 和 `Array`，随后将预期记录也声明为 `PackedStringArray`。首次运行的 `SUMMARY suite=integration3 pass=49 fail=3 skip=0` 来自三处原始 JSON 计分字典比较。Godot 直接解码 JSON 数字为浮点数，调整后的断言逐项检查模块数量、字段数量、数值类型及原分值。回读仍经过 SaveManager，并通过计分模块的整数校验。核心 addon 无改动。

## 最终门禁

在 Git Bash 执行阶段门禁。

```bash
bash tools/run_phase1_gate.sh
```

```text
[import] exit=0
[all] exit=0
SUMMARY suite=all pass=870 fail=0 skip=0
[make_host] exit=0
[compat] exit=0
SUMMARY suite=compat pass=10 fail=0 skip=0
Phase 1 gate exit=0
```

导入、聚合测试、兼容宿主构建及运行全通过。导入将 `examples/video/rollback_trace.gd` 缺失的 `.uid` 从缓存生成，门禁后清理了该范围外产物。聚合日志中的 `P1-03 BrokenModule._init` 及 `P1-04 subscriber assertion` 是前序套件的故意故障，套件继续完成并保持 `fail=0`。

在 PowerShell 单独复跑以下命令。

```powershell
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm_async
```

```text
SUMMARY suite=integration3 pass=56 fail=0 skip=0
SUMMARY suite=all pass=870 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
SUMMARY suite=fsm pass=120 fail=0 skip=0
SUMMARY suite=fsm_async pass=86 fail=0 skip=0
```

五条均退出 0。必跑门禁共四条，`integration3` 超过 20 条、`all` 超过 707 条。运行时核对的前序通过数仍为 813，聚合新增 56 条集成断言及 1 条前序计数断言。最后两条单独复验 A12–A14。 [Phase 3 验收清单](../03-development/ACCEPTANCE_CRITERIA.md#phase-3-验收清单)

## 集成输出节选

```text
PASS all 在 integration3 前通过 813 条，开工基线 813
PASS 同一宿主装配并发布计分、动作和流程三个模块
PASS 无档启动实际调用 enter 顺序 ["idle"]
PASS 等待一帧仍未计分，分数 0
PASS 等待两帧后分数 0 → 3，registry power=3
PASS 旧异步计分恢复后被 token 拦截，旧 token=[2]，分数=0
PASS 完成守卫拒绝 power=2，诊断码=guard_rejected，目标=finished
PASS p3finished 档内 demo.phase.state=finished，schema_version=1.0，只含字符串状态 ID
PASS finished 读档只调用一次 enter，记录 ["finished"]
PASS p3acting 档内 demo.phase.state=acting，schema_version=1.0，只含字符串状态 ID
PASS acting 读档直接进入一次，记录 ["acting"]
PASS 读档后两帧无异步计分或拦截，acting 不重放 await
PASS FSM 业务状态名扫描命中 0 处：[]
PASS addon 宿主引用扫描命中 0 处：[]
```

结果还覆盖旧的计分档、关闭流程时保留该模块快照、无效状态的字段诊断及原文保留。两端按 P2 存档规则使用标量，原始 JSON 快照显示的 `1.0` 是 Godot 对 `schema_version=1` 的数字解码结果。

## 交付

- 演示路径包括 `examples/minimal_demo/main.gd`、`main.tscn`、`phase_demo.tscn`、`phase_profile.tres` 和 `modules/phase.gd`、`phase.gd.uid`、`phase.tres`。
- 新增 `integration3` 及 `tests/integration/p3/integration_suite.gd`、`integration_suite.gd.uid`，仅在 `tests/run.gd` 添加 suite 注册分支和列表项。断言为独立执行 56 条，聚合执行 57 条。
- 文档包括 `docs/evidence/PHASE3.md`、`docs/03-development/ACCEPTANCE_CRITERIA.md`、`docs/04-modules/CORE_SPEC.md`、`docs/04-modules/MODULE_INDEX.md`、`docs/PROJECT_STATUS.md`。
- `demo.phase` 由三模块场景的 Profile 启用，硬依赖 `demo.score`，由装配根注入定义 registry 和 `SceneTree`。新的版本 1 模块快照与旧计分档兼容。 [宿主流程契约](../04-modules/CORE_SPEC.md#p3-03-演示流程与存档)
- 本包交付项均已完成。实机图形窗口手工点击及其他平台未运行。下一入口是项目负责人复核 Phase 3，无新增架构待决事项。
