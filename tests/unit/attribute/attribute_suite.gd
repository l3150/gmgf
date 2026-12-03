extends RefCounted


static func run(record: Callable) -> void:
	_check_calculation(record)
	_check_bounds(record)
	_check_restoration(record)
	_check_events(record)
	_check_disposal(record)
	_check_engine_boundary(record)


static func _check_calculation(record: Callable) -> void:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var replay: GmgfAttributeSet = GmgfAttributeSet.new()
	var definition: GmgfAttributeDefinition = _definition(&"power", 10.0)
	_expect(record, "F023-A1 声明后直接读取默认值", [attributes.declare(definition), attributes.get_value(&"power")], [OK, 10.0])
	replay.declare(definition)
	var modifiers: Array[Array] = [
		[&"z", GmgfAttributeSet.Operation.OVERRIDE, 40.0],
		[&"multiply.z", GmgfAttributeSet.Operation.MULTIPLY, 3.0],
		[&"add.z", GmgfAttributeSet.Operation.ADD, 3.0],
		[&"a", GmgfAttributeSet.Operation.OVERRIDE, 55.0],
		[&"multiply.a", GmgfAttributeSet.Operation.MULTIPLY, 2.0],
		[&"add.a", GmgfAttributeSet.Operation.ADD, 2.0],
	]
	var reversed: Array[Array] = modifiers.duplicate()
	reversed.reverse()
	_expect(record, "F023-A1 交错登记三类修改器", _apply_modifiers(attributes, modifiers), [OK, OK, OK, OK, OK, OK])
	_expect(record, "F023-A1 反序登记三类修改器", _apply_modifiers(replay, reversed), [OK, OK, OK, OK, OK, OK])
	var trace: Dictionary = attributes.explain(&"power")
	var steps: Array[Dictionary] = trace["steps"]
	var outcomes: Array[Array] = []
	for step: Dictionary in steps:
		outcomes.append([step["id"], step["operation"], step["amount"], step["result"]])
	_expect(record, "F023-A1 加算乘算覆盖及同类顺序", outcomes, [
		[&"add.a", 0, 2.0, 12.0], [&"add.z", 0, 3.0, 15.0],
		[&"multiply.a", 1, 2.0, 30.0], [&"multiply.z", 1, 3.0, 90.0],
		[&"a", 2, 55.0, 55.0], [&"z", 2, 40.0, 40.0],
	])
	_expect(record, "F023-A1 反序复算轨迹完全相同", replay.explain(&"power"), trace)
	_expect(record, "F023-A1 最后一个覆盖值获胜", attributes.get_value(&"power"), 40.0)
	steps[0]["result"] = -500.0
	_expect(record, "F023-A1 追踪副本与内部状态隔离", attributes.explain(&"power"), replay.explain(&"power"))
	var duplicate: Error = attributes.add_modifier(&"power", &"z", GmgfAttributeSet.Operation.ADD, 1.0)
	_expect(record, "F023-A1 拒绝重复修改器并保留数值", [duplicate, attributes.get_value(&"power")], [ERR_ALREADY_EXISTS, 40.0])
	attributes.remove_modifier(&"power", &"z")
	_expect(record, "F023-A1 两个实例共享定义但独立持有修改器", [attributes.get_value(&"power"), replay.get_value(&"power")], [55.0, 40.0])


static func _check_bounds(record: Callable) -> void:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var definition: GmgfAttributeDefinition = _definition(&"power", 10.0)
	attributes.declare(definition)
	var initial: Dictionary = attributes.explain(&"power")
	for bad_value: float in [-1.0, 101.0, INF, NAN]:
		var error: Error = attributes.set_base(&"power", bad_value)
		_expect(record, "F023-A2 越界基础值 input=%s" % bad_value, [error, attributes.explain(&"power")], [ERR_PARAMETER_RANGE_ERROR, initial])
	var override_error: Error = attributes.add_modifier(&"power", &"override", GmgfAttributeSet.Operation.OVERRIDE, 101.0)
	_expect(record, "F023-A2 越界覆盖值 input=101", [override_error, attributes.explain(&"power")], [ERR_PARAMETER_RANGE_ERROR, initial])
	_expect(record, "F023-A2 拒绝非有限乘数", attributes.add_modifier(&"power", &"bad", GmgfAttributeSet.Operation.MULTIPLY, INF), ERR_INVALID_PARAMETER)
	definition.minimum = 99.0
	_expect(record, "F023-A2 已声明的定义边界不受外部改动影响", attributes.explain(&"power"), initial)
	_expect(record, "F023-A2 默认值越界", attributes.declare(_definition(&"other", 101.0)), ERR_PARAMETER_RANGE_ERROR)
	_expect(record, "F023-A2 拒绝倒置区间", attributes.declare(_definition(&"other", 0.0, 1.0, 0.0)), ERR_INVALID_PARAMETER)
	_expect(record, "F023-A2 区间下端点可写", [attributes.set_base(&"power", 0.0), attributes.get_value(&"power")], [OK, 0.0])
	_expect(record, "F023-A2 区间上端点可写", [attributes.set_base(&"power", 100.0), attributes.get_value(&"power")], [OK, 100.0])
	attributes.add_modifier(&"power", &"add", GmgfAttributeSet.Operation.ADD, 50.0)
	_expect(record, "F023-A2 加成越界时保留钳制前后的数值", [attributes.explain(&"power")["unclamped_value"], attributes.get_value(&"power")], [150.0, 100.0])
	attributes.add_modifier(&"power", &"multiply.a", GmgfAttributeSet.Operation.MULTIPLY, -1.0e308)
	_expect(record, "F023-A2 乘算溢出时钳制到下限", [attributes.explain(&"power")["unclamped_value"], attributes.get_value(&"power")], [-INF, 0.0])
	attributes.add_modifier(&"power", &"multiply.z", GmgfAttributeSet.Operation.MULTIPLY, 0.0)
	_expect(record, "F023-A2 零乘数在溢出后仍产生零", attributes.explain(&"power")["unclamped_value"], 0.0)
	_expect(record, "F023-A2 未声明属性的写入被拒绝", attributes.set_base(&"other", 0.0), ERR_DOES_NOT_EXIST)


static func _check_restoration(record: Callable) -> void:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	attributes.declare(_definition(&"power", 0.1))
	attributes.declare(_definition(&"speed", 7.0))
	var original: Dictionary[StringName, float] = attributes.snapshot()
	var original_trace: Dictionary = attributes.explain(&"power")
	attributes.add_modifier(&"power", &"add", GmgfAttributeSet.Operation.ADD, 0.2)
	attributes.add_modifier(&"power", &"multiply", GmgfAttributeSet.Operation.MULTIPLY, 3.0)
	attributes.add_modifier(&"power", &"override", GmgfAttributeSet.Operation.OVERRIDE, 99.0)
	_expect(record, "F023-A3 修改只影响目标属性", attributes.snapshot(), {&"power": 99.0, &"speed": 7.0})
	_expect(record, "F023-A3 移除乘算仍保留覆盖值", [attributes.remove_modifier(&"power", &"multiply"), attributes.get_value(&"power")], [OK, 99.0])
	_expect(record, "F023-A3 移除覆盖后按基础值复算", [attributes.remove_modifier(&"power", &"override"), attributes.get_value(&"power")], [OK, 0.1 + 0.2])
	_expect(record, "F023-A3 移除最后一个修改器成功", attributes.remove_modifier(&"power", &"add"), OK)
	var restored: Dictionary[StringName, float] = attributes.snapshot()
	record.call(restored == original and var_to_bytes(restored) == var_to_bytes(original),
		"F023-A3 恢复后与原始快照逐字节相等 original=%s restored=%s bytes_equal=%s" % [
			original, restored, var_to_bytes(restored) == var_to_bytes(original),
		])
	_expect(record, "F023-A3 原始轨迹也完全恢复", attributes.explain(&"power"), original_trace)
	restored.clear()
	_expect(record, "F023-A3 快照副本不影响属性集", attributes.snapshot(), original)
	_expect(record, "F023-A3 重复移除返回错误", attributes.remove_modifier(&"power", &"add"), ERR_DOES_NOT_EXIST)


static func _check_events(record: Callable) -> void:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	var received: Array[Array] = []
	var observed: Array[Array] = []
	var token: int = attributes.subscribe_changed(func(event: GmgfEvent) -> void:
		var attribute_name: StringName = event.payload["attribute_name"]
		received.append([event.name, event.sequence, attribute_name, event.payload["old_value"], event.payload["new_value"]])
		observed.append([attributes.get_value(attribute_name), attributes.set_base(attribute_name, 50.0), attributes.dispose()])
	)
	attributes.declare(_definition(&"power", 10.0))
	_expect(record, "F023-A4 声明时无变化事件", received.size(), 0)
	_expect(record, "F023-A4 基础值写入成功", attributes.set_base(&"power", 20.0), OK)
	_expect(record, "F023-A4 一次变化仅一条含属性名和新旧值的事件", received,
		[[GmgfAttributeSet.VALUE_CHANGED, 1, &"power", 10.0, 20.0]])
	_expect(record, "F023-A4 回调读到已提交值且重入被拒", observed, [[20.0, ERR_BUSY, ERR_BUSY]])
	var repeat: Error = attributes.set_base(&"power", 20.0)
	var refused: Error = attributes.set_base(&"power", 120.0)
	var neutral: Error = attributes.add_modifier(&"power", &"neutral", GmgfAttributeSet.Operation.ADD, 0.0)
	_expect(record, "F023-A4 无效写入和派生值未变均无事件", [repeat, refused, neutral, received.size()], [OK, ERR_PARAMETER_RANGE_ERROR, OK, 1])
	attributes.add_modifier(&"power", &"override", GmgfAttributeSet.Operation.OVERRIDE, 30.0)
	attributes.set_base(&"power", 25.0)
	attributes.remove_modifier(&"power", &"override")
	_expect(record, "F023-A4 覆盖与移除各通知一次且遮蔽写入静默", received.slice(1), [
		[GmgfAttributeSet.VALUE_CHANGED, 2, &"power", 20.0, 30.0],
		[GmgfAttributeSet.VALUE_CHANGED, 3, &"power", 30.0, 25.0],
	])
	var disconnected: bool = attributes.unsubscribe_changed(token)
	var after_disconnect: Error = attributes.set_base(&"power", 26.0)
	_expect(record, "F023-A4 退订后可独立写入", [disconnected, after_disconnect, attributes.get_value(&"power"), received.size()], [true, OK, 26.0, 3])


static func _check_disposal(record: Callable) -> void:
	var attributes: GmgfAttributeSet = GmgfAttributeSet.new()
	attributes.declare(_definition(&"power", 10.0))
	attributes.add_modifier(&"power", &"bonus", GmgfAttributeSet.Operation.ADD, 3.0)
	var probe: WeakRef = _subscribe_retaining_callback(attributes)
	var held_before: bool = _is_alive(probe)
	_expect(record, "F023 释放可重复调用", [attributes.dispose(), attributes.dispose()], [OK, OK])
	var held_after: bool = _is_alive(probe)
	_expect(record, "F023 释放后断开订阅者捕获引用", [held_before, held_after], [true, false])
	var closed_value: float = attributes.get_value(&"power")
	record.call(is_nan(closed_value), "F023 释放后无派生值 value=%s" % closed_value)
	_expect(record, "F023 释放后状态清空", [attributes.snapshot(), attributes.explain(&"power")], [{}, {}])
	_expect(record, "F023 释放后禁止写入和订阅", [attributes.set_base(&"power", 8.0), attributes.subscribe_changed(func(_event: GmgfEvent) -> void: pass)], [ERR_UNAVAILABLE, 0])


static func _subscribe_retaining_callback(attributes: GmgfAttributeSet) -> WeakRef:
	var retained: RefCounted = RefCounted.new()
	attributes.subscribe_changed(func(_event: GmgfEvent) -> void: retained.get_instance_id())
	return weakref(retained)


static func _is_alive(probe: WeakRef) -> bool:
	# 临时强引用随本次探测返回而释放。
	return probe.get_ref() != null


static func _check_engine_boundary(record: Callable) -> void:
	var directory: String = "res://addons/gmgf/gameplay/attribute/"
	var scanned: PackedStringArray = []
	var hits: Array[String] = []
	for file: String in DirAccess.get_files_at(directory):
		if file.get_extension() != "gd":
			continue
		var source: String = FileAccess.get_file_as_string(directory + file)
		if source.is_empty():
			hits.append("%s:读取失败" % file)
		for denied: String in ["get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "res://"]:
			if source.contains(denied):
				hits.append("%s:%s" % [file, denied])
		scanned.append(file)
	record.call(scanned.has("attribute_definition.gd") and scanned.has("attribute_set.gd") and hits.is_empty(),
		"F023 静态检查引擎耦合 scanned=%s hits=%s" % [scanned, hits])


static func _apply_modifiers(attributes: GmgfAttributeSet, modifiers: Array[Array]) -> Array[Error]:
	var errors: Array[Error] = []
	for modifier: Array in modifiers:
		errors.append(attributes.add_modifier(&"power", modifier[0], modifier[1], modifier[2]))
	return errors


static func _definition(id: StringName, value: float, minimum: float = 0.0, maximum: float = 100.0) -> GmgfAttributeDefinition:
	var definition: GmgfAttributeDefinition = GmgfAttributeDefinition.new()
	definition.id = id
	definition.default_value = value
	definition.minimum = minimum
	definition.maximum = maximum
	return definition


static func _expect(record: Callable, observation: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s actual=%s expected=%s" % [observation, actual, expected])
