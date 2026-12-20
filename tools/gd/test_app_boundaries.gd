extends SceneTree
const LevelCatalog = preload("res://app/campaign/level_catalog.gd")
const Campaign = preload("res://app/campaign/campaign_session.gd")
const Storage = preload("res://app/saves/user_storage.gd")
func _initialize() -> void: run.call_deferred()
func run() -> void:
	_catalog_and_transitions()
	_continuation()
	_paths()
	_snapshot()
	print("APP BOUNDARIES PASS indexed catalog once / frozen metadata / failed and successful navigation / error preservation / portable normalization / read-only canonical transport snapshot")
	quit()

func _catalog_and_transitions() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/db/level_index.json"))
	var reads := [0]
	var catalog := LevelCatalog.new(func(): reads[0] += 1; return raw)
	var rows := catalog.levels(); var name: String = rows[0].name
	raw.levels[0].name = "changed source"
	for repeat in range(50):
		assert(is_same(rows,catalog.levels()) and catalog.next_level("chibil7a").map == "chibil8")
		assert(catalog.next_level("chibil6", true).map == "chibil7a")
	# CB.EXE dispatches ordinary victories differently from scripted exits.
	assert(raw.order.size() == 34)
	for id in range(34):
		var next_id: int = {5:7, 6:8, 14:16, 15:-1, 16:-1, 29:32, 31:-1, 33:-1}.get(id, id+1)
		var expected: String = raw.order[next_id] if next_id >= 0 else ""
		assert(catalog.next_level(raw.order[id]).get("map", "") == expected)
		var scripted: String = raw.order[id+1] if id in [5, 14, 29] else expected
		assert(catalog.next_level(raw.order[id], true).get("map", "") == scripted)
	assert(reads[0] == 1 and rows.is_read_only() and rows[0].is_read_only() and rows[0].name == name)
	var broken := LevelCatalog.new(func(): return {"levels":[]})
	assert(not broken.initialize().is_empty() and broken.levels().is_read_only() and broken.read_count == 1)
	var campaign := Campaign.new(); campaign.catalog = catalog
	campaign.current_map = "chibil1"; campaign.pending_load = true; campaign.pending_load_slot = 7; campaign.last_load_error = "prior error"
	var invoked := [0]
	var failure := func():
		invoked[0] += 1
		assert(campaign.current_map == "chibil2" and campaign.pending_load_slot == 3)
		return ERR_CANT_CREATE
	assert(campaign.transition("chibil2",failure,3) == ERR_CANT_CREATE)
	assert(invoked[0] == 1 and campaign.current_map == "chibil1" and campaign.pending_load and campaign.pending_load_slot == 7 and campaign.last_load_error == "prior error")
	assert(campaign.transition("unknown",failure) == ERR_INVALID_PARAMETER and invoked[0] == 1)
	assert(campaign.transition("chibil2",func(): return OK) == OK)
	assert(campaign.current_map == "chibil2" and not campaign.pending_load and campaign.pending_load_slot == 0)
	campaign.pending_load = true; campaign.pending_load_slot = 2; campaign.last_load_error = "load failure"
	assert(campaign.leave(func(): return ERR_CANT_CREATE) == ERR_CANT_CREATE and campaign.pending_load_slot == 2)
	assert(campaign.leave(func(): return OK) == OK and not campaign.pending_load and campaign.last_load_error == "load failure")

func _continuation() -> void:
	var campaign := Campaign.new()
	var ok := func(): return OK
	var failure := func(): return ERR_CANT_CREATE
	var earned := {"89":{"level":2,"exp":15,"hasExp":true}}
	assert(campaign.transition("chibil6", ok) == OK)
	assert(campaign.continue_battle("chibil6", failure, earned) == ERR_CANT_CREATE)
	assert(campaign.take_officer_progress("chibil7b").is_empty())
	assert(campaign.continue_battle("chibil6", ok, earned, true) == OK)
	assert(campaign.current_map == "chibil7a")
	earned["89"].exp = 99
	assert(campaign.leave(failure) == ERR_CANT_CREATE)
	assert(campaign.take_officer_progress("chibil7a")["89"].exp == 15)
	assert(campaign.take_officer_progress("chibil7a").is_empty())
	assert(campaign.continue_battle("chibil7a", ok, earned) == OK)
	assert(campaign.take_officer_progress("chibic1").is_empty())
	assert(campaign.take_officer_progress("chibil8").is_empty())
	assert(campaign.continue_battle("chibil8", ok, earned, false, true) == OK)
	assert(campaign.transition("chibil8", ok, 3) == OK)
	assert(campaign.take_officer_progress("chibil8").is_empty())
	assert(campaign.continue_battle("chibil8", ok, earned) == OK)
	assert(campaign.restore_battle("chibil9", func(): return true))
	assert(campaign.take_officer_progress("chibil9").is_empty())
	assert(campaign.continue_battle("chibil9", ok, earned) == OK)
	assert(campaign.leave(ok) == OK and campaign.take_officer_progress("chibil10").is_empty())
	assert(campaign.continue_battle("chibil1", ok, earned) == ERR_INVALID_PARAMETER)
	var test_block := [[{"index":89,"level":2,"exp":15},{"index":0,"level":0,"exp":8},{"index":1,"level":8,"exp":12}]]
	const Opening = preload("res://app/battle/startup/opening_officers.gd")
	Opening.apply_ranks(test_block, [{"roster":[90,1,2],"ranks":[4,0,0]}])
	assert(test_block[0][0].level == 3 and test_block[0][0].exp == 15)
	assert(test_block[0][1].level == 5 and test_block[0][1].exp == 8)
	assert(test_block[0][2].level == 8 and test_block[0][2].exp == 12)
	var officers := Opening.pool([])
	for chapter in range(6,14):
		var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/chibic%d.json" % chapter))
		Opening.apply_ranks(officers,map.scenario.sides)
		var wen_pin: Dictionary = officers[3].filter(func(unit): return int(unit.index) == 99)[0]
		assert(int(wen_pin.level) == 3 and preload("res://simulation/definitions/officer_grades.gd").cell(wen_pin).rank == "牙门将军")

func _paths() -> void:
	for value in ["", "../saves", "child/../saves", "C:", "C:/", "C:relative", "//server/share", "res://data", "user://saves", "C:/file:stream", "bad?path"]:
		assert(not Storage.resolve_portable_root(value,"C:/game").valid,value)
	assert(Storage.resolve_portable_root("userdata/./saves/","C:/game").root == "C:/game/userdata/saves")
	assert(Storage.resolve_portable_root("D:\\private\\saves","C:/game").root == "D:/private/saves")
	assert(Storage.resolve_portable_root("/tmp/saves","/opt/game").root == "/tmp/saves")
	assert(Storage.resolve_portable_root("saves","/opt/game").root == "/opt/game/saves")

func _snapshot() -> void:
	var game: Node = root.get_node("Game"); game.current_map = "chibic1"
	var battle: Node2D = load("res://main.tscn").instantiate(); root.add_child(battle); battle.set_process(false)
	var source: Dictionary = battle.units.filter(func(u): return int(u.unit) == 30)[0]
	var ship: Dictionary = source.duplicate(true); ship.uid = 1000; ship.unit = 47
	ship.carry_n = 99; ship.carry_hp = 999.; ship.loaded = false; ship.group_officer = -1
	var passenger: Dictionary = source.duplicate(true); passenger.uid = 1001
	passenger.attached = true; passenger.aboard_uid = 1000; passenger.hp = 87.; passenger.state = "boarded"
	var corpse: Dictionary = passenger.duplicate(true); corpse.uid = 1002; corpse.die_t = 0.; corpse.state = "dead"
	battle.units = [ship,passenger,corpse]; battle.next_uid = 1003; battle.selected = []
	var before: Array = battle.units.duplicate(true)
	var extra: Dictionary = battle.saver.save_extra()
	assert(battle.units == before,"Preparing save extras is a query")
	var saved: Dictionary = game.snapshot(battle.units,battle.world.economy.player_resources(),extra)
	assert(battle.units == before,"Canonical serialization cannot repair the live world")
	var fields: Dictionary = saved.units[0].simulation
	assert(fields.carry_n == 1 and fields.carry_hp == 87. and fields.loaded)
	assert(saved.units[2].simulation.aboard_uid == -1 and corpse.aboard_uid == 1000)
	assert(game.is_valid_save(saved),"The projected manifest remains a valid current archive")
	passenger.hp = float(passenger.maxhp) + 1
	assert(not game.is_valid_save(game.snapshot(battle.units,battle.world.economy.player_resources(),extra)),
		"A carrier manifest with impossible passenger HP must not replace a usable save")
	battle.scene.ready_to_save = false; battle.free()
