class_name GmgfSpawn
extends RefCounted
## 单次遭遇的波次调度。宿主接管生成的节点并决定时间和位置。

enum State { IDLE, RUNNING, COMPLETED }

const INVALID_STATE: StringName = &"invalid_state"
const INVALID_SCENE: StringName = &"invalid_scene"

var _state: State = State.IDLE
var _waves: Array[GmgfSpawnWave] = []
var _max_active: int = 0
var _active_ids: Dictionary[int, bool] = {}
var _completed_waves: int = 0
var _spawned_in_wave: int = 0
var _remaining_usec: int = 0
var _advancing: bool = false


## 复制波次字段，场景资源由宿主按只读共享。空计划立即完成。
func start(waves: Array[GmgfSpawnWave], max_active: int) -> GmgfResult:
	if _state != State.IDLE:
		return GmgfResult.failure(INVALID_STATE, "请先释放当前波次计划")
	if max_active <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "在场上限必须为正数")
	var plan: Array[GmgfSpawnWave] = []
	for index: int in range(waves.size()):
		var wave: GmgfSpawnWave = waves[index]
		if wave == null or wave.scene == null:
			return GmgfResult.failure(GmgfResult.MISSING_FIELD, "第 %d 波缺少生成场景" % [index + 1])
		if not wave.scene.can_instantiate():
			return GmgfResult.failure(INVALID_SCENE, "第 %d 波场景无法实例化" % [index + 1])
		if wave.count <= 0 or wave.delay_usec < 0:
			return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "第 %d 波要求正数量和非负等待时间" % [index + 1])
		var entry: GmgfSpawnWave = GmgfSpawnWave.new()
		entry.scene = wave.scene
		entry.count = wave.count
		entry.delay_usec = wave.delay_usec
		plan.append(entry)
	_waves = plan
	_max_active = max_active
	if _waves.is_empty():
		_state = State.COMPLETED
	else:
		_remaining_usec = _waves[0].delay_usec
		_state = State.RUNNING
	return GmgfResult.success(null)


## 成功时 value 为宿主接管的 Array[Node]，顺序与波次配置一致。
func advance(delta_usec: int) -> GmgfResult:
	if _advancing:
		return GmgfResult.failure(INVALID_STATE, "生成过程中不能再次推进")
	if delta_usec < 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "推进时间不能为负数")
	var units: Array[Node] = []
	if _state != State.RUNNING:
		return GmgfResult.success(units)

	# 节点已销毁也会腾出名额。保留实例 ID 以支持宿主提前退役单位。
	for id: int in _active_ids.keys():
		if not is_instance_id_valid(id):
			_active_ids.erase(id)
	var slots: int = _max_active - _active_ids.size()
	var completed: int = _completed_waves
	var spawned: int = _spawned_in_wave
	var wait_usec: int = _remaining_usec
	_advancing = true
	while completed < _waves.size():
		if delta_usec < wait_usec:
			wait_usec -= delta_usec
			break
		delta_usec -= wait_usec
		wait_usec = 0
		if slots == 0:
			break
		var wave: GmgfSpawnWave = _waves[completed]
		var quantity: int = mini(slots, wave.count - spawned)
		if not wave.scene.can_instantiate():
			return _discard_batch(units, completed)
		for index: int in range(quantity):
			var unit: Node = wave.scene.instantiate()
			if unit == null:
				return _discard_batch(units, completed)
			units.append(unit)
		slots -= quantity
		spawned += quantity
		if spawned < wave.count:
			break
		completed += 1
		spawned = 0
		if completed < _waves.size():
			wait_usec = _waves[completed].delay_usec

	for unit: Node in units:
		_active_ids[unit.get_instance_id()] = true
	_completed_waves = completed
	_spawned_in_wave = spawned
	_remaining_usec = wait_usec
	if completed == _waves.size():
		_state = State.COMPLETED
	_advancing = false
	return GmgfResult.success(units)


## 从在场计数移除宿主已退役的单位，节点的生命周期仍由宿主管理。
func release(unit: Node) -> bool:
	if _advancing or not is_instance_valid(unit):
		return false
	return _active_ids.erase(unit.get_instance_id())


func state() -> State:
	return _state


func wave_count() -> int:
	return _waves.size()


func completed_waves() -> int:
	return _completed_waves


func spawned_in_wave() -> int:
	return _spawned_in_wave


func remaining_usec() -> int:
	return _remaining_usec


func active_count() -> int:
	var count: int = 0
	for id: int in _active_ids:
		if is_instance_id_valid(id):
			count += 1
	return count


## 清空本轮计划和追踪，宿主持有的单位仍归宿主。
func dispose() -> bool:
	if _advancing:
		return false
	_waves.clear()
	_active_ids.clear()
	_max_active = 0
	_completed_waves = 0
	_spawned_in_wave = 0
	_remaining_usec = 0
	_state = State.IDLE
	return true


func _discard_batch(units: Array[Node], wave_index: int) -> GmgfResult:
	for unit: Node in units:
		unit.free()
	_advancing = false
	return GmgfResult.failure(INVALID_SCENE, "第 %d 波场景无法实例化" % [wave_index + 1])
