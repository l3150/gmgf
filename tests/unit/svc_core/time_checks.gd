extends RefCounted


class FakeClock extends RefCounted:
	var usec: int = 2000000
	var reads: int = 0

	func read() -> int:
		reads += 1
		return usec


class ReleaseProbe extends RefCounted:
	var service: GmgfTimeService
	var clock_ref: WeakRef
	var callback_ref: WeakRef
	var once: int
	var periodic: int


static func run(check: Callable) -> void:
	_check_clock_and_scale(check)
	_check_timers(check)
	_check_callbacks(check)
	_check_dispose(check)


static func _check_clock_and_scale(check: Callable) -> void:
	var fake: FakeClock = FakeClock.new()
	var service: GmgfTimeService = GmgfTimeService.new(fake.read)
	check.call(service.advance(1.0) == OK, "显式推进游戏时间成功")
	print("svc_core advance 后 clock_calls=%d 假时钟读取=%d" % [service.clock_calls(), fake.reads])
	check.call(service.clock_calls() == 0 and fake.reads == 0, "显式推进未读取任何时钟")
	var real_before: float = service.real_time()
	var game_before: float = service.game_time()
	service.pause()
	check.call(service.is_paused(), "暂停后可查询暂停状态")
	fake.usec += 10000000
	service.advance(10.0)
	var real_paused: float = service.real_time()
	var game_paused: float = service.game_time()
	service.resume()
	service.advance(1.0)
	var game_resumed: float = service.game_time()
	print("svc_core 游戏时间 暂停前=%s 暂停中=%s 恢复后=%s，真实时间 %s → %s" %
		[game_before, game_paused, game_resumed, real_before, real_paused])
	check.call(game_before == 1.0 and game_paused == game_before, "暂停时游戏时间冻结")
	check.call(real_before == 2.0 and real_paused == 12.0, "暂停时真实时间仍来自注入时钟")
	check.call(not service.is_paused() and game_resumed == 2.0, "恢复后只累计新的推进")
	check.call(service.clock_calls() == 2 and fake.reads == 2, "时钟计数与实际读取一致")
	check.call(service.set_scale(2.0) == OK, "接受两倍速")
	service.advance(1.0)
	var scaled: float = service.game_time() - game_resumed
	print("svc_core 两倍速下推进 1 秒的游戏时间增量=%s" % scaled)
	check.call(scaled == 2.0, "两倍速正确作用于显式推进")
	var zero_error: Error = service.set_scale(0.0)
	var negative_error: Error = service.set_scale(-1.0)
	print("svc_core 非法倍速错误码 零=%d 负数=%d" % [zero_error, negative_error])
	check.call(zero_error == ERR_INVALID_PARAMETER, "拒绝零倍速")
	check.call(negative_error == ERR_INVALID_PARAMETER, "拒绝负倍速")
	check.call(service.set_scale(INF) == ERR_INVALID_PARAMETER, "拒绝无穷倍速")
	service.advance(1.0)
	check.call(service.game_time() == 6.0, "非法倍速未改变原来的两倍速")
	check.call(service.advance(-1.0) == ERR_INVALID_PARAMETER, "拒绝负推进量")
	check.call(service.advance(NAN) == ERR_INVALID_PARAMETER, "拒绝非有限推进量")
	check.call(service.game_time() == 6.0, "无效推进保持游戏时间")
	var replacement: FakeClock = FakeClock.new()
	replacement.usec = 4000000
	check.call(service.set_clock(replacement.read) == OK and replacement.reads == 0, "换钟不主动读取")
	check.call(service.real_time() == 4.0 and replacement.reads == 1 and fake.reads == 2,
		"后续读时使用新注入的时钟")
	check.call(service.clock_calls() == 3, "换钟保留历史计数")


static func _check_timers(check: Callable) -> void:
	var service: GmgfTimeService = GmgfTimeService.new()
	var hits: Array[String] = []
	var once: int = service.after(1.0, func() -> void: hits.append("单次"))
	check.call(once > 0 and service.pending() == 1, "一次计时器登记成功")
	service.advance(0.6)
	var early: int = hits.size()
	service.advance(0.5)
	var on_time: int = hits.size()
	service.advance(1.0)
	print("svc_core 单次触发次数 提前=%d 到期=%d 再推进=%d" % [early, on_time, hits.size()])
	check.call(early == 0, "单次计时器提前推进不触发")
	check.call(on_time == 1 and hits == ["单次"], "单次计时器到期只触发一次")
	check.call(not service.cancel(once) and service.pending() == 0, "触发后的单次句柄已失效")

	var periodic: int = service.every(0.5, func() -> void: hits.append("周期"))
	var canceled: int = service.after(0.5, func() -> void: hits.append("被取消"))
	var pending_before: int = service.pending()
	check.call(service.cancel(canceled), "能取消尚未到期的单次计时器")
	var pending_after: int = service.pending()
	service.pause()
	service.advance(1.6)
	check.call(hits == ["单次"] and service.pending() == 1, "暂停时周期计时器冻结")
	service.resume()
	service.advance(1.6)
	print("svc_core 周期推进 1.6 秒触发=%d" % hits.count("周期"))
	check.call(hits.count("周期") == 3, "0.5 秒周期在 1.6 秒内触发三次")
	check.call(not hits.has("被取消"), "已取消的单次计时器不再触发")
	check.call(service.pending() == 1, "已触发的周期计时器仍有下一次")
	check.call(service.cancel(periodic), "可取消已触发周期计时器的后续回调")
	print("svc_core pending 单次取消前=%d 取消后=%d 周期取消后=%d" %
		[pending_before, pending_after, service.pending()])
	check.call(pending_before == 2 and pending_after == 1 and service.pending() == 0, "取消同步更新待触发数量")
	service.advance(10.0)
	check.call(hits.count("周期") == 3, "取消后周期计时器不再触发")

	var paused_once: int = service.after(0.5, func() -> void: hits.append("暂停后单次"))
	service.pause()
	service.advance(4.0)
	check.call(paused_once > 0 and not hits.has("暂停后单次"), "暂停时已登记的单次计时器冻结")
	service.resume()
	service.advance(0.5)
	check.call(hits.count("暂停后单次") == 1, "恢复后单次计时器继续计时")
	check.call(service.every(0.0, func() -> void: pass) == 0, "周期不能为零")
	check.call(service.after(-0.5, func() -> void: pass) == 0, "单次延迟不能为负")
	check.call(service.after(0.5, Callable()) == 0, "拒绝空回调")


static func _check_callbacks(check: Callable) -> void:
	var service: GmgfTimeService = GmgfTimeService.new()
	var order: Array[String] = []
	service.after(0.75, func() -> void: order.append("后到期"))
	service.every(0.5, func() -> void: order.append("周期"))
	service.after(0.5, func() -> void: order.append("同到期"))
	service.advance(1.0)
	check.call(order == ["周期", "同到期", "后到期", "周期"], "按截止时间和登记顺序执行补发")
	service.dispose()

	service = GmgfTimeService.new()
	var depth: Array[int] = [0, 0]
	var nested_errors: Array[Error] = []
	var nested_hits: Array[String] = []
	service.after(0.0, func() -> void:
		depth[0] += 1
		depth[1] = maxi(depth[1], depth[0])
		nested_hits.append("外")
		service.after(0.0, func() -> void:
			depth[0] += 1
			depth[1] = maxi(depth[1], depth[0])
			nested_hits.append("内")
			depth[0] -= 1
		)
		nested_errors.append(service.advance(0.0))
		depth[0] -= 1
	)
	service.advance(0.0)
	check.call(nested_hits == ["外"] and service.pending() == 1, "回调新建的零延迟计时器留到下一次推进")
	check.call(nested_errors == [ERR_BUSY], "回调重入推进被明确拒绝")
	service.advance(0.0)
	print("svc_core 回调嵌套深度 实测=%d 上限=%d" % [depth[1], GmgfTimeService.MAX_CALLBACK_DEPTH])
	check.call(nested_hits == ["外", "内"], "下次推进稳定触发嵌套登记")
	check.call(depth[1] == GmgfTimeService.MAX_CALLBACK_DEPTH and depth[1] == 1, "计时回调单层派发")

	var self_handle: Array[int] = [0]
	self_handle[0] = service.every(0.5, func() -> void:
		nested_hits.append("自取消")
		service.cancel(self_handle[0])
	)
	service.advance(2.0)
	check.call(nested_hits.count("自取消") == 1 and service.pending() == 0, "补发期间可由回调取消自身")


static func _retaining_clock(token: RefCounted) -> Callable:
	return func() -> int: return token.get_instance_id()


static func _retaining_callback(token: RefCounted) -> Callable:
	return func() -> void: token.get_instance_id()


static func _release_probe() -> ReleaseProbe:
	var clock_token: RefCounted = RefCounted.new()
	var callback_token: RefCounted = RefCounted.new()
	var probe: ReleaseProbe = ReleaseProbe.new()
	probe.clock_ref = weakref(clock_token)
	probe.callback_ref = weakref(callback_token)
	probe.service = GmgfTimeService.new(_retaining_clock(clock_token))
	probe.once = probe.service.after(1.0, _retaining_callback(callback_token))
	probe.periodic = probe.service.every(2.0, _retaining_callback(callback_token))
	return probe


static func _check_dispose(check: Callable) -> void:
	# 登记时的临时 Callable 随构造函数栈帧结束，剩余强引用由服务持有。
	var probe: ReleaseProbe = _release_probe()
	var service: GmgfTimeService = probe.service
	check.call(probe.clock_ref.get_ref() != null and probe.callback_ref.get_ref() != null and service.pending() == 2,
		"释放前时钟及计时回调确实持有捕获对象")
	service.dispose()
	service.dispose()
	var clock_released: bool = probe.clock_ref.get_ref() == null
	var callback_released: bool = probe.callback_ref.get_ref() == null
	print("svc_core dispose 后时钟捕获已释放=%s 回调捕获已释放=%s" % [clock_released, callback_released])
	check.call(clock_released and callback_released, "释放后清除时钟与回调引用")
	check.call(service.pending() == 0 and not service.cancel(probe.once) and not service.cancel(probe.periodic),
		"释放清空待触发计时器，所有旧句柄失效")
	check.call(service.advance(2.0) == ERR_UNAVAILABLE and service.game_time() == 0.0, "释放后停止推进")
	check.call(service.set_clock(Callable()) == ERR_UNAVAILABLE and service.real_time() == 0.0
		and service.clock_calls() == 0, "释放后不重接或读取时钟")
	check.call(service.after(0.0, func() -> void: pass) == 0, "释放后不再分配句柄")

	service = GmgfTimeService.new()
	var hits: Array[String] = []
	service.after(0.0, func() -> void: service.dispose())
	service.after(0.0, func() -> void: hits.append("后续"))
	service.advance(0.0)
	check.call(hits.is_empty() and service.pending() == 0, "回调中释放时立即停止派发")
