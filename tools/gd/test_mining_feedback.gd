extends SceneTree
## Keep the actual mineral, delivery, officer and presentation-event paths in this probe.
var messages: Array[String] = []
var audio_ids: Array[int] = []

func _initialize() -> void:
	create_timer(60).timeout.connect(func(): quit(1))
	run.call_deferred()

func receive_visual(action: String, args: Array) -> void:
	if action == "feedback": messages.append(args[0])

func receive_sound(action: String, args: Array) -> void:
	if action == "play_id": audio_ids.append(args[0])

func run() -> void:
	var game := root.get_node("Game")
	game.current_map = "chibic2"
	var b = load("res://main.tscn").instantiate()
	root.add_child(b)
	b.set_process(false)
	b.cli_mode = true
	var mine: Dictionary = b.units.filter(func(u): return u.unit == 22)[0]
	var mine_id := int(mine.uid)
	assert(mine.count == 3)
	# With the old percentage mapping both the 75% and 25% cases showed debris.
	for amount in [mine.stock_max, mine.stock_max * 0.75, mine.stock_max * 0.25, 1.0]:
		mine.stock = amount
		b.world.construction_orders._process_sites(b.SIM_DT)
		assert(mine.build_frame == 0 and mine.die_t < 0)
	mine.build_frame = 2
	var snapshot: Dictionary = game.snapshot(b.units,b.world.economy.player_resources(),b.scene_controller._save_extra())
	assert(b.saver.apply_snapshot(snapshot))
	mine = b.world.spatial_index.unit_by_uid(mine_id)
	assert(mine.stock == 1 and mine.build_frame == 0, "a paused load must already show the working mine")
	var hero: Dictionary = b.world.command_groups.control_group_leader(1)
	var worker: Dictionary = b.units.filter(func(u): return u.unit == 30 and u.group_officer == hero.officer.index)[0]
	var depot: Dictionary = b.units.filter(func(u): return u.owner == b.player_owner and u.unit == 1)[0]
	var edge: Vector2 = b.world.interaction_paths._edge_point(depot,Vector2.ZERO,b.DEPOSIT_EDGE_PX)
	b.world.effects.visual_requested.connect(receive_visual)
	b.world.effects.sound_requested.connect(receive_sound)
	hero.officer.level = 0
	hero.officer.exp = 199
	hero.gather_ticks = 99
	b.world.harvesting.extract(hero,mine)
	assert(mine.stock == 1 and hero.carry == 0 and hero.state == "deliver")
	assert(not b.world.economy.deposit(hero))
	assert(hero.officer.exp == 199 and messages.is_empty() and audio_ids.is_empty())
	worker.gather_ticks = 99
	b.world.harvesting.extract(worker,mine)
	assert(mine.stock == 0 and mine.die_t >= 0 and worker.carry == 1)
	worker.ax = edge.x; worker.ay = edge.y
	var before: float = b.stone
	assert(b.world.economy.deposit(worker) and b.stone == before + 1)
	assert(hero.officer.exp == 199 and audio_ids.is_empty())
	hero.ax = edge.x; hero.ay = edge.y
	assert(b.world.economy.deposit(hero) and b.stone == before + 1)
	assert(hero.officer.level == 1 and hero.officer.exp == 0)
	assert(messages.back().contains("采集") and not messages.back().contains("战斗"))
	assert(not b.world.economy.deposit(hero) and audio_ids == [118])
	assert(b.scene.sfx._ids[audio_ids[0]] == "victory.wav" and b.scene.sfx._ids[106] == "died2.wav")
	assert(b.world.entity_factory._spawn_unit(11,b.player_owner,900,900,true))
	var site: Dictionary = b.units.back()
	site.site = true
	worker.build_target = site
	hero.officer.exp = 499
	b.world.construction_orders._complete_site(site)
	assert(hero.officer.level == 2 and messages.back().contains("建造") and audio_ids == [118,118])
	hero.officer.exp = 999
	b.world.officer_teams._grant_officer_exp(hero,1)
	assert(hero.officer.level == 3 and messages.back().contains("战斗") and audio_ids == [118,118,118])
	hero.officer.exp = 1799
	b.world.rules.apply_effect({"kind":"officer_experience","officer":hero.officer.index+1,"amount":1})
	assert(hero.officer.level == 4 and messages.back().contains("晋升") and not messages.back().contains("战斗"))
	assert(audio_ids == [118,118,118,118])
	var other: Dictionary = b.units.filter(func(u): return u.owner != b.player_owner and not u.officer.is_empty())[0]
	other.officer.level = 0; other.officer.exp = 199
	var history := messages.size()
	b.world.officer_teams._grant_officer_exp(other,1)
	assert(other.officer.level == 1 and messages.size() == history and audio_ids.size() == 4)
	b.scene.ready_to_save = false
	b.free()
	print("MINING FEEDBACK PASS live stock and restored mine / final load / commander XP / promotion text and sound")
	quit()
