# G-017 治理债务登记（验收历史完整性）

**状态：** `REGISTERED — NOT FIXED`　**登记日：** 2026-12-12　**登记人：** 实施侧（EL-009 本轮）
**性质：** **F068 正式验收的硬门禁**（EL-009 §二）。本轮**未获授权**修改 `tools/governance/**`，也未执行 `baseline`/`seal`，故本文件只登记事实与边界，不构成修复。

## 缺陷（一句话）

「已验收 Feature 存在正向验收证据，但缺有效 revision」时，治理检查**不 fail-closed**：把「没有 revision」当成「从未验收」，`check-paths` 与 `audit` 均静默放行。

## 复现（仓外沙箱，未动正式仓历史）

| 步骤 | 结果 |
|---|---|
| 基线 | `audit` → 73 features / 7 revisions；`check-paths --feature F068` → ok / frozen / violations=[] |
| 在沙箱里插入一条 F068 的 `SIMULATED` 验收 revision | `audit` → 73/8；`check-paths` → 仍 ok |
| **删除 F068 的真实验收 revision** | `audit` → 73/7（仅少一条计数，仍 OK）；`check-paths --feature F068` → **仍 ok / frozen / violations=[]** |

第八轮审查另在临时克隆以「前后对照」独立复现：删除 **F066** 真实验收 revision 后，`check-paths --feature F066/F067/F068` 的 verdict 与违规数（31/20/0）**完全不变**，`reasons` 全空；`audit` 仅把 revision 计数 7 改为 6 且仍 `OK`。

## 修复方向（方案见 `report/EL-009-G017-IMPLEMENTATION-PLAN.md`，未实施）

从 Git 历史推导「曾经验收」，与候选提交摘要、门禁证据、审查记录**三向锚定**；**有正向验收证据但缺有效 revision → fail-closed**；不得只依赖一个可删除的文件。

## 明确不能主张的事

- 不宣称不可否认性或身份认证（Git 哈希 ≠ 身份认证；`accept-history.json` 不受封印保护；`reviewed_by`/`accepted_by` 非数字签名）。
- 不宣称能防恶意管理员或防历史重写。
- 本登记不改变 G-015/G-016 的既有语义，也不引入任何白名单或放宽授权面。

## 与 G-018 的区别

| | G-017（本文件） | G-018 |
|---|---|---|
| 内容 | 验收历史完整性（缺 revision 不 fail-closed） | `health_ownership_suite` 的 `C25-suite-registered` 末位注册约束 |
| 状态 | `REGISTERED — NOT FIXED`，**F068 验收硬门禁** | `REGISTERED — NOT FIXED`，非门禁 |
| 本轮 | 未实施（未获授权） | 未实施（Owner 明确只登记） |
