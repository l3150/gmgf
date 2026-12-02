# P2-03 SaveManager 门禁报告

`GmgfSaveManager` 接收模块导出的字典，负责存档信封、读回校验、备份、恢复和迁移调度。宿主通过模块登记声明当前版本及迁移回调，加载成功后自行将结果交回模块导入。快照失去登记时仍保留原数据和版本。公共 API、默认值和文件布局见 [核心规格](../04-modules/CORE_SPEC.md#p2-03-存档与迁移协调)。

## 改动前证据

P2-02 已验收。以下两条命令在改动前执行。请求 `save` 时 runner 输出 `FAIL 未知 suite：save` 并退出 `1`，`all` 退出 `0`。

```text
SUMMARY suite=save pass=0 fail=1 skip=0
SUMMARY suite=all pass=446 fail=0 skip=0
```

## 门禁环境与证据

Windows 11 专业工作站版 64 位（10.0.26300），Godot `4.5.stable.official.876b29033`，工作目录 `C:/dsh/gmgf`。以下命令离线执行，全部退出 `0`。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=save
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

- 覆盖保存的备份与前一代主档逐字节一致。显式 `backup` 将最后一次成功保存的快照复制到备份，破坏主档 JSON 后实际读回该快照。另有独立断言覆盖校验和错误触发回退、主备均损坏及无备份场景。
- 在 Windows 上用目录真实阻挡临时写入及备份轮换。最终重命名和回滚失败由测试子类注入，分别核对旧档在主路径恢复和旧档留在备份仍可加载。主档已损坏且存在有效备份时，保存直接替换坏主档，保留有效备份。
- 迁移用独立 Godot 子进程触发真实脚本断言。子进程报告 `MIGRATION_CHECK failed=1 located=1 unchanged=1`。缺少迁移回调的批量夹具报告两个模块错误。
- 校验和通过后，信封和模块数据中的三个非法字段在一次校验中分别定位。
- 单次解析、外部篡改、对象路径、未知模块版本、空模块、槽位隔离和 `user://` 独立目录清理均有断言。额外原生探针发现 Godot 在直接读写 JSON 时会改变数值精度或类型，修正后的探针输出 `NUMERIC_PROBE finite=109955 misses=0`。探针脚本随验证清理。
- `all` 保留已有 446 条断言，包含 Phase 1 的 330 条及 Phase 2 已验收的 116 条。既有绝对路径查找、构造断言和订阅断言探针照常输出预期错误。

## 交付

改动文件

- `addons/gmgf/core/save/` 下的 `save_manager.gd`、`save_json.gd` 及各自的 `.gd.uid`。
- `tests/unit/save/` 下的 `save_suite.gd` 及其 `.gd.uid`。
- `tests/support/save_fixtures/` 下的 `migration_error_check.gd` 及其 `.gd.uid`。
- `tests/run.gd` 的 `SUITES` 数组和 `save` 分支。
- `docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`、`docs/modules/P2-03-REPORT.md`。

新增 suite 为 `save`，共 118 条断言。新增公共 API 为 `GmgfSaveManager` 的七个方法，依赖现有 `GmgfResult`、`GmgfDiagnostic` 和 Godot 原生 API。既有公共接口、开关和测试协议保持兼容。

```text
SUMMARY suite=save pass=118 fail=0 skip=0
SUMMARY suite=all pass=564 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

本包门禁未执行项为零。实测范围为锁定 Windows 引擎的单写入者存档和可恢复的文件操作失败。未完成项和待决事项均为无。下一入口由项目负责人派发 P2-04。
