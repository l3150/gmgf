class_name GmgfRandomService
extends RefCounted
## 持有独立随机流。相同种子和调用顺序产生相同结果。

const WORD_BITS: int = 32
const WORD_MAX: int = 0xffffffff
const WORD_CARDINALITY: float = 4294967296.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _draws: int = 0
var _integer_results: Array[int] = []


## 构造独立随机流，缺省种子为 0。
func _init(seed_value: int = 0) -> void:
	seed_with(seed_value)


## 重置种子、消耗计数和整数结果记录。
func seed_with(seed_value: int) -> void:
	if _rng == null:
		return
	_rng.seed = seed_value
	_draws = 0
	_integer_results.clear()


## 返回闭区间内的整数。倒序端点自动交换。
func next_int(min_incl: int, max_incl: int) -> int:
	if _rng == null:
		return 0
	var result: int = _sample_int(mini(min_incl, max_incl), maxi(min_incl, max_incl))
	_integer_results.append(result)
	return result


## 返回 [0, 1) 内的浮点值。释放后返回 0。
func next_float() -> float:
	if _rng == null:
		return 0.0
	return float(_draw_word()) / WORD_CARDINALITY


## 按概率抽取。概率不大于 0 或无效时返回 false，不小于 1 时返回 true。
func chance(p: float) -> bool:
	if _rng == null or is_nan(p) or p <= 0.0:
		return false
	return p >= 1.0 or next_float() < p


## 从两个有限端点之间抽值。倒序端点自动交换，无效端点返回 0。
func range_float(a: float, b: float) -> float:
	if _rng == null or not is_finite(a) or not is_finite(b):
		return 0.0
	var lower: float = minf(a, b)
	var upper: float = maxf(a, b)
	if lower == upper:
		return lower
	var fraction: float = next_float()
	if lower < 0.0 and upper > 0.0:
		return lower * (1.0 - fraction) + upper * fraction
	return lerpf(lower, upper, fraction)


## 从数组选择一项。空数组或服务已释放时返回 null。
func pick(array: Array) -> Variant:
	if _rng == null or array.is_empty():
		return null
	return array[_sample_int(0, array.size() - 1)]


## 按有限正权重选择 value。无有效项时返回 null，且不推进随机流。
func pick_weighted(entries: Array[Dictionary]) -> Variant:
	if _rng == null:
		return null
	var weights: Array[float] = []
	var largest: float = 0.0
	for entry: Dictionary in entries:
		var raw_weight: Variant = entry.get("weight")
		var weight: float = 0.0
		if entry.has("value") and (raw_weight is int or raw_weight is float):
			var number: float = float(raw_weight)
			if is_finite(number) and number > 0.0:
				weight = number
		weights.append(weight)
		largest = maxf(largest, weight)
	if largest == 0.0:
		return null

	# 先归一化，避免多个大权重相加溢出。
	var total: float = 0.0
	for weight: float in weights:
		total += weight / largest
	var ticket: float = next_float() * total
	var cumulative: float = 0.0
	var last_positive: int = 0
	for index: int in weights.size():
		if weights[index] == 0.0:
			continue
		last_positive = index
		cumulative += weights[index] / largest
		if ticket < cumulative:
			return entries[index]["value"]
	return entries[last_positive]["value"]


## 复制当前种子、随机状态、消耗计数和整数结果记录。释放后返回空字典。
func snapshot() -> Dictionary:
	if _rng == null:
		return {}
	return {"seed": _rng.seed, "state": _rng.state, "draws": _draws, "results": replay_log()}


## 恢复本类产生的快照。非法字段返回错误且保持原状态。
func restore(saved: Dictionary) -> Error:
	if _rng == null:
		return ERR_UNAVAILABLE
	var seed_value: Variant = saved.get("seed")
	var state: Variant = saved.get("state")
	var count: Variant = saved.get("draws")
	var results: Variant = saved.get("results")
	if not seed_value is int or not state is int or not count is int or count < 0 or not results is Array:
		return ERR_INVALID_DATA
	var restored_results: Array[int] = []
	for result: Variant in results:
		if not result is int:
			return ERR_INVALID_DATA
		restored_results.append(result)
	_rng.seed = seed_value
	_rng.state = state
	_draws = count
	_integer_results = restored_results
	return OK


## 返回最近一次播种以来的 next_int 结果副本。恢复快照时记录也随之回退。
func replay_log() -> Array[int]:
	return _integer_results.duplicate()


## 校验重跑相同调用后得到的整数记录。校验不推进随机流。
func replay(record: Array[int]) -> bool:
	return _rng != null and _integer_results == record


## 返回播种以来底层消耗的 32 位随机字数，包含拒绝采样消耗。
func draws() -> int:
	return _draws


## 释放随机发生器并清空记录。重复调用安全。
func dispose() -> void:
	_rng = null
	_draws = 0
	_integer_results.clear()


func _draw_word() -> int:
	_draws += 1
	return _rng.randi()


func _sample_int(lower: int, upper: int) -> int:
	if lower == upper:
		return lower
	var width: int = upper - lower
	if width < 0:
		# 差值超出有符号整数时，在完整 64 位空间内采样。
		var value: int = (_draw_word() << WORD_BITS) | _draw_word()
		while value < lower or value > upper:
			value = (_draw_word() << WORD_BITS) | _draw_word()
		return value
	var mask: int = width
	mask |= mask >> 1
	mask |= mask >> 2
	mask |= mask >> 4
	mask |= mask >> 8
	mask |= mask >> 16
	mask |= mask >> WORD_BITS
	while true:
		var bits: int = _draw_word()
		if mask > WORD_MAX:
			bits = (bits << WORD_BITS) | _draw_word()
		var offset: int = bits & mask
		if offset <= width:
			return lower + offset
	return lower
