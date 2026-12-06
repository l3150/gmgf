# 测试规范

## 测试层次

| 层次 | 现行目标 |
|---|---|
| 单元 | ID 和配置验证、图排序和循环、合法与非法状态转换、共享定义实例隔离 |
| 集成 | 注入和启动顺序、无法启动时的零构造或逆序回滚、关停和再启动、订阅释放及重入 |
| 端到端冒烟 | 导入真实主场景并执行一次动作，核对标签、状态和通知 |
| 兼容 | 独立临时宿主以同版本引擎导入实际分发 addon，独立启动、执行和停止 |
| 性能 | 后续针对真实基线用 Profiler 与代表性负载，记录硬件、样本、单位和可接受阈值 |

## 执行和证据

以下命令为**现行契约**，已在 `4.5.stable.official.876b29033` 实测。`$gmgfGodot` 指向锁定版本的可执行文件；
本地一键门禁用 `bash tools/gate.sh`（依次执行 import、`all`、`compat`，末尾打印 `GATE OK` 或退出码非零）。

```powershell
& $gmgfGodot --version
& $gmgfGodot --headless --path . --import
& $gmgfGodot --headless --path . -s res://tests/run.gd -- --suite=all
& $gmgfGodot --headless --path . -s res://tests/run.gd -- --suite=compat
```

套件名以 `tests/run.gd` 的注册表为准；聚合套件是 `all`，兼容套件是 `compat`（**不是** `compatibility`）。
历史文档里出现的 `probe`、`assembly`、`lifecycle`、`demo` 是早期套件名，不代表当前注册表。目录路径以仓库根解析。运行完检查 `$LASTEXITCODE`、用例数量与错误输出，失败、零用例、未知套件、初始化错误或超时均判失败。预期拒绝用例验证具体错误，故意失败探针以独立执行参数验证退出码 1，正常用例返回 0。集成 runner 为生命周期用例使用独立夹具或重置所有者，避免顺序依赖。用例日志标明套件和失败点。

## 验收证据（G-001C，ACTIVE）

`bash tools/gate.sh` 仍是**给人看的一键门禁**，行为不变。验收用的证据由独立方生成，不由实现者提供：

```bash
python tools/governance/gate_evidence.py produce --feature <FID> --runner-id <谁跑的>
python tools/governance/gate_evidence.py compare --local <本地 evidence.json> --ci <CI artifact evidence.json>
```

证据落在 `docs/evidence/gates/<FID>/<run_id>/`：`evidence.json`（入 Git）+ 原始日志（不入 Git，本机归档与 CI artifact 保留）。
实现者交付的测试报告**只作参考**：数字以证据里的 `SUMMARY` 原文为准，且必须来自独立运行。

## 兼容与性能

记录引擎完整版本、系统、工件标识、命令、退出码及证据位置。P1-05 的兼容用例从隔离目录启动新 Godot 进程并捕获子进程退出码，内部设超时且由调用方保存诊断。后续对公共签名、事件、内容或存档结构变更补回归夹具。常规开发测试覆盖受影响的路径，合入后聚合运行。从旧版本迁移的测试和性能基准随真实消费者引入。
