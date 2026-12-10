# G-014 治理待办：`produce` 的 Run ID 与 `_evidence_looks_real` 的目录形状契约不一致

- 编号：G-014
- 类型：治理工具契约缺陷（产物命名）
- 状态：**待批，未实施**
- 登记：2026-12-10，Hermes（主代理）
- 触发实例：F067（`tx-F067-ce9236efd043`）
- 关联：同目录 `RISK-REGISTER.md` R-001（同一 Feature 的技术风险，性质不同）

> **为什么这份登记放在 `docs/evidence/audit/`**：`docs/governance/**` 与 `docs/03-development/**`
> 都不在受保护清单的 `controlled` 里，而 F067 的合同只授权 12 条 `allowed_paths`——任何新增到
> 那两个目录的文件都会被 `check-paths --feature F067` 判成 P-5 越界。`docs/evidence/audit/**`
> 属受控路径（`guard_manifest.json` 的 `controlled` 与 `policy.allowed_untracked` 都含它），
> 所以治理待办与技术风险的登记件落在这里，既留下记录又不越权。

## 一、现象（命令生成，非回忆）

```
$ py -3.12 -B -c "import sys;sys.path.insert(0,'tools/governance');import check_guard as cg;print(cg.accepted_in_history('.','F067'))"
False
$ py -3.12 -B -c "import json;h=json.load(open('docs/evidence/accept-history.json'));[print(r['feature'],r['evidence'].split('/')[-2]) for r in h['revisions'][-3:]]"
F065 20261209T122525Z-f065-ac809f9
F066 20261209T191229Z-f066-49328fb
F067 f067-accept-20261210d
```

F067 已 `accept`（`status=done`、事务号、证据与审查文件齐全），但 `accepted_in_history('F067')`
返回 **False**，而 F065/F066 均为 True。

## 二、根因：两端允许集不同

| 端 | 位置 | 允许的形状 |
|---|---|---|
| 产出侧 | `tools/governance/gate_evidence.py:755` `_RUN_ID = re.compile(r"^[A-Za-z0-9._-]+$")` | 任意字母数字与 `._-`，**不含时间戳要求** |
| 核对侧 | `tools/governance/check_guard.py:1540` `pat = r"^docs/evidence/gates/%s/\d{8}T\d{6}Z-[0-9A-Za-z.-]+/evidence\.json$"` | **必须** `YYYYMMDDTHHMMSSZ-` 前缀 |

`produce` 按 `--run-id` 原样拼目录（只用 `_RUN_ID` 过一遍），于是 `f067-accept-20261210d`
这种「可读但不带时间戳」的名字能成功产出、能通过 `gate_evidence.py check`，却永远过不了
`_evidence_looks_real()` 的形状校验。核对侧的形状是 P1-09 的产物：为了避免「自建一个空 JSON
就能激活豁免」，它要求证据路径能证明自己是一次带时间戳的真实运行。

## 三、影响面（实测）

`accepted_in_history()` 只有一处调用点：`check_guard.py:1634` 的 `auth_scope_problems()`，
用于「已 done 且有可核对验收记录」时放宽 `allowed_paths` 的等式校验。F067 因返回 False 而
走严格分支，严格分支同样通过：

```
$ py -3.12 -B tools/governance/check_guard.py check-paths --feature F067   → GUARD check-paths OK
$ py -3.12 -B tools/governance/check_guard.py verify --require-sealed      → verify OK / sealed / 保护条目 18
$ py -3.12 -B tools/feature_status.py audit                                → AUDIT OK (67 features, 7 revisions)
$ bash tools/gate.sh gov                                                   → CASES 283 / ASSERTS 766 / EXECASSERTS 1205 / GATE OK
```

即：**当前没有任何门禁变红**，代价是该 Feature 的验收记录在事后无法通过形状核对、自身失去
「已验收历史」豁免资格。风险不在今天，在将来某次审计或某条依赖该豁免的判定。

## 四、不可行的补救路径（记录理由，避免重复讨论）

- `feature_status.py recover --rollback`：只对**未完成**事务（`intent.json` 仍在）生效；accept
  完成后该文件已删，回滚不可用。
- 手工改 `feature-list.json` 的 `status`/`tx_id` 或截断 `accept-history.json` 的 revisions：
  等于改写一条已完成的验收事务，属明令禁止的伪造/回填历史（G-11 纪律）。**不做。**
- 放宽 `_evidence_looks_real` 去接受任意名字：为执行者的命名错误降低核对门槛，**不做。**

## 五、建议修法（二选一，推荐 A）

**A（推荐，改产出侧）**：`produce` 在拼路径前强制 `--run-id` 匹配
`^\d{8}T\d{6}Z-[A-Za-z0-9.-]+$`（缺省时自动生成 `UTC时间戳-<fid>-<短sha>`），不匹配即
`E_USAGE` 失败。判据：
1. `produce --run-id bad-name` 必须非零退出且不创建目录（负例）；
2. `produce`（不带 run-id）自动生成合规名并通过 `check`；
3. `_evidence_looks_real` 对历史 F065/F066 与新生证据均返回 True；
4. `accepted_in_history` 对既有 66 个已验收 Feature 的结果**前后不变**（逐项表列），
   只有 F067 保持 False（历史不改）。

**B（改核对侧，接受两种形状）**：让 `_evidence_looks_real` 也接受「存在
`candidate.created_at` UTC 时间戳字段 + run_id 与目录一致」的无前缀形状。缺点是把「形状自证」
降级为「内容自证」，P1-09 的防线变薄，仅在不允许改产出侧时才考虑。

## 六、实施前提

`tools/governance/**` 属受保护树（18 条保护条目之一）且已被封印，任何改动都要合同/授权与
（必要时）重封印额度，故本待办**只登记、不实施**。F067 的历史不做任何改写。
