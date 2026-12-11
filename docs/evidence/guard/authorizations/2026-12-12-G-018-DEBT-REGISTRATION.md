# G-018 治理债务登记：F063-C25 套件末位注册约束

**类型：** `GOVERNANCE-DEBT-REGISTRATION`（仅登记，不实施）
**编号：** G-018（Owner 2026-12-12 批准）
**登记时点：** 2026-12-12　**基线：** `cbaef20f68179647ff49ecb024da03085569a037`
**当前状态：** `REGISTERED — NOT FIXED`

## 1. 债务内容

`tests/unit/health/health_ownership_suite.gd` 中的用例 `C25-suite-registered` 断言「该套件名字在 `tests/run.gd` 的 `SUITES` 数组中位于**末位**」，即套件注册顺序被一条测试反向约束。

**表现（已实测）：** 新增任何套件（如 F068 的 `action_lifecycle` / `reentry_parallel`）若注册在 `health_ownership` 之后，全量 gate 直接失败——EL-008 期间 `t-f068-gate.txt` 的 `GATE_EXIT=1` 就是这条约束导致的（日志按纪律保留，未删除）。

**为什么是债务：** 套件注册顺序是测试框架的实现细节，把它写成断言会让「新增套件」这一正常动作需要修改注册器，形成隐性耦合；且失败信息指向 `F063-C25`，容易被误读成 F063 功能回归。

## 2. 本轮范围（严格）

- **仅登记**：不修改 `tests/unit/health/**`、不修改 `tests/run.gd` 的注册器、不修改其他 Feature 合同与授权范围。
- 不因本债务调整任何验收判据；F068 的 `A10` 仍按修订后配额（112 / A≤88 / B≤26）判定。

## 3. 修复方向（供后续立项参考，未批准实施）

1. 删除「末位」断言，改为「`SUITES` 含该套件」的存在性断言。
2. 若顺序确有语义（如需在末尾校验聚合），改由 `run.gd` 显式声明 `TAIL_SUITES`，让约束成为框架契约而非测试断言。
3. 修复需伴随一次治理回归（`run_gov.py` + 全量 `gate.sh all`），并登记对本文件的状态变更。

## 4. 关联

- EL-009 §三 D5（Owner 批准：单独登记治理债务，本轮不实施）。
- 合同补记：`docs/evidence/guard/authorizations/2026-12-12-F068-EL-009-CONTRACT-AMENDMENT.md` §6。
- 与 G-017（验收历史完整性）**无依赖关系**，可分独立批处理。
