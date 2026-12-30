extends Object
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
## interaction paths: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
const RangeGrid = preload("res://simulation/navigation/range_grid.gd")
const Footprint = preload("res://simulation/navigation/unit_footprint.gd")
var battle: State
var _dep_command_groups: Object
var _dep_movement: Object
var _dep_spatial_index: Object

func _init(data: State) -> void:
	battle = data

func _interaction_path(u: Dictionary, obj: Dictionary, reach: float) -> Array:
	if _dist_to_obj(u, obj) <= reach: return [Vector2(u.ax, u.ay)]
	var c := _nav.cell_of_px(float(obj.ax), float(obj.ay) - float(obj.h) * 0.25)
	var rx := ceili((float(obj.w) * 0.5 + reach) / battle.tile_w) + 1
	var ry := ceili((float(obj.h) + reach) / battle.tile_hh) + 1
	var candidates: Array = []
	for x in range(maxi(0, c.x - rx), mini(int(battle.map_data.rows), c.x + rx + 1)):
		for y in range(maxi(0, c.y - ry), mini(int(battle.map_data.cols), c.y + ry + 1)):
			var cell := Vector2i(x, y)
			if _nav.is_solid(cell): continue
			# 落脚点不能是别的单位（含目标船体）的占格；否则会反复寻到同一个“终点被占”，
			# 例如运输船 4 格占位时，离包围盒最近的格可能正落在船体里。
			if not _dep_spatial_index._cell_unit(cell, int(u.get("uid", -1)), -1).is_empty(): continue
			var point := _nav.anchor_of(x, y)
			if _dist_to_obj({"ax": point.x, "ay": point.y}, obj) <= reach - 6.0: candidates.append(point)
	var origin := Vector2(u.ax, u.ay)
	candidates.sort_custom(func(a, b): return origin.distance_squared_to(a) < origin.distance_squared_to(b))
	for point in candidates:
		var path: Array = _dep_movement._path_to(u, point, true)
		if path.is_empty():
			continue
		# 精确终点可能被吸附/最后一段不通，路径停在半路（例如大船体旁的陆地格）。
		# 只有**路径实际终点**也能进入交互距离时才算成功，否则换下一个候选。
		var last: Vector2 = path[path.size() - 1]
		if _dist_to_obj({"ax": last.x, "ay": last.y}, obj) <= reach:
			return path
	return []

func _dist_to_obj(u: Dictionary, o: Dictionary) -> float:
	var hw := float(o.w) * 0.5
	var hh := float(o.h) * 0.5
	var cx := float(o.ax)
	var cy := float(o.ay) - hh          # 身体中心
	var dx: float = maxf(0.0, absf(float(u.ax) - cx) - hw)
	var dy: float = maxf(0.0, absf(float(u.ay) - cy) - hh)
	return sqrt(dx * dx + dy * dy)

func _footprint_cells(o: Dictionary) -> Array:
	var occupied: Array = o.get("occupied_cells", [])
	if not occupied.is_empty():
		return occupied
	var c: Vector2i = _dep_spatial_index._unit_cell(o)
	if bool(o.get("decor", false)):
		return [c]
	if not bool(o.get("is_building", false)):
		# CONF-20：士兵/工人/武将/船按兵种占格档取形状（档 0 仍是单格）。
		# R13：按（uid, 锚点格, 兵种）缓存形状，避免每次防叠查询都重建数组。
		var uid := int(o.get("uid", -1))
		var unit_id := int(o.get("unit", -1))
		if uid >= 0:
			var cached: Dictionary = battle._foot_cache.get(uid, {})
			if not cached.is_empty() and cached.anchor == c and int(cached.unit) == unit_id:
				return cached.cells
			var shaped: Array = preload("res://simulation/navigation/unit_footprint.gd").shape(unit_id, c)
			battle._foot_cache[uid] = {"anchor": c, "unit": unit_id, "cells": shaped}
			return shaped
		return preload("res://simulation/navigation/unit_footprint.gd").shape(unit_id, c)
	var w := float(o.get("w", 44.0))
	# CONF-20 / R02: share the original type's square with placement and load.
	var fp: Array = _nav.building_footprint(int(o.get("unit", -1)), Vector2(float(o.ax), float(o.ay)), w)
	return fp if not fp.is_empty() else [c]

func _edge_cell_distance(u: Dictionary, o: Dictionary) -> int:
	var uc := _nav.cell_of_px(float(u.ax), float(u.ay))
	var best := 0x3fffffff
	for raw in _footprint_cells(o):
		var c: Vector2i = raw
		best = mini(best, maxi(absi(uc.x - c.x), absi(uc.y - c.y)))
	return best

func _deposit_ready(u: Dictionary, o: Dictionary) -> bool:
	return _edge_cell_distance(u, o) == Config.EDGE_DISTANCE and _dist_to_obj(u, o) <= Config.DEPOSIT_EDGE_PX

func _edge_neighbors(o: Dictionary, exclude_uid := -1, require_free := false, owner := -1) -> Array:
	var out: Array = []
	var seen := {}
	var foot := {}
	for raw in _footprint_cells(o):
		foot[raw] = true
	for raw in _footprint_cells(o):
		var c: Vector2i = raw
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var n := Vector2i(c.x + dx, c.y + dy)
				if n.x < 0 or n.y < 0 or n.x >= int(battle.map_data.rows) or n.y >= int(battle.map_data.cols): continue
				if foot.has(n) or seen.has(n) or _nav.is_solid_for_order(n,owner): continue
				if (exclude_uid >= 0 or require_free) and not _dep_spatial_index._cell_unit(n, exclude_uid).is_empty(): continue
				seen[n] = true
				out.append(n)
	return out

## CB 424E02: compare each source cell to the first ring of occupied
## target cells. Keep the wall check on this contact, not the anchor ray.
func _melee_contact(sources: Array, targets: Array, layer: int) -> bool:
	var rows := int(battle.map_data.rows)
	var cols := int(battle.map_data.cols)
	var ignore := {}
	for source: Vector2i in sources:
		if not RangeGrid.in_bounds(source,rows,cols): continue
		for target: Vector2i in targets:
			if RangeGrid.distance(source,target) != 1 or not RangeGrid.in_bounds(target,rows,cols): continue
			if ignore.is_empty():
				for cell in sources: ignore[cell] = true
				for cell in targets: ignore[cell] = true
			if _nav.contact_clear(_nav.anchor_of(source.x,source.y),_nav.anchor_of(target.x,target.y),ignore,layer):
				return true
	return false

## Invert the attacker's footprint: any body cell can be the one adjacent
## to the target. Offsets share y across both tables; x uses anchor parity.
func _melee_anchors(targets: Array, cls: int) -> Array:
	var rows := int(battle.map_data.rows)
	var cols := int(battle.map_data.cols)
	var even := Footprint.offsets(cls,0)
	var odd := Footprint.offsets(cls,1)
	var anchors := {}
	for target: Vector2i in targets:
		if not RangeGrid.in_bounds(target,rows,cols): continue
		for cell: Vector2i in RangeGrid.ring(target,1):
			if cell in targets or not RangeGrid.in_bounds(cell,rows,cols): continue
			for i in even.size():
				var offset: Vector2i = odd[i] if (cell.y-even[i].y)&1 else even[i]
				anchors[cell-offset] = true
	return anchors.keys()

## Derive claims from live paths, so a cancelled order, dead unit or restored
## world never leaves a reservation behind. A horse needs its entire footprint.
func _gate_claims(u: Dictionary, gate: Dictionary) -> Dictionary:
	var claims := {}
	for other: Dictionary in battle.units:
		if other.is_building or other.owner != u.owner or other.uid == u.uid or other.state != "attack": continue
		if not other.alive or other.die_t >= 0 or other.path.is_empty() or other.get("attached",false): continue
		if not is_same(other.target,gate) and not is_same(other.target,u.target) and int(other.get("attack_gate_uid",-1)) != int(gate.uid): continue
		var dest: Vector2 = other.path.back()
		for cell in Footprint.shape(int(other.unit),_nav.cell_of_px(dest.x,dest.y)):
			claims[cell] = true
	return claims

## Once the front is occupied, form short ranks behind reachable contact
## cells. Never expand the attack footprint. A stationary unit already in
## this rank has no reason to shuffle sideways while it waits.
func _gate_queue_path(u: Dictionary, targets: Array, front: Array, claims: Dictionary) -> Array:
	var kind := int(u.unit)
	var cls := Footprint.class_of(kind)
	var own: Vector2i = _dep_spatial_index._unit_cell(u)
	var origin := Vector2(u.ax,u.ay)
	var seen := {}
	for cell in targets: seen[cell] = true
	for cell in front: seen[cell] = true
	for rank in 5:
		var next := []
		for cell: Vector2i in front:
			for delta: Vector2i in RangeGrid.offsets(cell.y,1):
				var point := cell + delta
				if seen.has(point): continue
				seen[point] = true
				if point == own: return []
				if not _nav._in_bounds(point) or _nav.is_solid(point): continue
				next.append(point)
		next.sort_custom(func(a: Vector2i,b: Vector2i):
			var x := origin.distance_squared_to(_nav.anchor_of(a.x,a.y))
			var y := origin.distance_squared_to(_nav.anchor_of(b.x,b.y))
			return a < b if x == y else x < y)
		for cell: Vector2i in next:
			if claims.has(cell) or not _dep_spatial_index._unit_placement_free(cell,kind,0,int(u.uid)): continue
			if Footprint.shape(kind,cell).any(func(p):return claims.has(p) or p in targets):continue
			if _nav.paths.known_disconnected(own,cell,0,cls,int(u.owner)):continue
			var point := _nav.anchor_of(cell.x,cell.y)
			var path: Array = _dep_movement._path_to(u,point,true)
			if not path.is_empty() and _nav.cell_of_px(path.back().x,path.back().y)==cell:return path
		front = next
	return []

func _melee_attack_path(u: Dictionary, target: Dictionary) -> Array:
	var targets := _footprint_cells(target)
	var kind := int(u.unit)
	var layer: int = _dep_command_groups._nav_layer(u)
	var origin := Vector2(u.ax,u.ay)
	var own: Vector2i = _dep_spatial_index._unit_cell(u)
	var cls := Footprint.class_of(kind)
	var candidates := _melee_anchors(targets,cls)
	var siege: bool = layer == 0 and int(target.unit) in Config.GATE_TYPES and not target.get("gate_open",false)
	var claims := _gate_claims(u,target) if siege else {}
	var front := []
	candidates.sort_custom(func(a: Vector2i,b: Vector2i):
		var d1 := origin.distance_squared_to(_nav.anchor_of(a.x,a.y))
		var d2 := origin.distance_squared_to(_nav.anchor_of(b.x,b.y))
		return a < b if d1 == d2 else d1 < d2)
	for cell: Vector2i in candidates:
		if siege:
			if not _nav._anchor_fits(cell,layer,cls):continue
			if not _melee_contact(Footprint.shape(kind,cell),targets,layer):continue
			front.append(cell)
		if not _dep_spatial_index._unit_placement_free(cell,kind,layer,int(u.uid)): continue
		if _nav.paths.known_disconnected(own,cell,layer,cls,int(u.owner)):continue
		var body := Footprint.shape(kind,cell)
		if body.any(func(c): return c in targets or claims.has(c)) or (not siege and not _melee_contact(body,targets,layer)): continue
		var point := _nav.anchor_of(cell.x,cell.y)
		if origin.is_equal_approx(point): continue
		var path: Array = _dep_movement._path_to(u,point,true)
		if not path.is_empty() and _nav.cell_of_px(path.back().x,path.back().y) == cell: return path
	if siege and not front.is_empty(): return _gate_queue_path(u,targets,front,claims)
	return []

func _edge_interaction_path(u: Dictionary, o: Dictionary, reserved := {}, max_body := -1.0) -> Array:
	var ucell: Vector2i = _dep_spatial_index._unit_cell(u)
	if _edge_cell_distance(u, o) == Config.EDGE_DISTANCE and not reserved.has(ucell) \
			and (max_body < 0.0 or _dist_to_obj(u, o) <= max_body):
		return [Vector2(u.ax, u.ay)]
	var origin := Vector2(float(u.ax), float(u.ay))
	var candidates := _edge_neighbors(o, int(u.uid), false, int(u.owner))
	candidates.sort_custom(func(a, b): return origin.distance_squared_to(_nav.anchor_of(a.x, a.y)) < origin.distance_squared_to(_nav.anchor_of(b.x, b.y)))
	for c in candidates:
		if reserved.has(c): continue
		var point := _nav.anchor_of(c.x, c.y)
		if max_body >= 0.0 and _dist_to_obj({"ax": point.x, "ay": point.y}, o) > max_body: continue
		var path: Array = _dep_movement._path_to(u, point, true)

		if not path.is_empty() and _nav.cell_of_px(path.back().x, path.back().y) == c: return path
	return []

func _edge_point(o: Dictionary, from_px := Vector2.ZERO, max_body := -1.0, exclude_uid := -1) -> Vector2:
	var cells := _edge_neighbors(o, exclude_uid, true)
	if cells.is_empty(): return Vector2(float(o.ax), float(o.ay))
	var origin := from_px
	if origin == Vector2.ZERO:
		origin = Vector2(float(o.ax), float(o.ay))
	cells.sort_custom(func(a, b): return origin.distance_squared_to(_nav.anchor_of(a.x, a.y)) < origin.distance_squared_to(_nav.anchor_of(b.x, b.y)))
	for c in cells:
		var p := _nav.anchor_of(c.x, c.y)
		if max_body >= 0.0 and _dist_to_obj({"ax": p.x, "ay": p.y}, o) > max_body: continue
		return p
	return Vector2(float(o.ax), float(o.ay))

func bind_dependencies(world: Object) -> void:
	_dep_command_groups = world.command_groups
	_dep_movement = world.movement
	_dep_spatial_index = world.spatial_index
	_nav = world.nav
