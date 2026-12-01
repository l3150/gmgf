extends Node

@export var value: int = -1

var order: Array[String] = []


func _ready() -> void:
	order.append("ready")
