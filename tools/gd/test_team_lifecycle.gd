extends SceneTree
## 开局编队1 / 主将阵亡自动解散。
func _initialize() -> void:
	create_timer(60).timeout.connect(func(): quit(1))
	_run.call_deferred()
func _run() -> void:
	root.get_node("Game").current_map = "chibic1"
	var b = load("res://main.tscn").instantiate(); root.add_child(b)
	b.set_process(false); b.cli_mode = true
	assert(b.world.command_groups.control_group_size(1) > 1, "开局第一支队伍应占据编队1")
	assert(b.selected.is_empty() and not b.view.classic_panel.visible)
	assert(b.world.command_groups._group_recall(1) and not b.selected.is_empty(), "数字1应呼出编队1")
	var hero: Dictionary = b.selected.filter(func(u): return not (u.get("officer", {}) as Dictionary).is_empty())[0]
	var idx := int(hero.officer.index)
	var lv0 := int(hero.officer.get("level", 0))
	hero.officer.exp = int(preload("res://simulation/definitions/officer_grades.gd").data.thresholds[lv0]) - 1
	b.world.officer_teams._grant_officer_exp(hero, 1)
	assert(int(hero.officer.get("level", 0)) == mini(9, lv0 + 1), "经验达到阈值应升官职")
	var members: Array = b.units.filter(func(u): return int(u.get("group_officer", -1)) == idx)
	assert(not members.is_empty())
	# A manual group containing only members must be freed as well. Mixed groups
	# retain unrelated survivors rather than being erased wholesale.
	var unrelated:Dictionary=b.units.filter(func(u):return int(u.owner)==b.player_owner and u.is_building)[0]
	b.control_groups[2]=members.map(func(u):return int(u.uid))
	b.control_groups[3]=[int(hero.uid),int(unrelated.uid)]
	var before: Dictionary = root.get_node("Game").snapshot(b.units, b.world.economy.player_resources(), b.scene_controller._save_extra())
	var leader_uid: int = hero.uid
	hero.hp = 465
	hero.mou = 35
	assert(b.world.officer_teams._order_disband([members[0],hero]) > 0)
	assert(not b.control_groups.has(1) and not b.control_groups.has(2))
	assert(b.control_groups[3] == [int(unrelated.uid)])
	check_reserve(b, idx, int(members[0].uid))
	assert(b.saver.apply_snapshot(before))
	hero = b.world.spatial_index.unit_by_uid(leader_uid)
	assert(hero.hp == 500 and hero.mou == 10)
	b.world.combat._kill(hero)
	assert(hero.die_t==0 and hero.alive,"check actual lethal-hit tick, before death animation ends")
	assert(b.world.command_groups.control_group_size(1)==0 and b.world.command_groups.control_group_size(2)==0 and not b.world.command_groups._group_recall(1))
	assert(b.control_groups[3]==[int(unrelated.uid)])
	b.view.update_hud_text()
	var game:Node=root.get_node("Game")
	assert(game.save_game(b.units,b.world.economy.player_resources(),b.scene_controller._save_extra()))
	assert(b.saver.apply_snapshot(game.load_save()))
	assert(b.world.command_groups.control_group_size(1)==0 and b.world.command_groups.control_group_size(2)==0)
	assert(not b.world.officer_pool.officer_in_use(idx))
	assert(not b.world.officer_pool.available_officers(b.player_owner).any(func(o): return int(o.index) == idx))
	var survivor: Dictionary = b.world.spatial_index.unit_by_uid(int(members[0].uid))
	assert(not b.world.officer_teams._form_hero_unit(survivor, idx, [survivor]))
	assert(not b.world.officer_pool._officer_pool_state()[str(idx)].has("reserve"))
	hero=b.units.filter(func(u):return int(u.uid)==int(hero.uid))[0]
	members=b.units.filter(func(u):return int(u.owner)==b.player_owner and not u.is_building and u.uid!=hero.uid)
	b.world.battle_simulation._finish_death(hero)
	assert((hero.get("officer", {}) as Dictionary).is_empty(), "主将阵亡应解除武将")
	for m in members:
		assert(int(m.get("group_officer", -1)) == -1, "成员应自动退群")
	print("TEAM LIFECYCLE PASS group1 initial / recall / actual kill / immediate slot release / member-only slot / mixed group retained / dying snapshot / auto-dissolve")
	b.free(); quit(0)

func check_reserve(b: Node2D, index: int, worker_id: int) -> void:
	var game := root.get_node("Game")
	var key := str(index)
	b.sim_tick = 99
	b.world.officer_teams._process_officer_recovery()
	var snapshot: Dictionary = game.snapshot(b.units, b.world.economy.player_resources(), b.saver.save_extra())
	assert(snapshot.simulation.officerPool[key].get("reserve") == {"hp":465.0,"mou":35.0})
	assert(not b.world.officer_pool._officer_pool_state()[key].has("reserve"))
	assert(not b.world.officer_pool.retry_officers()[key].has("reserve"))
	var stable_id: int = b.state.get_instance_id()
	for bad in [null, {}, {"hp":-1,"mou":10}, {"hp":9999,"mou":10}, {"hp":300,"mou":-1}, {"hp":0,"mou":10}]:
		var copy := snapshot.duplicate(true)
		copy.simulation.officerPool[key].reserve = bad
		copy.erase("checksum")
		copy.checksum = game.save_checksum(copy)
		assert(not game.can_rotate_save(copy) and not b.saver.apply_snapshot(copy))
		assert(stable_id == b.state.get_instance_id())
	for ticks in [99,100,400]:
		assert(b.saver.apply_snapshot(snapshot))
		for n in range(100, ticks+1, 100):
			b.sim_tick = n
			b.world.officer_teams._process_officer_recovery()
		var worker: Dictionary = b.world.spatial_index.unit_by_uid(worker_id)
		assert(b.world.officer_teams._form_hero_unit(worker, index, [worker]))
		var deployed: Dictionary = b.units.back()
		assert(deployed.hp == {99:465,100:475,400:505}[ticks] and deployed.maxhp == 500)
		assert(deployed.mou == 35 and not deployed.officer.has("reserve"))
		if ticks == 400:
			var live: Dictionary = game.snapshot(b.units, b.world.economy.player_resources(), b.saver.save_extra())
			assert(b.saver.apply_snapshot(live))
			assert(b.world.spatial_index.unit_by_uid(int(deployed.uid)).hp == 505)
			for target in [int(deployed.uid),worker_id]:
				var invalid := live.duplicate(true)
				var row: Dictionary = invalid.units.filter(func(r): return int(r.uid) == target)[0]
				row.hp = row.simulation.maxhp + (10 if target == int(deployed.uid) else 1)
				assert(not b.saver.apply_snapshot(invalid))
			live.simulation.officerPool[key].reserve = {"hp":0,"mou":0}
			live.erase("checksum")
			live.checksum = game.save_checksum(live)
			assert(not game.can_rotate_save(live) and not b.saver.apply_snapshot(live))
	print("OFFICER RESERVE PASS disband / 100 tick recovery / restore / no chapter carry / malformed reserve rejection")
