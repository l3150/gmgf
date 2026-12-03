extends RefCounted

const TOLERANCE: float = 0.000001


static func run(check: Callable) -> void:
	_check_axis(check)
	_check_bindings(check)
	_check_snapshots(check)


static func _check_axis(check: Callable) -> void:
	var service: GmgfInputService = GmgfInputService.new()
	check.call(service.bind(&"horizontal", [&"left", &"right"]).is_empty(), "双键绑定无冲突")
	var bindings: Dictionary = service.snapshot()
	check.call(bindings.get(&"horizontal") == [&"left", &"right"], "动作保持两个键的顺序")
	var deadzone: float = 0.2
	var expected: float = (0.5 - deadzone) / (1.0 - deadzone)
	_check_axis_value(check, service, 0.1, deadzone, 0.0)
	_check_axis_value(check, service, deadzone, deadzone, 0.0)
	_check_axis_value(check, service, 0.5, deadzone, expected)
	_check_axis_value(check, service, -0.5, deadzone, -expected)
	_check_axis_value(check, service, 0.5, 0.0, 0.5)
	_check_axis_value(check, service, -0.5, 0.0, -0.5)
	_check_axis_value(check, service, 1.0, deadzone, 1.0)
	_check_axis_value(check, service, 1.0, 1.0, 0.0)
	_check_axis_value(check, service, 0.5, -0.2, 0.5)
	check.call(service.axis(&"horizontal", INF) == 0.0, "非有限输入返回零")
	check.call(service.axis(&"horizontal", 0.5, NAN) == 0.0, "非有限死区返回零")
	check.call(absf(service.axis(&"horizontal", 0.5) - expected) <= TOLERANCE, "轴计算默认死区为 0.2")
	check.call(service.axis(&"unbound", 0.5, deadzone) == service.axis(&"horizontal", 0.5, deadzone),
		"轴值与动作绑定无关")
	check.call(service.snapshot() == bindings, "轴查询保持绑定表")

	var both: float = service.combine_axis(1.0, 1.0)
	check.call(both == 0.0, "combine_axis pos=1.0 neg=1.0 output=%.9f" % both)
	check.call(service.combine_axis(1.0, 0.0, deadzone) == 1.0, "仅正方向合成为 1")
	check.call(service.combine_axis(0.0, 1.0, deadzone) == -1.0, "仅负方向合成为 -1")
	check.call(absf(service.combine_axis(0.75, 0.25, deadzone) - expected) <= TOLERANCE,
		"相减后才应用死区归一化")


static func _check_axis_value(check: Callable, service: GmgfInputService, raw: float, deadzone: float, expected: float) -> void:
	var actual: float = service.axis(&"horizontal", raw, deadzone)
	check.call(absf(actual - expected) <= TOLERANCE,
		"axis raw=%.3f deadzone=%.3f output=%.9f expected=%.9f tolerance=1e-6"
		% [raw, deadzone, actual, expected])


static func _check_bindings(check: Callable) -> void:
	var service: GmgfInputService = GmgfInputService.new()
	var keys: Array[StringName] = [&"k1", &"k2", &"k1"]
	check.call(service.bind(&"first", keys).is_empty(), "首次绑定无冲突")
	keys.clear()
	check.call(service.snapshot()[&"first"] == [&"k1", &"k2"], "复制键数组并去重")
	var overlap: Array[Dictionary] = service.bind(&"second", [&"k1", &"k3"])
	check.call(overlap == [{&"action": &"first", &"key": &"k1"}], "bind 返回其他动作中已占用的对应键")
	var all_conflicts: Array[Dictionary] = service.conflicts()
	check.call(all_conflicts == [
		{&"action": &"first", &"key": &"k1"},
		{&"action": &"second", &"key": &"k1"},
	], "conflicts() = %s" % str(all_conflicts))
	var before: Dictionary = service.snapshot()
	var occupied: Error = service.rebind(&"first", &"k2", &"k3")
	check.call(occupied == ERR_ALREADY_EXISTS, "rebind 到已占用键 error=%d" % occupied)
	check.call(service.snapshot() == before, "占用冲突后整个映射保持不变")
	check.call(service.rebind(&"first", &"k2", &"k1") == ERR_ALREADY_EXISTS, "拒绝同一动作的重复绑定")
	check.call(service.rebind(&"first", &"k2", &"k2") == OK and service.snapshot() == before,
		"重绑到自身保留当前映射")
	var absent: Error = service.rebind(&"first", &"missing", &"k4")
	check.call(absent == ERR_DOES_NOT_EXIST, "rebind 的旧键缺失 error=%d" % absent)
	check.call(service.rebind(&"unknown", &"k2", &"k4") == ERR_DOES_NOT_EXIST, "未知动作没有旧键")
	check.call(service.rebind(&"first", &"k2", &"") == ERR_INVALID_PARAMETER, "拒绝空的新键")
	check.call(service.rebind(&"first", &"k1", &"k4") == OK, "可以将共用键重绑到空闲键")
	check.call(service.snapshot()[&"first"] == [&"k4", &"k2"], "重绑保持键在动作内的位置")
	check.call(service.conflicts().is_empty(), "重绑后全表冲突消失")
	check.call(service.bind(&"first", [&"k5"]).is_empty(), "再次绑定替换整个键数组")
	check.call(service.snapshot()[&"first"] == [&"k5"], "旧键已由替换移除")
	service.unbind_key(&"second", &"k1")
	check.call(service.snapshot()[&"second"] == [&"k3"], "删除单个键保留同动作其他键")
	service.unbind_key(&"second", &"k3")
	check.call(not service.snapshot().has(&"second"), "删除最后一个键时移除动作")
	service.unbind(&"first")
	check.call(service.snapshot().is_empty(), "解除动作的所有绑定")


static func _check_snapshots(check: Callable) -> void:
	var service: GmgfInputService = GmgfInputService.new()
	service.bind(&"first", [&"k1", &"k2"])
	service.bind(&"second", [&"k1"])
	var pressed: Dictionary = {"k2": true}
	check.call(service.is_pressed(&"first", pressed), "外部快照中的第二绑定键可触发动作")
	check.call(not service.is_pressed(&"second", pressed), "其他动作的键并未按下")
	pressed.clear()
	var missing: bool = service.is_pressed(&"first", pressed)
	check.call(not missing, "外部快照缺少绑定键 is_pressed=%s" % str(missing))
	check.call(not service.is_pressed(&"first", {&"k1": false}), "显式 false 表示未按下")
	check.call(not service.is_pressed(&"first", {&"k1": 1}), "拒绝非布尔状态")
	check.call(not service.is_pressed(&"unknown", {&"k1": true}), "未知动作无法触发")

	var saved: Dictionary = service.snapshot()
	var restored: GmgfInputService = GmgfInputService.new()
	restored.bind(&"obsolete", [&"k3"])
	check.call(restored.apply(saved) == OK, "应用快照成功")
	var actual: Dictionary = restored.snapshot()
	var differences: int = 0
	for action: Variant in saved:
		if actual.get(action) != saved[action]:
			differences += 1
	for action: Variant in actual:
		if not saved.has(action):
			differences += 1
	check.call(differences == 0, "snapshot/apply 前后差异 = %d" % differences)
	check.call(restored.conflicts() == service.conflicts(), "恢复保留合法的跨动作冲突")
	check.call(not restored.is_pressed(&"first", {}), "快照仅含绑定，按下状态仍由本次调用提供")

	var decoded: Variant = JSON.parse_string(JSON.stringify(saved))
	check.call(decoded is Dictionary and restored.apply(decoded) == OK, "可应用 JSON 解码得到的文本 ID 和数组")
	check.call(restored.snapshot() == saved, "JSON 往返恢复原绑定")
	saved[&"first"].clear()
	saved.erase(&"second")
	check.call(restored.snapshot() == actual, "恢复时复制调用方字典及内部按键数组")
	check.call(service.snapshot() == actual, "导出的字典及按键数组可由调用方独立修改")
	var malformed: Dictionary = {&"valid_first": [&"k4"], &"malformed": [RefCounted.new()]}
	check.call(restored.apply(malformed) == ERR_INVALID_DATA, "拒绝包含非按键 ID 的快照")
	check.call(restored.snapshot() == actual, "后续动作解析失败时保留整个原表")
	check.call(restored.apply({&"first": [&"k1", &"k1"]}) == ERR_INVALID_DATA, "拒绝同动作内重复绑定")
	check.call(restored.apply({}) == OK and restored.snapshot().is_empty(), "空快照清空绑定")
	service.dispose()
	service.dispose()
	check.call(service.snapshot().is_empty() and service.conflicts().is_empty(), "重复释放后不再持有绑定")
	check.call(service.apply(actual) == ERR_UNAVAILABLE, "释放后拒绝恢复绑定")
	check.call(service.bind(&"first", [&"k1"]).is_empty() and service.snapshot().is_empty(), "释放后不再接受绑定")
