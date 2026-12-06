# Phase 6 契约（在 Phase 1–5 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


前五个契约继续有效。本文件只追加真动画适配器与可见 Demo 的约束。

## 不能破的

1. **`--suite=all` 的 1492 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名、业务状态名。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 协议段。

## Phase 6 专属铁律

4. **适配器不许有状态**：`GmgfAnimationTreeSink` 只做翻译（名字 → `travel`/`set`）与错误上报，不许记录当前状态、不许缓存、不许决定该播什么。
5. **真引擎断言**：`animtree` suite 里必须至少有三条断言读的是 Godot 对象状态（`playback.get_current_node()`、`tree.get("parameters/...")`、`tree.get("parameters/playback")` 的类型），不能全是我们自己记的调用日志。
6. **视觉 Demo 零素材依赖**：`examples/visual_demo/` 里不许出现 `.png`/`.svg`/`.import` 之外的二进制美术资源；一切图形用 `ColorRect`/`Polygon2D`/`Label` 生成。
7. **截图必须能复现**：`tools/capture_visual.sh` 一条命令跑完并产出三张 PNG；失败要打印实际退出码与 stderr，不许静默。
8. 不做 BlendTree、3D、骨骼动画、粒子（D27–D30）。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `animtree` | P6-01 | `fail=0`，`pass>=30` |
| `visual` | P6-02 | `fail=0`，`pass>=20` |
| （收口） | P6-03 | `all` 全绿 + 三张 PNG 存在且非空 + 人工看图结论 |
