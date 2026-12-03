# F046 SurvivalKit

SurvivalKit 为一位角色持有背包、饱食度、当前天气和单格建造记录。它用 F030 背包承接采集产物，用 F038 配方在同一个背包中扣料入库。宿主可用 F039 生成采集点，确认采集产量后调用 `gather()`，成功后再退役资源点。宿主管理采集点、天气变化、食物和建筑物品判定、场景表现及持久化。

## 装配与回收

将 `GmgfSurvivalKitModule.manifest()` 加入包含 `service.time` 的 Profile 并绑定工厂。宿主启动成功后，通过 `result.entry.get_service(GmgfSurvivalKitModule.SERVICE_NAME) as GmgfSurvivalKit` 取得会话。

```gdscript
profile.modules.append(GmgfSurvivalKitModule.manifest())
factories[GmgfSurvivalKitModule.MODULE_ID] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfSurvivalKitModule.new(context)
```

模块 ID 为 `kit.survivalkit.module`，发布服务为 `kit.survivalkit`。Profile 省略该模块或将其 override 设为 `false` 时跳过构造。启用时缺少 `service.time` 会使预检失败。宿主在同一线程推进游戏时钟及调用各项操作。每轮装配持有一份独立会话。也可以向 `GmgfSurvivalKit.new(time)` 直接注入时钟，由调用者释放会话。

## 会话接口

| API | 行为 |
|---|---|
| `start(items: Array[GmgfItemDefinition], slot_capacity: int, maximum_hunger: float, decay_per_second: float) -> GmgfResult` | 建立独立背包并登记物品定义，饱食度从配置成功时开始消耗。初值等于上限。上限和每秒消耗由调用方提供，均须有限且为正数。容量和物品定义沿用 F030 校验。整份配置通过后才生效，失败后可修正重试。 |
| `hunger() -> float`、`is_starving() -> bool` | 以游戏时钟计算剩余饱食度，随暂停和倍速生效，最低为零。已启动且饱食度为零时视为饥饿。 |
| `eat(item_id: StringName, restore_amount: float) -> GmgfResult` | 消耗一件物品并返回恢复后的饱食度。恢复量须有限且为正数，恢复后的值至多为上限。食物 ID 和恢复量由宿主决定。 |
| `set_weather(weather_id: StringName) -> GmgfResult`、`weather() -> StringName` | 提交和读取天气 ID。初始为空，传入空 ID 可清除。 |
| `gather(item_id: StringName, quantity: int, required_weather: StringName = &"") -> GmgfResult` | 天气条件为空时允许任意天气，否则要求 ID 相同。条件不符返回 `weather_blocked`。符合条件时按 F030 整笔入库，成功返回入库数量。 |
| `craft(recipe: GmgfRecipeDefinition) -> GmgfResult`、`quantity(item_id: StringName) -> int` | 使用会话背包执行 F038 制作，沿用配方结果、缺料说明与失败回滚。通过 `quantity()` 查询当前物品总量。 |
| `build(cell: Vector3i, item_id: StringName) -> GmgfResult`、`building_at(cell: Vector3i) -> StringName` | 消耗一件由宿主认可的建筑物品并记录单格占用，成功时返回格坐标。饥饿时返回 `starving`，已占用时返回 `cell_occupied`。两种情况均保留库存。空格查询返回空 ID。 |

饥饿时仍可采集、制作和进食，进食后可恢复建造。会话使用当前游戏时间和最近一次进食时的基准，不注册计时器。启动前的写入返回 `not_configured`，重复启动返回 `already_configured`。`host.stop()` 或直接调用 `dispose()` 会清空会话状态并释放时钟引用。释放后的写入返回 `disposed`，数值查询返回 0，ID 查询为空，饥饿查询为 `false`。`dispose()` 可重复调用，注入时钟仍由其所有者管理。现有组件的 API、事件和存档契约兼容。

## 验收

`--suite=survivalkit` 中，`F046-A1-hunger-consequence` 打印随时间变化的饱食度与归零时的建造结果。`F046-A2-gather-craft` 打印从 F039 资源点采集后的入库数量、制作前后库存及产物数量。套件还检查天气条件、进食恢复、原子失败、装配开关及释放前后的引用。
