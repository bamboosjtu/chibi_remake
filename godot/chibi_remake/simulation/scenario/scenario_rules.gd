extends RefCounted
const UnitLifecycle = preload("res://simulation/units/unit_lifecycle.gd")
const OfficerState = preload("res://simulation/officers/officer_state.gd")
const CombatState = preload("res://simulation/combat/combat_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
const Balance = preload("res://simulation/definitions/balance_rules.gd")
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
var _state: RefCounted
var _fire_fields: RefCounted
var _dep_officer_teams: Object
var missions := {}
var campaign_modes := {}
var default_defeat_mode := "economy"
func _init(h: Object) -> void:
	_state = h.state
	_fire_fields = h.fire_fields
	_dep_officer_teams = h.officer_teams
	var data := preload("res://simulation/definitions/rule_catalog.gd").get_catalog("scenario_rules.json")
	missions = data.missions
	campaign_modes = data.campaignModes
	default_defeat_mode = data.defaultDefeatMode

func defeat_policy(map_id: String) -> Dictionary:
	return campaign_modes.get(map_id,{"mode":default_defeat_mode}).duplicate(true)

func tick() -> int:
	return _evaluate(Vector2i(-1, -1))

## Only a successful cast invokes this hook. Existing or restored fire fields
## must not replay a story event, and AI ambushes have their own trigger.
func on_player_fire(cell: Vector2i) -> void:
	if cell.x >= 0 and cell.y >= 0: _evaluate(cell)

func _evaluate(fire: Vector2i) -> int:
	if _state.objective_done: return 1
	var mission := str(_state.scenario_mission)
	var stages: Array = missions.get(mission, {}).get("stages", [])
	for stage in stages:
		var key := mission + "/" + str(stage.id)
		if _state.task_latches.get(key, false):
			if bool(stage.get("lose",false)): return 2
			continue
		if (stage.condition.kind == "player_fire") != (fire.x >= 0): continue
		if not _stage_ready(stage, mission): continue
		if fire.x >= 0:
			if not _fire_matches(stage.condition, fire): continue
		elif not condition(stage.condition): continue
		_state.task_latches[key] = true
		for effect in stage.get("effects", []): apply_effect(effect)
		if bool(stage.get("lose",false)): return 2
		if bool(stage.get("win", false)):
			_state.objective_done = true
			return 1
		if bool(stage.get("yield", false)):
			return 0
	return 0

func _stage_ready(stage: Dictionary, mission: String) -> bool:
	if _state.sim_tick < int(stage.get("minTick", 0)): return false
	for id in stage.get("requires", []):
		if not _state.task_latches.get(mission + "/" + id, false): return false
	for id in stage.get("unless", []):
		if _state.task_latches.get(mission + "/" + id, false): return false
	return true

func _fire_matches(c: Dictionary, cell: Vector2i) -> bool:
	if c.map != _state.map_id or cell.x >= c.mask.size() or cell.y >= int(c.cols): return false
	var bits := str(c.mask[cell.x]).substr(cell.y >> 2, 1).hex_to_int()
	return (bits & (1 << (cell.y & 3))) != 0

## 参战方列表按序号取归属（0 基）。越界/未定义返回 -1。
func side_owner(index: int) -> int:
	if index < 0 or index >= _state.scenario_sides.size(): return -1
	return int((_state.scenario_sides[index] as Dictionary).get("owner", -1))

## 45B1BE compares the live non-gate building count and officer roster of owner 2.
## A surviving soldier or gate cannot keep the C13 objective open.
func officers_and_buildings_gone(owner: int) -> bool:
	for u in _state.units:
		if int(u.owner)!=owner or not u.alive or u.die_t>=0: continue
		if not u.get("officer",{}).is_empty(): return false
		if u.is_building and int(u.unit) not in Config.GATE_TYPES: return false
	return true

func side_matches(u: Dictionary, side: String) -> bool:
	return int(u.owner) == int(_state.player_owner) if side == "player" else int(u.owner) != int(_state.player_owner) and int(u.owner) != 0

func candidates(side: String) -> Array:
	var out := []
	for u in _state.units:
		if u.alive and u.die_t < 0.0 and side_matches(u, side):
			out.append(u)
	return out

func condition(c: Dictionary) -> bool:
	if str(c.kind) == "all":
		for child in c.conditions:
			if not condition(child):
				return false
		return true
	if str(c.kind) == "officers_and_buildings_gone":
		return officers_and_buildings_gone(int(c.owner))
	if str(c.kind) == "enemy_officer_present":
		return not _ambush_officers().is_empty()
	for u in candidates(str(c.get("side", "player"))):
		var officer := int(u.get("officer", {}).get("index", -1)) + 1
		match str(c.kind):
			"officer_in_rect", "unit_in_rect", "any_officer_in_rect":
				if c.kind == "officer_in_rect" and officer != int(c.officer): continue
				if c.kind == "any_officer_in_rect" and officer <= 0: continue
				var r: Array = c.rect
				if int(u.A) >= int(r[0]) and int(u.A) <= int(r[1]) and int(u.B) >= int(r[2]) and int(u.B) <= int(r[3]):
					return true
			"officers_near":
				if officer != int(c.officer):
					continue
				for other in candidates(str(c.otherSide)):
					if int(other.get("officer", {}).get("index", -1)) + 1 == int(c.otherOfficer) and abs(int(u.A) - int(other.A)) < int(c.radius) and abs(int(u.B) - int(other.B)) < int(c.radius):
						return true
			"unit_type_present":
				if int(u.unit) == int(c.unit):
					return true
	return false

func apply_effect(effect: Dictionary) -> void:
	match str(effect.kind):
		"officer_experience":
			var amount=effect.get("amount",_state.map_data.get("scenario",{}).get(str(effect.get("experienceParameter","eventExperience"))))
			if amount==null:return # Unresolved research parameters are never replaced by invented XP.
			for u in candidates(str(effect.get("side","player"))):
				if int(u.get("officer",{}).get("index",-1))+1==int(effect.get("officer",-1)):_dep_officer_teams._grant_officer_exp(u,float(amount), &"event")
		"status_delta":
			for u in candidates(str(effect.side)):
				if u.get("officer", {}).is_empty(): continue
				CombatState.set_status_173(u, (int(u.get("status_173", 70)) + int(effect.amount)) & 255)
		"event":
			_state.task_events.append({"id": int(effect.id), "tick": int(_state.sim_tick)})
		"clear_tiles":
			for cell in effect.cells:
				_state.terrain_changes["%d/%d/%d" % [int(effect.layer), int(cell[0]), int(cell[1])]] = 65535
				var c := Vector2i(int(cell[0]), int(cell[1]))
				if _state.map_data.has("terrainWalkable"):
					_make_terrain_walkable(c)
				_nav.unblock(c)
		"enemy_fire":
			_ambush_fire(Vector2i(int(effect.target[0]), int(effect.target[1])))

func _ambush_officers() -> Array:
	# 45AFE0 visits AI owners in ascending order. 472369 stores the last one
	# in 485664, so C13 uses Liu Bei (owner 2), never both AI armies.
	var owner := -1
	for i in range(1, _state.scenario_sides.size()):
		owner = maxi(owner, side_owner(i))
	var result := []
	for unit in candidates("enemy"):
		if int(unit.owner) != owner or unit.get("officer", {}).is_empty(): continue
		if unit.get("attached", false) or int(unit.get("site_inside_uid", -1)) >= 0: continue
		result.append(unit)
	return result

func _ambush_fire(cell: Vector2i) -> void:
	# 405013 queues mode 5, parameter 9. The granted strategy cost is spent
	# on the cast (45F9EC). Preserve the saved credit counter, never award XP.
	var amount := int(Balance.abilities().cost[8])
	for enemy in _ambush_officers():
		var id := int(enemy.officer.index)
		var credit := (int(_state.officer_progress.get(id, 0)) + amount) & 255
		OfficerState.set_officer_progress_entry(_state, id, credit)
		UnitLifecycle.set_event_experience(enemy, credit)
	# All casters aim at the same cell. The original rejects duplicate fire
	# fields there (453CB0), even when several orders land together.
	for field in _fire_fields.active:
		if int(field.a) == cell.x and int(field.b) == cell.y: return
	_fire_fields.ignite(_nav.anchor_of(cell.x, cell.y))

func bind_dependencies(world: Object) -> void:
	_nav = world.nav
	if not world.abilities.player_fire_cast.is_connected(on_player_fire):
		world.abilities.player_fire_cast.connect(on_player_fire)

func _make_terrain_walkable(cell: Vector2i) -> void:
	_state.map_data.terrainWalkable[cell.x * int(_state.map_data.cols) + cell.y] = 1
