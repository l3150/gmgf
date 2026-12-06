# G-001B 规格：状态机与基线完整性

> 状态：**规格草案，未实施。**
> 目标：让「谁实现的、谁验收的、凭什么数字验收的」三者都留下机器可查的记录，且**验收失败不推进任何状态**。

## 1 现状（已核，`tools/feature_status.py:113-127`）

```python
113: def cmd_accept(d, fid, args):
115:     if f["status"] != "in_progress":        # 只校验这一点
118:     f.pop("awaiting_review", None)
126:     save(BASE, {"all": args.all, ...})      # 数字来自命令行，可任意填
```

三个问题：

1. `accept` 不要求先 `await`——可以绕过待复核直接落 `done`。
2. `--all` / `--compat` 是**人工传入的整数**，与任何证据无关。
3. baseline 直接覆盖写，不保留前值、证据、规则版本，也没有单调性检查。

## 2 状态迁移（目标）

```
todo ──start(implemented_by)──► in_progress ──await(tree)──► in_progress + awaiting_review
                                      ▲                              │
                                      │                              ├──accept──► done
                                      └────reject(reason)────────────┘
```

| 动作 | 前置 | 写入 | 拒绝条件 |
|---|---|---|---|
| `start` | 状态 `todo`/`ready`，依赖全部 done | `status=in_progress`、`implemented_by`、`started_at`、**`baseline_at_start={all,compat}`** | 已 `in_progress`、依赖未 done |
| `await` | `in_progress` 且未 awaiting | `awaiting_review=true`、`awaited_at`、`candidate_tree`、`candidate_commit` | 状态不对、已有 awaiting、工作区脏（与 A 的 `verify` 结果联动） |
| `accept` | `awaiting_review=true` **且** 证据校验通过 **且** `accepted_by != implemented_by` **且** `HEAD^{tree} == candidate_tree` | `status=done`、`accepted_by`、`accepted_at`、`evidence` 摘要、baseline（含前值） | 见 §3 全部条件 |
| `reject` | `awaiting_review=true` | 清 awaiting、`status=in_progress`、`reject_reason` | 状态不对 |

`accept` 全过程**先校验、后写盘**；写盘前先落 `intent` 文件（§5）。

## 3 `accept` 的校验条件（全部满足才通过）

| # | 条件 | 数据来源 |
|---|---|---|
| B1 | `awaiting_review == true` | 状态文件 |
| B2 | `accepted_by != implemented_by` | 状态文件 |
| B3 | `HEAD^{tree} == candidate_tree` | `git rev-parse` |
| B4 | 证据文件存在且 schema 合法 | `docs/evidence/gates/<FID>/gate.json` |
| B5 | `evidence.tree == candidate_tree` | 同上（绑定，见 C） |
| B6 | `evidence.all.fail == 0` 且 `evidence.compat.fail == 0` | 同上，来自 `SUMMARY` 行解析 |
| B7 | `evidence.all.pass >= baseline_at_start.all + 20` | `start` 时快照 **+ 规则版本里的增量** |
| B8 | `evidence.compat.pass >= 10`（当前兼容断言数下限） | 证据 |
| B9 | 命令行的 `--all/--compat`（若给）与证据逐字一致 | CLI vs 证据；不一致 → 拒绝并提示只认证据 |
| B10 | A 组检查结果 `verdict == ok`（保护文件未变、允许路径未越界） | `docs/evidence/guard/<FID>-guard.json` |
| B11 | `new_baseline.all >= old_baseline.all` | 单调；降低需治理授权标记 |

`+20` 与 `compat >= 10` 是**当前策略参数**，从 `tools/run_features.sh` 与 `docs/evidence/feature-baseline.json` 读取，不写死在状态机里（避免又一处真相）。

## 4 baseline 结构（向后兼容）

```json
{
  "all": 4149,
  "compat": 10,
  "at": "2026-12-xxT…",
  "feature": "F060",
  "previous": {"all": 4111, "compat": 10, "feature": "F059"},
  "evidence": "docs/evidence/gates/F060/gate.json",
  "rule_version": "G-001B/1",
  "implemented_by": "codex",
  "accepted_by": "hermes",
  "tree": "<candidate_tree>"
}
```

顶层 `all` / `compat` 保持不变——`run_features.sh` 当前按这两个键读，改结构会破坏调度器。

## 5 失败与中断恢复

- **写前校验**：§3 全部通过才进入写盘。
- **intent 文件**：`docs/evidence/audit/<FID>-accept.intent.json`，内容 = 目标状态 + 旧的 feature 记录 + 旧的 baseline + 步骤号。
- **写盘顺序**：intent → feature-list.json（原子 `os.replace`）→ baseline（原子）→ revisions 追加 → 删 intent。
- **中断检测**：`audit` 发现残留 intent → 输出 `RECOVERY_REQUIRED <FID> step=<n>`，并把该 Feature 视为 `blocked`（不参与 `next`）。
- **`recover <FID> --rollback|--resume`**：
  - `--rollback`：用 intent 里的旧记录与旧 baseline 覆盖回去（幂等）
  - `--resume`：从 `step` 继续写剩余文件
- **验收失败**：任一条 B 条件不满足 → 不写任何文件，只把失败原因追加进 `notes` 与 `progress.md`（追加本身也要原子）。

## 6 反向测试（B 组，5 条）

| # | 场景 | 期望 |
|---|---|---|
| B-R1 | 未 `await` 直接 `accept` | 拒绝，退出非 0，状态仍 `in_progress`，`awaiting_review` 未变 |
| B-R2 | 伪造证据（手写 `pass: 999999`）+ 命令行传 `--all 999999` | 拒绝：证据 `tree` 与 `HEAD^{tree}` 不一致 / 证据缺少门禁来源字段 |
| B-R3 | 证据真实但 `all.pass == baseline_at_start.all + 19` | 拒绝（未达 +20），不推进 baseline |
| B-R4 | `accept --all 3000`（低于当前 baseline） | 拒绝（B11），baseline 文件字节不变 |
| B-R5 | `accept` 过程中 `kill -9`（在 intent 写入后、baseline 写入前） | `audit` 报 `RECOVERY_REQUIRED`；`recover --rollback` 后状态与 baseline 与操作前一致 |

测试实现：`tests/governance/test_status_b.py`（stdlib unittest + `tempfile` 造状态文件，`subprocess` 跑 CLI；R5 用子进程 `SIGKILL` 模拟）。

## 7 兼容性影响

| 变化 | 影响 | 处理 |
|---|---|---|
| `accept` 需要 `--by` 且与 `implemented_by` 不同 | 现有我自己的验收流程要显式传 `--by hermes` | 文档写明；默认值从 `"hermes"` 改为必填 |
| `accept` 需要 `--evidence` | 现有手工验收多一步：先跑 `tools/gate_evidence.py` 生成证据 | `gate.sh` 末尾自动生成（见 C），手写命令仍可用 |
| feature 记录新增字段 | `audit` 与前端/BU 读取方要容忍新字段 | 只增不改；`audit` 增加对新字段的一致性检查 |
| baseline 新增字段 | `run_features.sh` 只读 `all`/`compat` | 顶层两键保持不变 |

## 8 验收标准

1. B 组 5 条反向测试全绿，且在旧实现上确实红
2. 正常路径：`start → await → gate_evidence → accept` 一次通过，`feature-list.json` 与 baseline 字段齐全
3. `audit` 对 60 条历史记录仍报 OK（新字段缺省视为 legacy，不回溯造假）
4. `all` / `compat` 门槛不降低（`4149/0`、`10/0`）
