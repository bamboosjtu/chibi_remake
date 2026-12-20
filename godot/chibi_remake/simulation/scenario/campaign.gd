extends Object
var _rules: RefCounted
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
## campaign: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
var battle: State

func _init(data: State) -> void:
	battle = data

func _force_counts(owner: int) -> Dictionary:
	var cu := 0
	var cb := 0
	for x in battle.units:
		if int(x.owner) != owner or not x.alive or x.die_t >= 0.0:
			continue
		if x.is_building:
			cb += 1
		else:
			cu += 1
	return {"units": cu, "buildings": cb}

func _objective_kind() -> String:
	if _rules == null: return "none"
	var stages: Array = _rules.missions.get(str(battle.scenario_mission), {}).get("stages", [])
	if stages.is_empty(): return "none"
	for stage in stages:
		if stage.get("win", false) or stage.get("lose", false): return "scripted"
	return "events"

func _objective_eval() -> int:
	return _rules.tick() if _rules != null else 0

func _water_cell_count() -> int:
	var w: Array = battle.map_data.get("waterWalkable", [])
	var n := 0
	for v in w:
		if int(v) == 1:
			n += 1
	return n

func _check_end() -> void:
	var mine := _force_counts(battle.player_owner)
	battle.cnt_player = int(mine.units)
	# 敌对参战方：优先用战役表；没有定义时按"除我与中立(0)以外都是敌人"
	var foes: Array = []
	if battle.scenario_sides.size() > 1:
		for i in range(1, battle.scenario_sides.size()):
			foes.append(int((battle.scenario_sides[i] as Dictionary).get("owner", -1)))
	else:
		for x in battle.units:
			var o := int(x.owner)
			if o != battle.player_owner and o != 0 and not foes.has(o):
				foes.append(o)
	var enemy_units := 0
	var enemy_buildings := 0
	for o in foes:
		var c := _force_counts(int(o))
		enemy_units += int(c.units)
		enemy_buildings += int(c.buildings)
	battle.cnt_enemy = enemy_units
	battle.cnt_enemy_buildings = enemy_buildings
	if battle.game_end != 0:
		return
	var policy: Dictionary = _rules.defeat_policy(str(battle.map_id)) if _rules != null else {"mode":"economy"}
	if int(policy.get("requiredOfficer",0))>0 and not _required_officer_alive(int(policy.requiredOfficer)):
		battle.game_end=2;_show_end(2);return
	var outcome := _objective_eval()
	if outcome == 2:
		battle.game_end=2;_show_end(2);return
	if outcome == 1:
		# 专属出口与通用歼灭胜利分开：objective_done + task_latches 是脚本达成的证据。
		battle.game_end = 1
		_show_end(1)
		print("SCRIPTED VICTORY mission %d objective_done=%s" % [int(battle.scenario_mission), str(battle.objective_done)])
		return
	# 重制版沿用首关实测的清残兵规则，详见 docs/10-world/03-campaign.md。
	if enemy_units == 0 and enemy_buildings == 0:
		battle.game_end = 1
		_show_end(1)
		print("VICTORY")
	# 失败 = (资源1 == 0 或 我军机动单位 == 0) 且 我军建筑 == 0
	elif int(mine.buildings)==0 and (int(mine.units)==0 or (str(policy.mode)=="economy" and battle.gold<=0.0)):
		battle.game_end = 2
		_show_end(2)
		print("DEFEAT")

func _required_officer_alive(officer: int) -> bool:
	for unit in battle.units:
		if int(unit.owner)==battle.player_owner and unit.alive and unit.die_t<0 and int(unit.get("officer",{}).get("index",-1))+1==officer:
			return true
	return false

func _unit_name(unit_id: int) -> String:
	return str(battle.map_data.units.get(str(unit_id), {}).get("name", "unit %d" % unit_id))

func _show_end(kind: int) -> void:
	_effects.visual("show_end", [kind])

func bind_dependencies(world: Object) -> void:
	_effects = world.effects
	_rules = world.rules
