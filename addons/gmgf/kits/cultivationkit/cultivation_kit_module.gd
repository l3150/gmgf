class_name GmgfCultivationKitModule
extends GmgfModuleInstance
## Publishes one cultivation session per enabled host startup.

const MODULE_ID: String = "kit.cultivationkit.module"
const SERVICE_NAME: StringName = &"kit.cultivationkit"

var _time: GmgfTimeService
var _random: GmgfRandomService
var _kit: GmgfCultivationKit


static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.requires = PackedStringArray([
		String(GmgfTimeModule.SERVICE_NAME), String(GmgfRandomModule.SERVICE_NAME),
	])
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


func _init(context: GmgfModuleContext) -> void:
	_time = context.services.get(GmgfTimeModule.SERVICE_NAME) as GmgfTimeService
	_random = context.services.get(GmgfRandomModule.SERVICE_NAME) as GmgfRandomService


func activate() -> Error:
	if _time == null or _random == null:
		return ERR_UNCONFIGURED
	if _kit != null:
		return ERR_ALREADY_IN_USE
	_kit = GmgfCultivationKit.new(_time, _random)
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
	_random = null
	return OK
