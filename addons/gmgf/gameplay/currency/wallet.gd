class_name GmgfWallet
extends RefCounted
## 单个所有者的多币种整数余额。由所有者在同一线程同步调用。

const CURRENCY_ALREADY_DECLARED: StringName = &"currency_already_declared"
const CURRENCY_NOT_DECLARED: StringName = &"currency_not_declared"
const INSUFFICIENT_BALANCE: StringName = &"insufficient_balance"
const DISPOSED: StringName = &"disposed"

const _MAX_BALANCE: int = 9223372036854775807

var _balances: Dictionary[StringName, int] = {}
var _disposed: bool = false


## 登记新币种，初始余额为零。成功返回登记的 ID。
func declare(definition: GmgfCurrencyDefinition) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "钱包已释放")
	if definition == null or definition.id.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "货币定义必须有 ID")
	var currency_id: StringName = definition.id
	if _balances.has(currency_id):
		return GmgfResult.failure(CURRENCY_ALREADY_DECLARED, "货币 ID 已声明：%s" % currency_id)
	_balances[currency_id] = 0
	return GmgfResult.success(currency_id)


## 为已登记的币种增加正整数余额。成功返回入账后余额。
func credit(currency_id: StringName, amount: int) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "钱包已释放")
	if not _balances.has(currency_id):
		return GmgfResult.failure(CURRENCY_NOT_DECLARED, "货币 ID 未声明：%s" % currency_id)
	var current: int = _balances[currency_id]
	if amount <= 0 or amount > _MAX_BALANCE - current:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "入账数量必须为正且余额不得超出整数范围")
	_balances[currency_id] = current + amount
	return GmgfResult.success(_balances[currency_id])


## 核对整笔费用后提交。成功返回所扣币种的剩余余额副本。
func pay(costs: Dictionary[StringName, int]) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "钱包已释放")
	if costs.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "支付至少需要一个币种")

	var currency_ids: Array[StringName] = costs.keys()
	currency_ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var remaining: Dictionary[StringName, int] = {}
	for currency_id: StringName in currency_ids:
		if not _balances.has(currency_id):
			return GmgfResult.failure(CURRENCY_NOT_DECLARED, "货币 ID 未声明：%s" % currency_id)
		var amount: int = costs[currency_id]
		if amount <= 0:
			return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "货币 %s 的扣款必须为正数" % currency_id)
		var current: int = _balances[currency_id]
		if amount > current:
			return GmgfResult.failure(INSUFFICIENT_BALANCE,
				"货币 %s 需要 %d，余额 %d" % [currency_id, amount, current])
		remaining[currency_id] = current - amount

	_balances.merge(remaining, true)
	return GmgfResult.success(remaining)


func balance(currency_id: StringName) -> int:
	return _balances.get(currency_id, 0)


## 返回所有已登记币种的余额副本。
func snapshot() -> Dictionary[StringName, int]:
	return _balances.duplicate()


## 清空余额与登记并永久关闭。可重复调用。
func dispose() -> void:
	_disposed = true
	_balances.clear()
