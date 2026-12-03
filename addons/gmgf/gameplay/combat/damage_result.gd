class_name GmgfDamageResult
extends RefCounted
## 一次结算的值数据，含已到达的阶段和失败原因。

enum Stage { NONE, HIT, CALCULATE, MODIFY, APPLY }

var status: Error = OK
var reason: StringName
var stopped_stage: Stage = Stage.NONE
var source_id: StringName
var target_id: StringName
var base_damage: float
var stage_values: Dictionary[StringName, Variant] = {}


## 返回完整的值快照，可比较两次结算或作为事件载荷。
func snapshot() -> Dictionary:
	return {
		"status": status,
		"reason": reason,
		"stopped_stage": stopped_stage,
		"source_id": source_id,
		"target_id": target_id,
		"base_damage": base_damage,
		"stage_values": stage_values.duplicate(true),
	}
