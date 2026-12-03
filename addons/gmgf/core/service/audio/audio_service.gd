class_name GmgfAudioService
extends RefCounted
## 管理声道预算、抢占和音量渐变，由可选的宿主 sink 执行动作。


class VolumeFade:
	var handle: int
	var from: float
	var to: float
	var seconds: float
	var elapsed: float = 0.0


var _sink: GmgfAudioSink
var _budget: int = 1
var _voices: Array[Dictionary] = []
var _seq: int = 0
var _preemptions: int = 0
var _volumes: Dictionary[StringName, float] = {}
var _fades: Dictionary[StringName, VolumeFade] = {}
var _next_handle: int = 1
var _disposed: bool = false


## 注入宿主 sink。空 sink 时仍执行全部逻辑。
func _init(sink: GmgfAudioSink = null) -> void:
	_sink = sink


## 设置正数声道预算。缩减时停止多余声道，同级先移除最早的一路。
func set_budget(max_voices: int) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if max_voices <= 0:
		return ERR_INVALID_PARAMETER
	_budget = max_voices
	while _voices.size() > _budget:
		var voice: Dictionary = _voices.pop_at(_lowest_voice_index())
		if _sink != null:
			_sink.stop(voice.id)
	return OK


## 写入闭区间内的线性音量，并结束该总线当前的渐变。
func set_bus_volume(bus: StringName, value: float) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if not _valid_volume(bus, value):
		return ERR_INVALID_PARAMETER
	_fades.erase(bus)
	_apply_volume(bus, value)
	return OK


## 请求播放。preempted 为被替换的 ID，无替换时为空。
func play_oneshot(id: StringName, priority: int = 0) -> Dictionary:
	if _disposed or id.is_empty():
		return {"ok": false, "preempted": &""}
	var preempted: StringName = &""
	if _voices.size() >= _budget:
		var index: int = _lowest_voice_index()
		var victim: Dictionary = _voices[index]
		if priority <= int(victim.priority):
			return {"ok": false, "preempted": &""}
		preempted = victim.id
		_voices.remove_at(index)
		_preemptions += 1
	_seq += 1
	_voices.append({"id": id, "priority": priority, "seq": _seq})
	if _sink != null and not preempted.is_empty():
		_sink.stop(preempted)
	if _sink != null:
		_sink.play(id)
	return {"ok": true, "preempted": preempted}


## 返回接纳顺序排列的独立声道快照。
func active_voices() -> Array[Dictionary]:
	return _voices.duplicate(true)


## 返回高优先级播放请求替换已有声道的次数。
func preemptions() -> int:
	return _preemptions


## 从当前音量线性渐变，替换同一总线的旧渐变。无效参数返回句柄 0。
func fade(bus: StringName, to: float, seconds: float) -> int:
	if _disposed or not _valid_volume(bus, to) or not is_finite(seconds) or seconds < 0.0:
		return 0
	var handle: int = _next_handle
	_next_handle += 1
	if seconds == 0.0:
		set_bus_volume(bus, to)
		return handle
	var scheduled: VolumeFade = VolumeFade.new()
	scheduled.handle = handle
	scheduled.from = _volumes.get(bus, 1.0)
	scheduled.to = to
	scheduled.seconds = seconds
	_fades[bus] = scheduled
	return handle


## 以正数有限时间推进所有渐变。
func tick(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	for bus: StringName in _fades.keys():
		var scheduled: VolumeFade = _fades.get(bus)
		if scheduled == null:
			continue
		scheduled.elapsed = minf(scheduled.elapsed + delta, scheduled.seconds)
		if scheduled.elapsed == scheduled.seconds:
			_fades.erase(bus)
			_apply_volume(bus, scheduled.to)
		else:
			_apply_volume(bus, lerpf(scheduled.from, scheduled.to, scheduled.elapsed / scheduled.seconds))


## 取消仍在运行的渐变，保留当前音量。
func cancel_fade(handle: int) -> bool:
	for bus: StringName in _fades:
		if _fades[bus].handle == handle:
			_fades.erase(bus)
			return true
	return false


## 按接纳顺序停止当前所有声道。
func stop_all() -> void:
	var voices: Array[Dictionary] = _voices
	_voices = []
	var sink: GmgfAudioSink = _sink
	if sink != null:
		for voice: Dictionary in voices:
			sink.stop(voice.id)


## 停止所有声道，清空渐变并释放 sink。可重复调用。
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_fades.clear()
	_volumes.clear()
	stop_all()
	_sink = null


func _lowest_voice_index() -> int:
	var lowest: int = 0
	for index: int in range(1, _voices.size()):
		if int(_voices[index].priority) < int(_voices[lowest].priority):
			lowest = index
	return lowest


func _valid_volume(bus: StringName, value: float) -> bool:
	return not bus.is_empty() and is_finite(value) and value >= 0.0 and value <= 1.0


func _apply_volume(bus: StringName, value: float) -> void:
	_volumes[bus] = value
	if _sink != null:
		_sink.set_volume(bus, value)
