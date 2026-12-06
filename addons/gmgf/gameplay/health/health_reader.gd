class_name GmgfHealthReader
extends RefCounted
## 只读消费者：缓存最近一次 HEALTH_CHANGED 携带的值，不持有任何可写生命状态。
## 本类没有任何写入路径，只缓存 `_last`；权威状态仍由 GmgfHealthComponent 改写。
## 订阅按总线上的 HEALTH_CHANGED 主题接收。共享一条总线的多个实体应各自持有
## 独立的 reader（同一 reader 只应服务一条权威事件流）。

var _authority: GmgfHealthComponent
var _bus: GmgfEventBus
var _token: int = 0
var _last: float = NAN
var _last_maximum: float = NAN
var _received: int = 0
var _disposed: bool = false


## 绑定权威组件与其事件总线。重复绑定返回 ERR_ALREADY_IN_USE。
## 只建立一次订阅，不读取权威的当前值：收到首个事件前 read() 返回 NAN。
func bind(health: GmgfHealthComponent, bus: GmgfEventBus) -> Error:
	if _disposed:
		return ERR_UNAVAILABLE
	if _authority != null or _bus != null:
		return ERR_ALREADY_IN_USE
	if health == null or bus == null:
		return ERR_INVALID_PARAMETER
	if bus.is_disposed():
		return ERR_UNAVAILABLE
	var token: int = bus.subscribe(GmgfHealthComponent.HEALTH_CHANGED, _on_health_changed)
	if token == 0:
		return ERR_UNAVAILABLE
	_authority = health
	_bus = bus
	_token = token
	return OK


## 最近一次 HEALTH_CHANGED 带来的当前生命值。未收到过或已释放时返回 NAN。
func read() -> float:
	return _last


## 累计收到的事件条数。只增不减，释放后保留历史值。
func received_count() -> int:
	return _received


## 当前缓存副本 {"health": float, "max": float, "received": int}。
func snapshot() -> Dictionary:
	return {"health": _last, "max": _last_maximum, "received": _received}


## 退订并清除缓存值，保留接收计数。可重复调用。
func dispose() -> Error:
	if _disposed:
		return OK
	_disposed = true
	if _bus != null and _token != 0:
		_bus.unsubscribe(_token)
	_bus = null
	_authority = null
	_token = 0
	_last = NAN
	_last_maximum = NAN
	return OK


func _on_health_changed(event: GmgfEvent) -> void:
	if _disposed:
		return
	_last = event.payload.get("current_health", NAN)
	_last_maximum = event.payload.get("maximum_health", NAN)
	_received += 1
