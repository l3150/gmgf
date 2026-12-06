# Phase 4 契约（在 Phase 1–3 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


前三个契约继续有效。本文件只追加层级与并行状态机的约束。

## 不能破的

1. **`--suite=all` 的 870 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名；`addons/gmgf/core/fsm/` 内不许出现业务状态名字面量（`idle`/`acting`/`finished`/`battle`/`prepare` 等）。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tools/run_phase2.sh`、`tools/run_phase3.sh`、`tests/run.gd` 协议段。

## Phase 4 专属铁律

4. **HFSM 只有一套实现**：子机就是 `GmgfStateMachine`，不许另写一个"HFSM 专用机器"复制粘贴核心逻辑；层级靠父状态持有机器的引用。
5. **父子顺序不许含糊**：进入必须 `parent.enter → child.enter`；退出必须 `child.exit → parent.exit`；每层只调一次，测试打印真实调用序列。
6. **inner-first 必须双向验证**：既要测「内层能处理时父层不介入」，也要测「内层不处理时冒泡到父层成功」，还要测「两层都不处理 → 明确拒绝」。
7. **并行域隔离**：一域 `guard` 抛错、一域队列满、一域 `stop()`，都不得影响另一域的状态与计数；错误要出现在汇总诊断里。
8. **记录可追溯**：每次转换的物化记录要带 `path`（点路径）、`from`、`to`、`trigger`、`guard`、`priority`、`context`。
9. 不做 Stack FSM、Animation 状态机、行为树、编辑器可视化、网络同步。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `hfsm` | P4-01 | `fail=0`，`pass>=45` |
| `parallel` | P4-02 | `fail=0`，`pass>=35` |
| `integration4` | P4-03 | `fail=0`，`pass>=20` |
