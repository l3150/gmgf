# Phase 1 契约（所有任务包共用的铁律）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


本文件是 Phase 1 六个任务包的公共契约。任务单与本文件冲突时，以本文件为准。

## 引擎与门禁

```
G = C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe
```

固定命令（`--path` 用正斜杠原生路径，不要用 `/c/...` MSYS 路径）：

```
"$G" --headless --path C:/dsh/gmgf --import
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<name>
```

`tests/run.gd` 是 `extends SceneTree` 的入口：

- 解析 `--` 之后的 `--suite=<name>`，缺省 `all`。
- 跑完后**只打一行**机读汇总，格式固定（字段顺序固定）：
  `SUMMARY suite=<name> pass=<n> fail=<n> skip=<n>`
- `fail>0` 时进程 `quit(1)`，`fail==0` 时 `quit(0)`。不得吞错。
- 每个 suite 必须能单独跑。`all` = 按顺序跑全部 suite。

**P1-01 之后这个入口与输出格式冻结**，后续包只往里加 suite，不改协议。

## 铁律

1. **先取证再实现**：改代码前先跑出当前失败/当前空的证据，贴进交付报告。不许凭想象写"应该是这样"。
2. **断言只准加，不准减**：不得删除、跳过、放宽任何已存在的断言与 fixture；不得为了变绿改期望值。要改 fixture，必须证明断言的量和期望值不变。
3. **失败两次就停**：同一个问题连续两次修复失败，停止，写清复现命令与观察到的输出，不要继续猜。
4. **允许路径**：严格按各任务包的"允许路径"。越界写入视为失败，评审会 `git status` 检查。
5. **不提交**：不 `git commit`、不建分支、不 push。改动留在工作区。
6. **不联网**：不查网络、不装依赖、不改引擎。
7. **不做未要求的事**：不加通用抽象、不加"以后可能用到"的开关、不顺手重构别人文件。发现需要新抽象，写进报告的"待决事项"，不要自己实现。
8. **收尾三件套**：跑门禁 → 把最后一行 `SUMMARY` 原文贴进报告 → 报告里列出改动文件、新增 suite、未完成项与待决事项。
9. 所有注释与文档用中文，标识符用英文。GDScript 用静态类型（`func f(a: int) -> int`），公共 API 写 `##` 文档注释。

## 模块与命名约定

- addon 根：`addons/gmgf/`，`plugin.cfg` 保留编辑器插件占位，但 Phase 1 不实现插件功能。
- 模块 ID 用点分小写：`core.bootstrap`、`core.module_manager`、`core.service_registry`、`core.event_bus`、`core.diagnostics`、`demo.score`、`demo.action`。
- 模块清单是 `Resource`（`class_name GmgfModule`），字段：`id`、`version`、`provides: PackedStringArray`、`requires: PackedStringArray`、`enabled: bool`。
- 数据定义与运行时实例分离：定义/配置是 `Resource`，实例状态在运行时对象里，禁止把实例状态写回共享 Resource。
- 跨模块通信只有两条路：**注入的类型化服务引用**（同步调用）与 **EventBus 上的领域事件**（提交后通知）。禁止模块之间 `preload` 对方脚本。
- 依赖方向：`core` 不认识宿主、demo、测试；demo 只经公共 API 使用 core。

## 报告格式（每次交付末尾必须有）

```
## 交付
改动文件：<路径列表>
新增 suite：<name>(<断言数>)
门禁输出：SUMMARY suite=<name> pass=<n> fail=<n> skip=<n>   （原文）
未完成：<无 / 列表>
待决事项：<无 / 列表>
```
