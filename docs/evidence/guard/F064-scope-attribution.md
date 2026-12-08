# F064 范围归属表（一次性补记 v2，时点值，不作验收判据）

基线 `f3df2f6` → HEAD；逐路径登记，`无法归属` 必须为 0。

## 0. 分类规则（先定口径，再判归属）

1. 在 `allowed_paths_provenance` 中登记 → 按其来源计（原始合同 / GOV-CHANGE-01 / D2 迁移 / 重封印产物）。
2. 命中 `guard_manifest.json.controlled` 的 glob（前缀匹配）→ 受控可变，不属路径授权范围。
3. 位于 `docs/evidence/**` → 治理输出（含证据、审查记录、guard 记录），同上。
4. 其余 → **无法归属**，必须为 0，否则本补记不得提交。

受控 glob（9 条）：`docs/evidence/feature-baseline.json`, `docs/feature-list.json`, `docs/feature-list-revisions.json`, `docs/PROJECT_STATUS.md`, `docs/progress.md`, `docs/evidence/gates`, `docs/evidence/reviews`, `docs/evidence/guard`, `docs/evidence/audit`

## 1. 原始事实（不得抹除）

| 项 | 值 |
|---|---|
| 原始冻结合同 | `git show 0c430db:docs/features/F064.json`（sha256 `dd3e3d96fc0b81dfbda46231675ff284cb80c9a68c2e13ac2965b3cdf7879386`，LF 归一） |
| 原始任务授权 | `docs/evidence/guard/archive/F064-auth.20261207T141504Z.json`（sha256 `7001c58737235b713d56582dcf7222b7c5dcf35ac670729fee9c0ec57e84cae2`，LF 归一） |
| 原始冻结时刻 | `2026-12-07T14:15:04Z`（补记版 `frozen_at_previous`） |
| 原始允许路径 | `tools/governance/gate_evidence.py`, `tests/governance/test_evidence_c.py` |
| 原始 spec_digest | `01f6b57a400a5460bcbc1a70d4083f281faa958297f1eba4d652dd1ebd6e2c9b`（补记版 `spec_digest_previous`） |
| 原始 guard_manifest_sha256 | `4d54fb9d2d16a700c4fde8a45ab1b71a0c8fe49f2c27e1aafb0681f6a321600a`（补记版 `..._previous`） |

## 2. 逐路径归属

| # | 路径 | 变更 | 归属 | 仓内锚点 | commits |
|---|---|---|---|---|---|
| 1 | `.github/workflows/gate.yml` | 修改 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 2 | `docs/evidence/feature-baseline.json` | 修改 | 受控可变（规则 2/3：docs/evidence/feature-baseline.json） | — | 1b82f7c |
| 3 | `docs/evidence/gates/F064/20261208T081945Z-f064-govchg/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | bd2c3ea |
| 4 | `docs/evidence/gates/F064/bl01-6fc0583/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 195b964 |
| 5 | `docs/evidence/gates/F064/bl01-r2-59bf9ae/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 27edcf2 |
| 6 | `docs/evidence/gates/F064/bl01-r3-64a9efd/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | fcbf2cf |
| 7 | `docs/evidence/gates/F064/bl01-r4-0e05ca0/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 088d173 |
| 8 | `docs/evidence/gates/F064/bl01-r5-88ee658/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 9fb04c7 |
| 9 | `docs/evidence/gates/F064/bl01-r6-a6590bc/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 6a6b5d8 |
| 10 | `docs/evidence/gates/F064/bl02-r1-316fc24/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | ada509f |
| 11 | `docs/evidence/gates/F064/bl02-r2-e2faed9/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | b6f1db6 |
| 12 | `docs/evidence/gates/F064/bl03-r1-71fb4d7/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 0bf443a |
| 13 | `docs/evidence/gates/F064/bl03-r2-0248a26/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 1e579fa |
| 14 | `docs/evidence/gates/F064/bl04-r1-3834681/evidence.json` | 新增 | 受控可变（规则 2/3：docs/evidence/gates） | — | 0c430db |
| 15 | `docs/evidence/guard/F064-auth.json` | 新增 | 受控可变（规则 2/3：docs/evidence/guard） | — | 0e9e940 |
| 16 | `docs/evidence/guard/baseline-log.jsonl` | 修改 | 受控可变（规则 2/3：docs/evidence/guard） | — | 9740458 5aa3688 c4c840f 083f9ea aa4845c 8c24dae 4b68c32 cf93958 437ada1 f8355fb a6486cf 85cc19e |
| 17 | `docs/evidence/reviews/F064-20261208T081945Z-f064-govchg.json` | 新增 | 受控可变（规则 2/3：docs/evidence/reviews） | — | 808ed49 |
| 18 | `docs/feature-list.json` | 修改 | 受控可变（规则 2/3：docs/feature-list.json） | — | 1b82f7c 0e9e940 |
| 19 | `docs/features/F064.json` | 修改 | D2 历史迁移（一次性，通道已关闭） | commit 1b82f7c | 1b82f7c |
| 20 | `docs/progress.md` | 修改 | 受控可变（规则 2/3：docs/progress.md） | — | 0e9e940 |
| 21 | `tests/governance/test_evidence_c.py` | 修改 | F064 原始合同（allowed_paths） | archive 副本 | f0d076f 8257355 65a4270 55d6a32 fdc1e5c ed6bfe6 21c1922 b281acc 4892c2d 8ac076c 40e01dc 0e9e940 |
| 22 | `tests/governance/test_gov_profile_d.py` | 新增 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 23 | `tools/feature_status.py` | 修改 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 24 | `tools/gate.sh` | 修改 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 25 | `tools/governance/gate_evidence.py` | 修改 | F064 原始合同（allowed_paths） | archive 副本 | f0d076f 8257355 65a4270 55d6a32 fdc1e5c ed6bfe6 21c1922 b281acc 4892c2d 8ac076c 40e01dc 0e9e940 |
| 26 | `tools/governance/guard_manifest.json` | 修改 | 重封印产物（check_guard baseline/seal，生成物禁手改） | docs/evidence/guard/baseline-log.jsonl；docs/evidence/guard/RESEAL 记录见 B 包 LEDGER（仓外） | 9740458 5aa3688 c4c840f 083f9ea aa4845c 8c24dae 4b68c32 cf93958 437ada1 f8355fb a6486cf 85cc19e |
| 27 | `tools/governance/policy.json` | 修改 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 28 | `tools/governance/run_gov.py` | 新增 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |
| 29 | `tools/governance/trusted.json` | 修改 | 重封印产物（check_guard baseline/seal，生成物禁手改） | docs/evidence/guard/baseline-log.jsonl；docs/evidence/guard/RESEAL 记录见 B 包 LEDGER（仓外） | eed9f5d 9740458 3834681 5aa3688 0248a26 c4c840f 71fb4d7 083f9ea e2faed9 aa4845c 316fc24 8c24dae a6590bc 4b68c32 88ee658 cf93958 0e05ca0 437ada1 64a9efd f8355fb 59bf9ae a6486cf 6fc0583 85cc19e |
| 30 | `tools/run_features.sh` | 修改 | GOV-CHANGE-01（独立治理变更，不计入 F064 任务范围） | commit f0d076f；docs/evidence/guard/baseline-log.jsonl 末行（by/reason，执行者自述） | f0d076f |

## 3. 汇总

- 变更路径：**30**；无法归属：**0**
- allowed_paths：**2 → 12**（新增 10 条，逐条在 `allowed_paths_provenance` 有 source/in_repo_anchor/external_record）
- `base_commit` 保持 `f3df2f6`；未改任何代码；未使用 `--allow-live-spec`。
