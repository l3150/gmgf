extends RefCounted


static func run(check: Callable) -> void:
	_check_lookup(check)
	_check_tables_and_release(check)


static func _check_lookup(check: Callable) -> void:
	var service: GmgfLocalizationService = GmgfLocalizationService.new()
	check.call(service.add_table(&"zh", {
		"hello": "你好", "wallet": "你好 {name}，你有 {n} 金币", "blank": "",
	}) == OK, "登记中文文本表")
	check.call(service.add_table(&"en", {"hello": "Hello", "blank": "Fallback"}) == OK, "登记英文文本表")
	check.call(service.add_table(&"de", {"bye": "Tschüss"}) == OK, "登记首个回退语言的文本表")
	check.call(service.add_table(&"fr", {"bye": "Au revoir"}) == OK, "登记缺少目标键的当前语言")

	service.set_language(&"zh")
	service.set_fallback_chain([&"en"])
	var current: String = service.t(&"hello")
	check.call(service.language() == &"zh", "可查询当前语言")
	check.call(current == "你好", "当前语言 zh 命中 hello => %s" % current)
	check.call(service.t(&"blank") == "", "空译文也视为命中")
	check.call(service.missing_keys().is_empty(), "命中当前语言不产生缺键")

	var formatted: String = service.t(&"wallet", {"name": "A", "n": 3})
	check.call(formatted == "你好 A，你有 3 金币", "占位符替换 => %s" % formatted)
	var partial: String = service.t(&"wallet", {&"name": "A"})
	check.call(partial == "你好 A，你有 {n} 金币", "缺少参数时保留占位符 => %s" % partial)
	check.call(service.t(&"wallet") == "你好 {name}，你有 {n} 金币", "空参数保持原文")
	check.call(service.translate("{name} {n} {name}", {"name": "{n}", "n": 3}) == "{n} 3 {n}",
		"独立插值支持重复占位符，参数值不被再次替换")

	service.set_language(&"fr")
	service.set_fallback_chain([&"de", &"en", &"zh"])
	var second: String = service.t(&"hello")
	check.call(second == "Hello", "当前 fr 和首个回退 de 缺键，第二个回退 en 命中 => %s" % second)
	check.call(service.missing_keys().is_empty(), "回退命中不产生缺键")
	service.set_fallback_chain([&"zh", &"en"])
	var zh_first: String = service.t(&"hello")
	check.call(zh_first == "你好", "回退链 [zh, en] => %s" % zh_first)
	service.set_fallback_chain([&"en", &"zh"])
	var en_first: String = service.t(&"hello")
	check.call(en_first == "Hello", "回退链 [en, zh] => %s" % en_first)
	check.call(zh_first != en_first, "两个语言中的同键由配置顺序决定")
	check.call(service.t(&"wallet", {"name": "A", "n": 3}) == formatted, "回退译文也应用参数替换")

	var absent: String = service.t(&"unknown")
	check.call(absent == "unknown", "全链未命中返回键 => %s" % absent)
	check.call(service.missing_keys().has(&"unknown"), "缺键集合包含 unknown")
	var repeated: Array[String] = [absent, service.t(&"unknown"), service.t(&"unknown")]
	check.call(repeated == ["unknown", "unknown", "unknown"], "重复缺失查询始终返回原键")
	var missing: Array[StringName] = service.missing_keys()
	check.call(missing == [&"unknown"], "同一键查 3 次只记 1 条 missing_keys=%s" % str(missing))
	check.call(service.missing_count(&"unknown") == 3, "同一键累计未命中 3 次")
	check.call(service.missing_count(&"hello") == 0, "已命中键的漏查次数为零")
	missing.clear()
	check.call(service.missing_keys() == [&"unknown"], "缺键集合返回独立副本")

	service.set_language(&"zh")
	var before: String = service.t(&"hello")
	service.set_language(&"en")
	var after: String = service.t(&"hello")
	check.call(before == "你好" and after == "Hello", "切换 zh → en 后立即变化，前=%s 后=%s" % [before, after])


static func _check_tables_and_release(check: Callable) -> void:
	var service: GmgfLocalizationService = GmgfLocalizationService.new()
	service.set_language(&"preferred")
	check.call(service.language() == &"preferred", "可在登记文本表前选择语言")
	var source: Dictionary = {&"phrase": "original", "other": &"other text"}
	check.call(service.add_table(&"preferred", source) == OK, "接受 String 和 StringName 文本字段")
	source[&"phrase"] = "changed"
	source.erase("other")
	check.call(service.t(&"phrase") == "original" and service.t(&"other") == "other text", "服务持有文本表副本")
	var duplicate: Error = service.add_table(&"preferred", {"phrase": "replacement"})
	var count: int = service.keys_count(&"preferred")
	check.call(duplicate == ERR_ALREADY_EXISTS and count == 2 and service.t(&"phrase") == "original",
		"重复语言 error=%d keys_count=%d，保留旧表" % [duplicate, count])
	check.call(service.keys_count(&"unknown") == 0, "未知语言条目数为零")
	check.call(service.add_table(&"", {}) == ERR_INVALID_PARAMETER, "拒绝空语言 ID")
	check.call(service.add_table(&"bad_key", {1: "text"}) == ERR_INVALID_DATA, "拒绝非文本类型的键")
	check.call(service.add_table(&"bad_value", {"valid": "text", "invalid": RefCounted.new()}) == ERR_INVALID_DATA,
		"拒绝非文本类型的值")
	check.call(service.languages() == [&"preferred"], "无效表不会部分登记")
	check.call(service.add_table(&"empty", {}) == OK and service.keys_count(&"empty") == 0, "允许登记暂时无文本的表")
	var available: Array[StringName] = service.languages()
	check.call(available == [&"preferred", &"empty"], "列出已登记语言")
	available.clear()
	check.call(service.languages() == [&"preferred", &"empty"], "已登记语言列表独立于调用方修改")

	var chain: Array[StringName] = [&"missing_lang", &"preferred"]
	service.set_fallback_chain(chain)
	chain.clear()
	check.call(service.fallback_chain() == [&"missing_lang", &"preferred"], "设置回退链时复制配置")
	var configured: Array[StringName] = service.fallback_chain()
	configured.clear()
	check.call(service.fallback_chain() == [&"missing_lang", &"preferred"], "查询回退链时返回副本")
	service.set_language(&"unregistered")
	check.call(service.t(&"phrase") == "original", "跳过未登记的当前语言和回退语言")
	service.t(&"miss")
	service.dispose()
	service.dispose()
	check.call(service.languages().is_empty() and service.keys_count(&"preferred") == 0, "重复释放清空全部文本表")
	check.call(service.fallback_chain().is_empty() and service.language().is_empty(), "释放清空语言选择和回退链")
	check.call(service.missing_keys().is_empty() and service.missing_count(&"miss") == 0, "释放清空缺键和计数")
	check.call(service.add_table(&"preferred", {}) == ERR_UNAVAILABLE, "释放后拒绝登记文本表")
	check.call(service.t(&"phrase") == "phrase" and service.missing_keys().is_empty(), "旧实例查询返回原键且无新增记录")
