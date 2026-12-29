extends SceneTree
const Format = preload("res://app/saves/save_format.gd")
const Identity = preload("res://app/saves/rules_identity.gd")
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var game: Node=root.get_node("Game")
	var battle=load("res://main.tscn").instantiate();root.add_child(battle);battle.set_process(false)
	var current: Dictionary=game.snapshot(battle.units,battle.world.economy.player_resources(),battle.saver.save_extra())
	assert(Format.VERSION == 1 and game.SAVE_VERSION == Format.VERSION)
	assert(Identity.ABI == "battle-rules-v1" and Format.CONTENT_ABI == "battle-content-v1")
	assert(current.v == Format.VERSION and game.is_valid_save(current))
	assert(not battle.saver.has_method("restore_legacy") and not preload("res://app/saves/rules_identity.gd").new().has_method("approved_migration"))
	var identity: int=battle.state.get_instance_id()
	var before: String=game.save_checksum(battle.saver.continuation_snapshot(game))
	var stock_presence: Dictionary={}
	for unit in battle.units: stock_presence[int(unit.uid)] = unit.has("stock")
	for version in [0,2,3,4,5,6,7,8,9,10,1.5,"1",null]:
		var retired: Dictionary=current.duplicate(true);retired.v=version
		retired.erase("checksum");retired.checksum=game.save_checksum(retired)
		assert(not game.is_valid_save(retired) and not game.can_rotate_save(retired))
		assert(not battle.saver.apply_snapshot(retired))
		assert("v%d" % Format.VERSION in battle.saver.last_load_error)
		assert(battle.state.get_instance_id()==identity and game.save_checksum(battle.saver.continuation_snapshot(game))==before)
	# Changing only the envelope version of an old save must not admit it.
	var stale := current.duplicate(true)
	# c690094 used the same v1 header but its explored plane was a display raster.
	stale.simulation.rulesRevision = "7dbb51154d27864aafc69cf724a00dee3361911b6e555906b3a36e43644ff407"
	stale.erase("checksum"); stale.checksum = game.save_checksum(stale)
	assert(game.verify_save_checksum(stale) and not game.is_valid_save(stale) and not game.can_rotate_save(stale))
	assert(not battle.saver.apply_snapshot(stale) and battle.state.get_instance_id() == identity)
	for field in ["rulesRevision","contentRevision"]:
		var invalid: Dictionary=current.duplicate(true);invalid.simulation[field]="retired-or-unknown"
		assert(not battle.saver.apply_snapshot(invalid))
		invalid.simulation.erase(field);assert(not battle.saver.apply_snapshot(invalid))
	var unverified: Dictionary=current.duplicate(true);unverified.erase("checksum")
	assert(not game.is_valid_save(unverified))
	assert(battle.world.entity_factory._spawn_unit(32,battle.player_owner,1500,1500,true))
	assert(battle.saver.apply_snapshot(current))
	for unit in battle.units: assert(unit.has("stock")==stock_presence[int(unit.uid)],"Optional resource capability must preserve presence")
	assert(game.save_checksum(battle.saver.continuation_snapshot(game))==before)
	battle.scene.ready_to_save=false;battle.free()
	_verify_head_fixtures(game)
	print("CURRENT FORMAT PASS v%d only / retired versions rejected / exact rule and map identity / checksum required / isolated replacement" % Format.VERSION)
	quit()

func _verify_head_fixtures(game: Node) -> void:
	var folder: String = get_script().resource_path.get_base_dir().path_join("../inputs")
	var old = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("save-v9-liu1-east-gate.json")))
	var data = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("save-v%d-first-battles.json" % Format.VERSION)))
	assert(old.fixtures.size() == 2 and data.fixtures.size() == 2)
	game.current_map = "chibic1"
	var battle = load("res://main.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.set_process(false)
	# Preserve the historical samples and their original checksums.
	var original := game.save_checksum(battle.saver.continuation_snapshot(game)) as String
	for fixture in old.fixtures:
		var bytes := Marshalls.base64_to_raw(fixture.gzip).decompress(int(fixture.length), FileAccess.COMPRESSION_GZIP)
		var contents := bytes.get_string_from_utf8()
		assert(contents.sha256_text() == fixture.sha256)
		var prior: Dictionary = JSON.parse_string(contents)
		assert(prior.v == 9 and game.verify_save_checksum(prior))
		assert(not game.is_valid_save(prior) and not game.can_rotate_save(prior))
		assert(not battle.saver.apply_snapshot(prior))
		assert(game.save_checksum(battle.saver.continuation_snapshot(game)) == original)
		if fixture.map == "chibil1":
			# Simulate a pre-reset primary already on disk, with a valid new backup below.
			assert(game.Store.commit(game.save_slot_path(19), contents, game.verify_save_checksum))
			assert(game.repository.read_slot(19).source == "none")
	for fixture in data.fixtures:
		var raw := Marshalls.base64_to_raw(fixture.gzip).decompress(int(fixture.length), FileAccess.COMPRESSION_GZIP)
		var text := raw.get_string_from_utf8()
		assert(text.sha256_text() == fixture.sha256)
		var snapshot = JSON.parse_string(text)
		assert(snapshot.v == Format.VERSION and game.is_valid_save(snapshot) and snapshot.simulation.tick == 31)
		var slot := 20 if fixture.map == "chibic1" else 19
		var slot_path: String = game.save_slot_path(slot)
		if slot == 19: slot_path += ".bak"
		assert(game.Store.commit(slot_path, text, game.is_valid_save))
		if slot == 19 and battle.view != null:
			var epoch: int = battle.world.get_instance_id()
			var position: Vector2 = battle.cam.position
			var zoom: Vector2 = battle.cam.zoom
			var terrain: Node2D = battle.view.world_layers.terrain
			var swap: Script = load("res://app/saves/world_transaction.gd")
			swap.force_view_failure_after_attach = true
			var rejected: Dictionary = battle.session_actions.load_slot(slot)
			swap.force_view_failure_after_attach = false
			assert(not rejected.ok and battle.world.get_instance_id() == epoch)
			assert(battle.view.world_layers.terrain == terrain and is_instance_valid(terrain))
			assert(battle.cam.position == position and battle.cam.zoom == zoom)
		var result: Dictionary = battle.session_actions.load_slot(slot)
		assert(result.ok and result.cross_map == (slot == 19))
		assert(result.source == ("backup" if slot == 19 else "primary"))
		if slot == 19:
			assert(JSON.parse_string(FileAccess.get_file_as_string(game.save_slot_path(slot))).v == 9)
		assert(current_scene == battle and battle.map_id == fixture.map and game.current_map == fixture.map)
		var current_map: Dictionary = battle.world.definition
		var opening := str(current_map.scenario.avi)
		assert(opening.ends_with(".mp4"), "Runtime must retain the canonical HD opening")
		assert(battle.saver.content_revision() == snapshot.simulation.contentRevision)
		assert(current_map.scenario.avi == opening, "Save identity projection must not mutate the runtime opening")
		var unrelated: Dictionary = current_map.duplicate(true)
		unrelated.scenario.avi = "custom.mp4"
		var projected: Dictionary = battle.saver._map_projection(unrelated)
		assert(projected.scenario.avi == "custom.mp4", "Only recognized campaign replacements keep the old identity")
		assert(game.save_checksum(battle.saver.continuation_snapshot(game)) == fixture.at31)
		for tick in range(7): battle.world.battle_simulation._sim_step(battle.SIM_DT)
		assert(game.save_checksum(battle.saver.continuation_snapshot(game)) == fixture.at38)
	battle.free()
	print("HEAD V%d FIXTURES PASS same map / cross map / backup / seven tick continuation" % Format.VERSION)
