# 核心模块规格

## 责任与接口

Phase 1 核心是由宿主使用的库。下表描述行为边界，具体 GDScript 类型名由 P1-01 探针和对应实施任务落实。

| 入口或能力 | 输入与成功结果 | 失败与所有权 |
|---|---|---|
| 依赖图预检 | P1-02 的显式 Profile → `GmgfPlan`，提供完整稳定顺序 | 返回带 `code`、`message`、`subject` 的诊断，失败时顺序为空 |
| 宿主预检 | Profile、工厂绑定和模块配置 → `GmgfPlan` | 核对能力缺口、启用模块的工厂及配置字典形状，零构造 |
| 启动 | 预检后按计划同步装配 → `GmgfStartResult` | 全部激活并登记服务后一次性发布入口，失败逆序回滚，拒绝重复启动 |
| 工厂 | 当前模块配置与声明的服务引用 → 新模块实例 | 工厂负责交接前的资源，宿主接管返回的实例 |
| 实例生命周期 | 注入后调用 `initialize()`、`activate()`，回收使用 `deactivate()`、`dispose()` | 各阶段返回 `Error`。进入过初始化的实例都会停用，宿主接管的实例都会释放 |
| 停止 | 本轮入口、实例及服务登记 | 先撤销入口，再逆序停用和释放，最后清空登记。返回关停诊断，重复调用安全 |

诊断码应区分预检错误、构造失败、初始化失败、激活失败和非法生命周期调用。调用者按码判断，定位详情面向人员与测试。引擎异常保留在验证日志。装配图见[依赖管理](../01-architecture/DEPENDENCY_MANAGEMENT.md)。

## P1-02 依赖图预检

- `GmgfModule` 是可共享的 `Resource`。`id` 和 `version` 为 `String`，默认空字符串。ID 至少两段，各段以小写 ASCII 字母开头，后续可含小写字母、数字和下划线。`version` 保存版本文字。`provides` 和 `requires` 为 `PackedStringArray`，默认空。`enabled` 为 `bool`，默认 `true`。
- `GmgfProfile` 是一次预检的配置资源，包含显式的 `modules: Array[GmgfModule]`、模块 ID 到布尔值的 `overrides: Dictionary` 和显示名称 `name: String`。清单与覆盖默认空，名称默认空字符串。覆盖优先于清单默认值。每次预检单独读取启用集合，依赖的提供者必须在集合中。
- 静态入口 `GmgfDependency.plan(profile: GmgfProfile) -> GmgfPlan` 只使用 Profile 提交的声明。预检读取输入资源，临时索引仅在调用中使用，结果由调用方持有。
- `requires` 先按已声明的模块 ID 解析，再查已声明的服务名。服务必须有唯一的已启用提供者。同一消费者用不同名称引用同一提供者时共享一条图边。两种查找均未命中时，符合模块 ID 格式的名称报 `unknown_id`，其余名称报 `missing_dep`。
- `GmgfPlan` 包含 `ok: bool`、`ordered: Array[String]`、`errors: Array[GmgfDiagnostic]`。成功时提供者排在消费者之前，每个依赖层内按 ID 升序。失败时 `ordered` 为空。循环诊断给出一条实际回路。

`GmgfDiagnostic` 是 `RefCounted`，含稳定的 `code: StringName`、中文 `message: String` 和定位用的 `subject: String`。

| 诊断码 | 原因 | `subject` |
|---|---|---|
| `missing_dep` | 服务未声明，或模块依赖及服务提供者未启用 | 消费者 ID |
| `unknown_id` | 依赖或启用覆盖引用未知模块 ID | 依赖的消费者 ID，或覆盖中的未知 ID |
| `cycle` | 启用的依赖图成环，包括自环 | 回路起点 ID |
| `dup_id` | 显式清单中模块 ID 重复 | 重复的 ID |
| `dup_dep` | 同一消费者重复声明同一个依赖名称 | 消费者 ID |
| `ambiguous_service` | 必需服务有多个已启用的提供者 | 消费者 ID |
| `invalid_manifest` | 清单项为空或模块 ID 格式错误 | 有值时记录非法 ID |
| `invalid_profile` | Profile 为空或覆盖的键／值类型错误 | 有模块 ID 时记录该 ID |

## P1-03 生命周期与服务注入

- `GmgfModuleHost` 是主线程同步使用的 `RefCounted`。调用 `configure(profile, factories)` 绑定模块 ID 到工厂，工厂签名为 `func(ctx: GmgfModuleContext) -> GmgfModuleInstance`。空闲时可重新配置，运行或启停期间拒绝配置并返回 `ERR_BUSY`。`start()` 每次重新预检，停稳后可以用同一 Profile 和工厂再次启动。工厂每次返回新的实例。
- Profile 通过元数据键 `GmgfModuleHost.MODULE_CONFIGS`（`module_configs`）承载可选的 `{模块 ID: 当前模块配置字典}`。预检核对配置键与值的形状。启动时复制字典及嵌套容器，共享定义资源由调用方保持只读。缺省模块配置为空字典。Profile 和清单在同步装配期间按只读使用。
- `GmgfModuleContext` 包含 `services: Dictionary[StringName, Object]`、`config: Dictionary` 和 `diagnostics: Array[GmgfDiagnostic]`。服务字典只读，内容为 `requires` 按服务名解析到的引用。按模块 ID 解析的依赖建立激活顺序。工厂使用所需服务的具体类型。模块可在 `diagnostics` 附加当前模块失败的定位信息。
- `activate()` 成功后宿主读取 `services()` 并核对 `provides`。`GmgfServiceRegistry` 由宿主持有，使用 `register(name, instance)`、`has(name)`、`names()` 和 Godot 原生 `get(name)` 查询已登记服务。先用 `has(name)` 判断名称是否已登记。服务名称须唯一，实例须为有效对象。模块从 context 取得依赖服务。
- `GmgfStartResult.started` 保留本次实际通过 `activate()` 的模块 ID，回滚后仍可读取。成功时 `entry.get_service(name)` 提供给宿主调用方，失败时 `entry` 为空。停止后旧入口查询返回空，已交给调用方的服务由各模块在停用和释放时结束其业务行为。
- 回滚和停止均按实例取得顺序逆向执行。初始化或激活失败的实例先停用再释放。构造报脚本错误后若引擎仍返回实例，宿主接管并释放该实例。关停回调的错误会记录为诊断，随后继续清理其余阶段与实例。启动或停止进行中的重入返回状态诊断。

| 诊断码 | 原因 |
|---|---|
| `invalid_factory` | 启用模块缺少有效的单参数工厂 |
| `invalid_module_config` | 配置集合格式错误、配置的模块 ID 未声明，或模块配置值并非字典 |
| `host_busy` | 当前宿主状态拒绝启动或停止请求 |
| `factory_failed` | 工厂未交付新实例，或构造时报脚本错误 |
| `initialize_failed`、`activate_failed` | 对应阶段返回错误或发生脚本错误 |
| `service_registration_failed` | 服务返回值与声明不一致、对象无效、名称冲突或读取服务时报脚本错误 |
| `deactivate_failed`、`dispose_failed` | 对应关停阶段返回错误或发生脚本错误 |

## F022 能力声明与匹配

- `GmgfModule` 导出 `provided_capabilities`、`required_capabilities` 和 `optional_capabilities`，类型均为 `PackedStringArray`，旧清单默认读为空数组。能力 ID 是区分大小写的非空字符串，按完整 ID 匹配。空字符串无法提供能力，作为需求声明时会报告缺失。
- `GmgfDependency.plan()` 按 Profile 的启用覆盖计算本次启用集合。`GmgfCapability.check(enabled_modules, errors, warnings)` 检查该集合内的消费者和提供者，允许模块满足自身声明，也允许多个模块声明同一能力。该检查只读取声明，临时索引随预检结束释放。
- 同一消费者对同一缺口报告一次，必需声明优先。预检按消费者 ID 升序报告，各消费者的缺口按清单声明顺序报告。诊断 `subject` 为消费者 ID，`message` 包含缺失的能力 ID。
- `missing_required_capability` 进入 `GmgfPlan.errors` 和 `GmgfStartResult.errors`。宿主在调用任何工厂前拒绝启动，计划顺序为空，也没有发布入口。
- `missing_optional_capability` 进入 `GmgfPlan.warnings` 和 `GmgfStartResult.warnings`，两者皆为 `Array[GmgfDiagnostic]`。这些条目供宿主展示，已有的启动条件仍然适用。能力检查只判断可用性，启动顺序和服务注入由显式的 `requires`／`provides` 契约决定。

## P1-04 领域事件

`core.event_bus` 提供主线程同步通知。领域操作先用直接 API 完成状态写入，再调用总线发布事实。宿主装配时创建 `GmgfEventBus`，经已声明的服务把具体类型注入模块工厂。每个总线实例独立持有订阅、作用域开关、序号和 trace。订阅方保存 token，并在停用或释放时解除订阅。宿主结束该轮运行后释放所持总线引用。

| 公共接口 | 行为 |
|---|---|
| `GmgfEvent` | 含 `name: StringName`、`payload: Dictionary`、`sequence: int`。本次广播共享事件和原始字典，调用双方应按只读约定使用已发布数据。 |
| `subscribe(name, handler, scope = &"") -> int` | 回调同步接收一个 `GmgfEvent`，可无返回值或返回整数错误码。按事件名匹配，按订阅先后调用。同一回调可持有多个独立 token。 |
| `unsubscribe(token) -> bool` | 移除一项订阅，重复移除或未知 token 返回 `false`。 |
| `set_scope_enabled(scope, enabled) -> void` | 初始启用，含缺省的空作用域。禁用只暂停该作用域的通知，启用恢复原订阅。 |
| `publish(name, payload = {}) -> Error` | 接受时分配从 1 开始的实例内序号，无监听者时也分配。回调全部处理完后返回 `OK`。同一总线在广播期间拒绝重入，返回 `ERR_BUSY` 并记诊断。 |
| `trace_lines(limit = 32) -> Array[String]` | 返回最近记录的副本，最早的在前。发布与诊断共用容量为 32 的内存环形缓冲。非正 limit 返回空数组。 |
| `subscribe_from(publisher_id, name, handler, scope = &"") -> int` | 按主题及发布者 ID 匹配。ID 为 `0` 时匹配该主题的全部发布者。关闭后的订阅返回 `0`。 |
| `publish_from(publisher_id, name, payload = {}) -> Error` | 提供发布者 ID，沿用同一序列与派发规则。`publish` 使用 ID `0`。关闭后的发布返回 `ERR_UNAVAILABLE`。 |
| `is_disposed() -> bool`、`dispose() -> Error` | 查询已关闭状态，或由所有者关闭、清除订阅、作用域与 trace。关闭可重复，广播中关闭返回 `ERR_BUSY`。 |

广播中的新增订阅从下次发布起生效。尚未执行的订阅以调用前的移除及作用域状态为准。重入诊断包含当前序号和被拒绝的事件名，且被拒绝的请求不消耗序号。遇到脚本运行错误、无效回调或非零错误码时，trace 记录事件名、序号、token 和原因，后续订阅者仍会收到该事实。回调应保持同步。

`GmgfEvents` 集中定义 `MODULE_READY`（`core.module_ready`）和 `MODULE_STOPPED`（`core.module_stopped`）。宿主自定义事件（如 `demo.action_completed`）由宿主侧 `DemoEvents` 声明，不进 addon。模块由事实所有者显式接线，详细验证见 [P1-04 验收报告](../modules/P1-04-REPORT.md)。

## P1-05 计分 Demo

- `demo.score` 与 `demo.action` 是 Demo 宿主模块。两个模块由 `GmgfModuleHost` 按 Profile 装配并分别登记同名服务。清单中的 `requires = ["demo.score"]` 约束激活顺序。同名依赖按模块 ID 解析，Demo 装配根在两个工厂之间传递本轮的类型化计分引用，并将场景持有的完成通知总线注入动作工厂。
- `demo.score` 拥有本轮初始为 0 的整数计分。`value() -> int` 查询当前分数。`add(delta: int) -> int` 返回请求后的分数，未激活、分值越界或加分后超过 100 时保留原值。计分实例在宿主停用后停止接受写入。
- `demo.action` 从只读动作定义取得稳定 ID 与默认分值 3。Profile 的 `module_configs["demo.action"]["score_per_action"]` 可覆盖分值，超出 1～100 或类型错误时启动失败并附诊断。
- `perform() -> GmgfActionResult` 返回 `ok: bool`、`new_score: int` 和 `message: String`。计分拒绝时保留待完成状态。成功时先写入分数并提交完成状态，再同步发布 `GmgfEvents.ACTION_COMPLETED`。事件包含 `definition_id` 与 `new_score`。同实例重复及完成通知中的重入请求返回失败。停用时动作入口拒绝请求，释放时清理所持依赖。
- 场景从宿主入口调用动作，成功后按结果刷新标签。`show_completion` 默认为 `true`，从 `module_configs["demo.action"]["show_completion"]` 读取布尔覆盖。启动时启用才建立完成提示订阅，退树时解除订阅并停止宿主。只启用计分时可查询分数，场景的 `perform_action()` 返回动作不可用。
- `GmgfFeatureConfig` 复制启动期的配置字典，`get_flag(name, default_value)` 按运行期覆盖、Profile 布尔值和调用方默认值的顺序查询。`set_override(name, value)` 更新本实例的查询结果，`source_of(name)` 返回 `&"runtime"`、`&"profile"` 或 `&"default"`。Demo 在装配时读取开关并建立连接。

共享清单、动作定义及实例隔离的验证见 [P1-05 验收报告](../modules/P1-05-REPORT.md)。

## P2-01 结果类型与声明式 Schema

`GmgfResult` 和 `GmgfSchema` 是同步使用的 `RefCounted`。调用方直接创建 Schema，持有其声明及校验结果。Schema 可复用，由调用方在校验前配置。两者随引用释放，依赖 Godot 的 Variant 容器类型与现有 `GmgfDiagnostic`。

| 公共接口 | 行为 |
|---|---|
| `GmgfResult.success(value: Variant) -> GmgfResult` | `ok` 为 `true`，`code` 为 `&"ok"`，`value` 是传入值，`message` 与 `errors` 为空。 |
| `GmgfResult.failure(code: StringName, message: String, errors: Array[GmgfDiagnostic] = []) -> GmgfResult` | `ok` 为 `false`，`value` 为 `null`，使用传入的码、说明和诊断。结果拥有独立的诊断数组，数组里的诊断保留原引用。 |
| `GmgfSchema.field(name: String, type: int, required: bool = false, options: Dictionary = {}) -> GmgfSchema` | 使用 Godot 的 `TYPE_*` 声明字段，复制规则的容器并返回当前 Schema。同名规则可替换。 |
| `GmgfSchema.validate(value: Variant, path: String = "") -> GmgfResult` | 成功时返回包含规整值和默认值的新字典。复制字典和数组，资源等对象值保留引用。失败时收集可定位的诊断，结果的 `code` 和 `message` 取首条诊断。 |

| 字段选项 | 含义 |
|---|---|
| `min`、`max` | 数值边界，含端点。诊断给出实际值及违反的边界。 |
| `enum` | 可接受值的 `Array`。使用规范化后的值执行 `Array.has` 检查。 |
| `element_schema` | 子 `GmgfSchema`。用于校验字典字段本身，或按索引校验数组中的每个字典元素。 |
| `default` | 缺失的可选字段取默认值，并执行与显式值相同的校验。必填字段要求输入显式提供。 |
| `allow_unknown` | 缺省为 `false`。根 Schema 中任一字段的此选项为 `true` 时，保留该次 `validate()` 的顶层未知字段和值。有字段声明的子 Schema 始终拒绝未知字段。空 Schema 接受任意字典。 |

`TYPE_FLOAT` 将 `int` 提升为 `float`。`TYPE_INT` 将可用有符号 64 位整数表示的整数值浮点数规整为 `int`，小数和文本数字返回类型错误。键路径用点号连接普通名称，数组下标从零开始，含点或其他特殊字符的键用方括号和字符串字面量表示。`path` 为空且输入整体需要报告时，诊断 `subject` 为 `$`。诊断按字段声明顺序遍历，数组按索引遍历，同层未知字段在声明字段之后按输入顺序报告。

稳定结果码由 `GmgfResult` 提供，包括 `ok`、`missing_field`、`type_mismatch`、`out_of_range`、`not_in_enum`、`unknown_field`、`not_a_dictionary`。Schema 诊断通过 `GmgfDiagnostic.subject` 传递字段路径。见 [P2-01 门禁报告](../modules/P2-01-REPORT.md)。

## P2-02 定义加载与索引

调用方在主线程同步使用 `GmgfDataLoader` 和 `GmgfDataRegistry`。加载器依赖 Godot 的 `FileAccess`、`JSON` 和 `ResourceLoader`，索引可选注入调用方声明的 `GmgfSchema`。两者使用现有的 `GmgfResult` 和 `GmgfDiagnostic` 交付结果。调用方以只读方式使用加载器和索引共享的定义，运行时实例拥有独立状态。

| 公共接口 | 行为 |
|---|---|
| `load_json(path: String) -> GmgfResult` | 交付 Godot 原生解析得到的 Variant，含合法的 `null` 根值。文件打不开时返回 `file_open_failed`，语法失败时返回 `json_parse_failed`。语法诊断包含路径、原始错误文本和源文本位置。行列从 1 起算，列按 Unicode 码点计。 |
| `load_resource(path: String) -> GmgfResult` | 同步读入 `.tres` 或 `.res`，交付原始 Resource。格式、路径和加载失败分别返回 `unsupported_resource_format`、`resource_not_found` 和 `resource_load_failed`。 |
| `parse_count(path: String) -> int`、`clear_cache(path: String = "") -> void` | 加载器按路径字符串共享进程级缓存。首次交给解析器时计数，缓存命中及文件打不开时计数不变。解析过的失败也会缓存。清除指定路径或整个缓存后可再次解析，计数保留。 |
| `register(id: String, definition: Variant, schema: GmgfSchema = null) -> GmgfResult` | 接受非空 ID。带 Schema 时先校验，成功后保留定义原样并返回原值。重复 ID 返回 `duplicate_id` 并保留已登记值。Schema 校验失败返回 `schema_invalid` 并附字段诊断。 |
| `register_many(items: Dictionary, schema: GmgfSchema = null, allow_partial: bool = false) -> GmgfResult` | 键接受非空 String 或 StringName。按输入顺序收集诊断，默认整批通过才写入索引。部分模式写入全部合法项。有拒绝时 `ok` 为 `false`，结果码取首个拒绝项的码，`errors` 包含所有拒绝诊断。全部成功时 `value` 为按输入顺序排列的已登记 ID。 |
| `get(id)`、`has(id: String) -> bool`、`ids() -> PackedStringArray`、`count() -> int`、`clear() -> void` | 索引按实例持有。普通未登记 ID 查询返回 `null`，`has` 可区分已登记的 `null`。ID 列表是升序快照，`clear` 释放索引持有的定义引用。 |

加载失败的 `subject` 为文件路径。注册失败的 `subject` 为 ID 或以 ID 为前缀的字段路径。Schema 的规整结果由校验过程使用，索引保存输入定义本身。Godot 4.5 将 `get` 固定为原生 `Object.get(StringName)`，调用方可直接传入 String。注册表经 `_get` 接入原生查询，名称与 Godot 对象属性冲突时以 `has` 判断登记状态。见 [P2-02 门禁报告](../modules/P2-02-REPORT.md)。

## P2-03 存档与迁移协调

宿主持有 `GmgfSaveManager`（`RefCounted`），在主线程同步调用并决定保存时机。模块登记随实例释放。宿主向管理器提交模块导出的快照，再把加载结果交回模块导入。管理器复用 Godot 的文件、JSON、哈希及脚本日志 API，并用 `GmgfResult` 和 `GmgfDiagnostic` 交付结果。宿主对同一存档目录安排一个写入者。

| 公共接口 | 行为 |
|---|---|
| `configure(root: String = "user://saves") -> void` | 设置目录，首次写入时创建。保留模块登记。 |
| `register_module(module_id: String, schema_version: int, migrate: Callable = Callable()) -> void` | 登记非负 schema 版本和可选迁移回调。重复登记替换当前实例的声明。需要保留已关闭模块时，在宿主的新管理器中省略该模块的登记。 |
| `save(slot: String, modules: Dictionary) -> GmgfResult` | 输入为模块 ID 到导出数据字典的映射。使用登记版本，首次写入未登记模块时使用版本 0。已有未知模块的完整信封和版本随档保留。注册该模块后才可更新其快照。 |
| `load(slot: String) -> GmgfResult` | 成功值的 `modules` 和 `unknown` 都是模块 ID 到数据字典的映射，`diagnostics` 是 `Array[GmgfDiagnostic]`。主档读取或完整性校验失败时读取备份，并记录 `backup_used`。未知模块记录 `unknown_module`。加载失败或回退备份时，磁盘文件保持原样。 |
| `verify(slot: String) -> GmgfResult` | 读取主档并重算校验和，检查信封与模块结构。校验和不符返回 `checksum_mismatch`。 |
| `backup(slot: String) -> GmgfResult` | 通过临时文件和回读校验，把当前有效主档原字节发布为备份。主档保持原位。 |
| `list_slots() -> PackedStringArray` | 返回存在主档或备份的槽位名，去重并升序排列。 |

槽位名使用 `[A-Za-z0-9_-]{1,32}`。文件为 UTF-8 JSON，顶层字段为 `checksum`、`game_version`、`modules`、`profile_id`、`save_version`。格式版本为 `1`，`game_version` 读取项目的 `application/config/version`（缺省 `0.0.0`），`profile_id` 沿用已有快照（新槽位缺省 `default`）。每个模块信封包含 `schema_version` 和 `data`。首字段 `checksum` 是移除自身字段及其逗号后所得 UTF-8 正文的 SHA-256 十六进制值。

快照使用字符串键、字符串、布尔值、可无损回读的有限数字、空值、字典及数组。模块把 Resource 和节点等运行时对象导出为字段值或稳定 ID。数据中的 `instance_id` 要求为字符串。不合法的输入收集字段路径，JSON 语法错误报告文件与行号。主档和备份读取会检测外部字节变化。同进程的管理器复用同一路径最新一份内容的解析结果，调用方取得独立的数据副本。

覆盖保存先写 `<slot>.tmp` 并回读校验，再把有效的 `<slot>.json` 重命名为 `<slot>.bak.json`，最后将临时文件重命名为主档。提交失败时尝试把旧档移回主档，恢复操作也失败时旧档仍可从备份读取。主档已坏而备份有效时，提交直接替换坏主档并保留有效备份。两份文件均不可读时拒绝覆盖。

旧模块快照通过 `migrate(from_version: int, data: Dictionary) -> Dictionary` 一次升级至当前登记版本。回调接收副本。缺失回调、脚本报错、无效返回或遇到更高的模块版本时，`load` 返回带槽位和模块 ID 的失败结果。成功迁移记录 `module_migrated`，需要持久化时由宿主显式调用 `save`。见 [P2-03 门禁报告](../modules/P2-03-REPORT.md)。

## P2-04 数据驱动计分与存档

Demo 装配根先启动两模块，再用 `GmgfDataLoader` 读取 `actions.json`，用宿主 Schema 校验每条定义，最后经 `GmgfDataRegistry.register_many` 发布整批。必填字段为 `id`、`power`、`label`，`cooldown` 可缺省。校验失败时撤销入口、停止宿主并在诊断 Label 显示字段位置。

`demo.action` 注入本轮的计分服务、通知通道、定义索引和 `definition_id`。执行时查询定义的 `power`，计分提交后发送原完成事件。按钮文案来自定义的 `label`。Phase 1 的 `score_per_action` 显式覆盖作用于本轮索引中的独立定义副本，JSON 解析缓存保持原值。完成提示开关及重复请求语义沿用 P1-05。

`demo.score` 拥有计分状态，`snapshot()` 导出 `{"score": int}`，`restore(data, slot)` 只接受 0～100 的整数分数。装配根登记模块版本 1，在 UI 绑定前读取快照，退出时将快照交给本轮 `GmgfSaveManager`。作为主场景时使用 `demo` 槽位，嵌入宿主可用 `save_slot` 指定槽位，空槽使用实例内计分。无档从 0 开始，备份恢复会显示提示并在退出时重存。无法还原的档案保留原文件，界面展示诊断。未知模块由存档管理器保留。 [P2-04 门禁证据](../evidence/PHASE2.md)

## P3-01 普通状态机

`GmgfStateMachine` 可通过状态挂接子机。下文描述纯普通状态机，层级行为见 [P4-01](#p4-01-层级状态机)。

`GmgfStateMachine` 是独立的 `RefCounted` 对象。调用方创建实例、登记状态和转换，并显式调用启动、帧更新和停止。状态登记、转换表、请求队列及运行状态均由各机器实例持有。唯一的框架依赖是 `GmgfResult` 和 `GmgfDiagnostic`。创建并启动实例即可启用，无全局配置或场景树依赖。

`GmgfState` 提供 `enter(context)`、`resume(context)`、`exit()`、`update(delta)`、`physics_update(delta)` 和 `can_enter(context)`。默认 `can_enter` 返回 `true`，默认 `resume` 调用 `enter(context)`，其余回调为空。状态负责在 `exit()` 释放本轮取得的资源。`transition_requested(target_state)` 信号未桥接，外部通过 `request`。异步进入和 token 见 [P3-02](#p3-02-异步失效与运行期生命周期)，恢复见 [P5-01](#p5-01-栈式状态机)。

`GmgfTransition.create(from_state, to_state, trigger, guard, priority)` 创建定义。守卫缺省为空，有守卫时接收实际上下文并返回 `bool`。优先级缺省为 0，数值越大越优先。`materialize(actual_context)` 生成包含 `from`、`to`、`trigger`、`guard`、`priority`、`context` 的字典。请求上下文为 `null` 时回退到定义的 `context`，缺省也为 `null`。守卫、目标的 `can_enter` 和 `enter` 使用同一个实际值。

| 公共接口 | 行为 |
|---|---|
| `add_state(id, state) -> GmgfResult` | 登记非空 ID 及状态实例，重复 ID 保留原登记。 |
| `add_transition(t, allow_self = false) -> GmgfResult` | 校验来源及目标。按来源、触发器和优先级判重。复制定义字段，自转换需要显式启用。 |
| `start(initial, context = null) -> GmgfResult` | 调用初始状态的 `can_enter` 和 `enter`。成功后提交当前状态。 |
| `request(trigger, context = null) -> GmgfResult` | 只入队。最多保留 8 个待处理请求。运行中和执行启动回调时可入队。 |
| `flush() -> GmgfResult` | 消化调用开始时的请求。`value` 始终为本批已提交的六字段记录数组。批次有失败时，`code` 为首个失败码，`errors` 包含各失败的定位诊断。空队列返回成功和空数组。 |
| `tick(delta) -> void` | 运行时先消化队列，再更新当时的当前状态。隐式消化及更新的诊断写入引擎日志。 |
| `physics_tick(delta) -> void` | 将物理更新转发给当前状态，队列仍由 `flush` 或 `tick` 消化。 |
| `current() -> StringName`、`is_running() -> bool` | 只读查询最后提交的当前状态及运行标志。停止时当前状态 ID 为空。 |
| `history() -> Array` | 按提交顺序返回最近 32 条成功转换。返回的是记录字典副本，其中上下文沿用原值或引用。 |
| `stop() -> GmgfResult` | 成功退出后清除当前状态和队列，保留状态、转换登记及历史，可用同一实例重启。重复停止成功。 |

每次取出请求前，按当时的当前状态重新匹配。在可匹配的转换中优先处理最高优先级，同级按到达顺序。没有任何可匹配项时，按到达顺序取出请求并诊断。选中转换后依次调用守卫、目标 `can_enter`、来源 `exit` 和目标 `enter`。守卫或目标拒绝时，本次请求结束。成功的回调中新入队的请求留待下次消化，失败回调链产生的请求被丢弃。回调执行期间禁止重入启动、停止、登记或消化。

稳定诊断码为 `no_state`、`duplicate_state`、`unknown_state`、`unknown_transition_state`、`self_transition_forbidden`、`duplicate_transition`、`not_running`、`no_matching_transition`、`guard_rejected`、`queue_full`、`state_error`。失败请求保持原有的已提交状态及历史，本批其他请求继续处理。目标进入报错时，尝试调用目标 `exit` 清理，并以原上下文重新进入来源。初始进入报错也尝试调用 `exit` 清理。回调造成的外部副作用由调用方管理，回调错误同时保留在引擎日志。验证见 [P3-01 门禁报告](../modules/P3-01-REPORT.md)。

## P3-02 异步失效与运行期生命周期

| 公共接口 | 行为 |
|---|---|
| `issue_token() -> int` | 从进程内的共享递增序列签发跨机器唯一的正整数。显式调用只取得唯一值，活动 token 由所属机器的生命周期提交。停止和重启沿用序列。 |
| `active_token() -> int` | 读取当前进入的 token。`enter()` 执行期间可捕获待提交值。其余时间在没有活动进入时返回 `0`。 |
| `is_token_valid(token: int) -> bool` | 仅接受本机器当前已提交且尚未退出的非零 token。 |

状态机在调用 `enter()` 前分配候选 token。状态可在第一次 `await` 前调用所属机器的 `active_token()`，把候选值保存到本次调用的局部变量。`enter()` 的同步部分成功返回或挂起时，状态机提交此 token。每次 `await` 恢复后，状态应以原机器和原 token 调用 `is_token_valid()`，校验通过才可写入数据。校验约束写入，已挂起的回调仍可恢复。释放等待与资源由状态负责。进入错误或清理期间，候选 token 失效。自转换、恢复时重新进入来源，以及同实例重启均签发新 token。

机器在调用 `exit()` 前撤销当前 token。按照 Phase 3 契约，来源退出报错时 `flush()` 返回 `state_error` 并保留当前状态，其他待处理请求仍可执行。失败的 `stop()` 同样返回 `state_error` 并保留当前状态及原队列。两种情况下 `active_token()` 均为 `0`，之后一次成功的进入会发布新 token。正常停止清空当前状态和待处理请求，重复停止成功。守卫返回 `false` 时报告 `guard_rejected`。守卫抛错时报告 `state_error`，本次转换按拒绝处理，活动 token 保持有效。

由调用方每普通帧驱动一次 `tick(delta)`，每物理帧驱动一次 `physics_tick(delta)`。`tick()` 先消化本批请求，再调用当前状态的一次 `update(delta)`。`physics_tick()` 只调用当前状态的一次 `physics_update(delta)`。更新回调的同步执行抛错时，机器记录含状态 ID 和回调名的 `state_error`，丢弃错误回调产生的请求，并允许下一轮继续。挂起后恢复的脚本由引擎执行，其错误由状态自身处理并保留在引擎日志。停机时两种驱动均直接返回。验证见 [P3-02 门禁报告](../modules/P3-02-REPORT.md)。

## P3-03 演示流程与存档

`demo.phase` 由宿主装配并持有每轮独立的 `GmgfStateMachine`。打开 `examples/minimal_demo/phase_demo.tscn`，其 Profile 装配 `demo.score`、`demo.action`、`demo.phase`。流程清单硬依赖 `demo.score`。装配根另外注入本轮动作定义 registry、所选动作 ID 和 `SceneTree`；按钮显式调用流程服务。`phase_profile.tres` 可用 `demo.phase=false` 关闭，关闭时动作按钮使用原计分入口。默认项目主场景使用双模块 Profile。

| 宿主流程 API | 行为 |
|---|---|
| `start(initial) -> GmgfResult` | 装配根完成数据加载和读档后调用。状态机直接进入指定状态，重复启动由状态机拒绝，已释放实例返回 `not_running`。 |
| `begin()`、`finish() -> GmgfResult` | 请求入队后显式 `flush()`。开始需要 registry 中存在所选动作，完成需要所选定义的 `power >= 3`。守卫拒绝报告 `guard_rejected`，返回当前转换批次的诊断。 |
| `current() -> StringName`、`enter_trace() -> PackedStringArray` | 查询已提交状态 ID 及实际进入顺序。进入顺序返回副本。 |
| `snapshot() -> Dictionary`、`read_state(data, slot) -> GmgfResult` | 导出字符串 ID，回读时校验类型和已登记 ID。无效数据报告 `invalid_phase_state`，位置为槽位及 `modules["demo.phase"].data.state`。 |

动作按钮从 `idle` 触发 `acting`，进入时查询该定义的分值并捕获 token。等待两次 `process_frame` 后，先验证 token，再通过 `demo.score.add()` 写入。有效提交通过 `score_awarded` 通知标签更新。越过计分上限时分数保留原值。提前完成或停机撤销 token，恢复后的回调通过 `award_blocked` 报告拦截。宿主停机先停止机器，再释放注入依赖。

流程场景默认使用 `phase_demo` 槽。退树时保存 `modules["demo.phase"].data.state` 和信封中的 `schema_version=1`。快照的数据字典只含 `state`，可取 `idle`、`acting` 或 `finished`。回读通过无动作上下文的 `start()` 调用对应 `enter` 一次，因此 `acting` 还原后可以按 registry 规则完成，挂起计分不会恢复。只有计分的旧档从 `idle` 开始；无效状态档显示诊断、从初始状态启动并保留原文件；关闭流程时 SaveManager 将该快照作为未知模块保留。 [Phase 3 门禁证据](../evidence/PHASE3.md)

## P4-01 层级状态机

父状态持有普通 `GmgfStateMachine` 实例作为子机。调用方登记各层状态与转换后启动根机，根机驱动活动分支。每层沿用本机的转换表、最多 8 条的待处理队列及独立的进入 token。父状态 `enter` 后向子机传入同一上下文。退出从最深层开始，各层在退出前撤销本层 token。根机的 `tick` 先消化队列，再与 `physics_tick` 一样从外到内调用各活动状态相应的更新回调。

| 公共接口 | 行为 |
|---|---|
| `GmgfState.child_machine() -> GmgfStateMachine` | 返回已配置的子机，默认 `null`。 |
| `GmgfState.set_child_machine(machine, initial_child) -> GmgfResult` | 为未进入的状态挂接唯一子机，拒绝重复挂接、共享已挂接子机和环。父状态进入前检查初始子状态。 |
| `GmgfStateMachine.active_path() -> StringName` | 返回最深活动状态的完整点路径，如 `p.c.g`。单层活动路径为本层 ID，停机时为空。 `current()` 始终返回本机活动 ID。 |
| `request(trigger, context)` | 只向接收机入队。消化时从最深活动机开始匹配，逐层向上直到根机。各层用本层活动 ID 匹配 `from`。找到转换后，守卫拒绝或报错会结束请求，两层或多层均无匹配时返回 `no_matching_transition`。 |
| `flush()` | 对活动子机调用时由根机消化整条活动分支。子机队列先于父机队列，同队列逐次重算匹配，按匹配深度、优先级和到达顺序处理。回调中新加入的请求归入下一轮，已退出子机的待处理请求随退出清除。 |
| `history()` | 返回本机及其子树最近 32 条成功转换记录的副本，按提交顺序排列。层级记录含 `path`、`from`、`to`、`trigger`、`guard`、`priority`、`context`。 |

`path` 是发生转换的层级上目标状态的点路径。子机从 `c` 到 `d` 记录 `p.d`，根机从 `p` 切到 `z` 记录 `z`。进入目标后如果继续启动子机，`active_path()` 可比本次转换记录更深。独立运行的普通状态机的 `flush()` 和 `history()` 沿用 Phase 3 的六字段形状，转换定义的 `materialize()` 也沿用六字段。

| 诊断码 | 行为 |
|---|---|
| `unknown_child` | 初始子状态 ID 为空或未登记时，在进入父状态前拒绝。启动保持停机，转换保留来源分支。 |
| `child_already_running` | 拒绝重复挂接或挂接已使用的子机。有效的原配置继续生效。 |
| `parent_unavailable` | 父状态未启动子机时，拒绝子机请求或消化。已挂接子机由父状态负责启动和停止。 |
| `state_error` | 回调脚本错误保留诊断。守卫错误拒绝转换。子机进入错误时清理失败子状态，成功进入的父状态继续运行，返回结果为成功并附带子机诊断。父层退出或目标进入失败时，尝试恢复来源的原活动子路径、上下文及待处理队列，恢复进入签发新 token。 |

Windows 无头门禁覆盖两层和三层生命周期、跨层队列顺序、点路径记录及真实脚本错误。 [P4-01 门禁报告](../modules/P4-01-REPORT.md)

## P4-02 并行状态域

`GmgfParallelMachine` 是由调用方持有的 `RefCounted`。在主线程登记并驱动各域，登记即启用域，启动后参与帧更新。每域使用一台独立的 `GmgfStateMachine` 根机，可为普通机或层级机。各域及其活动子机各自持有队列、状态、活动 token 和历史。依赖仅为现有状态机、`GmgfResult` 和 `GmgfDiagnostic`。

| 公共接口 | 行为 |
|---|---|
| `add_domain(domain: StringName, machine: GmgfStateMachine) -> GmgfResult` | 登记非空且唯一的域名。重复名返回 `duplicate_domain` 并保留原登记。空名返回 `unknown_domain`。空机器、已挂接的子机、已登记到并行实例或正在执行回调的机器返回 `domain_failed`。 |
| `domain(domain: StringName) -> GmgfStateMachine`、`domains() -> PackedStringArray` | 分别返回域的原机器引用以及按登记顺序排列的域名副本。未知域查询返回 `null`。 |
| `start(initial: Dictionary) -> GmgfResult` | 每个已登记域需要一个非空初始状态 ID，键和值接受 `String` 和 `StringName`。先收集映射中的未知域、缺项和无效类型或空 ID，映射有效后按登记顺序尝试启动全部域。各域保留各自启动结果，成功启动的域可以继续运行。 |
| `request(domain: StringName, trigger: StringName, context: Variant = null) -> GmgfResult` | 仅向指定域入队。未知域返回 `unknown_domain`。`queue_full`、`not_running` 等入队拒绝直接作为本次请求结果返回。 |
| `tick(delta: float, physics: bool = false) -> GmgfResult` | 按登记顺序驱动各域一次，收集本轮全部域的诊断。普通帧先处理该域当批请求再更新；物理帧调用物理更新，待处理请求留给普通帧或显式 `flush()`。已停域的更新次数为零。 |
| `stop() -> GmgfResult` | 按登记顺序尝试停止全部域。失败退出沿用状态机的恢复语义，失败域保留来源及原队列，其余域照常停止。调用方可单独重试失败域的停机。 |
| `active_paths() -> Dictionary` | 返回域名到域内最深活动点路径的字典。未启动或已停域保留键，值为 `&""`。 |
| `GmgfStateMachine.last_errors() -> Array[GmgfDiagnostic]` | 返回最近一次根机 `tick()` 或 `physics_tick()` 的原生诊断数组副本，包含活动子机的诊断。普通帧收集转换和更新诊断，物理帧收集物理更新诊断。每次根机驱动重置数组，包括已停时的空帧。 |

并行启动、推进或停机收集到域内诊断时，结果使用 `domain_failed`。每条错误以 `domain_failed` 标记，`subject` 前缀为域名，`message` 保留原诊断码及说明。回调执行期间，向并行实例重入启动、推进、停机或登记会立即返回 `domain_failed`。回调仍可显式发出请求，入队时机沿用所属机器的规则。

调用方通过并行实例驱动帧更新，可用 `domain(name).stop()` 停止单域。释放并行实例前显式调用 `stop()`，让各状态执行清理。登记后物化的转换含域内 `path` 和原六个转换字段，已有历史保持原形状。 [P4-02 门禁报告](../modules/P4-02-REPORT.md)

## P4-03 战斗层级、并行与存档

`examples/minimal_demo/battle_demo.tscn` 使用 `battle_profile.tres` 装配 `demo.score`、`demo.action`、`demo.phase` 和 `demo.battle`。清单要求 `demo.phase` 提供并行配对域。战斗模块本身由装配根显式注入本轮动作定义索引，持有本轮战斗根机。默认计分场景和 Phase 3 流程场景沿用原有配置。战斗配置可设置 `demo.battle=false`，此时原流程单独启动，旧战斗快照由 SaveManager 作为未知模块保留。

| 宿主 API | 行为 |
|---|---|
| `DemoBattle.register_domain(parallel, domain, initial_path) -> GmgfResult` | 校验最深路径，配置各父状态的初始子状态，再登记战斗根机。启动与更新由装配根持有的并行实例驱动。 |
| `DemoBattle.lifecycle_trace() -> Array[String]` | 返回本轮实际进入和退出调用的顺序副本。 |
| `DemoBattle.snapshot()`、`read_state(data, slot)` | 导出运行中最深状态路径，回读时校验字符串类型和完整路径。无效值返回 `invalid_battle_state`，定位到槽位及 `modules["demo.battle"].data.state`。 |
| `DemoPhase.register_domain(parallel, domain)`、`tick_count()` | 将原普通状态机登记到并行实例，查询普通更新回调的实际执行次数。 |

战斗宿主通过 `parallel.request(&"battle", &"begin", action_id)` 入队，`action_id` 为定义 ID 字符串。守卫查询 P2 索引，已登记定义的 `power >= 3` 时从 `prepare` 进入 `active`。`active` 的 `resolve` 目标为 `battle.round.resolve`，父层 `round` 的同名转换和 `abort` 的目标为 `battle.ended`。场景每普通帧按 `battle`、`phase` 的登记顺序推进。推进失败时场景显示带域名的诊断。退树时先保存快照，再停止并行实例和模块，释放战斗根机及注入的定义索引。

战斗场景默认槽位为 `battle_demo`。存档 `modules["demo.battle"]` 使用 `schema_version=1`，`data` 只含 `state` 字符串。有效路径为 `battle.round.prepare`、`battle.round.active`、`battle.round.resolve` 和 `battle.ended`。没有战斗快照的旧档从 `battle.round.prepare` 开始，原流程及分数按各自协议还原。读档按已校验的路径配置初始分支，根机 `start()` 逐层调用 `enter`，转换历史从空开始。无效路径使本档快照整体回退到默认值，场景显示诊断并保留档案原文。 [Phase 4 门禁证据](../evidence/PHASE4.md)

## P5-01 栈式状态机

`GmgfStackMachine` 由调用方创建并在主线程驱动，持有一台普通状态机和挂起层。状态与转换登记、触发器匹配、回调诊断及 token 复用普通机。调用 `start()` 启用单个实例，使用 `stop()` 完成清理。实例只依赖现有 FSM 和结果类型，无需全局配置、场景树或新模块清单。

| 公共接口 | 行为 |
|---|---|
| `add_state(id, state)`、`add_transition(t, allow_self = false)` | 按普通机规则登记，返回 `GmgfResult`。 |
| `start(initial, context = null) -> GmgfResult` | 进入底层，成功后深度为 1。 |
| `push(state_id, context = null) -> GmgfResult` | 检查目标后，退出栈顶并进入目标。成功后挂起原层并提交新栈顶。弹栈回调里的调用返回入队结果。 |
| `pop(context = null) -> GmgfResult` | 退出栈顶，将本次上下文传给下一层的 `resume`，然后提交该层为栈顶。默认 `resume` 调用 `enter`。 |
| `top() -> StringName`、`depth() -> int`、`snapshot() -> Array[StringName]` | 查询已提交的栈顶、层数和底→顶的 ID 副本。空栈顶为空 ID。 |
| `request(trigger, context = null) -> GmgfResult` | 向当前活动层入队。转换只匹配当前层及该层活动子机。无匹配时在消化结果中返回 `no_matching_transition`。 |
| `flush() -> GmgfResult`、`tick(delta) -> void` | 先按入队顺序处理待压栈项，再消化活动层的转换请求。`flush` 返回本批提交记录和诊断，延迟压栈记录排在普通转换记录之前。`tick` 在消化后更新当前状态，并将本轮诊断写入引擎日志。 |
| `active_token() -> int`、`is_token_valid(token) -> bool` | 在进入或恢复回调中可读取候选 token。退出前撤销当前 token，每次成功恢复提交新 token。 |
| `stop() -> GmgfResult` | 从栈顶到底逐层调用一次 `exit` 并清除队列，保留登记供重启。挂起层在压栈时已退出一次，停机时会再收到最终退出，状态应允许重复清理。 |

每次成功压栈和弹栈都产生物化记录。记录中的 `state` 为操作后栈顶 ID，`context` 为调用传入的值，`depth` 为提交后的层数。直接调用在 `GmgfResult.value` 返回字典，排队调用的字典随下次 `flush` 批次返回。回调内查询可见最后一次提交的快照。

挂起层保留普通转换的待处理请求，恢复为栈顶后才继续消化。配置了子机的状态按现有层级机语义恢复原活动子路径及子机队列，子机恢复沿用层级机的进入行为。同一 ID 可重复压栈，各层共享该 ID 已登记的状态实例。调用方负责实例内部数据的保存与恢复。

栈深最多 8 层，越界压栈返回 `stack_overflow`，深度为 0 或 1 时弹栈返回 `stack_underflow`。未登记的压栈目标返回 `unknown_stack_state`。弹栈回调里的合法压栈项留到下次消化，待压栈队列上限为 8，满时返回 `queue_full`。其他回调重入压栈返回 `reentrant_push`。

退出失败保留原栈，退出的 token 按普通机规则撤销。目标进入或恢复失败时，尝试清理失败目标，并以原上下文恢复原活动层，回滚诊断随结果一同返回。弹栈失败会丢弃本次弹栈回调排队的压栈项。停机时若活动层退出失败，可修复回调后重试。活动层退出成功后继续清理所有挂起层，清理错误会汇总返回。

Windows 无头门禁覆盖生命周期、边界、排队、栈顶转换、异步失效及回调故障回滚。 [P5-01 门禁报告](../modules/P5-01-REPORT.md)

## P5-02 行为树基础件

`GmgfBehaviorTree` 为 `gameplay.ai` 提供调用方持有的决策执行器。调用方显式创建每个 `RefCounted` 节点，注入同步叶子回调及冷却时钟，安装根后在主线程逐帧推进。装配使用现有 `GmgfResult` 返回结果。树安装即启用，`set_root(null)` 重置后卸下整棵树。

| 公共接口 | 行为 |
|---|---|
| `set_root(node: GmgfBTNode) -> GmgfResult` | 安装前校验深度、节点数及节点归属。成功时重置旧树并解除原黑板绑定。拒绝时保留已安装树及执行断点。 |
| `tick(context: Dictionary) -> int` | 推进根，返回 `GmgfBTStatus.SUCCESS`、`FAILURE` 或 `RUNNING`。同一字典引用贯穿整个调用，写入立即对后续节点可见。 |
| `reset() -> void` | 按父到子、从左到右重置所有节点，清除续跑位置、计数和冷却期限，解除黑板绑定。调用方字典内容由调用方保留。 |
| `depth() -> int`、`node_count() -> int` | 返回已安装树的层数和节点数。根计作第 1 层和第 1 个节点。空树均为 0。 |
| `diagnostic_code() -> StringName` | 查询最近的装配或使用错误码。空字符串表示无诊断。 |
| `GmgfBTNode.tick(context)`、`reset()`、`status() -> int` | 未安装的节点可直接推进和重置。安装后由所属树统一驱动，节点仍可查询上次结果。首次执行前和重置后，`status()` 返回 `FAILURE`。定制节点将步进及本地重置分别写入 `_step()` 和 `_on_reset()`。 |

| 节点构造参数 | 行为 |
|---|---|
| `GmgfBTSequence(children: Array[GmgfBTNode])` | 按序推进，首个失败结束，全成功或空列表返回 `SUCCESS`。 |
| `GmgfBTSelector(children: Array[GmgfBTNode])` | 按序推进，首个成功结束，全失败或空列表返回 `FAILURE`。 |
| `GmgfBTInverter(child: GmgfBTNode)` | 交换成功和失败，保留 `RUNNING`。 |
| `GmgfBTRepeat(child: GmgfBTNode, times: int)` | 每帧最多完成一轮。子节点成功时重置子树一次，达到次数后成功。子节点运行中保留断点，失败时结束本次重复。`-1` 在每轮成功后继续返回 `RUNNING`，`0` 直接成功，小于 `-1` 返回失败。 |
| `GmgfBTCooldown(child: GmgfBTNode, seconds: float, clock: Callable)` | 注入无参、返回单调秒数的同步时钟。子节点返回成功或失败时开始冷却。冷却内返回 `FAILURE` 并跳过子节点，到期放行。运行中的子节点逐帧推进，非正时长关闭冷却。 |
| `GmgfBTCondition(condition: Callable)`、`GmgfBTAction(action: Callable)` | 回调接收原字典。条件回调返回 `bool`，动作回调返回状态整数。可调用对象无效或返回值不符时，叶节点返回 `FAILURE`。 |

Sequence 与 Selector 各自保存当前子节点的下标。推进使用显式栈，子节点返回 `RUNNING` 时保留下标，下一帧沿该分支继续。当前复合节点取得终态后，下次推进从首个子节点开始。调用方可以在黑板中保存动作进度，或在定制节点的运行时实例中保存执行所需的短期进度。

一棵树独占其节点，从首次 `tick` 绑定字典身份，直到 `reset()` 或成功换根。不同字典即使内容相同也会被拒绝，已有断点及各节点计数继续保留。

| 诊断码 | 触发条件 |
|---|---|
| `tree_too_deep` | `set_root` 拒绝超过 32 层的树。 |
| `node_limit` | `set_root` 拒绝超过 512 个节点的树。 |
| `tree_empty` | 空树的 `tick` 返回 `FAILURE`。 |
| `context_mismatch` | `tick` 收到另一份字典并返回 `FAILURE`。 |
| `invalid_child`、`node_reused` | 装配发现空子节点、重复节点或由另一棵树持有的节点。 |
| `tree_busy` | 回调期间重入同一棵树的推进、重置或换根被拒绝。 |

门禁覆盖真实帧间隔下的续跑、模拟时钟、边界及黑板身份。 [P5-02 门禁报告](../modules/P5-02-REPORT.md)

## P5-03 动画桥与战斗决策

`GmgfAnimationBridge` 是调用方持有的 `RefCounted` 实例，依赖 `GmgfDiagnostic`、提交信号及调用方注入的 sink。每个实例持有一份路径映射及一个来源，在主线程显式交付。配置和待交付队列均随实例释放。

| 公共接口 | 行为 |
|---|---|
| `GmgfAnimationBridge.new(mapping: Dictionary, sink: Object)` | 复制映射容器。每个条目包含 `travel` 名称和可选的 `params` 路径字典。sink 在绑定和调用期间须有效，并实现 `travel(StringName)` 和 `set_param(StringName, Variant)`。 |
| `bind(machine: Object) -> Error` | 订阅 `state_changed(path: StringName)`，从绑定后的首个通知开始接收。重复绑定同一来源有效。换源时丢弃旧来源未交付的通知。来源缺少信号或 sink 缺少方法时返回 `ERR_INVALID_PARAMETER`。 |
| `flush() -> Array[GmgfDiagnostic]` | 按提交顺序逐项交付，包括连续的同路径重入。每项先 `travel`，再按参数路径排序执行 `set_param`。未映射时调用 `travel(&"")` 并返回一条 `animation_unmapped`，`subject` 为原路径。sink 调用期间收到的通知留给下一批。 |
| `unbind() -> void` | 断开订阅并丢弃待交付通知。宿主停机前显式调用。 |

`GmgfStateMachine.state_changed` 在根机启动和每次成功转换提交后发出，传当时最深的路径。`GmgfStackMachine.state_changed` 在启动、转换、直接或延迟压栈、弹栈成功后发出，传当时的栈顶。失败及停机均无进入通知。

`examples/minimal_demo/reaction_demo.tscn` 以 `reaction_profile.tres` 在战斗配置上启用 `demo.ai`。决策实例通过装配根注入本轮计分服务及定义索引，并在退出时卸下树、清理黑板和释放依赖。清单要求 `demo.battle` 和 `demo.score`。配置覆盖可关闭 AI。场景进树前可注入 `animation_sink`，空值关闭桥接。每普通帧调用 `advance_battle_frame(delta)` 推进两域，再根据受击栈顶推进决策，最后交付动画通知。

| 宿主 API | 行为 |
|---|---|
| `DemoBattle.receive_hit(context)`、`recover_hit(context) -> GmgfResult` | 在活动回合压入 `hit`，弹栈调用 `active.resume`。无活动回合或已受击时再压栈返回 `battle_not_active`，无受击层时弹栈返回 `stack_underflow`。成功结果含 `state`、`context`、`depth`。 |
| `DemoBattle.reaction_snapshot()`、`can_decide()` | 返回底到顶的栈 ID 副本，并查询当前栈顶是否可推进决策。退出活动回合时清理栈。 |
| `DemoBattle.state_changed(path)` | 将层级提交及临时压栈、恢复发布为同一组战斗路径。`battle.round.hit` 为临时表现路径。版本 1 快照继续保存 `battle.round.active`。 |
| `DemoAI.decide(id: StringName) -> GmgfResult` | 接收已登记的动作定义。未启用或已有挂起决策时返回 `decision_unavailable`，未知定义返回 `missing_definition`。 |
| `DemoAI.tick()`、`counters()` | 推进挂起决策及查询树、条件和扣分动作的累计 tick。`power >= 5` 时首个 tick 返回 `RUNNING`，第二个 tick 扣除定义分值。其余定义当帧加分。受击时保留原树和黑板，恢复后续跑。 |
| `GmgfDemoScore.deduct(delta: int) -> int` | 通过计分服务扣除正整数并返回当前分数。未激活、分值无效或余额不足时保留原分数。 |

战斗映射使用 `ready_pose`、`action_pose`、`hit_pose`，活动和受击分别设置 `pose/intensity` 为 `1.0` 和 `0.5`。动画仅验证参数与调用，未验证画面。 [Phase 5 门禁证据](../evidence/PHASE5.md)

## P6-01 AnimationTree 适配器

`GmgfAnimationTreeSink` 是调用方在主线程构造和使用的 `RefCounted` 对象。传入 Godot `AnimationTree` 即可作为动画桥的 sink。调用方拥有树节点，负责配置状态图、参数与动画资源，以及节点的激活、推进和释放。适配器每次从引擎查询播放对象与当前状态，仅持有树引用和诊断。sink 实例释放时一并清理其诊断。

| 公共接口 | 行为 |
|---|---|
| `GmgfAnimationTreeSink.new(tree: AnimationTree)` | 绑定单个树节点，记录装配诊断。根须是 `AnimationNodeStateMachine`，播放参数须是 `AnimationNodeStateMachinePlayback`。构造时传入空树的调用方需用有效树创建新实例。 |
| `travel(state_name: StringName) -> GmgfResult` | 将存在的根状态名交给原生 `playback.travel()`。成功表示请求已提交，引擎在推进时处理。空名直接成功，无引擎调用。 |
| `set_param(path: StringName, value: Variant) -> GmgfResult` | 检查 `parameters/` 下的属性是否存在，再交给原生 `AnimationTree.set()`。参数类型和可写性由场景配置及引擎约定决定。 |
| `current_state() -> StringName` | 读取 `playback.get_current_node()`。树或播放对象不可用时返回空名。 |
| `is_ready() -> bool` | 检查树存活、根类型与当前播放对象类型。 |
| `errors() -> Array`、`clear_errors()` | 读取按发生顺序排列的诊断数组副本，或清空本实例的历史。 |

| 诊断码 | 触发条件 |
|---|---|
| `tree_missing` | 构造时传入空树，或绑定的树已释放。 |
| `not_animation_state_machine` | 树根为空或不是状态机。 |
| `tree_not_ready` | 状态机根缺少有效的原生播放对象。 |
| `unknown_animation_state` | 根状态机中没有请求的状态，定位字段为状态名。 |
| `param_missing` | 树未声明请求的参数，定位字段为完整参数路径。 |

适配器沿用动画桥的两个 sink 方法，桥接调用的失败可通过 `sink.errors()` 查询。待交付通知由调用方在断开桥接时清理。 [P6-01 门禁报告](../modules/P6-01-REPORT.md)

## P7-02 Runtime Inspector

`GmgfInspectorModel` 为单个运行会话保存诊断数据，可独立于场景树使用。调用方创建实例，提供已提交的事件、模块数和异常，负责会话结束时清空或释放实例。启用方式是显式创建和接线。事件订阅由调用方持有 token 并在结束时解除。

| 公共接口 | 行为 |
|---|---|
| `GmgfInspectorModel.new(capacity: int = 200, clock: Callable = Callable())` | 容量最小为 1。默认使用 `Time.get_ticks_usec()`。可传入有效的无参时钟，返回同一时间基准下的单调微秒数，时钟对象由调用方持有。 |
| `set_module_count(n: int)`、`module_count() -> int` | 设置及读取当前运行模块数。负数按 0 处理。 |
| `record_event(topic: StringName, source: StringName, tick_us: int = -1)` | 将事件追加到环形缓冲，满时覆盖最旧条目。非负时间戳直接写入，负值读取时钟。序号从 1 开始，按写入顺序递增。 |
| `record_error(code: StringName)`、`error_count() -> int` | 每调用一次便累计一个异常，包括重复错误码。异常计数独立于事件总量。 |
| `events_total() -> int`、`overwrites() -> int` | 分别返回本会话累计收到的事件数和因容量被覆盖的事件数。 |
| `events_per_second(window_us: int = 1_000_000) -> int` | 返回仍保留且时间戳落在 `(当前时刻 - 窗口, 当前时刻]` 的条数。非正窗口返回 0。窗口内发生覆盖时，读数至多为容量。 |
| `timeline() -> Array[Dictionary]` | 返回按写入顺序从旧到新排列的副本。每条含 `seq`、`topic`、`source`、`tick_us`。返回的数组和条目均可独立修改。 |
| `snapshot() -> Dictionary` | 返回 `modules`、`events_total`、`eps`、`errors`、`timeline_size`、`overwrites`、`capacity`。其中 `eps` 使用默认一秒窗口。 |
| `clear()` | 清空计数和时间线，保留容量和时钟，下次记录从序号 1 开始。 |

`GmgfInspectorPanel` 是调用方可添加到场景中的 `CanvasLayer`。用 `new(model)` 或 `bind(model)` 绑定查询并立即显示读数。调用方持有 model 并显式调用 `refresh()`，面板显示三项计数和最近五条事件，顺序由旧到新。每行显示序号、主题、来源。传入 `null` 可解除绑定。绑定缺失或 model 已释放时，面板显示 `-` 并清空旧的时间线文字。

面板依赖 model 的查询接口与 Godot 内置控件，事件采集由调用方装配。 [P7-02 门禁报告](../modules/P7-02-REPORT.md)
