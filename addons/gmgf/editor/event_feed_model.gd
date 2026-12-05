class_name GmgfEventFeedModel
extends RefCounted
## 统计观察到的事件，把通过过滤且未暂停的事件写入 Inspector 时间线。

var _inspector: GmgfInspectorModel
var _counts: Dictionary[StringName, int] = {}
var _total: int = 0
var _filter: StringName = &""
var _paused: bool = false
var _filtered_out: int = 0
var _dropped: int = 0
var _latest_tick_us: int = 0


func _init(capacity: int = 200) -> void:
	_inspector = GmgfInspectorModel.new(capacity, _read_tick)


## 先统计所有事件，再按过滤、暂停的顺序决定是否入缓冲。
## 缺省时间戳沿用最近的逻辑时刻，查询不读取引擎时钟。
func record(topic: StringName, source: StringName, tick_us: int = -1) -> void:
	_total += 1
	_counts[topic] = _counts.get(topic, 0) + 1
	var tick: int = tick_us if tick_us >= 0 else _latest_tick_us
	_latest_tick_us = maxi(_latest_tick_us, tick)
	if not _matches(topic):
		_filtered_out += 1
		return
	if _paused:
		_dropped += 1
		return
	_inspector.record_event(topic, source, tick)


## 空主题恢复全量视图，并允许后续所有主题入缓冲。
func set_filter(topic: StringName) -> void:
	_filter = topic


func pause() -> void:
	_paused = true


func resume() -> void:
	_paused = false


func is_paused() -> bool:
	return _paused


## 按写入顺序返回符合当前过滤条件的缓冲记录副本。
func entries() -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	for entry: Dictionary in _inspector.timeline():
		if _matches(entry["topic"]):
			visible.append(entry)
	return visible


func topic_counts() -> Dictionary:
	return _counts.duplicate()


## Inspector 字段保留原义，另附所有观察量、可见量和两类未入缓冲量。
func snapshot() -> Dictionary:
	var state: Dictionary = _inspector.snapshot()
	state["total"] = _total
	state["filtered"] = entries().size()
	state["filtered_out"] = _filtered_out
	state["dropped"] = _dropped
	return state


func _matches(topic: StringName) -> bool:
	return _filter.is_empty() or topic == _filter


func _read_tick() -> int:
	return _latest_tick_us
