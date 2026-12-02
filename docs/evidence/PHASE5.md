# Phase 5 门禁证据

## 开工取证

2026-12-02，Windows 11 专业工作站版（构建 26300），Godot `4.5.stable.official.876b29033`，仓库 HEAD `8415f36`。开工工作区已有 P5-01、P5-02 的实现和记录。使用最终门禁中的同一引擎入口，依次独立运行 `integration5`、`bt`、`all`，退出码分别为 `1 / 0 / 0`。

```text
FAIL 未知 suite：integration5
SUMMARY suite=integration5 pass=0 fail=1 skip=0
SUMMARY suite=bt pass=110 fail=0 skip=0
SUMMARY suite=all pass=1405 fail=0 skip=0
```

先注册 `integration5` 并加入两条订阅断言，在添加框架代码前复跑 `--suite=integration5`，退出 1。

```text
FAIL 普通与层级机器提供已提交路径的订阅信号
FAIL 栈式机器提供已提交栈顶的订阅信号
SUMMARY suite=integration5 pass=0 fail=2 skip=0
```

| 先红的断言 | 根因 | 修正位置 |
|---|---|---|
| 普通与层级机器提供已提交路径的订阅信号 | 公开接口只有状态查询和批次记录。子机转换也没有向根机发布当次最深路径。 | `state_machine.gd` 第 6 行声明信号，第 128–129 行在启动成功后发布，第 231–232 行在每次成功转换记录提交后发布根机最深路径。 |
| 栈式机器提供已提交栈顶的订阅信号 | 启动和普通转换由内部机器处理，压栈和恢复由栈提交，两个入口都缺少面向栈消费者的提交通知。 | `stack_machine.gd` 第 6 行声明信号，第 34–35、277–278 行转发内部机提交为栈顶，第 94、122–123 行在压栈和弹栈提交后发布。 |

两处框架补丁增加只读结果通知。Phase 5 已有的 `resume`、`RUNNING`、队列和栈深限制按原断言验收。 [普通与层级机器](../../addons/gmgf/core/fsm/state_machine.gd) · [栈式机器](../../addons/gmgf/core/fsm/stack_machine.gd)

## 最终门禁

以下命令均在仓库根执行。首行的 Bash 阶段门禁包含导入、聚合及临时宿主兼容检查。

```powershell
bash tools/run_phase1_gate.sh
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration5
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4
```

`bash tools/run_phase1_gate.sh` 退出 0。阶段门禁输出原文节录如下。

```text
[import] exit=0
[all] exit=0
SUMMARY suite=all pass=1492 fail=0 skip=0
[make_host] exit=0
[compat] exit=0
SUMMARY suite=compat pass=10 fail=0 skip=0
Phase 1 gate exit=0
```

五条独立引擎命令均退出 0，汇总如下。

```text
SUMMARY suite=integration5 pass=86 fail=0 skip=0
SUMMARY suite=all pass=1492 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
SUMMARY suite=integration3 pass=56 fail=0 skip=0
SUMMARY suite=integration4 pass=64 fail=0 skip=0
```

`all` 记录 `PASS 前序套件通过 1405 条`，新增 86 条集成断言和 1 条前序计数断言。`integration3` 与 `integration4` 保持各自独立通过数。聚合日志中的错误及警告行与开工基线一致，来自 Phase 1 探针及 Phase 4 的低分值守卫拒绝。

本机门禁日志在 `%TEMP%`。Bash 汇总日志为 `gmgf-p503-phase1-gate.log`，其逐步日志目录为 `tmp.YxlGmOYd5Z`。各独立命令日志名为 `gmgf-p503-final-<suite>.log`。

## 集成输出节录

```text
PASS 层级初始调用序列，实际 [[&"travel", &"leaf_pose"], [&"set_param", &"pose/a", 2], [&"set_param", &"pose/z", false]]
PASS 重复进入在桥 flush 前后的调用数，实际 [3, 9]
PASS 按每次提交路径交付缺失映射和下一次进入，实际 [[&"travel", &""], [&"travel", &"leaf_pose"], [&"set_param", &"pose/a", 2], [&"set_param", &"pose/z", false]]
PASS 未映射路径诊断码，实际 [&"animation_unmapped"]
PASS 解绑前后计数保持不变，实际 13
PASS 受击帧的动画名与参数，实际 [[&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5]]
PASS 压栈与恢复实际生命周期，实际 ["active.exit", "hit.enter", "hit.exit", "active.resume"]
PASS 恢复后 active.enter 次数，实际 1
PASS 弹栈后从 RUNNING 断点续跑，前置条件未重跑，实际 { "ticks": 2, "conditions": 1, "deduct_ticks": 2 }
PASS 条件为真时恢复扣分的前后值，实际 [20, 12]
PASS 条件为假时另一分支加分的前后值，实际 [12, 15]
PASS 连续两帧的第一帧计数，实际 { "ticks": 4, "conditions": 3, "deduct_ticks": 3 }
PASS 连续两帧的第二帧续跑计数，实际 { "ticks": 5, "conditions": 3, "deduct_ticks": 4 }
PASS 十帧逐帧分数、栈深度和桥调用次数，实际 [[20, 0, 1], [20, 1, 3], [20, 1, 3], [20, 2, 5], [20, 2, 5], [12, 1, 7], [15, 1, 7], [15, 1, 7], [7, 1, 7], [7, 1, 11]]
PASS 战斗三种假动画及参数完整序列，实际 [[&"travel", &"ready_pose"], [&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0], [&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5], [&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0], [&"travel", &"hit_pose"], [&"set_param", &"pose/intensity", 0.5], [&"travel", &"action_pose"], [&"set_param", &"pose/intensity", 1.0]]
```

A20–A23 门禁通过。实际战斗场景使用 `reaction_profile.tres` 启用 `demo.ai`，模块依赖本轮 `demo.battle`、`demo.score` 并由宿主注入定义索引。动画 sink 由宿主在进树前注入。十帧断言以固定步长驱动场景的普通帧入口，另外验证真实 SceneTree 帧提交路径和关闭 AI、关闭桥接的装配。版本 1 存档仍使用稳定活动路径，临时受击和决策断点归运行实例。 [模块契约](../04-modules/CORE_SPEC.md#p5-03-动画桥与战斗决策) · [验收清单](../03-development/ACCEPTANCE_CRITERIA.md#phase-5-验收清单)

## 交付

改动文件

- `addons/gmgf/core/presentation/animation_bridge.gd`
- `addons/gmgf/core/fsm/state_machine.gd`、`addons/gmgf/core/fsm/stack_machine.gd`
- `examples/minimal_demo/main.gd`、`examples/minimal_demo/modules/battle.gd`、`examples/minimal_demo/modules/score.gd`
- `examples/minimal_demo/modules/ai.gd` 及 `.gd.uid`、`examples/minimal_demo/modules/ai.tres`
- `examples/minimal_demo/reaction_demo.tscn`、`examples/minimal_demo/reaction_profile.tres`
- `tests/integration/p5/integration_suite.gd` 及 `.gd.uid`、`tests/run.gd`
- `docs/03-development/ACCEPTANCE_CRITERIA.md`、`docs/04-modules/CORE_SPEC.md`、`docs/04-modules/MODULE_INDEX.md`、`docs/PROJECT_STATUS.md`、`docs/evidence/PHASE5.md`

新增 suite 为 `integration5`（独立 86 条，聚合另检查 1 条前序计数）。门禁汇总原文见[最终门禁](#最终门禁)。

未完成项为无。动画仅验证参数与调用，未验证画面。验证环境为 Windows 无头引擎，其他平台未运行。待决事项为项目负责人复核 Phase 5。改动留在工作区，未提交。
