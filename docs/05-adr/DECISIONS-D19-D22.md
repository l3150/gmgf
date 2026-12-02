# 已批准决定 D19–D22（Phase 4 开工令：HFSM + Parallel FSM）

批准人：项目负责人（用户），2026-12-02，原话「D2 继续 HFSM/Parallel」。
记录人：Hermes。原文 §10.1 把 HFSM 与 Parallel FSM 列为「复杂角色行为」「相互独立的状态域」两类；Stack FSM 与 Animation 状态机不在本轮。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D19 | HFSM 用**组合**实现：`GmgfState` 可挂一个子 `GmgfStateMachine`；父状态 `enter` 时把子机启动到 `initial_child`，父 `exit` 时**先停子机再退父** | 不引入继承层级，同一套 `GmgfStateMachine` 递归复用；子机生命周期由父状态拥有，父退子必退 |
| D20 | 转换解析 **inner-first**：`request(trigger)` 先问最深活动子机；子机无匹配则该请求**冒泡**到父层（父层的 from 是父状态自己的 id）；父层命中则先停子机再切父层目标；两层都无匹配 → `no_matching_transition` | 这是 HFSM 唯一的语义难点，必须钉死：动作优先给最内层处理，没人处理才升级到父层 |
| D21 | Parallel 用 `GmgfParallelMachine` 组合**命名域**，每域一个独立 `GmgfStateMachine`（独立队列、独立 token、独立历史）；`tick` 按注册顺序逐域推进；**一域出错不影响其它域**，错误汇总进返回的 `GmgfResult.errors` | 对应原文「移动、战斗等相互独立的状态域」；不共享队列是为了避免跨域重入纠缠 |
| D22 | 状态与转换记录一律带**点路径 id**（如 `phase.active`）；存档只存**最深活动路径**；读档按路径逐级 `start`，父与最深子各触发一次 `enter`，不重放中间转换 | 让 HFSM 可存档，且避免恢复时播放一整串转换动画 |

## 阶段边界

四包前一阶 870 条不动。Phase 4 三包：HFSM（`hfsm`）、Parallel（`parallel`）、集成收口（`integration4`）。

P4 结束必须同时成立：Phase 1–3 的 870 条不缩水；三个新 suite 全绿；`compat` 绿；addon 无宿主名与业务状态名；端到端能存/还原 HFSM 的最深路径；并行两域互不干扰且有断言。
