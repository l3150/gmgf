# F050 卡牌 Demo 验收

Windows 11 build 26300，Godot `4.5.stable.official.876b29033`。图形取证使用 OpenGL Compatibility，分辨率为 1080×680。

## 复验

```powershell
$godotF050 = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $godotF050 --headless --path C:/dsh/gmgf --editor --import
& $godotF050 --path C:/dsh/gmgf --rendering-method gl_compatibility --resolution 1080x680 res://examples/card_demo/card_demo.tscn -- --capture=C:/dsh/gmgf/docs/evidence/carddemo
& $godotF050 --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=carddemo
& $godotF050 --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $godotF050 --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
git diff --stat -- addons/
git status --porcelain --untracked-files=all -- addons/
```

| 门禁 | Pass | Fail | Skip | 退出码 |
| --- | ---: | ---: | ---: | ---: |
| `carddemo` | 75 | 0 | 0 | 0 |
| `all` | 3737 | 0 | 0 | 0 |
| `compat` | 10 | 0 | 0 | 0 |

编辑器导入退出 0。全量较指定基线 3662 增加 75 条，达到 3682 条的门槛。两条 Git 路径检查的输出均为空。全量日志保留了已有的探针和守卫诊断。

手动游玩入口为 `res://examples/card_demo/card_demo.tscn`。直接在 Godot 中运行该场景，点击手牌出牌，点击「结束回合」让敌人按数据中的顺序行动。对局结算后可点击「再来一局」。

## 截图与窗口行为

| 状态 | 实测 | 文件 |
| --- | --- | --- |
| 开局 | 第 1 回合，玩家与敌方生命均为 30，能量 3，手牌 5 | [demo_start.png](demo_start.png) |
| 中局 | 第 2 回合，玩家生命 20，敌方生命 12 | [demo_mid.png](demo_mid.png) |
| 结算 | 第 3 回合，敌方生命归零，玩家生命 10，显示「胜利」 | [demo_end.png](demo_end.png) |

窗口流程向场景视口发送鼠标按下和释放事件，成功打出 5 张牌，点击置灰牌后状态相等，从结算点击「再来一局」后与开局状态相等。三张 PNG 均为 1080×680，含不同像素，三个 SHA-256 互异。窗口进程退出 0。Godot 的手柄输入层在启动时记录了 `JoyButton::MAX` 越界诊断。验证覆盖视口鼠标事件，手柄、物理鼠标和其他平台未单独实测。

## 装配和数据

Profile 由 `GmgfModuleHost` 装载，生命与属性由 Demo 适配器注册和释放。Profile 声明效果、牌堆、技能和回合依赖，每个参与者的实例由 CardKit 创建和释放。开局与复局都通过同一个种子初始化随机，再由 `draw_for()` 分发双方手牌。

当前生命与上限读自 `GmgfHealthComponent`，能量上限读自 `GmgfAttributeSet`，余额、手牌、轮次和当前行动者读自 CardKit。存活单位治疗由 Demo 裁剪后使用公开 `configure()` 替换当前生命组件并释放旧组件。抽牌效果与回合补牌共用手牌上限，空牌库采用 CardKit 的 `FAIL` 策略。效果时间由每次成功出牌显式推进。框架公共 API、开关、依赖以及事件与存档协议的 diff 均为空。

## 验收断言

| 条目 | 断言 |
| --- | --- |
| A1 确定性 | `F050-A1-deterministic-log`、`F050-A1-log-cap` |
| A2 扣能、手牌和弃牌 | `F050-A2-energy`、`F050-A2-hand-count`、`F050-A2-discard-instance`、`F050-A2-effect-settled`、`F050-A2-focus-draw` |
| A3 伤害和治疗 | `F050-A3-strike-hp`、`F050-A3-zero-guard`、`F050-A3-mend-hp`、`F050-A3-mend-releases-old-component`、`F050-A3-heal-capped` |
| A4 拒绝出牌 | `F050-A4-insufficient-energy`、`F050-A4-not-player-turn` |
| A5 敌方策略、抽空与回合摘要 | `F050-A5-enemy-priority`、`F050-A5-enemy-skips-unaffordable`、`F050-A5-empty-deck-policy`、`F050-A5-player-refill`、`F050-A5-turn-summary` |
| A6 胜负与锁定 | `F050-A6-win-at-zero`、`F050-A6-win-terminal-lock`、`F050-A6-lose-at-zero`、`F050-A6-lose-terminal-lock` |
| A7 开局和重置 | `F050-A7-opening-deal`、`F050-A7-opening-balances`、`F050-A7-restart`、`F050-A7-repeat-restart`、`F050-A7-restart-releases-old-host` |
| A8 真实状态 | `F050-A8-status-{opening,changed,enemy_turn}-{player_hp,player_max,enemy_hp,enemy_max,energy,energy_max,round,hand,phase}`、`F050-A8-profile-started`、`F050-A8-startup-diagnostic` |
| A9 玩法数字扫描 | `F050-A9-source-rule-literals`、`F050-A9-scanner-controls` |
| A10 UI 数字字符串扫描 | `F050-A10-ui-static-ratios` |
| A11 截图 | `F050-A11-screenshot-demo_start.png`、`F050-A11-screenshot-demo_mid.png`、`F050-A11-screenshot-demo_end.png`、`F050-A11-screenshot-distinct` |
| A12 范围和门禁 | `F050-A12-no-demo-assets`、`F050-A12-addons-clean`、`F050-A12-all-gate`、`F050-A12-compat-gate` |

套件断言与实测输出入口见 [carddemo_suite.gd](../../../tests/unit/carddemo/carddemo_suite.gd)。全量与兼容的数值门槛在进程退出后核对。
