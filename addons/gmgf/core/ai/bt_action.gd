class_name GmgfBTAction
extends GmgfBTNode
## 执行注入的回调，并传播其行为树状态。

var _action: Callable


## 注入接收原黑板字典并返回 GmgfBTStatus 的同步回调。
func _init(action: Callable) -> void:
	_action = action


func _step(context: Dictionary, _child_status: int) -> Variant:
	if _action.is_valid():
		var result: Variant = _action.call(context)
		match result:
			GmgfBTStatus.SUCCESS, GmgfBTStatus.FAILURE, GmgfBTStatus.RUNNING:
				return result
	return GmgfBTStatus.FAILURE
