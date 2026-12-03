# F036 商店与交易

宿主按需为单家商店创建 `GmgfShop` 并登记商品。商店拥有报价副本和库存。每次交易显式接收同一顾客的 `GmgfInventory` 和 `GmgfWallet`，两者仍由宿主管理。背包须声明参与交易的物品，钱包须登记该商品的币种。宿主在同一线程同步执行交易和参与方的其他写入，停用时调用 `dispose()`。

`GmgfShopOffer` 包含 `item_id`、`currency_id`、`buy_price` 和 `sell_price`。每家商店为每种物品登记一个报价，同一报价的两个单价使用同一币种，按该币种的最小单位表示为正整数。初始库存是登记时传入的非负整数，默认 `0`。

| API | 行为 |
|---|---|
| `declare(definition: GmgfShopOffer, initial_stock: int = 0) -> GmgfResult` | 复制报价并设置初始库存，成功返回物品 ID。 |
| `offer(item_id: StringName) -> GmgfShopOffer` | 返回独立报价副本，未登记或已释放时返回 `null`。 |
| `stock(item_id: StringName) -> int` | 返回当前库存，未登记或已释放时返回 `0`。 |
| `buy(item_id: StringName, amount: int, inventory: GmgfInventory, wallet: GmgfWallet) -> GmgfResult` | 整笔扣款并把指定正整数数量从商店移入背包，成功返回扣款总额。 |
| `sell(item_id: StringName, amount: int, inventory: GmgfInventory, wallet: GmgfWallet) -> GmgfResult` | 整笔入账并把指定正整数数量从背包移入商店，成功返回入账总额。 |
| `dispose() -> void` | 清空报价与库存并永久关闭实例，可重复调用。 |

交易校验商品、数量、总价和商店库存，随后操作钱包与背包。背包拒绝时，商店在同一次调用内冲销对应的钱包变动，库存和背包按原样保留。所有步骤同步执行且没有回调。宿主按成功结果接续展示或通知。

| 失败码 | 条件 |
|---|---|
| `missing_field` | 报价或报价 ID 缺失，或交易缺少背包或钱包。 |
| `offer_already_declared`、`offer_not_declared` | 重复登记物品，或交易使用未登记的物品。 |
| `out_of_range` | 负初始库存、非正单价或交易量，或总价、库存或参与方数值超出整数范围。 |
| `insufficient_stock` | 买入量大于商店库存，失败说明包含请求量及当前库存。 |
| `disposed` | 商店或交易参与方已释放，失败说明指出对应对象。 |

其余参与方错误沿用背包和钱包返回的代码与说明。现有调用、事件与存档协议兼容。库存由本商店实例持有，参与者引用只在调用期间使用。

`--suite=shop` 的 `F036-A1`、`F036-A2` 和 `F036-A3` 分别打印买入、库存不足拒绝和卖出的前后数量。套件同时覆盖背包拒绝后的冲销、余额与库存溢出、配置隔离和释放。
