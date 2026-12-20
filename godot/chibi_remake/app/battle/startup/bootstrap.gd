extends Object
const SessionOptions = preload("res://simulation/session/session_options.gd")
const WorldInputs = preload("res://simulation/world/world_inputs.gd")
## bootstrap: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
var battle: State:
	get: return node.state
var _dep_campaign: Object
var _dep_scene_controller: Object
const SceneServices = preload("res://app/battle/runtime/battle_scene_state.gd")
var scene: SceneServices
var node: Node2D
const SaveSvc = preload("res://app/saves/save_service.gd")    # ARCH-006：存档/读档编排
var _presentation: Object

func _init(services: SceneServices, surface: Node2D, presentation: Object) -> void:
	scene = services
	node = surface
	_presentation = presentation

func _ready() -> void:
	if not Game.startup_valid:
		node.set_process(false); return
	_initialize_session()
	var args := OS.get_cmdline_user_args()
	var want_view := _read_startup_arguments(args)
	if _prepare_battle(want_view):
		await _run_startup_probe(args)

func _read_startup_arguments(args: PackedStringArray) -> bool:
	WorldInputs.set_map_id(battle, Game.current_map)
	var want_view := true
	for a in args:
		if a.begins_with("--map=") and not Game.startup_map_consumed:
			WorldInputs.set_map_id(battle, a.substr(6).to_lower())
			Game.startup_map_consumed = true
		elif a.begins_with("--simtest="):
			SessionOptions.set_simtest_seconds(battle, maxf(0.1, float(a.substr(10))))
			# ARCH-013 验收：模拟必须能**没有任何渲染节点**地跑完 → 默认不建表现层
			want_view = false
		elif a == "--noview":
			want_view = false
		elif a == "--view":
			want_view = true
	if "--demo" in args or "--selftest" in args:
		seed(0)                 # R4：回归测试要可复现
	if "--demo" in args or "--selftest" in args or "--screenshot" in args:
		# 自动化模式：_edge_scroll 会因鼠标停在窗口边缘而持续平移相机，
		# 导致同一条命令每次截到不同位置。测试模式下直接关掉。
		SessionOptions.set_cli_mode(battle, true)
	if "--load" in args and not Game.startup_load_consumed:
		Game.pending_load = true    # 供自动化验证读档路径（等价于点菜单的「读取进度」）
		Game.startup_load_consumed = true
	return want_view

func _prepare_battle(want_view: bool) -> bool:
	var opening := preload("res://app/battle/startup/battle_opening.gd").new(node.world)
	var map_error := opening.prepare_map(battle.map_id)
	if not map_error.is_empty():
		_dep_scene_controller._fatal(map_error)
		return false
	Game.current_map = battle.map_id

	# R7：归属过滤键从数据里实际出现的归属建立，不再假设只有 0..4
	for ob in battle.map_data.get("objects", []):
		scene.sec_visible[int(ob.owner)] = true
	if scene.sec_visible.is_empty():
		for i in range(5):
			scene.sec_visible[i] = true

	# ARCH-013：表现层（HUD/相机/单位外观/框选）在 battle_view.gd 里。
	# ⚠️ 必须在这里就先建好：地形、单位、HUD 的节点都挂在它下面。
	# --simtest / --noview 下**一个渲染节点都不建** —— 那样跑出来的状态摘要才叫纯模拟。
	if want_view:
		scene.view = _presentation.create_view(node.create_view_context())
		node.add_child(scene.view)

	scene.sfx = _presentation.create_sfx()
	node.add_child(scene.sfx)
	scene.bgm = _presentation.create_bgm()
	node.add_child(scene.bgm)
	scene.bgm.play_chapter(battle.scenario_mission)
	_dep_scene_controller._build_terrain()
	var retrying: bool = Game.campaign.retry_pending and not Game.pending_load
	if not opening.populate(not Game.pending_load, Game.campaign.take_officer_progress(battle.map_id)):
		_dep_scene_controller._fatal("地图实体已经初始化")
		return false
	if scene.view!=null and DisplayServer.get_name()!="headless":node.world.nav.warm_runtime_shapes()
	scene.saver = SaveSvc.new(node)  # ARCH-006：存档编排在 save_service.gd（与 ai.gd 同样的鸭子类型宿主）
	var had_pending_load := bool(Game.pending_load)
	if Game.pending_load:
		if not _dep_scene_controller._apply_save():
			Game.pending_load = false
			Game.pending_load_slot = 0
			Game.last_load_error = scene.saver.last_load_error + " 原档已保留，请重新选择。"
			_dep_scene_controller._schedule_failed_load_return()
			return false
		Game.pending_load = false
		Game.pending_load_slot = 0
	# AI was initialized before snapshot restore. # ARCH-006：AI 逻辑在 ai.gd，main 只提供状态访问
	_dep_scene_controller._build_ui()
	_dep_scene_controller._setup_camera()
	# Resolve initial command icons and the selected portrait during loading.
	# The first live HUD update then reuses the same textures and labels.
	if scene.view != null:
		scene.view.prepare_opening_layers()
		scene.view.update_hud_text()
		scene.view.update_panel()
	scene.ready_to_save = true
	if scene.view != null:
		scene.view.completion = _presentation.create_completion(scene.view.host)
		scene.view.add_child(scene.view.completion)
		if battle.game_end != 0: _dep_campaign._show_end(battle.game_end)
	# 章节开场过场：读档进入、测试模式与 --no-intro 时跳过（battle_view 内再判一次参数）。
	if scene.view != null and not had_pending_load:
		scene.view.maybe_play_intro("" if retrying else str(battle.map_data.get("scenario", {}).get("avi", "")))

	print("Chibi RTS: %s terrain %dx%d units=%d player=%d" % [battle.map_id, int(battle.map_data.terrainW), int(battle.map_data.terrainH), battle.units.size(), battle.player_owner])

	# ARCH-013 验收证据：没有表现层时，场景树里不该有任何渲染节点（CanvasItem）
	var render_nodes := 0
	for n in node.find_children("*", "", true, false):
		if n is CanvasItem:
			render_nodes += 1
	print("ARCH-013: view=%s  CanvasItem节点=%d  units=%d" % [str(scene.view != null), render_nodes, battle.units.size()])
	return true

func _run_startup_probe(args: PackedStringArray) -> void:
	# ARCH-012：导出的 exe 是 GUI 子系统，父进程拿不到 stdout，
	# 所以冒烟测试把结论写进文件，构建脚本检查文件而不是控制台输出。
	if "--smoketest" in args:
		_run_smoke()
		return
	for argument in args:
		if argument.begins_with("--native-save="):
			await node.run_acceptance("native_save", argument.substr(14))
			return

	if "--demo" in args:
		_dep_scene_controller._demo()
		return
	if "--diag-nav" in args:
		await node.get_tree().create_timer(0.5).timeout
		node.run_acceptance("diag_nav")
		node.get_tree().quit(0)
		return
	if "--selftest" in args:
		await node.run_acceptance("selftest")
		return
	if "--screenshot" in args:
		await node.get_tree().create_timer(1.2).timeout
		await _dep_scene_controller._screenshot()
		node.get_tree().quit()

func _initialize_session() -> void:
	node.get_window().title = "三国赤壁 · 高清重制"
	node.get_tree().set_auto_accept_quit(false)

func _run_smoke() -> void:
	var before: int=battle.sim_tick
	node.world.battle_simulation._sim_step(Config.SIM_DT)
	var valid: bool=battle.sim_tick==before+1 and battle.game_end==0
	_dep_scene_controller._write_smoke(valid,"initialized and advanced one live tick" if valid else "initial simulation ended or did not advance")
	node.get_tree().quit(0 if valid else 1)

func bind_dependencies(scene_root: Object) -> void:
	_dep_campaign = scene_root.world.campaign
	_dep_scene_controller = scene_root.scene_controller
