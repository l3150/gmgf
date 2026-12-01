extends SceneTree

const LifecycleSuite = preload("res://tests/unit/lifecycle/lifecycle_suite.gd")

var _failures: int = 0


func _initialize() -> void:
	LifecycleSuite.check_constructor_error(_record)
	quit(1 if _failures > 0 else 0)


func _record(condition: bool, observation: String) -> void:
	# Windows 的 OS.execute 可能用系统代码页解码，进程间只传 ASCII。
	var encoded: String = observation.to_utf8_buffer().hex_encode()
	if condition:
		print("P1-03-PASS ", encoded)
	else:
		_failures += 1
		print("P1-03-FAIL ", encoded)
