class_name GmgfDependencyGraphModel
extends RefCounted
## 计算依赖图及其展示层级，保留最近一次构建的一条环路径。

var _cycle_path: Array[String] = []


func build(profile: GmgfProfile) -> Dictionary:
	var plan: GmgfPlan = GmgfDependency.plan(profile)
	var declarations: GmgfEditorProfileDeclarations = GmgfEditorProfileDeclarations.new(profile)
	var dependencies: Dictionary[String, PackedStringArray] = declarations.dependencies
	var incident: Dictionary[String, bool] = {}
	var edges: Array[Array] = []
	for consumer: String in dependencies:
		for provider: String in dependencies[consumer]:
			edges.append([provider, consumer])
			incident[provider] = true
			incident[consumer] = true

	var layer_by_id: Dictionary[String, int] = {}
	var layers: Array[Array] = []
	for module_id: String in plan.ordered:
		var layer: int = 0
		for provider: String in dependencies[module_id]:
			layer = maxi(layer, layer_by_id[provider] + 1)
		layer_by_id[module_id] = layer
		if layer == layers.size():
			layers.append([])
		layers[layer].append(module_id)

	var nodes: Array[Dictionary] = []
	for module_id: String in declarations.module_ids:
		var enabled: bool = declarations.enabled_by_id[module_id]
		nodes.append({
			"id": module_id,
			"layer": layer_by_id.get(module_id, -1),
			"enabled": enabled,
			"orphan": enabled and not incident.has(module_id),
		})

	var cycles: Array[Array] = []
	if not plan.ok:
		cycles = _find_cycles(dependencies)
	_cycle_path.clear()
	if not cycles.is_empty():
		_cycle_path.assign(cycles[0])
	return {
		"nodes": nodes,
		"edges": edges,
		"layers": layers,
		"cycles": cycles,
		"errors": plan.errors,
	}


func has_cycle() -> bool:
	return not _cycle_path.is_empty()


func cycle_path() -> Array[String]:
	return _cycle_path.duplicate()


func _find_cycles(dependencies: Dictionary[String, PackedStringArray]) -> Array[Array]:
	var cycles: Array[Array] = []
	# 记录当前搜索路径上的位置，已遍历完毕的节点记为 -1。
	var positions: Dictionary[String, int] = {}
	for root: String in dependencies:
		if positions.has(root):
			continue
		var path: Array[String] = [root]
		var next_index: Array[int] = [0]
		positions[root] = 0
		while not path.is_empty():
			var current: String = path[-1]
			var providers: PackedStringArray = dependencies[current]
			var index: int = next_index[-1]
			if index == providers.size():
				positions[current] = -1
				path.pop_back()
				next_index.pop_back()
				continue
			next_index[-1] += 1
			var provider: String = providers[index]
			if not positions.has(provider):
				positions[provider] = path.size()
				path.append(provider)
				next_index.append(0)
			elif positions[provider] >= 0:
				var cycle: Array[String] = path.slice(positions[provider])
				cycle.append(provider)
				# 遍历沿依赖声明逆行，返回路径按图边方向排列。
				cycle.reverse()
				cycles.append(cycle)
	return cycles
