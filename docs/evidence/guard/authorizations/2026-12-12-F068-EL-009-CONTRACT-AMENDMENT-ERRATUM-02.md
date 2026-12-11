# F068 合同补记 · 勘误 02（ER-04～ER-07）

**修正对象：** `2026-12-12-F068-EL-009-CONTRACT-AMENDMENT.md`（正文保持字节不变）与同目录 `.manifest.json`
**起因：** 第七轮独立审查 R7-1、R7-2、R7-3、R7-4、R7-5（均 S3）指出勘误 01 未覆盖的同族残留：深度行的错误码写反、manifest 机器可读字段未同步、行号指针错、A5a 措辞与断言集合脱节。
**效力：** 仅更正表述与指针；**不改变** D1–D6 任何裁决、不改变配额。**时点：** 2026-12-12

## ER-04（R7-1）深度骨架拒绝：`max_depth_exceeded` 是 `error`，不是 `reason`

补记 §4 第 6 行与勘误 01 均写作 `error=child_failed / meta.reason=max_depth_exceeded`，**与实现相反**。实测 `addons/gmgf/core/action/runner.gd:154-159`：

```gdscript
if depth > max_depth():
    batch.append(GmgfActionOutcome.make(
        action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null,
        MAX_DEPTH_EXCEEDED, {"depth": depth, "limit": max_depth()}, parent_id_value,
    ))
```

即：`error = MAX_DEPTH_EXCEEDED`（常量 `&"max_depth_exceeded"`，`runner.gd:22`），`meta` 只有 `{depth, limit}`，**没有 `meta.reason`**。测试侧一致：`action_lifecycle_suite.gd:81-85` 断言 `deep.error == GmgfActionRunner.MAX_DEPTH_EXCEEDED`。

**因此 D3 的 `meta.reason` 取值集合应为 9 项，不含 `max_depth_exceeded`：**
`batch_finished` / `batch_running` / `batch_abandoned` / `v2_policy_rejected` / `invalid_root` / `invalid_child:<index>` / `malformed_declared_error` / `malformed_runtime_error` / `hook_not_callable`。

**结论不变：** 未新增 V1 错误码；`child_failed` 仍是 6 项（`invalid_root`、`invalid_child`、两条 malformed、`hook_not_callable`、以及无 reason 的其它路径不属本表）。

## ER-05（R7-2/R7-3）manifest 的机器可读字段与勘误 01 脱节

- `decisions.D4.controlled_writers` 原为 `policy.controlled`（不存在该字段）→ 已改为 `CONTROLLED_BUILTIN check_guard.py:945-951 + guard_manifest.controlled(9)`。
- `decisions.D6.outcome_dicts` 原为 `deep copy` → 已改为 `meta deep copy; value shared by reference (引用类型不隔离)`。
- `decisions.D3.reason_set` 原含 `max_depth_exceeded` → 已移除，改为 9 项（见 ER-04）。

manifest 不是字节冻结对象（第七轮前已因勘误 01 更新过），故按同族口径同步更正；补记正文保持不变。

## ER-06（R7-4）§5 的行号指针

`auth_scope_problems` 的 `def` 在 `tools/governance/check_guard.py:1895`，原写 `1938`（该行是函数体内的注释）。其余三处指针正确：`controlled_patterns` `:954`、`field_delta`/`field_guard` 段 `:1069`、`delta_paths` `:1016`。

## ER-07（R7-5）A5a 措辞与断言集合对齐

补记 §3 的 A5a 文句含「计数互不累加」。第七轮处置（R6-4）删除了两条由测试自驱、对实现无判别力的计数断言，改为断言「Runner 各自持有宿主注入的泵、Context 为不同实例」。因此：

- **A5a 的判据应读作：**「两个 Runner 的 Context 是不同实例，且各自持有宿主注入的泵」；
- 「计数互不累加」不再由 F068 断言（它本就不可由 F068 断言——Runner 在 V1 不调用泵）；如需验证泵调度，属于 F072。

## 本轮同时的代码侧更正（测试文件，均属 allowed_paths）

| 项 | 改动 | 依据 |
|---|---|---|
| A5a 断言 | 改为 `runner_a.context().pump == ctx_a.pump and runner_b.context().pump == ctx_b.pump`，保留不同实例判定 | R7-6（原断言 4 子句有 3 个自证） |
| 快照断言注释 | 补「只有 meta 深拷贝，value 原样引用；本例 value 为 int，仅证值类型不回写」 | R7-7（R6-3 同族越界表述） |

## 不做的事

未修改补记正文；未修改合同正文；未修改治理检查器；未 baseline/seal。
