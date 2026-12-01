class_name GmgfEvent
extends RefCounted
## 一次已经提交的领域事实。订阅者应只读使用。

## 领域事件名。
var name: StringName
## 发布者提供的事实数据。
var payload: Dictionary
## 发布总线内从 1 开始递增的序号。
var sequence: int


## 由总线封装事实及其发布序号。
func _init(event_name: StringName, event_payload: Dictionary, event_sequence: int) -> void:
	name = event_name
	payload = event_payload
	sequence = event_sequence
