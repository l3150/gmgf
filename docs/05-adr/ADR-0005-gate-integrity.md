# ADR-0005 门禁完整性：可发现而非不可绕过

## 状态

提议，2026-12-06。待项目负责人批准后进入 G-001A/B/C 实施；本 ADR 只确定方向与边界，不改变现有门禁数值。

## 背景

现状核查（`docs/governance/05-GATE-INTEGRITY.md`）：

- 保护文件清单只写在 `docs/PHASE8-CONTRACT.md` 与派活 prompt 里，`grep -rn "guard|保护文件" tools/*.py tools/*.sh` 为空——**机器层零校验**。
- `tools/feature_status.py` 的 `accept` 只校验 `status == in_progress`，不要求先 `await`；`--all` / `--compat` 是命令行传入的整数，与任何证据无关；baseline 直接覆写，不留前值。
- 实证：2026-12-05 为修 CI，实现方改了 `tests/compatibility/**` 与 `tools/gate.sh`（均在保护清单内），门禁仍全绿，系统无从发现。

因此「门禁通过」目前只证明**被跑的那套测试通过了**，不证明测试与被保护文件未被改动。

## 决策

1. 引入保护文件哈希清单（`tools/governance/guard_manifest.json`）与检查器（`check_guard.py`），覆盖：保护文件、协议段区间、Feature 允许路径、工作区/暂存区/未跟踪文件、Git 状态异常、检查器自校验。
2. 收紧状态机：`accept` 需要先 `await`、需要实现者与验收者不同、需要证据文件；门禁数值只从证据的 `SUMMARY` 行解析，不接受裸数字。
3. 证据与候选代码树绑定（`git rev-parse HEAD^{tree}`），代码变化即失效；审查结论绑定同一棵树。
4. baseline 记录前后值、Feature、证据路径、规则版本、实现者/验收者、树；验收失败或中断不推进。

## 备选与代价

| 方案 | 优点 | 代价 / 为什么不用 |
|---|---|---|
| 维持现状（靠文档与自觉） | 零成本 | 已证明会被无意触发；事后无法追溯 |
| 只用 git 历史复查 | 无新代码 | 发现问题时已推送；依赖有人想起来查 |
| 同一工作区内 manifest（**本方案**） | 实施简单、无外部依赖 | 与保护文件同可写范围，**不是信任根**，只能事后发现 |
| 远端 manifest + 签名 / 独立校验服务 | 更强的隔离 | 需要额外基础设施与密钥管理，超出当前单人自动队列的需要 |

本方案明确不提供操作系统级隔离；如未来需要更强边界，应新开 ADR，不在本 ADR 里扩张解释。

## 信任根与限制（必须随文档一起发布）

- 信任根是 **git 历史 + 远端**：manifest 的任何变更必须是独立治理提交，`git log -p` 可追溯；CI 从 `origin/main` 取 manifest 与工作区比对。
- 验证者是 CI 与独立审查者，不是实现者自述。
- `implemented_by != accepted_by` 只证明记录中的角色不同，**不是身份认证**。
- 不启用沙箱、不降低 Codex / DSH 的默认工具权限。

## 后果

- 普通 Feature 的完成定义**不变**：`all ≥ baseline+20`、`compat` 绿、`await`、独立 `accept`。
- 新增义务：每条 Feature 结束时要产出 guard 证据与 gate 证据；证据缺失则不能 `accept`。
- 保护文件清单从「文档约定」变为「机器清单」，清单自身也受保护（增删条目属治理变更）。
- `accept` 流程从「一条命令 + 两个数字」变为「start → await → 证据 → accept」，多一步但与现有 `run_features.sh` 的门禁链一致。

## 验证

G-001 自身验收：11 条反向测试（见 `docs/governance/G-001/*-SPEC.md` 的 A/B/C 组）+ 中断恢复演练 + 独立审查复核。未通过前不启用新机制，F061–F064 保持暂缓。

## 修订 R2（2026-12-06 实施后）

- **信任根具体化为 `trusted_governance_commit`**：`tools/governance/trusted.json` 记录清单哈希与该提交；`verify` 以 HEAD 中的封印为准，未提交的封印/重建不生效。`origin/main` 不作为可信依据。
- **双快照**：`candidate_commit`（候选提交）+ `candidate_content_digest`（实际验收输入的内容指纹）。前者用于历史定位，后者用于判定内容是否变化；治理输出的正常写入不再误判失效。
- **保护分层**：`STATIC_PROTECTED` / `TASK_FROZEN` / `CONTROLLED_MUTABLE`；baseline 不设永久静态哈希。
- **证据**：由独立审查者实际运行产生，唯一 `run_id`，与候选内容、规则版本、授权互绑；证据写盘失败即禁止验收。
- **实施顺序**：A（已验收）→ B → C；整体端到端验收通过前，新机制不接管普通 Feature 队列。
- 能力限制不变：同权限环境下只提供流程级完整性与可追溯性，**不宣称不可绕过**；不启用沙箱、不降低执行权限。
