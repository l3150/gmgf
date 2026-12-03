class_name GmgfAbilityDefinition
extends Resource
## 可共享的施放配置。余额与冷却由每个施放者独立持有。

@export var id: StringName
@export var cooldown_seconds: float = 0.0
@export var requires_target: bool = false
@export var costs: Dictionary[StringName, int] = {}
