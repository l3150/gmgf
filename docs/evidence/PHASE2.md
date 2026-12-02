# Phase 2 门禁证据

## 执行环境

2026-12-02，Windows 11 专业工作站版 10.0.26300，Godot `4.5.stable.official.876b29033`，仓库 `C:/dsh/gmgf`。PowerShell 的 `$G` 为 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`。P2-01 至 P2-03 的前置记录见[阶段账本](PHASE2-LEDGER.md)。

## 实施前

| 命令 | 输出摘要 | 结论 |
|---|---|---|
| `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 退出 1，`FAIL 未知 suite：integration2`，`SUMMARY suite=integration2 pass=0 fail=1 skip=0` | 集成入口尚未注册。 |
| `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all` | 退出 0，`SUMMARY suite=all pass=564 fail=0 skip=0` | 复现 P2-03 基线。 |

## P2-04 最终门禁

| 命令 | 输出摘要 | 结论 |
|---|---|---|
| `bash tools/run_phase1_gate.sh` | 导入、`all`、临时宿主生成与兼容执行均退出 0。输出 `Phase 1 gate exit=0`。 | 通过。 |
| `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 退出 0，`SUMMARY suite=integration2 pass=42 fail=0 skip=0` | 通过，达到 20 条门槛。 |
| `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all` | 退出 0，`SUMMARY suite=all pass=607 fail=0 skip=0` | 通过，达到 445 条门槛。进入 `integration2` 时前序套件累计通过 564 条，超过 425 条前序门槛。 |
| `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat` | 退出 0，`SUMMARY suite=compat pass=10 fail=0 skip=0` | 通过。 |

阶段脚本输出的汇总原文如下。

```text
SUMMARY suite=all pass=607 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

外部执行日志目录为 `C:/Users/ADMINI~1/AppData/Local/Temp/gmgf-p2-04-23016dd8-ae53-45b4-a4ad-152df17a1983`。阶段脚本的分步日志见 `C:/Users/Administrator/AppData/Local/Temp/tmp.Nf62ngIRxU`。聚合日志包含 Phase 1 既有的故意失败探针输出。

## 端到端观察

- 实际 `actions.json` 通过校验，索引含两条定义。查询 `demo.complete_action` 得到整数 `power=3`，JSON 原值为 `3.0`。真实按钮提交 3 分，临时副本的 `power` 改为 4 后，新实例提交 4 分。聚合和独立运行均断言原文件路径只解析一次。
- 退出写出隔离的 `user://saves/p2demo.json`，`modules["demo.score"]` 中 `schema_version=1` 且 `data.score=3`。第二个独立计分实例从同一槽恢复 3 分并显示在标签上。
- Demo 读取并重存含 `gameplay.ghost` 的存档，原数据与版本 7 均保留。主档破坏后回退备份，Label 显示摘要。双档损坏后 Label 同时定位两个文件，场景继续运行，退出保留两个原档。
- 非法动作定义在同一次启动中报告越界 `power`、缺少 `label` 和重复 ID，宿主入口撤销。addon 静态扫描命中 0 处。
- `--suite=demo` 的 48 条旧断言通过。限定临时 `APPDATA` 后运行 `& $G --headless --path C:/dsh/gmgf --quit-after 2`，退出 0 并写出默认的 `user://saves/demo.json`。测试断言原文见 [P2-04 集成 suite](../../tests/integration/p2/integration_suite.gd)。

## 实施中红灯

- 首次独立集成的落盘断言失败。测试改用独立 `user://` 后，其根目录尚不存在。测试在进入 Demo 前显式创建隔离根目录。
- 未知模块的原始格式比较曾失败。Godot 内置 JSON 解析把数组中的整数读成浮点数。改用已登记测试模块的 SaveManager 对完整载荷做类型精确保留校验，同时读取原档校验模块版本和备份轮换。
- 首次阶段门禁的 `all` 为 `pass=605 fail=2`，两条失败均为原始动作文件的解析计数。P2-02 的 `data` 套件调用 `clear_cache()`，清除了先运行的 Phase 1 Demo 所缓存的动作定义。聚合入口把 `schema`、`data` 排在 Demo 之前，保留原断言和 fixture，复跑后通过。

## 交付

改动文件

- Demo：`examples/minimal_demo/{main.gd,main.tscn,modules/action.gd,modules/score.gd,data/actions.gd,data/actions.gd.uid,data/actions.json}`
- 测试：`tests/run.gd`、`tests/integration/p2/{integration_suite.gd,integration_suite.gd.uid,README.md}`
- 文档：`docs/{evidence/PHASE2.md,03-development/ACCEPTANCE_CRITERIA.md,04-modules/CORE_SPEC.md,04-modules/MODULE_INDEX.md,PROJECT_STATUS.md}`

新增 suite 为 `integration2`（独立 42 条，在 `all` 内另加 1 条前序计数断言）。

```text
SUMMARY suite=integration2 pass=42 fail=0 skip=0
SUMMARY suite=all pass=607 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

接口变化集中在 Demo。新增定义文件路径与嵌入宿主槽位配置，动作模块接收定义索引，计分模块提供快照导出与还原。沿用 Phase 1 的 Profile 显式分值覆盖和完成提示开关。addon 无改动。未完成项与待决事项均为无。图形窗口交互和导出包未复测。下一入口为项目负责人复核阶段门禁。 [A08–A11](../03-development/ACCEPTANCE_CRITERIA.md#phase-2-验收清单)
