# F068 合同补记（EL-009 Owner 批准，D1–D6）

**类型：** `CONTRACT-AMENDMENT-RATIFICATION`（合同补记，**非**合同正文修订）
**Feature：** F068「执行层 Action 值类型 + 同步 Runner 骨架（EL-1 前半）」
**批准依据：** `GMGF-EL-009：F068 验收整改与 G-017 治理修复任务令` 第二节（D1–D6）+ Owner 2026-12-12 第一轮裁决四项
**批准人：** Project Owner　**执行人：** Hermes　**落库时点：** 2026-12-12
**正式仓基线：** `cbaef20f68179647ff49ecb024da03085569a037`

## 0. 效力声明（先读这段）

1. 本补记**只**对下面 D1–D6 六项生效；与合同正文冲突时，这六项**以本补记为准**；六项之外的任何条款，以 `docs/features/F068.json` 正文为准。
2. 本补记**不改变** `allowed_paths`（仍为 8 条）、不改变 `depends_on`、不改变 Feature 边界、不新增验收路径。
3. **本补记不是机器验证的合同修订。** `check-paths` / `feature_status audit` / `check_guard verify` 只读取合同正文与授权文件，**看不到本补记的任何内容**；机器检查全绿不构成本补记已被验证的证据。
4. 本补记的正确性只由两件事担保：**Owner 批准**，以及**独立审查者按「合同正文 + 本补记」重新判定 A1–A12** 后出具的审查记录。二者缺一，本补记不成立。
5. 合同正文保持字节不变，因此 `spec_digest` 不变、原冻结授权继续有效；本轮**没有**执行重新冻结、`baseline` 或 `seal`。

## 1. 被补记的合同摘要（可复算）

| 项 | 值 |
|---|---|
| 合同文件 | `docs/features/F068.json` |
| 合同 `spec_digest`（治理面计算，`F068-auth.json` 记录） | `c04977be0770aa0f8e5b4a9761985bfe50009802d37fc309e11149a6130949c2` |
| 合同 blob（`git rev-parse HEAD:docs/features/F068.json`） | `41d89b272d0a99fd8330c6e4896c7c78cc1c9010` |
| 合同 blob 字节数 / LF 归一化 SHA-256 | 2,673 B / `0040d626f083dc5f7c84a1b5af61a1cf63bc540a8af9e2b1a5bc14f9ecc8618e` |
| 冻结授权 | `docs/evidence/guard/F068-auth.json`（`frozen_at=2026-12-10T16:22:53Z`、`base_commit=708447a…`、`rule_version=G-001A/2`） |
| 本补记摘要 | 见同目录 `2026-12-12-F068-EL-009-CONTRACT-AMENDMENT.manifest.json` 的 `amendment_sha256`（补记无法在自身内写入自己的摘要） |

## 2. D1 — 断言配额

**批准值：** 上限 **112**（现状 **110**，+1 条 D3 对照断言后 **111**）；套件级上限 `action_lifecycle ≤ 88`、`reentry_parallel ≤ 26`。

**取代：** 合同 `notes` 中的「断言配额 39（T6 13 + T7 12 + T8 14）」——该数字按「测试用例数」折算断言数，属规划期口径错误，予以废止。

**规则：**
- 新增断言必须带 `F068-A×` 判据前缀；无前缀不计入达标线。
- 超出上限时 `await` 拒绝通过。
- 不得为凑配额删除有价值断言；冗余项只能「等价合并」并在提交信息注明。

## 3. D2 — A5 验收边界

**取代合同 A5 全文：**

```
A5：两个 Runner 并行合法：各自 Context 隔离（transforms / vetoes / pump / random 注入点互不共享），
重复 id 判定、order_log() 与 outcomes() 互不串扰。
F068 不验证泵调度：Recorder 实际记录与 4096 批次上限由 F071 独立验证；
真实 Pump 调度与 pumps=[2,2] 由 F072 的独立集成测试验证。
A5a（F068 内）：Context 注入点在两个 Runner 之间按实例隔离、计数互不累加——仅此，不主张泵联调。
```

**结论性事实：** F068 **未**完成 Pump 联调，且**不得**在验收记录中宣称完成。F072 必须包含独立集成测试，不得以 F068 的 Context 计数夹具替代。

## 4. D3 — `child_failed` 使用边界

**在 F068 内 `child_failed` 承担两类语义**，由 `meta.reason` 消解，不新增 V1 错误码：

| 场景 | `error` | `meta.reason` |
|---|---|---|
| 批次级拒绝（已消费 / 重入 / 放弃 / 策略不支持 / 根为空） | `child_failed` | `batch_finished` / `batch_running` / `batch_abandoned` / `v2_policy_rejected` / `invalid_root` |
| 畸形子项（非 `GmgfAction`） | `child_failed` | `invalid_child:<index>` |
| 声明错误非字符串 | `child_failed` | `malformed_declared_error` |
| 运行时错误非字符串 | `child_failed` | `malformed_runtime_error` |
| 钩子非 Callable | `child_failed` | `hook_not_callable` |
| 深度骨架拒绝（深度 2+） | `child_failed` | `max_depth_exceeded` |

**约束：** §14 错误码族冻结不变；F069 若需细分必须另立 ADR。本项批准**新增 1 条对照断言**：同一批次内两种不同 `meta.reason` 必须可区分（110 → 111）。

## 5. D4 — A12 授权面口径

**取代合同 A12 全文：**

```
A12：业务面 diff（git diff --name-only）⊆ 8 条 allowed_paths；
治理产物（docs/evidence/**、docs/feature-list.json、docs/progress.md、docs/PROJECT_STATUS.md）
由 policy 声明的受控写手维护，既不属业务授权面，也不因此为业务代码扩大任何授权；
其余任何新路径一律视为越权。check-paths --feature F068 ok / violations=0。
```

**依据：** 与 `check_guard.py` 实际判定一致——`controlled_patterns(manifest)`（954）排除上述受控路径，`field_guard`（1069）/`auth_scope_problems`（1938）/`delta_paths`（1016）各司其职。受控写入 ≠ 授权扩张。

## 6. D5 — F063-C25 治理债务（登记，不实施）

`tests/unit/health/health_ownership_suite.gd` 的 `C25-suite-registered` 依赖「该套件位于 `SUITES` 末位」这一字面量约束，属测试注册器的结构性缺陷。

- 编号：**G-018**
- 本轮范围：**仅登记**。不修改 `tests/unit/health/**`、不修改 `tests/run.gd` 的注册器、不修改其他 Feature 合同、不实施修复。
- 登记落点：`docs/evidence/guard/authorizations/2026-12-12-G-018-DEBT-REGISTRATION.md`（受控写手路径）；正式治理立项时迁移至 `docs/governance/`。

## 7. D6 — Outcome 引用语义（V1 只读约定）

**事实（以代码为准，`addons/gmgf/core/action/runner.gd:87-98`）：** `outcomes()` 返回**数组副本**（`_outcomes.duplicate()`，浅拷贝），因此数组本身可以安全持有；但**元素是与 Runner 内部共享的 `GmgfActionOutcome` 引用**。

**V1 约定：**
- 调用者**不得**修改 `outcomes()` 返回的任何元素（含其 `meta`）。
- 需要可安全持有与比较的完整副本，用 `outcome_dicts()`（逐条 `to_dict()`，`meta` 深拷贝）。
- Runner **不**检测越权写入，也**不**承诺并发安全；SPEC 已批准的接口语义不变（V2 再评估只读字段）。

## 8. 不做的事（与本次授权一致）

未修改合同正文；未修改 `tools/governance/**` 与 `tools/feature_status.py`（G-017 仍未修复）；未执行 `baseline`/`seal`；未实施 G-018；未 `accept`；未启动 F069；未 `push`；未修改 G-015/G-016 历史记录。
