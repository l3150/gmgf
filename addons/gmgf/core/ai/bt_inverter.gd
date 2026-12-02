class_name GmgfBTInverter
extends GmgfBTNode
## 交换子节点的 SUCCESS 和 FAILURE，透传 RUNNING。

## 创建包裹一个子节点的反转器。
func _init(child: GmgfBTNode) -> void:
	super([child])


func _step(_context: Dictionary, child_status: int) -> Variant:
	match child_status:
		_NO_CHILD_RESULT:
			return _children[0]
		GmgfBTStatus.SUCCESS:
			return GmgfBTStatus.FAILURE
		GmgfBTStatus.FAILURE:
			return GmgfBTStatus.SUCCESS
		_:
			return child_status
