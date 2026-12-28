extends SceneTree
## From the two CD openings. No granted materials, spawned units or forced outcomes.
var game: Node
var b: Node2D

func _initialize() -> void:
	run.call_deferred()

func open_map(id: String) -> void:
	game.current_map = id
	b = load("res://main.tscn").instantiate()
	root.add_child(b)
	b.set_process(false)
	b.cli_mode = true
	assert(b.ai != null and b.selected.is_empty() and not b.cheats_enabled and not b.auto_control)
	assert(b.world.command_groups._group_recall(1) and b.selected.size() == 5)

func advance(count := 1) -> void:
	for i in count:
		b.world.battle_simulation.advance(b.SIM_DT)

func snapshot() -> Dictionary:
	var state: Dictionary = game.snapshot(b.units, b.world.economy.player_resources(), b.saver.save_extra())
	assert(game.is_valid_save(state))
	return state

func captain() -> Dictionary:
	return b.world.command_groups.control_group_leader(1)

func house(x: int, y: int) -> Dictionary:
	return b.units.filter(func(u): return u.unit in [24,25] and u.ax == x and u.ay == y)[0]

func issue_point(point: Vector2, kind: String, context := true) -> void:
	assert(b.actions.submit_point_order(point, context) == b.selected.size())
	assert(b.player_commands.pending_commands().back().kind == kind)
	b.player_commands.command_finished.connect(func(command, result):
		assert(command.kind == kind and result == "applied"), CONNECT_ONE_SHOT)

func gather(site: Dictionary) -> void:
	assert(b.actions.focus_group(1, false))
	issue_point(Vector2(site.ax, site.ay - 43), "gather")

func check_household() -> void:
	open_map("chibil1")
	advance(1101)
	assert(b.gold == 2000 and house(1034, 2024).stock == 0)
	issue_point(Vector2(1034,1981), "move")
	advance(1072)
	assert(b.gold == 2000 and house(1034, 2024).alive)
	gather(house(902,2068))
	var saved := {}
	for tick in 500:
		advance()
		var leader := captain()
		if leader.state != "deliver": continue
		assert(leader.carry == 0 and leader.carry_kind == "gold")
		assert(int(leader.officer.get("exp",0)) == 0)
		saved = snapshot()
		break
	assert(not saved.is_empty())
	for trial in 2:
		if trial == 1: assert(b.saver.apply_snapshot(saved))
		for tick in 500:
			if b.gold == 2700: break
			advance()
		assert(b.gold == 2700 and int(captain().officer.exp) == 1)
		assert(house(902,1958).stock == 700 and house(1034,2024).alive)
		assert(not b.world.economy.deposit(captain()), "the same return cannot earn another point")
		gather(house(902,1958))
		advance(1200)
		assert(b.gold == 3400 and int(captain().officer.exp) == 2)
	check_redirect(saved)
	assert(b.saver.apply_snapshot(saved))
	assert(b.player_commands.submit("stop", [captain()]) == 1)
	advance(400)
	assert(captain().carry_kind.is_empty() and int(captain().officer.get("exp",0)) == 0)
	assert(b.gold == 2700 and house(902,1958).stock == 700, "each house requires its own order")
	print("FIRST COLLECTION PASS empty house / two deposits / officer return / interrupt / save en route")
	b.scene.ready_to_save = false
	b.free()

func check_redirect(saved: Dictionary) -> void:
	assert(b.saver.apply_snapshot(saved))
	assert(b.actions.focus_group(1, false))
	issue_point(Vector2(506,2390), "gather")
	advance()
	var workers: Array = b.selected.filter(func(w): return w.unit == 30)
	assert(workers.size() == 4)
	for w in workers:
		assert(b.world.harvest_orders._yield_of(w.gather_obj.unit) == "wood")
	assert(captain().state != "deliver" and captain().carry_kind.is_empty())
	var redirected := snapshot()
	for trial in 2:
		if trial == 1: assert(b.saver.apply_snapshot(redirected))
		advance(250)
		assert(int(captain().officer.get("exp", 0)) == 0, "redirected officer must lose pending experience")

func check_crossing() -> void:
	open_map("chibic1")
	advance(2)
	var spot := Vector2(792,561)
	assert(b.player_commands.submit("build", b.selected, spot, -1, 5) == 5)
	var saved := {}
	for tick in 100:
		advance()
		if captain().blocked_n <= 0: continue
		assert(captain().has("planned_build") and b.gold == 3000)
		var passing: Dictionary = b.world.spatial_index._cell_unit(b.nav.cell_of_px(spot.x, spot.y), captain().uid, 0)
		assert(passing.get("build_leader",-1) == captain().uid and passing.state == "move")
		saved = snapshot()
		break
	assert(not saved.is_empty())
	for trial in 2:
		if trial == 1: assert(b.saver.apply_snapshot(saved))
		advance(1000)
		var lumber: Array = b.units.filter(func(u): return u.unit == 5 and u.owner == b.player_owner)
		assert(lumber.size() == 1 and not lumber[0].site)
		assert(Vector2(lumber[0].ax,lumber[0].ay) == spot)
		assert([int(b.gold),int(b.food),int(b.wood),int(b.stone)] == [2500,1000,1700,600])
		assert(int(captain().officer.exp) == 40 and not captain().has("planned_build"))
	print("FIRST FOUNDATION PASS crossing crew / exact site / single charge / saved approach")
	b.scene.ready_to_save = false
	b.free()

func check_repeat_visit() -> void:
	open_map("chibic1")
	advance()
	var homes := [Vector2i(1056,539), Vector2i(990,506), Vector2i(924,473), Vector2i(1122,572)]
	var marks := [[3800,1], [4800,3], [5300,3], [5900,4]]
	var in_depot := {}
	for index in homes.size():
		var point: Vector2i = homes[index]
		gather(house(point.x, point.y))
		var until: int = b.sim_tick + 714
		if index == 1:
			for tick in 500:
				advance()
				var u := captain()
				if u.state != "gather" or u.delivery_ticks == 0: continue
				assert(u.delivery_ticks == 96 and int(u.officer.exp) == 2)
				in_depot = snapshot()
				break
			assert(not in_depot.is_empty())
			advance(95)
			assert(captain().delivery_ticks == 1 and captain().gather_ticks == 0)
			assert(b.saver.apply_snapshot(in_depot))
			assert(captain().delivery_ticks == 96)
		advance(until - int(b.sim_tick))
		assert([int(b.gold),int(captain().officer.exp)] == marks[index])
	assert(b.saver.apply_snapshot(in_depot))
	assert(b.player_commands.submit("stop", [captain()]) == 1)
	advance()
	# Stopping just the officer can leave them following workers who are still busy.
	assert(captain().delivery_ticks == 0 and captain().gather_obj == null)
	assert(int(captain().officer.exp) == 2 and captain().state not in ["gather","deliver"])
	assert(b.saver.apply_snapshot(in_depot))
	assert(b.world.command_groups._group_recall(1))
	assert(b.player_commands.submit("stop", b.selected) == 5)
	advance(110)
	assert(captain().delivery_ticks == 0 and captain().state == "idle" and int(captain().officer.exp) == 2)
	print("CAO COLLECTION PASS four houses / repeat visit / depot wait / interrupted and restored")
	b.scene.ready_to_save = false
	b.free()

func run() -> void:
	game = root.get_node("Game")
	check_household()
	check_crossing()
	check_repeat_visit()
	quit()
