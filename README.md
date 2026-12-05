# GMGF（Godot Modular Game Framework）— 试验仓

一个按设计文档从零长出来的 Godot 4.5 模块化游戏框架：**核心与玩法模块只提供机制，不写死规则**；游戏内容通过 `.tres` / `.json` 声明装配，由宿主装载。

本仓是独立试验仓，不并入、也不从现役项目（`C:\dsh\cardcore`、`C:\dsh\dsh_Shroom_and_Gloom`）复制代码。

## 现在处于什么状态

```
all    4037 / 0        框架门禁（70 个套件）
compat   10 / 0        独立宿主兼容门禁
```

- **框架完成，并已用一局真牌局验收过**：49 条模块 Feature + 3 条装配 Feature（`draw_for` / 卡牌 demo / `heal`）全部交付并逐条独立复核。
- **`examples/card_demo/`**：一局能真打完的卡牌对战（零美术，逻辑层不进场景树，数值全在 `data/*.json`）。它不是游戏，是**验收样本**——模块各自自洽时看不出的缺口，只有组装起来才会露出来。
- **core 19 个模块**：模块清单/依赖、生命周期、事件总线、数据与存档、FSM / HFSM / 并行域 / 栈机 / 行为树 / 动画桥、调度、标签、能力、命令协议、Inspector、8 个 `service.*`。
- **gameplay 21 个模块**：属性、生命、战斗、效果、装备、背包、技能、回合、卡牌、成长、掉落、货币、任务、商店、对话、制作、生成、成就、阵营、AI 决策。
- **6 个扩展包**：cardkit / rpgkit / roguelikekit / survivalkit / cultivationkit / strategykit，只做装配。
- **编辑器工具 8 项**（Phase 7）：模块浏览（文档×磁盘双向比对）、模块安装、项目装配、配置编辑、依赖图（含环检测）、事件监控、状态机监控、数据验证。`addons/gmgf/editor/` 分两层——模型层 headless 可断言，面板层只渲染；`plugin.gd` 32 行只负责注册。

版本与逐项变更见 [CHANGELOG.md](CHANGELOG.md)；逐条实现日志见 [docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md)。

## 60 秒跑起来

需要 Godot **4.5-stable（`4.5.stable.official.876b29033`）**——换版本会让基线数字不可比。

```bash
# 全量 + 兼容门禁（约 3 分钟）
bash tools/gate.sh

# 只跑某个套件
GODOT_BIN=/path/to/godot bash tools/gate.sh cardkit

# 直接手敲也行
godot --headless --path . --import
godot --headless --path . -s res://tests/run.gd -- --suite=all
```

门禁只认一行输出：`SUMMARY suite=<名字> pass=<n> fail=<n> skip=<n>`，`fail>0` 即非零退出。

## 目录

```
addons/gmgf/
  core/        19 个基础模块（不依赖 gameplay）
  gameplay/    21 个玩法模块（只依赖 core 与同层声明）
  kits/        6 个扩展包（只装配，不改核心）
  editor/      8 项编辑器工具（模型层 + 面板层）
  debug/       运行时 Inspector 面板
tests/
  unit/        按模块分套件
  integration/ 跨模块装配（p2..p8 / 各 kit）
  compatibility/ 独立宿主兼容门禁（**守门文件，禁改**）
tools/         gate.sh / run_features.sh / bench.gd / feature_status.py
docs/          设计基线、契约、ADR、模块规范、证据
examples/      card_demo（一局完整卡牌对战，验收样本）/ editor_preview（8 面板截图台）/ visual_demo / service_demo
```

## 设计与工程约定

- **机制不含规则**：`addons/gmgf/**` 里不出现伤害公式、血量上限、卡牌规则这类玩法数值；规则靠声明。这条有源码扫描断言守着。
- **确定性**：随机可播种 / 快照 / 重放；时间可注入；`core/service/**` 禁止出现 `get_tree`、`SceneTree`、`res://` 等引擎符号。
- **释放即干净**：每个服务 `dispose()` 后不持引用，对象池报未归还数。
- **兼容不破**：`compat` 套件用一个与框架无关的独立宿主装载 addon，任何改动都必须让它保持绿。
- **执行者不自审**：任务由执行方实现并自测，`done` 只能由独立复核方在复跑门禁后写入。

## 来源

- 设计来源对话：https://chatgpt.com/share/6b0f23cd-84ec-83e9-98d8-9f1aa7162651 （标题「Godot模块复用设计」），原文抓取保存在本仓：
  - `docs/MODULAR-DESIGN-NOTES.md` —— 模块复用总体思路（一～十六节）
  - `docs/GMGF-DESIGN-BASELINE.md` —— 设计基线 + 工程规范 + AI 协作协议 + 分阶段计划 + 风险红线
  - `docs/CODEX-EXECUTION-NOTES.md` —— 模型分工、执行顺序、Phase 0 提示词原文
- 任务单：`TASK-P0.md`（原文保留，末尾追加本仓执行约束）

## 文档入口

| 想了解 | 看哪 |
| --- | --- |
| 整体设计与分阶段计划 | `docs/GMGF-DESIGN-BASELINE.md` |
| 模块清单与依赖 | `docs/04-modules/MODULE_INDEX.md` |
| 各模块契约 | `docs/04-modules/*_SPEC.md`、各模块目录下 `README.md` |
| 关键决策与理由 | `docs/05-adr/` |
| 阶段验收证据 | `docs/evidence/`、`docs/PHASE*-CONTRACT.md` |
| 58 条 Feature 的拆解与状态 | `docs/feature-list.json`、`docs/features/F0*.json` |
| 想读懂代码从哪下手 | `docs/LEARNING-PATH.md` |
