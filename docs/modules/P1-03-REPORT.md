# P1-03 生命周期与 ServiceRegistry 验收

2026-12-02，执行人 Codex。验证使用 Windows x64（10.0.26300）、PowerShell 与固定控制台引擎 `Godot 4.5.stable.official.876b29033`，证据对应当前工作区。

## 实现前证据

用下方生命周期命令运行基线，出现 `FAIL 未知 suite：lifecycle`，进程退出 1。

```text
SUMMARY suite=lifecycle pass=0 fail=1 skip=0
```

固定引擎探针观察到 `_init()` 报脚本错误后 `new()` 仍能返回对象，带 `Error` 返回类型的回调中断后可以返回默认值 `0`。宿主在同步启停期间用原生 `Logger` 观察同线程脚本错误，据此判定阶段失败，并保留引擎原始日志。构造错误在独立子进程中触发，父 suite 验证实际报错位置、子进程退出码和 11 条回滚断言。Windows 子进程通过 ASCII 编码传回断言说明，父进程解码为中文。

## 公共契约

- 宿主依赖 P1-02 的 `GmgfDependency.plan()`，补充工厂与配置形状检查。停用的模块零构造。P1-02 的入口、资源字段与诊断码沿用原契约。
- 模块配置由 Profile 的 `module_configs` 元数据承载，缺省为空字典。宿主复制配置容器，模块只从 context 取得声明的服务，运行期间宿主持有 registry。
- 成功结果的 `entry.get_service(name)` 对宿主开放已发布服务。停止时先撤销入口，`stop()` 返回关停诊断。生命周期、所有权和诊断码见[核心规格](../04-modules/CORE_SPEC.md#p1-03-生命周期与服务注入)。
- `lifecycle` 验证 A 到 B 的同一引用注入、激活期间登记与发布时机、构造／初始化／激活三类失败、服务登记失败、回收失败仍继续清理、重入、重复停止及同一 Profile 重启。运行依赖为 Godot 原生 API，无配置迁移。

## 实际门禁

```powershell
$gmgfGodot = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $gmgfGodot --headless --path C:/dsh/gmgf --import
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=lifecycle
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

三条命令均退出 0。导入无错误。两个 suite 日志均保留预期的 `SCRIPT ERROR: Assertion failed: P1-03 BrokenModule._init`。聚合日志另有 P1-01 离树绝对路径探针的两条预期引擎错误。验证范围为固定 Windows 引擎的无头运行，其他平台及独立宿主未执行。相关证据见 [P1-01 验收报告](../03-development/P1-01-REPORT.md#引擎观测)。

## 交付

改动文件

- 新增 `addons/gmgf/core/bootstrap/module_host.gd`、`addons/gmgf/core/bootstrap/start_result.gd`、`addons/gmgf/core/lifecycle/module_context.gd`、`addons/gmgf/core/lifecycle/module_instance.gd`、`addons/gmgf/core/registry/service_registry.gd`，以及各自的 `.gd.uid`。
- 新增 `tests/support/fixtures/lifecycle_fixture.gd`、`tests/unit/lifecycle/lifecycle_suite.gd`、`tests/unit/lifecycle/constructor_check.gd`，以及各自的 `.gd.uid`。在 `tests/run.gd` 注册 `lifecycle`。
- 更新 `docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`，新增 `docs/modules/P1-03-REPORT.md`。

新增 suite 为 `lifecycle`（86 项断言）。

门禁输出

```text
SUMMARY suite=lifecycle pass=86 fail=0 skip=0
SUMMARY suite=all pass=217 fail=0 skip=0
```

未完成事项为无。

待决事项为无。

下一入口为 [P1-04 任务单](../../tasks/P1-04.md)。
