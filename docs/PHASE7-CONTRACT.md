# Phase 7 契约（在 Phase 1–6 之上追加）

前六个契约继续有效。本文件追加性能基准与 Inspector 的约束。

## 不能破的

1. **`--suite=all` 的 1626 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名、业务状态名。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 的协议段。

## Phase 7 专属铁律

4. **基准必须可复现**：同一台机器连跑两次，11 项都在、都有值；中位数之间可以差，但不许缺项。
5. **门禁不许卡绝对性能目标**：只卡 500 µs/次这条"明显坏掉"的宽松上限（D33）。把门禁调成"必须 < 20µs"这类会让换个 CPU 就变红的写法一律不接受。
6. **Inspector 只读**：不许持有写句柄、不许发事件、不许触发模块切换。它订阅事件总线，只看不改。
7. **Inspector 断言打 model，不打像素**：`inspector` suite 里对 `GmgfInspectorModel` 断言计数、速率、环形缓冲覆盖、快照字段；panel 的视觉效果由截图与人工看图结论承担。
8. **零素材**：面板只用 `Label`/`Panel`/`ColorRect`/`HBoxContainer` 之类内置节点，不许 `.tscn` 里挂外部资源。
9. 不做 profiler、火焰图、远程调试、EditorPlugin（D31–D34）。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `bench` | P7-01 | `fail=0`，`pass>=22`，且 11 项基准值齐全 |
| `inspector` | P7-02 | `fail=0`，`pass>=40` |
| `integration7` | P7-03 | `fail=0`，`pass>=25`，且截图含面板 |
