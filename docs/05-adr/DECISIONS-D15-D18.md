# 已批准决定 D15–D18（Phase 3 开工令：状态机）

批准人：项目负责人（用户），2026-12-02，原话「继续 Phase 3 状态机」。
记录人：Hermes。口径按原文 §10 取，偏差已注明理由。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D15 | **只做普通 FSM**。HFSM / Parallel / Stack / Animation 状态机不做，留候选 | 原文 §10.1 明写「V1 优先实现普通 FSM，不提前实现所有高级状态机类型」 |
| D16 | 状态基类 `GmgfState extends RefCounted`，**保留**原文的 `signal transition_requested(target_state)` 与 `enter/exit/update/physics_update/can_enter` 签名；不继承 `Node` | 原文写 `extends Node`，但状态不该持有场景树生命周期，否则无头测试与模块卸载都变复杂；语义不变，只换宿主基类。Node 适配层留 Phase 6 |
| D17 | 转换**表驱动**：`GmgfTransition` 必带 `from/to/trigger/guard/priority/context`；同一 `(from, trigger)` 多条时取 `priority` 最大者；重入请求**入队**（FIFO，上限 8，超限拒绝并诊断），队列在 `tick()`/`flush()` 里消化，**不在 `request()` 内部递归切换** | 原文 §10.3 的六个字段 + §10.5「排队处理或明确拒绝」；不在 request 内递归是为了避免深栈与半切换状态 |
| D18 | 异步状态用**单调递增 token**：`machine.issue_token()`；awaiter 回来后必须 `machine.is_token_valid(token)` 才允许写数据；`stop()` 让所有 token 失效；状态退出也让它自己那次 `enter` 里拿的 token 失效 | 原文 §10.5「异步状态必须支持取消或失效检测，防止已退出的状态在 await 结束后继续修改游戏数据」 |

## 阶段边界

Phase 3 三包：核心（状态 + 转换表 + 队列，suite=`fsm`）、异步与生命周期（suite=`fsm_async`）、与模块/存档集成 + 收口（suite=`integration3`）。

P3 结束必须同时成立：
- Phase 1+2 的 607 条一条不少；
- `fsm`、`fsm_async`、`integration3` 全绿；
- `compat` 仍绿，addon 无宿主引用；
- 端到端：模块持有状态机 → 状态由数据驱动（用 P2 的定义）→ 异步状态被取消后不能改分 → 存档记当前状态 id → 新宿主读档回到该状态并触发 `enter`。
