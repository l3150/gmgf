# P2-01 结果类型与声明式 Schema 门禁报告

交付了 `GmgfResult` 的成功及失败构造，以及 `GmgfSchema` 的声明式字典校验。一次调用收集字段和数组元素的错误，每条诊断给出完整路径。成功结果包含规整过的值和可选字段默认值，字典和数组由结果独立持有。现有装配诊断与 Phase 1 调用继续通过原有入口。见 [核心规格](../04-modules/CORE_SPEC.md#p2-01-结果类型与声明式-schema)。

## 改动前证据

在 `20ba13a` 工作区基线上，导入退出 `0`，聚合门禁退出 `0`。单独请求 `schema` 时报告 `FAIL 未知 suite：schema`，退出 `1`。

```text
SUMMARY suite=all pass=330 fail=0 skip=0
SUMMARY suite=schema pass=0 fail=1 skip=0
```

## 验证环境与命令

Windows 11 专业工作站版 64 位（10.0.26300），Godot `4.5.stable.official.876b29033`，工作目录 `C:/dsh/gmgf`。按以下命令离线验证，最终四条命令均退出 `0`。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=schema
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

导入完成全局类注册。`schema` 每条断言均打印实际观测值，覆盖默认值隔离、JSON 间接产生的浮点数、数值规整、边界诊断、未知字段、嵌套路径和一次收集多个错误。开发中补测 `Dictionary[int, bool]` 时捕获过 Godot 的键类型不匹配日志，修正后独立 `schema` 运行无引擎错误。`all` 保留 Phase 1 的 330 条断言，其中入树前绝对路径查找、构造错误和订阅者断言探针按预期输出错误日志。`compat` 核对独立宿主与仓库的 35 个 addon 文件一致，独立导入及宿主边界检查通过。

## 交付

改动文件

- `addons/gmgf/core/result/result.gd`、`result.gd.uid`
- `addons/gmgf/core/data/schema/schema.gd`、`schema.gd.uid`
- `tests/unit/schema/schema_suite.gd`、`schema_suite.gd.uid`
- `tests/run.gd` 的 `SUITES` 数组及 suite 分支
- `docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`、`docs/modules/P2-01-REPORT.md`

新增 suite 为 `schema`，共 52 条断言。

```text
SUMMARY suite=schema pass=52 fail=0 skip=0
SUMMARY suite=all pass=382 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成与未执行项均无。待决事项无。交付保留在工作区，下一入口为项目负责人派发 [P2-02](../../tasks/P2-02.md)。
