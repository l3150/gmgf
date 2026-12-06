# F062 规格：共享事件总线的重入与丢失（跨模块）

## 一、要解决的问题（已核实现状）

`addons/gmgf/core/events/event_bus.gd:83` 的 `publish_from()`：`_publishing` 为真时直接 `return ERR_BUSY`，内层事件**不投递**，只在 trace 里留一行 `reentrant_publish`。

现在的证明只有 `tests/unit/events/events_suite.gd` 里的单总线、同模块断言：**没有计数口径，也没有「丢了多少、丢的是谁、能不能查」的证据**。跨模块装配之后，A 模块在回调里发事件触发 B，事件会静默消失——除非每个调用方都记得检查 `ERR_BUSY`。

本 Feature 只做一件事：把这个「静默拒绝」变成**可读、可断言、可诊断**的公开只读接口，并用跨模块真实装配证明它没被别的行为顺手改掉。

## 二、允许改动

- `addons/gmgf/core/events/**`
- `tests/unit/events/**`、`tests/run.gd`（只允许新增一行 suite 注册）
- `docs/**`

禁止：`addons/gmgf/core/service/**` 之外的其它 addon 目录、`tools/**`、`tools/governance/**`、`tests/compatibility/**`、`AGENTS.md`、规范文件、`examples/**`。不联网、不加第三方依赖、不 `git commit`。

## 三、接口契约（必须严格按此命名）

```gdscript
## 被拒绝的发布次数：仅统计「广播期间重入导致的 ERR_BUSY」，不统计 ERR_UNAVAILABLE。
func rejected_publishes() -> int

## 最近一次被拒绝的发布。无拒绝时返回 {}；有则返回：
## {"event": StringName, "sequence": int, "rejected_total": int}
func last_rejected() -> Dictionary
```

规则：

1. **实例级**，不是全局静态；新总线从 0 开始。
2. `ERR_BUSY` 每次拒绝 **+1**；同一次重入只算一次。
3. `ERR_UNAVAILABLE`（已 `dispose`）**不计数**——它不是「重入丢事件」，是对象已关闭。
4. 计数只增不减；`dispose()` 之后读仍返回历史值（不重置，便于事后诊断）。
5. `last_rejected()` 返回的是**副本**，调用方修改它不能影响总线内部状态（断言：改返回值后再次读取不变）。
6. `sequence` 是**被拒绝时总线已完成的发布序号**（即当时 `_sequence` 的值），不是被拒绝事件的序号——被拒绝的事件从未成为事件。
7. 不改变任何既有行为：`publish()` 正常路径、订阅顺序、作用域过滤、错误隔离、trace 文案全部保持原样。

## 四、验收标准（每条都要有真实断言）

**接口与计数（7 条）**

1. 新总线 `rejected_publishes() == 0`、`last_rejected()` 为空字典。
2. 单层重入：内层 `publish` 返回 `ERR_BUSY`，`rejected_publishes()` 由 0 变 1。
3. 一次重入只 +1（内层被拒绝后不再触发第二次计数）。
4. 两层嵌套：外层广播完成，其回调里的再次发布被拒（`ERR_BUSY`），被拒事件及其后续回调都不投递，最终计数 == 1。**注意：广播期间任何再次发布都会被拒，不只是「最内层」**。
5. `dispose()` 后的 `publish` 返回 `ERR_UNAVAILABLE`，计数**不变**。
6. `dispose()` 之后 `rejected_publishes()` / `last_rejected()` 仍可读，值不变。
7. `last_rejected()` 返回副本：外部改 `["event"]`/`["rejected_total"]` 后再读，仍是原值。

**跨模块真实装配（5 条）**

8. 用真实 `GmgfModuleInstance` 装配 A、B 两个模块，共用一条总线：B 发布 → A 回调里再发布 → 内层 `ERR_BUSY`，总线计数 0 → 1。
9. 上一条里**外层事件的所有订阅者都收到且只收到一次**（丢的只有内层）。
10. 两个不同模块先后各自重入 → 计数为 2，`last_rejected()` 指向第二次。
11. 不重入的普通跨模块发布（B 发布、A 只订阅不发布）→ 计数保持 0（负向对照）。
12. 模块 `dispose()` 后再发布 → `ERR_UNAVAILABLE`，计数不增（证明 5/6 在跨模块场景同样成立）。

**投递语义（6 条，防「顺手改行为」）**

13. 派发中 `unsubscribe` 自己 → 其余订阅者**仍全部收到**（不跳号、不漏）。
14. 派发中 `subscribe` 新订阅者 → **本次事件不投递给它**，下一次发布才收到。
15. 5 个订阅者 × 1000 次发布 → 每个恰好收到 1000（不丢不重）。
16. 同一发布者连续发布 3 条 → 接收顺序与发布顺序一致（只断言同源顺序，不断言跨源）。
17. 单个 handler 出错（脚本错误）→ 其余订阅者仍收到，总线不断链，且这次不算「拒绝」。
18. 断开后重连 → 计数不串（重连前后的 `rejected_publishes()` 单调，不因重连清零）。

**反向对照（4 条，每条正向断言都要有能抓住破坏的对照）**

19. fixture 里让 `rejected_publishes()` 变成可写/恒 0 → 断言 2 必须失败（证明它不是恒真断言）。
20. fixture 里把重入改成「静默投递」→ 断言 2 与 8 必须失败。
21. fixture 里把 `ERR_UNAVAILABLE` 也算进拒绝 → 断言 5 必须失败。
22. fixture 里让 `last_rejected()` 直接返回内部字典 → 断言 7 必须失败。

**全量（3 条）**

23. 既有 `events` suite 全绿，断言数不减少。
24. 新 suite `events_cross` 全绿且 `pass ≥ 26`。
25. `all ≥ 4222`（基线 4202 + 20）、`compat` 保持 `10/0`。

## 五、交付形态

- 新增 `tests/unit/events/events_cross_suite.gd`，在 `tests/run.gd` 的 `SUITES` 里加 `"events_cross"` 一项并注册 preload。
- 计数器实现放 `event_bus.gd` 内部，不新增类文件（除非必要性可证）。
- 实现者交付：改了哪些行、`--suite=events`、`--suite=events_cross`、`--suite=all`、`--suite=compat` 四条命令的真实 `SUMMARY` 行。
