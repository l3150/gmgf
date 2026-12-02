extends GmgfBTAction

var tick_count: int = 0
var reset_count: int = 0
var reset_calls: int = 0
var _label: String
var _results: Array[int]
var _log: Array[String]
var _cursor: int = 0


func _init(label: String, results: Array[int], log: Array[String]) -> void:
	super(_run_action)
	_label = label
	_results = results
	_log = log


func reset() -> void:
	reset_calls += 1
	super()


func _on_reset() -> void:
	reset_count += 1
	_cursor = 0
	_log.append("reset:%s" % _label)


func _run_action(_context: Dictionary) -> int:
	tick_count += 1
	_log.append(_label)
	var result: int = _results[_cursor]
	_cursor = mini(_cursor + 1, _results.size() - 1)
	return result
