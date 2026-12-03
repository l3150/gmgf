extends RefCounted


static func run(record: Callable) -> void:
	_check_single_rejection(record)
	_check_atomic_payment(record)
	_check_payment_order(record)
	_check_exact_amounts(record)
	_check_validation(record)
	_check_lifecycle(record)
	_check_engine_boundary(record)


static func _check_single_rejection(record: Callable) -> void:
	var wallet: GmgfWallet = GmgfWallet.new()
	_expect(record, "登记 alpha 并返回 ID", wallet.declare(_definition(&"alpha")).value, &"alpha")
	_expect(record, "初始余额为零", wallet.balance(&"alpha"), 0)
	_expect(record, "首次入账返回余额", wallet.credit(&"alpha", 7).value, 7)
	var before: Dictionary[StringName, int] = wallet.snapshot()
	var result: GmgfResult = wallet.pay({&"alpha": 8})
	_expect(record, "F034-A1 单币种余额不足拒绝且余额不变",
		[result.ok, result.code, result.message, before, wallet.snapshot()],
		[false, &"insufficient_balance", "货币 alpha 需要 8，余额 7", {&"alpha": 7}, {&"alpha": 7}])
	_expect(record, "余额不足的支付结果没有剩余余额字典", result.value, null)


static func _check_atomic_payment(record: Callable) -> void:
	var wallet: GmgfWallet = GmgfWallet.new()
	wallet.declare(_definition(&"alpha"))
	wallet.declare(_definition(&"beta"))
	wallet.declare(_definition(&"gamma"))
	wallet.credit(&"alpha", 10)
	wallet.credit(&"beta", 2)
	wallet.credit(&"gamma", 30)
	var before: Dictionary[StringName, int] = wallet.snapshot()
	var costs: Dictionary[StringName, int] = {&"alpha": 4, &"beta": 3}
	var result: GmgfResult = wallet.pay(costs)
	_expect(record, "F034-A2 多币种任一余额不足则整笔回滚",
		[result.ok, result.code, result.message, before, wallet.snapshot()],
		[false, &"insufficient_balance", "货币 beta 需要 3，余额 2",
			{&"alpha": 10, &"beta": 2, &"gamma": 30}, {&"alpha": 10, &"beta": 2, &"gamma": 30}])
	_expect(record, "被拒支付保留调用方请求", costs, {&"alpha": 4, &"beta": 3})
	_expect(record, "补足缺额后可重试原请求", wallet.credit(&"beta", 1).value, 3)
	var funded: Dictionary[StringName, int] = wallet.snapshot()
	result = wallet.pay(costs)
	_expect(record, "F034-A3 支付成功后按币种精确减少",
		[result.ok, funded, result.value, wallet.snapshot()],
		[true, {&"alpha": 10, &"beta": 3, &"gamma": 30},
			{&"alpha": 6, &"beta": 0}, {&"alpha": 6, &"beta": 0, &"gamma": 30}])
	_expect(record, "成功支付保留调用方请求", costs, {&"alpha": 4, &"beta": 3})
	result.value[&"alpha"] = 100
	_expect(record, "修改支付结果不影响余额", wallet.balance(&"alpha"), 6)
	before.clear()
	_expect(record, "修改查询副本不影响钱包", wallet.snapshot(), {&"alpha": 6, &"beta": 0, &"gamma": 30})
	var first: GmgfResult = wallet.pay({&"beta": 1, &"alpha": 7})
	var second: GmgfResult = wallet.pay({&"alpha": 7, &"beta": 1})
	_expect(record, "多项不足时按稳定 ID 报告首个失败",
		[first.message, second.message], ["货币 alpha 需要 7，余额 6", "货币 alpha 需要 7，余额 6"])
	_expect(record, "F034-D1 反序请求 beta=1、alpha=7 仍先报告 alpha",
		[first.ok, first.code, first.message, first.value],
		[false, &"insufficient_balance", "货币 alpha 需要 7，余额 6", null])


static func _check_payment_order(record: Callable) -> void:
	const ALPHA: StringName = &"alpha"
	const BETA: StringName = &"beta"
	const GAMMA: StringName = &"gamma"
	const ORDERS: Array[Array] = [
		[ALPHA, BETA, GAMMA], [ALPHA, GAMMA, BETA],
		[BETA, ALPHA, GAMMA], [BETA, GAMMA, ALPHA],
		[GAMMA, ALPHA, BETA], [GAMMA, BETA, ALPHA],
	]
	var initial: Dictionary[StringName, int] = {GAMMA: 5, BETA: 1, ALPHA: 6}
	var amounts: Dictionary[StringName, int] = {ALPHA: 7, BETA: 2, GAMMA: 3}
	var paid: Dictionary[StringName, int] = {ALPHA: 0, BETA: 0, GAMMA: 2}
	for order: Array in ORDERS:
		var wallet: GmgfWallet = GmgfWallet.new()
		for id: StringName in initial:
			wallet.declare(_definition(id))
			wallet.credit(id, initial[id])
		var costs: Dictionary[StringName, int] = {}
		for id: StringName in order:
			costs[id] = amounts[id]
		var result: GmgfResult = wallet.pay(costs)
		_expect(record, "F034-D2 请求顺序 %s 的首项不足按 ID 文本确定" % str(order),
			[result.ok, result.code, result.message, result.value],
			[false, &"insufficient_balance", "货币 alpha 需要 7，余额 6", null])
		_expect(record, "F034-D3 请求顺序 %s 被拒后保留全部余额" % str(order),
			wallet.snapshot(), initial)
		wallet.credit(ALPHA, 1)
		wallet.credit(BETA, 1)
		result = wallet.pay(costs)
		var returned_ids: Array = result.value.keys() if result.value is Dictionary else []
		_expect(record, "F034-D4 请求顺序 %s 补足后精确扣款并按 ID 返回余额" % str(order),
			[result.ok, result.value, returned_ids, wallet.snapshot()],
			[true, paid, [ALPHA, BETA, GAMMA], paid])


static func _check_exact_amounts(record: Callable) -> void:
	const MAX_BALANCE: int = 9223372036854775807
	var wallet: GmgfWallet = GmgfWallet.new()
	wallet.declare(_definition(&"alpha"))
	_expect(record, "余额支持有符号 64 位整数上限", wallet.credit(&"alpha", MAX_BALANCE).value, MAX_BALANCE)
	_expect(record, "入账溢出时拒绝并保留上限余额",
		[wallet.credit(&"alpha", 1).code, wallet.balance(&"alpha")], [&"out_of_range", MAX_BALANCE])
	_expect(record, "超过浮点整数精度的余额仍精确扣除一单位",
		wallet.pay({&"alpha": 1}).value, {&"alpha": MAX_BALANCE - 1})
	_expect(record, "可精确付清大额余额",
		[wallet.pay({&"alpha": MAX_BALANCE - 1}).ok, wallet.balance(&"alpha")], [true, 0])


static func _check_validation(record: Callable) -> void:
	var wallet: GmgfWallet = GmgfWallet.new()
	_expect(record, "缺少定义与空 ID 均拒绝登记",
		[wallet.declare(null).code, wallet.declare(_definition(&"")).code], [&"missing_field", &"missing_field"])
	wallet.declare(_definition(&"alpha"))
	wallet.declare(_definition(&"beta"))
	wallet.credit(&"alpha", 12)
	wallet.credit(&"beta", 3)
	_expect(record, "重复登记保留原余额",
		[wallet.declare(_definition(&"alpha")).code, wallet.balance(&"alpha")], [&"currency_already_declared", 12])
	_expect(record, "未知币种查询返回零", wallet.balance(&"unknown"), 0)
	_expect(record, "未知币种无法入账", wallet.credit(&"unknown", 1).code, &"currency_not_declared")
	_expect(record, "零或负数入账均拒绝",
		[wallet.credit(&"alpha", 0).code, wallet.credit(&"alpha", -1).code], [&"out_of_range", &"out_of_range"])
	_expect(record, "空支付拒绝", wallet.pay({}).code, &"missing_field")
	_expect(record, "未登记币种使混合支付失败",
		wallet.pay({&"alpha": 1, &"unknown": 1}).code, &"currency_not_declared")
	_expect(record, "任一零或负数费用使混合支付失败",
		[wallet.pay({&"alpha": 1, &"beta": 0}).code, wallet.pay({&"alpha": 1, &"beta": -1}).code],
		[&"out_of_range", &"out_of_range"])
	_expect(record, "非法请求之后全部余额及登记保持原状",
		wallet.snapshot(), {&"alpha": 12, &"beta": 3})


static func _check_lifecycle(record: Callable) -> void:
	var definition: GmgfCurrencyDefinition = _definition(&"alpha")
	var definition_ref: WeakRef = weakref(definition)
	var wallet: GmgfWallet = GmgfWallet.new()
	var other: GmgfWallet = GmgfWallet.new()
	wallet.declare(definition)
	other.declare(definition)
	definition.id = &"edited"
	definition = null
	_expect(record, "钱包复制 ID 并放开共享定义引用", definition_ref.get_ref(), null)
	wallet.credit(&"alpha", 5)
	other.credit(&"alpha", 2)
	var payment: GmgfResult = wallet.pay({&"alpha": 1})
	_expect(record, "同定义的钱包独立记账且保留初始 ID",
		[wallet.snapshot(), other.snapshot()], [{&"alpha": 4}, {&"alpha": 2}])
	wallet.dispose()
	wallet.dispose()
	_expect(record, "重复释放后钱包无登记或余额", [wallet.snapshot(), wallet.balance(&"alpha")], [{}, 0])
	_expect(record, "释放后登记、入账、支付均拒绝",
		[wallet.declare(_definition(&"beta")).code, wallet.credit(&"alpha", 1).code, wallet.pay({&"alpha": 1}).code],
		[&"disposed", &"disposed", &"disposed"])
	_expect(record, "释放后其他钱包和已返回的支付结果仍可使用",
		[other.credit(&"alpha", 1).value, payment.value], [3, {&"alpha": 4}])


static func _check_engine_boundary(record: Callable) -> void:
	var directory: String = "res://addons/gmgf/gameplay/currency/"
	var hits: PackedStringArray = []
	for filename: String in ["currency_definition.gd", "wallet.gd"]:
		var source: String = FileAccess.get_file_as_string(directory + filename)
		if source.is_empty():
			hits.append(filename + " 读取失败")
		for token: String in ["res://", "get_tree", "AudioServer", "Input.", "ResourceLoader", "SceneTree", "randi(", "randf(", "OS."]:
			if token in source:
				hits.append(filename + " " + token)
	_expect(record, "货币代码无引擎访问、资源路径及全局随机调用", hits, PackedStringArray())


static func _definition(id: StringName) -> GmgfCurrencyDefinition:
	var definition: GmgfCurrencyDefinition = GmgfCurrencyDefinition.new()
	definition.id = id
	return definition


static func _expect(record: Callable, name: String, actual: Variant, expected: Variant) -> void:
	record.call(actual == expected, "%s 实测=%s，期望=%s" % [name, str(actual), str(expected)])
