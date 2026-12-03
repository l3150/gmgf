class_name GmgfRecipeDefinition
extends Resource
## 一次制作所需的材料与产出。由宿主提供并在调用期间只读。

@export var ingredients: Dictionary[StringName, int] = {}
@export var product_id: StringName
@export var product_quantity: int = 1
