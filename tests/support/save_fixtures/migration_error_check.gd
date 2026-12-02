extends SceneTree


func _initialize() -> void:
	var root: String = OS.get_cmdline_user_args()[0]
	var manager: GmgfSaveManager = GmgfSaveManager.new()
	manager.configure(root)
	manager.register_module("fixture.migration", 1, _migrate)
	var path: String = root.path_join("migration_error.json")
	var before: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var result: GmgfResult = manager.load("migration_error")
	var after: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var failed: bool = not result.ok and result.code == &"migration_failed"
	var located: bool = not result.errors.is_empty() and "fixture.migration" in result.errors[0].subject
	var unchanged: bool = not before.is_empty() and before == after
	print("MIGRATION_CHECK failed=%d located=%d unchanged=%d" % [int(failed), int(located), int(unchanged)])
	quit(0 if failed and located and unchanged else 1)


func _migrate(_from_version: int, data: Dictionary) -> Dictionary:
	data["counter"] = 99
	_raise_script_error()
	# 内层的错误会让本回调继续返回字典，因此仅检查返回类型不足以认定成功。
	return data


func _raise_script_error() -> void:
	assert(false, "P2-03 migration assertion")
