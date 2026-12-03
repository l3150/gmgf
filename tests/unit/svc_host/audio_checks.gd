extends RefCounted

const RecordingSink = preload("res://tests/support/svc_host_fixtures/recording_audio_sink.gd")
const BUS: StringName = &"master"


static func run(check: Callable) -> void:
	_check_voices(check)
	_check_budget_change(check)
	_check_volume_and_fades(check)
	_check_dispose(check)


static func _check_voices(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var audio: GmgfAudioService = GmgfAudioService.new(sink)
	check.call(audio.set_budget(2) == OK, "设置声道预算为 2")
	check.call(audio.play_oneshot(&"one", 1) == {"ok": true, "preempted": &""}, "首个请求进入空声道")
	check.call(audio.play_oneshot(&"two", 1).ok, "第二个同级请求还有空声道")
	var rejected: Dictionary = audio.play_oneshot(&"three", 1)
	check.call(rejected == {"ok": false, "preempted": &""}, "第三个同级请求 ok=%s" % rejected.ok)
	check.call(audio.active_voices().size() == 2, "第三个同级请求后声道数量为 2")
	check.call(sink.calls == [[&"play", &"one"], [&"play", &"two"]], "预算满时调用=%s" % str(sink.calls))
	check.call(audio.preemptions() == 0, "拒绝请求后抢占计数为 0")
	var snapshot: Array[Dictionary] = audio.active_voices()
	check.call(snapshot == [
		{"id": &"one", "priority": 1, "seq": 1},
		{"id": &"two", "priority": 1, "seq": 2},
	], "快照含 ID、优先级和接纳顺序")
	snapshot[0].priority = 99
	snapshot.clear()
	check.call(audio.active_voices().size() == 2 and audio.active_voices()[0].priority == 1,
		"修改快照数组和元素无法改动声道")

	check.call(audio.play_oneshot(&"middle", 2).preempted == &"one", "最低优先级并列时，先接纳的声道被抢占")
	sink.calls.clear()
	var higher: Dictionary = audio.play_oneshot(&"high", 5)
	check.call(higher == {"ok": true, "preempted": &"two"}, "优先级 5 抢占优先级 1 的声道")
	check.call(sink.calls == [[&"stop", &"two"], [&"play", &"high"]], "抢占调用=%s" % str(sink.calls))
	check.call(audio.active_voices() == [
		{"id": &"middle", "priority": 2, "seq": 3},
		{"id": &"high", "priority": 5, "seq": 4},
	], "抢占后保留优先级 2，拒绝请求未消耗接纳序号")
	var before: int = audio.preemptions()
	sink.calls.clear()
	var equal_priority: Dictionary = audio.play_oneshot(&"equal", 2)
	check.call(equal_priority.ok == false and audio.preemptions() == before and before == 2,
		"满预算时同级请求 ok=%s preemptions=%d→%d" % [equal_priority.ok, before, audio.preemptions()])
	check.call(sink.calls.is_empty(), "同级拒绝没有 sink 调用")
	audio.stop_all()
	check.call(audio.active_voices().is_empty(), "stop_all 后声道为空")
	check.call(sink.calls == [[&"stop", &"middle"], [&"stop", &"high"]],
		"stop_all 的 %d 次调用=%s" % [sink.calls.size(), str(sink.calls)])
	audio.stop_all()
	check.call(sink.calls.size() == 2, "重复 stop_all 不重复停止")


static func _check_budget_change(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var audio: GmgfAudioService = GmgfAudioService.new(sink)
	check.call(audio.play_oneshot(&"initial", -1).ok, "默认预算下可接纳负优先级")
	check.call(audio.play_oneshot(&"blocked", -2).ok == false, "默认预算为一个声道")
	check.call(audio.set_budget(0) == ERR_INVALID_PARAMETER, "预算 0 被拒")
	check.call(audio.set_budget(-1) == ERR_INVALID_PARAMETER, "负预算被拒")
	check.call(audio.active_voices().size() == 1 and sink.calls == [[&"play", &"initial"]],
		"无效预算保留现有声道和命令")
	check.call(audio.play_oneshot(&"still_blocked", -1).ok == false, "无效预算保留原容量")
	check.call(audio.set_budget(2) == OK and audio.play_oneshot(&"next", 1).ok, "扩大预算后可填入新空位")
	sink.calls.clear()
	check.call(audio.set_budget(1) == OK, "预算缩至 1")
	check.call(audio.active_voices().size() == 1 and audio.active_voices()[0].id == &"next",
		"缩减预算后立即保留高优先级声道")
	check.call(sink.calls == [[&"stop", &"initial"]] and audio.preemptions() == 0,
		"缩减预算停止低优先级声道，未产生播放抢占")
	sink.calls.clear()
	var incoming: Dictionary = audio.play_oneshot(&"urgent", 2)
	check.call(incoming.ok and incoming.preempted == &"next" and audio.preemptions() == 1,
		"预算 1 时新请求立即抢占，ok=%s preempted=%s" % [incoming.ok, incoming.preempted])
	check.call(sink.calls == [[&"stop", &"next"], [&"play", &"urgent"]],
		"预算 1 的抢占调用=%s" % str(sink.calls))
	var no_sink: GmgfAudioService = GmgfAudioService.new()
	var accepted: Dictionary = no_sink.play_oneshot(&"virtual")
	check.call(accepted.ok and no_sink.active_voices().size() == 1,
		"无 sink 播放 ok=%s active_voices.size=%d" % [accepted.ok, no_sink.active_voices().size()])
	check.call(no_sink.play_oneshot(&"virtual_next", 1).preempted == &"virtual" and no_sink.preemptions() == 1,
		"无 sink 时仍能判断和记录抢占")
	no_sink.stop_all()
	check.call(no_sink.active_voices().is_empty(), "无 sink 时可停止所有声道")


static func _check_volume_and_fades(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var audio: GmgfAudioService = GmgfAudioService.new(sink)
	check.call(audio.set_bus_volume(BUS, 0.5) == OK, "总线接受 0.5 的音量")
	check.call(sink.calls == [[&"set_volume", BUS, 0.5]], "总线音量调用=%s" % str(sink.calls))
	var too_loud: Error = audio.set_bus_volume(BUS, 1.5)
	check.call(too_loud == ERR_INVALID_PARAMETER, "音量 1.5 被拒 error=%d" % too_loud)
	check.call(audio.set_bus_volume(BUS, -0.1) == ERR_INVALID_PARAMETER, "负音量被拒")
	check.call(audio.set_bus_volume(BUS, NAN) == ERR_INVALID_PARAMETER, "非有限音量被拒")
	check.call(audio.set_bus_volume(&"", 0.5) == ERR_INVALID_PARAMETER, "空总线被拒")
	check.call(sink.calls.size() == 1, "无效音量无 sink 副作用")
	check.call(audio.fade(BUS, 2.0, 0.5) == 0, "越界渐变目标返回无效句柄")
	check.call(audio.fade(BUS, 0.0, -0.5) == 0, "负渐变时长返回无效句柄")
	check.call(audio.fade(BUS, 0.0, INF) == 0, "非有限渐变时长返回无效句柄")
	sink.calls.clear()
	var handle: int = audio.fade(BUS, 0.0, 0.5)
	check.call(handle > 0 and sink.calls.is_empty(), "计划渐变返回句柄，等待 tick")
	audio.tick(0.0)
	audio.tick(-0.1)
	audio.tick(NAN)
	check.call(sink.calls.is_empty(), "零、负数和非有限步长不推进渐变")
	for step: int in range(5):
		audio.tick(0.1)
	var expected: Array[float] = [0.4, 0.3, 0.2, 0.1, 0.0]
	var values: Array[float] = []
	for call: Array in sink.calls:
		if call.size() == 3 and call[0] == &"set_volume" and call[1] == BUS:
			values.append(call[2])
	check.call(values.size() == 5 and values.size() == sink.calls.size(),
		"五步渐变的音量值=%s" % str(values))
	for index: int in range(values.size()):
		check.call(index < expected.size() and is_equal_approx(values[index], expected[index])
			and (index == 0 or values[index] < values[index - 1]),
			"第 %d 步音量 %.3f 符合线性递减" % [index + 1, values[index]])
	audio.tick(0.1)
	check.call(sink.calls.size() == 5 and not audio.cancel_fade(handle), "完成后不再输出，旧句柄失效")

	sink.calls.clear()
	var old_fade: int = audio.fade(BUS, 1.0, 1.0)
	audio.tick(0.4)
	var new_fade: int = audio.fade(BUS, 0.8, 1.0)
	var other_bus: int = audio.fade(&"other", 0.0, 1.0)
	check.call(new_fade != old_fade and not audio.cancel_fade(old_fade), "同一总线的新渐变替换旧句柄")
	audio.tick(0.5)
	check.call(sink.calls.size() == 3 and is_equal_approx(sink.calls[1][2], 0.6)
		and sink.calls[2] == [&"set_volume", &"other", 0.5],
		"同总线从当前值续接，另一总线从默认 1.0 独立推进")
	check.call(audio.cancel_fade(new_fade) and not audio.cancel_fade(new_fade), "取消只对有效句柄成功一次")
	audio.tick(1.0)
	check.call(sink.calls.size() == 4 and sink.calls.back() == [&"set_volume", &"other", 0.0]
		and not audio.cancel_fade(other_bus), "取消后只继续另一总线的渐变")
	var overwritten: int = audio.fade(BUS, 0.0, 1.0)
	check.call(audio.set_bus_volume(BUS, 1.0) == OK and not audio.cancel_fade(overwritten),
		"直接设置音量结束该总线当前的渐变")
	var immediate: int = audio.fade(BUS, 0.0, 0.0)
	check.call(immediate > 0 and sink.calls.back() == [&"set_volume", BUS, 0.0]
		and not audio.cancel_fade(immediate), "零时长渐变立即输出目标音量")


static func _check_dispose(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var sink_ref: WeakRef = weakref(sink)
	var audio: GmgfAudioService = GmgfAudioService.new(sink)
	audio.play_oneshot(&"sound")
	var handle: int = audio.fade(BUS, 0.0, 1.0)
	sink = null
	check.call(sink_ref.get_ref() != null, "音频服务存续期间持有 sink")
	audio.dispose()
	check.call(sink_ref.get_ref() == null, "音频服务释放后不再持有 sink")
	check.call(audio.active_voices().is_empty() and not audio.cancel_fade(handle), "释放清理声道和渐变")
	audio.dispose()
	check.call(audio.set_budget(2) == ERR_UNAVAILABLE and audio.set_bus_volume(BUS, 0.5) == ERR_UNAVAILABLE,
		"已释放音频服务拒绝配置")
	check.call(audio.play_oneshot(&"after").ok == false and audio.fade(BUS, 0.5, 1.0) == 0,
		"已释放音频服务拒绝播放和渐变")
