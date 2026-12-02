# 已批准决定 D27–D30（Phase 6：真 AnimationTree 适配器 + 可见 Demo + 画面证据）

批准人：项目负责人（用户），2026-12-02，原话「先全部做出来，后续再改」+「B」。
依据：Phase 5 的动画桥只到「纯逻辑 + 伪造 sink」，**没有任何画面证据**；D25 明确写了真适配器「可选、不进断言」。本次把可选项做成真的，并补上人眼可见的证据。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D27 | 新增 `GmgfAnimationTreeSink extends RefCounted`：包住真 `AnimationTree`，`travel(name)` 走 `AnimationNodeStateMachinePlayback.travel()`，`set_param(path, value)` 走 `tree.set("parameters/" + path, value)`；诊断码 `tree_missing`、`not_animation_state_machine`、`unknown_animation_state`、`param_missing` | 适配器是**薄壳**：不许在它里面写状态逻辑，也不许它去 `get_tree()` 之外碰场景树。核心桥（`GmgfAnimationBridge`）保持不变，适配器只是它的 sink 实现之一 |
| D28 | 适配器的证据必须来自**真 AnimationTree**：测试里用代码构造 `AnimationTree` + `AnimationNodeStateMachine` + 三个 `AnimationNodeAnimation`，断言 `travel` 之后 `playback.get_current_node()` 真的变了，且参数写入后 `tree.get("parameters/...")` 读得回 | 伪造 sink 只能证明"我们调用了什么"，证明不了"Godot 认不认"。这一层必须用引擎对象验 |
| D29 | 可见 Demo 独立目录 `examples/visual_demo/`：2D、无外部素材（纯 `ColorRect`/`Polygon2D` 画出来），HUD 显示当前状态路径与分数；用 stack（受击）+ HFSM（battle/round）+ AnimationTree 驱动位移与缩放 | 不许依赖美术资源：素材缺失会让复现失败。所有视觉元素必须由代码/内置图元生成 |
| D30 | 画面证据由**窗口模式截图**产生：`tools/capture_visual.sh` 以 `--display-driver windows --rendering-driver opengl3 --resolution 480x270` 启动，脚本内 `get_viewport().get_texture().get_image().save_png()` 存三张图（idle/move/hit），存 `docs/evidence/visual/` | `--headless` 下 Godot 用 headless display server，**没有像素**，只能纯逻辑断言。视觉结论由 Hermes 亲眼看图后写，不由执行 agent 自述 |

## 边界

前五阶 1492 条不动。三包：`animtree`（适配器，断言真引擎对象）、`visual`（场景结构与接线，headless 可测）、收口（截图 + 人工看图结论）。

不做：BlendTree、3D、骨骼/精灵动画、粒子和后处理。
