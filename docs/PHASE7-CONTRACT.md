# Phase 7 契约（在 Phase 1–6 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


前六个契约继续有效。本文件追加性能基准与 Inspector 的约束。

## 不能破的

1. **`--suite=all` 的 1626 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名、业务状态名。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 的协议段。

## Phase 7 专属铁律

4. **基准必须可复现**：同一台机器连跑两次，11 项都在、都有值；中位数之间可以差，但不许缺项。
5. **门禁只检查明显性能退化**。P7-01F 按操作类型细化 D33 的宽松上限。纯内存逻辑每次须低于 500 µs，`data_load` 低于 5,000 µs，`save_roundtrip` 低于 20,000 µs，`host_start` 只记录。每次复测打印最慢门禁项的名称和耗时。
6. **Inspector 只读**：不许持有写句柄、不许发事件、不许触发模块切换。它订阅事件总线，只看不改。
7. **Inspector 断言打 model，不打像素**：`inspector` suite 里对 `GmgfInspectorModel` 断言计数、速率、环形缓冲覆盖、快照字段；panel 的视觉效果由截图与人工看图结论承担。
8. **零素材**：面板只用 `Label`/`Panel`/`ColorRect`/`HBoxContainer` 之类内置节点，不许 `.tscn` 里挂外部资源。
9. 不做 profiler、火焰图、远程调试、EditorPlugin（D31–D34）。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `bench` | P7-01 / P7-01F | `fail=0`，`pass>=120`，且 11 项基准值齐全 |
| `inspector` | P7-02 | `fail=0`，`pass>=40` |
| `integration7` | P7-03 | `fail=0`，`pass>=25`，且截图含面板 |
