extends RefCounted

const ProbeDynamic = preload("res://tests/support/probe_dynamic.gd")
const ProbeResource = preload("res://tests/support/probe_resource.gd")
const ProbeTreeNode = preload("res://tests/support/probe_tree_node.gd")
const DYNAMIC_SCENE: PackedScene = preload("res://tests/support/probe_dynamic.tscn")


class SignalSource extends RefCounted:
	signal triggered

	var callback_count: int = 0

	func count_callback() -> void:
		callback_count += 1


class FactoryBinding extends RefCounted:
	pass


class ProbeFactory extends RefCounted:
	var received: RefCounted

	func create(binding: FactoryBinding) -> FactoryBinding:
		received = binding
		return binding


## 运行原生引擎探针，每个断言报告实际观测值。
static func run(tree: SceneTree, record: Callable) -> void:
	_probe_resource(record)
	_probe_signal(record)
	await _probe_tree(tree, record)
	_probe_dynamic(tree, record)
	_probe_factory(record)
	_probe_headless(record)


static func _probe_resource(record: Callable) -> void:
	var original: ProbeResource = ProbeResource.new()
	original.label = "资源往返"
	original.count = 17
	var path: String = "user://gmgf_probe_%d_%d.tres" % [OS.get_process_id(), Time.get_ticks_usec()]
	var save_error: Error = ResourceSaver.save(original, path)
	record.call(save_error == OK, "ResourceSaver.save(%s) 返回 %s" % [path, error_string(save_error)])
	if save_error == OK:
		var loaded: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		var native_class: String = loaded.get_class() if loaded != null else "<null>"
		record.call(
			native_class == original.get_class(),
			"资源原生 get_class() 保存前=%s，读取后=%s" % [original.get_class(), native_class]
		)
		var is_subclass: bool = loaded is ProbeResource
		record.call(is_subclass, "重新读取的资源 is ProbeResource=%s" % is_subclass)
		if is_subclass:
			var restored: ProbeResource = loaded as ProbeResource
			record.call(
				restored.label == original.label,
				"导出字段 label 保存前=%s，读取后=%s" % [original.label, restored.label]
			)
			record.call(
				restored.count == original.count,
				"导出字段 count 保存前=%d，读取后=%d" % [original.count, restored.count]
			)
	if FileAccess.file_exists(path):
		var remove_error: Error = DirAccess.remove_absolute(path)
		record.call(remove_error == OK, "移除探针文件返回 %s" % error_string(remove_error))


static func _probe_signal(record: Callable) -> void:
	var source: SignalSource = SignalSource.new()
	var connect_error: Error = source.triggered.connect(source.count_callback)
	record.call(connect_error == OK, "Signal.connect 返回 %s" % error_string(connect_error))
	var before_emit: int = source.callback_count
	source.triggered.emit()
	var after_emit: int = source.callback_count
	record.call(
		before_emit == 0 and after_emit == 1,
		"Signal.emit 调用前计数=%d，返回时计数=%d" % [before_emit, after_emit]
	)


static func _probe_tree(tree: SceneTree, record: Callable) -> void:
	var order: Array[String] = []
	var parent: ProbeTreeNode = ProbeTreeNode.new()
	var child: ProbeTreeNode = ProbeTreeNode.new()
	parent.name = "parent"
	child.name = "child"
	parent.order = order
	child.order = order
	parent.add_child(child)
	tree.root.add_child(parent)
	record.call(order == ["child_ready", "parent_ready"], "父子 _ready 顺序=%s" % [order])
	parent.tree_exited.connect(func() -> void: order.append("parent_tree_exited"))

	# 在 process_frame 开始时请求释放，下一次 process_frame 观察前一帧的清理。
	await tree.process_frame
	order.append("queue_free_requested")
	parent.queue_free()
	order.append("queue_free_returned")
	var before_frame: Array[String] = [
		"child_ready", "parent_ready", "queue_free_requested", "queue_free_returned"
	]
	record.call(order == before_frame, "queue_free 返回时顺序=%s" % [order])
	var queued: bool = is_instance_valid(parent) and parent.is_queued_for_deletion()
	record.call(queued, "queue_free 返回时父节点仍有效且在删除队列=%s" % queued)

	await tree.process_frame
	order.append("next_process_frame")
	var after_frame: Array[String] = before_frame.duplicate()
	after_frame.append_array(["parent_tree_exited", "next_process_frame"])
	record.call(order == after_frame, "下一帧开始时顺序=%s" % [order])
	var parent_valid: bool = is_instance_valid(parent)
	var child_valid: bool = is_instance_valid(child)
	record.call(
		not parent_valid and not child_valid,
		"下一帧开始时父节点有效=%s，子节点有效=%s" % [parent_valid, child_valid]
	)


static func _probe_dynamic(tree: SceneTree, record: Callable) -> void:
	var node: Node = DYNAMIC_SCENE.instantiate()
	var instance: ProbeDynamic = node as ProbeDynamic
	record.call(instance != null, "PackedScene.instantiate 返回带 ProbeDynamic 脚本的节点=%s" % (instance != null))
	if instance == null:
		if is_instance_valid(node):
			node.free()
		return

	instance.order.append("instantiate_returned")
	record.call(instance.value == 42, "入树前场景导出字段 value=%d（脚本默认值 -1）" % instance.value)
	record.call(
		instance.order == ["instantiate_returned"] and not instance.is_inside_tree(),
		"入树前 is_inside_tree=%s，顺序=%s" % [instance.is_inside_tree(), instance.order]
	)
	var local_child: Node = instance.get_node(^"LocalChild")
	record.call(
		local_child != null and local_child.get_parent() == instance,
		"入树前 get_node(LocalChild)=%s" % [local_child]
	)
	var root_path: NodePath = tree.root.get_path()
	print("OBSERVE 入树前调用 get_node(%s)，预期引擎报告绝对路径查找错误" % root_path)
	var root_before: Node = instance.get_node(root_path)
	record.call(root_before == null, "入树前 get_node(%s)=%s" % [root_path, root_before])

	instance.order.append("add_child_called")
	tree.root.add_child(instance)
	instance.order.append("add_child_returned")
	var attached_order: Array[String] = [
		"instantiate_returned", "add_child_called", "ready", "add_child_returned"
	]
	record.call(instance.order == attached_order, "入树后回调顺序=%s" % [instance.order])
	var root_after: Node = instance.get_node(root_path)
	record.call(
		instance.is_inside_tree() and root_after == tree.root,
		"入树后 is_inside_tree=%s，get_node(%s)=%s，匹配树根=%s" % [
			instance.is_inside_tree(), root_path, root_after, root_after == tree.root
		]
	)
	instance.free()


static func _probe_factory(record: Callable) -> void:
	var binding: FactoryBinding = FactoryBinding.new()
	var factory: ProbeFactory = ProbeFactory.new()
	var callback: Callable = factory.create.bind(binding)
	var result: RefCounted = callback.call() as RefCounted
	var typed_result: bool = factory.received is FactoryBinding and result is FactoryBinding
	record.call(typed_result, "工厂收到和返回的对象均 is FactoryBinding=%s" % typed_result)
	var same_instance: bool = factory.received == binding and result == binding
	record.call(same_instance, "工厂收到和返回的对象均为绑定的同一实例=%s" % same_instance)


static func _probe_headless(record: Callable) -> void:
	var display_name: String = DisplayServer.get_name()
	record.call(display_name == "headless", "DisplayServer.get_name()=%s" % display_name)
	var headless_feature: bool = OS.has_feature("headless")
	record.call(not headless_feature, "OS.has_feature(\"headless\")=%s" % headless_feature)
