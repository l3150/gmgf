class_name GmgfDemoScore
extends GmgfModuleInstance
## 持有一轮装配的计分。

const SERVICE: StringName = &"demo.score"
const MAX_SCORE: int = 100
## 分数快照的当前版本。
const SCHEMA_VERSION: int = 1

var _score: int = 0
var _active: bool = false


## 随宿主激活计分写入。
func activate() -> Error:
	_active = true
	return OK


## 停止接受写入。
func deactivate() -> Error:
	_active = false
	return OK


## 返回加分后的整数。未激活、分值越界或超过上限时保留原值。
func add(delta: int) -> int:
	if _active and delta > 0 and delta <= MAX_SCORE - _score:
		_score += delta
	return _score


## 返回扣分后的整数。未激活、分值越界或余额不足时保留原值。
func deduct(delta: int) -> int:
	if _active and delta > 0 and delta <= _score:
		_score -= delta
	return _score


## 查询当前分数。
func value() -> int:
	return _score


## 导出本模块的存档快照。
func snapshot() -> Dictionary:
	return {"score": _score}


## 校验并还原分数。无效的数据保留当前值。
func restore(data: Dictionary, slot: String) -> GmgfResult:
	var stored: Variant = data.get("score")
	if not stored is int or stored < 0 or stored > MAX_SCORE:
		var subject: String = "%s:modules[\"%s\"].data.score" % [slot, SERVICE]
		var diagnostic: GmgfDiagnostic = GmgfDiagnostic.new(
			&"invalid_score", "存档分数须为 0～%d 的整数" % MAX_SCORE, subject
		)
		return GmgfResult.failure(diagnostic.code, diagnostic.message, [diagnostic])
	_score = stored
	return GmgfResult.success(_score)


## 交给宿主登记的计分实例。
func services() -> Dictionary:
	return {SERVICE: self}
