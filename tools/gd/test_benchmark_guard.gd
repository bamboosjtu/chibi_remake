extends SceneTree
class WarmupHarness extends "res://testing/benchmark/full_battle_benchmark.gd":
	func _ready() -> void:pass
var done:=false
func _initialize() -> void:
	create_timer(90).timeout.connect(func():
		if not done:quit(1))
	run.call_deferred()
func run() -> void:
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED;root.size=Vector2i(1920,1080)
	var script=load(get_script().resource_path.get_base_dir().path_join("bench_full_battle.gd"))
	root.get_node("Game").current_map="chibic1"
	var b=load("res://main.tscn").instantiate();root.add_child(b);b.cli_mode=true
	assert(script.workload_valid(b))
	b.view.briefing.open();assert(paused and not script.workload_valid(b))
	var tick: int=b.sim_tick;var rendered:=Engine.get_process_frames()
	for i in range(10):await process_frame
	assert(Engine.get_process_frames()>rendered and b.sim_tick==tick)
	b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.sim_tick==tick+1 and not script.workload_valid(b),"Manual logic cannot legitimize paused FPS")
	b.view.briefing.close();assert(not paused and script.workload_valid(b))
	var running_tick: int=b.sim_tick
	await create_timer(0.12).timeout
	assert(b.sim_tick>running_tick,"Unpaused measurement must advance actual frame-driven simulation")
	b.set_process(false)
	var fixed_tick: int=b.sim_tick;var report: Dictionary={}
	var harness:=WarmupHarness.new();root.add_child(harness)
	b.world.unit_actions.profile["action"] = 7
	b.world.combat.profile["validTarget"] = 11
	b.world.combat.profile["contact"] = 9
	b.world.battle_simulation.native_unit_profile["contact"] = 3
	b.world.combat.profile_enabled = true
	harness._record_profile(b, report)
	assert(report.unitProfileUsec.action == 7 and report.unitProfileUsec.validTarget == 11)
	assert(report.unitProfileUsec.contact == 12, "Script and native combat profiling must contribute to the same report")
	assert(await harness._start_live_measurement(b,report))
	assert(not b.world.combat.profile_enabled, "Live FPS measurement must disable combat profiling")
	assert(b.sim_tick==fixed_tick and report.frameInitialTick==fixed_tick and report.renderWarmupPreservedSimulation,"Renderer warmup must preserve the exact simulation start")
	assert(not str(report.frameInitialStateChecksum).is_empty())
	assert(b.world.battle_simulation.timing_enabled and b.nav.paths.profile_enabled,"Benchmark must opt in to wall-clock sampling")
	var measured: int=b.world.battle_simulation.tick_microseconds
	b.world.battle_simulation._sim_step(b.SIM_DT)
	assert(b.world.battle_simulation.tick_microseconds>measured)
	harness.free()
	b.game_end=1;assert(not script.workload_valid(b))
	b.scene.ready_to_save=false
	b.free()
	_check_standard_battle()
	done=true
	print("BENCHMARK GUARD PASS real briefing pause / rendered frames without gameplay rejected / manual-tick bypass rejected / ended battle rejected / standard mixed force")
	quit()

func _check_standard_battle() -> void:
	root.get_node("Game").current_map = "chibic17"
	var b = load("res://main.tscn").instantiate()
	root.add_child(b)
	b.cli_mode = true
	b.set_process(false)
	var harness := WarmupHarness.new()
	root.add_child(harness)
	harness.target_units = 200
	harness.engage = 60
	var initial := harness._mobile_count(b)
	var spawned := harness._fill(b)
	assert(initial + spawned == 200 and harness._mobile_count(b) == 200)
	var fighting := 0
	var flagships := 0
	for unit in b.units:
		if not unit.alive or unit.is_building or unit.state != "attack": continue
		assert(unit.target is Dictionary and unit.target.alive)
		assert(b.world.combat._hostile_owners(unit.owner, unit.target.owner))
		fighting += 1
		if harness.Roles.is_naval(int(unit.unit)):
			assert(harness.Roles.is_hero(int(unit.unit)) and not unit.officer.is_empty())
			flagships += 1
	assert(fighting == 60 and harness.engaged_actual == fighting)
	assert(flagships > 0, "The Chaisang fleet must contribute combatants")
	assert(b.selected.is_empty())
	var camera_before: Vector2 = b.cam.position
	b.player_commands.command_finished.connect(harness._command_finished)
	assert(harness._probe_command(b), "the initial latency probe needs a live player selection")
	assert(not b.selected.is_empty() and b.cam.position == camera_before)
	b.player_commands.apply_tick(b.sim_tick + 1)
	assert(harness.command_latencies.size() == 1 and harness.command_submissions.is_empty())
	assert(b.control_groups[10] == b.selected.map(func(u):return int(u.uid)))
	print("STANDARD WORKLOAD PASS mobile=200 engaged=", fighting, " flagships=", flagships)
	harness.free()
	b.scene.ready_to_save=false
	b.free()
