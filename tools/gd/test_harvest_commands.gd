extends "test_first_battle_orders.gd"
## Explicit commands, resource changes and the delivery/save boundary.

func run() -> void:
	game = root.get_node("Game")
	open_map("chibil1")
	advance(1101)
	check_empty_house()
	check_team_scope()
	b.scene.ready_to_save = false
	b.free()
	print("HARVEST COMMANDS PASS context / explicit attack / empty and unreachable targets / team scope")
	open_map("chibic1")
	advance()
	check_house_change()
	b.scene.ready_to_save = false
	b.free()
	print("HARVEST SAVES PASS source identity / changed house / rejected wait / long retry")
	quit()

func apply_pending(expected: String) -> void:
	var seen := []
	b.player_commands.command_finished.connect(func(command,result): seen.append([command.kind,result]), CONNECT_ONE_SHOT)
	b.player_commands.apply_tick(b.sim_tick + 1)
	assert(seen == [["gather",expected]])

func check_empty_house() -> void:
	var initial := snapshot()
	var point := Vector2(1034,1981)
	var leader := captain()
	b.actions.select_at(Vector2(leader.ax, leader.ay - leader.h * 0.5), false)
	assert(b.selected.size() == 5 and b.selected[0].uid == leader.uid)
	assert(b.selected.slice(1).all(func(u): return u.unit == 30 and u.group_officer == leader.officer.index))
	# A logical leader-only selection (e.g. after team formation) must use
	# the same right-click policy even without the visual selection expansion.
	b.selected = [leader]
	issue_point(point, "move")
	advance(1200)
	var empty := house(1034,2024)
	assert(empty.alive and empty.hp == 800 and b.gold == 2000 and int(leader.officer.get("exp",0)) == 0)
	assert(b.saver.apply_snapshot(initial))
	assert(b.actions.focus_group(1, false))
	empty = house(1034,2024)
	var member: Dictionary = b.selected.filter(func(u): return u.unit == 30)[0]
	b.actions.select_at(Vector2(member.ax, member.ay - member.h * 0.5), false)
	assert(b.selected.size() == 1 and b.selected[0].uid == member.uid)
	issue_point(point, "move")
	advance()
	assert(b.actions.focus_group(1, false))
	assert(b.player_commands.submit("gather", b.selected, point, empty.uid) == 5)
	apply_pending("rejected")
	assert(not b.player_commands.apply_autonomous("gather", b.player_owner, member.uid, empty.uid))
	assert(empty.alive and empty.hp == 800 and member.state == "move")
	b.actions.begin_target("attack")
	issue_point(point, "attack", false)
	advance(1200)
	assert(not empty.alive and int(captain().officer.exp) == 40 and b.gold == 2000)
	assert(b.saver.apply_snapshot(initial))

func check_team_scope() -> void:
	assert(b.actions.focus_group(1, false))
	var workers: Array = b.selected.filter(func(u): return u.unit == 30)
	var leader := captain()
	var old := house(902,2068)
	var next := house(902,1958)
	assert(b.world.harvest_orders._order_gather(old) == 4)
	# Split the workers into two groups so a partially accepted command must
	# interrupt one selected leader while leaving the other team untouched.
	var other := leader.duplicate(true)
	other.uid = 100000
	other.officer.index = 110
	other.gather_obj = old
	workers[3].group_officer = other.officer.index
	# Reserve the entire edge except one work cell to force partial allocation.
	var edge: Array = b.world.interaction_paths._edge_neighbors(next,-1,true,b.player_owner)
	var choice: Dictionary = b.world.harvest_orders._harvest_interaction_choice(workers[0],next)
	var end: Vector2 = choice.path.back()
	var free: Vector2i = b.nav.cell_of_px(end.x,end.y)
	assert(edge.has(free))
	b.nav.occupy(edge,1)
	assert(b.player_commands.submit("gather", b.selected, Vector2.ZERO, next.uid) == 5)
	apply_pending("rejected")
	assert(leader.state == "gather" and is_same(leader.gather_obj,old))
	assert(workers.all(func(w):return is_same(w.gather_obj,old)))
	b.nav.occupy([free],-1)
	assert(b.world.harvest_orders._order_gather(next,[leader,other]) == 1)
	assert(is_same(workers[0].gather_obj,next) and leader.state == "idle" and leader.gather_obj == null)
	assert(workers.slice(1).all(func(w):return is_same(w.gather_obj,old)))
	assert(is_same(other.gather_obj,old) and other.state == "gather")
	edge.erase(free)
	b.nav.occupy(edge,-1)
	workers[3].group_officer = leader.officer.index
	# A member-only order cannot cancel the commander's trip.
	assert(b.world.harvest_orders._order_gather(old) == 4)
	assert(b.world.harvest_orders._order_gather(next,[workers[0]]) == 1)
	assert(is_same(leader.gather_obj,old))
	assert(b.player_commands.submit("gather",b.selected,Vector2.ZERO,next.uid) == 5)
	next.die_t = 0.0
	apply_pending("stale_target")
	assert(is_same(leader.gather_obj,old))
	next.die_t = -1.0
	# A combat leader can still attack neutral structures. A mixed selection
	# containing a worker must not implicitly turn a move into a raid.
	for w in workers: w.group_officer = -1
	leader.team_kind = "combat"
	b.selected = [leader, workers[0]]
	assert(b.world.world_orders._context_mode(Vector2(1034,1981)) == 2)
	b.selected = [leader]
	issue_point(Vector2(1034,1981), "attack")
	advance()
	assert(is_same(leader.target,house(1034,2024)))

func check_house_change() -> void:
	var opening := snapshot()
	var first := house(1056,539)
	var second := house(990,506)
	gather(first)
	var uid := -1
	for tick in 600:
		advance()
		for member in b.selected:
			if member.unit == 30 and member.state == "deliver" and member.carry == 200:
				uid = member.uid
				break
		if uid >= 0: break
	assert(uid >= 0)
	var loaded := snapshot()
	var worker: Dictionary = b.world.spatial_index.unit_by_uid(uid)
	gather(second)
	advance()
	assert(worker.carry == 200 and worker.cargo_house_uid == first.uid and worker.gather_obj.uid == second.uid)
	var redirected := snapshot()
	for trial in 2:
		if trial == 1: assert(b.saver.apply_snapshot(redirected))
		worker = b.world.spatial_index.unit_by_uid(uid)
		for tick in 600:
			if worker.carry == 0: break
			advance()
		assert(worker.carry == 0 and worker.state == "gather" and worker.delivery_ticks == 96)
		assert(b.gold == 3200 and house(990,506).stock == 1000)
		var depot := Vector2(worker.ax,worker.ay)
		advance(95)
		assert(worker.delivery_ticks == 1 and worker.gather_obj.uid == second.uid)
		assert(Vector2(worker.ax,worker.ay) == depot and worker.gather_ticks == 0)
		advance()
		assert(worker.delivery_ticks == 0 and not worker.has("cargo_house_uid"))
		for tick in 500:
			if house(990,506).stock < 1000: break
			advance()
		assert(house(990,506).stock < 1000)
	check_delivery_retry(loaded,uid)
	assert(b.saver.apply_snapshot(loaded))
	var worker_record: Dictionary = loaded.units.filter(func(u):return u.uid == uid)[0]
	assert(int(worker_record.simulation.cargo_house_uid) == first.uid)
	for origin in [null, -1, uid, loaded.nextUid]:
		var edited := loaded.duplicate(true)
		var s: Dictionary = edited.units.filter(func(u):return u.uid == uid)[0].simulation
		if origin == null: s.erase("cargo_house_uid")
		else: s.cargo_house_uid = origin
		sign_snapshot(edited)
		check_rejected(edited)
	# Start the same-house test without outstanding loads from the first
	# house. The first 96-tick wait after redirection belongs to the old load.
	assert(b.saver.apply_snapshot(opening))
	check_wait_bounds()

func check_same_load(loaded: Dictionary, uid: int) -> void:
	for command in ["repeat","detour","stop"]:
		assert(b.saver.apply_snapshot(loaded))
		assert(b.actions.focus_group(1,false))
		if command == "detour":
			gather(house(1056,539))
			advance()
		elif command == "stop":
			assert(b.player_commands.submit("stop", b.selected) == 5)
			advance()
		gather(house(990,506))
		advance()
		var worker: Dictionary = b.world.spatial_index.unit_by_uid(uid)
		assert(worker.carry == 200 and worker.cargo_house_uid == worker.gather_obj.uid)
		for tick in 600:
			if worker.carry == 0: break
			advance()
		assert(not worker.has("cargo_house_uid") and worker.delivery_ticks == 96)

func check_delivery_retry(loaded: Dictionary, uid: int) -> void:
	assert(b.saver.apply_snapshot(loaded))
	var worker: Dictionary = b.world.spatial_index.unit_by_uid(uid)
	for depot in b.world.harvest_orders._deposits_for(worker,"gold"): depot.die_t = 0.0
	b.world.unit_actions._step_unit_inner(worker,b.SIM_DT)
	assert(worker.state == "idle" and worker.carry == 200 and worker.delivery_ticks == 0)
	# A worker carrying grain may receive a new order to visit a house. Keep
	# the warehouse full long enough to exceed any legal gather countdown.
	assert(b.saver.apply_snapshot(loaded))
	worker = b.world.spatial_index.unit_by_uid(uid)
	worker.carry_kind = "food"
	worker.erase("cargo_house_uid")
	var capacity: float = b.world.harvest_orders._food_capacity(b.player_owner)
	b.food = capacity
	for tick in 1500:
		b.world.unit_actions._step_unit_inner(worker,b.SIM_DT)
		if worker.delivery_ticks == 100: break
	assert(worker.state == "deliver" and worker.delivery_ticks == 100 and worker.carry == 200)
	var retry := snapshot()
	assert(game.can_rotate_save(retry) and b.saver.apply_snapshot(retry))
	worker = b.world.spatial_index.unit_by_uid(uid)
	assert(worker.delivery_ticks == 100 and worker.gather_obj.unit in [24,25])
	b.food -= 201
	for tick in 120:
		b.world.unit_actions._step_unit_inner(worker,b.SIM_DT)
		if worker.carry == 0: break
	# A successful deposit starts a fresh wait for the next house, regardless
	# of the unloaded resource or how many polls failed at the warehouse.
	assert(b.food == capacity-1 and worker.state == "gather" and worker.delivery_ticks == 96)
	for tick in 96: b.world.unit_actions._step_unit_inner(worker,b.SIM_DT)
	assert(worker.delivery_ticks == 0 and worker.carry == 0 and b.food == capacity-1)

func sign_snapshot(data: Dictionary) -> void:
	data.erase("checksum")
	data.checksum = game.save_checksum(data)
	assert(game.verify_save_checksum(data))

func check_rejected(edited: Dictionary) -> void:
	var before: String = game.save_checksum(b.saver.continuation_snapshot(game))
	var world_id: int = b.world.get_instance_id()
	assert(b.player_commands.submit("stop",[captain()]) == 1)
	var pending: Array = b.player_commands.pending_commands()
	assert(not game.is_valid_save(edited) and not game.can_rotate_save(edited))
	assert(not b.saver.apply_snapshot(edited))
	assert(b.world.get_instance_id() == world_id and b.player_commands.pending_commands() == pending)
	b.player_commands.clear()
	assert(game.save_checksum(b.saver.continuation_snapshot(game)) == before)

func check_wait_bounds() -> void:
	var second := house(990,506)
	gather(second)
	var uid := -1
	var on_return := {}
	var returning_uid := -1
	for tick in 1100:
		advance()
		for member in b.selected:
			if on_return.is_empty() and member.get("cargo_house_uid",-1) == second.uid:
				on_return = snapshot()
				returning_uid = member.uid
			if member.unit == 30 and member.state == "gather" and member.delivery_ticks == 96:
				uid = member.uid
				break
		if uid >= 0: break
	assert(uid >= 0)
	var base := snapshot()
	for value in [0,1,95,96,-1,97,2147483647,1.5]:
		var edited := base.duplicate(true)
		var item: Dictionary = edited.units.filter(func(u):return u.uid == uid)[0]
		item.simulation.delivery_ticks = value
		sign_snapshot(edited)
		if value in [0,1,95,96]:
			assert(game.is_valid_save(edited) and game.can_rotate_save(edited))
			assert(b.saver.apply_snapshot(edited))
			assert(b.world.spatial_index.unit_by_uid(uid).delivery_ticks == value)
			continue
		check_rejected(edited)
	assert(not on_return.is_empty())
	check_same_load(on_return, returning_uid)
