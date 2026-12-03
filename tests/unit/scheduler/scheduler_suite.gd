extends RefCounted

const Scheduler = preload("res://addons/gmgf/core/scheduler/scheduler.gd")


static func run(record: Callable) -> void:
	_check_delay(record)
	_check_pause(record)
	_check_cancel(record)
	_check_order_and_period(record)
	_check_game_time_input(record)
	_check_lifecycle(record)


static func _check_delay(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var hits: Array[float] = []
	var handle: int = scheduler.after(1.0, func() -> void: hits.append(scheduler.game_time()))
	record.call(handle > 0 and scheduler.pending() == 1 and hits.is_empty(),
		"F021-A1 登记延迟任务 handle=%d pending=%d hits=%s" % [handle, scheduler.pending(), hits])

	var early: Error = scheduler.advance(0.75)
	record.call(early == OK and scheduler.game_time() == 0.75 and hits.is_empty(),
		"F021-A1 延迟任务未到期不执行 result=%d time=%s hits=%s" % [early, scheduler.game_time(), hits])
	var due: Error = scheduler.advance(0.25)
	record.call(due == OK and hits == [1.0] and scheduler.pending() == 0,
		"F021-A1 恰好到期执行一次 result=%d hits=%s pending=%d" % [due, hits, scheduler.pending()])
	scheduler.advance(2.0)
	var expired: bool = scheduler.cancel(handle)
	record.call(hits == [1.0] and not expired,
		"F021-A1 单次任务到期后句柄失效 hits=%s cancel=%s" % [hits, expired])


static func _check_pause(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var hits: Array[String] = []
	scheduler.after(1.0, func() -> void: hits.append("later"))
	scheduler.advance(0.25)
	scheduler.pause()
	var ready: int = scheduler.after(0.0, func() -> void: hits.append("ready"))
	var frozen: Error = scheduler.advance(5.0)
	record.call(frozen == OK and scheduler.is_paused() and scheduler.game_time() == 0.25,
		"F021-A2 暂停冻结游戏时间 result=%d paused=%s time=%s" % [frozen, scheduler.is_paused(), scheduler.game_time()])
	record.call(ready > 0 and hits.is_empty() and scheduler.pending() == 2,
		"F021-A2 暂停中已到期任务不执行 handle=%d pending=%d hits=%s" % [ready, scheduler.pending(), hits])
	var resumed: Error = scheduler.resume()
	record.call(resumed == OK and not scheduler.is_paused() and hits == ["ready"],
		"F021-A2 恢复后已到期任务补执行一次 result=%d paused=%s hits=%s" % [resumed, scheduler.is_paused(), hits])
	scheduler.resume()
	scheduler.advance(0.5)
	record.call(scheduler.game_time() == 0.75 and hits == ["ready"] and scheduler.pending() == 1,
		"F021-A2 重复恢复不重放且剩余延迟保留 time=%s pending=%d hits=%s" % [scheduler.game_time(), scheduler.pending(), hits])
	scheduler.advance(0.25)
	record.call(hits == ["ready", "later"] and scheduler.pending() == 0,
		"F021-A2 恢复后剩余延迟耗尽才执行 hits=%s pending=%d" % [hits, scheduler.pending()])

	var period_times: Array[float] = []
	scheduler.after(0.5, scheduler.pause)
	var periodic: int = scheduler.every(0.5, func() -> void: period_times.append(scheduler.game_time()))
	scheduler.advance(2.0)
	record.call(scheduler.is_paused() and period_times.is_empty() and scheduler.pending() == 1,
		"F021-A2 回调暂停阻止同批已到期周期任务 paused=%s hits=%s pending=%d" % [scheduler.is_paused(), period_times, scheduler.pending()])
	scheduler.advance(4.0)
	scheduler.resume()
	scheduler.advance(0.0)
	record.call(period_times == [3.0] and scheduler.pending() == 1,
		"F021-A2 恢复时已到期周期任务只补一次 hits=%s pending=%d" % [period_times, scheduler.pending()])
	scheduler.advance(0.5)
	record.call(period_times == [3.0, 3.5], "F021-A2 补发后继续按周期执行 hits=%s" % [period_times])
	scheduler.cancel(periodic)


static func _check_cancel(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var hits: Array[String] = []
	var once: int = scheduler.after(1.0, func() -> void: hits.append("once"))
	var periodic: int = scheduler.every(0.25, func() -> void: hits.append("periodic"))
	scheduler.advance(0.25)
	var canceled_once: bool = scheduler.cancel(once)
	var canceled_periodic: bool = scheduler.cancel(periodic)
	record.call(canceled_once and canceled_periodic and scheduler.pending() == 0,
		"F021-A3 取消单次与已触发的周期任务 once=%s periodic=%s pending=%d" % [canceled_once, canceled_periodic, scheduler.pending()])
	scheduler.advance(3.0)
	record.call(hits == ["periodic"], "F021-A3 取消后推进至所有截止时间之后 hits=%s" % [hits])
	var again: bool = scheduler.cancel(periodic)
	var unknown: bool = scheduler.cancel(0)
	record.call(not again and not unknown,
		"F021-A3 重复取消和未知句柄重复=%s 未知=%s" % [again, unknown])

	scheduler.pause()
	var ready: int = scheduler.after(0.0, func() -> void: hits.append("paused"))
	var canceled_ready: bool = scheduler.cancel(ready)
	scheduler.resume()
	record.call(canceled_ready and hits == ["periodic"],
		"F021-A3 暂停时取消到期任务后恢复也不补发 cancel=%s hits=%s" % [canceled_ready, hits])

	var handles: Array[int] = [0, 0]
	var in_callback: Array[bool] = []
	handles[0] = scheduler.every(0.5, func() -> void:
		hits.append("first")
		in_callback.append(scheduler.cancel(handles[0]))
		in_callback.append(scheduler.cancel(handles[1]))
	)
	handles[1] = scheduler.after(0.5, func() -> void: hits.append("second"))
	scheduler.advance(0.5)
	scheduler.advance(1.0)
	record.call(in_callback == [true, true] and hits == ["periodic", "first"] and scheduler.pending() == 0,
		"F021-A3 回调可取消自身和同批次后续任务 canceled=%s hits=%s pending=%d" % [in_callback, hits, scheduler.pending()])


static func _check_order_and_period(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var hits: Array[String] = []
	var periods: Array[float] = []
	var nested: Array[Error] = []
	scheduler.after(1.0, func() -> void: hits.append("later"))
	scheduler.after(0.5, func() -> void:
		hits.append("first")
		scheduler.after(0.0, func() -> void: hits.append("new"))
		nested.append(scheduler.advance(0.0))
		nested.append(scheduler.resume())
	)
	var periodic: int = scheduler.every(0.5, func() -> void:
		hits.append("periodic")
		periods.append(scheduler.game_time())
	)
	scheduler.advance(1.25)
	record.call(hits == ["first", "periodic", "later"] and periods == [1.25],
		"F021 顺序按截止时刻和句柄且同批周期补一次 hits=%s period_times=%s" % [hits, periods])
	record.call(nested == [ERR_BUSY, ERR_BUSY], "F021 拒绝从回调重入派发 results=%s" % [nested])
	scheduler.advance(0.0)
	record.call(hits == ["first", "periodic", "later", "new"], "F021 回调中新任务留到下一批 hits=%s" % [hits])
	scheduler.advance(0.125)
	record.call(periods == [1.25], "F021 周期相位未到不执行 time=%s hits=%s" % [scheduler.game_time(), periods])
	scheduler.advance(0.125)
	record.call(periods == [1.25, 1.5], "F021 周期补发后保留原周期相位 hits=%s" % [periods])
	scheduler.cancel(periodic)


static func _check_game_time_input(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var time_service: GmgfTimeService = GmgfTimeService.new()
	var hits: Array[float] = []
	scheduler.after(1.5, func() -> void: hits.append(scheduler.game_time()))
	var scale: Error = time_service.set_scale(2.0)
	var before: float = time_service.game_time()
	var source_advance: Error = time_service.advance(0.75)
	var delta: float = time_service.game_time() - before
	var scheduler_advance: Error = scheduler.advance(delta)
	record.call(scale == OK and source_advance == OK and scheduler_advance == OK and delta == 1.5
		and hits == [1.5] and time_service.clock_calls() == 0,
		"F021 由调用方传入时间服务的倍速游戏增量 scale=%d source=%d scheduler=%d delta=%s hits=%s clock_reads=%d" % [
			scale, source_advance, scheduler_advance, delta, hits, time_service.clock_calls(),
		])
	time_service.dispose()


static func _check_lifecycle(record: Callable) -> void:
	var scheduler: Scheduler = Scheduler.new()
	var noop: Callable = func() -> void: pass
	var invalid: Array[int] = [scheduler.after(-1.0, noop), scheduler.every(0.0, noop), scheduler.every(INF, noop),
		scheduler.after(NAN, noop), scheduler.after(0.0, Callable()), scheduler.after(0.0, scheduler.cancel)]
	record.call(invalid == [0, 0, 0, 0, 0, 0] and scheduler.pending() == 0,
		"F021 拒绝非法时长和非法回调 handles=%s pending=%d" % [invalid, scheduler.pending()])
	var invalid_deltas: Array[Error] = [scheduler.advance(-1.0), scheduler.advance(NAN), scheduler.advance(INF)]
	record.call(invalid_deltas == [ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER]
		and scheduler.game_time() == 0.0,
		"F021 非法推进量保持游戏时间 results=%s time=%s" % [invalid_deltas, scheduler.game_time()])

	var target: Node = Node.new()
	var dead_handle: int = scheduler.every(1.0, target.queue_free)
	target.free()
	scheduler.advance(1.0)
	record.call(dead_handle > 0 and scheduler.pending() == 0,
		"F021 到期时清除目标已释放的回调 handle=%d pending=%d" % [dead_handle, scheduler.pending()])

	var retained: WeakRef = _schedule_retaining_callback(scheduler)
	var held_before: bool = retained.get_ref() != null
	var other: Scheduler = Scheduler.new()
	other.advance(20.0)
	record.call(held_before and scheduler.pending() == 1 and scheduler.game_time() == 1.0 and other.pending() == 0,
		"F021 实例隔离且等待时持有回调 held=%s time=%s pending=%d other_pending=%d" % [
			held_before, scheduler.game_time(), scheduler.pending(), other.pending(),
		])
	scheduler.dispose()
	scheduler.dispose()
	var held_after: bool = retained.get_ref() != null
	record.call(held_before and not held_after and scheduler.pending() == 0,
		"F021 释放清空回调引用 before=%s after=%s pending=%d" % [held_before, held_after, scheduler.pending()])
	var closed_advance: Error = scheduler.advance(0.0)
	var closed_resume: Error = scheduler.resume()
	var closed_handle: int = scheduler.after(0.0, noop)
	record.call(closed_advance == ERR_UNAVAILABLE and closed_resume == ERR_UNAVAILABLE and closed_handle == 0,
		"F021 释放后保持关闭 advance=%d resume=%d handle=%d" % [closed_advance, closed_resume, closed_handle])

	var hits: Array[String] = []
	other.after(0.0, other.dispose)
	other.after(0.0, func() -> void: hits.append("second"))
	other.advance(0.0)
	record.call(hits.is_empty() and other.pending() == 0,
		"F021 回调内释放中止当前派发 hits=%s pending=%d" % [hits, other.pending()])


static func _schedule_retaining_callback(scheduler: Scheduler) -> WeakRef:
	var token: RefCounted = RefCounted.new()
	scheduler.after(10.0, func() -> void: token.get_instance_id())
	return weakref(token)
