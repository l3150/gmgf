class_name GmgfFeatureConfig
extends RefCounted
## 单次装配的布尔开关快照，支持独立的运行期覆盖。

var _profile_flags: Dictionary
var _runtime_flags: Dictionary[StringName, bool] = {}


## 复制启动期配置，忽略其中的非布尔值。
func _init(profile_flags: Dictionary = {}) -> void:
	_profile_flags = profile_flags.duplicate()


## 按运行期、Profile、调用方默认值的顺序读取。
func get_flag(name: StringName, default_value: bool = false) -> bool:
	if _runtime_flags.has(name):
		return _runtime_flags[name]
	var profile_value: Variant = _profile_flags.get(name)
	return profile_value if profile_value is bool else default_value


## 设置本实例的运行期值，后续查询立即生效。
func set_override(name: StringName, value: bool) -> void:
	_runtime_flags[name] = value


## 返回当前值的来源。
func source_of(name: StringName) -> StringName:
	if _runtime_flags.has(name):
		return &"runtime"
	return &"profile" if _profile_flags.get(name) is bool else &"default"
