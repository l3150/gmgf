extends RefCounted


static func run(check: Callable) -> void:
	_check_values(check)
	_check_definitions_and_snapshot(check)
	_check_dispose(check)


static func _check_values(check: Callable) -> void:
	var settings: GmgfSettingsService = GmgfSettingsService.new()
	check.call(settings.declare(&"count", TYPE_INT, 3) == OK, "声明整数设置")
	check.call(settings.declare(&"enabled", TYPE_BOOL, true) == OK, "声明布尔设置")
	check.call(settings.declare(&"label", TYPE_STRING, "初始") == OK, "声明字符串设置")
	var default_value: Variant = settings.get(&"count")
	check.call(default_value is int and default_value == 3, "声明后 get 取得默认值 %s" % default_value)
	check.call(settings.get(&"enabled") == true and settings.get(&"label") == "初始", "各自的默认值可读")
	check.call(not settings.is_dirty(), "读取与声明不标脏")

	var float_error: Error = settings.set_value(&"count", 3.0)
	var bool_error: Error = settings.set_value(&"enabled", 1)
	var string_error: Error = settings.set_value(&"label", 8)
	check.call(float_error == ERR_INVALID_DATA, "int 拒绝 float，错误码=%d" % float_error)
	check.call(bool_error == ERR_INVALID_DATA, "bool 拒绝 int，错误码=%d" % bool_error)
	check.call(string_error == ERR_INVALID_DATA, "String 拒绝 int，错误码=%d" % string_error)
	check.call(settings.get(&"count") == 3 and not settings.is_dirty(), "类型拒绝保留当前值和脏标记")
	var before: int = settings.undeclared_reads()
	var missing: Variant = settings.get(&"missing")
	var missing_error: Error = settings.set_value(&"missing", 2)
	check.call(missing == null, "未声明键 get=%s" % str(missing))
	check.call(settings.undeclared_reads() == before + 1,
		"未声明读取计数 %d → %d" % [before, settings.undeclared_reads()])
	check.call(missing_error == ERR_DOES_NOT_EXIST, "未声明键 set_value 错误码=%d" % missing_error)
	check.call(settings.reset(&"missing") == ERR_DOES_NOT_EXIST, "重置未声明键被拒绝")

	var observed: Array[Dictionary] = []
	var callback: Callable = func(key: StringName, value: Variant) -> void:
		observed.append({
			"key": key, "value": value, "committed": settings.get(key), "dirty": settings.is_dirty(),
		})
	check.call(settings.on_changed(callback) == OK, "登记二参数变更回调")
	check.call(settings.on_changed(callback) == ERR_ALREADY_EXISTS, "相同回调不重复登记")
	check.call(settings.on_changed(Callable()) == ERR_INVALID_PARAMETER, "空回调被拒绝")
	check.call(settings.set_value(&"count", 8) == OK, "首次改值成功")
	check.call(settings.set_value(&"count", 8) == OK, "重复写同值成功")
	check.call(observed.size() == 1, "同值写两次后的回调次数=%d" % observed.size())
	check.call(observed == [{"key": &"count", "value": 8, "committed": 8, "dirty": true}],
		"回调读到已提交的值和脏标记")
	check.call(settings.is_dirty(), "改值后的 dirty=%s" % settings.is_dirty())
	settings.clear_dirty()
	check.call(not settings.is_dirty(), "清除后的 dirty=%s" % settings.is_dirty())
	check.call(settings.set_value(&"count", 8) == OK and not settings.is_dirty(), "同值写入保持干净")
	var reset_error: Error = settings.reset(&"count")
	var reset_value: Variant = settings.get(&"count")
	check.call(reset_error == OK and reset_value == 3, "reset 后值=%s" % reset_value)
	check.call(settings.is_dirty(), "reset 后 dirty=%s" % settings.is_dirty())
	check.call(observed.size() == 2, "恢复具体值时通知一次")
	settings.clear_dirty()
	check.call(settings.reset(&"count") == OK and settings.is_dirty(), "已是默认值也标脏")
	check.call(observed.size() == 2, "重置到同一个值无需再通知")

	var old_value: Variant = settings.get(&"count")
	var conflict: Error = settings.declare(&"count", TYPE_STRING, "冲突")
	var retained: Variant = settings.get(&"count")
	check.call(conflict == ERR_ALREADY_EXISTS and old_value == 3 and retained == 3,
		"冲突声明错误码=%d，两次 get=%s/%s" % [conflict, old_value, retained])
	check.call(settings.set_value(&"count", "拒绝") == ERR_INVALID_DATA, "冲突后仍拒绝字符串")
	check.call(settings.set_value(&"count", 12) == OK, "冲突后继续接受整数")
	check.call(settings.declare(&"count", TYPE_INT, 99) == OK and settings.get(&"count") == 12,
		"同类型声明保留当前值")
	check.call(settings.reset(&"count") == OK and settings.get(&"count") == 3, "同类型声明保留原默认值")
	settings.dispose()


static func _check_definitions_and_snapshot(check: Callable) -> void:
	var settings: GmgfSettingsService = GmgfSettingsService.new()
	var errors: Array[Dictionary] = settings.declare_all([
		{"key": &"count", "type": TYPE_INT, "default_value": 5},
		{"key": "bad_default", "type": TYPE_BOOL, "default_value": 0},
		{"key": "missing_default", "type": TYPE_NIL},
		{"key": "optional", "type": TYPE_NIL, "default_value": null},
		{"key": "nested", "type": TYPE_ARRAY, "default_value": [{"size": 1}]},
	])
	check.call(errors.size() == 2, "批量声明收集全部错误 %s" % [errors])
	check.call(errors == [
		{"index": 1, "key": &"bad_default", "error": ERR_INVALID_DATA},
		{"index": 2, "key": &"missing_default", "error": ERR_INVALID_PARAMETER},
	], "批量错误保留索引、键和错误码")
	check.call(settings.get(&"count") == 5 and settings.get(&"nested") == [{"size": 1}],
		"批量声明保留错误前后的合法项")
	var baseline: int = settings.undeclared_reads()
	check.call(settings.get(&"optional") == null and settings.undeclared_reads() == baseline,
		"已声明的 null 与漏读可区分")
	check.call(settings.declare(&"invalid", TYPE_MAX, 5) == ERR_INVALID_PARAMETER, "拒绝超出范围的 Variant 类型")
	check.call(settings.declare(&"", TYPE_INT, 5) == ERR_INVALID_PARAMETER, "拒绝空键")

	settings._values[&"internal_only"] = 42
	var saved: Dictionary = settings.snapshot()
	check.call(saved.size() == 3 and saved.has_all([&"count", &"optional", &"nested"]),
		"快照只有已声明键 %s" % [saved.keys()])
	check.call(not saved.has(&"internal_only"), "快照排除注入的未声明内部字段")
	saved[&"nested"][0]["size"] = 99
	check.call(settings.get(&"nested") == [{"size": 1}], "修改快照的嵌套容器不改变设置")
	var ignored: Array[StringName] = settings.apply({"count": 11, &"future": true, &"optional": 0})
	check.call(ignored == [&"future"], "apply 回报未知键 %s" % [ignored])
	check.call(settings.undeclared_reads() == baseline, "apply 跳过未知键且漏读计数仍=%d" % baseline)
	check.call(settings.get(&"count") == 11 and settings.is_dirty(), "apply 提交类型匹配的值并标脏")
	check.call(settings.get(&"optional") == null and settings.snapshot().size() == 3,
		"apply 保留类型不符的旧值和声明集合")

	check.call(settings.declare(&"script", TYPE_STRING, "设置值") == OK
		and settings.get_value(&"script") == "设置值", "显式读接口可访问与原生属性同名的设置")
	settings.dispose()


static func _check_dispose(check: Callable) -> void:
	var settings: GmgfSettingsService = GmgfSettingsService.new()
	var retained: Array[WeakRef] = _install_references(settings)
	check.call(retained.size() == 3 and retained.all(func(ref: WeakRef) -> bool: return ref.get_ref() != null),
		"释放前设置持有默认对象、当前对象和回调捕获对象")
	settings.dispose()
	check.call(retained.all(func(ref: WeakRef) -> bool: return ref.get_ref() == null),
		"释放后默认对象、当前对象和回调捕获对象均失去强引用")
	check.call(settings.snapshot().is_empty() and not settings.is_dirty() and settings.undeclared_reads() == 0,
		"释放后设置、脏标记和漏读计数都已清空")
	check.call(settings.set_value(&"object", null) == ERR_UNAVAILABLE
		and settings.declare(&"new", TYPE_INT, 0) == ERR_UNAVAILABLE, "已释放的设置拒绝写入和声明")
	settings.dispose()
	check.call(settings.snapshot().is_empty(), "重复释放设置安全")


static func _install_references(settings: GmgfSettingsService) -> Array[WeakRef]:
	var default_object: RefCounted = RefCounted.new()
	var current_object: RefCounted = RefCounted.new()
	var captured: RefCounted = RefCounted.new()
	settings.declare(&"object", TYPE_OBJECT, default_object)
	settings.set_value(&"object", current_object)
	settings.on_changed(func(_key: StringName, _value: Variant) -> void:
		captured.get_instance_id()
	)
	return [weakref(default_object), weakref(current_object), weakref(captured)]
