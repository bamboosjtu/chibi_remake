extends Object
var _player_commands: RefCounted
## ai orders: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
const Targets = preload("res://simulation/ai/ai_targets.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
const AiConfig = preload("res://simulation/ai/ai_config.gd")
const UnitRoles = preload("res://simulation/definitions/unit_roles.gd")
var battle: State
var _dep_ai_economy: Object
var _dep_combat: Object
var _fire_fields: RefCounted
var _opening_field_groups := {}

func _init(data: State) -> void:
	battle = data

## Bound the wait for a local encounter independently of shared RNG.
## Only the computer can divert a march or an out-of-range attack.
func intercept_contacts(owner: int, retreating: Dictionary) -> void:
	if owner <= 0: return
	var player := owner == battle.player_owner
	for u: Dictionary in battle.units:
		if int(u.owner) != owner or (int(u.uid) + battle.sim_tick) % 12 != 0: continue
		# Towers have their own stationary scan every tick.
		if u.is_building or (player and u.state != "idle"): continue
		if not u.alive or u.die_t >= 0 or u.hold or u.attached or u.site_inside_uid >= 0: continue
		if u.state not in ["idle","move","attack"] or u.confused_t > 0 or u.action_started: continue
		if u.get("carry",0) > 0 or u.get("team_kind","") == "worker" or UnitRoles.can_harvest(int(u.unit)): continue
		if u.has("planned_build") or int(u.get("site_follow_uid",-1)) >= 0 or u.get("unload_active",false): continue
		if retreating.has(_dep_ai_economy.ai_group_of(u)) or _fire_fields.exposed(u): continue
		if u.state == "move" and battle.scenario_mission == 14 and int(u.officer.get("index",-1)) == 60: continue
		var enemy: Dictionary = _dep_combat.nearest_mobile_contact(u)
		if not enemy.is_empty(): _direct_attack(u,enemy,owner)

## 0046B83A..0046B9AA registers the first deployed land combat team in
## field slot zero. Derive the identity from immutable placement order. A
## different officer must not inherit the slot after a death or a reload.
## Tier 1 instead overwrites field slot 3 for each land officer (46B588).
func opening_land_group(owner: int, tier_one := false) -> int:
	if _opening_field_groups.has(owner):
		var groups: Array = _opening_field_groups[owner]
		if groups.is_empty(): return -1
		return int(groups.back() if tier_one else groups.front())
	var formed := []
	for item in battle.map_data.get("objects", []):
		if int(item.owner) != owner or not UnitRoles.has_mobile_hp_technology(int(item.unit)): continue
		var tail: Array = item.get("tail", [])
		if tail.is_empty() or int(tail[0]) < 1 or int(tail[0]) > 117: continue
		var index := int(tail[0])-1
		if not formed.has(index): formed.append(index)
	_opening_field_groups[owner] = formed
	if formed.is_empty(): return -1
	return int(formed.back() if tier_one else formed.front())

## 00465500 / 00465A1B asks for a land target for an idle field
## commander. This is separate from the 71-thought general assault.
func deploy_opening_team(owner: int, group: int, skip_groups: Array) -> bool:
	if group < 0: return false
	var commander: Dictionary = {}
	var squad := []
	for u in battle.units:
		if int(u.owner) != owner or not u.alive or u.die_t >= 0 or u.is_building: continue
		if int(u.get("officer",{}).get("index",-1)) == group:
			commander = u
		elif int(u.get("group_officer",-1)) == group and Targets.ordinary_attacker(u):
			squad.append(u)
	if commander.is_empty() or squad.is_empty() or not Targets.land_commander(commander): return false
	if skip_groups.has(group) or commander.state != "idle" or commander.attached or int(commander.site_inside_uid) >= 0: return true
	var target := Targets.field_target(battle.units, battle.player_owner)
	if target.is_empty(): return true
	squad.push_front(commander)
	var sent := 0
	for unit in squad:
		if unit.attached or int(unit.site_inside_uid) >= 0 or unit.state not in ["idle","move"]: continue
		if _player_commands.apply_autonomous("attack",owner,int(unit.uid),int(target.uid)): sent += 1
	if sent > 0: print("AI 先遣队：owner %d 武将 %d 部队 %d 目标 %d tick %d" % [owner,group+1,sent,target.uid,battle.sim_tick])
	return true

## The rescue occurs after the AI phase. Use the persisted event's tick so
## loading mid-countdown cannot restart the ten completed thoughts.
func _pursuit_ready() -> bool:
	for event in battle.task_events:
		if int(event.id) == 6:
			return int(battle.sim_tick / AiConfig.THINK_PERIOD) - int(int(event.tick) / AiConfig.THINK_PERIOD) > 10
	return false

func _active_land_combatant(u: Dictionary, owner: int) -> bool:
	if int(u.owner) != owner or not u.alive or u.die_t >= 0 or u.is_building or u.attached or int(u.site_inside_uid) >= 0: return false
	return Targets.land_commander(u) or UnitRoles.has_mobile_hp_technology(int(u.unit))

func _direct_attack(unit: Dictionary, target: Dictionary, owner: int) -> void:
	if target.is_empty() or (unit.state == "attack" and is_same(unit.target,target)): return
	_player_commands.apply_autonomous("attack",owner,int(unit.uid),int(target.uid))

## 0046B6DC, 0046A990 and 0046ADC0 run independently of general assaults.
func scripted_march(owner: int) -> void:
	var mission := int(battle.scenario_mission)
	if mission == 8:
		if owner != 3 or not _pursuit_ready(): return
		var zhao := Targets.officer(battle.units,battle.player_owner,34)
		if zhao.is_empty(): zhao = Targets.field_target(battle.units,battle.player_owner)
		for unit in battle.units:
			if _active_land_combatant(unit,owner): _direct_attack(unit,zhao,owner)
		return
	if mission not in [14,30]: return
	var first := opening_land_group(owner)
	var first_thought := battle.sim_tick == AiConfig.THINK_PERIOD
	var cao := Targets.officer(battle.units,3,60)
	var target := Targets.wulin_target(battle.units,battle.player_owner,int(battle.map_data.rows)) if mission == 14 else Targets.field_target(battle.units,battle.player_owner)
	var exit: Vector2 = _dep_ai_economy.cell_anchor(20,43)
	for unit in battle.units:
		if not _active_land_combatant(unit,owner): continue
		var group: int = _dep_ai_economy.ai_group_of(unit)
		if group < 0: continue
		if group != first:
			if first_thought: _direct_attack(unit,target,owner)
		elif mission == 30:
			_direct_attack(unit,cao,owner)
		elif not cao.is_empty() and (first_thought or (is_same(unit,cao) and unit.state != "move")):
			_player_commands.apply_autonomous("move",owner,int(unit.uid),-1,-1,"",exit)

func ai_order_rally(owner: int, skip_groups: Array = []) -> void:
	var b: Dictionary = _dep_ai_economy.ai_production_building(owner)
	if b.is_empty():
		return
	for u in battle.units:
		if int(u.owner) != owner or u.is_building or not u.alive or u.die_t >= 0.0:
			continue
		if skip_groups.has(_dep_ai_economy.ai_group_of(u)): continue   # R10：撤退中的群不归队
		if _dep_ai_economy._working_construction_team(u) or _dep_ai_economy._ai_forming(u) or bool(u.get("attached",false)): continue
		if u.state != "idle":
			continue
		if Vector2(u.ax, u.ay).distance_to(Vector2(b.ax, b.ay)) > AiConfig.RALLY_RADIUS:
			_player_commands.apply_autonomous("move", owner, int(u.uid), -1, -1, "", Vector2(b.ax, b.ay))

## 47172E..4719EE visits slots in order. A busy soldier skips one slot.
## A busy ship or the first issued naval order stops the remaining scan.
func ai_order_assault(owner: int, skip_groups: Array = []) -> void:
	var sent := 0
	var behavior_one := int(_dep_ai_economy.ai_behavior(owner)) == 1
	var field_group := opening_land_group(owner,true) if behavior_one else -1
	var player_count := int(_dep_ai_economy.ai_force_units(battle.player_owner)) if behavior_one else 0
	for u in battle.units:
		if int(u.owner) != owner or u.is_building or not u.alive or u.die_t >= 0.0: continue
		if bool(u.get("attached",false)) or int(u.get("site_inside_uid",-1))>=0: continue
		var naval := UnitRoles.is_naval_technology(int(u.unit))
		if not naval and not UnitRoles.has_mobile_hp_technology(int(u.unit)) and not Targets.land_commander(u): continue
		var group := int(_dep_ai_economy.ai_group_of(u))
		if skip_groups.has(group) or _dep_ai_economy._working_construction_team(u) or _dep_ai_economy._ai_forming(u): continue
		if u.state != "idle" or u.get("hold",false):
			if naval: break
			continue
		if behavior_one and not naval:
			# 471896..471957 filters friendly field slots, not enemy targets.
			if field_group >= 0 and group == field_group:
				if player_count > AiConfig.HUMAN_WEAK_UNITS: break
				if u.get("officer",{}).is_empty(): continue
			if _dep_ai_economy.in_training_slot(u): continue
		var target := Targets.select(battle.units,u,battle.player_owner,battle.scenario_mission,int(battle.map_data.rows))
		if target.is_empty(): continue
		if _player_commands.apply_autonomous("attack",owner,int(u.uid),int(target.uid)):
			sent += 1
			if naval: break
	if sent > 0:
		print("AI 进攻：owner %d 投入 %d 个单位" % [owner, sent])

func ai_order_intercept(owner: int, focus: Dictionary, radius: float, skip_groups: Array = []) -> void:
	# The focus supplies an existing combat target, not an omniscient map query.
	var target = focus.get("target")
	if not target is Dictionary or not Targets.available(target,battle.player_owner): return
	var headquarters: Dictionary = {}
	for unit in battle.units:
		if int(unit.owner) == owner and int(unit.unit) in Config.HQ_TYPES and unit.alive and unit.die_t < 0 and not bool(unit.get("site",false)):
			headquarters = unit; break
	if headquarters.is_empty(): return
	var fp := Vector2(headquarters.ax,headquarters.ay)
	for u in battle.units:
		if int(u.owner) != owner or u.is_building or not u.alive or u.die_t >= 0.0 or not preload("res://simulation/definitions/combat_rules.gd").can_attack(u):
			continue
		if skip_groups.has(_dep_ai_economy.ai_group_of(u)): continue   # R10：撤退中的群不拦截
		if _dep_ai_economy._working_construction_team(u) or _dep_ai_economy._ai_forming(u) or bool(u.get("attached",false)): continue
		if u.state == "attack":
			continue
		if not Targets.ordinary_attacker(u): continue
		if absf(float(u.ax)-fp.x) > radius or absf(float(u.ay)-fp.y) > radius: continue
		_player_commands.apply_autonomous("attack", owner, int(u.uid), int(target.uid))

func ai_focus_unit(owner: int) -> Dictionary:
	for u in battle.units:
		if int(u.owner) == owner and not u.is_building and u.alive and u.die_t<0 and not bool(u.get("attached",false)) and int(u.get("site_inside_uid",-1)) < 0:
			var target = u.get("target")
			if not target is Dictionary or not Targets.available(target,battle.player_owner): continue
			return u
	return {}

func _nearest_enemy_threat(u: Dictionary) -> Dictionary:
	# R09：普通进攻/拦截只找**人类玩家方**，多敌军地图不会出现电脑互攻。
	var best: Dictionary = {}
	var bd := 1.0e12
	var my_owner := int(u.get("owner", -1))
	var player_side := my_owner == battle.player_owner
	for e in battle.units:
		if not e.alive or e.die_t >= 0.0 or bool(e.get("attached",false)):
			continue
		if not _dep_combat._hostile_owners(my_owner, int(e.owner)):
			continue
		if not player_side and int(e.owner) != battle.player_owner:
			continue                    # 显式冗余：AI 之间永远不是威胁
		var dx: float = e.ax - u.ax
		var dy: float = e.ay - u.ay
		var d2: float = dx * dx + dy * dy
		if d2 < bd:
			bd = d2
			best = e
	return best

func bind_dependencies(world: Object) -> void:
	_fire_fields = world.fire_fields
	_dep_ai_economy = world.ai_economy
	_dep_combat = world.combat
	_player_commands = world.player_commands
