extends SceneTree
## Supplied original-game screenshots: member ownership and building work modes.
var b: Node2D
var output := ""
var done := false

func _initialize() -> void:
	create_timer(90).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func capture(label: String) -> void:
	b.view.update_panel()
	b.view.update_hud_text()
	await process_frame
	if output != "" and DisplayServer.get_name() != "headless":
		for frame in range(30): await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="): output = arg.substr(9)
	if output != "": DirAccess.make_dir_recursive_absolute(output)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(1280, 720)
	root.get_node("Game").current_map = "chibil1"
	b = load("res://main.tscn").instantiate(); root.add_child(b)
	b.set_process(false); b.cli_mode = true; b.ai = null
	await process_frame; await process_frame
	var leader: Dictionary = b.world.command_groups.control_group_leader(1)
	var worker: Dictionary = b.units.filter(func(u): return int(u.unit) == 30 and int(u.get("group_officer", -1)) == int(leader.officer.index))[0]
	b.selected = [worker]; worker.carry = 0
	await capture("worker-member")
	var panel = b.view.classic_panel
	assert(panel.captions[0].text == "归属" and panel.values[0].text == str(leader.officer.name).replace(" ", ""))
	assert(not b.view.art_buttons[3].btn.visible)
	worker.carry = 100; worker.carry_kind = "wood"
	b.view.update_panel()
	assert(b.view.art_buttons[3].btn.visible and b.view.art_buttons[3].btn.get_meta("command_id") == 16146)
	worker.carry = 0; worker.carry_kind = ""
	b.view.update_panel()
	assert(not b.view.art_buttons[3].btn.visible)
	assert(_verify_mine_stock(worker))
	assert(b.world.entity_factory._spawn_unit(23, b.player_owner, 1000, 1600, true))
	var bank: Dictionary = b.units.back()
	b.gold = 100000; b.wood = 100000; b.food = 100000; b.stone = 100000
	b.selected = [bank]
	await capture("bank-idle")
	assert(b.view.cmd_capsules.size() == 6)
	for i in range(6): assert(b.view.cmd_buttons[i].visible and b.view.cmd_buttons[i].icon != null and b.view.cmd_buttons[i].text == "")
	assert(is_equal_approx(b.view.cmd_buttons[0].position.y, b.view.cmd_buttons[2].position.y))
	assert(b.world.technology._start_tech(12))
	assert(b.view.cmd_capsules.size() == 1, "starting work should replace the sale buttons immediately")
	for tick in range(80): b.world.technology._process_tech(b.SIM_DT)
	await capture("bank-selling")
	assert(panel.work_icon.visible and panel.progress_bar.visible and panel.progress_bar.value == 40)
	assert(b.view.cmd_capsules.size() == 1 and b.view.cmd_buttons[0].icon != null)
	b.view.command_actions._on_cmd(0); b.player_commands.apply_tick(b.sim_tick + 1)
	assert(not b.world.technology.tech_research_active())
	assert(b.view.cmd_capsules.size() == 6 and not panel.work_icon.visible)
	assert(b.world.technology._start_tech(12))
	for tick in range(200): b.world.technology._process_tech(b.SIM_DT)
	assert(b.view.cmd_capsules.size() == 6 and not panel.work_icon.visible, "sale completed between HUD refreshes")
	check_bank_sales()
	var hq: Dictionary = b.units.filter(func(u): return int(u.unit) == 0 and int(u.owner) == b.player_owner)[0]
	b.selected = [hq]; assert(b.world.production._queue_train(b.player_owner, hq, 30))
	assert(panel.work_icon.visible and b.view.cmd_capsules.size() == 1)
	b.trainings[0].t = 60
	await capture("hq-training")
	assert(panel.work_icon.visible and panel.work_badge.visible and panel.work_badge.text=="100人" and panel.progress_bar.value == 40)
	assert(b.view.cmd_capsules.size() == 1)
	assert(panel.work_icon.texture == b.remaster_art.recruitment_portrait(30))
	b.world.production._cancel_training(hq)
	assert(not panel.work_icon.visible and b.view.cmd_capsules[0].get("production",false))
	# Click the same square again as soon as the previous worker appears.
	for batch in 3:
		b.view.command_actions._on_cmd(0)
		b.player_commands.apply_tick(b.sim_tick + 1)
		assert(b.trainings.size() == 1 and b.trainings[0].unit == 30)
		b.trainings[0].t = 1
		b.world.production._process_trainings(b.SIM_DT)
		assert(b.trainings.is_empty() and not panel.work_icon.visible)
		assert(b.view.cmd_capsules[0].get("production",false), "a stale cancel action swallowed the next recruit")
	if not (await _verify_recruitment_portraits(hq)):
		quit(1)
		return
	assert(b.world.entity_factory._spawn_unit(12, b.player_owner, 1050, 1600, true))
	var barracks: Dictionary = b.units.back()
	b.selected = [barracks]; assert(b.world.production._queue_train(b.player_owner, barracks, 32))
	b.trainings[0].t = 50
	await capture("barracks-training")
	assert(panel.work_icon.visible and panel.work_icon.texture == b.remaster_art.recruitment_portrait(32))
	assert(panel.work_badge.visible and panel.work_badge.text == "100人" and panel.progress_bar.value == 50)
	b.world.production._cancel_training(barracks)
	await _verify_specialized_panels(hq)
	assert(b.world.entity_factory._spawn_unit(18, b.player_owner, 1100, 1600, true))
	var site: Dictionary = b.units.back(); site.site = true; site.hp = site.maxhp * 0.25
	b.selected = [site]
	for dimensions in [Vector2i(640,480), Vector2i(1280,720), Vector2i(1920,1080)]:
		root.size = dimensions; await process_frame
		await capture("construction-%d" % dimensions.x)
		assert(panel.progress_bar.visible and panel.progress_bar.value == 25 and not panel.work_icon.visible)
		assert(b.view.right_panel.get_global_rect().encloses(panel.progress_bar.get_global_rect()))
		assert(b.view.right_panel.get_global_rect().encloses(b.view.cmd_buttons[0].get_global_rect()))
	print("BUILDING PANELS PASS member ownership / empty return / sale icons / sale cancel / training badge / construction progress /640-1920")
	done = true; quit()

func check_bank_sales() -> void:
	# The disc panel displays food, wood, iron. Internal rows start with wood.
	var initial: Dictionary = b.world.economy.player_resources().duplicate()
	b.wood = 9800; b.food = 8100; b.stone = 6700
	for slot in 6:
		var key: String = ["food","wood","stone"][slot%3]
		var amount := 1000 if slot < 3 else 5000
		var gain: int = [800,500,1000,4000,2500,5000][slot]
		var expected: Dictionary = b.world.economy.player_resources().duplicate()
		var item: Dictionary = b.view.cmd_capsules[slot]
		assert(item.tech == [13,12,14,16,15,17][slot] and item.sale and item.enabled)
		assert(item.text.begins_with(["卖粮","卖木","卖铁"][slot%3]))
		b.view.command_actions._on_cmd(slot)
		assert(b.player_commands.apply_tick(b.sim_tick+1)==1)
		expected[key] -= amount
		assert(b.world.economy.player_resources() == expected)
		for tick in 199: b.world.technology._process_tech(b.SIM_DT)
		assert(b.world.economy.player_resources() == expected)
		b.world.technology._process_tech(b.SIM_DT)
		expected.gold += gain
		assert(b.world.economy.player_resources() == expected and b.view.cmd_capsules.size()==6)
	b.world.economy.write_player_resources(initial)
	print("BANK SALES PASS six command slots / food wood iron / exact debit and delayed gold")

func _verify_mine_stock(worker: Dictionary) -> bool:
	var mines: Array = b.units.filter(func(u): return int(u.unit) == 22)
	assert(mines.size() == 2)
	for mine in mines:
		b.selected = [mine]
		b.view.update_panel()
		assert(mine.stock == (30000 if mine.A == 55 else 15000) and mine.map_object)
		assert(b.view.classic_panel.values[3].text == str(int(mine.stock)))
		assert(b.view.classic_panel.values[4].text == "可采集")
	var target: Dictionary = mines[0]
	b.selected = [target]
	b.view.update_panel()
	worker.gather_ticks = 99
	b.harvesting.extract(worker, target)
	b.view.update_panel()
	assert(worker.carry == 200 and b.view.classic_panel.values[3].text == "29800", "Stock-only changes refresh the selection cache in the same tick")
	worker.carry = 0.0
	worker.carry_kind = ""
	worker.state = "idle"
	var target_uid := int(target.uid)
	var worker_uid := int(worker.uid)
	var game := root.get_node("Game")
	assert(game.save_game(b.units, b.world.economy.player_resources(), b.scene_controller._save_extra()))
	assert(b.saver.apply_snapshot(game.load_save()))
	target = b.units.filter(func(u): return int(u.uid) == target_uid)[0]
	worker = b.units.filter(func(u): return int(u.uid) == worker_uid)[0]
	b.selected = [target]
	b.view.update_panel()
	assert(target.stock == 29800 and b.view.classic_panel.values[3].text == "29800")
	target.stock = 200.0
	worker.gather_ticks = 99
	b.harvesting.extract(worker, target)
	assert(target.stock == 0.0 and target.hp == 0.0 and target.die_t >= 0.0)
	assert(worker.carry == 200 and worker.carry_kind == "stone")
	print("LIU MINE PANEL PASS two fresh mines / stock reflected after extraction / save-and-load / depletion")
	return true

func _verify_recruitment_portraits(hq: Dictionary) -> bool:
	var separate_regions := {}
	var cases := [[0, [30]], [6, [36,37]], [12, [32,38,41,43]], [14, [45,39,42,44]]]
	var tier: int = int(b.player_tech.level)
	for sample in cases:
		var building := hq
		var bid: int = sample[0]
		var ids: Array = sample[1]
		if bid != 0:
			assert(b.world.entity_factory._spawn_unit(bid, b.player_owner, 1150 + bid*44, 1550, true))
			building = b.units.back()
		b.selected = [building]
		await capture("recruitment-%d-tier-1" % bid)
		var portrait: AtlasTexture = b.remaster_art.recruitment_portrait(ids[0])
		assert(portrait != null and b.view.cmd_buttons[0].icon == portrait)
		assert(b.view.cmd_capsules.filter(func(spec): return bool(spec.get("production", false))).size() == 1, "first tier still exposes just its original single recruit")
		assert(not separate_regions.has(portrait.region), "each troop family needs its own artwork")
		separate_regions[portrait.region] = true
		b.player_tech.level = 1 if bid == 6 else 3
		await capture("recruitment-%d-full" % bid)
		for i in range(ids.size()):
			var variant: AtlasTexture = b.remaster_art.recruitment_portrait(ids[i])
			assert(variant != null)
			assert(variant.region == portrait.region and variant.region.size.x >= 512)
			assert(variant.atlas.resource_path.ends_with("recruitment-painted-v2.png"))
			var badge := b.view.cmd_buttons[i].get_node_or_null("ProductionProgress") as Label
			assert(badge != null and badge.visible and badge.text == b.view.cmd_capsules[i].progress_label)
			assert(b.view.cmd_buttons[i].icon == variant)
			assert(b.view.cmd_capsules[i].progress_label.begins_with(str([100,200,500,1000][i])))
		if bid == 6:
			var button: Button = b.view.cmd_buttons[1]
			var gold: float = b.gold
			b.gold = 0
			await capture("recruitment-6-unaffordable")
			assert(button.visible and button.disabled and button.get_theme_color("icon_disabled_color").r < 0.6)
			b.view.command_actions._on_cmd(1)
			assert(b.player_commands.apply_tick(b.sim_tick + 1) == 0)
			b.gold = gold
			await capture("recruitment-6-available")
			b.view.command_actions._on_cmd(1)
			assert(b.player_commands.apply_tick(b.sim_tick + 1) == 1)
			await capture("recruitment-6-training")
			assert(b.view.classic_panel.work_icon.texture == b.remaster_art.recruitment_portrait(37))
			assert(b.view.classic_panel.work_badge.visible and b.view.classic_panel.work_badge.text == "200人")
			b.world.production._cancel_training(building)
		b.player_tech.level = tier
	assert(b.remaster_art.recruitment_portrait(34) != null and b.remaster_art.recruitment_portrait(40) != null)
	print("RECRUITMENT PORTRAITS PASS distinct worker/cavalry/infantry/bow portraits / original tiers / disabled / active training")
	return true

func _verify_specialized_panels(hq: Dictionary) -> void:
	root.size = Vector2i(1920,1080)
	await process_frame
	var saved_tech: Dictionary = b.player_tech.duplicate(true)
	var mission: int = b.scenario_mission
	var side: Dictionary = b.world.technology._ai_side(b.player_owner)
	var gate: int = int(side.init[1])
	side.init[1] = 4
	var buildings := {0:hq}
	for kind in [1, 2, 4, 8, 20]:
		assert(b.world.entity_factory._spawn_unit(kind, b.player_owner, 1370 + 44*kind, 1771, true))
		buildings[kind] = b.units.back()
	var seen := {}
	for bid in [0, 1, 4, 2, 8, 20]:
		var rows: Array = {0:[0,1,2], 1:[0,1,2], 4:[3,4,5], 2:[6,7,8,9,10,11], 8:[18,19], 20:[20,21,22]}[bid]
		for row in rows:
			var icon: AtlasTexture = b.remaster_art.technology_icon(row,bid)
			assert(icon != null and icon.region.size.x >= 300 and icon.region.size.y >= 300)
			assert(not seen.has(icon) and icon.filter_clip and icon == b.remaster_art.technology_icon(row,bid))
			seen[icon] = true
	for uid in [34,46,48,47,49]:
		var icon: AtlasTexture = b.remaster_art.recruitment_portrait(uid)
		assert(icon != null and icon.filter_clip and not seen.has(icon))
		seen[icon] = true
	assert(seen.size() == 25)
	for bid in [0,1,4,2]:
		b.selected = [buildings[bid]]
		await capture("technology-building-%d" % bid)
		for item in {0:[[1,0]],1:[[1,0]],4:[[0,3]],2:[[0,6],[3,9]]}[bid]:
			var btn: Button = b.view.cmd_buttons[item[0]]
			assert(btn.visible and btn.text.is_empty() and btn.icon == b.remaster_art.technology_icon(item[1], bid))
			assert(b.view.cmd_capsules[item[0]].tech == item[1] and not btn.disabled)
	assert(not b.view.cmd_buttons[1].visible and not b.view.cmd_buttons[2].visible)
	b.view.command_actions._on_cmd(3)
	assert(b.player_commands.apply_tick(b.sim_tick+1)==1 and b.research_jobs[0].tech==9)
	await capture("technology-armor-active")
	assert(b.view.classic_panel.work_icon.texture == b.remaster_art.technology_icon(9,2))
	b.view.command_actions._on_cmd(0)
	assert(b.player_commands.apply_tick(b.sim_tick+1)==1 and b.research_jobs.is_empty())
	await _verify_hq_upgrade(hq,buildings[2])
	b.player_tech.level=2
	b.player_tech.bow=3
	b.player_tech.weapon=3
	b.scenario_mission=29
	b.selected=[buildings[8]]
	await capture("technology-catapult")
	assert(b.view.cmd_buttons[0].icon==b.remaster_art.recruitment_portrait(34))
	assert(b.view.cmd_buttons[1].icon==b.remaster_art.technology_icon(18,8))
	b.selected=[buildings[20]]
	await capture("technology-dock")
	assert(b.view.cmd_page_count==1 and b.view.cmd_capsules.size()==7)
	for slot in range(7):
		var btn: Button = b.view.cmd_buttons[slot]
		var uid: int = [46,48,47,-1,-1,-1,49][slot]
		var art: Texture2D = b.remaster_art.recruitment_portrait(uid) if uid>=0 else b.remaster_art.technology_icon(slot+17,20)
		assert(btn.visible and btn.text.is_empty() and not btn.disabled and btn.icon == art)
		assert(btn.get_global_rect().is_equal_approx(b.view.art_buttons[slot].btn.get_global_rect()))
		var before: Dictionary = b.world.economy.player_resources().duplicate(true)
		b.view.command_actions._on_cmd(slot)
		assert(b.player_commands.apply_tick(b.sim_tick+1)==1)
		if uid>=0:
			assert(b.trainings.size()==1 and b.trainings[0].unit==uid)
		else:
			assert(b.research_jobs.size()==1 and b.research_jobs[0].tech==slot+17)
		var cost: Dictionary = b.world.ai_economy.ai_unit_cost(uid) if uid>=0 else b.world.technology.tech_cost(slot+17)
		var after: Dictionary = b.world.economy.player_resources()
		for resource in ["gold","food","wood","stone"]:
			assert(int(before[resource])-int(after[resource])==int(cost.get(resource,0)))
		await capture("technology-dock-active-%d" % slot)
		assert(b.view.classic_panel.work_icon.texture==art and not b.view.classic_panel.work_badge.visible)
		b.view.command_actions._on_cmd(0)
		assert(b.player_commands.apply_tick(b.sim_tick+1)==1 and b.trainings.is_empty() and b.research_jobs.is_empty())
		b.view.update_panel()
	b.player_tech = saved_tech
	b.scenario_mission = mission
	side.init[1]=gate
	print("PRODUCTION ICONS PASS 25 HD cells / headquarters variants / sparse research slots / seven dock actions and costs")

func _verify_hq_upgrade(hq: Dictionary, armory: Dictionary) -> void:
	b.selected = [hq]
	b.view.flush_visuals()
	await capture("hq-tier1")
	var panel = b.view.classic_panel
	var start: Dictionary = b.world.economy.player_resources().duplicate(true)
	var nodes: Dictionary = b.view.unit_nodes(hq)
	assert(nodes.frame == 0 and panel.rank_label.text == "一级")
	for attempt in 2:
		b.view.command_actions._on_cmd(1)
		assert(b.player_commands.apply_tick(b.sim_tick + 1) == 1)
		b.view.flush_visuals()
		await capture("hq-scaffold-%d" % attempt)
		assert(nodes.frame == 3 and panel.rank_label.text == "一级")
		assert(panel.portrait.texture.region == b.remaster_art.unit_icon(0,0).region)
		assert(panel.work_icon.texture == b.remaster_art.technology_icon(0,0))
		assert(b.gold == start.gold - 2000 and b.wood == start.wood - 1000 and b.stone == start.stone - 700 and b.food == start.food)
		if attempt == 0:
			b.view.command_actions._on_cmd(0)
			assert(b.player_commands.apply_tick(b.sim_tick + 1) == 1)
			b.view.flush_visuals()
			await capture("hq-research-cancelled")
			assert(nodes.frame == 0 and b.gold == start.gold - 500 and b.wood == start.wood - 250 and b.stone == start.stone - 175)
			start = b.world.economy.player_resources().duplicate(true)
	for tick in 200: b.world.technology._process_tech(b.SIM_DT)
	b.view.flush_visuals()
	await capture("hq-tier2")
	assert(nodes.frame == 2 and panel.rank_label.text == "二级")
	assert(panel.portrait.texture.region == b.remaster_art.unit_icon(0,2).region)
	b.selected = [armory]
	await capture("armory-after-hq")
	assert(panel.rank_label.text == "一级" and b.view.cmd_buttons[0].visible and b.view.cmd_buttons[3].visible)
	print("HEADQUARTERS VIEW PASS research scaffold / 75 percent refund / final roof and portrait / independent armory")
