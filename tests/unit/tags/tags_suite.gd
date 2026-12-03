extends RefCounted


static func run(record: Callable) -> void:
	_check_registration(record)
	_check_matching(record)
	_check_exclusion(record)
	_check_lifecycle(record)


static func _check_registration(record: Callable) -> void:
	var registry: GmgfTagRegistry = GmgfTagRegistry.new()
	var first: GmgfResult = registry.register_tag(&"state.ready", &"stance")
	record.call(first.ok and first.value == &"state.ready",
		"F020-A1 首次注册成功 ok=%s tag=%s" % [first.ok, first.value])
	var duplicate: GmgfResult = registry.register_tag(&"state.ready", &"stance")
	record.call(not duplicate.ok and duplicate.code == GmgfTagRegistry.DUPLICATE_TAG,
		"F020-A1 重复注册被拒绝 ok=%s code=%s" % [duplicate.ok, duplicate.code])
	var replacement: GmgfResult = registry.register_tag(&"state.ready", &"other_stance")
	var group: GmgfResult = registry.exclusive_group(&"state.ready")
	record.call(replacement.code == GmgfTagRegistry.DUPLICATE_TAG and group.ok and group.value == &"stance",
		"F020-A1 重复注册保留原互斥组 code=%s group_ok=%s group=%s" % [replacement.code, group.ok, group.value])
	var invalid_ids: Array[StringName] = [&"", &".state", &"state.", &"state..ready", &"state. ready"]
	for tag_id: StringName in invalid_ids:
		var invalid: GmgfResult = registry.register_tag(tag_id)
		record.call(not invalid.ok and invalid.code == GmgfTagRegistry.INVALID_TAG,
			"F020-A1 无效标签 ID 被拒绝 ID='%s' ok=%s code=%s" % [tag_id, invalid.ok, invalid.code])
	var bad_group: GmgfResult = registry.register_tag(&"state.waiting", &"stance..group")
	var unknown: GmgfResult = registry.exclusive_group(&"state.waiting")
	record.call(bad_group.code == GmgfTagRegistry.INVALID_GROUP and unknown.code == GmgfTagRegistry.UNKNOWN_TAG,
		"F020-A1 无效互斥组没有写入定义 register=%s lookup=%s" % [bad_group.code, unknown.code])
	var other: GmgfTagRegistry = GmgfTagRegistry.new()
	var independent: GmgfResult = other.register_tag(&"state.ready")
	var other_group: GmgfResult = other.exclusive_group(&"state.ready")
	record.call(independent.ok and other_group.ok and other_group.value == &"",
		"F020-A1 注册表定义相互隔离 ok=%s group_ok=%s group='%s'" % [independent.ok, other_group.ok, other_group.value])


static func _check_matching(record: Callable) -> void:
	var registry: GmgfTagRegistry = GmgfTagRegistry.new()
	registry.register_tag(&"item")
	registry.register_tag(&"item.gear.light")
	registry.register_tag(&"items.gear")
	var tags: GmgfTagSet = GmgfTagSet.new(registry)
	var child: GmgfResult = tags.attach(&"item.gear.light")
	var parent: bool = tags.matches(&"item")
	record.call(child.ok and parent, "F020-A2 层级父级匹配子级 child=%s parent_matches=%s" % [child.value, parent])
	var matches_implicit: bool = tags.matches(&"item.gear")
	var lookup_implicit: GmgfResult = registry.exclusive_group(&"item.gear")
	record.call(matches_implicit and lookup_implicit.code == GmgfTagRegistry.UNKNOWN_TAG,
		"F020-A2 未注册的中间祖先可用于查询 matches=%s definition=%s" % [matches_implicit, lookup_implicit.code])
	var exact_leaf: bool = tags.has_exact(&"item.gear.light")
	var exact_parent: bool = tags.has_exact(&"item")
	var matches_leaf: bool = tags.matches(&"item.gear.light")
	record.call(exact_leaf and matches_leaf and not exact_parent,
		"F020-A2 精确查询只读取显式挂载 leaf=%s leaf_matches=%s parent=%s" % [exact_leaf, matches_leaf, exact_parent])
	var partial: bool = tags.matches(&"item.ge")
	var sibling: bool = tags.matches(&"item.gear.heavy")
	var different_case: bool = tags.matches(&"Item")
	record.call(not partial and not sibling and not different_case,
		"F020-A2 按完整分段区分兄弟标签和大小写 partial=%s sibling=%s different_case=%s" % [partial, sibling, different_case])
	var only_parent: GmgfTagSet = GmgfTagSet.new(registry)
	only_parent.attach(&"item")
	var descendant_query: bool = only_parent.matches(&"item.gear.light")
	record.call(not descendant_query and only_parent.has_exact(&"item"),
		"F020-A2 只挂父级时子级查询不匹配 tags=%s descendant=%s" % [only_parent.tag_ids(), descendant_query])
	var similar: GmgfTagSet = GmgfTagSet.new(registry)
	similar.attach(&"items.gear")
	var colliding_prefix: bool = similar.matches(&"item")
	record.call(not colliding_prefix and similar.matches(&"items"),
		"F020-A2 相似前缀命名空间保持独立 tags=%s item_matches=%s items_matches=%s" % [
			similar.tag_ids(), colliding_prefix, similar.matches(&"items"),
		])
	var unknown: GmgfResult = tags.attach(&"item.gear")
	var before_detach: Array[StringName] = tags.tag_ids()
	record.call(unknown.code == GmgfTagRegistry.UNKNOWN_TAG and before_detach == [&"item.gear.light"],
		"F020-A2 未注册标签不能显式挂载 code=%s tags=%s" % [unknown.code, before_detach])
	var detached: GmgfResult = tags.detach(&"item.gear.light")
	var remains: bool = tags.matches(&"item")
	record.call(detached.ok and not remains,
		"F020-A2 移除唯一后代后父级停止匹配 detached=%s parent_matches=%s" % [detached.value, remains])


static func _check_exclusion(record: Callable) -> void:
	var registry: GmgfTagRegistry = GmgfTagRegistry.new()
	registry.register_tag(&"state.ready", &"stance")
	registry.register_tag(&"state.waiting", &"stance")
	registry.register_tag(&"state.ready.buffered")
	registry.register_tag(&"state.charge", &"energy")
	var tags: GmgfTagSet = GmgfTagSet.new(registry)
	var ready: GmgfResult = tags.attach(&"state.ready")
	var conflict: GmgfResult = tags.attach(&"state.waiting")
	var after_conflict: Array[StringName] = tags.tag_ids()
	record.call(ready.ok and not conflict.ok and conflict.code == GmgfTagSet.EXCLUSIVE_CONFLICT
		and after_conflict == [&"state.ready"],
		"F020-A3 互斥标签不能同时挂载 first_ok=%s second_ok=%s code=%s tags=%s" % [
			ready.ok, conflict.ok, conflict.code, after_conflict,
		])
	var duplicate: GmgfResult = tags.attach(&"state.ready")
	record.call(duplicate.code == GmgfTagSet.ALREADY_ATTACHED and tags.tag_ids() == after_conflict,
		"F020-A3 重复挂载保留原集合 code=%s tags=%s" % [duplicate.code, tags.tag_ids()])
	var child: GmgfResult = tags.attach(&"state.ready.buffered")
	var other_group: GmgfResult = tags.attach(&"state.charge")
	var with_others: Array[StringName] = tags.tag_ids()
	record.call(child.ok and other_group.ok and with_others == [&"state.ready", &"state.ready.buffered", &"state.charge"],
		"F020-A3 子级互斥组独立且不同组可共存 child_ok=%s other_group_ok=%s tags=%s" % [
			child.ok, other_group.ok, with_others,
		])
	var other: GmgfTagSet = GmgfTagSet.new(registry)
	var waiting: GmgfResult = other.attach(&"state.waiting")
	var reverse: GmgfResult = other.attach(&"state.ready")
	record.call(waiting.ok and reverse.code == GmgfTagSet.EXCLUSIVE_CONFLICT and other.tag_ids() == [&"state.waiting"],
		"F020-A3 互斥作用于各自集合且双向成立 first_ok=%s reverse=%s other_tags=%s" % [
			waiting.ok, reverse.code, other.tag_ids(),
		])
	var absent: GmgfResult = tags.detach(&"state.waiting")
	var still_conflicts: GmgfResult = tags.attach(&"state.waiting")
	record.call(absent.code == GmgfTagSet.NOT_ATTACHED and still_conflicts.code == GmgfTagSet.EXCLUSIVE_CONFLICT,
		"F020-A3 移除未挂载的成员不会释放互斥组 detach=%s attach=%s" % [absent.code, still_conflicts.code])
	var detached: GmgfResult = tags.detach(&"state.ready")
	var switched: GmgfResult = tags.attach(&"state.waiting")
	var after_switch: Array[StringName] = tags.tag_ids()
	record.call(detached.ok and switched.ok and after_switch == [&"state.ready.buffered", &"state.charge", &"state.waiting"],
		"F020-A3 移除原成员后可挂载替代成员 detach_ok=%s attach_ok=%s tags=%s" % [
			detached.ok, switched.ok, after_switch,
		])
	with_others.clear()
	record.call(tags.tag_ids() == after_switch,
		"F020-A3 标签列表副本可独立修改 copy=%s tags=%s" % [with_others, tags.tag_ids()])


static func _check_lifecycle(record: Callable) -> void:
	var disabled: GmgfTagSet = GmgfTagSet.new(null)
	var disabled_attach: GmgfResult = disabled.attach(&"state.ready")
	record.call(disabled_attach.code == GmgfTagSet.DISPOSED and disabled.tag_ids().is_empty(),
		"F020 无注册表时集合不可写入 code=%s tags=%s" % [disabled_attach.code, disabled.tag_ids()])
	var registry: GmgfTagRegistry = GmgfTagRegistry.new()
	registry.register_tag(&"state.ready")
	var tags: GmgfTagSet = GmgfTagSet.new(registry)
	tags.attach(&"state.ready")
	registry.dispose()
	registry.dispose()
	var closed_lookup: GmgfResult = registry.exclusive_group(&"state.ready")
	var closed_register: GmgfResult = registry.register_tag(&"state.waiting")
	record.call(closed_lookup.code == GmgfTagRegistry.DISPOSED and closed_register.code == GmgfTagRegistry.DISPOSED,
		"F020 注册表释放后停止定义读写 lookup=%s register=%s" % [closed_lookup.code, closed_register.code])
	var closed_attach: GmgfResult = tags.attach(&"state.waiting")
	var existing: bool = tags.matches(&"state")
	var detached: GmgfResult = tags.detach(&"state.ready")
	record.call(closed_attach.code == GmgfTagRegistry.DISPOSED and existing and detached.ok,
		"F020 注册表释放后可查询和移除已有挂载 attach=%s matches=%s detach_ok=%s" % [
			closed_attach.code, existing, detached.ok,
		])
	var new_registry: GmgfTagRegistry = GmgfTagRegistry.new()
	new_registry.register_tag(&"state.ready")
	var registry_ref: WeakRef = weakref(new_registry)
	var live_tags: GmgfTagSet = GmgfTagSet.new(new_registry)
	live_tags.attach(&"state.ready")
	new_registry = null
	var held_before: bool = _is_alive(registry_ref)
	live_tags.dispose()
	live_tags.dispose()
	var held_after: bool = _is_alive(registry_ref)
	record.call(held_before and not held_after,
		"F020 集合释放注册表引用 before=%s after=%s" % [held_before, held_after])
	var ids: Array[StringName] = live_tags.tag_ids()
	var exact_after: bool = live_tags.has_exact(&"state.ready")
	var matches_after: bool = live_tags.matches(&"state")
	record.call(ids.is_empty() and not exact_after and not matches_after,
		"F020 集合释放后挂载清空 tags=%s exact=%s matches=%s" % [ids, exact_after, matches_after])
	var stopped_attach: GmgfResult = live_tags.attach(&"state.ready")
	var stopped_detach: GmgfResult = live_tags.detach(&"state.ready")
	record.call(stopped_attach.code == GmgfTagSet.DISPOSED and stopped_detach.code == GmgfTagSet.DISPOSED,
		"F020 已释放集合拒绝挂载及移除 attach=%s detach=%s" % [stopped_attach.code, stopped_detach.code])


static func _is_alive(registry_ref: WeakRef) -> bool:
	# 让 get_ref() 产生的临时强引用在本次探测返回时退出作用域。
	return registry_ref.get_ref() != null
