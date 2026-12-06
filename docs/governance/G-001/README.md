# G-001 治理任务（A/B/C）总览

> 状态：**规格草案，未实施**。实施需项目负责人在看过本目录三份 spec 与 `ADR-0005` 后单独授权。
> 本任务**不进 Feature 队列**，不占用 F 编号，不受「`all ≥ baseline+20`」这条普通 Feature 门禁的约束——它有自己的验收标准（见 §四）。

## 一、为什么不是一条 Feature

普通 Feature 的门禁是「多 20 条断言 + compat 绿」，它的前提是**门禁本身可信**。G-001 改的正是这个前提，所以：

- 不能用普通 Feature 的门禁公式验收自己（自我指涉）；
- 必须由项目负责人授权，且改动范围要先审批后实施；
- 完成后由独立审查（不是实现者自述）判定是否启用新机制。

## 二、三个子任务的边界

| 子任务 | 管什么 | 主要改动文件 | 是否碰保护文件 |
|---|---|---|---|
| **G-001A** | 保护范围与修改完整性：清单、哈希、允许路径、工作区/暂存区/未跟踪、Git 状态、检查器自校验 | 新增 `tools/governance/guard_manifest.json`、`tools/governance/check_guard.py`、`tests/governance/**`；`tests/run.gd` 加协议段标记两行 | **是**（`tests/run.gd` 加标记；清单本身包含它） |
| **G-001B** | 状态机与基线完整性：`await` 前置、`implemented_by`/`accepted_by`、门禁数值只认证据、baseline 前后值、失败不推进、中断恢复 | `tools/feature_status.py`、`docs/evidence/feature-baseline.json`（schema 扩展）、`docs/feature-list-revisions.json` | 否（但 `feature_status.py` 属执行体系） |
| **G-001C** | 可信验收证据：候选快照、证据绑定、审查绑定、变化即失效、CI 一致、三层区分 | 新增 `tools/gate_evidence.py`、`docs/evidence/{gates,reviews}/**`；`tools/gate.sh` 末尾追加证据落盘一行 | **是**（`gate.sh`） |

**依赖关系**：A 可以独立做；B 依赖 A 的路径检查结果进入证据；C 依赖 B 的状态字段。实施顺序 A → B → C，每步独立验收。

## 三、明确不做的事

- 不启用沙箱，不降低 Codex / DSH 的默认工具权限。
- 不引入第二套调度系统；`run_features.sh` 仍是唯一调度器。
- 不改变普通 Feature 的完成定义（`base+20` / `compat` 绿 / `await` / 独立 `accept`）。
- 不把 `implemented_by != accepted_by` 宣传成身份认证。
- 不在本任务里顺手重构 `Health`、`Attribute` 或任何玩法模块。
- 不宣称实现了「不可绕过的安全边界」——当前环境做不到，只做「可发现、可追溯」。

## 四、验收标准（G-001 自身）

1. **改动清单先审批**：A/B/C 各自的实施文件清单、状态迁移图、兼容影响、失败恢复方案，先提交再动代码。
2. **反向测试全绿**：你列的 11 条攻击场景逐条有自动化用例（见各 spec 的「反向测试」节），且**每条都能复现失败**（在未加修复的旧实现上必须红）。
3. **不降低现有门槛**：`all 4149/0`、`compat 10/0` 保持；新增断言只加不减。
4. **独立审查**：实现者与审查者不同；审查者复跑全部反向测试并核对 `guard.json` 证据。
5. **失败恢复演练**：在 `accept` 过程中 `kill -9`，重启后 `audit` 必须报出残留 intent 并能 `recover`。
6. **限制如实记录**：ADR-0005 必须写下「同权限可改 manifest，靠 git 历史发现」这类限制。

## 五、实施顺序（对应你的编号）

```
1 清除 AGENTS.md 过期 Phase 0 约束  ← 已完成（本轮）
2 阶段一文档治理                      ← 已完成（本轮）
3 G-001A → 4 G-001B → 5 G-001C       ← 等授权
6 验证新治理机制（反向测试 + 独立审查）
7 恢复 Feature 自动队列
8 F061 → 9 F062A/F062B → 10 F063 → 11 F064
```

## 六、文件导航

- `G-001A-SPEC.md`：保护范围、manifest schema、检查项、反向测试 A 组
- `G-001B-SPEC.md`：状态迁移图、证据校验、baseline 结构、恢复策略、反向测试 B 组
- `G-001C-SPEC.md`：快照与绑定、失效规则、CI 一致、三层区分、反向测试 C 组
- `docs/05-adr/ADR-0005-gate-integrity.md`：决策与限制
