extends SceneTree
const Targets = preload("res://simulation/ai/ai_targets.gd")
const Rules = preload("res://simulation/ai/ai_decisions.gd")
var battle: Node2D
var game: Node

func _initialize() -> void:
	run.call_deferred()

func open_level(id: String) -> void:
	if battle != null:
		battle.scene.ready_to_save = false
		battle.free()
	game.current_map = id
	battle = load("res://main.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)

func run() -> void:
	game = root.get_node("Game")
	assert(not Rules.field_slot_active(2,1,0,20000,0))
	assert(not Rules.field_slot_active(0,1,0,20000,1))
	assert(not Rules.field_slot_active(0,1,0,9999,17))
	assert(Rules.field_slot_active(0,1,0,10000,17))
	assert(not Rules.field_slot_active(0,2,0,5000,21))
	assert(Rules.field_slot_active(0,2,1,5000,21))
	open_level("chibic5")
	for tick in 1106: battle.world.battle_simulation._sim_step(battle.SIM_DT)
	var zhao := Targets.officer(battle.units,2,34)
	assert(not zhao.is_empty() and zhao.state == "idle")
	assert(battle.gold == 5000 and battle.player_tech.level == 0)
	battle.world.battle_simulation._sim_step(battle.SIM_DT)
	assert(zhao.state == "attack" and zhao.target.unit == 1 and zhao.target.owner == 3)
	var cavalry: Array = battle.units.filter(func(u):return int(u.unit)==37 and int(u.group_officer)==33)
	assert(cavalry.size() == 10 and cavalry.all(func(u):return u.state == "attack" and u.path.size() > 0))
	print("FIELD ATTACK PASS C5 Zhao Yun / all ten mounted routes / assault independent of player gold")
	open_level("chibil14")
	var cao := Targets.officer(battle.units,3,60)
	var target := Targets.wulin_target(battle.units,2,battle.map_data.rows)
	assert(int(target.officer.index) == 34, "Zhang Fei is the first eligible commander in placement order")
	for tick in 41: battle.world.battle_simulation._sim_step(battle.SIM_DT)
	assert(cao.state == "move" and not cao.path.is_empty())
	var cell: Vector2i = battle.nav.cell_of_px(cao.path.back().x,cao.path.back().y)
	var intended := Vector2i(20,43)
	assert(battle.nav.is_solid(intended), "The exit marker lies on an obstacle in this MED")
	assert(cell == battle.nav.near_walkable(intended) and cell == Vector2i(19,43), str(cell))
	var escort := Targets.officer(battle.units,3,49)
	assert(escort.state == "attack" and is_same(escort.target,target))
	open_level("chibic14")
	cao = Targets.officer(battle.units,3,60)
	for tick in 41: battle.world.battle_simulation._sim_step(battle.SIM_DT)
	var liu := Targets.officer(battle.units,2,41)
	assert(liu.state == "attack" and is_same(liu.target,cao))
	zhao = Targets.officer(battle.units,2,34)
	assert(zhao.state == "attack" and int(zhao.target.owner) == 3)
	print("WULIN ORDERS PASS Cao Cao exit and escorts / player pursuit / officer IDs")
	open_level("chibil8")
	var rescue := Targets.officer(battle.units,2,34)
	var point: Vector2 = battle.nav.anchor_of(11,84)
	rescue.ax=point.x; rescue.ay=point.y; rescue.A=11; rescue.B=84
	battle.world.battle_simulation._place_unit(rescue)
	battle.sim_tick = 87
	assert(battle.rules.tick() == 0 and battle.task_events[0].id == 6)
	battle.sim_tick = 12*41
	assert(not battle.world.ai_orders._pursuit_ready())
	var save: Dictionary = game.snapshot(battle.units,battle.world.economy.player_resources(),battle.saver.save_extra())
	assert(battle.saver.apply_snapshot(save),battle.saver.last_load_error)
	assert(not battle.world.ai_orders._pursuit_ready())
	battle.sim_tick = 13*41
	assert(battle.world.ai_orders._pursuit_ready())
	battle.world.ai_orders.scripted_march(3)
	var pursuer := Targets.officer(battle.units,3,60)
	assert(pursuer.state == "attack" and int(pursuer.target.officer.index) == 33)
	print("RESCUE ORDERS PASS ten decision intervals / save boundary / Zhao Yun targeted")
	battle.scene.ready_to_save=false
	battle.free()
	quit()
