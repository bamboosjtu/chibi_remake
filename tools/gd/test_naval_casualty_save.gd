extends SceneTree
## A ready naval slot must remain loadable after losses, including before the next AI think.
var done := false
var battle: Node2D
var game: Node

func _initialize() -> void:
	create_timer(120).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func roundtrip(label: String) -> bool:
	if not game.save_game(battle.units, battle.world.economy.player_resources(), battle.scene_controller._save_extra()):
		printerr("NAVAL CASUALTY FAIL save ", label); return false
	var payload: Dictionary=game.load_save()
	var ids: Dictionary={}
	for unit in payload.units: ids[int(unit.uid)]=unit
	print("NAVAL CASUALTY VALIDATION ",label," naval=",battle.ai.naval.valid_snapshot(payload.simulation.ai.navalSlots,ids,payload.trainings,payload.nextUid)," land=",battle.ai.slots.valid_snapshot(payload.simulation.ai.trainingSlots,ids,payload.trainings,payload.nextUid))
	if not battle.saver.apply_snapshot(payload):
		printerr("NAVAL CASUALTY FAIL load ", label); return false
	return true

func run() -> void:
	game=root.get_node("Game");game.current_map="chibic13"
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true
	var owner: int=battle.world.ai_economy.ai_owners()[0]
	var members: Array=[]
	for i in range(8):
		var centre:=Vector2i(-1,-1)
		for index in range(battle.map_data.waterWalkable.size()):
			if int(battle.map_data.waterWalkable[index])!=1:continue
			var cell:=Vector2i(index/int(battle.map_data.cols),index%int(battle.map_data.cols))
			if battle.world.spatial_index._unit_placement_free(cell,46,1):
				centre=cell;break
		assert(centre.x>=0,"Naval fixture requires free water")
		var anchor: Vector2=battle.nav.anchor_of(centre.x,centre.y)
		assert(battle.world.entity_factory._spawn_unit(46,owner,anchor.x,anchor.y))
		members.append(int(battle.units.back().uid))
	var rec: Dictionary=battle.ai.naval.record(owner,0)
	rec.members=members;rec.flagship=members[0];rec.ready=true
	if not roundtrip("full slot"):
		done=true;quit(1);return
	var victim: Dictionary=battle.units.filter(func(u):return int(u.uid)==int(members[0]))[0]
	battle.world.combat._kill(victim)
	battle.ai.naval.refresh(owner)
	if not roundtrip("seven survivors after flagship death"):
		done=true;quit(1);return
	rec=battle.ai.naval.record(owner,0)
	assert(rec.members.size()==7 and not rec.ready and rec.flagship==members[1])
	# Saving immediately after a second casualty must not serialize stale membership.
	victim=battle.units.filter(func(u):return int(u.uid)==int(members[1]))[0]
	battle.world.combat._kill(victim)
	assert(roundtrip("six survivors before AI refresh"))
	rec=battle.ai.naval.record(owner,0)
	assert(rec.members.size()==6 and not rec.ready and rec.flagship==members[2])
	for uid in rec.members.duplicate():
		battle.world.combat._kill(battle.units.filter(func(u):return int(u.uid)==int(uid))[0])
	assert(roundtrip("complete loss before AI refresh"))
	rec=battle.ai.naval.record(owner,0)
	assert(rec.members.is_empty() and not rec.ready and int(rec.flagship)==-1)
	print("NAVAL CASUALTY SAVE PASS full8 / flagship loss / partial loss before think / total loss / snapshot roundtrip")
	battle.free()
	_player_fleet()
	done = true
	quit(0)

func _player_fleet() -> void:
	game.current_map = "chibil10"
	battle = load("res://main.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)
	battle.cli_mode = true
	var commander: Dictionary = battle.units.filter(func(u): return int(u.owner) == 1 and int(u.unit) == 52)[0]
	assert(int(commander.officer.index) == 0 and int(commander.officer.heroType) == 35)
	var ships: Array = battle.units.filter(func(u): return int(u.owner) == 1 and int(u.group_officer) == 0)
	assert(ships.size() == 4)
	var commands: Object = battle.world.player_commands
	assert(commands.submit("disband", [commander]) == 1)
	assert(commands.apply_tick(battle.sim_tick + 1) == 1)
	assert(ships.all(func(u): return u.group_officer == -1))
	battle.selected = ships.duplicate()
	assert(commands.submit("assign_officer", ships, Vector2.ZERO, -1, 0) == 4)
	assert(commands.apply_tick(battle.sim_tick + 1) == 1)
	commander = battle.units.back()
	assert(int(commander.unit) == 52 and int(commander.officer.index) == 0 and int(commander.officer.heroType) == 35)
	assert(commander.hp == 500 and commander.maxhp == 500 and commander.base_maxhp == 500)
	assert(ships.all(func(u): return u.group_officer == 0))
	var uid := int(commander.uid)
	var destination: Vector2 = battle.nav.anchor_of(77, 209)
	assert(commands.submit("move", [commander], destination) == 1)
	assert(commands.apply_tick(battle.sim_tick + 1) == 1)
	assert(commander.state == "move" and ships.all(func(u): return u.state == "move"))
	var start := Vector2(commander.ax, commander.ay)
	for i in range(20): battle.world.battle_simulation._sim_step(battle.SIM_DT)
	assert(game.save_game(battle.units, battle.world.economy.player_resources(), battle.scene_controller._save_extra()))
	assert(battle.saver.apply_snapshot(game.load_save()))
	commander = battle.world.spatial_index.unit_by_uid(uid)
	assert(int(commander.unit) == 52 and int(commander.officer.index) == 0 and int(commander.officer.heroType) == 35)
	assert(commander.hp == 500 and commander.maxhp == 500 and commander.base_maxhp == 500)
	var fleet: Array = battle.world.command_groups._command_units([commander])
	assert(fleet.size() == 5)
	for i in range(160):
		battle.world.battle_simulation._sim_step(battle.SIM_DT)
		for ship in fleet:
			assert(battle.world.command_groups._nav_layer(ship) == 1)
			assert(battle.nav.is_water(battle.nav.cell_of_px(ship.ax, ship.ay)))
		if fleet.all(func(ship): return ship.state != "move"): break
	assert(Vector2(commander.ax, commander.ay).distance_to(start) > 250)
	assert(fleet.all(func(ship): return Vector2(ship.ax, ship.ay).distance_to(destination) < 160))
	print("PLAYER FLEET PASS L10 / Gan Ning / reform as flagship 52 / four ships / at-sea save and movement")
	battle.free()
