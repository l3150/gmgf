# P1-02 模块清单、Profile 与依赖预检验收

2026-12-02，执行人 Codex。验证环境为 Windows x64（10.0.26300）、PowerShell 和固定控制台引擎 `Godot 4.5.stable.official.876b29033`。证据对应当前工作区。

## 实现前证据

以固定引擎运行下方 `--suite=assembly` 命令，输出 `FAIL 未知 suite：assembly`，退出码为 1。

```text
SUMMARY suite=assembly pass=0 fail=1 skip=0
```

## 公共契约与验证范围

- 新增显式清单 `GmgfModule`、启用配置 `GmgfProfile` 和静态入口 `GmgfDependency.plan()`。入口返回 `GmgfPlan` 与结构化 `GmgfDiagnostic`。预检临时索引随调用结束释放，调用方持有结果。运行依赖为 Godot 原生 API。
- `GmgfModule.enabled` 的默认值为 `true`。同一声明可以由多个 Profile 共享，启用覆盖只作用于当前计划。依赖按已声明模块 ID、已声明服务名的先后次序解析。同层按 ID 升序；未解析的点分模块 ID 报 `unknown_id`，其他缺失依赖报 `missing_dep`。必需服务存在多个已启用提供者时报告歧义。完整字段、默认值及诊断码见[核心规格](../04-modules/CORE_SPEC.md#p1-02-依赖图预检)。
- `assembly` 覆盖任务单的 12 个用例，并验证同层顺序、名称冲突时的解析优先级、共享清单覆盖隔离和实际回路定位。每个非法用例断言失败、顺序为空、命中诊断码和关联 ID、包含定位详情以及构造计数为 0。计数器来自输入清单测试子类的 `_init()`，正向对照验证了复制清单会增加计数。运行时实例构造验证属于宿主接入阶段。
- 本包首次引入这些公开类型，无既有资源迁移。runner 仅注册 `assembly`。聚合套件继续执行已有 `probe` 的 24 项断言。兼容证据覆盖固定 Windows 引擎的无头运行，其他平台和独立宿主验证未执行。

## 实际门禁

```powershell
$gmgfGodot = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $gmgfGodot --headless --path C:/dsh/gmgf --import
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=assembly
& $gmgfGodot --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

三条命令均退出 0。`all` 保留了 P1-01 离树绝对路径探针预期的两条 Godot 错误日志，详见 [P1-01 验收报告](../03-development/P1-01-REPORT.md#引擎观测)。

## 交付

改动文件：

- 框架新增 `addons/gmgf/core/manifest/module.gd`、`addons/gmgf/core/config/profile.gd`、`addons/gmgf/core/dependency/dependency.gd`、`addons/gmgf/core/dependency/plan.gd`、`addons/gmgf/core/diagnostics/diagnostic.gd`，及各自的 `.gd.uid`。
- 测试新增 `tests/unit/assembly/assembly_suite.gd`、`tests/support/fixtures/counted_manifest.gd`，及各自的 `.gd.uid`。注册改动位于 `tests/run.gd`。
- 文档为 `docs/modules/P1-02-REPORT.md`、`docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`。

新增 suite：`assembly`（107 项断言）。

门禁输出：

```text
SUMMARY suite=assembly pass=107 fail=0 skip=0
SUMMARY suite=all pass=131 fail=0 skip=0
```

未完成：无。

待决事项：无。

下一入口为 [P1-03 任务单](../../tasks/P1-03.md)。
