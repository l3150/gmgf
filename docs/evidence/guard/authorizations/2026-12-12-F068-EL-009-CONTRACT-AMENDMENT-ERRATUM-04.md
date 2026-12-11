# F068 合同补记 · 勘误 04（ER-12～ER-15）：最后一轮指针清算

**修正对象：** 勘误 01 的范围提示、勘误 02 的深度块指针、勘误 03 的复算说明；补记 §1 的键名表述（以 manifest 别名实际对齐）
**起因：** 第九轮独立审查 R9-1、R9-2、R9-3、R9-5、R9-6（均 S3，`verdict=pass`）。
**效力：** 只改指针与复算入口；D1–D6 裁决、断言集合、配额均未变。**时点：** 2026-12-12（本勘误提交当次以 `grep`/`sed` 重算，见 §末「复算命令」）

## 规则（本轮起适用，用于终止指针漂移）

> 引用代码位置时，**以符号名为主、行号为辅**；行号一律标注「本勘误提交时点」。任何读者复算，以 §末命令的输出为准，不以本文行号为准。

## ER-12（R9-2）勘误 01 的范围提示 `runner.gd:109-119` 作废

勘误 01 正文写「5 处 `return [_rejection(`… `runner.gd:109-119`」。实测（本时点）：

| 位置 | 内容 |
|---|---|
| `runner.gd:113` | `_rejection(REENTRANT_RUN, "batch_running")` |
| `runner.gd:115` | `_rejection(RUNNER_CONSUMED, "batch_finished")` |
| `runner.gd:117` | `_rejection(RUNNER_ABANDONED, "batch_abandoned")` |
| `runner.gd:119` | `_rejection(UNSUPPORTED_POLICY, "v2_policy_rejected")` |
| `runner.gd:121` | `_rejection(INVALID_INPUT, "invalid_root")` |
| `runner.gd:135` | `_rejection(INVALID_INPUT, "invalid_child:%d" % index)`（`expand()` 内） |

正确的范围写法是 **113–121（`begin()` 内 5 处）＋ 135（`expand()` 内 1 处）**；原 `109-119` 既漏第 5 处也错起点（109 是别的行）。**以本节取代勘误 01 的范围提示。**

## ER-13（R9-1）勘误 02 的深度拒绝块 `154-159` → `155-159`

实测 `runner.gd`：

| 位置 | 内容 |
|---|---|
| `:154` | 注释：「深度判定先于身份登记：被深度拒绝的节点不占用 id、不进 order_log（§5.6）。」 |
| `:155` | `if depth > max_depth():` |
| `:156` | `batch.append(GmgfActionOutcome.make(` |
| `:157` | `action_id_value, action.kind, GmgfActionOutcome.Status.FAILED, null,` |
| `:158` | `MAX_DEPTH_EXCEEDED, {"depth": depth, "limit": max_depth()}, parent_id_value,` |
| `:159` | `))` |

勘误 02 §ER-04 写 `154-159` 会把第 154 行注释夹进来 → **改读 155–159**。核心事实不变：`error = MAX_DEPTH_EXCEEDED`、`meta = {depth, limit}`、**无 `meta.reason`**。

## ER-14（R9-3）勘误 03 的复算命令说明写错

勘误 03 §ER-10 写「排除 `:25` 常量声明与 `:242/:245` 的 `_rejection` 实现」。实测 `grep -n 'INVALID_INPUT' runner.gd` **只有 7 行命中**：`25, 121, 135, 179, 190, 201, 233`。`:242`/`:245` 分别是 `func _rejection(...)` 与 `meta` 字典行，**不含** `INVALID_INPUT`，本来就不需要排除。

正确表述：「`grep -n 'INVALID_INPUT' runner.gd` → 7 行命中，其中 `:25` 是常量声明（排除），余 **6 行为发射点**：121/135/179/190/201/233」。**6 项结论不变。**

## ER-15（R9-5）补记 §1 的 `amendment_sha256` 与 manifest 键名

补记正文写 `amendment_sha256`，manifest 实际键为 `amendment.sha256`（值相同：`8f4710ab…`，字节 6,969）。**已同时在 manifest 顶层加别名键 `amendment_sha256`（值同 `amendment.sha256`）**，使正文表述可按字面检索到；补记正文字节**未改**。

## 同时的代码侧收窄（测试文件，allowed_paths 内）

`action_lifecycle_suite.gd` 的组头注释原写「…快照不共享可变状态」，与该组末尾的局部边界注释（「引用类型结果值不在本断言覆盖范围内」）自相矛盾 → 改为「快照字典结构独立（meta 深拷贝；value 原样引用——本例 value 为 int，只证值类型不回写，引用类型不在本组覆盖范围内）」。**断言未改。**

## 未处理（明确登记，不在本轮授权内）

第九轮 R9-4 指出 `2026-12-08-F064-SUPPLEMENT-RATIFICATION.md:82` 把 commit `0e9e9402…` 写成了 blob 引用（该归档文件实际 blob 为 `e4b9acb5…`）。它是 **F064 的历史治理文档**，非本候选引入，且修改它属于「其他 Feature 的授权/追认范围」，超出 EL-009 §六的授权面 → **只登记，不修改**。

## 复算命令（读者以此为准）

```bash
cd C:/dsh/gmgf
grep -n 'return \[_rejection(' addons/gmgf/core/action/runner.gd
sed -n '154,159p' addons/gmgf/core/action/runner.gd
grep -n 'INVALID_INPUT' addons/gmgf/core/action/runner.gd
python -c "import json;m=json.load(open('docs/evidence/guard/authorizations/2026-12-12-F068-EL-009-CONTRACT-AMENDMENT.manifest.json',encoding='utf-8-sig'));print(m['amendment_sha256']==m['amendment']['sha256'])"
```
