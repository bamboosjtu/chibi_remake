extends Object
const CommandState = preload("res://simulation/commands/command_state.gd")
const UnitPosition = preload("res://simulation/navigation/unit_position.gd")
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
## movement: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
var battle: State
var _dep_abilities: Object
var _dep_battle_simulation: Object
var _dep_command_groups: Object
var _dep_interaction_paths: Object
var _dep_spatial_index: Object
var _fire_fields: RefCounted
const Footprint = preload("res://simulation/navigation/unit_footprint.gd")
const Grid = preload("res://simulation/navigation/range_grid.gd")
const BLOCKED_ROUTE_BUDGET := 6
var blocked_route_queries := 0

func _init(data: State) -> void:
	battle = data

func _cell_of_px(px: float, py: float) -> Vector2i:
	return _nav.cell_of_px(px, py)

func _anchor_of(a: int, b: int) -> Vector2:
	return _nav.anchor_of(a, b)

func _near_walkable(c: Vector2i) -> Vector2i:
	return _nav.near_walkable(c)

func _path_to(u: Dictionary, target_px: Vector2, exact: bool) -> Array:
	var layer: int = _dep_command_groups._nav_layer(u)
	var start_cell: Vector2i = _dep_spatial_index._unit_cell(u)
	var target_cell := _nav.cell_of_px(target_px.x, target_px.y)
	var hazards: Array = _fire_fields.burning.keys()
	var avoid := hazards.duplicate()
	for other in _dep_spatial_index.nearby_units(start_cell,target_cell,12,layer):
		if other == null or not bool(other.get("alive", false)) or float(other.get("die_t", -1)) >= 0.0: continue
		if bool(other.get("is_building", false)) or bool(other.get("attached", false)) or int(other.get("site_inside_uid", -1)) >= 0: continue
		if int(other.get("uid", -1)) == int(u.get("uid", -1)): continue
		if _dep_command_groups._nav_layer(other) != layer: continue
		var oc: Vector2i = _dep_spatial_index._unit_cell(other)
		# 只避让起点/终点附近的单位：远处单位既不影响本段路径，也会把 A* 临时挖出大量洞。
		if maxi(absi(oc.x - start_cell.x), absi(oc.y - start_cell.y)) > 12 \
				and maxi(absi(oc.x - target_cell.x), absi(oc.y - target_cell.y)) > 12:
			continue
		for raw in _dep_interaction_paths._footprint_cells(other):
			var fc: Vector2i = raw
			if maxi(absi(fc.x - start_cell.x), absi(fc.y - start_cell.y)) > 12 \
					and maxi(absi(fc.x - target_cell.x), absi(fc.y - target_cell.y)) > 12:
				continue
			avoid.append(fc)
	# R04：把单位占格档交给导航，A* 只规划整块身体放得下的锚点。
	var path := _nav.find_path_avoiding(Vector2(u.ax, u.ay), target_px, exact, avoid, layer, int(u.owner), int(u.get("unit", -1)))
	# Crowds may disperse, but even the fallback must route around fire.
	if path.is_empty():
		path = _nav.find_path_avoiding(Vector2(u.ax, u.ay), target_px, exact, hazards, layer, int(u.owner), int(u.get("unit", -1)))
	return path

func _burning(cell: Vector2i, cls: int) -> bool:
	if _fire_fields.burning.is_empty(): return false
	for offset: Vector2i in Footprint.offsets(cls,cell.y):
		if _fire_fields.burning.has(cell + offset): return true
	return false

## Use a normal, saved movement order. A body already in fire may cross
## burning cells on the way out, but cannot re-enter after reaching safety.
func escape_fire(u: Dictionary) -> void:
	var cls := Footprint.class_of(int(u.unit))
	if u.state == "move" and u.path.size() == 1 and not _burning(Grid.cell(u.path.back()),cls):
		if Vector2(u.ax,u.ay).distance_to(u.path.back()) <= battle.tile_w: return
	var layer: int = _dep_command_groups._nav_layer(u)
	var origin := Vector2(u.ax,u.ay)
	var start := Grid.cell(origin)
	for radius in range(1,9):
		var best := Vector2.INF
		for cell: Vector2i in Grid.ring(start,radius):
			if _burning(cell,cls) or not _dep_spatial_index._unit_placement_free(cell,int(u.unit),layer,int(u.uid)): continue
			var point := _nav.anchor_of(cell.x,cell.y)
			if origin.distance_squared_to(point) >= origin.distance_squared_to(best): continue
			if _nav._segment_clear_for(origin,point,layer,cls): best = point
		if not best.is_finite(): continue
		_dep_command_groups._cancel_unit_command(u)
		u.state = "move"
		u.path = [best]
		return

## A foundation may have appeared after a route was issued. Recheck the
## final off-centre point, including when two waypoints fall in one tick.
func _check_destination(u: Dictionary, cell: Vector2i, cls: int) -> Vector2:
	if _nav.overlaps_building_edge(u.path[u.pi],cell,cls):
		u.path[u.pi] = _nav.anchor_of(cell.x,cell.y)
	return u.path[u.pi]

func _interrupt_step(u: Dictionary) -> void:
	var destination: Vector2 = u.path.back()
	u.path = []
	u.pi = 0
	u.blocked_n = int(u.get("blocked_n",0)) + 1
	if u.state == "move" and u.blocked_n <= 2: u.repath_to = destination
	if u.state == "attack": u.repath = 0.15

func _follow(u: Dictionary, delta: float) -> bool:
	if u.path.is_empty():
		return true
	if int(u.pi) < 0 or int(u.pi) >= u.path.size():
		u.path.clear(); u.pi = 0
		return true
	# REQ-003：世界在路径生成后会变化（建筑落成/拆除、地形事件、门被毁）——
	# 提交位移前校验**当前段**仍通行（segment_clear_from 跳过自己脚下的格）。
	# 被堵：清路、停下，返回 **false**（≠"走完了"）——move 分支靠这个保住订单，
	# 下一 tick 按新世界重寻路；攻击/采集/运货分支本来就会在路径为空时自愈重寻路。
	var unit_cls := preload("res://simulation/navigation/unit_footprint.gd").class_of(int(u.get("unit", -1)))
	var cur_wp: Vector2 = u.path[u.pi]
	var final_waypoint: bool = int(u.pi) >= u.path.size() - 1
	# 终点检查所有部队。途中允许穿过友军，每段提交位移前仍检查敌军和新火格。
	var next_cell := _nav.cell_of_px(cur_wp.x, cur_wp.y)
	if final_waypoint: cur_wp = _check_destination(u,next_cell,unit_cls)
	if final_waypoint and not _dep_spatial_index._unit_placement_free(next_cell, int(u.get("unit", -1)), _dep_command_groups._nav_layer(u), int(u.uid)):
		# R14：终点被占时不能悄然丢单。行军改停到附近合法空格；其余状态保持原命令，
		# 由各自分支在下一 tick 重新找落脚点。
		return _replan_blocked_destination(u, cur_wp)
	var layer: int = _dep_command_groups._nav_layer(u)
	var position:=Vector2(float(u.ax),float(u.ay))
	var travel: float=Config.SPEED*_dep_abilities._spd_mult(u)*delta
	var probe:=position.move_toward(cur_wp,travel)
	var segment_ok := _nav.segment_clear_from(position, probe, layer) if unit_cls <= 0 \
			else _nav.body_segment_clear_from(position, probe, layer, unit_cls)
	if not segment_ok:
		# 等距格心之间的直线可能从第三个格角擦过；A* 只保证“相邻格连通”，
		# 不保证像素采样不碰角。单格单位在目标格本身可走时放行；多格单位
		# 的整块扫掠失败一律按动态阻挡处理（R04：身体不得穿越非法占格）。
		var target_cell := _nav.cell_of_px(probe.x, probe.y)
		if unit_cls > 0 or _nav.is_solid(target_cell, layer):
			var dest: Vector2 = u.path[u.path.size() - 1]   # 最后一个路点 = 本单目的地
			u.path = []
			u.pi = 0
			u["repath"] = 0.8
			u["blocked_n"] = int(u.get("blocked_n", 0)) + 1
			if u.state == "move" and int(u["blocked_n"]) <= 2:
				u["repath_to"] = dest    # 停下并请求重寻路；连续 3 次被堵（见下）才弃单
			return false
	var remaining: float=travel
	# Spend the complete tick distance, including across short/duplicate waypoints.
	# The old 6px early arrival discarded distance and paused at every grid corner.
	while not u.path.is_empty() and remaining>0.00001:
		var waypoint: Vector2=u.path[u.pi]
		var offset:=waypoint-Vector2(float(u.ax),float(u.ay))
		var distance:=offset.length()
		if distance>0.00001:
			var step:=minf(remaining,distance)
			var point:=Vector2(float(u.ax),float(u.ay))+offset*(step/distance)
			var cell := _nav.cell_of_px(point.x,point.y)
			if (_burning(cell,unit_cls) and not _fire_fields.exposed(u)) or _dep_spatial_index.hostile_contact(u,point,cell,layer):
				_interrupt_step(u)
				return false
			UnitPosition.place_pixels(u, point.x, point.y)
			UnitPosition.place_cell(u, cell.x, cell.y)
			u.dir=int(round(offset.angle()/(PI/4.0)))&7
			u.moved=true;u.blocked_n=0;u.erase("blocked_cursor")
			remaining-=step;_dep_battle_simulation._place_unit(u)
			if step<distance-0.00001:return false
		u.pi+=1
		if u.pi>=u.path.size():
			u.path=[];u.pi=0;return true
		# Validate the next segment before crossing a corner within this tick.
		var next: Vector2=u.path[u.pi]
		if int(u.pi)==u.path.size()-1:
			next_cell = _nav.cell_of_px(next.x,next.y)
			next = _check_destination(u,next_cell,unit_cls)
			if not _dep_spatial_index._unit_placement_free(next_cell,int(u.unit),layer,int(u.uid)):
				return _replan_blocked_destination(u,next)
		position=Vector2(float(u.ax),float(u.ay))
		probe=position.move_toward(next,remaining)
		var clear: bool=_nav.segment_clear_from(position,probe,layer) if unit_cls<=0 else _nav.body_segment_clear_from(position,probe,layer,unit_cls)
		if not clear:return false
	return false

func _replan_blocked_destination(u: Dictionary, dest_px: Vector2) -> bool:
	var state := str(u.get("state", ""))
	var layer: int = _dep_command_groups._nav_layer(u)
	var uid := int(u.get("uid", -1))
	var unit_id := int(u.get("unit", -1))
	if state == "move":
		var dest_cell := _nav.cell_of_px(dest_px.x, dest_px.y)
		# A crew member can cross its own building anchor while walking to the edge.
		# A normal move can choose a nearby cell, but a foundation needs this exact one.
		if u.has("planned_build") and int(u.get("blocked_n", 0)) < Config.SIM_HZ:
			var plan: Dictionary = u.planned_build
			if Vector2i(int(plan.a), int(plan.b)) == dest_cell:
				var crossing: Dictionary = _dep_spatial_index._cell_unit(dest_cell, uid, layer)
				if int(crossing.get("build_leader", -1)) == uid and crossing.state == "move" and not crossing.path.is_empty():
					u["blocked_n"] = int(u.get("blocked_n", 0)) + 1
					return false
		var cursor := int(u.get("blocked_cursor", 0))
		var candidate := 0
		var queries := 0
		for r in range(1, 4):
			for dx in range(-r, r + 1):
				for dy in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) != r:
						continue
					candidate += 1
					if candidate <= cursor: continue
					var c := Vector2i(clampi(dest_cell.x + dx, 0, int(battle.map_data.rows) - 1),
						clampi(dest_cell.y + dy, 0, int(battle.map_data.cols) - 1))
					if c == dest_cell or not _dep_spatial_index._unit_placement_free(c, unit_id, layer, uid):
						continue
					if queries >= BLOCKED_ROUTE_BUDGET:
						# Keep the blocked final waypoint. Resume this deterministic
						# search next tick without re-querying the original destination.
						u["blocked_cursor"] = candidate - 1
						return false
					var p := _nav.anchor_of(c.x, c.y)
					queries += 1
					blocked_route_queries += 1
					var path := _path_to(u, p, true)
					if path.is_empty():
						continue
					u.path = path
					u.pi = 0
					u["blocked_n"] = 0
					u.erase("blocked_cursor")
					u.erase("repath_to")
					return false
		u.erase("blocked_cursor")
		u.path = []
		u.pi = 0
		u["blocked_n"] = int(u.get("blocked_n", 0)) + 1
		if int(u["blocked_n"]) >= 8:
			u.state = "idle"
			u.erase("repath_to")
			_effects.feedback("目的地被占用，部队已停下")
		else:
			u["repath_to"] = dest_px
		return false
	# 采集/交付/施工/攻击等：落脚点由各自分支下一 tick 重新计算。
	u.path = []
	u.pi = 0
	u["blocked_n"] = int(u.get("blocked_n", 0)) + 1
	return false

func _resolve_navigation_overlaps() -> void:
	# 旧关卡的单格建筑占用可能与新的地面占地重叠，统一迁移到最近合法锚点。
	# 水军按**水面层**判合法（船本来就停在水上，用陆地层会把它们全搬到岸上）。
	# 读档恢复必须保持存档位置：这里只处理**锚点**被占地压住的情况（旧档把工人/
	# 单位包进建筑）。整块身体的合法性由寻路/移动提交（R04）保证，不在读档时改写坐标。
	for u in battle.units:
		if u.is_building or not u.alive or float(u.get("die_t", -1)) >= 0.0 or int(u.get("site_inside_uid", -1)) >= 0:
			continue
		var layer: int = _dep_command_groups._nav_layer(u)
		var cell := _nav.cell_of_px(u.ax, u.ay)
		if not _nav.is_solid(cell, layer):
			continue
		var safe := _nav.near_walkable(cell, layer)
		if _nav.is_solid(safe, layer):
			continue
		var point := _nav.anchor_of(safe.x, safe.y)
		UnitPosition.place_pixels(u, point.x, point.y); UnitPosition.place_cell(u, safe.x, safe.y)
		_dep_battle_simulation._place_unit(u)

func _march_destination(unit: Dictionary, target: Vector2, reserved: Dictionary) -> Vector2:
	var origin:=_nav.cell_of_px(target.x,target.y)
	for radius in range(7):
		for dx in range(-radius,radius+1):
			for dy in range(-radius,radius+1):
				if maxi(absi(dx),absi(dy))!=radius:continue
				var cell:=origin+Vector2i(dx,dy)
				if not _dep_spatial_index._unit_placement_free(cell,int(unit.unit),_dep_command_groups._nav_layer(unit),int(unit.uid)):continue
				var cells:=preload("res://simulation/navigation/unit_footprint.gd").shape(int(unit.unit),cell)
				if cells.any(func(c):return reserved.has(c)):continue
				for c in cells:reserved[c]=true
				return target if radius==0 else _nav.anchor_of(cell.x,cell.y)
	return target

func _anchor_of_cell(cell: Vector2i) -> Vector2:
	return _anchor_of(clampi(cell.x, 0, int(battle.map_data.rows) - 1), clampi(cell.y, 0, int(battle.map_data.cols) - 1))

func _move_unit_to_cell(u: Dictionary, cell: Vector2i) -> bool:
	var c := Vector2i(clampi(cell.x, 0, int(battle.map_data.rows) - 1), clampi(cell.y, 0, int(battle.map_data.cols) - 1))
	var path := _path_to(u, _anchor_of_cell(c), true)
	if path.is_empty():
		var near := _nav.near_walkable(c)
		if not _nav.is_solid(near):
			path = _path_to(u, _anchor_of_cell(near), true)
	if path.is_empty():
		return false
	_dep_command_groups._cancel_unit_command(u)
	CommandState.set_hold(u, false)
	u["state"] = "move"
	u["path"] = path
	u["pi"] = 0
	return true

func bind_dependencies(world: Object) -> void:
	_dep_abilities = world.abilities
	_dep_battle_simulation = world.battle_simulation
	_dep_command_groups = world.command_groups
	_dep_interaction_paths = world.interaction_paths
	_dep_spatial_index = world.spatial_index
	_fire_fields = world.fire_fields
	_effects = world.effects
	_nav = world.nav


func step_action(u: Dictionary, delta: float) -> void:
	# REQ-003：行军被新占地截断 → 按**新世界**重寻路（A* 已反映新占地）。
	# 绕得开就继续走向原目的地；绕不开（目的地不可达）才弃单转 idle。
	# 连续被堵却一步都没走出去（blocked_n>2，见 _follow）同样弃单 —— 不会原地无限重试。
	if u.path.is_empty() and u.has("repath_to"):
		var dest: Vector2 = u["repath_to"]
		u.erase("repath_to")
		u.path = _path_to(u, dest, true)
		u.pi = 0
		if u.path.is_empty():
			u.state = "idle"
	if _follow(u, delta):
		u.state = "idle"
