extends RefCounted

const ITEM: StringName = &"item"
const COIN: StringName = &"coin"
const OTHER_COIN: StringName = &"other_coin"
const MAX_INT: int = 9223372036854775807


class Fixture extends RefCounted:
	var shop: GmgfShop = GmgfShop.new()
	var inventory: GmgfInventory = GmgfInventory.new()
	var wallet: GmgfWallet = GmgfWallet.new()


static func run(record: Callable) -> void:
	_check_buy(record)
	_check_sell(record)
	_check_failed_buy(record)
	_check_failed_sell(record)
	_check_validation(record)
	_check_ownership(record)


static func _check_buy(record: Callable) -> void:
	var fixture: Fixture = _fixture()
	fixture.inventory.add(ITEM, 1)
	var before: Array[int] = _counts(fixture)
	var bought: GmgfResult = fixture.shop.buy(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "F036-A1 买入后商店库存和钱包余额减少，背包收到物品",
		[bought.code, bought.value, before, _counts(fixture)],
		[GmgfResult.OK, 14, [6, 30, 1], [4, 16, 3]])
	_expect(record, "买入只扣报价对应币种", fixture.wallet.balance(OTHER_COIN), 11)
	_expect(record, "买入按背包堆叠上限分槽", fixture.inventory.snapshot(),
		[{"item_id": ITEM, "quantity": 2}, {"item_id": ITEM, "quantity": 1}])

	fixture = _fixture(2, 2, 14)
	var exact: GmgfResult = fixture.shop.buy(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "恰好用尽库存和余额时买入成功",
		[exact.code, exact.value, _counts(fixture)], [GmgfResult.OK, 14, [0, 0, 2]])


static func _check_sell(record: Callable) -> void:
	var fixture: Fixture = _fixture()
	fixture.inventory.add(ITEM, 3)
	var before: Array[int] = _counts(fixture)
	var sold: GmgfResult = fixture.shop.sell(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "F036-A3 卖出后商店库存和钱包余额增加，背包移除物品",
		[sold.code, sold.value, before, _counts(fixture)],
		[GmgfResult.OK, 6, [6, 30, 3], [8, 36, 1]])
	_expect(record, "卖出只增加报价对应币种", fixture.wallet.balance(OTHER_COIN), 11)
	_expect(record, "卖出清理空堆叠", fixture.inventory.snapshot(), [{"item_id": ITEM, "quantity": 1}])
	fixture = _fixture(0, 1, 0)
	fixture.inventory.add(ITEM, 1)
	var restocked: GmgfResult = fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet)
	_expect(record, "零库存商品也能接收卖出",
		[restocked.code, _counts(fixture)], [GmgfResult.OK, [1, 3, 0]])
	fixture.wallet.credit(COIN, 4)
	_expect(record, "买入回补物品后库存归零",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OK, [0, 0, 1]])


static func _check_failed_buy(record: Callable) -> void:
	var fixture: Fixture = _fixture(1)
	var before: Array[int] = _counts(fixture)
	var rejected: GmgfResult = fixture.shop.buy(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "F036-A2 库存不足时拒绝买入，货币及两处物品数量不变",
		[rejected.ok, rejected.code, before, _counts(fixture)],
		[false, GmgfShop.INSUFFICIENT_STOCK, [1, 30, 0], [1, 30, 0]])
	_expect(record, "库存拒绝后可按当前库存重新买入",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OK, [0, 23, 1]])

	fixture = _fixture(6, 1)
	fixture.inventory.add(ITEM, 1)
	var slots: Array[Dictionary] = fixture.inventory.snapshot()
	var balances: Dictionary[StringName, int] = fixture.wallet.snapshot()
	rejected = fixture.shop.buy(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "背包容量不足时整笔买入失败，库存、全部币种和堆叠保持原样",
		[rejected.code, fixture.shop.stock(ITEM), fixture.wallet.snapshot(), fixture.inventory.snapshot()],
		[GmgfInventory.CAPACITY_EXCEEDED, 6, balances, slots])
	_expect(record, "容量拒绝后将买入量减到一件可成功扣款",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OK, [5, 23, 2]])

	fixture = _fixture(6, 2, 6)
	_expect(record, "余额不足时库存与背包均不变",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfWallet.INSUFFICIENT_BALANCE, [6, 6, 0]])

	fixture = _fixture()
	fixture.inventory.dispose()
	_expect(record, "已释放背包拒绝接收时恢复整笔扣款",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfInventory.DISPOSED, [6, 30, 0]])
	fixture.inventory = GmgfInventory.new()
	fixture.inventory.configure(2)
	_expect(record, "背包未声明商品时恢复整笔扣款",
		[fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfInventory.ITEM_NOT_DECLARED, [6, 30, 0]])


static func _check_failed_sell(record: Callable) -> void:
	var fixture: Fixture = _fixture(6, 2, MAX_INT - 6)
	fixture.inventory.add(ITEM, 1)
	var balances: Dictionary[StringName, int] = fixture.wallet.snapshot()
	var slots: Array[Dictionary] = fixture.inventory.snapshot()
	var rejected: GmgfResult = fixture.shop.sell(ITEM, 2, fixture.inventory, fixture.wallet)
	_expect(record, "物品不足时冲销达到余额上限的卖出入账，保留库存和堆叠",
		[rejected.code, fixture.shop.stock(ITEM), fixture.wallet.snapshot(), fixture.inventory.snapshot()],
		[GmgfInventory.INSUFFICIENT_QUANTITY, 6, balances, slots])
	_expect(record, "卖出最后一件物品后，可用数量为零且余额正确",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OK, [7, MAX_INT - 3, 0]])
	_expect(record, "空背包拒绝卖出并冲销入账",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfInventory.ITEM_NOT_FOUND, [7, MAX_INT - 3, 0]])

	fixture = _fixture(6, 2, MAX_INT - 2)
	fixture.inventory.add(ITEM, 1)
	_expect(record, "钱包余额将溢出时，卖出保留原物品和原余额",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OUT_OF_RANGE, [6, MAX_INT - 2, 1]])
	fixture.wallet.dispose()
	_expect(record, "已释放钱包拒绝卖出，背包和库存不变",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfWallet.DISPOSED, [6, 0, 1]])
	fixture.wallet = GmgfWallet.new()
	_expect(record, "未登记币种时买卖均被拒绝",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code,
			fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfWallet.CURRENCY_NOT_DECLARED, GmgfWallet.CURRENCY_NOT_DECLARED, [6, 0, 1]])

	fixture = _fixture(MAX_INT - 1)
	fixture.inventory.add(ITEM, 2)
	_expect(record, "库存将溢出时整笔拒绝卖出",
		[fixture.shop.sell(ITEM, 2, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OUT_OF_RANGE, [MAX_INT - 1, 30, 2]])
	_expect(record, "允许卖出至库存整数上限",
		[fixture.shop.sell(ITEM, 1, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OK, [MAX_INT, 33, 1]])


static func _check_validation(record: Callable) -> void:
	var fixture: Fixture = _fixture()
	var shop: GmgfShop = fixture.shop
	_expect(record, "空报价和缺少 ID 的报价均被拒绝",
		[shop.declare(null).code, shop.declare(GmgfShopOffer.new()).code],
		[GmgfResult.MISSING_FIELD, GmgfResult.MISSING_FIELD])
	var offer: GmgfShopOffer = _offer()
	offer.item_id = &"other"
	_expect(record, "负初始库存不会登记商品",
		[shop.declare(offer, -1).code, shop.offer(offer.item_id)], [GmgfResult.OUT_OF_RANGE, null])
	offer.sell_price = 0
	_expect(record, "零卖出价被拒绝",
		[shop.declare(offer).code, shop.stock(offer.item_id)], [GmgfResult.OUT_OF_RANGE, 0])
	offer.sell_price = 3
	offer.buy_price = -1
	_expect(record, "负买入价被拒绝", shop.declare(offer).code, GmgfResult.OUT_OF_RANGE)
	_expect(record, "价格或库存不能被重复声明覆盖",
		[shop.declare(_offer(), 1).code, shop.offer(ITEM).buy_price, shop.stock(ITEM)],
		[GmgfShop.OFFER_ALREADY_DECLARED, 7, 6])
	_expect(record, "未知物品的报价、库存和交易结果",
		[shop.offer(&"unknown"), shop.stock(&"unknown"),
			shop.buy(&"unknown", 1, fixture.inventory, fixture.wallet).code],
		[null, 0, GmgfShop.OFFER_NOT_DECLARED])
	_expect(record, "缺少交易参与方时拒绝操作",
		[shop.buy(ITEM, 1, null, fixture.wallet).code, shop.sell(ITEM, 1, fixture.inventory, null).code],
		[GmgfResult.MISSING_FIELD, GmgfResult.MISSING_FIELD])
	_expect(record, "非正数量和超出整数范围的总价均被拒绝，所有余额和数量不变",
		[shop.buy(ITEM, 0, fixture.inventory, fixture.wallet).code,
			shop.sell(ITEM, -1, fixture.inventory, fixture.wallet).code,
			shop.buy(ITEM, MAX_INT, fixture.inventory, fixture.wallet).code,
			shop.sell(ITEM, MAX_INT, fixture.inventory, fixture.wallet).code, _counts(fixture)],
		[GmgfResult.OUT_OF_RANGE, GmgfResult.OUT_OF_RANGE, GmgfResult.OUT_OF_RANGE,
			GmgfResult.OUT_OF_RANGE, [6, 30, 0]])


static func _check_ownership(record: Callable) -> void:
	var fixture: Fixture = _fixture()
	var sibling: GmgfShop = GmgfShop.new()
	var definition: GmgfShopOffer = _offer()
	var definition_ref: WeakRef = weakref(definition)
	sibling.declare(definition, 4)
	definition.buy_price = 12
	definition = null
	var queried: GmgfShopOffer = sibling.offer(ITEM)
	queried.buy_price = 15
	_expect(record, "输入和查询的报价均可独立修改，商店只持有内部配置",
		[definition_ref.get_ref(), queried.buy_price, sibling.offer(ITEM).buy_price], [null, 15, 7])
	fixture.shop.buy(ITEM, 1, fixture.inventory, fixture.wallet)
	_expect(record, "交易只更新参与的商店实例", [fixture.shop.stock(ITEM), sibling.stock(ITEM)], [5, 4])
	var inventory_ref: WeakRef = weakref(fixture.inventory)
	var wallet_ref: WeakRef = weakref(fixture.wallet)
	fixture.inventory = null
	fixture.wallet = null
	_expect(record, "交易结束即释放对参与方的引用", [inventory_ref.get_ref(), wallet_ref.get_ref()], [null, null])
	fixture.shop.dispose()
	fixture.shop.dispose()
	_expect(record, "商店释放后清空报价、库存并拒绝登记与交易",
		[fixture.shop.offer(ITEM), fixture.shop.stock(ITEM), fixture.shop.declare(_offer()).code,
			fixture.shop.buy(ITEM, 1, null, null).code, fixture.shop.sell(ITEM, 1, null, null).code],
		[null, 0, GmgfShop.DISPOSED, GmgfShop.DISPOSED, GmgfShop.DISPOSED])
	_expect(record, "释放只影响当前商店", [sibling.offer(ITEM).buy_price, sibling.stock(ITEM)], [7, 4])


static func _fixture(stock: int = 6, capacity: int = 2, balance: int = 30) -> Fixture:
	var fixture: Fixture = Fixture.new()
	fixture.shop.declare(_offer(), stock)
	fixture.inventory.configure(capacity)
	var item: GmgfItemDefinition = GmgfItemDefinition.new()
	item.id = ITEM
	item.stack_limit = 2
	fixture.inventory.declare(item)
	var currency: GmgfCurrencyDefinition = GmgfCurrencyDefinition.new()
	currency.id = COIN
	fixture.wallet.declare(currency)
	if balance > 0:
		fixture.wallet.credit(COIN, balance)
	currency.id = OTHER_COIN
	fixture.wallet.declare(currency)
	fixture.wallet.credit(OTHER_COIN, 11)
	return fixture


static func _offer() -> GmgfShopOffer:
	var offer: GmgfShopOffer = GmgfShopOffer.new()
	offer.item_id = ITEM
	offer.currency_id = COIN
	offer.buy_price = 7
	offer.sell_price = 3
	return offer


static func _counts(fixture: Fixture) -> Array[int]:
	return [fixture.shop.stock(ITEM), fixture.wallet.balance(COIN), fixture.inventory.quantity(ITEM)]


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
