class_name GmgfModuleInstance
extends RefCounted
## 每次启动由工厂创建并交给宿主的模块实例。


## 准备实例状态。依赖已注入，失败时宿主仍会清理本实例。
func initialize() -> Error:
	return OK


## 激活已初始化的实例。整组成功后宿主才对外发布服务。
func activate() -> Error:
	return OK


## 停止运行活动。必须能处理部分初始化或部分激活。
func deactivate() -> Error:
	return OK


## 释放模块拥有的资源。必须能处理部分构造或部分初始化。
func dispose() -> Error:
	return OK


## 激活后返回清单声明的服务对象，键为服务名。
func services() -> Dictionary:
	return {}
