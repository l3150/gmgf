# F045 RoguelikeKit

RoguelikeKit 从宿主提供的房间 ID 中生成一条无重复的随机路线。每个房间完成后提供若干奖励选项，玩家选一项并积累局内成长点。最后一个房间处理完毕后，按宿主给出的兑换比例将成长点转入局外钱包。宿主负责房间场景、遭遇结果、奖励呈现和钱包持久化，可在房间内装配 F039 或 CardKit。

## 装配

在包含 `service.random` 的 Profile 中加入 `GmgfRoguelikeKitModule.manifest()` 并绑定工厂。启动成功后以 `result.entry.get_service(GmgfRoguelikeKitModule.SERVICE_NAME) as GmgfRoguelikeKit` 获取会话。

```gdscript
profile.modules.append(GmgfRoguelikeKitModule.manifest())
factories[GmgfRoguelikeKitModule.MODULE_ID] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfRoguelikeKitModule.new(context)
```

模块 ID 为 `kit.roguelikekit.module`，发布名为 `kit.roguelikekit`。省略模块或将其 Profile override 设为 `false` 即可停用。启用时缺少随机服务会使 Profile 预检失败。每次装配发布一份会话，一次维护一局。也可构造 `GmgfRoguelikeKit.new(random)`，在同一线程调用并持有有效的随机服务，结束后调用 `dispose()`。

## 流程与 API

| API | 行为 |
|---|---|
| `start(rooms: Dictionary[StringName, GmgfLootTableDefinition], growth_per_item: Dictionary[StringName, int], growth_per_resource: int, currency_id: StringName) -> GmgfResult` | 从 `IDLE` 或 `SETTLED` 开局并返回独立的路线数组。至少提供一个房间，房间 ID 和币种 ID 须非空。掉落表沿用 F033 校验。每单位物品的成长点须非负，未登记的奖励物品产生 0 点。每份局外资源所需成长点须为正。整局所有可能的奖励数量和成长点在开局时检查整数上界。配置失败时保留状态与随机流，可修正后重试。 |
| `route() -> Array[StringName]`、`current_room() -> StringName` | 查询路线副本及当前房间。待选奖励时仍返回同一房间。没有当前房间时返回空 ID。 |
| `complete_room(room_id: StringName) -> GmgfResult` | 宿主确认当前房间完成后，返回独立的 F033 奖励列表，每项含 `item_id` 和 `quantity`。必掉条目各自成为一个选项，加权抽取至多追加一个选项。若列表为空则直接推进。 |
| `choose_reward(room_id: StringName, option_index: int) -> GmgfResult` | 按刚收到的列表索引选择一项，返回选择的奖励。局内成长增加该奖励数量乘以每单位成长点。成功后推进至下一房间或进入 `READY_TO_SETTLE`。 |
| `growth() -> int`、`state() -> State` | 查询本局累计成长点和会话状态。 |
| `settle(wallet: GmgfWallet) -> GmgfResult` | 仅在 `READY_TO_SETTLE` 接受结算。使用整数除法兑换，舍去零头。兑换量为正时给已登记的币种入账，兑换量为零时也可完成结算。成功返回入账数量，清空本局并进入 `SETTLED`。钱包拒绝时返回其失败结果，保留成长点供重试。 |
| `dispose() -> void` | 清空本局及对随机服务的引用，永久关闭会话，可重复调用。模块停用时自动调用。钱包由宿主管理。 |

状态不允许的调用返回 `invalid_state`，已关闭的会话返回 `disposed`。提交其他房间返回 `wrong_room`，非法选项索引返回 `out_of_range`，失败均保留当前流程。开局缺少有效随机流时返回 `random_unavailable`，掉落表无效返回 `invalid_rewards`。结算成功后同一局无法再次入账。

房间 ID 按文本顺序归一化，再使用注入的随机流洗牌。相同 Godot 版本、随机流初始状态、房间与掉落定义、调用顺序会重现路线和奖励。与其他玩法共用随机流时，相关调用顺序也须一致。开局即复制掉落值和成长配置。会话是运行时对象，玩家的局外余额由传入的钱包持有。现有组件 API、通知及存档协议兼容。

## 验收

`--suite=roguelikekit` 中的 `F045-A1-full-run` 打印入场、路线、奖励和结算状态。`F045-A2-growth-conversion` 打印每房间获得的成长点累计值、兑换结果及钱包变化。套件还覆盖确定性回放、失败重试、功能停用及引用释放。
