extends SceneTree
var done := false
func _initialize() -> void:
	create_timer(180).timeout.connect(func():
		if not done: quit(1))
	run.call_deferred()

func run() -> void:
	var fixture_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--opening-fixture="): fixture_path = arg.substr(18)
	assert(not fixture_path.is_empty(), "Generate fixture from docs/reference/level-openings.md using tools/test_opening_forces.mjs")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	assert(fixture.chapters.size() == 34 and fixture.fullTeams == 18)
	var sides := 0
	var full_teams := 0
	var teams := 0
	var flagships := 0
	var player_flagships := 0
	var crew := 0
	for chapter in fixture.chapters:
		root.get_node("Game").current_map = chapter.id
		var battle: Node2D = load("res://main.tscn").instantiate(); root.add_child(battle)
		battle.set_process(false); battle.cli_mode = true; battle.ai = null
		assert(battle.player_owner == chapter.sides[0].owner and battle.scenario_avi == chapter.avi)
		assert(battle.selected.is_empty(), str(chapter.id) + " must open without UI preselection")
		var civilians: Array = battle.units.filter(func(u): return int(u.owner) == 0 and not u.is_building)
		assert(civilians.size() == (49 if chapter.id == "chibil8" else 0))
		assert(civilians.all(func(u): return u.officer.is_empty() and int(u.group_officer) == -1))
		for side in chapter.sides:
			sides += 1
			var balance: Dictionary = battle.world.economy.player_resources() if side.player else battle.world.ai_economy._ai_res_of(int(side.owner))
			for kind in ["gold", "food", "wood", "stone"]: assert(balance[kind] == side.resources[kind], str(chapter.id)+" resource "+kind)
			var leaders: Array = battle.units.filter(func(u): return int(u.owner) == int(side.owner) and not u.get("officer", {}).is_empty())
			var expected_leaders := 0
			for officer in side.officers:
				var expected_count := 0
				for count in officer.troops.values(): expected_count += int(count)
				var model: Dictionary = battle.world.officer_pool._officer_by_index(int(officer.id) - 1)
				assert(not model.is_empty() and int(model.might) == int(officer.might) and int(model.intellect) == int(officer.intellect))
				assert(str(model.name).replace(" ", "") == officer.name)
				var level := maxi(0, int(officer.rank) - 1) if officer.rank != null else 0
				if int(officer.id) <= 33 and officer.rank != null and int(officer.rank) == 0: level = 5
				assert(int(model.get("level", 0)) == level, str(chapter.id)+" grade of "+str(officer.name))
				var matches: Array = leaders.filter(func(u): return int(u.officer.index) == int(officer.id) - 1)
				if expected_count == 0:
					assert(matches.is_empty(), "Roster-only officer must not spawn")
					continue
				expected_leaders += 1
				teams += 1
				assert(matches.size() == 1)
				var leader: Dictionary = matches[0]
				assert(int(leader.officer.level) == level and int(leader.status_173) == 70 and leader.hp == model.hp)
				var members: Array = battle.units.filter(func(u): return int(u.owner) == int(side.owner) and int(u.get("group_officer", -1)) == int(officer.id) - 1)
				assert(members.size() == expected_count, str(chapter.id)+" full membership of "+str(officer.name))
				for type in officer.troops:
					assert(members.filter(func(u): return int(u.unit) == int(type)).size() == int(officer.troops[type]))
				var cell: Vector2i = battle.nav.cell_of_px(leader.ax,leader.ay)
				var naval: bool = int(members[0].unit) in [46, 48, 49]
				assert(int(leader.unit) == (52 if naval else int(model.heroType)))
				assert(int(leader.officer.heroType) == int(model.heroType) and leader.maxhp == model.hp and leader.base_maxhp == model.hp)
				assert(battle.world.command_groups._nav_layer(leader) == (1 if naval else 0))
				if naval:
					flagships += 1
					if side.player: player_flagships += 1
					crew += members.size()
					assert(members.all(func(u): return battle.world.command_groups._nav_layer(u) == 1))
					assert(not battle.nav.is_solid(cell, 1), str(chapter.id) + " flagship must start on water")
					assert(battle.map_data.units["52"].sheet.begins_with("art/full/units/048/"))
				assert(cell==Vector2i(int(leader.A),int(leader.B)), "Final commander cell must match its actual world position")
				assert(battle.world.spatial_index._unit_placement_free(cell,int(leader.unit),battle.world.command_groups._nav_layer(leader),int(leader.uid)), str(chapter.id)+" commander must occupy a legal, unshared footprint")
				if expected_count == 15: full_teams += 1
			assert(leaders.size() == expected_leaders)
		print("OPENING CHAPTER PASS ",chapter.id)
		battle.free()
	assert(sides == 73 and full_teams == 18)
	assert(teams == 305 and flagships == 37 and player_flagships == 9 and crew == 392)
	print("OPENING FLEETS PASS 305 commanders / 37 flagships / 9 player fleets / 392 ships / 49 neutral civilians")
	print("OPENING WORLD PASS 34 maps /73 sides /18 full15-member teams / collision-free commander placement / resources / rank-defaults / roster-only absent")
	done = true; quit()
