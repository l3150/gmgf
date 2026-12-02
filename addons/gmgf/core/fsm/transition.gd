class_name GmgfTransition
extends RefCounted
## 一条表驱动的转换定义。

## 来源状态 ID。
var from_state: StringName
## 目标状态 ID。
var to_state: StringName
## 匹配的请求触发器。
var trigger: StringName
## 可选守卫，接收实际上下文并返回 bool。
var guard: Callable
## 数值较大的转换优先。
var priority: int
## 请求未提供上下文时使用的默认值。
var context: Variant


## 创建转换定义，缺省守卫放行，缺省优先级为零。
static func create(
	from_state: StringName, to_state: StringName, trigger: StringName,
	guard: Callable = Callable(), priority: int = 0
) -> GmgfTransition:
	var transition: GmgfTransition = GmgfTransition.new()
	transition.from_state = from_state
	transition.to_state = to_state
	transition.trigger = trigger
	transition.guard = guard
	transition.priority = priority
	return transition


## 生成独立的六字段记录，空请求上下文使用定义的默认值。
func materialize(actual_context: Variant) -> Dictionary:
	return {
		"from": from_state,
		"to": to_state,
		"trigger": trigger,
		"guard": guard,
		"priority": priority,
		"context": context if actual_context == null else actual_context,
	}
