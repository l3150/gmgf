# 已批准决定 D31–D34（Phase 7：性能基准 + Runtime Inspector）

批准人：项目负责人（用户），2026-12-02，原话「1」。
依据：六个阶段 1626 条断言全在验证语义，**没有一条测量开销**；原文 §13 画出了 Runtime Inspector 界面（运行模块数、事件/秒、异常、事件时间线），仓库里只有数据结构没有面板。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D31 | 基准独立成 `tools/bench.gd`，headless 跑，输出**机器可读 JSON** 到 `docs/evidence/bench/latest.json`，同时打印 `BENCH <项> <值>` 行 | 数字要能跨时间对比。只写进日志的数字三个月后没人能比较 |
| D32 | 基准项固定 11 项（启动、服务解析、事件吞吐、FSM、HFSM、并行、栈、行为树、数据加载、存档、Inspector 记录），每项跑 3 轮取**中位数** | 单轮绝对值受机器和并发影响；中位数对偶发抖动稳健。3 轮太贵就降迭代数，不许减项 |
| D33 | 门禁只卡**宽松上限**：单项单次操作 `> 500 µs` 判红，且 11 项必须齐全、值必须 > 0 | 精确阈值绑定这台机器，换个 CPU 就误报。500µs/次对纯逻辑操作是"慢到不合理"，不是性能目标 |
| D34 | Inspector 分两层：`GmgfInspectorModel`（纯逻辑，`RefCounted`，环形缓冲 + 快照）与 `GmgfInspectorPanel`（`CanvasLayer`，只用代码构造 Control，读 model 渲染）。**断言只打 model，视觉只证 panel** | 混在一起的界面没法测；纯逻辑能 headless 断言，渲染层给人眼看。与 D25 动画桥同一条原则 |

## 边界

- Inspector 只读：不许改模块状态、不许发事件、不许写存档。
- 面板零外部素材（同 D29）：只用 `Label`/`Panel`/`ColorRect`。
- 不改前六阶任何断言；`compat` 必须绿（addon 内不许出现 `res://examples`、`demo.`）。

## 不做

帧级 profiler、火焰图、远程调试、把 Inspector 做成独立 EditorPlugin。
