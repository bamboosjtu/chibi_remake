extends SceneTree
var done := false
var battle
func _initialize() -> void:
	create_timer(600).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()
func open_map(id: String) -> void:
	if battle!=null: battle.scene.ready_to_save=false;battle.free()
	root.get_node("Game").current_map=id
	battle=load("res://main.tscn").instantiate();root.add_child(battle)
	battle.set_process(false);battle.cli_mode=true
	for stage in battle.rules.missions.get(str(battle.scenario_mission),{}).get("stages",[]): check_reference(stage.condition)

func check_reference(condition: Dictionary) -> void:
	if condition.get("kind")=="all":
		for child in condition.conditions:check_reference(child)
	if condition.has("rect"):
		var r: Array=condition.rect
		# Tolerance rectangles may extend past an edge (L6 ends at A=105 on
		# a 105-row map). They need a nonempty intersection, not full containment.
		assert(r.size()==4 and r[0]<=r[1] and r[2]<=r[3] and r[0]<battle.map_data.rows and r[1]>=0 and r[2]<battle.map_data.cols and r[3]>=0,"Objective rectangle has no cells on the actual map")
	for field in ["officer","otherOfficer"]:
		if not condition.has(field):continue
		var side: String=str(condition.get("side","player")) if field=="officer" else str(condition.otherSide)
		assert(battle.units.any(func(unit):return int(unit.get("officer",{}).get("index",-1))+1==int(condition[field]) and ((int(unit.owner)==battle.player_owner) if side=="player" else (int(unit.owner)!=battle.player_owner and int(unit.owner)!=0))),"Objective actor/side missing from actual chapter")
func hero(id: int) -> Dictionary:
	return battle.units.filter(func(unit):return int(unit.get("officer",{}).get("index",-1))+1==id)[0]
func move(unit: Dictionary, cell: Vector2i) -> void:
	var point: Vector2=battle.nav.anchor_of(cell.x,cell.y)
	unit.ax=point.x;unit.ay=point.y;unit.A=cell.x;unit.B=cell.y
	battle.world.battle_simulation._place_unit(unit)
func run() -> void:
	root.size=Vector2i(1920,1080)
	var maps:=DirAccess.get_files_at("res://data");var count:=0
	for file in maps:
		if not str(file).begins_with("chibi") or not str(file).ends_with(".json"):continue
		open_map(str(file).trim_suffix(".json"));battle.world.battle_simulation._sim_step(battle.SIM_DT)
		assert(battle.sim_tick==1 and battle.game_end==0,"Initial battle ended: "+str(battle.map_id))
		count+=1;await process_frame
	assert(count==34)
	print("CAMPAIGN FIRST TICK PASS 34 real maps / no initial victory or defeat")
	for id in ["chibic3","chibic7","chibic14","chibil6","chibil8"]:
		open_map(id)
		if id == "chibic14":
			battle.world.combat._kill(hero(60))
			battle.world.campaign._check_end()
			assert(battle.game_end == 0 and battle.world.command_groups._group_recall(2))
			var xu: Dictionary = battle.world.command_groups.control_group_leader(2)
			assert(int(xu.officer.index) == 48)
			move(xu, Vector2i(12,35))
			battle.world.campaign._check_end()
			assert(battle.game_end == 0 and not battle.objective_done, "Xu Huang survives but cannot carry Cao Cao's exit")
		for unit in battle.units:
			if int(unit.owner)==battle.player_owner:unit.alive=false;unit.die_t=0
		battle.world.campaign._check_end();assert(battle.game_end==2,id+" real defeat condition")
	print("CAMPAIGN DEFEAT PASS army wipe / Xu Huang survives Cao Cao / five real maps")
	l6()
	l8()
	l14()
	c14()
	fire_casts()
	ambushes()
	open_map("chibic11");assert(battle.rules.tick()==0)
	assert(battle.world.entity_factory._spawn_unit(49,battle.player_owner,3000,2000,true))
	assert(battle.rules.tick()==0 and battle.task_events.size()==1)
	assert(battle.task_events[0].id == 5 and battle.rules.tick()==0 and battle.task_events.size()==1)
	open_map("chibic13")
	for unit in battle.units:
		if int(unit.owner)==1:unit.alive=false;unit.die_t=0
	battle.world.campaign._check_end()
	assert(battle.game_end==0 and not battle.objective_done,"Sun Quan alone is not the exit condition")
	for unit in battle.units:
		if int(unit.owner)==2:unit.alive=false;unit.die_t=0
	battle.world.campaign._check_end();assert(battle.game_end==1 and battle.objective_done)
	assert(_next() == "chibic14")
	print("CAMPAIGN OBJECTIVES PASS eleven real scripted chapters / positive and negative conditions / once-only stages")
	battle.scene.ready_to_save=false;battle.free();done=true;quit()

func _next() -> String:
	return root.get_node("Game").next_level(battle.map_id, battle.objective_done).get("map", "")

func _soldier(owner: int) -> Dictionary:
	return battle.units.filter(func(u): return u.owner == owner and not u.is_building and u.get("officer", {}).is_empty())[0]

func l6() -> void:
	open_map("chibil6")
	battle.world.combat._kill(hero(40))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and not battle.objective_done, "The other teams can fight on after Liu Bei falls")
	move(hero(36), Vector2i(96,275))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0, "Guan Yu cannot complete Liu Bei's withdrawal")
	for unit in battle.units:
		if unit.owner > 0 and unit.owner != battle.player_owner:
			unit.alive = false
			unit.die_t = 0
	battle.world.campaign._check_end()
	assert(battle.game_end == 1 and not battle.objective_done and _next() == "chibil7b")
	open_map("chibil6")
	move(hero(40), Vector2i(96,275))
	battle.world.campaign._check_end()
	assert(battle.game_end == 1 and battle.objective_done and _next() == "chibil7a")
	open_map("chibil6")
	var before: int = hero(102).status_173
	move(hero(40), Vector2i(56,135))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and battle.task_events[0].id == 3 and hero(102).status_173 == before - 50)
	move(hero(40), Vector2i(96,275))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and battle.task_events.size() == 1, "Entering Xiangyang commits to the city branch")
	for unit in battle.units:
		if unit.owner == 4: unit.alive = false
	battle.world.campaign._check_end()
	assert(battle.game_end == 1 and not battle.objective_done and _next() == "chibil7b")
	print("L6 BRANCH PASS retreat to L7A / Xiangyang event closes retreat / ordinary victory to L7B")

func l8() -> void:
	open_map("chibil8")
	move(hero(34),Vector2i(10,84))
	battle.world.campaign._check_end()
	assert(battle.task_events[0].id == 6 and battle.game_end == 0)
	battle.world.combat._kill(hero(34))
	battle.world.combat._kill(hero(35))
	battle.world.combat._kill(hero(45))
	move(hero(47),Vector2i(100,300))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and not battle.objective_done, "Sun Qian remains playable but cannot deliver Liu Shan")
	assert(battle.world.command_groups._group_recall(3) and battle.selected[0].officer.index == 46)
	open_map("chibil8")
	move(hero(34),Vector2i(100,300))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and not battle.task_latches.get("8/b",false))
	move(hero(34),Vector2i(10,84))
	battle.world.campaign._check_end()
	assert(battle.game_end == 0 and battle.terrain_changes.size() == 4 and battle.task_events[0].id == 6)
	move(hero(35),Vector2i(90,274))
	move(_soldier(3), Vector2i(85,260))
	assert(battle.rules.tick() == 0 and not battle.task_latches.get("8/c",false))
	move(hero(60),Vector2i(85,260))
	move(hero(34),Vector2i(100,300))
	battle.world.campaign._check_end()
	assert(battle.game_end == 1 and battle.task_events.size() == 2 and battle.task_events[1].id == 7)

func c14() -> void:
	open_map("chibic14")
	var exit := Vector2i(12,35)
	move(_soldier(3), exit)
	battle.world.campaign._check_end()
	assert(battle.game_end == 0, "A soldier cannot carry Cao Cao's exit")
	move(hero(36), exit)
	move(hero(60), exit)
	battle.world.campaign._check_end()
	assert(battle.game_end == 1 and battle.task_latches.has("30/rect") and battle.task_events.is_empty())
	assert(_next() == "chibic15")

func fire_casts() -> void:
	for sample in [
		["chibil3", 34, Vector2i(17,261), Vector2i(14,282), 1, 40],
		["chibil4", 38, Vector2i(50,211), Vector2i(46,179), 2, 20],
		["chibil13", 7, Vector2i(58,217), Vector2i(58,192), 8, 20],
	]:
		open_map(sample[0])
		var caster := hero(sample[1])
		var enemy: Dictionary = battle.units.filter(func(u): return u.owner == 3 and not u.get("officer", {}).is_empty())[0]
		var before: int = enemy.status_173
		caster.officer.level = 5
		move(caster, sample[3])
		for index in [2, 3, 3]:
			caster.mou = 100.0
			var target: Vector2 = battle.nav.anchor_of(sample[index].x, sample[index].y)
			assert(battle.world.abilities._cast_jimou(target, 8, caster, battle.world.abilities.jimou_target_at(target, 8)))
			assert(caster.mou == 0.0)
			if index == 2: assert(battle.task_events.is_empty() and enemy.status_173 == before)
			else:
				assert(battle.task_events.size() == 1 and battle.task_events[0].id == sample[4])
				assert(enemy.status_173 == before - sample[5])
	print("FIRE EVENTS PASS L3 / L4 / L13 real casts, rejected terrain, single morale effect")

func ambushes() -> void:
	for sample in [["chibic3", Vector2i(50,60), 55, 1], ["chibic4", Vector2i(63,241), 90, 2], ["chibic13", Vector2i(54,171), 88, 8]]:
		open_map(sample[0])
		var commander := hero(sample[2])
		var soldier := _soldier(3)
		var before: int = commander.status_173
		var ordinary_before: int = soldier.status_173
		var target: Vector2i = sample[1]
		move(soldier, target)
		if sample[0] == "chibic13": battle.sim_tick = 100
		assert(battle.rules.tick() == 0 and battle.task_latches.is_empty())
		move(commander,target)
		battle.sim_tick = 101
		assert(battle.rules.tick() == 0 and battle.task_events.size() == 1 and battle.task_events[0].id == sample[3])
		assert(commander.status_173 == before - 20 and soldier.status_173 == ordinary_before)
		var fire: Array = battle.world.fire_fields.active
		assert(fire.size() == 1 and Vector2i(fire[0].a, fire[0].b) == target)
		assert(battle.task_latches.size() == 1)
		var progress: Dictionary = battle.officer_progress.duplicate()
		assert(not progress.is_empty() and battle.rules.tick() == 0 and battle.officer_progress == progress)
		assert(battle.task_events.size() == 1 and fire.size() == 1)
		if sample[0] == "chibic13":
			assert(hero(34).event_experience == 100 and hero(7).event_experience == 0)
			var remnant:=_soldier(2)
			for u in battle.units:
				if int(u.owner)==2 and (u.is_building or not u.officer.is_empty()): u.alive=false;u.die_t=0
			battle.world.campaign._check_end()
			assert(remnant.alive and battle.objective_done and _next()=="chibic14")
			assert(battle.task_events.size()==1,"The scripted exit does not replay the ambush")
	print("AMBUSH EVENTS PASS C3 / C4 / C13 officer-only triggers, one fire field, one event, correct army")

func l14() -> void:
	open_map("chibil14");var cao:=hero(60)
	assert(int(cao.owner)==3 and battle.player_owner==2)
	battle.ai._assault[3]=71;battle.ai._assault_maybe(3)
	assert(battle.units.any(func(u):return int(u.owner)==3 and u.state=="attack"),"Actual L14 bypasses development waiting")
	var initial_morale: int=hero(34).status_173
	for id in [34,35,36]:
		var other:=hero(id);assert(int(other.owner)==2)
		move(cao,Vector2i(int(other.A),int(other.B)));battle.world.campaign._check_end()
		assert(battle.task_events.size()==id-33)
	assert(battle.game_end==1 and hero(34).status_173==initial_morale+40 and _next()=="chibil15")
	battle.world.campaign._check_end();assert(battle.task_events.size()==3)
	open_map("chibil14");move(hero(36),Vector2i(70,200))
	move(hero(60),Vector2i(12,35));battle.world.campaign._check_end()
	assert(battle.game_end==1 and battle.task_latches.get("14/rect",false) and _next()=="chibil15")
	assert(battle.rules.tick()==1,"The original escape advances the historical branch")
	open_map("chibil14")
	for unit in battle.units:
		if unit.owner == 3: unit.alive = false
	battle.world.campaign._check_end()
	assert(battle.game_end==1 and not battle.objective_done and _next()=="chibil16")
	print("L14 REAL CHAPTER PASS enemy Cao / player interceptors / three events and morale / escape to L15 / normal victory to L16 / AI bypass")
