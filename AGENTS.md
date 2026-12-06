# GMGF Agent 工程规则

本文件只管四件事：**读什么、能改什么、不能做什么、怎么交**。工程规则不写在这里。

## 一、入场顺序

按顺序读，读到能开工为止，不要通读全仓：

1. [项目章程](docs/00-project/PROJECT_CONSTITUTION.md)——使命、六条工程原则、谁批准什么。**这是约束的最高来源。**
2. [README](README.md) 的「当前状态」块——门禁数字、版本、套件数。
3. [CHANGELOG](CHANGELOG.md) 最新一节——上一版做了什么、遗留什么。
4. [项目状态](docs/PROJECT_STATUS.md) 的「当前状态」第一条（更早的节是历史日志，数字已过期）。
5. 本任务的 `docs/features/<FID>.json`——允许路径、验收标准、专项禁令。
6. 相关模块的[模块索引](docs/04-modules/MODULE_INDEX.md)条目与 [ADR](docs/05-adr/README.md)。

开工前先查 Godot 原生能力与已有模块，不要重写已有能力。
框架 addon 不得引用宿主游戏、样例或测试资源（由 `compat` 套件断言）。

工程规则见[工程规范](docs/02-standards/ENGINEERING_STANDARD.md)；测试命令与证据要求见[测试规范](docs/02-standards/TESTING_STANDARD.md)；模块公共面约定见[模块规范](docs/02-standards/MODULE_STANDARD.md)；代码风格见[代码规范](docs/02-standards/CODING_STANDARD.md)；版本与兼容承诺见[版本规范](docs/02-standards/VERSIONING_STANDARD.md)；角色与交接见[Agent 协作](docs/02-standards/AI_AGENT_PROTOCOL.md)。

本文件与上述规范冲突时，以**章程与工程规范**为准。

## 二、修改权限

一处改动必须**同时**满足三条，缺一条就先申请授权：

1. 属于当前 Feature 明确授权的范围（允许路径、验收标准）。
2. 不在未经授权的保护范围内（清单见[工程规范](docs/02-standards/ENGINEERING_STANDARD.md) §12）。
3. 不违反[项目章程](docs/00-project/PROJECT_CONSTITUTION.md)与正式工程规范。

**必须项目负责人明确同意**，不得自行决定：破坏性变更（删改公共签名、改事件或存档字段语义、改稳定 ID、改资源路径与默认值）、修改保护文件、新增第三方依赖或 Autoload、持久化数据迁移、大规模跨模块重构、修改治理规则本身。

在 Feature 授权路径内**新增向后兼容的 API 与新增断言**无需逐次授权，但第 2、3 条仍然有效。

## 三、执行红线

1. **不碰 Git**：不 `commit`、不建分支、不 `push`。提交由调度侧在门禁通过后完成。
2. **不自标完成**：实现者只交候选变更与报告，**不自己 `await`**。候选冻结、`await`、独立门禁与审查、`accept`、正式提交都由调度侧完成（`tools/feature_status.py`）；`done` 只能由独立复核后的 `accept` 写入。**门禁通过不等于验收完成。**
3. **门禁数值以正式执行策略为准**：唯一来源是 `tools/governance/policy.json`，当前基线与事务记录在 `docs/evidence/feature-baseline.json`。其他文档只描述行为，不独立维护数值。
4. **不得靠削弱断言获得通过**：不许删除、跳过、弱化有效断言，不许改既有期望值。因正式规格变更需要修正旧断言语义时，必须给出依据（规格条款 + 差异说明）并接受独立审查。
5. **不碰保护文件**：具体清单以 `tools/governance/guard_manifest.json` 为权威（原则见工程规范 §12）；清单以内一律申请专项授权，不得以「顺手修」为由修改。开工前跑 `python tools/governance/check_guard.py scope --feature <FID>` 自查范围。
6. **规则冲突不自行放宽**：发现两份规则说法不同，停下、记录两处位置、交给项目负责人，不得自行选择更宽松的一方。

## 四、交付

按[测试规范](docs/02-standards/TESTING_STANDARD.md)给出可复现证据：执行了什么命令、什么环境、什么结果、哪些没执行及原因。未实际运行不得宣称通过；未测量不得宣称性能改善。

交接包含：改动路径清单、API／开关／依赖变化、兼容影响、已知限制、未完成项、下一入口。更新受影响的契约文档与[状态页](docs/PROJECT_STATUS.md)。

不要复制规范正文到本文件或别处——需要引用就写路径。
