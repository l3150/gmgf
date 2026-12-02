extends GmgfBTNode

var _continue_on: int
var _cursor: int = 0


func _init(children: Array[GmgfBTNode], continue_on: int) -> void:
	super(children)
	_continue_on = continue_on


func _step(_context: Dictionary, child_status: int) -> Variant:
	if child_status == _continue_on:
		_cursor += 1
	elif child_status != _NO_CHILD_RESULT:
		if child_status != GmgfBTStatus.RUNNING:
			_cursor = 0
		return child_status
	if _cursor == _children.size():
		_cursor = 0
		return _continue_on
	return _children[_cursor]


func _on_reset() -> void:
	_cursor = 0
