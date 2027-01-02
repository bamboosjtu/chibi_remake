extends Object
const UnitMotion = preload("res://simulation/movement/unit_motion.gd")
const IndexState = preload("res://simulation/navigation/index_state.gd")
const UnitLifecycle = preload("res://simulation/units/unit_lifecycle.gd")
const CommandState = preload("res://simulation/commands/command_state.gd")
const WorkState = preload("res://simulation/construction/work_state.gd")
const UnitPath = preload("res://simulation/movement/unit_path.gd")
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
var _economy: RefCounted
var _construction: RefCounted
const Balance = preload("res://simulation/definitions/balance_rules.gd")
## construction orders: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
var battle: State
var _dep_ai_economy: Object
var _dep_battle_simulation: Object
var _dep_combat: Object
var _dep_command_groups: Object
var _dep_entity_factory: Object
var _dep_harvest_orders: Object
var _dep_interaction_paths: Object
var _dep_movement: Object
var _dep_officer_teams: Object
var _dep_production: Object
var _dep_spatial_index: Object
var _dep_technology: Object

func _init(data: State) -> void:
	battle = data

func building_block_reason(bid: int, owner: int = -1) -> String:
	if owner < 0: owner = battle.player_owner
	var kind := bid - bid % 2 if bid < 20 else bid
	if kind not in Config.BUILD_MENU_KINDS: return "此建筑不可建造"
	if owner == battle.player_owner and battle.cheat_build_any: return ""
	# Player menu masks (CB 428810, 418916..418A50). The CPU build planner
	# uses a separate admission path. Do not give the human AI-only options.
	var prerequisites := {23:[[0,1]],12:[[10,11]],14:[[4,5]],18:[[4,5]],6:[[10,11],[4,5]]}
	if owner == battle.player_owner:
		if kind == 16: return "城门由地图预置"
		if kind in [8,20] and _dep_technology.production_level(owner) < 1: return "需先将帅帐升级至二级"
		prerequisites[6] = [[10,11],[2,3]]
		prerequisites[14] = [[10,11],[4,5]]
		prerequisites[8] = [[10,11],[4,5],[2,3]]
		prerequisites[20] = [[10,11],[4,5]]
	var names := {0:"帅帐",10:"粮仓",4:"木材场",2:"武器库"}
	var missing := PackedStringArray()
	for need in prerequisites.get(kind,[]):
		var found := false
		for building in battle.units:
			if building.alive and building.die_t<0 and int(building.owner)==owner and not building.get("site",false) and int(building.unit) in need:
				found=true;break
		if not found: missing.append(names[int(need[0])])
	if not missing.is_empty(): return "需先建成"+"、".join(missing)
	return ""

func _order_repair(target: Dictionary, actors = null, owner := -1) -> int:
	if owner < 0: owner = battle.player_owner
	var human := owner == battle.player_owner
	if bool(target.get("site", false)):
		return _order_build(target, actors) if human else 0
	if target.is_empty() or not bool(target.get("alive", false)) or float(target.get("die_t", -1)) >= 0 or bool(target.get("attached", false)) or int(target.get("owner", -1)) != owner:
		if human: _effects.feedback("修理对象必须是我方单位或建筑")
		return 0
	var n := 0
	for w in _dep_harvest_orders._selected_workers(actors,owner):
		if not w.alive or w.die_t >= 0.0 or not _dep_technology._is_harvester_unit(w):
			continue
		if not human and (w.state != "idle" or w.get("carry",0)>0 or int(w.get("site_inside_uid",-1))>=0): continue
		_dep_command_groups._cancel_unit_command(w)
		w["repair_target"] = target
		w["state"] = "repair"
		UnitPath.set_points(w, _dep_interaction_paths._interaction_path(w, target, Config.GATHER_REACH))
		w["pi"] = 0
		n += 1
	if not human: return n
	if n > 0:
		_effects.feedback("%d 名工人前往修理「%s」" % [n, str(target.get("name", "?"))])
	else:
		_effects.feedback("只有工兵可以修理")
	return n

func _do_repair(w: Dictionary, t: Dictionary) -> bool:
	# 目标可能在工人接令后死亡/上船；执行时重验，不能给淡出中的尸体回血扣款。
	if not bool(w.get("alive", false)) or float(w.get("die_t", -1)) >= 0 or not _dep_technology._is_harvester_unit(w): return false
	if not bool(t.get("alive", false)) or float(t.get("die_t", -1)) >= 0 or bool(t.get("attached", false)) or bool(t.get("site", false)) or int(t.get("owner", -1)) != int(w.owner): return false
	if float(t.hp) >= float(t.maxhp): return false
	if not _economy.pay(int(w.owner), Balance.work().repairCost):
		if w.owner == battle.player_owner: _effects.feedback("修理：资源不足")
		return false
	var before := float(t.get("hp", 0.0))
	var cap := float(t.get("maxhp", before))
	t["hp"] = minf(cap, before + float(Balance.work().repairHp))
	if w.owner == battle.player_owner:
		_effects.feedback("修理「%s」：+%d 兵力（%.0f/%.0f）" % [
			str(t.get("name", "?")), int(float(t["hp"]) - before), float(t["hp"]), cap])

	return true

func _site_entry_path(unit: Dictionary, site: Dictionary, future_cells: Array = []) -> Array:
	var origin := Vector2(float(unit.ax), float(unit.ay))
	if future_cells.is_empty() and _dep_interaction_paths._edge_cell_distance(unit, site) == Config.EDGE_DISTANCE:
		return [origin]
	var candidates: Array = _dep_interaction_paths._edge_neighbors(site, int(unit.uid))
	candidates.sort_custom(func(a, b): return origin.distance_squared_to(_nav.anchor_of(a.x, a.y)) < origin.distance_squared_to(_nav.anchor_of(b.x, b.y)))
	for cell in candidates:
		var target := _nav.anchor_of(cell.x, cell.y)
		var path := _nav.find_path_avoiding(origin, target, true, future_cells, _dep_command_groups._nav_layer(unit), int(unit.owner), int(unit.unit))
		if not path.is_empty() and _nav.cell_of_px(path.back().x, path.back().y) == cell: return path
	return []

## A free foundation can still put a tall roof over the entrance behind it.
## Leave room along the front isometric edges, without enlarging path blockers
## or moving the scenario buildings. Gates and single-cell posts may adjoin.
func _clear_frontage(bid: int, point: Vector2, meta: Dictionary) -> bool:
	if bid in [16,17,18,19,26]: return true
	for other in battle.units:
		if not other.is_building or not other.alive or other.die_t >= 0: continue
		if int(other.unit) in [16,17,18,19,21,22,24,25,26]: continue
		var across := absf(point.x - other.ax)
		if across >= 0.35 * (float(meta.w) + float(other.w)): continue
		var height := float(meta.h) if point.y > other.ay else float(other.h)
		if absf(point.y - other.ay) + across * 0.5 < height: return false
	return true

func build_placement_at(pos: Vector2, opt: Dictionary, actors = null, arriving_uid := -1) -> Dictionary:
	var bid := int(opt.get("unit", -1))
	var cell: Vector2i = _dep_movement._cell_of_px(pos.x, pos.y)
	var point := _nav.anchor_of(cell.x, cell.y)
	var meta: Dictionary = battle.map_data.units.get(str(bid), {})
	var result := {"valid":false, "unit":bid, "anchor":point, "cells":[], "outline":PackedVector2Array(), "reason":"地形不对，无法建造"}
	if meta.is_empty(): return result
	if battle.game_end != 0 or not battle.build_types.any(func(entry): return int(entry.unit) == bid): return result
	if _dep_production._army_count(battle.player_owner) >= Balance.army_cap(): result.reason = "已达%d单位上限" % Balance.army_cap(); return result
	var cells := _nav.building_footprint(bid, point, float(meta.w))
	result.cells = cells
	result.outline = _nav.footprint_outline(cells)
	var reason := building_block_reason(bid)
	if reason != "": result.reason = reason; return result
	if bid==20 and not _dep_ai_economy._dock_can_launch(point): result.reason="船坞需建在可通航水面旁"; return result
	if not _nav.can_place(cells): return result
	if not _clear_frontage(bid,point,meta):
		result.reason = "与相邻建筑过近"
		return result
	if _dep_spatial_index.foundation_occupied(cells, arriving_uid):
		result.reason = "这里有部队，无法建造"
		return result
	var workers: Array = _dep_command_groups._selected_construction_workers(actors)
	if workers.is_empty(): result.reason = "需要带工人的武将队伍"; return result
	if not _economy.can_pay(battle.player_owner, _dep_ai_economy.ai_unit_cost(bid)): result.reason = "资源不足"; return result
	var probe := {"unit":bid,"is_building":true,"occupied_cells":cells,"ax":point.x,"ay":point.y,"w":meta.w,"h":meta.h}
	if not workers.any(func(worker): return not _site_entry_path(worker, probe, cells).is_empty()):
		result.reason = "工人无法进入该工地"; return result
	result.valid = true; result.reason = "点击确认建造"
	return result

func _assign_build_worker(worker: Dictionary, site: Dictionary) -> bool:
	if not _valid_build_worker(worker, site): return false
	if int(worker.get("site_inside_uid", -1)) == int(site.uid): return true
	var path := _site_entry_path(worker, site)
	if path.is_empty(): return false
	_dep_command_groups._cancel_unit_command(worker)
	worker.build_target = site
	worker.state = "build"
	UnitPath.set_points(worker, path)
	return true

func _valid_build_worker(worker: Dictionary, site: Dictionary) -> bool:
	if not battle.units.any(func(candidate): return is_same(candidate,worker)) or not battle.units.any(func(candidate): return is_same(candidate,site)): return false
	if not bool(worker.get("alive", false)) or float(worker.get("die_t", -1)) >= 0 or bool(worker.get("attached", false)) or not preload("res://simulation/definitions/unit_rules.gd").can_build(worker) or bool(worker.get("is_building", false)): return false
	if worker not in _dep_command_groups._construction_workers(_dep_command_groups._commander_for(worker)): return false
	return bool(site.get("alive", false)) and float(site.get("die_t", -1)) < 0 and bool(site.get("is_building", false)) and bool(site.get("site", false)) and int(worker.get("owner", -1)) == int(site.get("owner", -2))

func _order_build(site: Dictionary, actors = null) -> int:
	if int(site.get("owner", -1)) != battle.player_owner: return 0
	var count := 0
	var workers: Array = _dep_command_groups._selected_construction_workers(actors)
	for worker in workers:
		if _assign_build_worker(worker, site): count += 1
	if count > 0: _construction.order_commander(site, workers)
	_effects.feedback("武将已派出 %d 名工人继续建造「%s」" % [count, str(site.get("name", "?"))] if count > 0 else "需选择带工人队伍的武将，并确保工地可达")
	return count

# The march is a cancellable order. It reserves neither money nor cells.
func order_foundation(pos: Vector2, opt: Dictionary, actors = null) -> bool:
	var placement := build_placement_at(pos, opt, actors)
	if not placement.valid:
		_effects.feedback(str(placement.reason))
		return false
	var destination: Vector2 = placement.anchor
	var target := _nav.cell_of_px(destination.x, destination.y)
	var crew: Array = _dep_command_groups._selected_construction_workers(actors)
	var captain: Dictionary = _dep_command_groups._commander_for(crew[0])
	var route: Array = _dep_movement._path_to(captain, destination, true)
	if route.is_empty() or _nav.cell_of_px(route.back().x,route.back().y) != target:
		_effects.feedback("武将无法到达建造地点")
		return false
	var probe := {"unit":int(opt.unit),"is_building":true,"occupied_cells":placement.cells,"ax":destination.x,"ay":destination.y}
	var paths := {}
	for worker in crew:
		var path := _site_entry_path(worker, probe, placement.cells)
		if not path.is_empty(): paths[int(worker.uid)] = path
	if paths.is_empty(): return false
	_dep_command_groups._cancel_unit_command(captain)
	captain.planned_build = {"unit":int(opt.unit),"a":target.x,"b":target.y}
	captain.state = "move"
	CommandState.set_hold(captain, true)
	UnitPath.set_points(captain, route)
	for worker in crew:
		if not paths.has(int(worker.uid)): continue
		_dep_command_groups._cancel_unit_command(worker)
		worker.build_leader = int(captain.uid)
		worker.state = "move"
		CommandState.set_hold(worker, true)
		UnitPath.set_points(worker, paths[int(worker.uid)])
	_effects.feedback("前往建造「%s」" % str(opt.get("name","")))
	return true

func _settle_foundation(captain: Dictionary, crew: Array) -> void:
	var plan: Dictionary = captain.planned_build
	var cell := Vector2i(int(plan.a),int(plan.b))
	var commanders := [captain]
	for worker in crew:
		var commander: Dictionary = _dep_command_groups._commander_for(worker)
		if not commander.is_empty() and commander not in commanders: commanders.append(commander)
	var ready := _nav.cell_of_px(captain.ax,captain.ay) == cell
	if not crew.is_empty() and not ready and captain.state == "move": return
	# Give the assigned crew up to a second to clear the footprint. Placement,
	# funding and any unrelated obstruction are still checked at the actual start.
	if ready and not crew.is_empty() and int(captain.blocked_n) < Config.SIM_HZ:
		var kind := int(plan.unit)
		var footprint := _nav.building_footprint(kind, _nav.anchor_of(cell.x, cell.y), float(battle.map_data.units[str(kind)].w))
		for worker in crew:
			if worker.state == "move" and not worker.path.is_empty() and _dep_spatial_index.unit_on_foundation(worker,footprint):
				UnitMotion.set_blocked_n(captain, int(captain.blocked_n) + 1)
				return
	if ready and not crew.is_empty() and _build_site_at(_nav.anchor_of(cell.x,cell.y),plan,commanders,captain,crew):
		return
	if not ready or crew.is_empty(): _effects.feedback("无法到达建造地点或已无工人")
	_dep_command_groups._cancel_unit_command(captain)
	for worker in crew: _dep_command_groups._cancel_unit_command(worker)

func _build_site_at(pos: Vector2, opt: Dictionary, actors = null, arriving := {}, assigned := []) -> bool:
	var arriving_uid := int(arriving.get("uid",-1))
	var placement := build_placement_at(pos, opt, actors, arriving_uid)
	if not bool(placement.valid): _effects.feedback(str(placement.reason)); return false
	var bid := int(opt.get("unit", -1))
	var blocked := building_block_reason(bid)
	if blocked != "":
		_effects.feedback(blocked)
		return false
	# The saved march plan carries a unit ID and destination, without a display name.
	var option_index := battle.build_types.find_custom(func(entry): return int(entry.unit) == bid)
	if option_index < 0: return false
	var building_name := str(battle.build_types[option_index].name)
	var workers: Array = _dep_command_groups._selected_construction_workers(actors)
	if arriving_uid >= 0:
		workers = workers.filter(func(w): return w in assigned)
		if not workers.any(func(w): return int(w.group_officer) == int(arriving.officer.index)): return false
	var cost: Dictionary = _dep_ai_economy.ai_unit_cost(bid) # 执行入口使用定义造价，不信任UI传入价格。
	if _dep_production._army_count(battle.player_owner) >= Balance.army_cap() or workers.is_empty() or not _economy.pay(battle.player_owner, cost):
		_effects.feedback("无法建造：需带工人的武将队伍、足够资源且未达%d单位上限" % Balance.army_cap())
		return false
	var site := _place_building(battle.player_owner, bid, pos, true, workers, true, arriving_uid)
	if site.is_empty():
		_economy.refund(battle.player_owner, cost, 100)
		_effects.feedback("这里放不下「%s」" % building_name)
		return false
	site["build_cost"] = cost
	if arriving_uid >= 0:
		_dep_command_groups._cancel_unit_command(arriving)
		var edge: Array = _dep_interaction_paths._edge_neighbors(site)
		var exit_point: Vector2 = _nav.anchor_of(edge[0].x, edge[0].y) if not edge.is_empty() else pos
		_construction.enter(arriving, site, exit_point)
		for selected in battle.selected.duplicate():
			if selected == arriving or selected in workers: CommandState.forget_selection(battle,selected)
	var n := 0
	for w in workers:
		if _assign_build_worker(w, site): n += 1
	if n > 0:
		_construction.order_commander(site, workers, arriving_uid)
		if actors == null or battle.selected == actors:
			CommandState.replace_selection(battle, [])
	_effects.feedback("「%s」开工，%d 名工人前往施工" % [building_name, n])
	return true

func _complete_site(site: Dictionary) -> void:
	if not bool(site.get("site",false)) or not bool(site.get("alive",true)):return
	site["site"] = false
	site["hp"] = float(site.get("maxhp", site.get("hp", 0.0)))
	site["build_frame"] = 0
	var awarded := {}
	for w in battle.units:
		if w.get("build_target") == site:
			var commander: Dictionary = _dep_command_groups._commander_for(w)
			if not commander.is_empty() and not awarded.has(commander.uid):
				_dep_officer_teams._grant_officer_exp(w, float(preload("res://simulation/officers/officer_progression.gd").reward(int(site.unit)).killXp), &"construction")
				awarded[commander.uid] = true
			w["build_target"] = null
			if str(w.get("state", "")) == "build":
				_dep_command_groups._cancel_unit_command(w)
	_construction.release_site(site)

func _start_build(opt: Dictionary) -> void:
	if battle.game_end != 0:
		return
	if _dep_command_groups._selected_construction_workers().is_empty():
		_effects.feedback("建造由麾下带工人的武将发起；独立工人请先组建队伍")
		return
	_dep_command_groups._cmd_begin("build", opt)

func _cancel_site(site: Dictionary) -> bool:
	if not site.get("site", false) or not site.alive or site.die_t >= 0 or int(site.owner) != battle.player_owner: return false
	_economy.refund(int(site.owner), site.get("build_cost", _dep_ai_economy.ai_unit_cost(int(site.unit))))
	site.site = false
	_dep_combat._kill(site, {})
	return true

# CB 421AB3 keeps the working mine until the final load. The other atlas
# frames depict destruction. Apply the same rule before a paused load draws.
func refresh_working_mine(unit: Dictionary) -> bool:
	if int(unit.unit) != 22 or float(unit.get("stock", 0.0)) <= 0.0: return false
	unit.build_frame = 0
	return true

func _process_sites(_delta: float) -> void:
	var plans := {}
	var crews := {}
	for u in battle.units:
		if u.has("planned_build") or u.has("build_leader"):
			if not u.alive or u.die_t >= 0 or u.get("attached",false) or u.state not in ["move","idle"]:
				WorkState.clear_plan(u)
			elif u.has("planned_build"):
				plans[int(u.uid)] = u
			else:
				var uid := int(u.build_leader)
				if not crews.has(uid): crews[uid] = []
				crews[uid].append(u)
		if not bool(u.get("alive", false)) or u.die_t >= 0 or not bool(u.is_building):
			continue
		var frames: int = maxi(1, int(u.get("count", 1)))
		if u.has("stock"):
			if refresh_working_mine(u): continue
			# A house placed empty by the map is intact scenery. Only a
			# previously stocked resource advances to depletion frames.
			if int(u.unit) in [24,25] and u.get("stock_max", -1) == 0:
				u["build_frame"] = 0
				continue
			var s0: float = maxf(1.0, float(u.get("stock_max", float(u.get("stock", 1.0)))))
			var left: float = clampf(float(u.get("stock", 0.0)) / s0, 0.0, 1.0)
			u["build_frame"] = clampi(int(round((1.0 - left) * float(frames - 1))), 0, frames - 1)
			continue
		if not bool(u.get("site", false)):
			continue
		if float(u.get("hp", 0.0)) >= float(u.get("maxhp", 1.0)):
			_complete_site(u)
			continue
		u["build_frame"] = preload("res://simulation/definitions/building_rules.gd").construction_frame(float(u.hp),float(u.maxhp),battle.map_data.units.get(str(int(u.unit)),{}),frames)
	# Create sites outside both the native unit loop and the buildings scan.
	for uid in crews:
		if not plans.has(uid):
			for worker in crews[uid]: _dep_command_groups._cancel_unit_command(worker)
	for uid in plans: _settle_foundation(plans[uid],crews.get(uid,[]))

func _place_building(owner: int, building_type: int, near_px: Vector2, as_site := false, access_workers: Array = [], exact_anchor := false, arriving_uid := -1) -> Dictionary:
	var bx := near_px.x
	var by := near_px.y
	var meta: Dictionary = battle.map_data.units.get(str(int(building_type)), {})
	if meta.is_empty():
		return {}
	var w := float(meta.get("w", 88))
	var h := float(meta.get("h", 88))
	# 以目标点为心、按 A* 可行走格向外找第一个能放下的位置
	var c0: Vector2i = _dep_movement._cell_of_px(bx, by) if exact_anchor else _dep_movement._near_walkable(_dep_movement._cell_of_px(bx, by))
	for r in (range(0, 1) if exact_anchor else range(2, 14)):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if r > 0 and maxi(absi(dx), absi(dy)) != r:
					continue
				var cell := Vector2i(clampi(c0.x + dx, 0, int(battle.map_data.rows) - 1),
					clampi(c0.y + dy, 0, int(battle.map_data.cols) - 1))
				if _nav.is_solid(cell):
					continue
				var p: Vector2 = _dep_movement._anchor_of(cell.x, cell.y)
				if building_type==20 and not _dep_ai_economy._dock_can_launch(p): continue
				# R02：与 nav.rebuild_buildings 共用同一占地入口（CONF-20 方形）。
				var cells := _nav.building_footprint(int(building_type), p, w)
				if not _nav.can_place(cells):
					continue
				if not _clear_frontage(building_type,p,meta): continue
				if _dep_spatial_index.foundation_occupied(cells,arriving_uid):
					continue
				if not access_workers.is_empty():
					# 先用真实占地校验施工入口；避免第一块空地把工人隔在墙后。
					var probe := {"unit":building_type,"is_building":true,"occupied_cells":cells,"ax":p.x,"ay":p.y,"w":w,"h":h}
					var accessible := access_workers.any(func(worker): return not _site_entry_path(worker, probe, cells).is_empty())
					if not accessible: continue
				var ob := {
					"unit": int(building_type), "owner": owner, "A": cell.x, "B": cell.y,
					"px": p.x - w * 0.5, "py": p.y - h, "w": w, "h": h,
					"tail": [], "sheet": _dep_entity_factory._sheet_ref_for(int(building_type), owner),
				}
				if str(ob.sheet) == "":
					return {}
				var nu: Dictionary = _dep_entity_factory._make_unit(ob, false)
				UnitLifecycle.append_to_units(battle, nu)
				IndexState.set_index_units_size(battle, battle.units.size())
				_dep_spatial_index._target_sync(nu)            # R13：新建筑立即可被索敌
				if int(building_type) in Config.GATE_TYPES:
					_nav.register_gate(nu)
				else:
					IndexState.set_occupied_cells(nu, cells)
					_nav.occupy(cells, 1)
				if as_site:
					nu["site"] = true
					UnitLifecycle.set_hp(nu, 0.0)
					nu["build_frame"] = maxi(0, int(nu.get("count", 1)) - 1)  # 工地＝最残破的一帧
				return nu
	return {}

func ai_place_building(owner: int, building_type: int, commander: Dictionary = {}) -> bool:
	# 用户确认由武将发起施工；AI如何补工、挑选队伍仍待明确，不凭空创建工人。
	if int(commander.get("owner", -1)) != owner: return false
	var available: Array = _dep_command_groups._construction_workers(commander)
	if available.is_empty(): return false
	var base: Dictionary = _dep_ai_economy.ai_production_building(owner)
	var near := Vector2(float(battle.map_data.terrainW) * 0.5, float(battle.map_data.terrainH) * 0.5)
	if not base.is_empty():
		near = Vector2(base.ax, base.ay)
	# AI与玩家共用施工状态机；没有工人不会创建自动增长的空工地。
	if not _dep_ai_economy.ai_can_build(owner, building_type) or _dep_production._army_count(owner) >= Balance.army_cap(): return false
	var cost: Dictionary = _dep_ai_economy.ai_unit_cost(building_type)
	if not _economy.pay(owner, cost): return false
	var site := _place_building(owner, building_type, near, true, available)
	if site.is_empty():
		_economy.refund(owner, cost, 100)
		return false
	site.build_cost = cost
	var assigned := 0
	for worker in available:
		if _assign_build_worker(worker, site): assigned += 1
	if assigned == 0:
		# 新开工失败；尚无有效施工命令，回滚本次落地与扣费。
		_dep_battle_simulation._free_unit_at(battle.units.find_custom(func(current): return int(current.uid)==int(site.uid) and is_same(current,site)))
		_economy.refund(owner, cost, 100)
		return false
	_construction.order_commander(site, available)
	return true

func bind_dependencies(world: Object) -> void:
	_dep_ai_economy = world.ai_economy
	_dep_battle_simulation = world.battle_simulation
	_dep_combat = world.combat
	_dep_command_groups = world.command_groups
	_dep_entity_factory = world.entity_factory
	_dep_harvest_orders = world.harvest_orders
	_dep_interaction_paths = world.interaction_paths
	_dep_movement = world.movement
	_dep_officer_teams = world.officer_teams
	_dep_production = world.production
	_dep_spatial_index = world.spatial_index
	_dep_technology = world.technology
	_construction = world.construction
	_economy = world.economy
	_effects = world.effects
	_nav = world.nav


func step_repair(u: Dictionary, delta: float) -> void:
	var rt = u.get("repair_target",null)
	if not (rt is Dictionary) or not rt.get("alive",false) or float(rt.get("die_t",-1)) >= 0 or rt.get("attached",false) or int(rt.owner) != int(u.owner) or not _dep_spatial_index._contains_unit(rt):
		_dep_command_groups._cancel_unit_command(u)
	elif float(rt.hp) >= float(rt.maxhp):
		_dep_command_groups._cancel_unit_command(u)
	elif not _economy.can_pay(int(u.owner),Balance.work().repairCost):
		_dep_command_groups._cancel_unit_command(u)
		if u.owner == battle.player_owner: _effects.feedback("修理：四种资源都须多于15")
	elif _dep_interaction_paths._dist_to_obj(u,rt) > Config.GATHER_REACH:
		preload("res://simulation/movement/action_clock.gd").reset(u)
		if u.path.is_empty(): UnitPath.set_points(u, _dep_interaction_paths._interaction_path(u,rt,Config.GATHER_REACH)); UnitPath.reset_cursor(u)
		if u.path.is_empty():
			_dep_command_groups._cancel_unit_command(u)
			if u.owner == battle.player_owner: _effects.feedback("工人无法到达该修理目标")
		else: _dep_movement._follow(u,delta)
	else:
		UnitPath.set_points(u, [])
		var offset := Vector2(rt.ax-u.ax,rt.ay-u.ay)
		UnitMotion.set_dir(u, int(round(offset.angle()/(PI/4.0))) & 7)
		if preload("res://simulation/movement/action_clock.gd").step(u,"repair",int(rt.uid)):
			if not _do_repair(u,rt) or float(rt.hp) >= float(rt.maxhp): _dep_command_groups._cancel_unit_command(u)

func step_build(u: Dictionary, delta: float) -> void:
	# 建造（模式 8，FUN_0045c320）：走到工地旁，**每 4 tick 给工地 +2 HP**（多工人叠加）。
	var bt = u.get("build_target", null)
	if not (bt is Dictionary) or not _valid_build_worker(u, bt):
		u.state = "idle"; u.build_target = null; u.build_t = 0
	elif _dep_interaction_paths._edge_cell_distance(u, bt) != Config.EDGE_DISTANCE:
		if u.path.is_empty():
			UnitPath.set_points(u, _site_entry_path(u, bt)); UnitPath.reset_cursor(u)
		if u.path.is_empty():
			u.state = "idle"; u.build_target = null; u.build_t = 0; _effects.feedback("工人无法到达工地")
		else: _dep_movement._follow(u, delta)
	else:
		_construction.enter(u, bt)
