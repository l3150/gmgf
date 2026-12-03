# F044 RPGKit

RPGKit 为一位角色组合 F031 装备、F032 成长、F027 技能与 F035 任务。装备和成长共享同一份 F023 属性集，角色等级可作为技能释放的前置条件。宿主提供装备与属性定义、经验曲线、技能消耗、目标及任务条件。

## 装配与回收

将 `GmgfRpgKitModule.manifest()` 加入启用 `service.time` 的 Profile，绑定工厂。宿主启动成功后，通过 `result.entry.get_service(GmgfRpgKitModule.SERVICE_NAME) as GmgfRpgKit` 取得会话。

```gdscript
profile.modules.append(GmgfRpgKitModule.manifest())
factories[GmgfRpgKitModule.MODULE_ID] = func(context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfRpgKitModule.new(context)
```

模块 ID 为 `kit.rpgkit.module`，发布服务为 `kit.rpgkit`。省略模块清单，或将模块的 Profile override 设为 `false`，均可关闭 RPGKit。启用时缺少 `service.time` 会使预检失败。各玩法组件由会话内部持有。时间服务由宿主管理并显式推进。

所有 API 在同一线程同步调用。每次宿主启动发布一份新的角色会话。`host.stop()` 使旧服务入口失效，关闭角色并清除属性、装备槽、技能余额及冷却、任务进度和借用的时钟引用。`dispose()` 可重复调用。会话数据保存在运行期内存中。

## 角色配置与操作

| API | 行为 |
|---|---|
| `start(attributes: Array[GmgfAttributeDefinition], slots: Dictionary[StringName, StringName], progression: GmgfProgressionDefinition) -> Error` | 按属性定义声明属性，以槽位 ID 映射可接受的装备类型，以累计经验阈值配置成长。配置成功后角色为 1 级，经验为 0。任何配置错误都允许修正后重试。成功后再次启动返回 `ERR_ALREADY_IN_USE`。 |
| `equip(slot_id, definition: GmgfEquipmentDefinition) -> GmgfResult`、`unequip(slot_id) -> GmgfResult` | 复用 F031 的类型检查、失败码和属性变化明细。通过 `equipped_item(slot_id)`、`attribute_value(attribute_id)` 查询装备和派生属性。未知装备槽位返回空 ID，未知属性返回 `NAN`。 |
| `grant_experience(amount: int) -> Error`、`level() -> int`、`experience() -> int` | 按 F032 提交经验，应用配置的成长加成。角色启动前及关闭后，等级和经验查询均返回 0。 |
| `register_skill(definition: GmgfAbilityDefinition, minimum_level: int = 1) -> Error` | 复制技能配置并登记等级门槛。技能 ID 须非空且唯一，等级须在角色曲线支持的范围内。技能消耗、冷却和目标要求沿用 F027 的施放校验。 |
| `set_balance(resource_id, amount) -> Error`、`balance(resource_id) -> int`、`remaining_cooldown(skill_id) -> float` | 管理 F027 的技能资源余额和冷却，未知余额项及无冷却均返回 0。 |
| `cast(skill_id, target_id = &"", valid_targets: Array[StringName] = []) -> GmgfAbilityResult` | 技能未登记时返回 `skill_not_found`，等级不足时返回 `level_required`。有目标时，宿主为该次施放提供可用目标列表。通过等级检查后按 F027 校验、扣费并启动冷却。 |

## 任务交付

| API | 行为 |
|---|---|
| `offer_quest(definition: GmgfQuestDefinition) -> Error`、`accept_quest(quest_id) -> Error` | 以 F035 定义建立可接取任务。任务 ID 须唯一。接取使任务进入 `ACTIVE`。重复任务交付后可重新接取并清零目标进度。 |
| `report_quest_event(quest_id, event_id, event_name, subject_id = &"", amount = 1) -> Error` | 宿主显式转发已提交的事实。对同一任务重复投递事实时复用原事件 ID。全部目标达成后沿用 F035 的 `COMPLETED` 状态。 |
| `hand_in_quest(quest_id) -> Error` | 目标达成后提交本轮交付记录。目标未达成返回 `ERR_BUSY`，已交付返回 `ERR_ALREADY_EXISTS`。宿主根据成功结果处理奖励。 |
| `quest_state(quest_id)`、`quest_progress(quest_id, objective_id)`、`quest_handed_in(quest_id)` | 查询目标达成状态、计数和本轮交付记录。未知任务为 `UNCONFIGURED`，关闭后为 `DISPOSED`。未知或已清除的目标进度为 0，交付记录为 `false`。 |

角色初始化前，写入返回 `ERR_UNCONFIGURED` 或结果码 `unconfigured`。关闭后返回 `ERR_UNAVAILABLE` 或结果码 `disposed`。现有组件的 API、通知和存档协议继续适用。宿主负责背包转移、施放后的效果、事实转发、任务奖励和存档。

`--suite=rpgkit` 的 `F044-A1-chain` 打印穿戴属性、增长后的属性和等级、技能施放结果、目标进度与交付状态。`F044-A2-unload` 逐一检查模块发布的服务名，并打印停机后旧入口及时间服务登记表的解析结果。
