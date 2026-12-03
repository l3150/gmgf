class_name GmgfSceneService
extends RefCounted
## 按调用方提供的时间推进场景过渡，由可选的宿主 sink 执行动作。

const _IDLE: StringName = &"idle"
const _REQUESTING: StringName = &"requesting"
const _FADING_OUT: StringName = &"fading_out"
const _SWAPPING: StringName = &"swapping"
const _FADING_IN: StringName = &"fading_in"

var _sink: GmgfSceneSink
var _state: StringName = _IDLE
var _target: StringName = &""
var _fade_out: float
var _fade_in: float
var _fade_elapsed: float
var _elapsed: float
var _result: Dictionary = {"ok": false, "reason": &"not_started", "target": &"", "elapsed": 0.0}
var _disposed: bool = false


## 注入宿主 sink，并订阅交换失败报告。
func _init(sink: GmgfSceneSink = null) -> void:
	_sink = sink
	if _sink != null:
		_sink.swap_failed.connect(_on_swap_failed)


## 空闲时登记单次过渡。两段时长允许为零。
func plan(target: StringName, fade_out: float = 0.3, fade_in: float = 0.3) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _state != _IDLE:
		return ERR_BUSY
	if target.is_empty() or not is_finite(fade_out) or not is_finite(fade_in) or fade_out < 0.0 or fade_in < 0.0:
		return ERR_INVALID_PARAMETER
	_target = target
	_fade_out = fade_out
	_fade_in = fade_in
	return OK


## 开始已登记的过渡，进入 requesting，等待调用方推进。
func begin() -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _state != _IDLE:
		return ERR_BUSY
	if _target.is_empty():
		return ERR_UNCONFIGURED
	_elapsed = 0.0
	_fade_elapsed = 0.0
	_state = _REQUESTING
	return OK


## 以正数有限时间推进当前阶段，每次最多跨过一个状态边界。
func tick(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	match _state:
		_REQUESTING:
			_state = _FADING_OUT
			_send_fade(1.0)
		_FADING_OUT:
			if _advance_fade(delta, _fade_out):
				_state = _SWAPPING
				_send_fade(0.0)
				if _sink != null and _state == _SWAPPING:
					_sink.swap_scene(_target)
			else:
				_send_fade(1.0 - _fade_elapsed / _fade_out)
		_SWAPPING:
			_fade_elapsed = 0.0
			_state = _FADING_IN
		_FADING_IN:
			if _advance_fade(delta, _fade_in):
				_finish(true, &"")
				_send_fade(1.0)
			else:
				_send_fade(_fade_elapsed / _fade_in)


## 返回当前过渡状态。
func state() -> StringName:
	return _state


## 在请求或淡出阶段取消。已开始交换时返回 ERR_BUSY。
func cancel() -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	match _state:
		_REQUESTING:
			_finish(false, &"cancelled")
		_FADING_OUT:
			_finish(false, &"cancelled")
			_send_fade(1.0)
		_IDLE:
			return ERR_DOES_NOT_EXIST
		_:
			return ERR_BUSY
	return OK


## 返回最近一次完成、取消或失败的结果副本。
func result() -> Dictionary:
	return _result.duplicate()


## 清理过渡，断开失败通知，释放 sink。可重复调用。
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	var restore_visibility: bool = _state != _IDLE and _state != _REQUESTING
	_state = _IDLE
	_target = &""
	if _sink != null:
		_sink.swap_failed.disconnect(_on_swap_failed)
		if restore_visibility:
			_send_fade(1.0)
		_sink = null


func _advance_fade(delta: float, duration: float) -> bool:
	var next_elapsed: float = minf(_fade_elapsed + delta, duration)
	_elapsed += next_elapsed - _fade_elapsed
	_fade_elapsed = next_elapsed
	return _fade_elapsed == duration


func _finish(ok: bool, reason: StringName) -> void:
	_result = {"ok": ok, "reason": reason, "target": _target, "elapsed": _elapsed}
	_state = _IDLE
	_target = &""


func _send_fade(alpha: float) -> void:
	if _sink != null:
		_sink.fade(alpha)


func _on_swap_failed(reason: StringName) -> void:
	if _state == _SWAPPING:
		_finish(false, reason)
		_send_fade(1.0)
