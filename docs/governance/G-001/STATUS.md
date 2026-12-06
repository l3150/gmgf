# G-001 治理机制实施状态

本文件记录**实际生效**的状态，不写计划。规格在 `G-001A/B/C-SPEC.md`（含「修订 R2」段）；整体验收见 `ACCEPTANCE.md`。

## 一览

| 阶段 | 状态 | 已实现 | 未实现（明确不谈） |
|---|---|---|---|
| G-001A 保护与范围检查 | **ACTIVE** | 清单/封印/漂移检出、`tests/run.gd` 协议段与注册完整性、任务授权冻结、路径范围检查、CI 步骤 | — |
| G-001B 状态机与事务 | **ACTIVE** | `await` 前置、独立审查记录、证据格式校验、baseline+delta 由策略驱动、验收事务与 `recover`、队列暂停 | — |
| G-001C 证据与 CI 对齐 | **ACTIVE** | `gate_evidence.py` 生成证据、双快照落地、`run_id` 唯一、原始日志归档、`compare` 比对本地与 CI | — |

## 已实现的判定

**A**

- `trusted.json` 记录 `manifest_sha256` + `trusted_governance_commit`；`verify` 以 **HEAD 中的封印**为准（本地改封印即 `tampered-seal`）。
- `tests/run.gd` 按「命名协议块 + 注册逐条指纹 + 残差」检查：允许新增注册，禁止删改既有注册与协议行为。
- `start` 冻结 `base_commit / allowed_paths / spec_digest` 到 `docs/evidence/guard/<FID>-auth.json`。
- 保护哈希按行尾归一化：Windows 检出 CRLF、CI 检出 LF 视为同一内容。

**C**

- `docs/evidence/gates/<FID>/<run_id>/evidence.json`：内容指纹（运行前/后）、三段退出码、SUMMARY 原文、策略/检查器/引擎版本、guard 结论、任务授权绑定。
- 唯一 `run_id`；同一 id 不覆盖；测试期间内容变化 → 证据作废；证据落盘失败 → 禁止验收。
- 原始日志同时保留 `gate.log` 与分套件摘录；日志不入 Git（本机归档 + CI artifact），证据 JSON 入库。
- `compare --local --ci` 比对内容/策略/检查器/引擎/命令/结果。

**B**

- `accept` 必须：`await` 过 → 有 `docs/evidence/gates/<FID>/<run_id>/evidence.json` → 有 `docs/evidence/reviews/<FID>-<run_id>.json` → `runner == independent` → 策略版本、guard 清单版本、候选内容指纹全部对得上。
- 数字只从证据里的 `SUMMARY` 解析；门槛只从 `policy.json` 读（`min_delta_all`、`skip_policy`）。
- 事务：`intent.json` → 改状态/历史/基线 → 正式提交；有 intent 时 `next`/`audit`/`accept` 全部阻塞（退出 9）。
- `recover --resume` 补完或重试提交；`recover --rollback` 恢复状态/基线/历史；两者重复执行幂等。
- 验收历史写到 `docs/evidence/accept-history.json`（`tx_id`、前后数字、证据路径、候选指纹、三种角色）。

## 能力限制（必须如实转述）

- 所有工具与被执行代码在**同一个可写范围**内：本机制提供的是**流程级完整性与可追溯性**，不是不可绕过的安全边界。
- 不启用沙箱、不降低执行权限；`implemented_by` / `reviewed_by` / `accepted_by` 只是**记录**，字符串不同不等于身份认证。
- `docs/evidence/**` 属受控可变目录，不参与内容指纹；也就是说证据本身的真实性靠「独立重跑」保证，不靠哈希自证。

## 怎么用（调度侧）

```bash
python tools/feature_status.py next                       # 有未完成事务会退出 9
bash tools/run_features.sh --max 1                        # start → 实现 → 范围检查 → 提交候选 → await
python tools/governance/check_guard.py verify --require-sealed
python tests/governance/test_guard_a.py
python tests/governance/test_status_b.py
```

实现者（codex / dsh）只交付候选与报告；`await`、`accept`、正式提交都在调度侧。

## 修订 R3（2026-12-06，F061 首次实战暴露）

| 问题 | 修正 |
|---|---|
| `start` 冻结出空 `allowed_paths`（任务 JSON 没写这个字段），实现者跑一轮才发现 | `start` 冻结前读任务 JSON 校验 `allowed_paths` 非空非空串，否则退出 10 |
| `scope` 把状态机自己写的 `docs/feature-list.json` / `docs/progress.md` 判成越界 | `scope` 按清单 `controlled` 列表放行受控写入并打印「受控写入 N 处」 |
| Godot 自动生成的 `*.uid`、用户决定不入库的视频被判成「gitignore 藏文件」 | 清单默认 `allowed_untracked` 明确列出 `**/*.uid`、`demo.avi`、`examples/video/**`、`**/__pycache__/**`；其余仍必须显式授权 |

对应测试：`test_start_rejects_missing_allowed_paths`、`test_controlled_state_file_not_violation`、`test_godot_uid_not_violation`（A 29 / B 28 / C 9 全绿）。
