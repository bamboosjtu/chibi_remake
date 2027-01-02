extends Object
const ViewMath = preload("res://presentation/battle/camera/view_math.gd")
## unit visuals: presentation component.
const UIState = preload("res://presentation/battle/view/battle_view_state.gd")
var _ui: UIState
var surface: Node2D

const Textures = preload("res://presentation/battle/resources/runtime_textures.gd")
var pending_visuals := {}
var _world_dirty := false
var sync_calls := 0
var sync_microseconds := 0
var candidates_checked := 0
var visible_checks := 0
var _last_context := {}
var _last_world := -1
var _moving := {}
var _visible_mobiles := {}
var _drawn := {}
var _foundations: Array[Vector3] = []
const EDGE_PAD := 2.0  # Boot outlines and bilinear fringe in world pixels.


func queue_visual(uid: int) -> void:
	pending_visuals[uid]=true

func queue_world_visuals() -> void:
	_world_dirty=true

func flush_visuals(interpolating := false) -> void:
	var context := _visual_context()
	var world: int = _ui.host.queries.status.world_identity()
	var full := _world_dirty or world != _last_world or context != _last_context
	if not full and pending_visuals.is_empty(): return
	_last_world = world
	_last_context = context.duplicate()
	context["interpolating"] = interpolating
	var begin := Time.get_ticks_usec()
	if full:
		_moving.clear()
		_visible_mobiles.clear()
		candidates_checked += _ui.host.queries.unit.renderable_unit_count()
		var previous := _drawn
		_drawn = {}
		var visible: Array = _ui.host.queries.unit.renderable_units(context)
		var layout_changed := _update_foundations(visible,context.halfHeight)
		if layout_changed:
			for uid in previous:
				var nodes: Dictionary = _ui._nodes_by_uid.get(uid,{})
				nodes.erase("visual_value")
		for unit in visible:
			_sync_visual(unit, context, true)
		for uid in previous:
			if _drawn.has(uid): continue
			var nodes: Dictionary = _ui._nodes_by_uid.get(uid, {})
			if not nodes.is_empty(): _hide_culled(nodes)
	else:
		for uid in pending_visuals:
			var unit: Dictionary = _ui.host.queries.unit.roster_unit(uid)
			if not unit.is_empty(): _sync_visual(unit, context)
	pending_visuals.clear()
	_world_dirty = false
	sync_microseconds += Time.get_ticks_usec() - begin

func _sync_visual(unit: Dictionary, context: Dictionary, projected := false) -> void:
	if not projected: candidates_checked += 1
	var uid := int(unit.uid)
	var nodes: Dictionary = _ui._nodes_by_uid.get(uid, {})
	if nodes.is_empty(): return
	if not projected and not _visible(unit, context):
		_moving.erase(uid)
		_drawn.erase(uid)
		_visible_mobiles.erase(uid)
		_hide_culled(nodes)
		return
	visible_checks += 1
	if not unit.is_building: _visible_mobiles[uid] = true
	var value: Dictionary = unit if projected else _ui.host.queries.unit.visual_unit(uid)
	if value.is_empty(): return
	_drawn[uid] = true
	var selected: bool = context.selected.has(uid)
	var frame := _structure_frame(value, context) if value.is_building else -1
	var unchanged: bool = frame < 0 or int(nodes.get("frame",-1)) == frame
	if unchanged and nodes.get("draw_visible", false) and nodes.get("visual_value") == value and nodes.get("visual_selected") == selected:
		if context.interpolating and not value.is_building and value.alive and value.moved:
			_moving[uid] = value
		return
	nodes["visual_value"] = value
	nodes["visual_selected"] = selected
	_apply_visual(value, nodes, context)
	if context.interpolating and not value.is_building and value.alive and value.moved:
		_moving[uid] = value
	else:
		_moving.erase(uid)
		place_unit(value)
	sync_calls += 1

func performance_counters() -> Dictionary:
	return {"syncCalls":sync_calls,"syncMicroseconds":sync_microseconds,
		"candidatesChecked":candidates_checked,"visibleChecks":visible_checks,"movingVisuals":_moving.size()}

const FRAME_TICKS = preload("res://simulation/definitions/timing/action_visual.gd").FRAME_TICKS # Presentation sampling; simulation owns gait state.

func _init(data: UIState, node: Node2D) -> void:
	_ui = data
	surface = node

func _sheet(p: String) -> Texture2D:
	if not _ui.sheet_tex.has(p):
		# REQ-007：按路径前缀声明三态——art/full 是正式高清（缺失=错误），
		# sprites 是显式原图回退（缺失=警告）。日志与失败清单由 loader 统一给。
		var declared := "formal" if p.begins_with("art/full") else "original"
		_ui.sheet_tex[p] = Textures.load_texture(p, ResourceLoader.CACHE_MODE_REUSE, declared)
	return _ui.sheet_tex[p]

func attach_unit(u: Dictionary, sheet: String, w: int, h: int, k: float) -> void:
	unit_nodes(u).erase("health_ratio");unit_nodes(u).erase("draw_visible")
	var ax: float = float(u.ax)
	var ay: float = float(u.ay)
	var spr := Sprite2D.new()
	# 正式高清覆盖的帧不上传旧的整张 4× 图集（工人原表单张即约 32 MiB）。
	# 未重绘兵种和明确的 original 回退帧才装载原图。
	unit_nodes(u)["source_sheet"] = sheet
	spr.region_enabled = true
	spr.centered = false
	spr.region_rect = Rect2(0, 0, w * k, h * k)
	spr.scale = Vector2(1.0 / k, 1.0 / k)
	spr.position = Vector2(ax - w * 0.5, ay - h)
	surface.add_child(spr)
	unit_nodes(u)["spr"] = spr
	var color_slot := int(u.owner)
	unit_nodes(u)["skin"] = _ui.host.remaster_art.create_unit_skin(spr, int(u.unit), color_slot, Vector2i(int(w * k), int(h * k)))
	if int(u.unit) in [16,17] and unit_nodes(u).skin != null:
		var gate_art = preload("res://presentation/battle/world/gate_module.gd")
		var map_id: String = str(_ui.host.queries.map_id)
		var cell := Vector2i(int(u.A), int(u.B))
		var offset: Vector2 = _ui.host.remaster_art.gate_wall_offset(map_id, cell)
		var foundation: float = _ui.host.remaster_art.gate_foundation_drop(map_id, cell)
		var width: float = _ui.host.queries.map.gate_passage_width(cell, gate_art.WIDTH)
		var floor_center: Vector2 = _ui.host.queries.map.gate_floor(cell)-spr.position-offset
		var module = gate_art.new(int(u.unit),foundation,width,0,floor_center)
		module.scale = Vector2(k,k)
		module.position = offset*k
		spr.add_child(module)
		unit_nodes(u)["gate_module"] = module
		unit_nodes(u)["gate_interior"] = module.recess
		unit_nodes(u).skin.visible = false
	if unit_nodes(u).skin == null:
		spr.texture = _sheet(sheet)
		# 早期单张建筑替换需要原图内容框，完整图集路径不需要。
		unit_nodes(u)["skin"] = _ui.host.remaster_art.create_unit_skin(spr, int(u.unit), color_slot, Vector2i(int(w * k), int(h * k)))
	var dia := Line2D.new()
	dia.width = 1.6
	dia.default_color = Color(0.2, 1.0, 0.2, 0.9)
	dia.points = PackedVector2Array([
		Vector2(0, -11), Vector2(22, 0), Vector2(0, 11), Vector2(-22, 0), Vector2(0, -11)])
	dia.position = Vector2(ax, ay - float(_ui.host.queries.tile_hh))
	dia.z_index = 4000
	dia.visible = false
	surface.add_child(dia)
	unit_nodes(u)["diamond"] = dia
	var bar := ColorRect.new()
	bar.color = Color(0, 0, 0, 0.65)
	bar.size = Vector2(22, 4)
	bar.visible = false
	bar.z_index = 4000
	surface.add_child(bar)
	var fill := ColorRect.new()
	fill.color = Color(0.2, 0.9, 0.2, 0.95)
	fill.size = Vector2(20, 2)
	fill.position = Vector2(1, 1)
	bar.add_child(fill)
	unit_nodes(u)["hbar"] = bar
	unit_nodes(u)["hfill"] = fill

func free_unit(u: Dictionary) -> void:
	_moving.erase(int(u.uid))
	_drawn.erase(int(u.uid))
	_visible_mobiles.erase(int(u.uid))
	for key in ["spr", "diamond", "hbar"]:
		var n = unit_nodes(u).get(key, null)
		if n != null and is_instance_valid(n):
			n.queue_free()

## 位移同步（main._follow 每步调用）
	_ui._nodes_by_uid.erase(int(u.uid))
	_ui._motion_previous.erase(int(u.uid));_ui._gait_previous.erase(int(u.uid))

const GateArt = preload("res://presentation/battle/world/gate_module.gd")

## Return a priority for the frontmost visible surface at the pointer.
## The controller passes an already eligible UID, never a mutable unit record.
func gate_hit_priority(uid: int, point: Vector2, gate: bool) -> int:
	var terrain: Node2D = surface.world_layers.terrain
	if not is_instance_valid(terrain): return 0
	var nodes: Dictionary = _ui._nodes_by_uid.get(uid,{})
	if not nodes.get("draw_visible",false): return 0
	for plane in terrain.gate_planes:
		var foot: Vector2 = nodes.diamond.position if not gate else nodes.spr.position+Vector2(44,88)
		if foot.distance_squared_to(plane.sill)>140.0*140.0: continue
		var delta: Vector2 = point-plane.sill
		var depth: float = delta.x*plane.incline-delta.y
		var half: float = plane.half_width
		if absf(delta.x)>half+GateArt.PIER_WIDTH or depth<0.0 or depth>GateArt.WALL_PROFILE_HEIGHT: continue
		var aperture: bool = absf(delta.x)<half and depth<plane.passage_height
		if gate:
			if not nodes.has("gate_module") or depth>plane.passage_height+GateArt.LINTEL: return 0
			if not aperture or nodes.gate_module.panel.visible: return 1
			return 0
		var relative: Vector2 = foot-plane.sill
		var behind: float = relative.x*plane.incline-relative.y
		if behind>=0.0:
			if not aperture or behind>=GateArt.WALL_DEPTH: return -1
			for parts in _ui._nodes_by_uid.values():
				if not parts.has("gate_module"): continue
				var door: Node2D = parts.gate_module
				if not door.visible or not door.panel.visible: continue
				if door.to_global((door.aperture[2]+door.aperture[3])*0.5).is_equal_approx(plane.sill): return -1
		var skin: Sprite2D = nodes.get("skin")
		if skin!=null and skin.visible:
			return 2+int(nodes.spr.z_index) if skin.get_rect().has_point(skin.to_local(point)) else -1
	if not gate and nodes.get("shifted",false):
		var skin: Sprite2D=nodes.get("skin")
		if skin!=null and skin.visible:
			if skin.get_rect().has_point(skin.to_local(point)) or point.distance_squared_to(nodes.diamond.position)<=16.0:
				return 2+int(nodes.spr.z_index)
			return -1
	return 0

## Build the lower edges of the visible square foundations. Use the
## occupied diamonds rather than the bounds of roofs, flags or shadows.
func _update_foundations(visible: Array, half_height: float) -> bool:
	var next: Array[Vector3]=[]
	for u: Dictionary in visible:
		if not u.is_building or u.unit in [16,17] or not u.alive or u.die_t>=0.0: continue
		var radius := 2.0*half_height*sqrt(float(u.occupied_cells.size()))
		if radius>0.0:next.append(Vector3(u.ax,u.ay,radius))
	if next==_foundations:return false
	_foundations=next
	return true

func _foundation_clearance(foot: Vector2, room: float) -> float:
	var lift := 0.0
	for base in _foundations:
		var across := absf(foot.x-base.x)
		if across>base.z+room or foot.y>=base.y+room:continue
		var distance := foot.y-base.y+0.5*minf(across,base.z)
		if distance<=-11.0 or distance>=room:continue
		var edge := 1.0-smoothstep(base.z,base.z+room,across)
		lift=maxf(lift,(room-maxf(0.0,distance))*edge*smoothstep(-11.0,0.0,distance))
	return lift

func _passage_anchor(point: Vector2, half_height: float, kind: int) -> Vector2:
	var terrain: Node2D = surface.world_layers.terrain
	if is_instance_valid(terrain):
		var foot := point-Vector2(0,half_height)
		for plane in terrain.gate_planes:
			var delta: Vector2=foot-plane.sill
			var depth: float=delta.x*plane.incline-delta.y
			if depth>=-24.0 and depth<=GateArt.WALL_DEPTH+24.0 and absf(delta.x*plane.incline+delta.y)<=plane.half_width+32.0:
				return plane.floor_anchor(point,half_height,kind)
		var room: Vector2 = preload("res://presentation/battle/world/gate_occlusion.gd").FOOT_ROOM.get(kind,Vector2(8,8))
		var clearance := room.x+EDGE_PAD
		var lift := _foundation_clearance(foot,clearance)
		lift=maxf(lift,terrain._walls.front_clearance(foot,clearance))
		return point+Vector2(0,lift)
	return point

func _mobile_depth(anchor: Vector2, half_height: float) -> Vector2i:
	var terrain: Node2D = surface.world_layers.terrain
	if is_instance_valid(terrain):
		for plane in terrain.gate_planes:
			var depth: Vector2i = plane.mobile_depth(anchor,half_height)
			if depth != Vector2i.ZERO: return depth
	return Vector2i(int(anchor.y),int(anchor.y)-1)

func place_unit(u: Dictionary) -> void:
	var s = unit_nodes(u).get("spr", null)
	if s != null:
		var point:=Vector2(u.ax,u.ay)
		if not u.is_building:point=_passage_anchor(point,_ui.host.queries.tile_hh,int(u.unit))
		point-=Vector2(float(u.w)*0.5,float(u.h))
		if s.position!=point:s.position=point

func capture_motion() -> void:
	var filter = _visible_mobiles if _last_world == _ui.host.queries.status.world_identity() else null
	_ui._motion_previous.clear()
	_ui._gait_previous.clear()
	for unit: Dictionary in _ui.host.queries.unit.motion_views(filter):
		var uid:=int(unit.uid)
		var nodes: Dictionary=_ui._nodes_by_uid.get(int(unit.uid),{})
		# Hidden units have no interpolated pixels; first reveal starts at the
		# current position, just as a newly attached/restored visual does.
		if not bool(unit.is_building) and nodes.get("spr")!=null and nodes.spr.visible:
			var point:=Vector2(float(unit.ax),float(unit.ay));var gait:=float(unit.get("walk_tick",0))
			if _ui._motion_previous.get(uid)!=point:_ui._motion_previous[uid]=point
			if _ui._gait_previous.get(uid)!=gait:_ui._gait_previous[uid]=gait
		else:
			_ui._motion_previous.erase(uid);_ui._gait_previous.erase(uid)

func interpolate_motion(alpha: float) -> void:
	var tile_width: float=_ui.host.queries.tile_w;var half_height: float=_ui.host.queries.tile_hh
	for uid in _moving:
		var nodes: Dictionary = _ui._nodes_by_uid.get(uid, {})
		if nodes.get("spr") == null or not nodes.spr.visible: continue
		var unit: Dictionary = _moving[uid]
		var current:=Vector2(float(unit.ax),float(unit.ay))
		var previous: Vector2=_ui._motion_previous.get(int(unit.uid),current)
		# Embarking, unloading and explicit relocation must snap, not slide through walls.
		var point:=previous.lerp(current,alpha) if previous.distance_squared_to(current)<tile_width*tile_width else current
		var logical := point
		point=_passage_anchor(point,half_height,int(unit.unit))
		nodes.shifted=point!=logical
		var sort_key := _mobile_depth(point,half_height)
		if nodes.get("spr")!=null:
			var sprite_point:=point-Vector2(float(unit.w)*0.5,float(unit.h))
			if nodes.spr.position!=sprite_point:nodes.spr.position=sprite_point
			if nodes.spr.z_index!=sort_key.x:nodes.spr.z_index=sort_key.x
		if nodes.get("diamond")!=null:
			var diamond_point:=point-Vector2(0,half_height)
			if nodes.diamond.position!=diamond_point:nodes.diamond.position=diamond_point
			if nodes.diamond.z_index!=sort_key.y:nodes.diamond.z_index=sort_key.y
		if nodes.get("hbar")!=null:
			var bar_point:=point-Vector2(11,float(unit.h)+9)
			if nodes.hbar.position!=bar_point:nodes.hbar.position=bar_point
		if float(unit.get("die_t",-1)) < 0 and bool(unit.get("moved",false)):
			var now:float=float(unit.get("walk_tick",0))
			var before:float=_ui._gait_previous.get(int(unit.uid),now)
			_apply_mobile_pose(unit,lerpf(before,now,alpha))

func hide_unit(u: Dictionary) -> void:
	var s = unit_nodes(u).get("spr", null)
	if s != null:
		s.visible = false
	var b = unit_nodes(u).get("hbar", null)
	if b != null:
		b.visible = false

func apply_loaded_unit(unit: Dictionary) -> void:
	var nodes := unit_nodes(unit)
	if nodes.get("spr") != null:
		nodes.spr.visible = unit.alive
		nodes.spr.modulate = Color(1,1,1,maxf(0.0,1.0-maxf(0.0,float(unit.die_t))*0.55))
	if not unit.alive and nodes.get("hbar") != null: nodes.hbar.visible = false

func fade_unit(u: Dictionary, alpha: float) -> void:
	var s = unit_nodes(u).get("spr", null)
	if s != null:
		s.modulate = Color(1, 1, 1, alpha)

func set_unit_attached(u: Dictionary, attached: bool) -> void:
	unit_nodes(u).erase("draw_visible")
	var s = unit_nodes(u).get("spr", null)
	if s != null:
		s.visible = not attached
	var d = unit_nodes(u).get("diamond", null)
	if d != null:
		d.visible = false if attached else d.visible
	var hb = unit_nodes(u).get("hbar", null)
	if hb != null and attached:
		hb.visible = false

func _visual_context() -> Dictionary:
	var selected: Dictionary={}
	for unit in _ui.host.queries.unit.selection_views():selected[int(unit.uid)]=true
	var camera=_ui.host.cam;var area:=Rect2();var has_camera: bool=camera!=null
	if has_camera:
		var size: Vector2=surface.get_viewport_rect().size/camera.zoom
		area=Rect2(camera.position-size*0.5,size).grow(128)
	return {"selected":selected,"player":int(_ui.host.queries.player_owner),"buildings":bool(_ui.host.show_buildings),"units":bool(_ui.host.show_units),"sides":_ui.host.sec_visible,"camera":has_camera,"area":area,"halfHeight":float(_ui.host.queries.tile_hh),
		"headquarters":_ui.host.queries.status.headquarters_state()}

func _structure_frame(u: Dictionary, context: Dictionary) -> int:
	var frame := int(u.get("build_frame",0))
	if u.get("site",false): return frame
	if int(u.unit) in [16,17]: return int(bool(u.get("gate_open",false)))
	if int(u.unit) in [0,1] and context.has("headquarters"):
		var state: Dictionary = context.headquarters
		var tier := int(state.levels.get(int(u.owner),0))
		var scaffold := int(state.upgrades.get(int(u.uid),0))
		# Both HQ atlases use complete/scaffold pairs. A new structure still
		# follows the normal construction stages until its builders leave.
		return 2 * scaffold + 1 if scaffold > 0 else 2 * clampi(tier,0,3)
	return frame

func _visible(u: Dictionary, context: Dictionary) -> bool:
	if not bool(context.sides.get(u.owner, true)): return false
	if u.is_building:
		if not context.buildings: return false
	elif not context.units or bool(u.get("attached", false)) or int(u.get("site_inside_uid", -1)) >= 0:
		return false
	if int(u.owner) != context.player:
		if not (bool(u.visible) if u.has("visible") else _ui.host.queries.map.point_visible(Vector2(u.ax,u.ay))): return false
	if not context.camera: return true
	var position := Vector2(float(u.ax) - float(u.w) * 0.5, float(u.ay) - float(u.h))
	return (context.area as Rect2).intersects(Rect2(position, Vector2(u.w, u.h)))

func _hide_culled(nodes: Dictionary) -> void:
	if bool(nodes.get("draw_visible", true)):
		for key in ["spr", "diamond", "hbar"]:
			if nodes.get(key) != null: nodes[key].hide()
	nodes["draw_visible"] = false

func update_visual(u: Dictionary, context: Dictionary = {}) -> void:
	if context.is_empty(): context = _visual_context()
	var nodes := unit_nodes(u)
	nodes.erase("visual_value")
	if not _visible(u, context):
		_drawn.erase(int(u.uid))
		_hide_culled(nodes)
		return
	var value: Dictionary = _ui.host.queries.unit.visual_unit(int(u.uid))
	if not value.is_empty():
		_drawn[int(u.uid)] = true
		_apply_visual(value, nodes, context)

func _apply_visual(u: Dictionary, nodes: Dictionary, context: Dictionary) -> void:
	nodes["draw_visible"] = true
	# A destroyed gate releases its passage immediately. Its closed door
	# must not survive in the last victory frame or cover entering soldiers.
	if nodes.has("gate_module") and float(u.get("die_t", -1)) >= 0:
		_hide_culled(nodes)
		return

	var anchor:=Vector2(u.ax,u.ay)
	if not u.is_building:
		anchor=_passage_anchor(anchor,context.halfHeight,int(u.unit))
		nodes.shifted=anchor!=Vector2(u.ax,u.ay)
	var sort_key := Vector2i(int(u.ay),int(u.ay)-1) if u.is_building else _mobile_depth(anchor,context.halfHeight)
	var spr = nodes.get("spr", null)
	if spr != null:
		spr.visible = true
		if spr.z_index!=sort_key.x:spr.z_index=sort_key.x
	var dia = nodes.get("diamond", null)
	if dia != null:
		dia.visible = context.selected.has(int(u.uid))
		var outline_point:=anchor-Vector2(0,context.halfHeight)
		if not bool(u.is_building) and dia.position!=outline_point:dia.position=outline_point
		if dia.z_index!=sort_key.y:dia.z_index=sort_key.y
		if bool(u.is_building):
			dia.z_index=int(u.ay)-1 # Ground outline is occluded by the building itself.
			var cells: Array=u.get("occupied_cells",[])
			if dia.position!=Vector2.ZERO:dia.position=Vector2.ZERO
			if cells!=dia.get_meta("footprint",[]):
				var outline := PackedVector2Array(u.footprint_outline)
				dia.points=outline;dia.set_meta("footprint",cells.duplicate())
	if float(u.get("die_t",-1)) >= 0:
		var rule = preload("res://simulation/definitions/timing/death_visual.gd")
		var frame: int = rule.frame(u,float(u.die_t))
		if frame >= 0: set_frame(u,frame)
		else: hide_unit(u)
		fade_unit(u,rule.alpha(u,float(u.die_t)))
		if nodes.get("hbar") != null: nodes.hbar.hide()
		if nodes.get("diamond") != null: nodes.diamond.hide()
		return
	if bool(u.is_building):
		set_frame(u, _structure_frame(u,context))
		if nodes.has("gate_module"):
			nodes.skin.visible = false
			nodes.gate_module.visible = not bool(u.get("site",false))
			nodes.gate_module.update_open(bool(u.get("gate_open",false)))
			nodes.gate_interior.visible = bool(u.get("gate_open",false)) and not bool(u.get("site",false))
	elif not bool(u.get("moved",false)) or not bool(context.get("interpolating",false)):
		_apply_mobile_pose(u)
	var hurt: bool = float(u.hp) < float(u.maxhp) - 0.5
	var bar = nodes.get("hbar", null)
	if bar != null:
		bar.visible = hurt
		if hurt:
			var bar_point:=anchor-Vector2(11,float(u.h)+9)
			if not context.get("interpolating",false) or bool(u.is_building):
				if bar.position!=bar_point:bar.position=bar_point
			var r: float = clampf(float(u.hp) / float(u.maxhp), 0.0, 1.0)
			var fill = nodes.get("hfill", null)
			if fill != null and nodes.get("health_ratio")!=r:
				fill.size = Vector2(20.0 * r, 2)
				fill.color = Color(1.0 - r * 0.8, r * 0.9 + 0.1, 0.15)
				nodes["health_ratio"]=r

const POSE_CLIPS := ["turn","act1","act2","act3","walk"]
# CB.EXE 44245C and 4427A5 leave the direction slot unshifted for gold (3).
const CARRY_POSE_CLIPS := {"wood":1,"stone":2,"gold":0,"food":3}
func mobile_pose(u: Dictionary, gait_tick := -1.0) -> Dictionary:
	var pose:=_pose_components(u,gait_tick)
	return {"clip":POSE_CLIPS[pose.x],"direction":pose.y,"step":pose.z}

func _pose_components(u: Dictionary, gait_tick: float) -> Vector3i:
	var moving := bool(u.get("moved",false))
	var action: bool = not moving and (u.state == "repair" or (u.state == "attack" and u.get("action_kind","") == "attack"))
	var carrying := int(u.unit)==30 and float(u.get("carry",0))>0 and not action
	var direction := ViewMath.sprite_direction(int(u.get("move_facing",u.dir)))
	# Historical clip labels are misleading: turn is the gait row; walk is the
	# combat action row (the general visibly swings his weapon in those frames).
	var clip := 0
	var step := 0
	if moving:
		step = floori((float(u.get("walk_tick", 0)) if gait_tick<0 else gait_tick)/FRAME_TICKS)
	if carrying:
		clip=int(CARRY_POSE_CLIPS.get(str(u.get("carry_kind","")),2))
		if not moving:step=0
	if action:
		clip=4;step=int(u.get("action_phase",0));direction=ViewMath.sprite_direction(int(u.dir))
	return Vector3i(clip,direction,step)

func _apply_mobile_pose(u: Dictionary, gait_tick := -1.0) -> void:
	var pose:=_pose_components(u,gait_tick)
	var frame:=ViewMath.clip_frame(u,str(POSE_CLIPS[pose.x]),pose.y,pose.z)
	if frame<0:frame=ViewMath.clip_frame(u,"turn",pose.y,0)
	if frame<0:frame=ViewMath.clip_frame(u,"walk",pose.y,0)
	set_frame(u,frame if frame>=0 else 0)

func set_frame(u: Dictionary, f: int) -> void:
	var nodes:=unit_nodes(u)
	if f < 0 or int(u.count) <= 0:
		return
	var rubble: bool = u.is_building and float(u.die_t) >= 0 and int(u.unit) not in [16,17]
	if not rubble: f = f % int(u.count)
	if nodes.get("frame",-1)==f and nodes.get("rubble",false)==rubble:return
	nodes["rubble"] = rubble
	var spr = nodes.get("spr", null)
	var skin: Sprite2D = nodes.get("skin", null)
	if skin != null:
		# 完整图集逐帧切换；早期单帧重绘仍只覆盖完成态。
		var use_skin: bool = bool(_ui.host.remaster_art.update_skin(skin, f, bool(u.is_building), float(u.die_t)))
		if spr != null:
			spr.self_modulate = Color(1, 1, 1, 0 if use_skin else 1)
			if not use_skin and spr.texture == null:
				spr.texture = _sheet(str(nodes.source_sheet))
	nodes["frame"] = f
	if spr != null and not rubble:
		spr.region_rect = ViewMath.frame_rect(u, f)

func unit_nodes(u: Dictionary) -> Dictionary:
	var uid := int(u.uid)
	if not _ui._nodes_by_uid.has(uid): _ui._nodes_by_uid[uid] = {}
	return _ui._nodes_by_uid[uid]
