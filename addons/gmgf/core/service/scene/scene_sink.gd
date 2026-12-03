class_name GmgfSceneSink
extends RefCounted
## 宿主实现的场景过渡动作接口。

## 交换失败时向当前过渡回传原因。
signal swap_failed(reason: StringName)


## 设置场景可见度，0 为隐藏，1 为完全可见。
func fade(_alpha: float) -> void:
	pass


## 执行一次目标交换。失败时调用 on_swap_failed。
func swap_scene(_target: StringName) -> void:
	pass


## 报告正在交换的目标失败，原样传回原因。
func on_swap_failed(reason: StringName) -> void:
	swap_failed.emit(reason)
