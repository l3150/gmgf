extends RefCounted


static func run(check: Callable) -> void:
	_check_replay(check)
	_check_bounds(check)
	_check_selection(check)
	_check_dispose(check)


static func _check_replay(check: Callable) -> void:
	var first: GmgfRandomService = GmgfRandomService.new(12345)
	var second: GmgfRandomService = GmgfRandomService.new(12345)
	var other: GmgfRandomService = GmgfRandomService.new(67890)
	var original: Array[int] = _dice(first, 100)
	var repeated: Array[int] = _dice(second, 100)
	var different: Array[int] = _dice(other, 100)
	print("svc_core 同种子前十个结果 %s | %s" % [original.slice(0, 10), repeated.slice(0, 10)])
	print("svc_core 不同种子前五个结果 %s | %s" % [original.slice(0, 5), different.slice(0, 5)])
	check.call(original == repeated, "相同种子的 100 次六面抽样结果一致")
	check.call(original.slice(0, 5) != different.slice(0, 5), "两个固定种子的前五个结果不同")
	check.call(second.replay(original), "整数记录可用于重放校验")
	check.call(not other.replay(original), "重放校验拒绝不同记录")
	check.call(second.replay_log() == original, "整数记录等于实际抽样结果")
	var copied_log: Array[int] = second.replay_log()
	copied_log.clear()
	check.call(second.replay(original), "修改导出的记录不影响服务")

	var saved: Dictionary = first.snapshot()
	var saved_draws: int = first.draws()
	var tail: Array[int] = _dice(first, 5)
	var tail_float: float = first.next_float()
	var tail_draws: int = first.draws()
	check.call(first.restore(saved) == OK, "快照恢复成功")
	check.call(first.draws() == saved_draws, "恢复快照后消耗计数回退")
	check.call(first.replay(original), "恢复快照后整数记录回退")
	var restored_tail: Array[int] = _dice(first, 5)
	print("svc_core 快照后五个结果 %s | %s" % [tail, restored_tail])
	check.call(tail == restored_tail, "恢复后连续五个整数逐项一致")
	check.call(tail_float == first.next_float(), "混合调用恢复后浮点结果一致")
	check.call(tail_draws == first.draws(), "重放后消耗计数相同")
	check.call(second.restore(saved) == OK and _dice(second, 5) == tail, "同版本另一实例可恢复快照")
	var before_bad: Dictionary = first.snapshot()
	check.call(first.restore({"seed": 0, "state": 0, "draws": 0, "results": ["坏值"]}) == ERR_INVALID_DATA,
		"带非法记录的快照被拒绝")
	check.call(first.snapshot() == before_bad, "非法快照保持当前状态")
	first.seed_with(12345)
	check.call(first.draws() == 0 and first.replay_log().is_empty(), "重新播种清空计数及记录")
	check.call(_dice(first, 100) == original, "重新播种重置序列")


static func _check_bounds(check: Callable) -> void:
	var service: GmgfRandomService = GmgfRandomService.new(8)
	var fixed: bool = true
	for index: int in 32:
		fixed = service.next_int(3, 3) == 3 and fixed
	check.call(fixed, "相等端点始终返回该端点")
	check.call(service.draws() == 0, "相等端点不消耗状态")
	var smallest: int = 100
	var largest: int = 0
	var seen: Dictionary[int, bool] = {}
	for index: int in 1000:
		var value: int = service.next_int(0, 100)
		smallest = mini(smallest, value)
		largest = maxi(largest, value)
		seen[value] = true
	print("svc_core 固定种子区间最小=%d 最大=%d 不同值=%d 覆盖>=90=%s" %
		[smallest, largest, seen.size(), seen.size() >= 90])
	check.call(smallest >= 0 and largest <= 100, "1000 次整数均处在闭区间内")
	check.call(seen.size() >= 90, "固定种子区间覆盖至少 90 个不同值")
	check.call(seen.has(0) and seen.has(100), "固定序列实际触及两个端点")
	var reversed: int = service.next_int(17, 11)
	check.call(reversed >= 11 and reversed <= 17, "倒序整数端点自动交换")

	var words: GmgfRandomService = GmgfRandomService.new(8)
	words.next_int(0, 7)
	words.next_int(0, 0x1ffffffff)
	words.next_int(-9223372036854775807 - 1, 9223372036854775807)
	var unit: float = words.next_float()
	print("svc_core 消耗计数 单字=1 双字=2 全宽=2 浮点=1 实际=%d" % words.draws())
	check.call(words.draws() == 6, "单字、双字、全宽及浮点抽样按实际消耗计数")
	check.call(unit >= 0.0 and unit < 1.0, "随机浮点位于半开区间")
	var state: Dictionary = {"seed": 0, "state": 0, "draws": 0, "results": []}
	var native: RandomNumberGenerator = RandomNumberGenerator.new()
	native.seed = 8
	state["seed"] = native.seed
	state["state"] = native.state
	words.restore(state)
	var expected_words: int = 0
	for index: int in 128:
		var bits: int = 7
		while bits > 5:
			bits = native.randi() & 7
			expected_words += 1
		words.next_int(1, 6)
	check.call(words.draws() == expected_words and expected_words > 128,
		"拒绝采样消耗与原生随机状态逐字推进一致")
	check.call(words.snapshot()["state"] == native.state, "消耗计数与真实 RNG 状态一致")


static func _check_selection(check: Callable) -> void:
	var service: GmgfRandomService = GmgfRandomService.new(100)
	check.call(not service.chance(0.0) and service.chance(1.0), "概率端点返回确定结果")
	check.call(service.draws() == 0, "概率端点不消耗状态")
	var saved: Dictionary = service.snapshot()
	var chance_sample: float = service.next_float()
	service.restore(saved)
	check.call(service.chance(0.25) == (chance_sample < 0.25), "概率抽样按单位样本判定")
	check.call(service.range_float(2.5, 2.5) == 2.5, "浮点相同端点返回端点")
	var range_sample: float = service.range_float(5.0, -2.0)
	check.call(range_sample >= -2.0 and range_sample <= 5.0, "浮点倒序区间返回范围内样本")
	var before: int = service.draws()
	check.call(service.pick([]) == null, "空数组选择返回 null")
	check.call(service.pick(["唯一"]) == "唯一", "单项数组返回唯一值")
	var choices: Array[String] = ["第一项", "第二项"]
	check.call(choices.has(service.pick(choices)), "返回的元素属于输入数组")
	check.call(service.draws() == before + 1, "空数组和单元素无消耗，两元素选择消耗一字")
	before = service.draws()
	check.call(service.pick_weighted([{"value": "零", "weight": 0}, {"value": "空", "weight": 0}]) == null,
		"全零权重返回 null")
	check.call(service.pick_weighted([]) == null, "空权重表返回 null")
	check.call(service.draws() == before, "无正权重不消耗状态")
	check.call(service.pick_weighted([{"value": "跳过", "weight": 0}, {"value": "保留", "weight": 2}]) == "保留",
		"混入零权重时只从正权重中选择")
	check.call(service.pick_weighted([{"value": "跳过", "weight": INF}, {"value": "保留", "weight": 1}]) == "保留",
		"无效权重不会压过有效权重")
	var entries: Array[Dictionary] = [{"value": "甲", "weight": 1}, {"value": "乙", "weight": 3}]
	var first_count: int = 0
	var second_count: int = 0
	for index: int in 10000:
		match service.pick_weighted(entries):
			"甲": first_count += 1
			"乙": second_count += 1
	var first_rate: float = first_count / 10000.0
	var second_rate: float = second_count / 10000.0
	print("svc_core [1,3] 权重比例 %.2f%% / %.2f%%，容差 ±3 个百分点" %
		[first_rate * 100.0, second_rate * 100.0])
	check.call(absf(first_rate - 0.25) <= 0.03 and absf(second_rate - 0.75) <= 0.03,
		"10000 次加权选择比例分别在 25% 与 75% 的 ±3 个百分点内")
	check.call(first_count + second_count == 10000, "所有加权结果来自有效项")


static func _check_dispose(check: Callable) -> void:
	var service: GmgfRandomService = GmgfRandomService.new()
	service.next_int(0, 1)
	var rng_ref: WeakRef = weakref(service.get("_rng"))
	check.call(rng_ref.get_ref() is RandomNumberGenerator, "释放前服务持有独立 RNG")
	var saved: Dictionary = service.snapshot()
	service.dispose()
	service.dispose()
	check.call(rng_ref.get_ref() == null, "释放后 RNG 引用已回收")
	check.call(service.snapshot().is_empty() and service.replay_log().is_empty() and service.draws() == 0,
		"释放后快照和记录不可用")
	check.call(service.restore(saved) == ERR_UNAVAILABLE, "释放后无法重新填入随机状态")


static func _dice(service: GmgfRandomService, size: int) -> Array[int]:
	var values: Array[int] = []
	for index: int in size:
		values.append(service.next_int(1, 6))
	return values
