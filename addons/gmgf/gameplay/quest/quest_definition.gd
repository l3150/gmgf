class_name GmgfQuestDefinition
extends Resource
## A quest completes when all of its objectives reach their targets.

@export var id: StringName = &""
@export var repeatable: bool = false
@export var objectives: Array[GmgfQuestObjectiveDefinition] = []
