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

## 修订 R2（2026-12-06 授权后）

以下条款**覆盖**前文对应段落，实施以此为准。

### R2-1 清单不自哈希

`guard_manifest.json` 不再保存自身哈希（那会自引用）。封印文件 `tools/governance/trusted.json` 保存两项：`manifest_sha256`（清单内容的规范序列化哈希）与 `trusted_governance_commit`（明确批准、含该清单的治理提交）。

`verify` 以 **HEAD 里的封印**为准：工作区改过但未提交的封印/清单不生效。三层检出：

| 场景 | 判定 |
|---|---|
| 工作区封印 ≠ HEAD 封印 | `tampered-seal`，退出 2 |
| 清单哈希 ≠ 封印中的 `manifest_sha256` | `tampered-manifest`，退出 2 |
| 清单 ≠ 可信提交里的清单 | `drift`，退出 2 |

`origin/main` 只是本地远端跟踪引用，**不自动等于可信治理版本**；CI 与独立审查者使用 `trusted_governance_commit`。

### R2-2 三类保护

`STATIC_PROTECTED`（全文件/整树哈希）、`TASK_FROZEN`（任务期冻结，见 R2-4）、`CONTROLLED_MUTABLE`（只允许规定事务写入，不设静态哈希：`docs/evidence/**`、`feature-list.json`、`feature-baseline.json`、`PROJECT_STATUS.md`）。

`tools/governance` 的整树哈希排除清单与封印文件本身（否则自引用），检查器单独记录在 `self` 条目。

### R2-3 协议段改为命名块 + 注册逐条指纹

`tests/run.gd` 用一对命名标记框住协议区：

```
# === PROTOCOL:run BEGIN ===   … `_initialize` / `_run` / `_suite_argument` …   # === PROTOCOL:run END ===
# === PROTOCOL:record BEGIN === … `_record` …                                   # === PROTOCOL:record END ===
```

检查项（全部必需）：标记在每块中各出现**恰好一次**且顺序正确、块内哈希不变、`SUITES` 无重复项、所有既有 suite 名仍在（允许新增）、每个既有 `match` 分支实现哈希不变、`SUITES` 与分支之外的文件残差哈希不变。

效果：合法新增一行注册 → 通过；删改既有注册或改协议行为 → 失败。不重构测试运行器。

### R2-4 任务授权冻结

`tests/run.gd` 之外，`start` 时冻结：`base_commit`、`allowed_paths`、`spec_digest`（规格 JSON + SPEC.md）、规则版本、清单版本。落在 `docs/evidence/guard/<FID>-auth.json`。

`scope` 一律读冻结文件；规格在冻结后被改动 → `spec_digest` 不符，退出 8。只允许显式 `--allow-live-spec` 时用实时 JSON，且结果标注「不作为验收证据」。

### R2-5 gitignore 不等于授权

`scope` 同时枚举被忽略的未跟踪文件；匹配 `allowed_untracked`（清单 `policy.allowed_untracked`，默认 `.godot/**` 与 `docs/evidence/**` 等）才放行。另检查：路径规范化、重命名两侧、暂存区、仅大小写不同的路径、符号链接。

### R2-6 A-R2 修正

「同时改保护文件 + 本地重建清单」不再可能靠本地哈希自洽通过：重建会把封印写成 `unsealed`、清单与 HEAD 封印不一致，或与可信提交漂移——三者都退出 2。彻底改写只能在形成新治理提交后被 `history` 列出。

### R2-7 实施状态

已实现（`tools/governance/check_guard.py`，`python tests/governance/test_guard_a.py`）。A 组测试 26 项，新增覆盖：标记重复/移动、删除注册、替换分支、合法新增注册、残差改动、暂存区、重命名、gitignore 隐藏、仅大小写、符号链接、规格冻结后修改、未冻结降级、分支漂移、stash。
