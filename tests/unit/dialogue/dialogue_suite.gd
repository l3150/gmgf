extends RefCounted


static func run(record: Callable) -> void:
	_check_branches(record)
	_check_conditions(record)
	_check_terminal(record)
	_check_validation(record)
	_check_ownership(record)


static func _check_branches(record: Callable) -> void:
	var dialogue: GmgfDialogue = GmgfDialogue.new()
	var graph: GmgfDialogueDefinition = _graph()
	var localization: GmgfLocalizationService = _localization()
	_expect(record, "未开始对话的查询与选择",
		[dialogue.is_open(), dialogue.current_node_id(), dialogue.current_text(), dialogue.choose(&"ask")],
		[false, &"", "", ERR_UNAVAILABLE])
	_expect(record, "开始后可读取入口和已本地化的台词",
		[dialogue.start(graph, localization), dialogue.is_open(), dialogue.current_node_id(), dialogue.current_text()],
		[OK, true, &"entry", "Hello"])
	var before: StringName = dialogue.current_node_id()
	_expect(record, "F037-A1 按选项推进到下一节点",
		[before, dialogue.choose(&"ask"), dialogue.current_node_id(), dialogue.current_text()],
		[&"entry", OK, &"details", "More details"])
	_expect(record, "只查询新节点的选项",
		dialogue.available_choices(), {&"finish": "Finish"})
	_expect(record, "旧节点的选项被拒绝并保留当前节点",
		[dialogue.choose(&"ask"), dialogue.current_node_id()], [ERR_DOES_NOT_EXIST, &"details"])
	_expect(record, "活动会话拒绝覆盖并保留当前节点",
		[dialogue.start(graph, localization), dialogue.current_node_id()], [ERR_BUSY, &"details"])
	var sibling: GmgfDialogue = GmgfDialogue.new()
	sibling.start(graph, localization)
	_expect(record, "同一图的另一实例可选择不同分支",
		[sibling.choose(&"skip"), sibling.current_node_id(), dialogue.current_node_id()],
		[OK, &"summary", &"details"])
	localization.set_language(&"es")
	_expect(record, "活动会话按更新后的语言查询台词与选项",
		[dialogue.current_text(), dialogue.available_choices(), sibling.current_text()],
		["Más detalles", {&"finish": "Terminar"}, "Summary"])


static func _check_conditions(record: Callable) -> void:
	var dialogue: GmgfDialogue = GmgfDialogue.new()
	var localization: GmgfLocalizationService = _localization()
	dialogue.start(_graph(), localization)
	var denied: Dictionary[StringName, bool] = {&"eligibility": false}
	var allowed: Dictionary[StringName, bool] = {&"eligibility": true}
	_expect(record, "F037-A2 条件不满足的选项不出现",
		[dialogue.available_choices(denied).keys(), dialogue.available_choices().keys(),
			dialogue.available_choices(allowed).keys()],
		[[&"ask", &"skip"], [&"ask", &"skip"], [&"ask", &"access", &"skip"]])
	localization.set_language(&"es")
	_expect(record, "可见选项使用本地化回退链",
		dialogue.available_choices(allowed).get(&"access"), "Access")
	_expect(record, "选项展示后条件变为假时拒绝推进",
		[dialogue.choose(&"access", denied), dialogue.current_node_id()], [ERR_UNAUTHORIZED, &"entry"])
	_expect(record, "缺少条件值时直接选择也被拒绝",
		[dialogue.choose(&"access"), dialogue.current_node_id()], [ERR_UNAUTHORIZED, &"entry"])
	_expect(record, "重新满足条件可推进至选项对应节点",
		[dialogue.choose(&"access", allowed), dialogue.current_node_id()], [OK, &"extra"])
	_expect(record, "台词的全链缺键行为沿用本地化服务",
		[dialogue.current_text(), localization.missing_keys()], ["dialogue.extra", [&"dialogue.extra"]])
	var graph: GmgfDialogueDefinition = _graph()
	graph.nodes[0].choices = [graph.nodes[0].choices[1]]
	var blocked: GmgfDialogue = GmgfDialogue.new()
	blocked.start(graph, localization)
	_expect(record, "全部选项被过滤时会话仍停在当前节点",
		[blocked.is_open(), blocked.current_node_id(), blocked.available_choices()], [true, &"entry", {}])


static func _check_terminal(record: Callable) -> void:
	var dialogue: GmgfDialogue = GmgfDialogue.new()
	var localization: GmgfLocalizationService = _localization()
	var localization_ref: WeakRef = weakref(localization)
	var graph: GmgfDialogueDefinition = _graph()
	dialogue.start(graph, localization)
	dialogue.choose(&"ask")
	localization = null
	_expect(record, "打开的会话保留本地化服务", localization_ref.get_ref() != null, true)
	var before: Array = [dialogue.is_open(), dialogue.current_node_id()]
	_expect(record, "F037-A3 走到结束节点时对话关闭",
		[before, dialogue.choose(&"finish"), dialogue.is_open(), dialogue.current_node_id(),
			dialogue.current_text(), dialogue.available_choices()], [[true, &"details"], OK, false, &"", "", {}])
	_expect(record, "关闭后拒绝再次选择", dialogue.choose(&"finish"), ERR_UNAVAILABLE)
	_expect(record, "到达结束节点立即释放本地化服务", localization_ref.get_ref(), null)
	localization = _localization()
	_expect(record, "正常结束后可以重新开始",
		[dialogue.start(graph, localization), dialogue.current_node_id()], [OK, &"entry"])
	graph.entry_node_id = &"end"
	var ending: GmgfDialogue = GmgfDialogue.new()
	_expect(record, "入口即结束节点时直接关闭",
		[ending.start(graph, localization), ending.is_open(), ending.current_node_id()], [OK, false, &""])


static func _check_validation(record: Callable) -> void:
	var dialogue: GmgfDialogue = GmgfDialogue.new()
	var graph: GmgfDialogueDefinition = _graph()
	var localization: GmgfLocalizationService = _localization()
	_expect(record, "缺少配置或本地化服务时拒绝开始",
		[dialogue.start(null, localization), dialogue.start(graph, null), dialogue.is_open()],
		[ERR_INVALID_PARAMETER, ERR_INVALID_PARAMETER, false])
	graph.entry_node_id = &"missing"
	_expect(record, "入口不存在时拒绝整个图", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.entry_node_id = &"entry"
	graph.nodes[0].choices[0].target_node_id = &"missing"
	_expect(record, "分支目标不存在时拒绝整个图", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.nodes[0].choices[0].target_node_id = &"details"
	graph.nodes[0].choices[1].id = &"ask"
	_expect(record, "节点内重复选项 ID 被拒绝", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.nodes[0].choices[1].id = &"access"
	graph.nodes[1].id = &"entry"
	_expect(record, "重复节点 ID 被拒绝", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.nodes[1].id = &"details"
	graph.nodes[4].choices = [_choice(&"continue", &"dialogue.ask", &"entry")]
	_expect(record, "带选项的结束节点被拒绝", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.nodes[4].choices.clear()
	graph.nodes[4].text_key = &"dialogue.details"
	_expect(record, "带台词的结束节点被拒绝", dialogue.start(graph, localization), ERR_INVALID_DATA)
	graph.nodes[4].text_key = &""
	graph.nodes[1].choices.clear()
	_expect(record, "空选项的非结束节点被拒绝", dialogue.start(graph, localization), ERR_INVALID_DATA)
	_expect(record, "配置拒绝后可用有效定义重试",
		[dialogue.is_open(), dialogue.start(_graph(), localization), dialogue.current_node_id()],
		[false, OK, &"entry"])


static func _check_ownership(record: Callable) -> void:
	var dialogue: GmgfDialogue = GmgfDialogue.new()
	var graph: GmgfDialogueDefinition = _graph()
	var graph_ref: WeakRef = weakref(graph)
	var choice_ref: WeakRef = weakref(graph.nodes[0].choices[0])
	var localization: GmgfLocalizationService = _localization()
	var localization_ref: WeakRef = weakref(localization)
	dialogue.start(graph, localization)
	graph.nodes[0].choices[0].target_node_id = &"summary"
	graph.nodes[1].text_key = &"dialogue.summary"
	graph.nodes.clear()
	graph = null
	localization = null
	var choices: Dictionary[StringName, String] = dialogue.available_choices()
	choices.clear()
	_expect(record, "定义与查询结果可独立修改，运行节点和分支保持原配置",
		[graph_ref.get_ref(), choice_ref.get_ref(), dialogue.available_choices().keys(),
			dialogue.choose(&"ask"), dialogue.current_node_id(), dialogue.current_text()],
		[null, null, [&"ask", &"skip"], OK, &"details", "More details"])
	dialogue.dispose()
	dialogue.dispose()
	_expect(record, "重复释放清空活动会话并解除服务引用",
		[dialogue.is_open(), dialogue.current_node_id(), dialogue.available_choices(), localization_ref.get_ref()],
		[false, &"", {}, null])
	_expect(record, "释放后拒绝启动与选择",
		[dialogue.start(_graph(), _localization()), dialogue.choose(&"ask")], [ERR_UNAVAILABLE, ERR_UNAVAILABLE])


static func _graph() -> GmgfDialogueDefinition:
	var graph: GmgfDialogueDefinition = GmgfDialogueDefinition.new()
	var entry: GmgfDialogueNodeDefinition = _node(&"entry", &"dialogue.entry", [
		_choice(&"ask", &"dialogue.ask", &"details"),
		_choice(&"access", &"dialogue.access", &"extra", &"eligibility"),
		_choice(&"skip", &"dialogue.skip", &"summary"),
	])
	var end: GmgfDialogueNodeDefinition = GmgfDialogueNodeDefinition.new()
	end.id = &"end"
	end.terminal = true
	graph.entry_node_id = entry.id
	graph.nodes = [entry,
		_node(&"details", &"dialogue.details", [_choice(&"finish", &"dialogue.finish", end.id)]),
		_node(&"summary", &"dialogue.summary", [_choice(&"finish", &"dialogue.finish", end.id)]),
		_node(&"extra", &"dialogue.extra", [_choice(&"finish", &"dialogue.finish", end.id)]),
		end]
	return graph


static func _node(id: StringName, text_key: StringName, choices: Array[GmgfDialogueChoiceDefinition]) -> GmgfDialogueNodeDefinition:
	var node: GmgfDialogueNodeDefinition = GmgfDialogueNodeDefinition.new()
	node.id = id
	node.text_key = text_key
	node.choices = choices
	return node


static func _choice(id: StringName, text_key: StringName, target: StringName, condition: StringName = &"") -> GmgfDialogueChoiceDefinition:
	var choice: GmgfDialogueChoiceDefinition = GmgfDialogueChoiceDefinition.new()
	choice.id = id
	choice.text_key = text_key
	choice.target_node_id = target
	choice.condition_id = condition
	return choice


static func _localization() -> GmgfLocalizationService:
	var localization: GmgfLocalizationService = GmgfLocalizationService.new()
	localization.add_table(&"en", {
		&"dialogue.entry": "Hello", &"dialogue.details": "More details", &"dialogue.summary": "Summary",
		&"dialogue.ask": "Ask", &"dialogue.access": "Access", &"dialogue.skip": "Skip", &"dialogue.finish": "Finish",
	})
	localization.add_table(&"es", {&"dialogue.details": "Más detalles", &"dialogue.finish": "Terminar"})
	localization.set_language(&"en")
	localization.set_fallback_chain([&"en"])
	return localization


static func _expect(record: Callable, label: String, observed: Variant, expected: Variant) -> void:
	record.call(observed == expected, "%s，实测 %s，预期 %s" % [label, str(observed), str(expected)])
