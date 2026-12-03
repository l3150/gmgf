class_name GmgfCardPiles
extends RefCounted
## 单个所有者的牌库、手牌与弃牌堆。所有流转在同一线程同步完成。

enum EmptyPolicy { FAIL, RESHUFFLE_DISCARD }

var _deck: Array[GmgfCardInstance] = []
var _hand: Array[GmgfCardInstance] = []
var _discard: Array[GmgfCardInstance] = []
var _random: GmgfRandomService
var _empty_policy: EmptyPolicy = EmptyPolicy.FAIL
var _disposed: bool = false


## 一次性配置。输入按牌库底到顶排列，允许空牌库与同定义的多张卡。
func configure(
	definitions: Array[GmgfCardDefinition], random: GmgfRandomService,
	empty_policy: EmptyPolicy = EmptyPolicy.FAIL
) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _random != null:
		return ERR_BUSY
	if random == null or empty_policy not in [EmptyPolicy.FAIL, EmptyPolicy.RESHUFFLE_DISCARD]:
		return ERR_INVALID_PARAMETER
	var cards: Array[GmgfCardInstance] = []
	for definition: GmgfCardDefinition in definitions:
		if definition == null or definition.id.is_empty():
			return ERR_INVALID_PARAMETER
		cards.append(GmgfCardInstance.new(definition.id))
	_deck = cards
	_random = random
	_empty_policy = empty_policy
	return OK


## 将牌库顶部的一张卡移入手牌。空牌库返回 null，启用回洗时为下一次抽牌准备牌库。
func draw() -> GmgfCardInstance:
	if _deck.is_empty():
		if _empty_policy == EmptyPolicy.RESHUFFLE_DISCARD and not _discard.is_empty():
			if _shuffle_pile(_discard) == OK:
				_deck = _discard
				_discard = []
		return null
	var card: GmgfCardInstance = _deck.pop_back()
	_hand.append(card)
	return card


## 将指定的手牌实例移入弃牌堆末尾，保留其余手牌的顺序。
func discard(card: GmgfCardInstance) -> Error:
	if _random == null:
		return ERR_UNAVAILABLE
	var index: int = _hand.find(card)
	if index == -1:
		return ERR_DOES_NOT_EXIST
	_hand.remove_at(index)
	_discard.append(card)
	return OK


## 使用注入的随机流洗牌。空牌库和单张牌库不消耗随机状态。
func shuffle() -> Error:
	if _random == null:
		return ERR_UNAVAILABLE
	return _shuffle_pile(_deck)


func deck_size() -> int:
	return _deck.size()


## 返回按牌库底到顶排列的数组副本。
func deck_cards() -> Array[GmgfCardInstance]:
	return _deck.duplicate()


func hand_cards() -> Array[GmgfCardInstance]:
	return _hand.duplicate()


func discarded_cards() -> Array[GmgfCardInstance]:
	return _discard.duplicate()


## 永久关闭并释放卡牌及随机服务的引用。随机流仍由宿主所有。
func dispose() -> void:
	_disposed = true
	_deck.clear()
	_hand.clear()
	_discard.clear()
	_random = null


func _shuffle_pile(cards: Array[GmgfCardInstance]) -> Error:
	for index: int in range(cards.size() - 1, 0, -1):
		# 使用从 1 开始的区间，区分合法结果和服务已释放时返回的 0。
		var position: int = _random.next_int(1, index + 1)
		if position == 0:
			return ERR_UNAVAILABLE
		var swap_index: int = position - 1
		var card: GmgfCardInstance = cards[index]
		cards[index] = cards[swap_index]
		cards[swap_index] = card
	return OK
