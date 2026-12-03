class_name GmgfInspectorPanel
extends CanvasLayer
## 将调用方提供的 Inspector 读数显示在运行窗口上。

const _ROW_COUNT: int = 5

var _read_snapshot: Callable
var _read_timeline: Callable
var _modules: Label
var _eps: Label
var _errors: Label
var _services: Label
var _timeline_title: Label
var _rows: Array[Label] = []


## 构造面板，可在入树前绑定或留空。
func _init(model: GmgfInspectorModel = null) -> void:
	var panel: Panel = Panel.new()
	panel.name = &"Inspector"
	panel.position = Vector2(16, 16)
	panel.size = Vector2(430, 280)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)

	var content: VBoxContainer = VBoxContainer.new()
	content.name = &"Content"
	content.position = Vector2(14, 12)
	content.size.x = 402
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(content)
	_modules = _add_label(content, &"Modules")
	_eps = _add_label(content, &"EventsPerSecond")
	_errors = _add_label(content, &"Errors")
	_services = _add_label(content, &"Services")
	_timeline_title = _add_label(content, &"TimelineTitle")

	var timeline_rows: VBoxContainer = VBoxContainer.new()
	timeline_rows.name = &"TimelineRows"
	timeline_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(timeline_rows)
	for index: int in range(_ROW_COUNT):
		_rows.append(_add_label(timeline_rows, StringName("Event%d" % (index + 1))))
	bind(model)


## 绑定查询并立即刷新。调用方在绑定期间拥有 model，传 null 可解除绑定。
func bind(model: GmgfInspectorModel) -> void:
	_read_snapshot = model.snapshot if model != null else Callable()
	_read_timeline = model.timeline if model != null else Callable()
	refresh()


## 刷新统计文字，并按记录顺序显示最近五条。由调用方决定刷新时机。
func refresh() -> void:
	var stats: Dictionary = {}
	var entries: Array[Dictionary] = []
	if _read_snapshot.is_valid():
		stats = _read_snapshot.call()
		entries = _read_timeline.call()
	_modules.text = "运行模块  %s" % stats.get("modules", "-")
	_eps.text = "事件每秒  %s" % stats.get("eps", "-")
	_errors.text = "异常  %s" % stats.get("errors", "-")
	_services.text = "服务  %s" % stats.get("services", "-")
	_timeline_title.text = "事件追踪  -" if stats.is_empty() else "事件追踪"

	var start: int = maxi(0, entries.size() - _ROW_COUNT)
	for row: Label in _rows:
		row.text = ""
	for index: int in range(start, entries.size()):
		var entry: Dictionary = entries[index]
		_rows[index - start].text = "%d  %s  %s" % [entry["seq"], entry["topic"], entry["source"]]


func _add_label(parent: Control, label_name: StringName) -> Label:
	var label: Label = Label.new()
	label.name = label_name
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
