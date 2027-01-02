extends "test_contact_and_occupancy.gd"
## CB 424C70 and 45D6BC. Freeze pursuit to distinguish an immediate strike
## from a later hit after walking. The assertions exercise the real clock.
const Kernel = preload("res://simulation/native/math_kernel.gd")

func run() -> void:
	root.get_node("Game").current_map = "chibil1"
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	scene.set_process(false)
	template = scene.units.filter(func(u): return int(u.unit)==32)[0].duplicate(true)
	metadata = scene.map_data.units.duplicate(true)
	scene.scene.ready_to_save = false
	scene.free()
	var previous: bool = Kernel.force_script
	for scripted in [true,false]:
		if not scripted and (previous or Kernel.get_kernel(true)==null): continue
		Kernel.force_script = scripted
		check_rings()
		check_release_clock()
		check_footprints()
		check_turn_and_interrupt()
		check_approach()
		check_interception()
		check_fire_routes()
		check_walled_approach()
		check_gate_line()
	Kernel.force_script = previous
	sim.free()
	done = true
	quit()

func check_interception() -> void:
	for kind in [18,19]:
		blank()
		var tower := make(1,2,kind,Vector2i(17,18))
		tower.is_building = true
		tower.atk_range = 6
		var enemy := make(2,3,32,Vector2i(13,18))
		install([tower,enemy])
		sim.world.unit_actions._step_unit(tower,sim.SIM_DT)
		assert(is_same(tower.target,enemy) and tower.path.is_empty())
	for kind in [27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52]:
		blank()
		var guard := make(12,2,kind,Vector2i(17,18))
		var approaching := make(24,3,32,Vector2i(14,18))
		guard.attack = metadata[str(kind)].attack
		guard.attack_b = metadata[str(kind)].attackB
		guard.atk_range = metadata[str(kind)].range
		guard.state = "move"
		install([guard,approaching])
		sim.world.ai_orders.intercept_contacts(2,{-1:1})
		assert(guard.state == "move","preserve retreat")
		sim.world.ai_orders.intercept_contacts(2,{})
		if kind in [27,28,30,47,50,51]:
			assert(guard.state == "move")
		else:
			assert(is_same(guard.target,approaching),str(kind))
		approaching.state = "move"
		sim.world.ai_orders.intercept_contacts(3,{})
		assert(approaching.state == "move")
		approaching.state = "idle"
		sim.world.ai_orders.intercept_contacts(3,{})
		if kind not in [27,28,50,51]: assert(is_same(approaching.target,guard))
	print("LOCAL CONTACT PASS all mobile types / noncombatants / retreat / player orders")
	for kind in [36,37,40]:
		blank()
		var horse := make(12,2,kind,Vector2i(17,18))
		var hero := make(2,3,35,Vector2i(13,18))
		var distant := make(3,3,32,Vector2i(33,18))
		install([horse,hero,distant])
		horse.state = "attack"
		horse.target = distant
		horse.hold = true
		sim.world.ai_orders.intercept_contacts(2,{})
		assert(is_same(horse.target,distant))
		horse.hold = false
		sim.world.ai_orders.intercept_contacts(2,{})
		assert(is_same(horse.target,hero))
		# A pre-existing long segment used to pass straight through the enemy.
		hero.state = "move"
		hero.path = [sim.nav.anchor_of(24,18)]
		for tick in 180:
			sim.world.unit_actions._step_unit(horse,sim.SIM_DT)
			sim.world.movement.step_action(hero,sim.SIM_DT)
			var foot: Vector2i = sim.world.spatial_index._unit_cell(hero)
			assert(foot not in sim.world.interaction_paths._footprint_cells(horse))
			if hero.hp < 1000: break
		assert(hero.hp < 1000,"Cavalry must close and strike")
	print("CAVALRY CONTACT PASS local interception / hold / moving general / no shared cells")

func check_fire_routes() -> void:
	blank()
	var u := make(1,3,32,Vector2i(12,18))
	install([u])
	var end: Vector2 = sim.nav.anchor_of(18,18)
	u.state = "move"
	u.path = [end]
	var fire: RefCounted = sim.fire_fields
	assert(fire.ignite(sim.nav.anchor_of(15,18)))
	for tick in 170:
		sim.world.movement.step_action(u,sim.SIM_DT)
		assert(not fire.exposed(u),"March must detour around new fire")
		if u.state == "idle": break
	assert(Vector2(u.ax,u.ay).is_equal_approx(end))
	assert(fire.ignite(end))
	for tick in 5: fire.step()
	assert(u.hp == 990 and u.state == "move" and not u.path.is_empty())
	for tick in 18:
		sim.world.unit_actions._step_unit(u,sim.SIM_DT)
		fire.step()
	assert(not fire.exposed(u) and Vector2(u.ax,u.ay).distance_to(end) > 10)
	var hp := float(u.hp)
	for tick in 8: fire.step()
	assert(u.hp == hp and u.hp < 1000)
	print("FIRE ROUTE PASS mid-march ignition / detour / friendly damage / escape")

func check_release_clock() -> void:
	for returns in [false,true]:
		blank()
		var units := pair(Vector2i(16,16),Vector2i(17,16))
		var actor: Dictionary=units[0]
		var victim: Dictionary=units[1]
		actor.rate=100
		for tick in 10:sim.world.unit_actions._step_unit(actor,sim.SIM_DT)
		assert(actor.action_wait==10 and actor.action_phase==0 and victim.hp==1000.0)
		var away: Vector2=sim.nav.anchor_of(18,16)
		victim.ax=away.x;victim.A=18;sim.world.battle_simulation._place_unit(victim)
		sim.world.unit_actions._step_unit(actor,sim.SIM_DT)
		assert(actor.action_kind=="attack_lost" and actor.action_phase==1 and actor.action_wait==10)
		assert(actor.path.is_empty() and not actor.moved and victim.hp==1000.0)
		if returns:
			victim.ax=sim.nav.anchor_of(17,16).x;victim.A=17;sim.world.battle_simulation._place_unit(victim)
		sim.world.unit_actions._step_unit(actor,sim.SIM_DT)
		assert(is_same(actor.target,victim) and (victim.hp<1000.0)==returns)
		if not returns:
			assert(not actor.action_started and actor.action_kind=="" and actor.moved)
	print("ATTACK RELEASE PASS enter on tick 11 / tick 12 recheck / miss resumes pursuit")

func check_gate_line() -> void:
	var game: Node = root.get_node("Game")
	game.current_map = "chibil2"
	var b: Node2D = load("res://main.tscn").instantiate()
	root.add_child(b)
	b.set_process(false); b.cli_mode = true
	var gate: Dictionary = b.units.filter(func(u): return u.unit==16 and u.A==62)[0]
	var attackers := []
	for y in [82,84,86,88]:
		for x in range(56,62):
			var at: Vector2 = b.nav.anchor_of(x,y)
			assert(b.world.entity_factory._spawn_unit(32,2,at.x,at.y,true))
			attackers.append(b.units.back())
	var inside: Vector2 = b.nav.anchor_of(63,69)
	assert(b.world.entity_factory._spawn_unit(32,3,inside.x,inside.y,true))
	var enemy: Dictionary = b.units.back()
	var initial: float = enemy.hp
	# The approach through this gate does not authorize opening it.
	for target in [gate,enemy]:
		assert(b.world.world_orders._attack_units(attackers,target,2)==24)
		var claims := {}
		for u in attackers:
			b.world.unit_actions._step_unit(u,b.SIM_DT)
			assert(not u.path.is_empty())
			assert(not claims.has(u.path.back()),"duplicate assault destination")
			claims[u.path.back()] = true
		assert(claims.size()==24 and not gate.gate_open)
	for tick in 360:
		for u in attackers: b.world.unit_actions._step_unit(u,b.SIM_DT)
	var front := attackers.filter(func(u): return u.action_kind=="attack")
	assert(front.size()==3 and gate.hp<gate.maxhp and enemy.hp==initial and not gate.gate_open)
	for u in front:
		assert(u.attack_gate_uid==gate.uid and is_same(u.target,enemy))
		assert(b.world.combat._attack_in_reach(u,gate,1))
	var snapshot: Dictionary = game.snapshot(b.units,b.world.economy.player_resources(),b.saver.save_extra())
	assert(game.is_valid_save(snapshot))
	var corrupt := snapshot.duplicate(true)
	var record: Dictionary = corrupt.units.filter(func(r):return r.uid==front.front().uid)[0]
	record.simulation.attack_gate_uid=enemy.uid
	assert(not b.saver.apply_snapshot(corrupt))
	var ids := attackers.map(func(u):return int(u.uid))
	assert(b.saver.apply_snapshot(snapshot))
	gate=b.world.spatial_index.unit_by_uid(gate.uid)
	enemy=b.world.spatial_index.unit_by_uid(enemy.uid)
	attackers=ids.map(func(id):return b.world.spatial_index.unit_by_uid(id))
	var rear := []
	for u in attackers:
		if u.action_kind=="attack":
			assert(u.attack_gate_uid==gate.uid and is_same(u.target,enemy))
			b.world.combat._kill(u,gate)
		else: rear.append(u)
	var hp: float = gate.hp
	for tick in 90:
		for u in rear: b.world.unit_actions._step_unit(u,b.SIM_DT)
	assert(gate.hp<hp and enemy.hp==initial)
	assert(rear.filter(func(u):return u.action_kind=="attack").size()==3)
	b.nav.set_gate_open(gate,true)
	hp=gate.hp
	for tick in 90:
		for u in rear: b.world.unit_actions._step_unit(u,b.SIM_DT)
		if enemy.hp<initial:break
	assert(gate.hp==hp and enemy.hp<initial)
	assert(rear.all(func(u):return not u.has("attack_gate_uid")))
	print("GATE ASSAULT PASS 24 claims / queued replacements / gate detour and save / resume original pursuit")
	b.scene.ready_to_save=false
	b.free()

func pair(source: Vector2i, destination: Vector2i, attacker := 32, target := 32) -> Array:
	var a := make(1,3,attacker,source)
	var b := make(2,2,target,destination)
	b.is_building = target < 27
	a.clips = {"walk":[[0,1,2,3]]}
	install([a,b])
	a.state = "attack"
	a.target = b
	return [a,b]

func stationary(units: Array, should_hit: bool, label: String) -> void:
	var a: Dictionary = units[0]
	var b: Dictionary = units[1]
	var start := Vector2(a.ax,a.ay)
	a.repath = 10000.0
	for tick in 4:
		sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(Vector2(a.ax,a.ay)==start)
	assert((b.hp < 1000.0) == should_hit, label+" hit="+str(b.hp < 1000.0))

func check_rings() -> void:
	blank()
	# Independent first-ring offsets from the two SENSER tables.
	for parity in 2:
		var origin := Vector2i(16,16+parity)
		var left := parity-1
		var right := parity
		for dx in range(-2,3):
			for dy in range(-4,5):
				if dx==0 and dy==0: continue
				var adjacent := (absi(dx)==1 and dy==0) or (dx==0 and absi(dy)==2) or (dx in [left,right] and absi(dy)==1)
				var target := origin + Vector2i(dx,dy)
				stationary(pair(origin,target),adjacent,"ring "+str([origin,target]))
	for example in [[2,10,1,10,false],[1,10,2,10,false],[2,10,3,10,true],[38,10,39,10,false],[10,4,10,3,false],[10,36,10,37,false]]:
		stationary(pair(Vector2i(example[0],example[1]),Vector2i(example[2],example[3])),example[4],"boundary "+str(example))
	# A moving target leaves the first ring between windup and strike.
	var units := pair(Vector2i(16,16),Vector2i(17,16))
	var a: Dictionary = units[0]
	var b: Dictionary = units[1]
	a.repath = 1000.0
	for tick in 2: sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(b.hp == 1000.0)
	var away: Vector2 = sim.nav.anchor_of(18,16)
	b.ax=away.x; b.ay=away.y; b.A=18; b.B=16
	sim.world.battle_simulation._place_unit(b)
	sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(b.hp==1000.0 and a.state=="attack")
	print("ATTACK RINGS PASS even / odd / strict bounds / strike recheck")

func check_footprints() -> void:
	blank()
	var origin := Vector2i(16,16)
	for example in [[32,32,0,4,false],[32,24,0,4,true],[32,0,0,6,true],[32,0,0,7,false],
			[32,32,2,2,false],[32,0,2,2,true],[41,32,0,-4,true],[43,32,0,-5,false],[41,0,0,-4,true]]:
		var units := pair(origin, origin+Vector2i(example[2],example[3]), example[0],example[1])
		stationary(units,example[4],"footprint "+str(example))
	for example in [[0,12,32,true],[0,13,32,false],[6,0,32,true],[7,0,32,false],[3,6,32,true],[3,7,32,false],[0,16,0,true]]:
		var units := pair(origin,origin+Vector2i(example[0],example[1]),45,example[2])
		units[0].atk_range=6
		units[0].repath=1000.0
		for tick in 4: sim.world.combat.step_attack(units[0],sim.SIM_DT,false)
		assert((not sim.projectiles.active.is_empty())==example[3],"ranged "+str(example))
		sim.projectiles.active.clear()
	print("ATTACK FOOTPRINT PASS both bodies / buildings / ranged rings")

func check_turn_and_interrupt() -> void:
	blank()
	var units := pair(Vector2i(12,16),Vector2i(13,16))
	var a: Dictionary = units[0]
	var b: Dictionary = units[1]
	# The target changes sides immediately before the strike. An old facing
	# must not veto a valid new first-ring contact or defer it another period.
	for tick in 2: sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(a.dir==0 and b.hp==1000.0)
	var west: Vector2 = sim.nav.anchor_of(11,16)
	b.ax=west.x; b.ay=west.y; b.A=11; b.B=16
	sim.world.battle_simulation._place_unit(b)
	sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(a.dir==4 and b.hp<1000.0)
	# Stopping during approach cancels both the finishing step and any strike.
	var position := Vector2(a.ax,a.ay)
	a.ax -= 12
	a.path=[position]; a.pi=0
	sim.world.battle_simulation._place_unit(a)
	sim.world.combat.step_attack(a,sim.SIM_DT,false)
	assert(not a.path.is_empty() and not a.action_started)
	assert(sim.world.command_groups.stop_selected([a]))
	var stopped := Vector2(a.ax,a.ay)
	var hp: float = b.hp
	for tick in 8: sim.world.unit_actions._step_unit(a,sim.SIM_DT)
	assert(a.path.is_empty() and a.target==null and Vector2(a.ax,a.ay)==stopped and b.hp==hp)

func check_approach() -> void:
	blank()
	var moving := pair(Vector2i(12,16),Vector2i(13,16))
	var walker: Dictionary = moving[0]
	var center: Vector2 = sim.nav.anchor_of(12,16)
	walker.ax = center.x - 12.0
	walker.path = [center]
	walker.pi = 0
	walker.repath = 1.0
	sim.world.battle_simulation._place_unit(walker)
	for tick in 30:
		var before := Vector2(walker.ax,walker.ay)
		sim.world.unit_actions._step_unit(walker,sim.SIM_DT)
		var point := Vector2(walker.ax,walker.ay)
		assert(point.distance_to(before) <= sim.SPEED*sim.SIM_DT+0.01)
		if moving[1].hp < 1000.0:
			assert(point.is_equal_approx(center),"Pursuit cannot end and hit partway into a cell")
			break
	assert(moving[1].hp < 1000.0)
	# An ally already occupies the first contact. Walk through that cell to
	# the next legal waypoint without hitting while overlapping the ally.
	blank()
	moving = pair(Vector2i(12,16),Vector2i(13,16))
	walker = moving[0]
	var ally := make(3,3,32,Vector2i(12,16))
	install([walker,moving[1],ally])
	var landing: Vector2 = sim.nav.anchor_of(12,15)
	walker.path=[landing]; walker.pi=0
	for tick in 40:
		sim.world.combat.step_attack(walker,sim.SIM_DT,false)
		if moving[1].hp<1000.0: break
	assert(Vector2(walker.ax,walker.ay).is_equal_approx(landing) and moving[1].hp<1000.0)
	for example in [[32,32],[41,32],[41,0],[43,24]]:
		blank()
		var units := pair(Vector2i(10,10),Vector2i(20,18),example[0],example[1])
		var a: Dictionary = units[0]
		var b: Dictionary = units[1]
		if b.is_building: sim.nav.rebuild_buildings(sim.units)
		for tick in 480:
			sim.world.combat.step_attack(a,sim.SIM_DT,false)
			if b.hp<1000.0: break
		assert(b.hp<1000.0,"approach "+str(example))
		var anchor: Vector2i = sim.world.spatial_index._unit_cell(a)
		assert(Vector2(a.ax,a.ay).is_equal_approx(sim.nav.anchor_of(anchor.x,anchor.y)))
		for cell in sim.world.interaction_paths._footprint_cells(a):
			assert(cell not in sim.world.interaction_paths._footprint_cells(b),"attacker must not occupy target")
	print("ATTACK APPROACH PASS single / four-cell / mobile / building")

func check_walled_approach() -> void:
	blank()
	var units := pair(Vector2i(11,16),Vector2i(14,16))
	var fighter: Dictionary = units[0]
	var victim: Dictionary = units[1]
	for row in 40: sim.nav.block(Vector2i(13,row))
	for tick in 60:
		sim.world.unit_actions._step_unit(fighter,sim.SIM_DT)
		assert(not fighter.action_started and fighter.action_kind=="" and victim.hp==1000.0)
		assert(fighter.state=="attack" and is_same(fighter.target,victim))
	# The closest edge is blocked. Even after an opening appears, two allied
	# bodies reserve the approach on this side. Walk around to a free contact.
	for row in range(23,28): sim.nav.unblock(Vector2i(13,row))
	var reserved := [Vector2i(14,18),Vector2i(14,17)]
	install([fighter,victim,make(3,3,32,reserved[0]),make(4,3,32,reserved[1])])
	var detoured := false
	for tick in 500:
		sim.world.unit_actions._step_unit(fighter,sim.SIM_DT)
		var cell: Vector2i = sim.nav.cell_of_px(fighter.ax,fighter.ay)
		if cell.x==13:
			assert(cell.y>=23 and cell.y<28)
			detoured=true
		if victim.hp<1000.0:
			assert(detoured and cell not in reserved)
			assert(sim.world.combat._attack_in_reach(fighter,victim,1))
			assert(Vector2(fighter.ax,fighter.ay).is_equal_approx(sim.nav.anchor_of(cell.x,cell.y)))
			break
	assert(victim.hp<1000.0,"melee must find a reachable attack position after a breach")
	print("ATTACK DETOUR PASS no strike through walls / free flank reached / no new order")
