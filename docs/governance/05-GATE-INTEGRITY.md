# 守门机制完整性分析

问题：**保护文件、门禁数值、验收结论，现在有没有任何独立于执行者自述的验证？**

结论先说：**部分有，关键处没有。** 六处缺口里有三处是「同一个人既能改规则又能宣布通过」。

---

## 一、现在真实存在的机制（先承认好的部分）

| 机制 | 位置 | 强度 |
|---|---|---|
| 独立宿主兼容测试 | `tests/compatibility/compat_suite.gd` 起**独立 Godot 子进程**、隔离目录、导入分发的 addon | 强：真隔离，不是同进程 mock |
| 聚合套件 + 单行 `SUMMARY` | `tests/run.gd` 协议段 | 强：`fail>0` 必 `quit(1)`，缺 `SUMMARY` 视为崩溃 |
| 门禁顺序固定 | `tools/gate.sh`：`--import` → `all` → `compat` | 中：任一步失败即非零退出 |
| 门禁数值由脚本读，不由人报 | `run_features.sh` 用 `sed` 从 `SUMMARY` 抠 `pass=` | 中：数字来源是日志，不是自述 |
| 状态机阻止越级 | `feature_status.py:cmd_start` 校验依赖、`cmd_await` 只接受 `in_progress` | 中 |
| 用 git 历史反查改动范围 | `health_heal_suite.gd` 的 `_check_scope()` 解析 `feat(F052)` 提交再 `git show --name-only` | **强，且是可推广的先例** |
| CI 真跑 | `.github/workflows/gate.yml`，Ubuntu + 同版本引擎 | 中：事后，且仅在 push 之后 |

---

## 二、六处缺口

### G1 保护文件清单没有任何机器校验（严重）

- `grep -rn "guard\|保护文件" tools/*.py tools/*.sh` → **空**。清单只写在 `PHASE8-CONTRACT.md:9` 和 `run_features.sh` 的 prompt 里。
- codex 若改了 `tests/compatibility/**`，`all` 依然会绿（因为它跑的就是被改过的测试），而 `run_features.sh` 只做 `git add -A` 然后提交。
- **实证**：我在 2026-12-05 修 CI 时改了 `tests/compatibility/compat_suite.gd`、`compat_runner.gd`、`tools/gate.sh`（提交 `0d91c98`、`0827104`）。按 `PHASE8-CONTRACT.md:9` 这三个文件都在保护清单里。**没有任何机制要求我记录授权，也没有任何机制能事后发现这件事**——包括我自己，靠的是记忆。

### G2 `accept` 不校验「是否已被宣告待复核」（严重）

```python
113: def cmd_accept(d, fid, args):
114:     f = find(d, fid)
115:     if f["status"] != "in_progress":
```

只要状态是 `in_progress`，就能直接 `accept`，**不需要先 `await`**。也就是说：实现者做完、门禁还没跑，一条命令就能把 Feature 标成 `done`。

### G3 执行者与验收者在状态机里没有区分（严重）

- `--by` 默认 `"hermes"`（`feature_status.py:main` 的 `ap.add_argument("--by", default="hermes")`），是自由文本。
- 状态里**不记录谁实现的**（`cmd_start` 只写 `status`，没有 `implemented_by`）。
- 于是「codex 实现、Hermes 验收」这条约束**只存在于人的记忆和对话里**。codex 有 `terminal` 权限就能自己 `accept`。

> 这就是你说的第 8 条：工具执行权限 ≠ 任务验收权限。当前系统里这两者是同一个权限。

### G4 baseline 可以被改小（严重）

```python
126:         save(BASE, {"all": args.all, ...})
```

`accept --all N` 直接覆盖 `docs/evidence/feature-baseline.json`。如果传入一个更小的 `N`，下一条 Feature 的 `+20` 门槛会自动变松——**门槛随手可调，且无痕迹**。

### G5 门禁与实现跑在同一个工作区、同一个进程树里（中）

`run_features.sh` 在 codex 退出后**立即在同一目录**跑 `gate.sh`，没有：

- 干净树校验（`git status --porcelain` 前后快照）
- 改动路径与 Feature 允许路径的比对
- 未跟踪文件检查

所以「codex 顺手改了一个测试让断言变绿」在门禁层面是**看不见的**。

### G6 `compat` 只覆盖字符串形态（中，F061 会补）

`compat` 扫的是 addon 内的路径字面量（`demo.`、`res://examples`、`res://tests`）。`extends GmgfLootTable` 这种**类型级**依赖它抓不到。这不算 `compat` 的错——但它意味着「框架不外泄到具体项目」这条规则目前**只在水面下成立**。

---

## 三、建议措施（分两档，第二档需要你授权）

### 第一档：不改保护文件、不碰执行体系以外的东西

| 措施 | 落在哪 | 为什么不算越界 |
|---|---|---|
| Feature 交付前打印 `git status --porcelain` 与允许路径比对，结果写进 `progress.md` | `run_features.sh`（执行策略，非保护文件） | 只加观测，不改门禁判定 |
| `compat`/`all` 日志按 `sha256` 归档进 `docs/evidence/gates/<FID>/` | 同上 | 只加证据 |

严格说这也要改 `run_features.sh`，属于「执行体系」——**按你的第 10 条不擅自改，等你点头**。

### 第二档：G-001 治理任务（必须单独授权）

1. `tools/guard_manifest.json`：`{path: sha256}`，保护文件全覆盖（含 `gate.sh`、`compat_host/**`、`run_phase1_gate.sh`、`tests/run.gd` 协议段的哈希或行区间哈希）
2. `tools/check_guard.py`：比对并输出 `GUARD OK` / 差异行
3. `run_features.sh`：codex 前后各一次；变更即 `reject`，不提交
4. `feature_status.py`：
   - `accept` 要求 `awaiting_review == true`
   - `start` 写 `implemented_by`；`accept` 要求 `accepted_by != implemented_by`
   - baseline 单调：`all < 现 baseline` 直接拒绝
5. CI 加 `GUARD OK` 步骤（per-commit 校验）
6. ADR：谁能改保护文件、改了要留什么（`docs/05-adr/`）

预计 22 条断言。**会改 `run_features.sh` 与 `feature_status.py`，所以要你批。**

---

## 四、一条低成本高收益的临时补丁（不改任何文件）

在 G-001 落地前，手工复核时加两步（我自己执行，不写进仓）：

```bash
git diff --stat <base>..HEAD -- tests/compatibility tools/compat_host tools/gate.sh tests/run.gd
git log --oneline <base>..HEAD -- tests/compatibility tools/compat_host tools/gate.sh
```

为空才继续验收。这两条命令在 `progress.md` 里留输出即可作为证据——**但这仍然依赖我自觉执行**，属于「人工机制」，不是机器机制。机器机制只有 G-001。

---

## 五、判定

| 你的问题 | 回答 |
|---|---|
| 有没有独立于执行者自述的验证？ | **门禁数值有**（脚本从日志抠），**改动范围部分有**（F050/F052 的 git 历史断言），**保护文件没有**，**验收身份没有**，**门槛数值没有** |
| 执行者能不能自己宣布通过？ | 能。`accept` 不校验 `awaiting_review`，也不校验身份 |
| 现在靠什么兜底？ | 只靠「codex 的 prompt 里写了不许 commit」这一句话，和人的记忆 |
