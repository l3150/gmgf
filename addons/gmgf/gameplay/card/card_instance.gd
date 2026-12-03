class_name GmgfCardInstance
extends RefCounted
## 一张运行时卡牌。同一定义的多张卡通过对象身份区分。

var _definition_id: StringName


func _init(id: StringName) -> void:
	_definition_id = id


func definition_id() -> StringName:
	return _definition_id
