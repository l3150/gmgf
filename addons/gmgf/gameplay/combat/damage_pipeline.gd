class_name GmgfDamagePipeline
extends RefCounted
## 按固定阶段结算，通过生命组件提交并发布结果。

const RESOLVED: StringName = &"damage_resolved"
const Stage = GmgfDamageResult.Stage
const ComponentEvents = preload("../event_bus_injection/component_events.gd")

var _events: ComponentEvents = ComponentEvents.new()
var _resolving: bool = false


## 在首次组件订阅前绑定一次外部总线。总线由调用方管理。
func bind_events(bus: GmgfEventBus) -> Error:
	if _events == null:
		return ERR_UNAVAILABLE
	if _resolving:
		return ERR_BUSY
	return _events.bind_events(bus)


## 可选的计算和修正回调接收上一阶段数值。拦截回调返回空 StringName 放行。
func resolve(
	target: GmgfHealthComponent,
	request: GmgfDamageRequest,
	calculate: Callable = Callable(),
	modify: Callable = Callable(),
	intercept: Callable = Callable(),
) -> GmgfDamageResult:
	var result: GmgfDamageResult = GmgfDamageResult.new()
	if request != null:
		result.source_id = request.source_id
		result.target_id = request.target_id
		result.base_damage = request.base_damage
	if _events == null:
		return _stop(result, ERR_UNAVAILABLE, &"disposed")
	if _resolving:
		return _stop(result, ERR_BUSY, &"resolving")
	if target == null or request == null or not _valid_amount(result.base_damage):
		return _stop(result, ERR_INVALID_PARAMETER, &"invalid_request")
	if not is_finite(target.current_health()):
		return _stop(result, ERR_UNCONFIGURED, &"target_unavailable")
	if not (_valid_callback(calculate, 1) and _valid_callback(modify, 1) and _valid_callback(intercept, 2)):
		return _stop(result, ERR_INVALID_PARAMETER, &"invalid_callback")

	_resolving = true
	_run_stages(target, request.hit, result, calculate, modify, intercept)
	if result.status == OK:
		_events.publish(RESOLVED, result.snapshot())
	_resolving = false
	return result


## 回调同步接收一个只读 GmgfEvent。失败时返回 0。
func subscribe(callback: Callable) -> int:
	return _events.subscribe(RESOLVED, callback) if _events != null else 0


func unsubscribe(token: int) -> bool:
	return _events != null and _events.unsubscribe(token)


## 永久关闭管线并释放总线引用与自身订阅。目标组件由调用方持有。
func dispose() -> Error:
	if _resolving:
		return ERR_BUSY
	if _events != null:
		_events.dispose()
	_events = null
	return OK


func _run_stages(
	target: GmgfHealthComponent,
	hit: bool,
	result: GmgfDamageResult,
	calculate: Callable,
	modify: Callable,
	intercept: Callable,
) -> void:
	result.stage_values[&"hit"] = hit
	if not _allow(result, Stage.HIT, hit, intercept):
		return
	if not hit:
		_stop(result, ERR_SKIP, &"miss", Stage.HIT)
		return

	if not _compute(result, Stage.CALCULATE, &"calculated_damage", result.base_damage, calculate, intercept):
		return
	var calculated: float = result.stage_values[&"calculated_damage"]
	if not _compute(result, Stage.MODIFY, &"modified_damage", calculated, modify, intercept):
		return
	var damage: float = result.stage_values[&"modified_damage"]

	var before: float = target.current_health()
	var application: Dictionary = {"requested_damage": damage, "health_before": before}
	result.stage_values[&"application"] = application
	if not _allow(result, Stage.APPLY, damage, intercept):
		return
	var status: Error = target.apply_damage(damage, result.source_id)
	if status != OK:
		_stop(result, status, &"health_rejected", Stage.APPLY)
		return
	var after: float = target.current_health()
	application["health_after"] = after
	application["applied_damage"] = before - after


func _compute(
	result: GmgfDamageResult, stage: GmgfDamageResult.Stage, key: StringName,
	input: float, rule: Callable, intercept: Callable,
) -> bool:
	var output: Variant = input if rule.is_null() else rule.call(input)
	if not (output is float or output is int) or not _valid_amount(float(output)):
		_stop(result, ERR_INVALID_DATA, &"invalid_damage", stage)
		return false
	var amount: float = float(output)
	result.stage_values[key] = amount
	return _allow(result, stage, amount, intercept)


func _allow(result: GmgfDamageResult, stage: GmgfDamageResult.Stage, value: Variant, intercept: Callable) -> bool:
	if intercept.is_null():
		return true
	var decision: Variant = intercept.call(stage, value)
	if not decision is StringName:
		_stop(result, ERR_INVALID_DATA, &"invalid_interception", stage)
		return false
	var reason: StringName = decision
	if reason.is_empty():
		return true
	_stop(result, ERR_SKIP, reason, stage)
	return false


func _valid_amount(amount: float) -> bool:
	return is_finite(amount) and amount >= 0.0


func _valid_callback(callback: Callable, arguments: int) -> bool:
	return callback.is_null() or (callback.is_valid() and callback.get_argument_count() == arguments)


func _stop(result: GmgfDamageResult, status: Error, reason: StringName, stage: GmgfDamageResult.Stage = Stage.NONE) -> GmgfDamageResult:
	result.status = status
	result.reason = reason
	result.stopped_stage = stage
	return result
