# P5-02 行为树基础件交付报告

## 开工取证

验证环境为 Windows 11 专业工作站版（构建 26300）和 Godot `4.5.stable.official.876b29033`。基线 HEAD 为 `8415f36`，工作区已有 P5-01 实现。改动前导入退出 0，`bt` 因尚未注册退出 1。首次 `all` 退出 1，终端输出截断，具体失败项未确认。实现前按同一命令复跑，`stack` 与 `all` 均退出 0，符合 P5-01 前置门槛。

```text
FAIL 未知 suite：bt
SUMMARY suite=bt pass=0 fail=1 skip=0
SUMMARY suite=stack pass=143 fail=0 skip=0
SUMMARY suite=all pass=1295 fail=0 skip=0
```

## API 与兼容

新增 `GmgfBTNode`、`GmgfBTStatus`、七种节点和 `GmgfBehaviorTree`。调用方显式装配并在主线程推进。根结构的预检发生在 `set_root`，最多 32 层、512 个节点。装配复用 `GmgfResult`。启用和卸下分别通过安装根和 `set_root(null)` 完成。此次交付沿用现有模块装配、事件及存档契约。 [核心规格](../04-modules/CORE_SPEC.md#p5-02-行为树基础件)

Sequence 与 Selector 保存停在 `RUNNING` 的子节点下标。下一帧用显式栈走回这条路径，已完成的前置节点保持原计数。终态清除复合节点的下标。Repeat 每帧最多完成一轮，子节点成功后重置其子树。Cooldown 从子节点结束时开始计时，以注入时钟判断放行。黑板按同一份 `Dictionary` 的身份绑定，第二份字典会收到 `context_mismatch`，直到调用方重置或更换根。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=bt
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

四条命令均退出 0。聚合增量为 110，与新套件的断言数一致。聚合日志包含已有的 Phase 1 探针报错与 Phase 4 守卫拒绝警告，其中行为树断言全部通过。验证范围为 Windows 无头运行与独立兼容宿主。

```text
PASS Sequence 短路执行顺序 ["first", "rejection"]
PASS Selector 短路执行顺序 ["rejection", "first"]
PASS Sequence 第 1 帧计数 [1, 1, 0]
PASS Sequence 第 2 帧计数 [1, 2, 0]
PASS Selector 第 1 帧计数 [1, 1, 0]
PASS Selector 第 2 帧计数 [1, 2, 1]
PASS Repeat(3) 实际推进 3 次、重置 3 次
PASS 冷却期内子节点新增 tick 次数为 0
PASS set_root 拒绝 33 层，诊断 tree_too_deep
PASS set_root 拒绝 513 个节点，诊断 node_limit
PASS 空树诊断 tree_empty
PASS 不同黑板诊断 context_mismatch
PASS 递归重置的叶节点顺序 ["reset:first", "reset:active", "reset:last"]
PASS 黑板身份与下游实读值 [true, true, 42]
```

## 交付

改动文件

- `addons/gmgf/core/ai/behavior_tree.gd` 及对应的 `.gd.uid`
- `addons/gmgf/core/ai/bt_{status,node,composite,sequence,selector,inverter,repeat,cooldown,condition,action}.gd` 及对应的 `.gd.uid`
- `tests/support/bt_fixtures/recording_action.gd` 及对应的 `.gd.uid`
- `tests/unit/bt/bt_suite.gd` 及对应的 `.gd.uid`
- `tests/run.gd`
- `docs/04-modules/CORE_SPEC.md`
- `docs/04-modules/MODULE_INDEX.md`
- `docs/PROJECT_STATUS.md`
- `docs/modules/P5-02-REPORT.md`

新增 suite 为 `bt`（110 条）。

门禁输出原文

```text
SUMMARY suite=bt pass=110 fail=0 skip=0
SUMMARY suite=all pass=1405 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成项为无。待决事项为无。下一入口是项目负责人复核 P5-02。
