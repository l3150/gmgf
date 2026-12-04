# F050 最小可玩卡牌 demo —— 实现规格

目的不是做游戏，是**用一局真实可玩的牌局验证框架能不能承载玩法**，并把缺口暴露在明面上。
所有具体数值（生命、能量、卡面数字）都是**数据**，不得写进 `.gd`。

## 一、允许与禁止的路径

| 允许 | 说明 |
|---|---|
| `examples/card_demo/**` | 新目录，全部交付物放这里 |
| `tests/unit/carddemo/carddemo_suite.gd` | 新套件 |
| `tests/run.gd` 里注册 `carddemo` 那一行 | 只加一行，协议段不许动 |
| `docs/**` | 证据与说明 |

| 禁止 | 原因 |
|---|---|
| `addons/**` 任何改动 | 本轮是验证框架，不是改框架。发现必须改框架才能做，**停下来在 SUMMARY 写明**，不要擅自改 |
| `tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh` | 守门文件 |
| `examples/visual_demo/modules/default_profile.tres` | 有断言锁 3 个模块 |
| `project.godot` 主场景 | 保持现状，demo 用自己的场景手动运行 |
| 任何图片/音频/字体素材 | 零素材，纯 `Control` + 主题默认样式 |

## 二、装配

`examples/card_demo/profile.tres` 装配以下模块，通过 `GmgfModuleHost` 启动：

- `service.random`（固定种子可注入）
- `service.time`
- `gameplay.attribute`
- `gameplay.health`
- `gameplay.effect`
- `gameplay.card`
- `gameplay.ability`
- `gameplay.turn`
- `kit.cardkit`

启动失败要给出可读错误，不要静默黑屏。

## 三、数据（放 `examples/card_demo/data/`）

`units.json`——两个单位：

```json
{
  "player": {"id": "player", "name": "玩家", "max_health": 30, "energy_per_turn": 3},
  "enemy":  {"id": "enemy",  "name": "游荡者", "max_health": 30, "energy_per_turn": 2}
}
```

`cards.json`——至少 5 种卡：

| id | 名称 | 费用 | 效果 | 数值 |
|---|---|---|---|---|
| `strike` | 打击 | 1 | `damage` | 6 |
| `heavy` | 重击 | 2 | `damage` | 10 |
| `mend` | 调息 | 1 | `heal` | 4 |
| `focus` | 凝神 | 1 | `draw` | 2 |
| `guard` | 铁壁 | 1 | `heal` | 0（占位，用于测"零值不出错"） |

`deck.json`——玩家牌组 12 张、敌人牌组 10 张，按 id 列出，允许重复。
`enemy_policy.json`——敌人出牌优先级（按卡 id 顺序尝试，能量不够则跳下一张），例如 `["heavy", "strike", "strike", "strike"]`。
所有数值只能出现在 JSON 里；`.gd` 里出现 `6`/`10`/`30` 这类玩法数字即视为不合格（测试要有源码扫描断言）。

## 四、逻辑层 `examples/card_demo/match.gd`

纯逻辑、不依赖 `Node` 与场景，供测试与 UI 共用：

| 方法 | 行为 |
|---|---|
| `setup(host_start_result, seed) -> Error` | 从宿主取 cardkit / health / attribute，按数据建两个单位，`cardkit.start([player, enemy], decks)`，给双方设初始能量；**用 `cardkit.draw_for(参与者)` 给双方各抽 5 张**（F051 新增接口，不要靠 `end_turn` 假造回合来发牌），发完后 `round_number()` 仍是 1、`current_participant()` 仍是玩家 |
| `play_card(card_id: StringName) -> Dictionary` | 当前参与者出牌：校验能量 → `cardkit.play()` → **按卡面效果接到 health**（伤害/治疗）→ `cardkit.resolve_play()` → 更新手牌；返回 `{ok, message, damage, heal, drawn}`。UI 只用这个返回值 |
| `end_player_turn() -> Dictionary` | 结束玩家回合 → 跑完敌人回合（敌人按 `enemy_policy.json` 依次尝试出牌）→ 回到玩家回合开始：能量重置、抽牌至上限 5、`round_number` 加一。返回本轮所有事件摘要 |
| `status() -> Dictionary` | `{player_hp, player_max, enemy_hp, enemy_max, energy, energy_max, round, hand: Array[Dictionary], phase}`，字段全部来自真实模块状态，不许缓存副本 |
| `outcome() -> StringName` | `&""` / `&"win"` / `&"lose"`，由 health 的 `is_dead()` 决定 |
| `restart() -> Error` | 重置到开局（HP 满、能量重置、回合 1、双方重抽），同一进程内可反复调用 |
| `log_lines() -> PackedStringArray` | 战报（最多保留 20 条），每条含实际数值 |

`phase` 取值 `&"player_turn"` / `&"enemy_turn"` / `&"finished"`。

**关键约定：卡牌效果 → 生命的桥由 demo 层做**。`kit.cardkit` 的 `resolve_play()` 只负责"把暂存效果应用到目标"，`gameplay.health` 负责扣血，两者之间没有现成桥梁——这一层接线属于**规则**，写在 `match.gd` 里。UI 不许自己算伤。

## 五、UI `examples/card_demo/card_demo.tscn` + `card_demo.gd`

单场景、`Control` 根、零素材：

```
┌───────────────────────────────────────────┐
│ 玩家 24/30  能量 2/3      回合 3           │  ← 顶栏
├───────────────────────────────────────────┤
│                 游荡者 12/30                │  ← 敌方血条（真状态）
├───────────────────────────────────────────┤
│  [打击 1]  [重击 2]  [调息 1]  [凝神 1]    │  ← 手牌按钮（不可用则置灰）
├───────────────────────────────────────────┤
│ [结束回合]   战报：                        │
│              你使用打击，游荡者 -6 → 12    │
└───────────────────────────────────────────┘
```

- 进度条/标签的数值**只能**来自 `match.status()`；源码扫描断言禁止 UI 里出现 `"24/30"` 这类拼死的字符串（必须 `"%d/%d" % [...]`）。
- 点手牌 → `play_card()` → 刷新；不可出（能量不足/非玩家回合/已分胜负）置灰且点了无效。
- 敌人回合：`end_player_turn()` 同步跑完，UI 立刻刷新（不做逐张动画，避免依赖帧）。
- 结算：`outcome() != ""` 时显示「胜利 / 失败」和一个「再来一局」按钮，点击 `restart()`。
- 战报显示 `log_lines()` 的最后 8 条。

## 六、截图模式

`card_demo.tscn` 支持命令行参数 `--capture=<绝对目录>`：进树后依次截三张
`demo_start.png`、`demo_mid.png`、`demo_end.png`（开局 / 打到一半 / 结算），
每张间隔若干帧保证渲染稳定，然后 `quit()`。
要求：三张**互不相同**（sha256 互异）、**非空白**（尺寸 > 100×100 且非纯色）。

## 七、测试套件 `carddemo`（≥ 20 条断言）

每条断言文案必须打印实测值。必须覆盖：

1. 同一种子跑两遍，`log_lines()` 逐条相同（确定性）
2. 出牌成功后手牌 -1、弃牌 +1、能量按费用扣减
3. 伤害卡按卡面数值扣血（打印 `before → after`）
4. 治疗不超过血量上限
5. 能量不足被拒，且手牌与能量都不变
6. 非玩家回合出牌被拒
7. 牌堆抽空后的行为与 `cardkit` 既有策略一致（打印实测）
8. 敌人回合按 `enemy_policy` 顺序出牌（打印实际出的卡）
9. 玩家 HP 归零 → `outcome()=="lose"`，且之后出牌被拒
10. 敌人 HP 归零 → `outcome()=="win"`
11. `restart()` 后双方满血、回合 1、手牌 5
12. `status()` 每个字段都能对上一个真实模块的读取（例如 `player_hp == health.current_health()`）
13. 源码扫描：`examples/card_demo/**.gd` 内不出现玩法数字字面量（带一个故意违规样本做正向对照，证明扫描器有效）
14. 源码扫描：UI 里没有写死的 `"数字/数字"` 字符串

## 八、完成标准

- `--suite=carddemo` ≥ 20 条，`fail=0`
- `all` ≥ 3653（3633 + 20）、`fail=0`；`compat` 10/0
- `addons/**` 零改动（`git diff --stat addons/` 必须为空）
- `examples/card_demo/` 下无任何图片/音频/字体文件
- 三张截图生成且互异、非空白，落在 `docs/evidence/carddemo/`
- 人能用鼠标点完一局：开局能出牌、能量耗尽的牌置灰、结束回合后敌人行动、胜负可见、能重开
