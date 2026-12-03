class_name GmgfProgressionDefinition
extends Resource
## 宿主提供的累计经验曲线与各级新增属性加成。

@export var experience_thresholds: PackedInt64Array = PackedInt64Array([0])
@export var growth_by_level: Dictionary[int, Dictionary] = {}
