extends RefCounted


static func run(check: Callable) -> void:
	_check_capacity_and_reuse(check)
	_check_factory_failure(check)
	_check_dispose(check)


static func _check_capacity_and_reuse(check: Callable) -> void:
	var pool: GmgfPoolService = GmgfPoolService.new()
	var calls: Array[int] = [0, 0]
	var factory: Callable = func() -> RefCounted:
		calls[0] += 1
		return RefCounted.new()
	var resetter: Callable = func(obj: Object) -> void:
		calls[1] += 1
		obj.set_meta(&"value", 0)
	check.call(pool.acquire() == null, "未配置时无法借出")
	check.call(pool.configure(factory, 0) == ERR_INVALID_PARAMETER, "零容量被拒绝")
	check.call(pool.configure(factory, 3, 4) == ERR_INVALID_PARAMETER, "预热超过容量被拒绝")
	check.call(pool.configure(factory, 3, -1) == ERR_INVALID_PARAMETER, "负数预热被拒绝")
	check.call(pool.configure(Callable(), 3) == ERR_INVALID_PARAMETER and calls[0] == 0,
		"拒绝空工厂且非法配置不创建对象")
	check.call(pool.set_resetter(resetter) == OK, "注入重置回调")
	check.call(pool.configure(factory, 4, 3) == OK, "配置容量 4 并预热 3")
	var warm: Dictionary = pool.stats()
	check.call(warm == {"idle": 3, "outstanding": 0, "created": 3, "reused": 0, "capacity": 4},
		"预热后 stats=%s" % warm)
	check.call(calls[0] == 3, "预热只调用工厂三次")
	check.call(pool.configure(factory, 2) == ERR_ALREADY_IN_USE, "拒绝覆盖已生效配置")

	var first: Object = pool.acquire()
	var second: Object = pool.acquire()
	var third: Object = pool.acquire()
	check.call(first != null and second != null and third != null
		and first != second and second != third and first != third, "预热三件对象均可独立借出")
	if first == null or second == null or third == null:
		return
	check.call(pool.outstanding() == 3, "第一次借出三件后的 outstanding=3")
	first.set_meta(&"value", 9)
	check.call(pool.release(first) == OK, "归还第一件")
	check.call(pool.release(second) == OK, "归还第二件")
	check.call(pool.release(third) == OK, "归还第三件")
	var returned: Dictionary = pool.stats()
	check.call(returned["reused"] == 3 and returned["created"] == warm["created"] and calls[0] == 3,
		"借三还三后 reused=%d、created=%d" % [returned["reused"], returned["created"]])
	check.call(calls[1] == 3 and first.get_meta(&"value") == 0,
		"归还时重置回调次数=%d，对象值=%d" % [calls[1], first.get_meta(&"value", -1)])
	check.call(pool.outstanding() == 0 and returned["idle"] == 3, "三件均已归还")

	var before: int = pool.outstanding()
	var duplicate: Error = pool.release(first)
	check.call(duplicate == ERR_ALREADY_EXISTS and pool.outstanding() == before,
		"重复归还错误码=%d，outstanding=%d" % [duplicate, pool.outstanding()])
	var foreign: Error = pool.release(RefCounted.new())
	check.call(foreign == ERR_DOES_NOT_EXIST, "外来对象归还错误码=%d" % foreign)
	check.call(calls[1] == 3 and pool.stats() == returned, "无效归还不触发重置，也不改变统计")
	check.call(pool.release(null) == ERR_INVALID_PARAMETER, "拒绝空对象归还")

	var full: Array[Object] = [pool.acquire(), pool.acquire(), pool.acquire(), pool.acquire()]
	check.call(not full.has(null) and pool.outstanding() == 4 and calls[0] == 4,
		"空闲耗尽时只新增一个对象直到容量 4")
	var created: int = pool.stats()["created"]
	var extra: Object = pool.acquire()
	check.call(extra == null and pool.stats()["created"] == created and calls[0] == 4,
		"满池再借=%s，created=%d，工厂调用=%d" % [str(extra), created, calls[0]])
	for obj: Object in full:
		check.call(pool.release(obj) == OK, "满池中的对象可归还")
	for index: int in range(5):
		var obj: Object = pool.acquire()
		check.call(obj != null and pool.release(obj) == OK, "第 %d 次循环借还成功" % (index + 1))
	var final_stats: Dictionary = pool.stats()
	check.call(final_stats["created"] == final_stats["idle"] + final_stats["outstanding"],
		"五次借还后 created=%d，idle=%d，outstanding=%d" %
		[final_stats["created"], final_stats["idle"], final_stats["outstanding"]])
	check.call(final_stats == {"idle": 4, "outstanding": 0, "created": 4, "reused": 11, "capacity": 4},
		"五次借还后的全部统计 %s" % final_stats)
	check.call(pool.dispose() == null, "全部归还的池释放时无泄漏诊断")


static func _check_factory_failure(check: Callable) -> void:
	var pool: GmgfPoolService = GmgfPoolService.new()
	var shared: RefCounted = RefCounted.new()
	var duplicate_factory: Callable = func() -> RefCounted: return shared
	check.call(pool.configure(duplicate_factory, 2, 2) == ERR_CANT_CREATE, "预热拒绝重复的对象身份")
	check.call(pool.stats() == {"idle": 0, "outstanding": 0, "created": 0, "reused": 0, "capacity": 0},
		"预热失败不发布部分配置")
	check.call(pool.configure(duplicate_factory, 2) == OK, "失败后可以重试配置")
	check.call(pool.acquire() == shared, "首次按需创建成功")
	check.call(pool.acquire() == null and pool.outstanding() == 1 and pool.stats()["created"] == 1,
		"按需创建拒绝仍在借出的对象身份")
	check.call(pool.release(shared) == OK, "失败的工厂调用不妨碍归还")
	check.call(pool.dispose() == null, "重试的对象池可干净释放")

	var invalid_pool: GmgfPoolService = GmgfPoolService.new()
	var invalid_factory: Callable = func() -> int: return 9
	check.call(invalid_pool.configure(invalid_factory, 1, 1) == ERR_CANT_CREATE, "预热拒绝非对象工厂结果")
	check.call(invalid_pool.configure(invalid_factory, 1) == OK, "无预热配置延迟调用工厂")
	check.call(invalid_pool.acquire() == null and invalid_pool.stats()["created"] == 0,
		"按需创建失败不占容量")
	invalid_pool.dispose()

	var plain: GmgfPoolService = GmgfPoolService.new()
	plain.configure(func() -> Object: return Object.new(), 1)
	var owned_by_caller: Object = plain.acquire()
	check.call(is_instance_valid(owned_by_caller) and plain.release(owned_by_caller) == OK,
		"通用 Object 可以按身份借还")
	plain.dispose()
	if is_instance_valid(owned_by_caller):
		owned_by_caller.free()


static func _check_dispose(check: Callable) -> void:
	var pool: GmgfPoolService = GmgfPoolService.new()
	var references: Array[WeakRef] = _install_references(pool)
	check.call(pool.outstanding() == 2 and references.size() == 5, "释放前有两个未还对象和一个空闲对象")
	check.call(references.all(func(ref: WeakRef) -> bool: return ref.get_ref() != null),
		"释放前池持有借出、空闲对象及两个回调捕获对象")
	var diagnostic: GmgfDiagnostic = pool.dispose()
	check.call(diagnostic != null and diagnostic.code == &"pool_outstanding"
		and diagnostic.message.contains("outstanding=2"), "释放诊断 %s" %
		(diagnostic.message if diagnostic != null else "null"))
	check.call(references.all(func(ref: WeakRef) -> bool: return ref.get_ref() == null),
		"释放后两类池对象及两个回调捕获对象都失去强引用")
	check.call(pool.stats() == {"idle": 0, "outstanding": 0, "created": 0, "reused": 0, "capacity": 0},
		"释放后所有统计归零")
	check.call(pool.acquire() == null and pool.configure(Callable(), 1) == ERR_UNAVAILABLE, "已释放的池拒绝借出和配置")
	check.call(pool.dispose() == null, "重复释放无重复泄漏诊断")


static func _install_references(pool: GmgfPoolService) -> Array[WeakRef]:
	var factory_capture: RefCounted = RefCounted.new()
	var resetter_capture: RefCounted = RefCounted.new()
	var created: Array[WeakRef] = []
	var factory: Callable = func() -> RefCounted:
		factory_capture.get_instance_id()
		var obj: RefCounted = RefCounted.new()
		created.append(weakref(obj))
		return obj
	pool.configure(factory, 3, 3)
	pool.set_resetter(func(_obj: Object) -> void:
		resetter_capture.get_instance_id()
	)
	pool.acquire()
	pool.acquire()
	created.append(weakref(factory_capture))
	created.append(weakref(resetter_capture))
	return created
