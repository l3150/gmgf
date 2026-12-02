# P5-01 栈式状态机交付报告

## 开工取证

Windows NT 10.0.26300.0，Godot `4.5.stable.official.876b29033`，基线 HEAD 为 `8415f36`。修改前导入和 `all` 退出 0，`stack` 因尚未注册退出 1。

```text
SUMMARY suite=all pass=1152 fail=0 skip=0
FAIL 未知 suite：stack
SUMMARY suite=stack pass=0 fail=1 skip=0
```

## API 与兼容

`GmgfStackMachine` 由调用方显式创建并驱动，复用普通机的登记、转换及进入 token。`GmgfState.resume(context)` 默认调用 `enter(context)`，现有普通机和层级机的签名及调用行为沿用原契约。依赖、功能开关、事件和存档协议均无变更。 [核心规格](../04-modules/CORE_SPEC.md#p5-01-栈式状态机)

直接压栈或弹栈的 `GmgfResult.value` 为记录字典，`state` 指操作后的栈顶，`context` 为本次调用传入值，`depth` 为提交后的层数。弹栈回调里的 `push` 排队到下一次消化，`flush` 可返回其记录。挂起层保留普通机的待处理请求。停机时挂起层也会再收到一次最终 `exit`，因此状态需支持重复清理。同一状态 ID 重复入栈时复用已登记实例。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=stack
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

四条命令均退出 0。聚合增量为 143，与新增套件的断言数一致。独立 `compat` 使用隔离宿主导入 addon。故障子进程执行 11 个检查，捕获两条预期脚本错误。聚合日志另有 Phase 1 已有的两条预期脚本错误。验证在 Windows 无头环境执行，其他平台及图形运行未验证。

```text
PASS base 恢复后的 enter=1，resume=1
PASS 默认 resume 退化为 enter，次数=2，上下文=["首次进入", "默认恢复"]
PASS 弹栈实际调用序列 ["base.enter", "base.exit", "overlay.enter", "overlay.exit", "modal.enter", "modal.exit", "overlay.resume", "overlay.exit", "base.resume"]
PASS 改过的快照 [&"base", &"overlay", &"modal", &"external"]，重新读取 [&"base", &"overlay", &"modal"]
PASS 栈操作实际记录 { "state": &"base", "context": "恢复 base", "depth": 1 }
PASS 停止的实际退出顺序 ["frame_7.exit", "frame_6.exit", "frame_5.exit", "frame_4.exit", "frame_3.exit", "frame_2.exit", "frame_1.exit", "frame_0.exit"]
PASS 待压栈项实际提交记录 [{ "state": &"queued", "context": "退出回调", "depth": 2 }]
PASS 当前栈顶无匹配时拒绝，实际诊断 no_matching_transition
PASS 弹出的临时层异步写入被拦截，实际 [0, 1]
STACK_TRACE push ["base.enter", "base.exit", "overlay.enter", "overlay.exit", "base.resume"]
STACK_TRACE pop ["overlay.exit", "base.resume", "base.exit", "overlay.resume"]
```

## 交付

改动文件

- `addons/gmgf/core/fsm/state.gd`
- `addons/gmgf/core/fsm/stack_machine.gd`
- `tests/support/stack_fixtures/{recording_state,resuming_state,awaiting_state,callback_error_check}.gd` 及对应的 `.gd.uid`
- `tests/unit/stack/stack_suite.gd` 及对应的 `.gd.uid`
- `tests/run.gd`
- `docs/04-modules/CORE_SPEC.md`
- `docs/PROJECT_STATUS.md`
- `docs/modules/P5-01-REPORT.md`

新增 suite 为 `stack`（143 条）。

门禁输出原文

```text
SUMMARY suite=stack pass=143 fail=0 skip=0
SUMMARY suite=all pass=1295 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成项为无。待决事项为无。下一入口是项目负责人复核 P5-01。
