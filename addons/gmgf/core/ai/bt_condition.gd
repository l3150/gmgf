class_name GmgfBTCondition
extends GmgfBTNode
## 以调用方的条件回调判定 SUCCESS 或 FAILURE。

var _condition: Callable


## 注入接收原黑板字典并返回 bool 的同步回调。
func _init(condition: Callable) -> void:
	_condition = condition


func _step(context: Dictionary, _child_status: int) -> Variant:
	if _condition.is_valid() and is_same(_condition.call(context), true):
		return GmgfBTStatus.SUCCESS
	return GmgfBTStatus.FAILURE
