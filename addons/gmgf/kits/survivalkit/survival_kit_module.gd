class_name GmgfSurvivalKitModule
extends GmgfModuleInstance
## 为启用本模块的一轮宿主装配发布一份生存会话。

const MODULE_ID: String = "kit.survivalkit.module"
const SERVICE_NAME: StringName = &"kit.survivalkit"

var _time: GmgfTimeService
var _kit: GmgfSurvivalKit


static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.requires = PackedStringArray([String(GmgfTimeModule.SERVICE_NAME)])
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


func _init(context: GmgfModuleContext) -> void:
	_time = context.services.get(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService


func activate() -> Error:
	if _time == null:
		return ERR_UNCONFIGURED
	if _kit != null:
		return ERR_ALREADY_IN_USE
	_kit = GmgfSurvivalKit.new(_time)
	return OK


func services() -> Dictionary:
	return {} if _kit == null else {SERVICE_NAME: _kit}


func deactivate() -> Error:
	if _kit != null:
		_kit.dispose()
		_kit = null
	return OK


func dispose() -> Error:
	deactivate()
	_time = null
	return OK
