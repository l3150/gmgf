class_name GmgfServiceRegistry
extends RefCounted
## 宿主在一轮装配内拥有的服务索引。

var _services: Dictionary[StringName, Object] = {}


## 登记有效对象。空名称、无效对象或重复名称返回错误。
func register(service_name: StringName, instance: Object) -> Error:
	if service_name.is_empty() or not is_instance_valid(instance):
		return ERR_INVALID_PARAMETER
	if has(service_name):
		return ERR_ALREADY_EXISTS
	_services[service_name] = instance
	return OK


## 返回名称是否已登记。
func has(service_name: StringName) -> bool:
	return _services.has(service_name)


## 按登记顺序返回当前服务名的副本。
func names() -> Array[StringName]:
	return _services.keys()


## 为原生 Object.get(name) 提供服务查找。用 has(name) 判断名称是否已登记。
func _get(property: StringName) -> Variant:
	return _services.get(property)


func _clear() -> void:
	_services.clear()
