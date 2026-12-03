class_name GmgfServiceModuleRegistry
extends GmgfServiceRegistry
## 用于显式注入的登记表，允许模块撤销自己的登记。


## 仅在名称仍由指定实例占用时删除登记。
func unregister(service_name: StringName, instance: Object) -> bool:
	if not has(service_name) or get(service_name) != instance:
		return false
	return _services.erase(service_name)
