class_name GmgfTimeModule
extends GmgfModuleInstance
## 持有一轮装配的时间服务及其登记。

## 宿主 Profile 中的模块 ID。
const MODULE_ID: String = "service.time.module"
## 供宿主注入给消费者的服务名称。
const SERVICE_NAME: StringName = &"service.time"

var _registry: GmgfServiceModuleRegistry
var _clock: Callable
var _service: GmgfTimeService


## 注入本轮装配使用的可注销登记表和可选的微秒时钟。
func _init(registry: GmgfServiceModuleRegistry, clock: Callable = Callable()) -> void:
	_registry = registry
	_clock = clock


## 创建供宿主 Profile 使用的模块清单。
static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


## 构造并登记时间服务。登记失败时丢弃本次新实例。
func activate() -> Error:
	if _registry == null:
		return ERR_UNAVAILABLE
	if _service != null:
		return ERR_ALREADY_IN_USE
	var service: GmgfTimeService = GmgfTimeService.new(_clock)
	var error: Error = _registry.register(SERVICE_NAME, service)
	if error != OK:
		service.dispose()
		return error
	_service = service
	return OK


## 返回激活的服务，由宿主统一发布。
func services() -> Dictionary:
	return {} if _service == null else {SERVICE_NAME: _service}


## 撤销自身的登记并释放服务。
func deactivate() -> Error:
	if _service != null:
		_registry.unregister(SERVICE_NAME, _service)
		_service.dispose()
		_service = null
	return OK


## 停用服务并释放时钟和登记表引用。
func dispose() -> Error:
	deactivate()
	_clock = Callable()
	_registry = null
	return OK
