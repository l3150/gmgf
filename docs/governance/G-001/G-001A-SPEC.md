# G-001A 规格：保护范围与修改完整性

> 状态：**规格草案，未实施。**
> 目标：让「谁改了保护文件、谁越出了允许路径、谁动了工作区」这三件事**事后可查、当场可拦**。

## 1 保护范围

### 1.1 清单（当前值，进 manifest）

| 路径 | 形态 | 说明 |
|---|---|---|
| `tests/compatibility/**` | 整树哈希 | 兼容宿主与套件 |
| `tools/compat_host/**` | 整树哈希 | 隔离宿主工程 |
| `tools/gate.sh` | 整文件 | 门禁入口 |
| `tools/run_phase1_gate.sh` | 整文件 | 历史门禁，仍在仓内，禁止悄悄复活 |
| `tests/run.gd` | **协议段** | 只锁协议段，注册列表允许授权扩展 |
| `tools/feature_status.py` | 新增（本任务） | 验收状态机自身 |
| `tools/governance/guard_manifest.json` | 新增（本任务） | 清单自身 |
| `tools/governance/check_guard.py` | 新增（本任务） | 检查器自身 |
| `docs/evidence/feature-baseline.json` | 新增（本任务） | 基线只能由 `accept` 写 |

`tests/run.gd` 的协议段用显式标记框住，哈希只算区间：

```gdscript
# === PROTOCOL BEGIN ===   ← 这两行由 G-001A 一次性加入（需授权）
... 参数解析 / SUMMARY 输出 / quit 码 ...
# === PROTOCOL END ===
```

注册列表（`SUITES` 之类的行）在标记之外，所以「加一行注册」不会让 A2 变红；但删改协议段内部会。

### 1.2 manifest schema

```json
{
  "version": 1,
  "rule_version": "G-001A/1",
  "generated_at": "2026-12-xxT00:00:00Z",
  "generated_by": "G-001A",
  "entries": [
    {"path": "tools/gate.sh", "kind": "file", "sha256": "…"},
    {"path": "tests/compatibility", "kind": "tree", "sha256": "…", "files": 7},
    {"path": "tests/run.gd", "kind": "span", "begin": "# === PROTOCOL BEGIN ===", "end": "# === PROTOCOL END ===", "sha256": "…"}
  ]
}
```

`kind=tree` 的哈希口径必须固定：按**规范化相对路径排序**后，对 `path\0sha256\n` 拼接再取 sha256。口径写进 ADR，改口径等同于改清单。

## 2 检查器

`tools/governance/check_guard.py`（仅 stdlib）。子命令：

| 命令 | 作用 | 退出码 |
|---|---|---|
| `verify` | 按 manifest 校验工作区 | 0 合规 / 2 保护文件变更 / 5 检查器自校验失败 |
| `scope --feature F0xx` | 校验改动是否在 `docs/features/F0xx.json` 的允许路径内 | 0 / 3 越界 |
| `status` | 检查 Git 状态异常（分支、HEAD、tag、stash、remote） | 0 / 6 异常 |
| `baseline --authorized-by <身份>` | **重建 manifest**（只在治理任务里用） | 0 / 7 未授权 |
| `all --feature F0xx` | 依次跑 verify + scope + status，输出机器可读 JSON | 取最严重 |

输出必须包含：`head`、`tree`、`branch`、`manifest_version`、每项结果、`changed_files`、`verdict`。证据落 `docs/evidence/guard/<FID>-guard.json`。

### 2.1 检查项

- **A1** 保护文件整文件/整树哈希
- **A2** 协议段区间哈希（允许注册列表变化）
- **A3** 允许路径：读 Feature JSON 的 `allowed_paths`（glob），对 `git diff --name-status <base>..HEAD` **加上** `git status --porcelain` 的并集逐个判定；**必须识别重命名**（`R100 old → new` 两侧都判定）
- **A4** 未跟踪文件：`??` 条目必须落在允许路径内，或在 `.gitignore` 内
- **A5** 暂存区：`git diff --cached --name-status` 单独判定（防止「已 add 但未 commit」绕过）
- **A6** Git 状态异常：HEAD 不在 `main`、存在 `refs/stash`、本地 tag 与 manifest 记录不符、remote URL 变更
- **A7** 检查器自校验：`check_guard.py` 自身哈希写在 manifest 里；自校验失败 → 退出 5，**不得降级为警告**
- **A8** manifest 漂移：与 `git show origin/main:tools/governance/guard_manifest.json` 比对；不一致且不是治理提交 → 退出 2
- **A9** 证据落盘 + `--json` 稳定输出（键排序，便于 diff）

## 3 可信快照的来源与限制（必须写进 ADR，不许含糊）

- **仓内 manifest 不是信任根**：它与被保护文件同一个可写范围，改文件的人也能改 manifest。
- **信任根是 git 历史 + 远端**：manifest 的每次变更必须是一个独立治理提交，`git log -p tools/governance/guard_manifest.json` 可完整追溯；CI 从 `origin/main` 取 manifest 与工作区比对（A8）。
- **验证者**：CI（GitHub Actions）与独立审查者（另一方 Agent 或人）。本地自查只能证明「与上次一致」，不能证明「未被授权改动」。
- **能力边界**：这是「事后可发现」而非「事前不可改」。不要把 A8 说成不可绕过。

## 4 反向测试（A 组，5 条，每条都要能在未修复版本上复现失败）

| # | 场景 | 期望 |
|---|---|---|
| A-R1 | 改 `tools/gate.sh` 一行 | `verify` 退出 2，证据列出该文件 |
| A-R2 | 同时改 `gate.sh` 与 `guard_manifest.json` 哈希 | `verify` 退出 2（A1 与 A8 同时命中）；证据里同时出现两个原因 |
| A-R3 | Feature 允许路径外新增文件（未跟踪） | `scope` 退出 3，列出路径 |
| A-R4 | `git add` 一个越界文件但不 commit | `scope` 仍退出 3（A5 命中） |
| A-R5 | 把 `health_component.gd` 重命名成允许路径外的新名字 | 退出 3（重命名两侧都判） |

测试实现：`tests/governance/test_guard_a.py`，用 `tempfile` + `git init` 造小仓，`subprocess` 跑 `check_guard.py`，断言退出码与 JSON 字段。**不依赖第三方包**，`python -m unittest` 可跑。

## 5 与现有体系的衔接

- `run_features.sh`：codex 前后各跑一次 `check_guard.py all --feature <FID>`；非 0 则不提交、写 `reject` 理由（这条改动属于执行体系，需在 G-001A 授权时一并批准）
- CI：`gate.yml` 增加 `GUARD OK` 步骤（读 `origin/main` 的 manifest）
- 现有 `F050-A12` / `F052-A12` 的历史提交断言保留，作为「范围证据」的另一条独立路径

## 6 验收标准

1. 六条命令全部可用，退出码符合上表
2. A 组 5 条反向测试全绿，且在**故意破坏**的旧实现上确实红
3. 当前仓库 `verify` 退出 0（清单与实际一致）
4. 协议段加标记后，`all` 与 `compat` 仍为 `4149/0`、`10/0`（加标记不得改变行为）
5. ADR-0005 写明信任根与能力边界
