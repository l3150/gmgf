extends RefCounted

const RecordingSink = preload("res://tests/support/svc_host_fixtures/recording_scene_sink.gd")
const TARGET: StringName = &"destination"
const COMPLETE_STATES: Array[StringName] = [&"requesting", &"fading_out", &"swapping", &"fading_in", &"idle"]


static func run(check: Callable) -> void:
	_check_complete(check)
	_check_cancel(check)
	_check_failure(check)
	_check_no_sink(check)
	_check_dispose(check)


static func _check_complete(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var scene: GmgfSceneService = GmgfSceneService.new(sink)
	check.call(scene.state() == &"idle", "场景服务初始空闲")
	check.call(scene.begin() == ERR_UNCONFIGURED, "无计划时开始被拒")
	check.call(scene.plan(&"") == ERR_INVALID_PARAMETER, "场景目标为空被拒")
	check.call(scene.plan(TARGET, -0.1) == ERR_INVALID_PARAMETER, "负淡出时长被拒")
	check.call(scene.plan(TARGET, 0.2, NAN) == ERR_INVALID_PARAMETER, "非有限淡入时长被拒")
	check.call(scene.plan(TARGET, 0.2, 0.2) == OK and scene.state() == &"idle",
		"有效计划保留空闲状态直到 begin")
	check.call(scene.plan(&"bad", INF) == ERR_INVALID_PARAMETER, "无效替代计划被拒")
	check.call(sink.calls.is_empty(), "计划阶段没有 sink 调用")
	check.call(scene.begin() == OK, "开始已登记计划")
	var states: Array[StringName] = [scene.state()]
	var busy: Error = scene.begin()
	check.call(busy == ERR_BUSY, "非空闲时 begin error=%d" % busy)
	check.call(scene.plan(&"replacement") == ERR_BUSY, "过渡中拒绝更换计划")
	scene.tick(0.0)
	check.call(scene.state() == &"requesting" and sink.calls.is_empty(), "delta=0 state=%s" % scene.state())
	scene.tick(-0.1)
	check.call(scene.state() == &"requesting" and sink.calls.is_empty(), "delta=-0.1 state=%s" % scene.state())
	scene.tick(INF)
	check.call(scene.state() == &"requesting" and sink.calls.is_empty(), "非有限步长不推进场景")
	scene.tick(0.1)
	states.append(scene.state())
	scene.tick(0.1)
	check.call(scene.state() == &"fading_out" and sink.values_for(&"swap_scene").is_empty(),
		"未完成淡出前保持原场景")
	scene.tick(0.1)
	states.append(scene.state())
	var swaps: Array = sink.values_for(&"swap_scene")
	check.call(swaps == [TARGET], "进入 swapping 时目标交换次数=%d targets=%s" % [swaps.size(), str(swaps)])
	var cancel_error: Error = scene.cancel()
	check.call(cancel_error == ERR_BUSY and scene.state() == &"swapping", "交换中 cancel error=%d" % cancel_error)
	scene.tick(0.0)
	check.call(scene.state() == &"swapping", "交换阶段 delta=0 state=%s" % scene.state())
	scene.tick(0.1)
	states.append(scene.state())
	check.call(scene.cancel() == ERR_BUSY, "淡入阶段也拒绝取消")
	scene.tick(0.1)
	check.call(scene.state() == &"fading_in", "淡入中途仍处于淡入状态")
	scene.tick(0.1)
	states.append(scene.state())
	check.call(states == COMPLETE_STATES, "完整过渡状态序列=%s" % str(states))
	scene.tick(1.0)
	check.call(sink.values_for(&"swap_scene") == [TARGET], "完整过渡累计交换恰好一次")
	var alphas: Array = sink.values_for(&"fade")
	check.call(alphas == [1.0, 0.5, 0.0, 0.5, 1.0], "淡出和淡入各自单调，alpha=%s" % str(alphas))
	check.call(sink.calls == [
		[&"fade", 1.0], [&"fade", 0.5], [&"fade", 0.0],
		[&"swap_scene", TARGET], [&"fade", 0.5], [&"fade", 1.0],
	], "宿主调用顺序=%s" % str(sink.calls))
	var outcome: Dictionary = scene.result()
	check.call(outcome.ok and outcome.reason == &"" and outcome.target == TARGET, "成功结果=%s" % str(outcome))
	check.call(is_equal_approx(outcome.elapsed, 0.4), "结果计入两段淡变的耗时")
	outcome.ok = false
	check.call(scene.result().ok, "修改结果副本不改动服务")
	check.call(scene.begin() == ERR_UNCONFIGURED, "已完成的单次计划不可直接重跑")


static func _check_cancel(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var scene: GmgfSceneService = GmgfSceneService.new(sink)
	check.call(scene.cancel() == ERR_DOES_NOT_EXIST, "空闲时没有过渡可取消")
	check.call(scene.plan(TARGET) == OK and scene.begin() == OK, "使用默认时长发起计划")
	check.call(scene.cancel() == OK and scene.state() == &"idle", "请求阶段可取消")
	check.call(sink.calls.is_empty(), "请求阶段取消无 sink 调用")
	check.call(scene.result() == {"ok": false, "reason": &"cancelled", "target": TARGET, "elapsed": 0.0},
		"请求阶段取消记录目标和零耗时")
	scene.plan(TARGET)
	scene.begin()
	scene.tick(0.1)
	scene.tick(0.15)
	check.call(sink.values_for(&"fade") == [1.0, 0.5], "默认淡出 0.3 秒，中途可见度为 0.5")
	var canceled: Error = scene.cancel()
	check.call(canceled == OK and scene.state() == &"idle", "淡出中取消 error=%d state=%s" % [canceled, scene.state()])
	scene.tick(1.0)
	var swaps: Array = sink.values_for(&"swap_scene")
	check.call(swaps.is_empty(), "取消后继续 tick，交换次数=%d" % swaps.size())
	check.call(sink.values_for(&"fade") == [1.0, 0.5, 1.0], "淡出取消恢复可见度")
	var outcome: Dictionary = scene.result()
	check.call(not outcome.ok and outcome.reason == &"cancelled" and outcome.target == TARGET
		and is_equal_approx(outcome.elapsed, 0.15), "淡出取消结果=%s" % str(outcome))


static func _check_failure(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var scene: GmgfSceneService = GmgfSceneService.new(sink)
	sink.on_swap_failed(&"out_of_phase")
	check.call(scene.result().reason == &"not_started", "在空闲阶段收到失败报告不改变结果")
	sink.failure_reason = &"missing_destination"
	scene.plan(TARGET, 0.25, 0.5)
	scene.begin()
	scene.tick(0.1)
	scene.tick(1.0)
	var outcome: Dictionary = scene.result()
	check.call(outcome.ok == false and outcome.reason == sink.failure_reason,
		"sink 报告交换失败 ok=%s reason=%s" % [outcome.ok, outcome.reason])
	check.call(scene.state() == &"idle" and outcome.target == TARGET and is_equal_approx(outcome.elapsed, 0.25),
		"失败回到空闲，记录原目标和截断后的淡出耗时")
	check.call(sink.calls == [[&"fade", 1.0], [&"fade", 0.0], [&"swap_scene", TARGET], [&"fade", 1.0]],
		"失败恢复可见度，调用=%s" % str(sink.calls))
	scene.tick(1.0)
	check.call(scene.result() == outcome and sink.calls.size() == 4, "失败结果保留，下一帧不重试交换")
	sink.failure_reason = &""
	check.call(scene.plan(&"retry", 0.0, 0.0) == OK and scene.begin() == OK, "失败后可重新计划")
	for step: int in range(4):
		scene.tick(0.1)
	check.call(scene.result() == {"ok": true, "reason": &"", "target": &"retry", "elapsed": 0.0},
		"重试成功，零时长淡变完成")


static func _check_no_sink(check: Callable) -> void:
	var scene: GmgfSceneService = GmgfSceneService.new()
	check.call(scene.plan(TARGET, 0.0, 0.0) == OK and scene.begin() == OK, "无 sink 可规划并开始")
	var states: Array[StringName] = [scene.state()]
	for step: int in range(4):
		scene.tick(10.0)
		states.append(scene.state())
	check.call(states == COMPLETE_STATES, "无 sink 和零时长时的状态序列=%s" % str(states))
	check.call(scene.result() == {"ok": true, "reason": &"", "target": TARGET, "elapsed": 0.0},
		"无 sink 过渡得到成功结果")


static func _check_dispose(check: Callable) -> void:
	var sink: RecordingSink = RecordingSink.new()
	var sink_ref: WeakRef = weakref(sink)
	var scene: GmgfSceneService = GmgfSceneService.new(sink)
	check.call(sink.swap_failed.get_connections().size() == 1, "场景服务订阅 sink 失败通知")
	scene.plan(TARGET)
	scene.begin()
	scene.tick(0.1)
	scene.tick(0.15)
	scene.dispose()
	check.call(scene.state() == &"idle" and sink.values_for(&"fade") == [1.0, 0.5, 1.0],
		"释放进行中的场景过渡并恢复可见度")
	check.call(sink.swap_failed.get_connections().is_empty(), "释放时断开 sink 失败通知")
	sink = null
	check.call(sink_ref.get_ref() == null, "已释放场景服务不再持有 sink")
	scene.dispose()
	check.call(scene.plan(TARGET) == ERR_UNAVAILABLE and scene.begin() == ERR_UNAVAILABLE
		and scene.cancel() == ERR_UNAVAILABLE, "已释放场景服务拒绝新请求")
