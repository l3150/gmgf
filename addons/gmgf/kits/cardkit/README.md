# F043 CardKit

CardKit 把牌堆、回合、技能扣费和冷却、持续效果结算组合成一场可同步推进的对局。每位参与者拥有独立的牌库、手牌、弃牌堆、技能余额和效果容器。宿主提供参与顺序、牌组、初始余额、目标与游戏时间。

## 装载与关闭

在启用了 `service.random` 和 `service.time` 的 Profile 中加入 `GmgfCardKitModule.manifest()`，并注册工厂。宿主启动成功后通过 `result.entry.get_service(GmgfCardKitModule.SERVICE_NAME) as GmgfCardKit` 获取本轮会话。

```gdscript
profile.modules.append(GmgfCardKitModule.manifest())
factories[GmgfCardKitModule.MODULE_ID] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfCardKitModule.new(context)
```

模块 ID 为 `kit.cardkit.module`，发布名为 `kit.cardkit`。省略该模块清单，或在 Profile 将该模块覆盖为 `false`，均可关闭 CardKit。已启用的 CardKit 缺少随机或时间服务时，宿主预检拒绝启动。CardKit 通过公开 API 组合 F029 牌堆、F028 回合、F027 技能和 F026 效果。

每次宿主启动创建一个新会话。宿主在同一线程调用会话 API，并在关闭时使用 `host.stop()`。CardKit 先清除待结算效果及已登记的效果计时器，再清空牌堆、余额、定义与依赖引用。外部保留的会话对象随之关闭。随机流和时间服务由宿主所有。

## 配置与调用

每张 `GmgfCardKitDefinition` 配置非空 `id`、必填 `ability: GmgfAbilityDefinition` 和可选 `effect: GmgfEffectDefinition`。同一牌组可重复使用同一份定义，每张运行时卡实例独立。牌库顺序从底到顶，每次 `draw()` 从顶部取一张。宿主可显式洗牌，复现时为随机服务使用相同种子与调用顺序。

| API | 行为 |
|---|---|
| `start(order: Array[StringName], decks: Dictionary[StringName, Array]) -> Error` | 每位参与者须有一个牌组数组，允许空牌组。参与者 ID 非空且唯一。同一牌组中同 ID 的不同定义返回 `ERR_ALREADY_IN_USE`。非法配置返回 `ERR_INVALID_PARAMETER`，可以修正后重试。成功后首位参与者进入第 1 轮。 |
| `current_participant() -> StringName`、`round_number() -> int` | 查询当前参与者和轮次。会话未开始或关闭时返回空 ID 和 `0`。 |
| `set_balance(id, resource_id, amount) -> Error`、`balance(id, resource_id) -> int` | 配置和查询参与者技能余额。技能冷却剩余秒数通过 `cooldown(id, ability_id)` 查询。 |
| `shuffle_deck(id: StringName) -> Error`、`draw() -> GmgfCardInstance` | 显式洗牌或为当前参与者抽牌。空牌库、待结算或会话关闭时抽牌返回 `null`。空牌库沿用 F029 的 `FAIL` 策略。 |
| `play(card: GmgfCardInstance, target_id: StringName = &"") -> GmgfAbilityResult` | 只接受当前参与者手中的实际卡实例。显式目标须属于本场对局。技能校验成功后提交扣费和冷却，移牌至弃牌堆，并暂存配置的效果。失败保留卡牌与余额。 |
| `resolve_play() -> Error` | 将暂存的效果应用给指定目标。出牌时未指定目标且技能允许省略目标时，效果应用给出牌者。成功后清除待结算项。失败保留待结算项，可在问题消除后重试。无待结算项返回 `ERR_DOES_NOT_EXIST`。 |
| `end_turn() -> Error` | 推进到下一参与者。常规顺序走完后轮次加一。有待结算项时返回 `ERR_BUSY`，再次出牌也返回 `ERR_BUSY`。 |
| `hand_cards(id)`、`discarded_cards(id)`、`effect_stacks(target_id, effect_id, source_id)` | 查询手牌副本、弃牌副本和指定来源的效果层数。 |
| `dispose() -> void` | 永久关闭当前会话，可重复调用。由模块停用时调用。 |

一次出牌流程依次调用 `draw()`、`play()`、有附带效果时的 `resolve_play()`，然后由宿主决定何时调用 `end_turn()`。出牌时复制待结算的效果参数。结算重试仅再次提交该效果。宿主可用 `time.advance()` 推进冷却和效果到期。选牌、费用、效果时长、参与顺序和抽牌次数都由调用方提供。会话状态只存在于运行期。

使用 `--suite=cardkit` 复核。`F043-A1` 打印装载、抽牌、出牌、目标效果层数和完成轮次，`F043-A2` 打印省略、停用、启用三种 Profile 的装载和随机／时间实测值。
