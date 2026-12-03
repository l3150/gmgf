class_name GmgfEquipmentDefinition
extends GmgfItemDefinition
## 可穿戴的物品定义。加成是按属性 ID 登记的有限加算值。

@export var slot_type: StringName
@export var bonuses: Dictionary[StringName, float] = {}
