class_name GmgfParallelMachine
extends RefCounted
## 在主线程按登记顺序驱动多个独立的命名状态域。

## 域名已经登记。
const DUPLICATE_DOMAIN: StringName = &"duplicate_domain"
## 未登记该域名。
const UNKNOWN_DOMAIN: StringName = &"unknown_domain"
## 域操作或本轮驱动存在失败。
const DOMAIN_FAILED: StringName = &"domain_failed"

var _domains: Dictionary[StringName, GmgfStateMachine] = {}
var _busy: bool = false


## 登记非空域名和独立根机，重复域名保留原登记。
func add_domain(domain: StringName, machine: GmgfStateMachine) -> GmgfResult:
	if _domains.has(domain):
		return _failure(DUPLICATE_DOMAIN, "域名已经登记", domain)
	if domain.is_empty():
		return _failure(UNKNOWN_DOMAIN, "域名不能为空", domain)
	if _busy:
		return _failure(DOMAIN_FAILED, "执行域回调期间不能登记", domain)
	if machine == null or not machine._bind_parallel(self):
		return _failure(DOMAIN_FAILED, "域需要尚未绑定且未在执行回调的根机", domain)
	_domains[domain] = machine
	return GmgfResult.success(null)


## 返回登记的机器，域不存在时为空。
func domain(domain: StringName) -> GmgfStateMachine:
	return _domains.get(domain)


## 按登记顺序复制域名。
func domains() -> PackedStringArray:
	return PackedStringArray(_domains.keys())


## 校验各域的初始 ID 映射，再按登记顺序分别尝试启动。
func start(initial: Dictionary) -> GmgfResult:
	if _busy:
		return _failure(DOMAIN_FAILED, "执行域回调期间不能启动", &"")
	var errors: Array[GmgfDiagnostic] = []
	for key: Variant in initial:
		if not (key is String or key is StringName) or not _domains.has(key):
			errors.append(GmgfDiagnostic.new(UNKNOWN_DOMAIN, "初始映射引用了未知域", str(key)))
	for name: StringName in _domains:
		var id: Variant = initial.get(name)
		if not (id is String or id is StringName) or str(id).is_empty():
			errors.append(GmgfDiagnostic.new(DOMAIN_FAILED, "域需要非空的初始状态 ID", name))
	if not errors.is_empty():
		return GmgfResult.failure(errors[0].code, "域初始映射无效", errors)

	_busy = true
	for name: StringName in _domains:
		var result: GmgfResult = _domains[name].start(StringName(initial[name]))
		_collect_errors(name, result.errors, errors)
	_busy = false
	return _summarize(errors)


## 仅向指定域入队，保留该机的请求结果码。
func request(domain: StringName, trigger: StringName, context: Variant = null) -> GmgfResult:
	var machine: GmgfStateMachine = _domains.get(domain)
	if machine == null:
		return _failure(UNKNOWN_DOMAIN, "尚未登记此域", domain)
	return machine.request(trigger, context)


## 每域推进一次。物理帧仅执行物理更新，各域错误随本轮结果返回。
func tick(delta: float, physics: bool = false) -> GmgfResult:
	if _busy:
		return _failure(DOMAIN_FAILED, "执行域回调期间不能再次推进", &"")
	var errors: Array[GmgfDiagnostic] = []
	_busy = true
	for name: StringName in _domains:
		var machine: GmgfStateMachine = _domains[name]
		if physics:
			machine.physics_tick(delta)
		else:
			machine.tick(delta)
		_collect_errors(name, machine.last_errors(), errors)
	_busy = false
	return _summarize(errors)


## 按登记顺序尝试停止全部域，保留失败域自身的状态机语义。
func stop() -> GmgfResult:
	if _busy:
		return _failure(DOMAIN_FAILED, "执行域回调期间不能停止", &"")
	var errors: Array[GmgfDiagnostic] = []
	_busy = true
	for name: StringName in _domains:
		var result: GmgfResult = _domains[name].stop()
		_collect_errors(name, result.errors, errors)
	_busy = false
	return _summarize(errors)


## 返回域名到域内最深活动点路径的映射，已停及未启动的域值为空。
func active_paths() -> Dictionary:
	var paths: Dictionary[StringName, StringName] = {}
	for name: StringName in _domains:
		paths[name] = _domains[name].active_path()
	return paths


static func _collect_errors(
	name: StringName, source: Array[GmgfDiagnostic], errors: Array[GmgfDiagnostic]
) -> void:
	for diagnostic: GmgfDiagnostic in source:
		var subject: String = str(name)
		if not diagnostic.subject.is_empty():
			subject += "." + diagnostic.subject
		errors.append(GmgfDiagnostic.new(DOMAIN_FAILED,
			"[%s] %s" % [diagnostic.code, diagnostic.message], subject))


static func _summarize(errors: Array[GmgfDiagnostic]) -> GmgfResult:
	if errors.is_empty():
		return GmgfResult.success(null)
	return GmgfResult.failure(DOMAIN_FAILED, "一个或多个域操作失败", errors)


static func _failure(code: StringName, message: String, name: StringName) -> GmgfResult:
	return GmgfResult.failure(code, message, [GmgfDiagnostic.new(code, message, name)])
