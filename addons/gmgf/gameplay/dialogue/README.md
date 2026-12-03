# F037 对话与分支

宿主按需创建 `GmgfDialogue`。每个实例同时管理一场对话。宿主传入对话定义和 F015 的 `GmgfLocalizationService`，按当前业务事实提供有类型的布尔条件表，并在同一线程调用查询与选择接口。宿主负责呈现文本和处理选项输入，停用时调用 `dispose()`。开启会话时会复制整张图，运行状态只保存在实例内。

| 定义 | 字段及约束 |
|---|---|
| `GmgfDialogueDefinition` | `entry_node_id` 指向 `nodes` 内的入口。所有节点 ID 在图内唯一且非空，所有分支目标都必须存在。 |
| `GmgfDialogueNodeDefinition` | `id`、可选的 `text_key`、`terminal` 和有序 `choices`。非结束节点至少配置一个选项。结束节点是关闭标记，台词和选项均为空。要展示结束前的台词，可在上一节点配置。 |
| `GmgfDialogueChoiceDefinition` | `id` 在所属节点内唯一且非空，`text_key` 指向选项标签，`target_node_id` 指向下一节点。`condition_id` 为空时始终可见，否则仅在条件表明确为 `true` 时可见。 |

| API | 行为 |
|---|---|
| `start(definition, localization) -> Error` | 校验图后进入入口，成功返回 `OK`。缺少参数返回 `ERR_INVALID_PARAMETER`，图无效返回 `ERR_INVALID_DATA`，活动会话返回 `ERR_BUSY`，实例已释放返回 `ERR_UNAVAILABLE`。 |
| `is_open() -> bool`、`current_node_id() -> StringName` | 查询是否有活动会话及其节点 ID。关闭时返回 `false` 和空 ID。 |
| `current_text() -> String` | 使用服务当前语言和回退链解析台词。关闭或未配置台词时返回空字符串。 |
| `available_choices(conditions = {}) -> Dictionary[StringName, String]` | 按定义顺序返回可见选项 ID 到本地化标签的新字典。关闭或全部被筛除时返回空字典。 |
| `choose(choice_id, conditions = {}) -> Error` | 用本次调用的条件表重新校验。当前节点没有该 ID 时返回 `ERR_DOES_NOT_EXIST`，条件不满足时返回 `ERR_UNAUTHORIZED`，会话关闭时返回 `ERR_UNAVAILABLE`。成功同步推进并返回 `OK`。 |
| `dispose() -> void` | 清空会话、解除服务引用并永久停用实例，可重复调用。服务仍由宿主管理。 |

进入结束节点的调用会立即关闭会话并释放图和服务引用。正常结束后可在同一实例开始新会话。全部选项被筛除时，会话保留当前节点，宿主可在条件变化后重新查询。相同节点与条件值产生相同选项顺序。文本查询沿用 F015 的回退、缺键返回与诊断行为。

运行 `--suite=dialogue` 可复核 `F037-A1` 节点推进、`F037-A2` 条件过滤和 `F037-A3` 结束关闭。套件同时覆盖旧选项拒绝、语言切换、定义隔离和释放。
