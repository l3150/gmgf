class_name GmgfShop
extends RefCounted
## 单家商店的商品与库存。宿主在同一线程同步调用。

const OFFER_ALREADY_DECLARED: StringName = &"offer_already_declared"
const OFFER_NOT_DECLARED: StringName = &"offer_not_declared"
const INSUFFICIENT_STOCK: StringName = &"insufficient_stock"
const DISPOSED: StringName = &"disposed"

const _MAX_INT: int = 9223372036854775807


class Listing extends RefCounted:
	var offer: GmgfShopOffer
	var stock: int


var _listings: Dictionary[StringName, Listing] = {}
var _disposed: bool = false


## 在单家商店为物品登记一个报价和初始库存。成功返回物品 ID。
func declare(definition: GmgfShopOffer, initial_stock: int = 0) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "商店已释放")
	if definition == null or definition.item_id.is_empty() or definition.currency_id.is_empty():
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "商品必须有物品 ID 和币种 ID")
	if initial_stock < 0 or definition.buy_price <= 0 or definition.sell_price <= 0:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "初始库存必须非负，买入和卖出单价必须为正数")
	if _listings.has(definition.item_id):
		return GmgfResult.failure(OFFER_ALREADY_DECLARED, "商品已登记：%s" % definition.item_id)

	var listing: Listing = Listing.new()
	listing.offer = GmgfShopOffer.new()
	listing.offer.item_id = definition.item_id
	listing.offer.currency_id = definition.currency_id
	listing.offer.buy_price = definition.buy_price
	listing.offer.sell_price = definition.sell_price
	listing.stock = initial_stock
	_listings[definition.item_id] = listing
	return GmgfResult.success(definition.item_id)


## 从商店买入，成功返回扣款总额。
func buy(item_id: StringName, amount: int, inventory: GmgfInventory, wallet: GmgfWallet) -> GmgfResult:
	return _trade(item_id, amount, inventory, wallet, true)


## 向商店卖出，成功返回入账总额。
func sell(item_id: StringName, amount: int, inventory: GmgfInventory, wallet: GmgfWallet) -> GmgfResult:
	return _trade(item_id, amount, inventory, wallet, false)


## 返回独立报价，商品未登记或商店已释放时返回 null。
func offer(item_id: StringName) -> GmgfShopOffer:
	var listing: Listing = _listings.get(item_id)
	return listing.offer.duplicate() as GmgfShopOffer if listing != null else null


func stock(item_id: StringName) -> int:
	var listing: Listing = _listings.get(item_id)
	return listing.stock if listing != null else 0


## 永久关闭商店并释放报价和库存。可重复调用。
func dispose() -> void:
	_disposed = true
	_listings.clear()


func _trade(
	item_id: StringName, amount: int, inventory: GmgfInventory, wallet: GmgfWallet, buying: bool
) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "商店已释放")
	if inventory == null or wallet == null:
		return GmgfResult.failure(GmgfResult.MISSING_FIELD, "交易需要背包和钱包")
	var listing: Listing = _listings.get(item_id)
	if listing == null:
		return GmgfResult.failure(OFFER_NOT_DECLARED, "商品未登记：%s" % item_id)
	var price: int = listing.offer.buy_price if buying else listing.offer.sell_price
	@warning_ignore("integer_division")
	if amount <= 0 or amount > _MAX_INT / price:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "交易数量必须为正且总价不得超出整数范围")
	if buying and amount > listing.stock:
		return GmgfResult.failure(INSUFFICIENT_STOCK, "请求买入 %d 件，库存 %d 件" % [amount, listing.stock])
	if not buying and amount > _MAX_INT - listing.stock:
		return GmgfResult.failure(GmgfResult.OUT_OF_RANGE, "卖出后商店库存超出整数范围")

	var total: int = price * amount
	var currency_id: StringName = listing.offer.currency_id
	var costs: Dictionary[StringName, int] = {currency_id: total}
	var payment: GmgfResult = wallet.pay(costs) if buying else wallet.credit(currency_id, total)
	if not payment.ok:
		return payment
	var transfer: GmgfResult = inventory.add(item_id, amount) if buying else inventory.remove(item_id, amount)
	if not transfer.ok:
		# 背包操作失败时保持原样。钱包写入到冲销之间没有回调或挂起点。
		var reversal: GmgfResult = wallet.credit(currency_id, total) if buying else wallet.pay(costs)
		assert(reversal.ok, reversal.message)
		return transfer
	listing.stock += -amount if buying else amount
	return GmgfResult.success(total)
