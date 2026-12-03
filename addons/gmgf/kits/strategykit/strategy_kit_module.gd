class_name GmgfStrategyKitModule
extends GmgfModuleInstance
## Publishes one tactical match session per enabled host startup.

const MODULE_ID: String = "kit.strategykit.module"
const SERVICE_NAME: StringName = &"kit.strategykit"

var _kit: GmgfStrategyKit


static func manifest() -> GmgfModule:
	var definition: GmgfModule = GmgfModule.new()
	definition.id = MODULE_ID
	definition.version = "0.1.0"
	definition.provides = PackedStringArray([String(SERVICE_NAME)])
	return definition


func activate() -> Error:
	if _kit != null:
		return ERR_ALREADY_IN_USE
	_kit = GmgfStrategyKit.new()
	return OK


func services() -> Dictionary:
	return {} if _kit == null else {SERVICE_NAME: _kit}


func deactivate() -> Error:
	if _kit != null:
		_kit.dispose()
		_kit = null
	return OK


func dispose() -> Error:
	return deactivate()
