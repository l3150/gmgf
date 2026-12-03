# F029 卡牌、牌库与手牌

`GmgfCardPiles` 为单个所有者维护牌库、手牌和弃牌堆。宿主按需创建实例、传入卡牌定义和 `GmgfRandomService`，并在同一线程调用操作。定义是可共享的 `GmgfCardDefinition` 资源，配置时只复制其非空 `id`。每个输入位置创建独立的 `GmgfCardInstance`，多张同定义的卡可凭对象身份区分。`definition_id()` 返回配置时复制的定义 ID。

| 接口 | 行为 |
|---|---|
| `configure(definitions: Array[GmgfCardDefinition], random: GmgfRandomService, empty_policy: EmptyPolicy = EmptyPolicy.FAIL) -> Error` | 接受从牌库底到顶排列的定义列表。允许空列表及重复定义。成功后即可抽牌。 |
| `draw() -> GmgfCardInstance` | 将顶部一张移入手牌末尾并返回该实例。牌库为空、尚未配置或已经释放时返回 `null`。 |
| `discard(card: GmgfCardInstance) -> Error` | 将指定手牌实例移入弃牌堆末尾，其他手牌保持原顺序。 |
| `shuffle() -> Error` | 用注入的随机流对当前牌库执行 Fisher–Yates 洗牌。空牌库与单张牌库直接成功，随机流保持原状态。 |
| `deck_size() -> int` | 返回当前牌库张数。 |
| `deck_cards()`、`hand_cards()`、`discarded_cards()` | 各自返回 `Array[GmgfCardInstance]` 副本，保留实例身份。牌库按底到顶，手牌和弃牌按进入顺序。 |
| `dispose() -> void` | 清空三堆及随机服务引用并永久关闭该实例。支持重复调用。随机服务及调用方保留的卡牌引用由调用方管理。 |

空牌库默认使用 `FAIL` 策略，返回 `null`，三堆与随机流保持原状。启用 `RESHUFFLE_DISCARD` 时，空牌库抽牌会洗匀并移入现有弃牌，之后返回 `null`，下一次调用才从补充后的顶部抽取。如果弃牌为空或随机流无法完成洗牌，三堆保持原状。

配置拒绝空随机服务、空定义、空定义 ID 和无效策略，返回 `ERR_INVALID_PARAMETER`。活动实例重复配置返回 `ERR_BUSY`。未配置或释放后的洗牌和弃牌返回 `ERR_UNAVAILABLE`，释放后配置也返回此错误。弃置一张当前手牌中没有的卡返回 `ERR_DOES_NOT_EXIST`。宿主应保持随机流有效。若随机服务先于牌组释放，需要随机值的显式洗牌会返回 `ERR_UNAVAILABLE` 并保留牌序。

宿主可为每个牌组注入独立随机流。同一 Godot 版本中，初始牌序及随机流状态相同，洗牌结果一致。本组件通过显式调用启用，依赖已有随机服务，兼容既有调用与存档。

使用 `--suite=card` 复核。F029-A1 打印抽到的卡和前后牌库大小，F029-A2 打印空抽结果及两种策略后的堆状态，F029-A3 打印两组完整洗牌顺序。
