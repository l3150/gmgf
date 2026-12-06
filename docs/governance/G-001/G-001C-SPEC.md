# G-001C 规格：可信验收证据

> 状态：**规格草案，未实施。**
> 目标：让「门禁数字」与「被审的代码」绑死——代码一变，旧证据与旧审查结论自动失效。

## 1 问题

现在 `accept --all 4149 --compat 10` 是两个**裸数字**。没有任何机制回答：

- 这两个数字是在哪份代码上跑出来的？
- 跑完之后代码又改了吗？
- 复核者看的是同一份代码吗？

## 2 候选快照

- `await` 时记录：`candidate_tree = git rev-parse HEAD^{tree}`、`candidate_commit`、`dirty=false`（工作区必须干净，否则拒绝 `await`）。
- 同时记录 `base_commit`（`start` 时的 HEAD）。

**为什么用 tree 而不是 commit**：同一个树可能有多个提交（rebase、cherry-pick、amend），内容是判定标准；commit 只用于人读。

## 3 证据文件

新增 `tools/gate_evidence.py`（stdlib），由 `tools/gate.sh` 在末尾调用；也可单独跑。

```json
{
  "schema": "gmgf.gate-evidence/1",
  "feature": "F06x",
  "tree": "<git rev-parse HEAD^{tree}>",
  "commit": "<HEAD>",
  "dirty": false,
  "started_at": "…", "finished_at": "…",
  "host": {"os": "Windows 11 26300", "engine": "4.5.stable.official.876b29033", "executable": "…"},
  "commands": [
    {"name": "import", "argv": ["--headless", "--path", ".", "--import"], "exit": 0},
    {"name": "all",    "argv": ["-s", "res://tests/run.gd", "--", "--suite=all"], "exit": 0},
    {"name": "compat", "argv": ["-s", "res://tests/run.gd", "--", "--suite=compat"], "exit": 0}
  ],
  "all":    {"pass": 4169, "fail": 0, "skip": 0, "line": "SUMMARY suite=all pass=4169 fail=0 skip=0"},
  "compat": {"pass": 10,   "fail": 0, "skip": 0, "line": "SUMMARY suite=compat pass=10 fail=0 skip=0"},
  "logs": [{"path": "docs/evidence/gates/F06x/all.log", "sha256": "…"}],
  "guard": {"path": "docs/evidence/guard/F06x-guard.json", "verdict": "ok", "sha256": "…"}
}
```

要点：

- `pass/fail/skip` **只能来自日志里的 `SUMMARY` 行**，由脚本解析并保留原始行（`line` 字段），便于人核。
- `logs` 的 sha256 让「事后改日志」可被发现。
- `guard` 段必须是 G-001A 的产物；`verdict != ok` 则证据作废。
- 键排序输出，保证同一输入产生同一字节（可 diff、可哈希）。

## 4 审查结论绑定

`docs/evidence/reviews/<FID>.json`：

```json
{
  "feature": "F06x",
  "tree": "<被审的 tree>",
  "reviewer": "hermes",
  "reviewed_at": "…",
  "evidence_sha256": "…",
  "verdict": "pass|changes-requested",
  "findings": [{"axis": "architecture|behavior|scope", "text": "…"}],
  "independently_rerun": ["all", "compat", "guard"]
}
```

`accept` 要求存在 `verdict=pass` 且 `tree == candidate_tree` 且 `evidence_sha256` 与证据文件一致。

## 5 失效规则

| 事件 | 失效对象 |
|---|---|
| `HEAD^{tree}` 变化 | 证据、审查结论、`awaiting_review` 状态（退回 `in_progress`，需重新 `await`） |
| 证据文件被改（sha256 不符） | 证据 → `accept` 拒绝 |
| `guard` 结论非 ok | 证据作废 |
| 重新 `await` | 旧证据与旧审查保留在 `docs/evidence/gates/<FID>/history/`，不参与验收 |

实现方式：`audit` 与 `accept` 每次重算 tree 与 sha256，不依赖缓存。

## 6 CI 与本地一致

- CI（`gate.yml`）与本地用**同一个** `gate_evidence.py`、同一 schema、同一引擎版本；CI 的证据上传为 artifact 并写 `host.os=Linux`。
- `accept` 不区分证据来源，但记录 `evidence.host.os`；跨平台验收要求两份证据（本地 + CI）都 ok，或显式说明为何只有一份。
- 差异必须可见：`accept` 的 note 里写入 `evidence: local=ok ci=ok|missing`。

## 7 三层区分（必须写进文档与 ADR，不得混用措辞）

| 层 | 现在有什么 | 能证明什么 | 不能证明什么 |
|---|---|---|---|
| **流程级角色分离** | `implemented_by != accepted_by`、实现与验收不同执行者 | 记录上不是同一角色 | 不是身份认证；同一人可换名字 |
| **记录与证据绑定** | 本 spec：tree、sha256、审查绑定 | 数字来自这份代码、审查看的是这份代码 | 代码是否真按规范写（仍需人/审查者判断） |
| **操作系统级隔离** | **没有** | — | — |

结论：当前**没有**操作系统级权限隔离。不得宣称「不可绕过的安全边界」；能宣称的是「越权改动可被发现、证据与代码可对应」。

## 8 反向测试（C 组，4 条）

| # | 场景 | 期望 |
|---|---|---|
| C-R1 | `accept` 后再次修改候选代码（改一个空格） | `audit` 报「证据与 tree 不符」；Feature 不回退到 `todo`，但 `done` 标记附带 `invalidated_at`，需重新走 `await` |
| C-R2 | 手改 `gate.json` 里的 `all.pass` | sha256 / 与日志 `SUMMARY` 行不一致 → `accept` 拒绝 |
| C-R3 | 用旧的 `gate.json`（tree 是上一次的）验收 | 拒绝（B5） |
| C-R4 | 审查结论 `tree` 与证据 `tree` 不同 | 拒绝（§4） |

## 9 兼容性与成本

- `gate.sh` 末尾多一步证据落盘（< 1s，纯文本处理），不改变门禁判定与退出码。
- 证据文件进仓会增加体积：每次门禁约 2–5 KB（日志另存，只存 sha256 与摘要）；可选 `.gitignore` 掉日志本体，只留 JSON + sha256。
- 现有 60 条 Feature 的历史记录**不追溯重造证据**；新机制从 G-001 之后的第一条 Feature 起生效，`audit` 对历史记录标注 `legacy: true`。

## 10 验收标准

1. C 组 4 条反向测试全绿，且在旧实现上确实红
2. 一次真实流程产出的证据包含 §3 全部字段，且 `tree` 与 `HEAD^{tree}` 一致
3. 本地与 CI 证据 schema 相同（字段集合一致，值可不同）
4. 历史 Feature 仍 `audit OK`（`legacy` 标注生效）

## 修订 R2（2026-12-06 授权后）

以下条款**覆盖**前文对应段落。核心修正：单快照模型会因治理记录的正常写入而误判失效，改为双快照。

### R2-1 双快照

| 名称 | 含义 | 用途 |
|---|---|---|
| `candidate_commit` / `candidate_tree` | 调度侧创建的候选提交与树 | 历史定位、回溯、审查记录锚点 |
| `candidate_content_digest` | **实际验收输入**的内容指纹 | 判定「代码有没有变」 |

内容指纹覆盖：`addons/**`、`tests/**`、`tools/**`、`examples/**`、`docs/features/**`、`docs/02-standards/**`、`AGENTS.md`、资源与配置文件。仅排除明确批准、不影响测试行为的治理输出：`docs/evidence/**`、`docs/feature-list.json`、`docs/feature-list-revisions.json`、`docs/evidence/feature-baseline.json`、`.godot/**`。

**不得粗暴排除整个 `docs` 或 `tools` 目录**：那样等于放弃对规格与门禁工具的校验。

### R2-2 四种情形的判定

| 情形 | 判定 |
|---|---|
| `await` 之后候选内容变化 | 旧证据失效，需重新跑门禁 |
| 正式验收前内容变化 | 阻止 `accept` |
| 正式验收后，下一条 Feature 正常修改 | **不**使历史验收失效 |
| 历史证据被篡改 | 报告完整性异常 |

`audit` **不得**要求所有历史 Feature 的 `candidate_tree` 等于当前 HEAD tree（那会把正常演进当成篡改）。历史完整性改为：按记录的 `candidate_commit` 从 Git 对象重算指纹，与记录的 `candidate_content_digest` 比对。

### R2-3 run_id 与互绑

每次独立门禁运行有唯一 `run_id`。guard 结果、gate 证据、审查结论、候选内容指纹、规则版本、任务授权必须互绑；任一不符即证据无效。

### R2-4 证据落盘是硬条件

测试通过但证据写盘失败 → 禁止 `accept`（退出码非 0，状态不变）。保留现有 `bash tools/gate.sh` 调用方式不变。

### R2-5 日志可复核

原始日志归档到 `docs/evidence/gates/<FID>/<run_id>/`（可裁剪体积，但不得只留哈希后删除全部来源）。允许不入 Git 由 CI artifact 保存，但本机必须存在归档路径。

### R2-6 CI 与本地比对

除 schema 相同，还要核对：候选内容指纹、策略版本、检查器版本、引擎版本、执行命令、实际结果。`gate_evidence.py compare a b` 输出差异并以非零退出码结束，`accept` 要求两者一致（或显式声明只有本地一次运行，并记录理由）。

### R2-7 C-R1 修正

旧条款「验收后代码变化即失效」作废。改为：验收**前**变化阻断；验收**后**的正常演进不失效；篡改按 R2-2 报告。测试相应增加正向对照：下一条 Feature 修改代码后，历史验收仍完整。
