# 编辑器工具（8 项）总规格 —— F053 ~ F058

设计原文 Phase 7 要求：*「建设 Godot EditorPlugin，实现模块浏览、模块安装、项目装配、配置编辑、依赖图、事件监控、状态机监控和数据验证。」*

P7 当时按 D31–D34 把 EditorPlugin 整块排除了，`addons/gmgf/plugin.gd` 至今只有 `@tool` + `extends EditorPlugin` 两行。本组 Feature 把这 8 项补齐。

---

## 一、总原则（违反即判红）

1. **两层，不许混**（与 D25 动画桥、D34 Inspector、D35 服务同一条原则）：
   - **模型层** `addons/gmgf/editor/*_model.gd` —— `RefCounted`，纯逻辑，**headless 可断言**。路径一律由调用方传入，不许写 `res://` 字面量，不许引用 `EditorPlugin` / `EditorInterface` / `get_tree()` / `SceneTree`。
   - **面板层** `addons/gmgf/editor/*_dock.gd` —— `Control`/`VBoxContainer`，**只把模型给的字符串与数字摆上去**。不许自己算减法、不许出现玩法数字字面量、不许自己读文件。
2. **`plugin.gd` 只做三件事**：`@tool`、实例化各 dock、`add_control_to_dock()`。任何一行业务逻辑都不许写在里面。
3. **headless 不许报错**：`all` 门禁是 headless 跑的，`--import` 与每次加载都不许因为编辑器脚本报 `SCRIPT ERROR`。`plugin.gd` 必须能被 `load()` 且判定为 `EditorPlugin`（有断言）。
4. **零第三方依赖、不联网、不 commit**。
5. **模型层测试不许改真实工程文件**。写盘测试只写 `user://` 下的临时夹具，跑完删掉。**禁止改 `examples/**` 下任何既有文件**。

## 二、允许 / 禁止路径

| | 路径 |
|---|---|
| 允许新增 | `addons/gmgf/editor/**`、`tests/unit/editor/**` |
| 允许改 | `addons/gmgf/plugin.gd`（仅 F058）、`tests/run.gd` 的 `editor_*` 注册行、`docs/**` |
| F058 另可新增 | `tools/capture_editor.sh`、`examples/editor_preview/**` |
| **禁止改** | `addons/gmgf/core/**`、`addons/gmgf/gameplay/**`、`addons/gmgf/kits/**`、`addons/gmgf/debug/**`、`tests/compatibility/**`、`tools/compat_host/**`、`examples/**` 既有文件、`project.godot` 主场景 |

发现"必须改既有模块才能做"时：**停手，在 SUMMARY 里写清原因与最小改动方案**，不许擅自改。

## 三、8 个工具的语义与数据来源

| # | 工具 | 模型 | 数据来源 | 只读/可写 |
|---|---|---|---|---|
| 1 | 模块浏览 | `module_catalog_model.gd` | 解析 `docs/04-modules/MODULE_INDEX.md` 的表格 + 扫 `addons/gmgf/**` 目录，做**双向比对** | 只读 |
| 2 | 模块安装 | `profile_editor_model.gd` | 由 catalog 造 `GmgfModule` 追加/移除 profile 的 `modules` | 可写 |
| 3 | 项目装配 | `assembly_model.gd` | `GmgfDependency.plan()` + 服务/能力汇总 | 只读 |
| 4 | 配置编辑 | `profile_editor_model.gd` | profile 的 `name` / `overrides`，键必须是已声明模块 ID、值必须是 bool | 可写 |
| 5 | 依赖图 | `dependency_graph_model.gd` | 由 `GmgfDependency.plan()` 的声明边构 DAG，做分层 + 环检测 + 孤立点 | 只读 |
| 6 | 事件监控 | `event_feed_model.gd` | **包装既有 `GmgfInspectorModel`**（环形缓冲/eps/timeline 已在里面，不许重造） | 只读 |
| 7 | 状态机监控 | `fsm_feed_model.gd` | `GmgfStateMachine.history()` / `active_path()` / `last_errors()` | 只读 |
| 8 | 数据验证 | `data_check_model.gd` | `addons/gmgf/core/data/schema/**` 已有的 schema 校验 + `data/*.json` | 只读 |

### 各模型对外接口（实现可增字段，不许减）

```gdscript
# 1 模块浏览
func scan(project_root: String) -> Dictionary   # {"modules":[{id, category, status, path, exists}], "doc_only":[id], "dir_only":[path], "problems":[]}
func module_ids() -> Array[String]             # 按 id 字典序（StringName 排序坑见技能）
func module_count() -> int

# 2/4 Profile 编辑
func open(path: String) -> Error               # 读 .tres；失败不改内部状态
func install_module(module: GmgfModule) -> Error   # 重复 id → ERR_ALREADY_EXISTS
func uninstall_module(module_id: String) -> Error  # 不存在 → ERR_DOES_NOT_EXIST
func set_override(module_id: String, enabled: bool) -> Error  # 未声明模块 → ERR_INVALID_PARAMETER
func clear_override(module_id: String) -> Error
func set_profile_name(text: String) -> Error
func module_ids() -> Array[String]
func overrides() -> Dictionary
func unknown_overrides() -> Array[String]      # 不在 modules 里的键
func save(path: String) -> Error               # 保存后再 open 必须一致（往返断言）

# 3 项目装配
func assemble(profile: GmgfProfile) -> Dictionary
# {"ok","ordered":[...],"services":{name:[providers]},"duplicate_services":[...],
#  "missing_requires":[{module,needs}],"capability_gaps":[...],"errors":[...],"warnings":[...]}

# 5 依赖图
func build(profile: GmgfProfile) -> Dictionary
# {"nodes":[{id,layer,enabled,orphan}],"edges":[[from,to]],"layers":[[id...]],"cycles":[[id...]]}
func has_cycle() -> bool
func cycle_path() -> Array[String]

# 6 事件监控
func record(topic: StringName, source: StringName, tick_us: int = -1) -> void
func set_filter(topic: StringName) -> void     # &"" 表示不过滤
func pause() -> void ; func resume() -> void
func entries() -> Array[Dictionary]            # 过滤后
func topic_counts() -> Dictionary              # {topic: 次数}，暂停期间仍计数
func is_paused() -> bool
func snapshot() -> Dictionary                  # 含 total / filtered / dropped / eps

# 7 状态机监控
func attach(path: StringName, machine: Variant) -> Error   # 有效的 GmgfStateMachine 实例
func detach(path: StringName) -> void
func observe_result(path: StringName, result: GmgfResult) -> Error
func poll() -> void                            # 读 history/active_path，去重后入缓冲
func machines() -> Array[StringName]
func current_states() -> Dictionary            # {path: active_state}
func transitions() -> Array[Dictionary]        # [{machine,from,to,trigger,seq}]
func errors() -> Array[String]

# 8 数据验证
func _init(schemas: Dictionary[String, GmgfSchema] = {}) -> void
func check_file(path: String) -> Dictionary    # {"path","ok","problems":[{file,line,path,message}]}
func check_dir(dir_path: String) -> Dictionary # {"files":[...],"ok","problem_count","problems"}
```

### F054 Profile 编辑行为

`GmgfProfileEditorModel` 由调用方持有，初始持有空 Profile。`open(path)` 使用 Godot 原生资源加载器读取一份独立的 Profile，读取成功后才替换当前内容。文件不存在时返回 `ERR_FILE_NOT_FOUND`，无法解析或资源类型错误时返回 `ERR_FILE_UNRECOGNIZED`。`save(path)` 仅在显式调用时写入调用方指定的路径，返回 `ResourceSaver` 的结果。替换 Profile 或释放模型会释放其持有的旧 Profile 引用。临时文件由创建方清理。

`install_module(module)` 按声明顺序追加只读 `GmgfModule` 清单，拒绝空清单、空 ID 和重复 ID。`uninstall_module(module_id)` 保留该 ID 的覆盖项，调用方可通过 `unknown_overrides()` 发现残留。`set_override(module_id, enabled)` 仅接受已声明模块和布尔值。`clear_override(module_id)` 可清理任意键，键已不存在时也返回 `OK`。清除后依赖预检使用清单中的默认启用状态。

`module_ids()` 和 `overrides()` 返回副本，`module_ids()` 保留声明顺序。`unknown_overrides()` 按字符串排序报告未知键。覆盖项拼错时，它无法作用于任何模块，编辑时显示该键可以避免编辑者漏查。现有 `GmgfDependency.plan()` 会以 `unknown_id` 拒绝含未知覆盖键的装配。`set_profile_name(text)` 接受空字符串。保存沿用现有 Profile 资源格式。

### F055 项目装配与依赖图

`GmgfAssemblyModel.assemble(profile)` 直接返回 `GmgfDependency.plan()` 的 `ok`、`ordered`、`errors` 和 `warnings`。`services` 按服务名列出已启用提供者的 ID，同一提供者只计一次。`duplicate_services` 按服务名字典序报告有多个启用提供者的服务。重复提供会显示在汇总中，必需服务匹配到多个提供者时由预检报告歧义。`missing_requires` 用 `{module, needs}` 报告无启用目标的必需项。`capability_gaps` 是预检错误中的必需能力诊断，诊断的 `subject` 定位消费者，`message` 包含能力 ID。可选能力缺口显示在 `warnings`。

`GmgfDependencyGraphModel.build(profile)` 返回 `nodes`、`edges`、`layers`、`cycles` 和预检 `errors`。节点按 ID 排序。边从提供者指向消费者，按消费者 ID、提供者 ID 排序。同一对模块间的解析关系合成一条边。模块 ID 优先于同名服务。启用节点的层为最长前置依赖链长度，根节点为第 0 层，同层按预检顺序展示。禁用节点保留在 `nodes`，标为 `enabled=false`、`layer=-1`。启用节点在已解析的图中没有入边和出边时标为 `orphan=true`。

预检失败时，`layers` 为空，节点层为 `-1`，仍展示可识别的节点、已解析边和诊断。空清单与空 ID 跳过，重复 ID 取首个声明，非法布尔覆盖回退到声明默认值。环列表记录深度优先搜索发现的闭合路径，路径按边方向排列。`has_cycle()` 和 `cycle_path()` 查询最近一次构建，后者返回首条闭合路径的副本，无环时返回空数组。

两个模型按调用方传入的 Profile 读取公开清单，使用现有启用覆盖，不写文件。装配模型无持久状态，图模型只保留最近一次构建的环路径，模型释放时一并释放。

### F056 事件与状态机监控

`GmgfEventFeedModel` 由调用方通过 `record(topic, source, tick_us)` 写入观测事件。`total` 和 `topic_counts()` 统计所有观测。写入先匹配当前主题，再检查暂停状态。未匹配使 `filtered_out` 增加，匹配且暂停使 `dropped` 增加，其余记录进入 `GmgfInspectorModel` 的时间线。`entries()` 读取符合当前主题的缓冲记录，`filtered` 为可见条数。清空过滤后可见缓冲中保留的所有主题，`overwrites` 为 Inspector 累计覆盖条数。

`eps` 沿用 Inspector 对缓冲中最近一秒的计数，窗口为 `(最新观测微秒 - 1 秒, 最新观测微秒]`。暂停或过滤期间收到的时间戳也会推进窗口。缺省时间戳沿用最新观测时刻，初始为 `0`。调用方可以设置缓冲容量，默认 `200`。查询返回的记录、计数和快照可由调用方独立修改，释放模型即可回收缓冲。

`GmgfFsmFeedModel.attach(path, machine)` 接受调用方提供的唯一非空路径和有效 `GmgfStateMachine`。空值和已释放对象返回 `ERR_DOES_NOT_EXIST`，空路径和类型错误返回 `ERR_INVALID_PARAMETER`，重复路径返回 `ERR_ALREADY_EXISTS`。`poll()` 按登记顺序读取 `history()`、`active_path()` 和 `last_errors()`，不会推进状态机。转换按各机提交顺序加入监控历史，`seq` 是该监控的递增序号。层级转换带有原机提供的 `path`。监控历史容量可配置，默认 `200`。`detach()` 或 `poll()` 发现对象失效时清除该机器的登记、当前状态和诊断。已收录的转换仍可查看，记录仅持有值字段。

`errors()` 展示最近一次轮询读到的帧诊断和最近一次通过 `observe_result(path, result)` 报告的诊断。`start()`、`add_transition()` 和直接调用 `flush()` 的错误由调用方传入其返回结果。传入无诊断的结果会清除该路径此前显式报告的诊断。原机公开最近 32 条成功转换，轮询通过两次窗口间的重叠识别新增部分。轮询前已被覆盖的转换无法读取，窗口填满后的相同转换序列也可能产生相同快照。

### F057 数据验证

`GmgfDataCheckModel` 由调用方持有。构造时可传入以含扩展名的文件名为键的 Schema，按大小写精确匹配。每个 Schema 在 `value` 字段声明 JSON 根值类型，对象字段或对象数组元素由 `element_schema` 指定。未匹配到 Schema 时只检查 JSON 语法。模型持有 Schema 映射的副本和原 Schema 引用，调用方完成规则配置后再校验，释放模型即可释放这些引用。每次调用同步重新读取磁盘，关闭文件后用 Godot 的 JSON 解析器和 `GmgfSchema.validate()` 校验。该模型按需调用，无宿主开关或运行时注册。

例如，以下声明要求 `settings.json` 的根对象包含整数 `limit`。

```gdscript
var fields := GmgfSchema.new().field("limit", TYPE_INT, true)
var schema := GmgfSchema.new().field("value", TYPE_DICTIONARY, true, {"element_schema": fields})
var model := GmgfDataCheckModel.new({"settings.json": schema})
var report := model.check_file(settings_path)
```

每条问题包含 `file`、`line`、`path` 和 `message`。语法错误的 `line` 从 1 起算，Schema 和 I/O 问题用 `0` 表示无源码行号。`path` 使用 Schema 的字段路径，例如 `a.b[2].c`，根问题用 `$`。`check_dir()` 只检查目录直属的 `.json` 文件，扩展名不区分大小写。`files` 按文件名升序返回 `check_file()` 的结果，`problems` 按同一顺序汇总，`problem_count` 为问题总数。空目录返回 `ok=true`、空结果和零问题。无法打开或列举的目录返回 `ok=false` 并附目录诊断。

卡牌样例的验证规则由 `editor_data` 套件注入，覆盖对象字段、对象数组元素和数组容器类型。现有核心 Schema 支持对象数组元素的子 Schema，字符串数组的元素类型和卡牌 ID 的跨文件引用仍由宿主校验。

### F058 面板接线

`addons/gmgf/editor/` 的八个面板提供 `refresh(model)`。模块浏览、项目装配、依赖图和数据验证依次接收 `scan()`、`assemble()`、`build()` 和 `check_dir()` 返回的报告。模块安装和配置编辑接收 `GmgfProfileEditorModel`，事件和状态机面板接收对应的 feed 模型。调用方更新模型或重新生成报告后调用 `refresh()`，面板同步更新 Label。面板仅持有显示控件，刷新结束即释放输入引用。

在 Godot 的项目设置中启用 GMGF 插件时，`plugin.gd` 注册八个面板。在首次传入数据前，面板显示等待状态。插件关闭时移除并释放全部面板。Profile 路径、编辑操作、订阅和轮询由各自的调用方驱动。预览场景提供显式接线示例，并用三种真实模型状态生成截图。

## 四、判据（每一组都要有正向对照）

- **依赖图的环检测**必须用**故意构造的环**（A→B→A、自依赖）证明能抓到，再断言真实 profile 无环。只有"真实 profile 无环"这一条不算证据——扫描器可能是死的。
- **数据验证**必须用**故意坏掉的 JSON 样本**（缺字段/类型错/坏语法）证明能报错，再断言仓库现有 `data/*.json` 零问题。
- **模块浏览的双向比对**必须造一个"只在文档里"和"只在磁盘上"的样本（临时目录），证明两个方向都能报。
- **面板层**：断言文本来自模型（改模型 → `refresh()` 后文本变化），并**源码扫描**证明 dock 里没有数字字面量（0/1 除外）与算术运算。
- 每条断言打印**真实值**，不许只写 `ok=true`。

## 五、截图（仅 F058）

headless 出不了像素，所以 F058 另带 `tools/capture_editor.sh`：用 `--rendering-driver opengl3` 起真实窗口，加载 `examples/editor_preview/` 里的预览场景（把 8 个 dock 摆在一屏），`get_viewport().get_texture().get_image().save_png()` 存三张到 `docs/evidence/editor/`。要求三张尺寸 >100×100、sha256 互异、非纯色——和卡牌 demo 同一套判据。

**注意**：这一步要真窗口，可能失败。失败时**不许伪造 PNG**，要把真实退出码与 stderr 写进 SUMMARY，截图列为未完成项。
