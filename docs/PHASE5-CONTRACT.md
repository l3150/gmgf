# Phase 5 契约（在 Phase 1–4 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


前四个契约继续有效。本文件只追加栈、行为树、动画桥的约束。

## 不能破的

1. **`--suite=all` 的 1152 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名；`addons/gmgf/core/**` 内不许出现业务状态名/动作名字面量。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tools/run_phase*.sh`、`tests/run.gd` 协议段。

## Phase 5 专属铁律

4. **`resume` ≠ `enter`**：栈弹出后原状态走 `resume`（默认退化 `enter`），测试必须证明「实现了 resume 的状态弹出后 enter 计数不增加」，否则"恢复"语义等于没做。
5. **栈必须可追踪**：`snapshot() -> Array[StringName]` 返回底→顶的 id 列表；每次 push/pop 的物化记录含 `state`、`context`、`depth`。
6. **行为树必须跨帧**：任何返回 `RUNNING` 的节点，下一帧 `tick` 必须从断点继续，不许重复执行已完成的前置兄弟节点（用计数器断言）。
7. **行为树不许在 tick 里递归出栈**：树深度上限 32，超过 → `tree_too_deep` 明确拒绝，不许栈溢出。
8. **动画桥纯逻辑**：`GmgfAnimationBridge` 在无树、无渲染的进程里可测；断言的是「调用了哪个 sink 方法、参数值是什么、顺序」，不是画面。
9. 不做 BlendTree、可视化编辑器、导航、感知系统。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `stack` | P5-01 | `fail=0`，`pass>=40` |
| `bt` | P5-02 | `fail=0`，`pass>=50` |
| `integration5` | P5-03 | `fail=0`，`pass>=25` |
