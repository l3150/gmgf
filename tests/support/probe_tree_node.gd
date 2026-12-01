extends Node

var order: Array[String] = []


func _ready() -> void:
	order.append("%s_ready" % name)
