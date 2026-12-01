extends GmgfModule

static var construction_count: int = 0


func _init() -> void:
	construction_count += 1
