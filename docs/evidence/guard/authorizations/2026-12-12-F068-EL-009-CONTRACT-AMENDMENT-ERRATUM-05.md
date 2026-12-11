# F068 合同补记 · 勘误 05（ER-16）：`invalid_child` 发射点的函数归属

**修正对象：** 勘误 04 §ER-12 表格第 6 行括号内的归属说明
**起因：** 第十轮独立审查 R10-1（S3，`verdict=pass`，findings 仅此 1 条）
**效力：** **纯文档更正**，不改代码、不改断言、不改证据。**时点：** 2026-12-12

## ER-16

勘误 04 §ER-12 第 6 行写「`runner.gd:135` … （`expand()` 内）」，**归属错**：`runner.gd` 里没有 `func expand()`；`expand()` 是 `GmgfAction` 的方法（`addons/gmgf/core/action/action.gd:37`）。

实测（`grep -n '^func ' addons/gmgf/core/action/runner.gd`）：`begin()` 占 `111-143`，`_visit()` `145`，`_execute()` `184`，`_rejection()` `242`。

`:135` 的上下文（`begin()` 内、`root.expand()` 之后的子项校验循环）：

```gdscript
:128    var children: Array = root.expand()      # 在这里调用 action.expand()
:129    for index: int in children.size():
:130        if not (children[index] is GmgfAction):
:131-134        # 回退 RUNNING→IDLE（ABANDONED 保留）
:135            return [_rejection(INVALID_INPUT, "invalid_child:%d" % index)]
```

**正确表述：** 「`runner.gd:135`（`begin()` 内、`root.expand()` 的子项校验循环）」。

**不受影响：** 行号 135、`error = child_failed`、`meta.reason = invalid_child:<index>` 以及「6 个 `child_failed` 发射点」的结论全部不变。

## 边界声明

本勘误**不改变** F068 的代码审查对象：仍为候选 `882c18c`、证据 `f068-20261212e`（第十轮 `pass`，1×S3）。本文件为文档追加，不进入代码摘要的判定链；若 Owner 需要「文档更正后重新取证」，需另行指示。

## 复算命令（勘误 04 §末四条之外增补一条）

```bash
cd C:/dsh/gmgf
grep -n '^func ' addons/gmgf/core/action/runner.gd      # 判定「在哪个函数内」，不靠行号归属
sed -n '126,136p' addons/gmgf/core/action/runner.gd
```
