extends Object
## world layers: presentation component.
const UIState = preload("res://presentation/battle/view/battle_view_state.gd")
var _ui: UIState
var surface: Node2D
var terrain: Node2D

func _init(data: UIState, node: Node2D) -> void:
	_ui = data
	surface = node

func build_terrain() -> void:
	# Visual streaming must finish while the opening briefing pauses the simulation.
	var fog: Sprite2D=load("res://presentation/battle/world/battle_fog.gd").new(_ui.host.queries.map.visibility_view, _ui.host.queries.map.visibility_planes)
	_ui.fog_sprite=fog
	fog.process_mode=Node.PROCESS_MODE_ALWAYS
	surface.add_child(fog)
	_ui.resource_layer = load("res://presentation/battle/world/battle_resources.gd").new(_ui.host)
	_ui.resource_layer.process_mode=Node.PROCESS_MODE_ALWAYS
	surface.add_child(_ui.resource_layer)
	var map_id := str(_ui.host.queries.map_id)
	var plan := terrain_plan(map_id)
	if plan.is_empty():
		push_error("Missing HD terrain: " + map_id)
	else: install_terrain(map_id, plan)

func terrain_plan(map_id: String) -> Dictionary:
	return preload("res://presentation/battle/world/terrain_stream.gd").read_manifest(map_id)

func prepare_camera_view(camera: Camera2D) -> void:
	# Input may move the camera after the terrain node's process callback.
	# A staged save may also be positioning a new map above the old one.
	if is_instance_valid(terrain) and terrain.host == _ui.host:
		terrain.update_camera(camera)

func prepare_opening_layers() -> void:
	# A skipped intro can reach the briefing before the async stream's first
	# frame. Finish the starting viewport only, then resume normal streaming.
	if terrain != null and _ui.cam != null and DisplayServer.get_name() != "headless":
		terrain.load_opening_view(_ui.cam)
	if _ui.resource_layer != null: _ui.resource_layer._process(0.0)
	if _ui.fog_sprite != null: _ui.fog_sprite._process(0.0)

func install_terrain(map_id: String, plan: Dictionary, preflight := false) -> bool:
	var staged := stage_terrain(map_id, plan, preflight)
	if staged == null: return false
	commit_terrain(staged)
	return true

func stage_terrain(map_id: String, plan: Dictionary, preflight: bool, camera: Camera2D = null) -> Node2D:
	var staged := preload("res://presentation/battle/world/terrain_stream.gd").new(_ui.host, map_id, plan)
	staged.process_mode = Node.PROCESS_MODE_ALWAYS
	surface.add_child(staged)
	if preflight and not staged.load_opening_view(camera):
		staged.free()
		return null
	return staged

func commit_terrain(staged: Node2D) -> void:
	release_terrain()
	terrain = staged
	terrain.host = _ui.host
	_ui.resource_layer.material = staged.cliff_cover
	_ui.projectile_view.fire_layer.material = staged.cliff_cover

func release_terrain() -> void:
	if is_instance_valid(terrain): terrain.free()
	terrain = null

func build_marquee() -> void:
	_ui.sel_box_fill = ColorRect.new()
	_ui.sel_box_fill.color = Color(0.2, 1.0, 0.2, 0.12)
	_ui.sel_box_fill.visible = false
	_ui.sel_box_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.add_child(_ui.sel_box_fill)
	_ui.sel_box_line = Line2D.new()
	_ui.sel_box_line.width = 1.0
	_ui.sel_box_line.default_color = Color(0.2, 1.0, 0.2, 0.8)
	_ui.sel_box_line.visible = false
	surface.add_child(_ui.sel_box_line)

func marquee_hide() -> void:
	if _ui.sel_box_fill != null:
		_ui.sel_box_fill.visible = false
	if _ui.sel_box_line != null:
		_ui.sel_box_line.visible = false

func marquee_update(r: Rect2) -> void:
	if _ui.sel_box_fill != null:
		_ui.sel_box_fill.visible = true
		_ui.sel_box_fill.position = r.position
		_ui.sel_box_fill.size = r.size
	if _ui.sel_box_line != null:
		_ui.sel_box_line.visible = true
		_ui.sel_box_line.points = PackedVector2Array([
			r.position, Vector2(r.end.x, r.position.y), r.end,
			Vector2(r.position.x, r.end.y), r.position])
