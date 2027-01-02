extends SceneTree
var b: Node2D
var done := false

func _initialize() -> void:
	create_timer(120).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func _encounters(hero: Dictionary, workers: Array, enemy: Dictionary) -> void:
	var scan=b.world.unit_actions.engagement
	var nearest: Callable=b.world.combat._nearest_enemy
	for i in 16:
		for u in workers+[hero]: scan.step(b.state,u,nearest)
	assert(hero.state=="idle" and workers.all(func(u):return u.state=="idle"),"Engineering teams never auto-attack")
	var fighter: Dictionary=workers[0].duplicate(true)
	fighter.unit=32; fighter.group_officer=-1; fighter.vision=8; fighter.attack=20; fighter.atk_range=1
	fighter.ax=hero.ax; fighter.ay=hero.ay
	scan.counter=0
	for i in 10: scan.step(b.state,fighter if i%2 else enemy,nearest)
	assert(scan.counter==10 and fighter.state=="idle" and enemy.state=="idle","Shared counter cannot fire before ten calls")
	for i in 6:
		scan.step(b.state,fighter,nearest)
		if fighter.state=="attack": break
	assert(scan.counter==0 and is_same(fighter.target,enemy),"A scan must run by the sixteenth eligible call")
	assert(enemy.state=="idle","Contact is not instant retaliation")
	scan.counter=15
	b.world.unit_actions._step_unit(enemy,b.SIM_DT)
	assert(enemy.state=="attack" and int(enemy.target.owner)==b.player_owner)
	for state in ["move","gather","deliver","build","repair","rest","board"]:
		b.world.command_groups._cancel_unit_command(fighter); fighter.state=state
		scan.counter=15; scan.step(b.state,fighter,nearest)
		assert(fighter.state==state and fighter.target==null)
		assert(scan.counter==(0 if state in ["move","gather","deliver"] else 15))
	b.world.command_groups._cancel_unit_command(fighter)
	fighter.hold=true; scan.step(b.state,fighter,nearest); assert(fighter.state=="idle")
	fighter.hold=false; fighter.carry=200; scan.step(b.state,fighter,nearest); assert(fighter.state=="idle")
	fighter.carry=0
	# A threshold is drawn even when a busy unit cannot issue a new order.
	var prior_rng:int=b.simulation_rng.state
	for state in ["move","gather","deliver"]:
		fighter.state=state;scan.counter=0
		var sample_rng:int=b.simulation_rng.state
		b.simulation_rng.randi()
		var next_rng:int=b.simulation_rng.state
		b.simulation_rng.state=sample_rng
		scan.step(b.state,fighter,nearest)
		assert(scan.counter==1 and b.simulation_rng.state==next_rng and fighter.state==state)
	fighter.state="attack";fighter.action_started=true
	scan.counter=0;scan.step(b.state,fighter,nearest)
	assert(scan.counter==0)
	fighter.action_started=false;scan.step(b.state,fighter,nearest)
	assert(scan.counter==1)
	var general:=fighter.duplicate(true)
	general.unit=31;general.officer={"index":10};general.team_kind="combat";general.action_started=true
	scan.step(b.state,general,nearest)
	assert(scan.counter==2)
	general.team_kind="worker";scan.step(b.state,general,nearest)
	general.team_kind="combat";general.unit=52;scan.step(b.state,general,nearest)
	assert(scan.counter==2)
	for type in [47,50,51]:
		fighter.unit=type;fighter.state="move";scan.step(b.state,fighter,nearest)
		assert(scan.counter==2)
	fighter.unit=32;fighter.state="idle"
	b.simulation_rng.state=prior_rng
	print("ENCOUNTER CLOCK PASS moving / working / pursuit / land officer / class filters")
	for u in b.units:
		if int(u.owner)!=b.player_owner and int(u.owner)!=0:u.ambush_t=10
	scan.counter=15; scan.step(b.state,fighter,nearest)
	assert(fighter.state=="attack" and int(fighter.target.owner)!=0)
	var before: float=enemy.target.hp
	var target: Dictionary=enemy.target
	for tick in range(200):
		b.world.battle_simulation._sim_step(b.SIM_DT)
		if target.hp<before: break
	assert(target.hp<before,"Encounters must produce actual damage")
	print("ENCOUNTER PASS both armies / shared scan / preserve worker team and explicit commands / no neutral target")

func run() -> void:
	var game := root.get_node("Game"); game.current_map = "chibil1"
	b = load("res://main.tscn").instantiate(); root.add_child(b)
	b.set_process(false); b.cli_mode = true; b.ai = null
	if b.view.event_view.active: b.view.event_view._finish_media()
	if b.view.briefing.is_open: b.view.briefing.close()
	assert(not paused, "Complete the first briefing before simulating the battle")
	var hero: Dictionary = b.world.command_groups.control_group_leader(1)
	var workers: Array = b.units.filter(func(u): return int(u.owner)==int(hero.owner) and int(u.get("group_officer",-1))==int(hero.officer.index))
	var enemy: Dictionary = b.units.filter(func(u): return int(u.owner)!=int(hero.owner) and int(u.owner)!=0 and not bool(u.is_building))[0]
	var origin := Vector2(hero.ax, hero.ay)
	enemy.ax=origin.x+100; enemy.ay=origin.y; enemy.vision=8
	b.world.battle_simulation._place_unit(enemy)
	for u in [hero, enemy]+workers: b.world.command_groups._cancel_unit_command(u)
	b.visibility.update(b.units,b.player_owner)
	_encounters(hero,workers,enemy)
	assert(game.next_level("chibil1").map=="chibil2")
	assert(game.next_level("chibil6", true).map=="chibil7a")
	assert(game.next_level("chibil6").map=="chibil7b")
	assert(game.next_level("chibil7a").map=="chibil8")
	assert(game.next_level("chibil7b").map=="chibil8")
	assert(game.next_level("chibil14", true).map=="chibil15")
	assert(game.next_level("chibil14").map=="chibil16")
	assert(game.next_level("chibic13", true).map=="chibic14")
	assert(game.next_level("chibic13").map=="chibic16")
	assert(game.next_level("chibic14", true).map=="chibic15")
	assert(game.next_level("chibic16").map=="chibic17")
	assert(game.next_level("chibil15").is_empty() and game.next_level("chibic15").is_empty())
	assert(game.next_level("chibil16").is_empty() and game.next_level("chibic17").is_empty())
	assert(game.next_level("unknown").is_empty())
	assert(game.campaign_caption("chibil7a").ends_with("第7A关"))
	assert(game.campaign_caption("chibil7b").ends_with("第7B关"))
	var flow = b.view.completion
	flow.automatic = false
	b.view.show_end(1)
	assert(not b.view.end_label.visible and not flow.panel.visible, "a scripted run must never add a victory banner")
	flow.automatic = true
	b.cli_mode = false
	b.map_id = "chibil16"
	b.view.show_end(1)
	assert(flow.panel.visible and not b.view.end_label.visible and paused, "campaign finale keeps only its navigation panel")
	flow.reset()
	b.map_id = "chibil1"
	b.view.show_end(2)
	assert(flow.defeat.visible and flow.defeat.texture != null and not flow.panel.visible and paused)
	assert(not flow.defeat_delay.is_stopped() and not b.view.end_label.visible)
	flow.reset()
	assert(not flow.defeat.visible and flow.defeat_delay.is_stopped())
	b.view.end_label.hide()
	current_scene = b
	game.pending_load = true
	game.pending_load_slot = 1
	var enemy_officers := 0
	var remnant: Dictionary = {}
	for unit in b.units:
		if int(unit.owner) == b.player_owner or int(unit.owner) == 0: continue
		if not unit.get("officer", {}).is_empty():
			enemy_officers += 1
		elif not bool(unit.is_building) and remnant.is_empty():
			remnant = unit
		unit.alive = false
	assert(enemy_officers > 0 and not remnant.is_empty(), "fixture needs enemy officers and a regular soldier")
	remnant.alive = true
	remnant.die_t = -1.0
	b.world.campaign._check_end()
	assert(b.game_end == 0 and not flow.panel.visible and not b.view.end_label.visible, "an ordinary soldier still prevents transition after all enemy officers are gone")
	remnant.alive = false
	b.world.campaign._check_end()
	assert(b.game_end == 1 and not flow.panel.visible and not b.view.end_label.visible and paused, "normal victory queues a silent transition")
	var tick: int = b.sim_tick
	b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.sim_tick == tick)
	await process_frame;await process_frame;await process_frame
	b=current_scene
	assert(b!=null and b.map_id=="chibil2" and game.current_map=="chibil2")
	var next_intro: CanvasLayer = b.view.event_view
	if FileAccess.file_exists("res://media/videos/LIU2.mp4") and "--no-intro" not in OS.get_cmdline_user_args():
		assert(paused and next_intro.active and next_intro.media_path == "res://media/videos/LIU2.mp4")
		next_intro._finish_media()
		assert(not next_intro.active and b.view.briefing.is_open)
	if b.view.briefing.is_open:
		b.view.briefing.close()
	assert(not paused and not game.pending_load and game.pending_load_slot==0 and b.game_end==0)
	b.set_process(false);b.cli_mode=true
	assert(b.gold==float(b.map_data.scenario.sides[0].resources[0]))
	print("CAMPAIGN ADVANCE PASS 34-chapter ordering / Liu7a7b / terminal campaigns / last enemy blocks victory / finale and defeat panels / direct scene switch / fresh next world")
	await _cao_opening(game)
	await _liu_withdrawal(game)
	await _last_event(game)
	done=true;quit()

func _switch_to(game: Node, map_id: String) -> void:
	assert(game.change_battle(map_id) == OK)
	await process_frame; await process_frame; await process_frame
	b = current_scene
	assert(b.map_id == map_id)
	if b.view.event_view.active: b.view.event_view._finish_media()
	if b.view.briefing.is_open: b.view.briefing.close()
	assert(not paused)
	b.set_process(false)
	b.view.completion.automatic = true
	b.cli_mode = false

func _cao_opening(game: Node) -> void:
	await _switch_to(game, "chibic1")
	var last: Dictionary = {}
	for unit in b.units:
		if int(unit.owner) != 2: continue
		if int(unit.unit) == 26: last = unit
		else: unit.alive = false
	assert(not last.is_empty())
	b.world.campaign._check_end()
	assert(b.game_end == 0, "The enemy standard still counts in C1")
	last.alive = false
	b.world.campaign._check_end()
	assert(b.game_end == 1 and not b.objective_done)
	await process_frame; await process_frame; await process_frame
	b = current_scene
	assert(b.map_id == "chibic2")
	if b.view.event_view.active:
		assert(b.view.event_view.media_path.ends_with("/CAO2.mp4"))
	print("CAO CAMPAIGN ADVANCE PASS C1 last standard / C2 scene")

func _liu_withdrawal(game: Node) -> void:
	await _switch_to(game,"chibil6")
	var liu: Dictionary = b.units.filter(func(u):return u.get("officer",{}).get("index",-1)==39)[0]
	var exit_point: Vector2 = b.nav.anchor_of(96,275)
	liu.ax=exit_point.x; liu.ay=exit_point.y; liu.A=96; liu.B=275
	b.world.battle_simulation._place_unit(liu)
	b.world.campaign._check_end()
	assert(b.game_end==1 and b.objective_done and b.view.completion.advancing)
	assert(not b.view.end_label.visible and not b.view.completion.panel.visible)
	await scene_changed
	b = current_scene
	assert(b.map_id=="chibil7a" and game.current_map=="chibil7a" and b.sim_tick==0)
	if "--no-intro" not in OS.get_cmdline_user_args():
		if b.view.event_view.active:
			assert(b.view.event_view.media_path.ends_with("/LIU7.mp4"))
			b.view.event_view._finish_media()
		assert(b.view.briefing.is_open)
	print("LIU WITHDRAWAL PASS L6 auto advance / no banner / L7A")

func _last_event(game: Node) -> void:
	await _switch_to(game, "chibil14")
	var cao: Dictionary = b.units.filter(func(u): return u.get("officer", {}).get("index", -1) == 59)[0]
	var guan: Dictionary = b.units.filter(func(u): return u.get("officer", {}).get("index", -1) == 35)[0]
	cao.A = guan.A; cao.B = guan.B
	b.world.campaign._check_end()
	assert(b.game_end == 1 and b.objective_done and b.task_events.back().id == 11)
	await process_frame
	if ClassDB.class_exists("VideoStreamFFmpeg") and FileAccess.file_exists("res://media/videos/EVENT11.AVI"):
		assert(current_scene == b and paused and b.view.event_view.active)
		assert(b.view.event_view.media_path.ends_with("/EVENT11.AVI"))
		b.view.event_view._finish_media()
	await process_frame; await process_frame; await process_frame
	b = current_scene
	assert(b.map_id == "chibil15" and game.current_map == "chibil15")
	if b.view.event_view.active:
		assert(b.view.event_view.media_path.ends_with("/LIU16.mp4"))
	print("CAMPAIGN FINAL EVENT PASS L14 contact / event before transition / L15 scene")
