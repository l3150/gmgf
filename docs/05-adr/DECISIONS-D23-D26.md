# 已批准决定 D23–D26（Phase 5 开工令：Stack FSM + Animation 桥 + 行为树）

批准人：项目负责人（用户），2026-12-02，原话「D3 继续 Stack/Animation/行为树」。
依据：原文 §10.1 五类状态机中剩下的 Stack FSM（「可恢复的临时状态与嵌套流程」）与 Animation State Machine（「动画表现控制」）；行为树不在原文 §10 表格里，但原文模块表有 `gameplay.ai`（AI 决策基础设施，P2），`MODULAR-DESIGN-NOTES` 也把「决策」列进 AISystem，行为树按此落地。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D23 | Stack FSM 用**独立机器** `GmgfStackMachine`（内部持有普通 `GmgfStateMachine`），API：`push(state_id, context)` / `pop(reason)` / `top()` / `depth()`。**pop 后原状态走 `resume(context)`；状态没实现 `resume` 时退化为 `enter`**，且这一点必须被断言固定 | 临时状态（受击、暂停、弹窗）结束后要**恢复**而不是重进；`resume` 与 `enter` 语义不同，混用会导致重复初始化 |
| D24 | 栈上限 8；`push` 超限 → `stack_overflow` 明确拒绝；`pop` 空栈 → `stack_underflow`；`pop` 期间禁止 `push`（入队到下一次 `flush`，同普通 FSM 的重入规则） | 与 P3-01 的队列语义保持一致，避免"弹栈回调里再压栈"这种经典死循环 |
| D25 | Animation **不自造状态机**：Godot 原生 `AnimationTree`/`AnimationNodeStateMachine` 就是动画状态机。框架只提供 `GmgfAnimationBridge`：**纯逻辑映射表**（`状态路径 → 动画状态名/参数`）+ 目标接口（`Callable` 或一个两方法的 sink：`travel(state_name)`、`set_param(path, value)`）。真 `AnimationTree` 适配器作为可选项，**不参与断言** | 原文总则「不重新实现 Godot 的渲染、物理、动画、资源加载」；headless 下没有可信的视觉证据，所以桥必须是纯数据可测的 |
| D26 | 行为树放 `addons/gmgf/core/ai/`，节点基类 `GmgfBTNode`（`tick(context) -> Status`，Status = `SUCCESS`/`FAILURE`/`RUNNING`）。V1 只做：Sequence、Selector、Inverter、Repeat(n)、Cooldown(秒)、Condition、Action 七种；**RUNNING 必须能跨帧续跑**（叶节点自己保存进度或返回 RUNNING 由树重入） | 行为树的全部价值在 RUNNING 与中断语义；只做一次性返回 SUCCESS/FAILURE 的树等于 if-else，无意义。不做黑板（blackboard）之外的记忆体，黑板是 `Dictionary` 显式传入 |

## 阶段边界

前四阶 1152 条不动。Phase 5 三包：Stack（`stack`）、行为树（`bt`）、Animation 桥 + 集成（`integration5`）。

不做：可视化编辑器、动画混合树（BlendTree）、导航/感知（AI 感知另立阶段）、网络同步。
