class_name GmgfProfileEditorModel
extends RefCounted
## 编辑调用方指定的 Profile，只有显式保存才写盘。

var _profile: GmgfProfile = GmgfProfile.new()


## 读取独立的 Profile。路径不存在或资源无效时保留现有编辑内容。
func open(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var loaded: GmgfProfile = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GmgfProfile
	if loaded == null:
		return ERR_FILE_UNRECOGNIZED
	_profile = loaded
	return OK


## 在声明序列末尾追加一个只读清单。
func install_module(module: GmgfModule) -> Error:
	if module == null or module.id.is_empty():
		return ERR_INVALID_PARAMETER
	if _module_index(module.id) >= 0:
		return ERR_ALREADY_EXISTS
	_profile.modules.append(module)
	return OK


## 移除清单，保留覆盖项以便调用方检查和清理。
func uninstall_module(module_id: String) -> Error:
	var index: int = _module_index(module_id)
	if index < 0:
		return ERR_DOES_NOT_EXIST
	_profile.modules.remove_at(index)
	return OK


func set_override(module_id: String, enabled: bool) -> Error:
	if _module_index(module_id) < 0:
		return ERR_INVALID_PARAMETER
	_profile.overrides[module_id] = enabled
	return OK


## 可清除卸载后残留的覆盖项。键已不存在时也返回 OK。
func clear_override(module_id: String) -> Error:
	_profile.overrides.erase(module_id)
	return OK


func set_profile_name(text: String) -> Error:
	_profile.name = text
	return OK


## 按 Profile 的声明顺序返回模块 ID 的副本。
func module_ids() -> Array[String]:
	var ids: Array[String] = []
	for module: GmgfModule in _profile.modules:
		if module != null:
			ids.append(module.id)
	return ids


func overrides() -> Dictionary:
	return _profile.overrides.duplicate(true)


## 列出无法匹配清单的覆盖键，方便调用方发现拼写错误和卸载残留。
func unknown_overrides() -> Array[String]:
	var unknown: Array[String] = []
	var ids: Array[String] = module_ids()
	for key: Variant in _profile.overrides:
		if not (key is String or key is StringName) or not ids.has(str(key)):
			unknown.append(str(key))
	unknown.sort()
	return unknown


func save(path: String) -> Error:
	return ResourceSaver.save(_profile, path)


func _module_index(module_id: String) -> int:
	for index: int in _profile.modules.size():
		var module: GmgfModule = _profile.modules[index]
		if module != null and module.id == module_id:
			return index
	return -1
