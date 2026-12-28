extends SceneTree
## Use live player commands and scene transitions. No edits to the officer record.
var battle: Node2D
var game: Node

func _initialize() -> void:
	run.call_deferred()

func _ready_battle(map_id: String) -> void:
	for frame in 3: await process_frame
	battle = current_scene
	assert(battle.map_id == map_id and game.current_map == map_id)
	if battle.view.event_view.active: battle.view.event_view._finish_media()
	if battle.view.briefing.is_open: battle.view.briefing.close()
	battle.set_process(false)
	battle.view.completion.automatic = true
	battle.cli_mode = false
	assert(not paused)

func _man_chong() -> Dictionary:
	var leader: Dictionary = battle.world.command_groups.control_group_leader(1)
	assert(int(leader.officer.index) == 89)
	return leader

func _experience() -> int:
	return int(_man_chong().officer.get("exp",0))

func run() -> void:
	game = root.get_node("Game")
	assert(game.change_battle("chibic4") == OK)
	await _ready_battle("chibic4")
	assert(_experience() == 0 and battle.gold == 5000)
	var original_count: int = battle.units.size()
	battle.selected = [_man_chong()]
	assert(battle.player_commands.submit("build", [_man_chong()], Vector2(374,726), -1, 11) > 0)
	battle.world.battle_simulation._sim_step(battle.SIM_DT)
	assert(battle.gold == 5000 and battle.stone == 2000 and battle.units.size() == original_count)
	assert(battle.selected == [_man_chong()] and _man_chong().has("planned_build"))
	var marching: Dictionary = game.snapshot(battle.units,battle.world.economy.player_resources(),battle.saver.save_extra())
	var malformed := marching.duplicate(true)
	for u in malformed.units:
		if u.simulation.has("planned_build"): u.simulation.planned_build.a = 64000
	malformed.erase("checksum")
	malformed.checksum = game.save_checksum(malformed)
	assert(not battle.saver.apply_snapshot(malformed))
	assert(_man_chong().has("planned_build") and battle.gold == 5000)
	assert(battle.player_commands.submit("move", [_man_chong()], Vector2(506,924)) > 0)
	for tick in 100: battle.world.battle_simulation._sim_step(battle.SIM_DT)
	assert(not _man_chong().has("planned_build") and battle.gold == 5000 and battle.units.size() == original_count)
	assert(not battle.units.any(func(u): return u.has("build_leader")))
	assert(battle.saver.apply_snapshot(marching),battle.saver.last_load_error)
	assert(_man_chong().has("planned_build") and battle.gold == 5000)
	battle.gold = 100
	for tick in 180: battle.world.battle_simulation._sim_step(battle.SIM_DT)
	var player_sites: Array = battle.units.filter(func(u): return u.owner == battle.player_owner and u.site)
	assert(player_sites.is_empty() and not _man_chong().has("planned_build") and battle.gold == 100,
		"Arrival after spending funds: sites=%d plan=%s gold=%d" % [player_sites.size(), _man_chong().get("planned_build",{}), battle.gold])
	assert(battle.saver.apply_snapshot(marching),battle.saver.last_load_error)
	assert(_man_chong().has("planned_build") and battle.gold == 5000)
	print("FOUNDATION MARCH PASS no advance charge / interrupted / invalid site / resources spent / save in transit")
	for tick in 1100:
		battle.world.battle_simulation._sim_step(battle.SIM_DT)
		if _experience() > 0: break
	assert(_experience() == 15 and battle.gold == 4800 and battle.wood == 4900 and battle.stone == 1900)
	assert(not battle.units.any(func(u): return u.has("build_leader") or u.has("planned_build")))
	var transfer: Dictionary = battle.view.host.queries.status.campaign_officers()
	assert(transfer.is_read_only() and transfer["89"].is_read_only() and transfer["89"].exp == 15)
	assert(game.advance_campaign(battle.map_id, false, transfer))
	await _ready_battle("chibic5")
	assert(_experience() == 15 and battle.gold == 5000 and battle.stone == 1500)
	assert(battle.units.filter(func(u): return int(u.group_officer) == 89 and u.unit == 30).size() == 6)
	assert(battle.view.host.queries.unit.team_soldiers(battle.player_owner, 89) == 600)
	assert(int(battle.state._officer_initial_state["89"].exp) == 0)
	var officer := _man_chong()
	var origin := Vector2(officer.ax,officer.ay)
	var option: Dictionary = battle.build_types.filter(func(row): return row.unit == 11)[0]
	var issued := false
	for delta in [Vector2(-270,70),Vector2(-175,25),Vector2(-150,65),Vector2(-90,25),Vector2(130,45)]:
		var place: Dictionary = battle.world.construction_orders.build_placement_at(origin+delta,option,[officer])
		if not place.valid: continue
		issued = battle.player_commands.submit("build",[officer],place.anchor,-1,11)>0
		break
	assert(issued)
	for tick in 1100:
		battle.world.battle_simulation._sim_step(battle.SIM_DT)
		if _experience() == 30: break
	assert(_experience() == 30 and battle.gold == 4800)
	var slot: Dictionary = game.snapshot(battle.units, battle.world.economy.player_resources(), battle.saver.save_extra())
	assert(game.is_valid_save(slot) and int(slot.simulation.officerPool["89"].exp) == 30)
	assert(int(slot.simulation.entryOfficers["89"].exp) == 15)
	var bad_entry := slot.duplicate(true)
	bad_entry.simulation.entryOfficers["89"].level = 10
	bad_entry.erase("checksum")
	bad_entry.checksum = game.save_checksum(bad_entry)
	assert(not game.is_valid_save(bad_entry) and not battle.saver.apply_snapshot(bad_entry))
	print("CAMPAIGN GROWTH PASS C4 granary +15 / C5 Man Chong +15 / fresh resources and 6 workers")
	assert(game.change_battle("chibic5") == OK)
	await _ready_battle("chibic5")
	assert(_experience() == 0)
	assert(battle.saver.apply_snapshot(slot), battle.saver.last_load_error)
	assert(_experience() == 30 and int(battle.view.host.queries.status.campaign_officers(true)["89"].exp) == 15)
	battle.view.completion.automatic = true
	battle.cli_mode = false
	battle.view.show_end(2)
	assert(battle.view.completion.defeat.visible and paused)
	assert(battle.view.completion.defeat.texture.get_width() >= 1600 and not battle.view.completion.defeat_delay.is_stopped())
	battle.view.completion.defeat_delay.timeout.emit()
	await _ready_battle("chibic5")
	assert(_experience() == 15 and battle.game_end == 0 and battle.gold == 5000 and battle.stone == 1500)
	assert(game.change_battle("chibic4") == OK)
	await _ready_battle("chibic4")
	assert(_experience() == 0)
	print("CAMPAIGN RESET PASS v%d live 30 / defeat art / retry at entry 15 / direct selection at 0" % game.SAVE_VERSION)
	battle.scene.ready_to_save = false
	quit()
