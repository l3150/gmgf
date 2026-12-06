# G-001 整体验收记录

2026-12-06。G-001 不占 Feature 编号，不以 `baseline+20` 作为自身验收标准；判据是**治理测试全绿 + 真实门禁未降低 + 真实端到端证据链成立**。

## 实测

| 项 | 实测值 | 命令 |
|---|---|---|
| 保护与范围（A） | `Ran 27 tests … OK` | `python tests/governance/test_guard_a.py` |
| 状态机与事务（B） | `Ran 27 tests … OK` | `python tests/governance/test_status_b.py` |
| 证据管线（C） | `Ran 9 tests … OK` | `python tests/governance/test_evidence_c.py` |
| 聚合门禁 | `[all] exit=0 SUMMARY suite=all pass=4149 fail=0 skip=0` | `bash tools/gate.sh` |
| 兼容门禁 | `[compat] exit=0 SUMMARY suite=compat pass=10 fail=0 skip=0` | 同上 |
| 清单封印 | `GUARD verify OK … sealed … 保护条目 18` | `check_guard.py verify --require-sealed` |
| 真实证据 | `docs/evidence/gates/G-001C/20261206e-g001c-0cd97db/evidence.json` | `gate_evidence.py produce` |
| 本地 vs CI | `COMPARE OK（内容/策略/检查器/引擎/命令/结果一致）` | `gate_evidence.py compare` |
| CI | run `47633615487` success（含 guard + A/B/C + 证据产出） | `gh run view` |

`4149/0` 与 `10/0` 与 G-001 前一致，**没有降低**。

## 覆盖到的反向/正向场景（63 个用例中的代表项）

同时改检查器+清单+保护文件（本地哈希自洽也报异常）／改任务允许路径／删除或替换旧测试注册／协议标记重复或缺失／用 gitignore 藏越界文件／合法新增注册通过／实现者自行验收／缺独立审查／SUMMARY 存在但进程失败／SUMMARY 重复或截断／并发 accept／重复 recover 幂等／正式提交失败后恢复／await 与证据生成不让候选内容错误失效／后续 Feature 不使历史验收失效／测试期间内容变化／证据来自另一候选／证据落盘失败／审查与验收身份不符合授权关系／行尾 CRLF 与 LF 视为同一内容。

## 未覆盖 / 明确不宣称

- 同一可写范围内没有系统级隔离：本机制只提供**流程级完整性与可追溯性**，不宣称不可绕过。
- 角色字段（`implemented_by` / `reviewed_by` / `accepted_by`）只是记录，字符串不同不等于身份认证。
- `docs/evidence/**` 属受控可变目录，不参与内容指纹；证据可信度来自独立重跑，而非哈希自证。
- F001–F060 在旧流程下验收，没有 `tx_id` 与候选指纹；不补造历史事务。
- Windows 下的中断恢复用真实进程终止/故障注入验证，未使用 POSIX SIGKILL。

## 启用状态

G-001 整体通过，新机制自本条起接管普通 Feature 队列（`tools/run_features.sh`）。F061–F064 可以恢复。
