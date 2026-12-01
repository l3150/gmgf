class_name GmgfActionResult
extends RefCounted
## 一次 Demo 动作请求的同步结果。

## 动作是否提交。
var ok: bool
## 请求结束后的分数。
var new_score: int
## 供宿主显示的失败原因，成功时为空。
var message: String


## 创建本次请求的结果。
func _init(succeeded: bool, score: int, reason: String = "") -> void:
	ok = succeeded
	new_score = score
	message = reason
