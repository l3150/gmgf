class_name GmgfActionContext
extends RefCounted
## 一次运行的显式依赖容器（SPEC V1.0 §3.2）。无全局拦截器注册表（OD-06）。
## transforms / vetoes 由调用方显式注入；pump / random 为宿主注入点（V1 允许 null）。


var transforms: Array[Callable] = []
var vetoes: Array[Callable] = []
var pump: Variant = null
var random: Variant = null


func has_pump() -> bool:
	return pump != null


func has_random() -> bool:
	return random != null


func chain_sizes() -> Dictionary:
	return {"transforms": transforms.size(), "vetoes": vetoes.size()}
