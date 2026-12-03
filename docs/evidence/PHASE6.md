# Phase 6 门禁证据

## P6-02F HUD 修正

2026-12-03，在 Windows 10.0.26300 上离线执行。引擎为 Godot `4.5.stable.official.876b29033`，截图使用 OpenGL 3.3 Compatibility、AMD Radeon RX 6750 GRE 10GB 和 Git Bash 5.2.37。

- `main.gd` 第 4–12、28、121–132 行改用已提交的反应栈顶 ID 驱动 Demo 动画桥，空栈使用 HFSM 路径 `standby`。第 134–138 行分别显示 HFSM 路径和自底至顶的反应栈，空栈显示 `-`，另显示分数和动画节点。旧 `state_path()` 查询删除，以 `battle_path()` 查询真实 HFSM 路径。第 272–273 行的截图序列日志记录真实 HFSM 路径。 [Demo 脚本](../../examples/visual_demo/main.gd)
- `visual_suite.gd` 第 54–64 行按状态 ID 检查动画映射。第 78–81、98–105 行检查移动和受击的独立 HUD 行，打印受击 HUD 全文和两个虚假路径的匹配结果。第 120–132 行检查静止受击恢复、空栈显示和重返战斗。移动中受击后的恢复断言仍验证返回 `move`。 [视觉套件](../../tests/unit/visual/visual_suite.gd)

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=visual
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
bash tools/capture_visual.sh
bash tools/capture_visual.sh
Get-FileHash -Algorithm SHA256 docs/evidence/visual/idle.png,docs/evidence/visual/move.png,docs/evidence/visual/hit.png
```

导入、三个套件及两次截图命令均退出 `0`。`visual` 从 58 增至 65（新增 7 条），`all` 从开工复跑的 1619 增至 1626，`compat` 为 10。`all` 输出中的既有引擎和夹具错误见下方历史记录。

```text
SUMMARY suite=visual pass=65 fail=0 skip=0
SUMMARY suite=all pass=1626 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

```text
INFO 受击 HUD
HFSM 路径  battle.round.active
反应栈  move → hit
分数  1
动画节点  hit
PASS 检查 HUD 路径 battle.round.hit，移动命中=false，受击命中=false
PASS 检查 HUD 路径 battle.round.move，移动命中=false，受击命中=false
PASS 恢复后的 HUD 仍显示活动回合路径
PASS 恢复后的 HUD 反应栈只剩 active
```

两次运行均在三个动画节点各稳定 12 帧后生成 480×270 PNG。三张图的 SHA-256 互不相同，同名文件两次哈希一致。

| 截图 | 字节数 | SHA-256 |
|---|---:|---|
| [idle.png](visual/idle.png) | 18514 | `773eaecf8eaf1cd8737b6cbea9f8b03fc8d513d32505be95bd3a2589a7094943` |
| [move.png](visual/move.png) | 18523 | `59bf50dc471c5f769cb5f4a41bb803ab866e804cf43097cfe6c0e27b7ac2d97d` |
| [hit.png](visual/hit.png) | 18369 | `2be23ffcbad09f6dd032e5b8e511987a01863ea972d5a8c5072fdd638d63d428` |

逐张打开 PNG 核对四行 HUD 和底部键位说明，文字均完整可读。三张图的 HFSM 行均为 `battle.round.active`，反应栈依次为 `active`、`move`、`move → hit`。本次窗口验证覆盖固定序列的静态截图。窗口键盘交互、动画流畅度和其他平台未验证。下一入口为 Hermes 复核新截图及项目负责人确认 Phase 6 收口。

## P6-03 历史证据

下方记录保留 P6-03 当时的输出。截图链接指向当前工作区中 P6-02F 重新生成的文件。

### 命令

2026-12-02，在 Windows 10.0.26300 的桌面会话中从仓库根离线执行。Godot 为 `4.5.stable.official.876b29033`，窗口截图使用 OpenGL 3.3 Compatibility 和 AMD Radeon RX 6750 GRE 10GB，Git Bash 为 5.2.37，Python 为 3.14.9。

```bash
bash tools/capture_visual.sh
bash tools/capture_visual.sh
ls -l docs/evidence/visual/
python -c "import hashlib,sys;[print(hashlib.sha256(open(p,'rb').read()).hexdigest(),p) for p in sys.argv[1:]]" docs/evidence/visual/idle.png docs/evidence/visual/move.png docs/evidence/visual/hit.png
G=/nonexistent/godot bash tools/capture_visual.sh
```

每次成功截图后另用 PowerShell `Get-FileHash -Algorithm SHA256` 记录三个文件的哈希，逐个对比两次结果。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --version
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=animtree
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=visual
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

### 输出

#### 开工基线

`visual` 退出 `0`，58 条通过，与 P6-02 的报告一致。首轮窗口截图也退出 `0`，写出 10800、11312、10100 字节。三张图的哈希各异。实际打开原图后发现角色被裁在左上角并压住 HUD，背景显示为引擎清屏灰色，底部键位说明消失。场景根为 `Node2D`，直接子级的 `Control` 锚点缺少可用的父容器尺寸。受击帧还落在青绿色向红色过渡前段，首次截图的方块没有显出红色。 [P6-02 门禁报告](../03-development/P6-02-REPORT.md)

将场景根改为铺满视口的 `Control`，将受击动画第二次红色关键帧从 0.28 秒提前到 0.16 秒。截图仍由原脚本驱动，在每个原生节点连续匹配 12 帧后，等 `frame_post_draw` 再调用 `get_viewport().get_texture().get_image().save_png()`。

#### 最终窗口门禁

两次截图命令和文件列表、Python 哈希命令均退出 `0`。以下为两次截图共同的序列和文件输出。

```text
VISUAL_SEQUENCE step=idle path=battle.round.active animation=idle frames=12
VISUAL_SEQUENCE step=move path=battle.round.move animation=move frames=12
VISUAL_SEQUENCE step=hit path=battle.round.hit animation=hit frames=12
C:/dsh/gmgf/docs/evidence/visual/idle.png  16049 bytes
C:/dsh/gmgf/docs/evidence/visual/move.png  16583 bytes
C:/dsh/gmgf/docs/evidence/visual/hit.png  15317 bytes
```

| PNG | 字节数 | SHA-256 |
|---|---:|---|
| [idle.png](visual/idle.png) | 16049 | `d0ec923adc7969dcfdae2ecc6fc195f276843aee59a841f59fb4c8f4a8b95062` |
| [move.png](visual/move.png) | 16583 | `109eff681db6c15d4382ba9bae0450f1930e0cad778bc40e04373e9b276635bd` |
| [hit.png](visual/hit.png) | 15317 | `e9abf523e024170bc92f4700aa8d58d4d89b826b28572656e793e0a2d9e5e190` |

三个 PNG 均解码为 480×270。三者的 SHA-256 互不相同，同名文件两次运行的 SHA-256 各自一致。将 `G` 指向不存在的程序时，脚本退出 `127` 并输出实际 stderr。

```text
Godot 截图失败，exit=127，stderr 如下
tools/capture_visual.sh: line 25: /nonexistent/godot: No such file or directory
```

#### 无头门禁

版本查询和四个套件进程均退出 `0`。以下为汇总原文。

```text
SUMMARY suite=animtree pass=69 fail=0 skip=0
SUMMARY suite=visual pass=58 fail=0 skip=0
SUMMARY suite=all pass=1619 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

`all` 日志含原有 `DynamicProbe` 入树前查找绝对路径的两条引擎错误，以及 `P1-03 BrokenModule._init` 和 `P1-04 subscriber assertion` 两条故意触发的脚本错误。 [Phase 1 原始门禁](PHASE1.md)

### 结论

#### 自动断言证明了什么

| 套件 | 本次通过 | 断言覆盖 |
|---|---:|---|
| `animtree` | 69（达到 35+） | `tree.get("parameters/playback")` 返回原生播放对象，推进后从 `playback.get_current_node()` 读回 `idle`、`move`、`hit`。`tree.get("parameters/pose/intensity")` 读回直接写入的 `0.5` 和经桥写入的 `0.75`。同名请求保留播放进度，未知状态和参数有诊断。 |
| `visual` | 58（达到 20+） | 实际 Demo 的层级、动画图、状态映射、HUD 状态和分数与预期一致。各推进 10 帧后，角色局部横坐标从静止的 `0.000` 变为移动的 `41.250`。受击首帧变红并偏移 `-6.000`，受击栈从 2 层恢复到 1 层。独立无头子进程明确跳过 PNG 写出，三步各稳定 12 帧。 |

`all` 和 `compat` 门禁通过。Phase 6 保留前五阶段的 1492 条聚合基线，最终聚合为 1619 条。

#### 只有人眼能证明什么

以下为执行时逐张打开最终 PNG 所见。D30 的正式人眼确认由 Hermes 复核。 [D27–D30 决策](../05-adr/DECISIONS-D27-D30.md)

| 截图 | 画面观察 |
|---|---|
| [idle.png](visual/idle.png) | 深色背景上，青绿色方块完整显示在水平轨道中央上方。左上 HUD 显示 `battle.round.active`、分数 `0`、动画节点 `idle`。 |
| [move.png](visual/move.png) | 青绿色方块在轨道中央的右侧。左上 HUD 显示 `battle.round.move`、分数 `1`、动画节点 `move`。 |
| [hit.png](visual/hit.png) | 轨道中央附近的方块呈亮红色。左上 HUD 显示 `battle.round.hit`、分数 `1`、动画节点 `hit`。 |

三张图的 HUD 和下方键位说明均可读，角色与文字无重叠。画面证据仅 3 张静态截图，未验证动画流畅度。未执行窗口键盘交互或其他平台复现。

### 交付

- 改动文件为 `examples/visual_demo/main.gd`、`examples/visual_demo/main.tscn`、`docs/evidence/visual/{idle,move,hit}.png`、`docs/evidence/PHASE6.md`、`docs/03-development/ACCEPTANCE_CRITERIA.md`、`docs/PROJECT_STATUS.md`。
- Demo 的场景根类型改为 `Control`。框架公共 API、开关、外部依赖和存档格式均无变更。
- 新增 suite 无。门禁汇总原文见本页「无头门禁」。
- 包内未完成项无。下一入口为 Hermes 人眼复核与项目负责人确认 Phase 6 收口。
- 待决事项无。
