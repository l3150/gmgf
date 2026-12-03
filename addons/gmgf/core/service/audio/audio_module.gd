class_name GmgfAudioModule
extends GmgfModuleInstance
## 持有一轮装配的音频服务及其登记。

## 宿主 Profile 中的模块 ID。
const MODULE_ID: String = "service.audio.module"
## 宿主发布的服务名称。
const SERVICE_NAME: StringName = &"service.audio"

var _registry: GmgfServiceModuleRegistry
var _sink: GmgfAudioSink
var _service: GmgfAudioService


## 注入可注销登记表及可选的宿主 sink。
func _init(registry: GmgfServiceModuleRegistry, sink: GmgfAudioSink = null) -> void:
	_registry = registry
	_sink = sink


## 创建供宿主 Profile 使用的模块清单。
static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


## 构造并登记音频服务。
func activate() -> Error:
	if _registry == null:
		return ERR_UNAVAILABLE
	if _service != null:
		return ERR_ALREADY_IN_USE
	var service: GmgfAudioService = GmgfAudioService.new(_sink)
	var error: Error = _registry.register(SERVICE_NAME, service)
	if error != OK:
		service.dispose()
		return error
	_service = service
	return OK


## 返回激活的服务，由宿主统一发布。
func services() -> Dictionary:
	return {} if _service == null else {SERVICE_NAME: _service}


## 注销并释放当前服务。重复停用安全。
func deactivate() -> Error:
	if _service != null:
		_registry.unregister(SERVICE_NAME, _service)
		_service.dispose()
		_service = null
	return OK


## 停用服务并释放登记表和 sink 引用。
func dispose() -> Error:
	deactivate()
	_registry = null
	_sink = null
	return OK
