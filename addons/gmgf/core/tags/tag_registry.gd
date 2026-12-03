class_name GmgfTagRegistry
extends RefCounted
## 由调用方持有的标签定义。定义一旦注册，就固定到注册表释放。

const INVALID_TAG: StringName = &"invalid_tag"
const INVALID_GROUP: StringName = &"invalid_group"
const DUPLICATE_TAG: StringName = &"duplicate_tag"
const UNKNOWN_TAG: StringName = &"unknown_tag"
const DISPOSED: StringName = &"disposed"

var _groups_by_tag: Dictionary[StringName, StringName] = {}
var _disposed: bool = false


## 注册标签和可选互斥组。成功 value 为标签 ID。
func register_tag(tag_id: StringName, group_id: StringName = &"") -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "标签注册表已释放")
	if not _is_valid_id(tag_id):
		return GmgfResult.failure(INVALID_TAG, "无效的标签 ID：%s" % tag_id)
	if _groups_by_tag.has(tag_id):
		return GmgfResult.failure(DUPLICATE_TAG, "标签已注册：%s" % tag_id)
	if not group_id.is_empty() and not _is_valid_id(group_id):
		return GmgfResult.failure(INVALID_GROUP, "无效的互斥组 ID：%s" % group_id)
	_groups_by_tag[tag_id] = group_id
	return GmgfResult.success(tag_id)


## 查找已注册标签的显式互斥组。成功 value 为空名时表示无互斥组。
func exclusive_group(tag_id: StringName) -> GmgfResult:
	if _disposed:
		return GmgfResult.failure(DISPOSED, "标签注册表已释放")
	if not _groups_by_tag.has(tag_id):
		return GmgfResult.failure(UNKNOWN_TAG, "标签未注册：%s" % tag_id)
	return GmgfResult.success(_groups_by_tag[tag_id])


## 永久关闭注册表并清空定义。可重复调用。
func dispose() -> void:
	_disposed = true
	_groups_by_tag.clear()


static func _is_valid_id(id: StringName) -> bool:
	for segment: String in String(id).split("."):
		if not segment.is_valid_identifier():
			return false
	return true
