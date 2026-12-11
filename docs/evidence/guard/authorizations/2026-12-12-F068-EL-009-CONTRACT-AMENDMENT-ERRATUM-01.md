# F068 合同补记 · 勘误 01（ER-01）

**修正对象：** `2026-12-12-F068-EL-009-CONTRACT-AMENDMENT.md`（6,969 B，sha256 `8f4710ab…`，保持不变）
**起因：** 第六轮独立审查 R6-1、R6-2、R6-3（均 S3）指出补记中的三处**转写不准确**——代码与合同正文无冲突，问题全在补记文字。
**效力：** 仅更正表述，**不改变** D1–D6 任何实质裁决、不改变配额（仍 112 / A≤88 / B≤26）、不改变 `allowed_paths`。补记正文按审计要求保持字节不变，以本勘误为准。
**时点：** 2026-12-12

## ER-01（对应 R6-1）§4 D3 表格的 `error` 列写错

原文把「批次级拒绝」一律写成 `error=child_failed`，与实现不符。实测 `addons/gmgf/core/action/runner.gd:109-119`：

| 场景 | 实际 `error` | 实际 `meta.reason` | 代码位置 |
|---|---|---|---|
| 运行中重入 | `reentrant_run` | `batch_running` | `runner.gd:110` |
| 已消费（FINISHED） | `runner_consumed` | `batch_finished` | `runner.gd:112` |
| 已放弃（ABANDONED） | `runner_abandoned` | `batch_abandoned` | `runner.gd:114` |
| 请求过 V2 策略 | `unsupported_policy` | `v2_policy_rejected` | `runner.gd:116` |
| 根为空 | `child_failed` | `invalid_root` | `runner.gd:118` |

其余四行（`invalid_child:<index>`、`malformed_declared_error`、`malformed_runtime_error`、`hook_not_callable`）与实现一致，`error` 均为 `child_failed`。深度骨架拒绝同样为 `child_failed` + `max_depth_exceeded`。

**结论不变：** D3 的实质是「`child_failed` 之外仍有四条错误码，靠 `meta.reason` 消解批次级语义，不新增 V1 错误码」——这一点正确，仅表格把 5 行合并成 1 行时写错了 `error` 列。

## ER-02（对应 R6-2）§5 D4 受控写手的来源写错

原文称「由 policy 声明的受控写手维护」。事实：`tools/governance/policy.json` 的键只有 `schema/rule_version/notes/feature_gate/governance_gate/evidence`，**没有 `controlled` 字段**。受控面实际来自两处：

1. `tools/governance/check_guard.py:945-951` 的 `CONTROLLED_BUILTIN`：`docs/feature-list.json`、`docs/feature-list-revisions.json`、`docs/PROJECT_STATUS.md`、`docs/progress.md`、`docs/evidence/**`；
2. `tools/governance/guard_manifest.json` 的 `controlled`（9 条）：`docs/evidence/feature-baseline.json`、上述四个状态文件，以及 `docs/evidence/{gates,reviews,guard,audit}` 四个子树。

**结论不变：** 三层区分（8 条业务路径 / 受控写手治理产物 / 受控写入不扩张授权）与 `check_paths` 判定一致；仅「policy 声明」应改为「`CONTROLLED_BUILTIN` + `guard_manifest.controlled`」。

## ER-03（对应 R6-3）§7 D6 的「完整副本」口径过宽

原文称「需要可安全持有与比较的完整副本，用 `outcome_dicts()`」。事实（`addons/gmgf/core/action/outcome.gd:86-95`，`:92` 为 `"value": value,`；`make()` `:37` 为 `outcome.value = value_value`）：`to_dict()` **只对 `meta` 做深拷贝**，`value` 原样引用。结果值是引用类型（如 `{"result": {"n": 1}}`）时，快照里的 `value` 与 Runner 内部仍是同一对象，改其内层字段会回写。

**更正口径：** `outcome_dicts()` 保证 `meta` 深拷贝与字典结构独立，**不保证 `value` 值级隔离**；需要独立副本由调用方自行深拷贝。代码侧注释已同步更正（`runner.gd` 的 `outcomes()` / `outcome_dicts()` 文档，本轮提交）。

## 不做的事

未修改补记正文（保持 `8f4710ab…`）；未改变任何 D1–D6 实质内容；未修改合同正文；未修改治理检查器。
