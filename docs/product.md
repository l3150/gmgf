# GMGF — 产品说明（V0.1）

一句话定位：**一套与引擎特性解耦的 Godot 游戏框架**——状态机、事件、数据、存档、服务层与玩法基础件，全部可 headless 断言，宿主只负责装配与呈现。

## 目标用户

自己（框架作者兼首个游戏作者）。使用场景：开新游戏时只写玩法与内容，不重复搭地基；验收方式是跑门禁 + 看 Demo。

## 核心循环（V0.1）

1. 宿主读 Profile → 按依赖顺序装载模块。
2. 模块向注册表注册服务，向事件总线声明主题。
3. 玩法模块通过状态机与事件推进，数据从 `.tres`/`.json` 加载。
4. Inspector 实时显示模块数、事件率、异常与时间线。
5. 存档落到单文件 JSON，带版本与原子替换。

## 模块清单

权威定义见 `docs/GMGF-DESIGN-BASELINE.md`（41 个模块）；**实际进度以 `docs/feature-list.json` 为准**，本文不复制状态。

- **core（11）**：bootstrap、module_manager、service_registry、config、event_bus、state_machine、diagnostics、command、tags、scheduler、capability
- **service（10）**：data、save、random、time、settings、pool、input、localization、audio、scene
- **gameplay（20）**：attribute、health、combat、effect、ability、turn、card、inventory、equipment、progression、loot、currency、quest、shop、dialogue、crafting、spawn、achievement、faction、ai
- **扩展包（6）**：CardKit、RPGKit、RoguelikeKit、SurvivalKit、CultivationKit、StrategyKit

已完成但文档未单列的三项基础设施：行为树（`core/ai`）、动画桥与 AnimationTree 适配器（`core/presentation`）、Runtime Inspector。

## 依赖方向

```
core（bootstrap/registry/events/diagnostics）
  └─ service（data/save/random/time/settings/pool/input/localization/audio/scene）
        └─ gameplay（attribute → health → combat → effect → ability）
              └─ kits（组合若干 gameplay 模块）
```

横切：`core.command`、`core.tags`、`core.scheduler`、`core.capability` 被各层引用，不处在主链上。

## 视觉方向

零美术素材。所有示例只用色块与文字，目的是让断言能读真实数字，而不是让画面好看。

## 音频方向

不适用（本阶段不播放真实音频，`service.audio` 只产出播放请求）。

## 边界（V0.1 明确不做）

真实渲染管线优化、联网、平台分发、编辑器插件、内容数据本身。框架只提供机制，不提供游戏规则数值。

## 变更历史

| 日期 | 变更 | 原因 |
|---|---|---|
| 2026-12-03 | 建立产品说明与 48 条 Feature 计划 | 改用 Feature 驱动交付，模块按依赖顺序逐个验收 |
| 2026-12-03 | 追加 `service.*` 八个模块（D35–D38） | 先把与玩法无关的平台层做完 |
