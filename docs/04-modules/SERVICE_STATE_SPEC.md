# P8-02 设置与对象池

## 设置服务

每个 `GmgfSettingsService` 实例持有一份设置定义和当前值。默认值在声明时按 Godot Variant 类型校验。键和值均通过显式 API 读写。

| 公共接口 | 行为 |
|---|---|
| `declare(key: StringName, type: int, default_value: Variant) -> Error` | 空键或非法类型码返回 `ERR_INVALID_PARAMETER`，默认值类型不符返回 `ERR_INVALID_DATA`。同键同类型的合法声明保留原默认值和当前值，同键异型返回 `ERR_ALREADY_EXISTS`。 |
| `declare_all(defs: Array[Dictionary]) -> Array[Dictionary]` | 每项使用 `key`、`type`、`default_value`，按顺序处理。返回全部失败项的 `index`、`key`、`error`，合法项即时生效。 |
| `get(key)`、`get_value(key: StringName) -> Variant`、`undeclared_reads() -> int` | 已声明键返回当前值或默认值。未声明键返回 `null`，漏读计数加一。原生 `get()` 会优先读取对象已有属性。键与对象属性同名时使用 `get_value()`。 |
| `set_value(key: StringName, value: Variant) -> Error` | 未声明键返回 `ERR_DOES_NOT_EXIST`，类型不符返回 `ERR_INVALID_DATA`。按 `typeof()` 严格校验。值相等时返回 `OK`，保留原脏标记。 |
| `on_changed(callback: Callable) -> Error` | 登记同步回调，参数为键和已提交的值。只有值改变时才触发。空或参数数目不符的回调返回 `ERR_INVALID_PARAMETER`，重复登记返回 `ERR_ALREADY_EXISTS`。 |
| `reset(key: StringName) -> Error`、`is_dirty() -> bool`、`clear_dirty()` | 重置恢复默认值，每次成功重置都标脏。值有变化时通知回调。未声明键返回 `ERR_DOES_NOT_EXIST`。 |
| `snapshot() -> Dictionary`、`apply(saved: Dictionary) -> Array[StringName]` | 快照只含已声明键，数组和字典使用原生深复制，顶层 PackedArray 独立复制，Object 保持身份。应用快照时提交已声明且类型匹配的值，类型不符时保留原值。未知键以文本形式回报且不记漏读。 |
| `dispose()` | 清空设置、漏读计数、脏标记并断开回调。重复释放安全，释放后的旧实例拒绝变更。 |

Godot 4.5 的原生 `Object.set(StringName, Variant)` 固定返回 `void`。该引擎会在解析阶段拒绝返回 `Error` 的同名方法。因此调用方使用 `set_value()` 接收设置写入结果。这个签名取舍已用同版本引擎的最小脚本验证。

## 对象池

每个 `GmgfPoolService` 实例独立管理对象身份、容量和借还状态。空闲对象按后进先出复用。建议工厂返回新建的 `RefCounted` 对象，其引用由池和借用者共同持有。使用手动管理的 `Object` 时，由调用方负责对象生命周期，并在对象退出该池后释放。

| 公共接口 | 行为 |
|---|---|
| `configure(factory: Callable, capacity: int, warmup: int = 0) -> Error` | 工厂为无参 Callable，须返回有效且尚未进入本池的对象。容量须正，预热须在零到容量之间。预热全部成功才发布配置，失败返回 `ERR_CANT_CREATE` 并可重试。已配置实例拒绝覆盖配置并返回 `ERR_ALREADY_IN_USE`。 |
| `acquire() -> Object` | 先复用空闲对象，空闲耗尽时按需调用工厂。满容量、未配置或工厂未能产生新对象时返回 `null`。 |
| `release(obj: Object) -> Error` | 通过对象身份校验借出记录，并先调用重置回调再转为空闲。外来对象返回 `ERR_DOES_NOT_EXIST`，重复归还返回 `ERR_ALREADY_EXISTS`，空或已失效对象返回 `ERR_INVALID_PARAMETER`。 |
| `set_resetter(resetter: Callable) -> Error`、`reset_object(obj: Object) -> Error` | 注入可接收一个对象的同步清理回调。空 Callable 清除回调；未设回调时，重置有效对象返回 `OK`。工厂或重置回调执行期间，禁止重入借还及配置。 |
| `outstanding() -> int`、`stats() -> Dictionary` | 返回借出未归还数，以及 `idle`、`outstanding`、`created`、`reused`、`capacity`。`created` 等于空闲与借出之和，`reused` 统计从空闲区取出的次数。 |
| `dispose() -> GmgfDiagnostic` | 清空工厂、重置回调、对象引用和统计，旧实例停止服务。无未归还对象时返回 `null`。否则返回 `pool_outstanding`，消息中含 `outstanding=<数量>`。重复释放无额外诊断。 |

## 宿主装配与回收

- 在 Profile 使用 `GmgfSettingsModule.manifest()` 和 `GmgfPoolModule.manifest()`。清单 ID 分别为 `service.settings.module` 和 `service.pool.module`，服务名称分别为 `service.settings` 和 `service.pool`。
- 工厂给模块壳注入既有 `GmgfServiceModuleRegistry`。激活登记服务，由宿主统一发布。需要依赖的模块使用服务名称声明 `requires`。持有服务的调用方负责声明设置或配置对象池。
- 每个模块可用已有 Profile 开关独立禁用。停用时注销自身服务并释放当前实例。对象池有借出对象时，模块以 `ERR_BUSY` 向宿主报告，直接调用池的 `dispose()` 可取得带数量的诊断。
- 两个服务互无依赖。装配沿用既有 API 和依赖注入方式。设置快照是 Godot 运行时字典，可由调用方选择持久化方式。

## P8-02 交付记录

门禁通过，待项目负责人复核。环境为 Windows NT 10.0.26300.0 和 Godot `4.5.stable.official.876b29033`。开工前 `svc_state` 尚未注册，按预期退出 1。`svc_core` 和 `all` 基线均退出 0。

```text
SUMMARY suite=svc_state pass=0 fail=1 skip=0
SUMMARY suite=svc_core pass=126 fail=0 skip=0
SUMMARY suite=all pass=2027 fail=0 skip=0
```

交付门禁使用以下命令，四条均退出 0。全量套件输出的 P1 引擎探针和故障注入诊断与开工前一致。全量测试产生的临时基准归档已移出仓库，原有基准文件按原字节保留。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=svc_state
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

```text
SUMMARY suite=svc_state pass=135 fail=0 skip=0
SUMMARY suite=all pass=2162 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

| 检查 | 实测 |
|---|---|
| 默认值与类型拒绝 | 默认整数为 3。将 float 写入 int、int 写入 bool、int 写入 String，三次均返回 30。 |
| 未声明设置及快照 | 读取返回 `null`、漏读计数从 0 到 1，写入返回 33。快照排除注入的未声明内部字段。应用快照返回 `[&"future"]`，该实例漏读计数保持 0。 |
| 变更与重置 | 相同值连续写入两次只回调一次。改值后脏标记为 `true`，清除后为 `false`。重置取得 3 并标脏。冲突声明错误码为 32，前后两次读取均为 3。 |
| 预热与归还 | 预热时 `idle=3`、`created=3`。借三还三后 `reused=3`、`created=3`，重置回调累计 3 次。 |
| 容量与归还拒绝 | 满池再借返回 `null`，`created=4`、工厂调用 4 次。重复归还返回 32，`outstanding` 保持 0。外来对象归还返回 33。 |
| 最终统计与释放 | 五次循环借还后 `created=4`、`idle=4`、`outstanding=0`。故意保留两个借出对象时，释放诊断包含 `outstanding=2`。 |
| 引用和宿主边界 | 弱引用确认两个服务释放对象与回调捕获。宿主启动可解析两项服务，停用任一项和停止时均验证登记回收。D36 静态扫描覆盖两个服务和模块壳。 |

改动包括 `addons/gmgf/core/service/settings/` 和 `addons/gmgf/core/service/pool/` 下的两组服务脚本、模块壳及 UID，`tests/unit/svc_state/` 下的三份脚本及 UID，`tests/run.gd` 的套件注册和模块索引。没有新增依赖。此任务包的状态记录放在模块契约内，项目状态页位于任务包允许路径之外。验证覆盖锁定的 Windows 无头环境，其他平台未执行。包内未完成项及待决事项均为无，下一入口是项目负责人复核 P8-02。
