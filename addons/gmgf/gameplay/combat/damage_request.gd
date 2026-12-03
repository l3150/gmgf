class_name GmgfDamageRequest
extends RefCounted
## 调用方提供的命中输入、基础伤害与稳定来源／目标 ID。

var source_id: StringName
var target_id: StringName
var base_damage: float
var hit: bool


func _init(source: StringName, target: StringName, amount: float, did_hit: bool) -> void:
	source_id = source
	target_id = target
	base_damage = amount
	hit = did_hit
