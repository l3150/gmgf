extends RefCounted

const Demo = preload("res://examples/visual_demo/main.gd")
const DEMO_SCENE: String = "res://examples/visual_demo/main.tscn"
const DEMO_DIRECTORY: String = "res://examples/visual_demo"
const CAPTURE_SCRIPT: String = "res://tools/capture_visual.sh"
const STEP: float = 1.0 / 60.0


## 核对真实场景、引擎动画轨迹、截图入口及独立无头进程。
static func run(scene: SceneTree, check: Callable) -> void:
	var packed: PackedScene = load(DEMO_SCENE) as PackedScene
	check.call(packed != null, "加载场景 %s，实际 %s" % [DEMO_SCENE, packed != null])
	if packed == null:
		return
	var demo: Demo = packed.instantiate() as Demo
	check.call(demo != null, "实例化 Demo，实际 %s" % (demo != null))
	if demo == null:
		return
	scene.root.add_child(demo)
	demo.set_process(false)
	check.call(demo.name == &"VisualDemo", "场景根节点 %s" % demo.get_path())

	var character: Node2D = demo.get_node_or_null("Stage/Facing/Character") as Node2D
	var hud: Label = demo.get_node_or_null("HUD") as Label
	var tree: AnimationTree = demo.get_node_or_null("AnimationTree") as AnimationTree
	var player: AnimationPlayer = demo.get_node_or_null("AnimationPlayer") as AnimationPlayer
	check.call(character != null, "角色路径 %s" % _node_path(character))
	check.call(hud != null, "HUD 路径 %s" % _node_path(hud))
	check.call(tree != null, "AnimationTree 路径 %s" % _node_path(tree))
	check.call(player != null, "AnimationPlayer 路径 %s" % _node_path(player))
	if character != null and hud != null and tree != null and player != null:
		_check_animation(demo, character, hud, tree, player, check)
	demo.free()
	_check_files(check)
	_check_sequence(check)


static func _check_animation(
	demo: Demo, character: Node2D, hud: Label, tree: AnimationTree, player: AnimationPlayer, check: Callable
) -> void:
	var machine: AnimationNodeStateMachine = tree.tree_root as AnimationNodeStateMachine
	check.call(machine != null, "动画树根资源为 %s" % tree.tree_root)
	if machine == null:
		return
	var nodes: Array[StringName] = machine.get_node_list()
	nodes.sort()
	print("INFO 动画节点列表 ", nodes)
	var animations: PackedStringArray = player.get_animation_list()
	for animation: StringName in [&"idle", &"move", &"hit"]:
		check.call(machine.get_node(animation) is AnimationNodeAnimation, "状态 %s 有原生动画节点" % animation)
		check.call(String(animation) in animations, "AnimationPlayer 包含片段 %s，列表 %s" % [animation, animations])

	var expected: Dictionary = {
		&"active": &"idle",
		&"move": &"move",
		&"hit": &"hit",
	}
	var mapping: Dictionary = demo.animation_mapping()
	print("INFO 动画桥配置 ", mapping)
	for state_id: StringName in expected:
		var entry: Dictionary = mapping.get(state_id, {})
		var animation: StringName = entry.get("travel", &"")
		check.call(animation == expected[state_id], "动画桥映射 %s → %s" % [state_id, animation])

	var playback: AnimationNodeStateMachinePlayback = tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	check.call(playback != null, "原生播放对象 %s" % playback)
	if playback == null:
		return
	check.call(demo.battle_path() == &"battle.round.active", "HFSM 初始路径 %s" % demo.battle_path())
	check.call(playback.get_current_node() == &"idle", "初始播放节点 %s" % playback.get_current_node())
	for frame: int in range(10):
		demo.advance_frame(STEP)
	var idle_x: float = character.position.x
	check.call(character.scale.x > 1.0, "idle 呼吸缩放 %s" % character.scale)

	demo.advance_frame(0.0, &"move", -1)
	var move_hud: String = hud.text
	check.call(playback.get_current_node() == &"move", "移动播放节点 %s" % playback.get_current_node())
	check.call(demo.battle_path() == &"battle.round.active", "移动时 HFSM 路径 %s" % demo.battle_path())
	check.call("反应栈  move" in move_hud.split("\n"), "移动 HUD 的反应栈单独显示 move")
	check.call("动画节点  move" in hud.text, "移动 HUD %s" % hud.text)
	check.call("分数  1" in hud.text, "完成移动后 HUD 显示分数 1")
	var facing: Node2D = character.get_parent() as Node2D
	var center_x: float = facing.global_position.x
	for frame: int in range(10):
		demo.advance_frame(STEP)
	var move_x: float = character.position.x
	check.call(not is_equal_approx(move_x, idle_x), "推进各 10 帧的角色 position.x，idle=%.3f，move=%.3f" % [idle_x, move_x])
	check.call(character.global_position.x < center_x, "左移角色全局 x=%.3f，轨道中心 x=%.3f" % [character.global_position.x, center_x])
	demo.advance_frame(0.0, &"move", 1)
	check.call(character.global_position.x > center_x, "右移角色全局 x=%.3f，轨道中心 x=%.3f" % [character.global_position.x, center_x])

	demo.advance_frame(0.0, &"hit")
	var stack: Array[StringName] = demo.reaction_snapshot()
	check.call(playback.get_current_node() == &"hit", "受击播放节点 %s" % playback.get_current_node())
	check.call(stack == [&"move", &"hit"], "受击栈深 %d，内容 %s" % [stack.size(), str(stack)])
	print("INFO 受击 HUD\n", hud.text)
	var hit_lines: PackedStringArray = hud.text.split("\n")
	check.call("HFSM 路径  battle.round.active" in hit_lines, "受击 HUD 显示真实 HFSM 路径")
	check.call("反应栈  move → hit" in hit_lines, "受击 HUD 的反应栈以 hit 为栈顶")
	for invalid_path: String in ["battle.round.hit", "battle.round.move"]:
		var in_move: bool = invalid_path in move_hud
		var in_hit: bool = invalid_path in hud.text
		check.call(not in_move and not in_hit, "检查 HUD 路径 %s，移动命中=%s，受击命中=%s" % [invalid_path, in_move, in_hit])
	demo.advance_frame(STEP)
	check.call(character.modulate.r > character.modulate.g, "受击第一帧颜色 %s" % character.modulate)
	check.call(character.position.x < 0.0, "受击抖动第一帧 position.x=%.3f" % character.position.x)
	for frame: int in range(34):
		demo.advance_frame(STEP)
	check.call(demo.reaction_snapshot().size() == 2, "第 35 帧仍处于受击")
	demo.advance_frame(STEP, &"hit")
	stack = demo.reaction_snapshot()
	check.call(playback.get_current_node() == &"move", "受击结束帧再次请求受击，0.6 秒仍恢复节点 %s" % playback.get_current_node())
	check.call(stack == [&"move"], "恢复后栈深 %d，内容 %s" % [stack.size(), str(stack)])
	demo.advance_frame(0.0, &"idle")
	demo.advance_frame(0.0, &"hit")
	demo.advance_frame(Demo.HIT_SECONDS)
	check.call(playback.get_current_node() == &"idle", "从 idle 受击并恢复后的节点 %s" % playback.get_current_node())
	check.call(demo.battle_path() == &"battle.round.active", "idle 受击恢复后的路径 %s" % demo.battle_path())
	var recovered_lines: PackedStringArray = hud.text.split("\n")
	check.call("HFSM 路径  battle.round.active" in recovered_lines, "恢复后的 HUD 仍显示活动回合路径")
	check.call("反应栈  active" in recovered_lines, "恢复后的 HUD 反应栈只剩 active")

	demo.advance_frame(0.0, &"hit")
	demo.advance_frame(0.0, &"toggle")
	check.call(demo.battle_path() == &"standby", "退出 battle 后路径 %s" % demo.battle_path())
	check.call(demo.reaction_snapshot().is_empty(), "退出 battle 后清空受击栈")
	check.call("反应栈  -" in hud.text.split("\n"), "退出 battle 后 HUD 用 - 显示空栈")
	demo.advance_frame(0.0, &"toggle")
	demo.advance_frame(1.0)
	check.call(demo.battle_path() == &"battle.round.active", "重返 battle 后路径 %s" % demo.battle_path())
	check.call(demo.reaction_snapshot() == [&"active"], "重返 battle 后栈 %s" % str(demo.reaction_snapshot()))


static func _node_path(node: Node) -> String:
	return String(node.get_path()) if node != null else "缺失"


static func _check_files(check: Callable) -> void:
	var files: PackedStringArray = _list_files(DEMO_DIRECTORY)
	print("INFO Demo 文件 ", files)
	var assets: PackedStringArray = []
	for path: String in files:
		if path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg"]:
			assets.append(path)
	check.call(assets.is_empty() and DEMO_SCENE in files, "Demo 目录无美术文件，命中 %s" % str(assets))
	check.call(FileAccess.file_exists(CAPTURE_SCRIPT), "截图脚本 %s" % CAPTURE_SCRIPT)
	var source: String = FileAccess.get_file_as_string(CAPTURE_SCRIPT)
	for token: String in ["--rendering-driver", "save_png", "idle.png", "move.png", "hit.png"]:
		var match_line: String = ""
		for line: String in source.split("\n"):
			if token in line:
				match_line = line.strip_edges()
				break
		check.call(not match_line.is_empty(), "截图脚本匹配 %s，实际 %s" % [token, match_line])


static func _list_files(directory: String) -> PackedStringArray:
	var files: PackedStringArray = []
	for filename: String in DirAccess.get_files_at(directory):
		files.append(directory.path_join(filename))
	for child: String in DirAccess.get_directories_at(directory):
		files.append_array(_list_files(directory.path_join(child)))
	files.sort()
	return files


static func _check_sequence(check: Callable) -> void:
	var parsed: GmgfResult = Demo.parse_sequence(["--capture", "--sequence=idle,move,hit"])
	var steps: PackedStringArray = parsed.value if parsed.ok else PackedStringArray()
	check.call(parsed.ok, "成功解析 --sequence，结果 %s" % str(steps))
	check.call(steps == PackedStringArray(["idle", "move", "hit"]), "序列解析为三步，实际 %s" % str(steps))
	var invalid: GmgfResult = Demo.parse_sequence(["--sequence=idle,,hit"])
	check.call(not invalid.ok and invalid.code == &"invalid_sequence", "空序列项诊断码 %s" % invalid.code)
	check.call(Demo.capture_diagnostic(false).is_empty(), "无 --capture 时不报告截图跳过")

	var output: Array = []
	var status: int = OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "--quit-after", "240",
		DEMO_SCENE, "--", "--capture", "--sequence=idle,move,hit",
	], output, true)
	var log: String = String(output[0]).strip_edges() if not output.is_empty() else ""
	print("INFO 独立无头 Demo 输出\n", log)
	check.call(status == 0, "无头 Demo 退出码 %d" % status)
	check.call("VISUAL_CAPTURE skipped display=headless" in log, "无头 --capture 明确跳过")
	for animation: String in steps:
		check.call("animation=%s frames=12" % animation in log, "无头脚本成功驱动 %s 并稳定 12 帧" % animation)
