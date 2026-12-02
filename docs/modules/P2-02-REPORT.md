# P2-02 定义加载与索引门禁报告

`GmgfDataLoader` 复用 Godot 的 JSON 和 Resource 读取能力，同一路径共享解析值及计数。JSON 语法诊断保存 Godot 原始错误文本并标出源文本行列。`GmgfDataRegistry` 可按调用方的 Schema 校验单条或批量定义，默认整批通过再登记，部分模式保留通过项及所有错误。登记值保留原引用。公共 API、缓存清除和部分失败行为见 [核心规格](../04-modules/CORE_SPEC.md#p2-02-定义加载与索引)。

## 改动前证据

原工作区包含 P2-01 交付。导入退出 `0`，请求 `data` 时实际输出 `FAIL 未知 suite：data`，退出 `1`，`all` 退出 `0`。

```text
SUMMARY suite=data pass=0 fail=1 skip=0
SUMMARY suite=all pass=382 fail=0 skip=0
```

## 验证环境与命令

Windows 11 专业工作站版 64 位（10.0.26300），Godot `4.5.stable.official.876b29033`，工作目录 `C:/dsh/gmgf`。以下门禁均离线执行并退出 `0`。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=data
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

坏 JSON 的 `data` 断言打印了下列实际诊断。

```text
res://tests/support/data_fixtures/invalid_token.json：第 3 行，第 12 列：Unexpected character
res://tests/support/data_fixtures/missing_separator.json：第 3 行，第 3 列：Expected '}' or ','
res://tests/support/data_fixtures/invalid_escape.json：第 2 行，第 12 列：Invalid escape sequence
res://tests/support/data_fixtures/unexpected_multiline_token.json：第 2 行，第 8 列：Expected ':'
```

额外的本地探针用 `ResourceSaver.save` 创建临时 `.res`，验证缺失时计数为 `0`，创建后加载为 `Curve`，重复调用共享同一实例且计数为 `1`。探针退出 `0` 并删除临时文件。`all` 保留 Phase 1 的 330 条断言和 P2-01 的 52 条断言，绝对路径查找、构造错误和订阅者断言探针照常输出预期错误。`compat` 验证独立宿主和仓库的 41 个 addon 文件一致，独立导入及宿主边界检查通过。

## 交付

改动文件

- `addons/gmgf/core/data/loader/data_loader.gd`、`data_loader.gd.uid`、`json_error_position.gd`、`json_error_position.gd.uid`
- `addons/gmgf/core/data/registry/data_registry.gd`、`data_registry.gd.uid`
- `tests/unit/data/data_suite.gd`、`data_suite.gd.uid`
- `tests/support/data_fixtures/` 下的 `definition.tres`、`definitions.json`、`null_definition.json`、`invalid_token.json`、`missing_separator.json`、`invalid_escape.json`、`unexpected_multiline_token.json`
- `tests/run.gd` 的 `SUITES` 数组和 `data` 分支
- `docs/04-modules/CORE_SPEC.md`、`docs/PROJECT_STATUS.md`、`docs/modules/P2-02-REPORT.md`

新增 suite 为 `data`，共 64 条断言。依赖为现有的结果、诊断和可选 Schema 类型，以及 Godot 原生 API。批量登记的 `allow_partial` 默认为 `false`。现有 suite、测试输出协议和 P2-01 接口保持兼容。

```text
SUMMARY suite=data pass=64 fail=0 skip=0
SUMMARY suite=all pass=446 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

门禁未执行项为零。未完成的边界是对象属性同名时的严格查询语义。Godot 拒绝声明 `get(String)`，实现沿用已有服务注册表的原生 `Object.get(StringName)` 和 `_get` 接法，String 参数可直接调用。探针确认空索引的 `has("script")` 和 `has("_definitions")` 均为 `false`，原生 `get` 仍可能读取同名对象属性。该边界需要严格覆盖时，由项目负责人决定是否调整查询 API。下一入口为项目负责人派发 [P2-03](../../tasks/P2-03.md)。
