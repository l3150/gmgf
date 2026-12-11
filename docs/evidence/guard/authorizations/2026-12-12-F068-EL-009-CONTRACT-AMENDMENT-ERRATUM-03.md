# F068 合同补记 · 勘误 03（ER-08～ER-11）：指针与时点重锚

**修正对象：** 勘误 01、勘误 02 中的指针与枚举（两份正文均保持字节不变，下文逐条以「勘误 03 为准」取代）
**起因：** 第八轮独立审查 R8-1～R8-5（均 S3）：勘误 01 的行号取自 `runner.gd` 加注释**之前**（`37d1907`），在 `b9e149c` 落库时已整体下移；勘误 02 对 `check_guard.py:1938` 的行内容描述错、`child_failed` 的「6 项」只列了 5 项。
**效力：** 只更正指针与枚举完整性；D1–D6 的裁决内容一字未改。**时点：** 2026-12-12（本勘误提交当次以 `grep -n` 重算）

## ER-08（R8-1）勘误 01 的 5 个 `runner.gd` 行号已下移

`b9e149c` 在 `runner.gd` 的 `outcomes()`/`outcome_dicts()` 注释里补了 D6/R6-3 边界（净 +3 行），因此下表取代勘误 01 §ER-01 表格的最后一列：

| 场景 | 实际 `error` | 实际 `meta.reason` | **现指针**（勘误 03 时点） | 勘误 01 旧值 |
|---|---|---|---|---|
| 运行中重入 | `reentrant_run` | `batch_running` | `runner.gd:113` | 110 |
| 已消费（FINISHED） | `runner_consumed` | `batch_finished` | `runner.gd:115` | 112 |
| 已放弃（ABANDONED） | `runner_abandoned` | `batch_abandoned` | `runner.gd:117` | 114 |
| 请求过 V2 策略 | `unsupported_policy` | `v2_policy_rejected` | `runner.gd:119` | 116 |
| 根为空 | `child_failed` | `invalid_root` | `runner.gd:121` | 118 |

四条 as-built 指针改为**符号为主、行号为辅**：`begin()` → `returns [_rejection(...)]` 五处；`_rejection(code, reason)` 定义在 `runner.gd:242`，其 `meta` 为 `{"batch_rejection": String(code), "reason": reason}`（`:245`）。

## ER-09（R8-3）`check_guard.py:1938` 的行内容

勘误 02 写「该行是函数体内的注释」——**错**。实测：`auth_scope_problems` 的 `def` 在 `check_guard.py:1895`；`1938` 是函数体内的**代码** `done_hist = (entry.get("status") in ("done", "obsolete_done") ...)`；函数体内的注释在 `:1936-1937`。

**更正后的正确表述：**「`auth_scope_problems` `def` 在 `:1895`；勘误 02 原写的 `1938` 指向函数体内的一行代码（不是注释），不能作为该函数的入口指针。」

其余三处指针经本轮重算仍成立：`controlled_patterns` `:954`、`field_delta`/`field_guard` 段 `:1069`、`delta_paths` `:1016`。

## ER-10（R8-4）`child_failed` 的 6 个发射点（补全枚举）

勘误 02 §ER-04 的收尾句「`child_failed` 仍是 6 项」只列了 5 项，读者无法复算。完整枚举（`grep -n 'INVALID_INPUT' runner.gd`，排除 `:25` 常量声明与 `:242/:245` 的 `_rejection` 实现）：

| # | 位置 | `meta.reason` | 场景 |
|---|---|---|---|
| 1 | `runner.gd:121` | `invalid_root` | 根为空（经 `_rejection`） |
| 2 | `runner.gd:135` | `invalid_child:<index>` | 非法子项（经 `_rejection`） |
| 3 | `runner.gd:179` | `invalid_child` | `expand()` 返回的非 `GmgfAction` 孙项（直接构造，带 `parent_id`） |
| 4 | `runner.gd:190` | `malformed_declared_error` | 声明通道错误码非字符串 |
| 5 | `runner.gd:201` | `hook_not_callable` | 钩子存在但非 `Callable` |
| 6 | `runner.gd:233` | `malformed_runtime_error` | 运行时 `error` 有失败意图但非字符串码（fail-closed） |

即 **6 项 = `invalid_root` / `invalid_child:<index>` / `invalid_child` / `malformed_declared_error` / `hook_not_callable` / `malformed_runtime_error`**。注意第 2、3 项是**同一原因的两个入口**（子项 vs 孙项），`meta.reason` 字面不同，故计数为 6 而非 5。

## ER-11（R8-2、R8-5）套件注释与 manifest 配额字段

- `reentry_parallel_suite.gd` 的 A5a 段注释原写「只断言注入点归属：不同 Context 实例、不同 Callable」——R7-6 已删掉对「两个泵 Callable 不同」的断言，注释随之改为「两个 Context 是不同实例 + 各自持有宿主注入的那一个泵（`== ctx.pump`）」，并明写「不断言两个泵 Callable 不同——泵由本测试自建，该命题无判别力」。
- manifest `decisions.D1` 原记 `current=110 / after_D3=111`，与实测不符 → 改为 `current=[86,23]`（合计 109）＋三段历史（110 → 111 → 109，并注明 111 只存在于 `c29fd24..b9e149c`），与 `f068-20261212c` 的 `all=4469`（基线 4360 + 109）互证。

## 不做的事

未修改补记正文（`8f4710ab…`）、勘误 01（`89b58aa0…`）、勘误 02（`e91703ac…`）的字节；未修改合同正文；未修改治理检查器；未 baseline/seal。
