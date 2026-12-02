# 核心模块规格

## 责任与接口

Phase 1 核心是由宿主使用的库。下表描述行为边界，具体 GDScript 类型名由 P1-01 探针和对应实施任务落实。

| 入口或能力 | 输入与成功结果 | 失败与所有权 |
|---|---|---|
| 依赖图预检 | P1-02 的显式 Profile → `GmgfPlan`，提供完整稳定顺序 | 返回带 `code`、`message`、`subject` 的诊断，失败时顺序为空 |
| 宿主预检 | Profile、工厂绑定和模块配置 → `GmgfPlan` | 核对启用模块的工厂及配置字典形状，零构造 |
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
