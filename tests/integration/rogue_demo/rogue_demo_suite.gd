extends RefCounted
## Roguelike Demo 的自动测试：数据契约、拒绝路径、整局流程、失败支线、可重放、源码卫生、截图。
## 与 main.gd --verify 的 A1～A10 互补：这里按“一个断言一件事”拆开，便于定位。

const Run = preload("res://examples/rogue_demo/run.gd")
const DEMO: String = "res://examples/rogue_demo"
const EVIDENCE: String = "res://docs/evidence/roguedemo"
const SHOTS: Array[String] = ["01-route.png", "02-battle.png", "03-reward.png",
	"04-growth.png", "05-settle.png", "06-end.png"]
const CARDS: int = 5
const ROOMS: int = 3


static func run(check: Callable) -> void:
	_check_data(check)
	_check_assembly(check)
	_check_rejections(check)
	_check_full_run(check)
	_check_defeat(check)
	_check_determinism(check)
	_check_source(check)
	_check_screenshots(check)


# ---------------------------------------------------------------- 数据契约

static func _check_data(check: Callable) -> void:
	var cards: GmgfResult = GmgfDataLoader.new().load_json(DEMO.path_join("data/cards.json"))
	check.call(cards.ok and cards.value is Array and cards.value.size() == CARDS,
		"F067-D1-cards count=%s" % [cards.value.size() if cards.ok and cards.value is Array else -1])
	var ids: Dictionary = {}
	var bad_effect: PackedStringArray = []
	for card: Variant in cards.value:
		ids[String(card.id)] = true
		if String(card.effect) not in ["damage", "heal", "draw"]:
			bad_effect.append(String(card.id))
	check.call(ids.size() == CARDS and bad_effect.is_empty(),
		"F067-D2-card-ids unique=%d bad_effect=%s" % [ids.size(), bad_effect])
	var rooms: GmgfResult = GmgfDataLoader.new().load_json(DEMO.path_join("data/rooms.json"))
	var table: Array = rooms.value.get("rooms", [])
	check.call(rooms.ok and table.size() == ROOMS, "F067-D3-rooms count=%d" % table.size())
	var loot_ok: bool = true
	var enemy_ids: PackedStringArray = []
	var room_ids: Dictionary = {}
	for room: Dictionary in table:
		room_ids[String(room.id)] = true
		enemy_ids.append(String(room.enemy))
		if not room.loot is Array or room.loot.size() != 3:
			loot_ok = false
			continue
		for entry: Dictionary in room.loot:
			if String(entry.item_id) not in ["shard", "relic"] or int(entry.quantity) <= 0 \
					or not entry.guaranteed is bool or not (entry.weight is int or entry.weight is float):
				loot_ok = false
	check.call(loot_ok and room_ids.size() == ROOMS,
		"F067-D4-room-loot rooms=%d loot_ok=%s" % [room_ids.size(), loot_ok])
	var enemies: GmgfResult = GmgfDataLoader.new().load_json(DEMO.path_join("data/enemies.json"))
	var known: int = 0
	for enemy_id: String in enemy_ids:
		if enemies.ok and enemies.value.has(enemy_id):
			known += 1
			var enemy: Dictionary = enemies.value[enemy_id]
			if not enemy.intents is Array or enemy.intents.is_empty() or int(enemy.max_health) <= 0:
				known = -100
	check.call(known == ROOMS, "F067-D5-enemies referenced=%d/%d" % [known, ROOMS])
	var rules: GmgfResult = GmgfDataLoader.new().load_json(DEMO.path_join("data/rules.json"))
	var deck_ok: bool = true
	var values: Dictionary = rules.value if rules.ok and rules.value is Dictionary else {}
	for id: String in values.get("deck", []):
		if not ids.has(id):
			deck_ok = false
	for item_id: String in values.get("growth_per_item", {}):
		if item_id not in ["shard", "relic"]:
			deck_ok = false
	check.call(rules.ok and deck_ok and int(values.get("hand_limit", 0)) > 0,
		"F067-D6-rules deck_ok=%s hand_limit=%s" % [deck_ok, values.get("hand_limit")])
	var profile: Resource = load(DEMO.path_join("profile.tres"))
	var profile_ok: bool = profile != null and profile is GmgfProfile
	check.call(profile_ok, "F067-D7-profile class=%s" % [profile.get_class() if profile != null else "null"])


# ---------------------------------------------------------------- 装配

static func _check_assembly(check: Callable) -> void:
	var run: RefCounted = Run.new()
	var error: Error = run.start(931)
	check.call(error == OK, "F067-A1-start error=%d diagnostic=%s" % [error, run.diagnostic])
	if error != OK:
		return
	var names: Dictionary = {
		GmgfRandomModule.SERVICE_NAME: "service.random",
		GmgfTimeModule.SERVICE_NAME: "service.time",
		GmgfCardKitModule.SERVICE_NAME: "kit.cardkit",
		GmgfRoguelikeKitModule.SERVICE_NAME: "kit.roguelikekit",
	}
	var missing: PackedStringArray = []
	for service: StringName in names:
		if not run.has_service(service):
			missing.append(names[service])
	check.call(missing.is_empty(), "F067-A2-services missing=%s" % [missing])
	var order: PackedStringArray = run.started_modules()
	check.call(order.find(GmgfRandomModule.MODULE_ID) < order.find(GmgfCardKitModule.MODULE_ID) \
		and order.find(GmgfTimeModule.MODULE_ID) < order.find(GmgfRoguelikeKitModule.MODULE_ID),
		"F067-A3-order %s" % [order])
	var route: Array[StringName] = run.route
	var unique: Dictionary = {}
	for room_id: StringName in route:
		unique[room_id] = true
	check.call(route.size() == ROOMS and unique.size() == ROOMS,
		"F067-A4-route %s" % [run.route_names()])
	check.call(run.wallet_balance() == int(run.rules.start_balance),
		"F067-A5-wallet-start %d" % run.wallet_balance())
	var status: Dictionary = run.status()
	check.call(status.phase == Run.Phase.ROUTE and status.room_index == 0,
		"F067-A6-initial phase=%s index=%d" % [status.phase_name, status.room_index])
	run.close()


# ---------------------------------------------------------------- 拒绝路径

static func _check_rejections(check: Callable) -> void:
	var run: RefCounted = Run.new()
	run.start(931)
	check.call(run.play_card(&"strike").reason == &"not_in_battle",
		"F067-R1-play-before-battle")
	check.call(run.end_turn().reason == &"not_in_battle", "F067-R2-turn-before-battle")
	check.call(run.complete_room().reason == &"not_won", "F067-R3-complete-before-battle")
	check.call(run.choose_reward(0).reason == &"not_choosing", "F067-R4-reward-before-battle")
	check.call(run.advance() == ERR_BUSY, "F067-R5-advance-before-growth")
	check.call(not run.settle().ok, "F067-R6-settle-before-finish")
	run.begin_battle()
	check.call(run.play_card(&"not_a_card").reason == &"card_not_in_hand",
		"F067-R7-unknown-card")
	check.call(run.play_card(&"heavy").ok, "F067-R8-play-heavy")
	var guard: int = 0
	while run.play_card(run.suggest_card()).ok and guard < 6:
		guard += 1
	var drained: Dictionary = run.status()
	var all_blocked: bool = true
	for card: Dictionary in drained.hand:
		if bool(card.playable):
			all_blocked = false
	check.call(drained.energy == 0 and all_blocked,
		"F067-R9-energy-drained energy=%d blocked=%s" % [drained.energy, all_blocked])
	var index_rejected: Dictionary = run.choose_reward(0)
	check.call(not index_rejected.ok, "F067-R10-reward-during-battle")
	check.call(run.begin_battle() == ERR_BUSY, "F067-R11-double-battle")
	run.close()


# ---------------------------------------------------------------- 整局

static func _check_full_run(check: Callable) -> void:
	var run: RefCounted = Run.new()
	run.start(931)
	var before: int = run.wallet_balance()
	var growth: Array[int] = []
	var rooms: int = 0
	while rooms < ROOMS:
		check.call(run.begin_battle() == OK, "F067-F1-battle%d-start" % (rooms + 1))
		run.auto_battle()
		check.call(run.status().outcome == Run.End.WIN, "F067-F2-battle%d-win" % (rooms + 1))
		var completed: Dictionary = run.complete_room()
		check.call(completed.ok and run.offers.size() == 3, "F067-F3-battle%d-offers" % (rooms + 1))
		var chosen: Dictionary = run.choose_reward(1)
		check.call(chosen.ok and run.phase == Run.Phase.GROWTH,
			"F067-F4-battle%d-growth" % (rooms + 1))
		growth.append(run.growth())
		rooms += 1
	var monotonic: bool = growth.size() == ROOMS
	for index: int in range(1, growth.size()):
		if growth[index] < growth[index - 1]:
			monotonic = false
	check.call(monotonic, "F067-F5-growth-monotonic %s" % [growth])
	var settled_error: Error = run.advance()
	var settled: Dictionary = run.status()
	check.call(settled_error == OK and settled.phase == Run.Phase.SETTLE,
		"F067-F6-settle-phase %s" % settled.phase_name)
	check.call(settled.settle_amount == int(growth[-1] / int(run.rules.growth_per_resource)),
		"F067-F7-settle-amount growth=%d amount=%d" % [int(growth[-1]), int(settled.settle_amount)])
	check.call(run.wallet_balance() == before + int(settled.settle_amount),
		"F067-F8-wallet-credit %d → %d" % [before, run.wallet_balance()])
	var again: GmgfResult = run.settle()
	check.call(not again.ok and run.wallet_balance() == before + int(settled.settle_amount),
		"F067-F9-double-settle-rejected balance=%d" % run.wallet_balance())
	run.close_run(true)
	var summary: String = run.end_summary()
	check.call(summary.contains("胜利") and summary.contains(str(run.wallet_balance())),
		"F067-F10-summary %s" % summary)
	run.close()


# ---------------------------------------------------------------- 失败支线

static func _check_defeat(check: Callable) -> void:
	var run: RefCounted = Run.new()
	run.start(931)
	var before: int = run.wallet_balance()
	run.begin_battle()
	var guard: int = 0
	while run.status().outcome == Run.End.NONE and guard < 60:
		guard += 1
		run.end_turn()
	var status: Dictionary = run.status()
	check.call(status.outcome == Run.End.LOSE and status.player_hp <= 0,
		"F067-L1-defeat hp=%d rounds=%d" % [status.player_hp, status.round])
	check.call(run.wallet_balance() == before and not run.settle().ok,
		"F067-L2-no-settlement balance=%d" % run.wallet_balance())
	check.call(int(status.settle_amount) == 0, "F067-L3-no-amount")
	check.call(run.end_summary().contains("失败"), "F067-L4-summary %s" % run.end_summary())
	run.close()


# ---------------------------------------------------------------- 可重放

static func _check_determinism(check: Callable) -> void:
	var first: Dictionary = _replay(931)
	var second: Dictionary = _replay(931)
	var other: Dictionary = _replay(932)
	check.call(first.route == second.route and first.rewards == second.rewards \
		and first.balance == second.balance,
		"F067-P1-same-seed route=%s rewards=%s balance=%d" % [
			first.route, first.rewards, int(first.balance)])
	check.call(other.route != first.route or other.rewards != first.rewards,
		"F067-P2-other-seed route=%s rewards=%s" % [other.route, other.rewards])


static func _replay(seed: int) -> Dictionary:
	var run: RefCounted = Run.new()
	if run.start(seed) != OK:
		return {"route": [], "rewards": [], "balance": -1}
	var rewards: Array[String] = []
	var rooms: int = 0
	while rooms < ROOMS:
		run.begin_battle()
		run.auto_battle()
		if not run.complete_room().ok:
			break
		var chosen: Dictionary = run.choose_reward(0)
		var reward: Dictionary = chosen.get("reward", {})
		rewards.append("%s:%d" % [reward.get("item_id", "?"), int(reward.get("quantity", 0))])
		rooms += 1
	run.advance()
	var balance: int = int(run.status().balance_after)
	var route: Array[StringName] = run.route.duplicate()
	run.close()
	return {"route": route, "rewards": rewards, "balance": balance}


# ---------------------------------------------------------------- 源码卫生

static func _check_source(check: Callable) -> void:
	var scripts: PackedStringArray = []
	for filename: String in DirAccess.get_files_at(DEMO):
		if filename.get_extension() == "gd":
			scripts.append(DEMO.path_join(filename))
	check.call(scripts.size() >= 2, "F067-S1-scripts count=%d" % scripts.size())
	var baked: PackedStringArray = []
	var pattern: RegEx = RegEx.create_from_string(
		"\"(?:damage|heal|cost|amount|seed|hand_limit|energy_per_turn|max_health|max_rounds)\"\\s*:\\s*-?[1-9]")
	for path: String in scripts:
		var source: String = FileAccess.get_file_as_string(path)
		for line: String in source.split("\n"):
			if pattern.search(line) != null and not line.strip_edges().begins_with("#"):
				baked.append("%s: %s" % [path.get_file(), line.strip_edges()])
	check.call(baked.is_empty(), "F067-S2-no-baked-rules %s" % [baked])
	var scene: String = FileAccess.get_file_as_string(DEMO.path_join("main.tscn"))
	check.call(scene.contains("main.gd") and scene.contains("Control"),
		"F067-S3-scene bytes=%d" % scene.length())
	var profile_text: String = FileAccess.get_file_as_string(DEMO.path_join("profile.tres"))
	check.call(profile_text.contains("GmgfProfile") and profile_text.count("[sub_resource") >= 3,
		"F067-S4-profile-modules bytes=%d subresources=%d" % [
			profile_text.length(), profile_text.count("[sub_resource")])


# ---------------------------------------------------------------- 截图

static func _check_screenshots(check: Callable) -> void:
	var hashes: Dictionary[String, String] = {}
	for filename: String in SHOTS:
		var path: String = EVIDENCE.path_join(filename)
		var image: Image = Image.new()
		var error: Error = image.load(path)
		var size: Vector2i = image.get_size()
		var contrast: bool = error == OK and _varied(image)
		var hash: String = FileAccess.get_sha256(path) if error == OK else ""
		check.call(error == OK and size.x >= 800 and size.y >= 600 and contrast,
			"F067-V1-%s load=%d size=%s varied=%s sha256=%s" % [
				filename, error, size, contrast, hash.left(16)])
		if not hash.is_empty():
			hashes[hash] = filename
	check.call(hashes.size() == SHOTS.size(),
		"F067-V2-distinct count=%d/%d" % [hashes.size(), SHOTS.size()])


static func _varied(image: Image) -> bool:
	var background: int = image.get_pixel(2, 2).to_rgba32()
	var differing: int = 0
	var step: int = maxi(image.get_width() / 64, 1)
	var y: int = 0
	while y < image.get_height():
		var x: int = 0
		while x < image.get_width():
			if image.get_pixel(x, y).to_rgba32() != background:
				differing += 1
			x += step
		y += step
	return differing >= 20
