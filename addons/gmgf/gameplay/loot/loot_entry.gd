class_name GmgfLootEntry
extends Resource
## 掉落条目定义。必掉条目忽略权重，可选条目的零权重表示禁用。

@export var item: GmgfItemDefinition
@export var quantity: int = 1
@export var guaranteed: bool = false
@export var weight: float = 1.0
