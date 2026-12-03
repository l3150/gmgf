extends GmgfInspectorPanel
## 在示例 Inspector 上补充已发布的 Phase 8 服务计数。

var _service_label: Label


func _init(model: GmgfInspectorModel) -> void:
	super(model)
	var surface: Panel = $Inspector
	var content: VBoxContainer = $Inspector/Content
	_service_label = _add_label(content, &"Services")
	_service_label.text = "服务 -"
	content.move_child(_service_label, 1)
	surface.size.y += _service_label.get_minimum_size().y + content.get_theme_constant("separation")


## 从宿主发布入口查询 Profile 声明的服务。同名声明只计一次。
func refresh_services(entry: GmgfStartResult.Entry, profile: GmgfProfile) -> void:
	var resolved: Dictionary[StringName, bool] = {}
	for module: GmgfModule in profile.modules:
		for service_name: String in module.provides:
			if service_name.begins_with("service.") and entry.get_service(service_name) != null:
				resolved[service_name] = true
	_service_label.text = "服务 %d" % resolved.size()
