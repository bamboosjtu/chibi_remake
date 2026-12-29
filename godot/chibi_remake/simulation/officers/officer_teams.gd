extends Object
const UnitLifecycle = preload("res://simulation/units/unit_lifecycle.gd")
const CommandState = preload("res://simulation/commands/command_state.gd")
const UnitPath = preload("res://simulation/movement/unit_path.gd")
const NavRuntime = preload("res://simulation/navigation/nav.gd")
var _nav: NavRuntime
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
const Balance = preload("res://simulation/definitions/balance_rules.gd")
const Roles = preload("res://simulation/definitions/unit_roles.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
const Progression = preload("res://simulation/officers/officer_progression.gd")
# 41B1A0 indexes the second WAVE.EXP table. Our catalog includes the 12
# preceding music entries, so effect 0x6A is victory.wav (118), not died2.
const PROMOTION_SOUND_ID := 12 + 0x6A
const FLAGSHIP := 52
## officer teams: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
var battle: State
var _dep_abilities: Object
var _dep_battle_simulation: Object
var _dep_combat: Object
var _dep_command_groups: Object
var _dep_entity_factory: Object
var _dep_interaction_paths: Object
var _dep_movement: Object
var _dep_officer_pool: Object
var _dep_production: Object
var _dep_spatial_index: Object
var _dep_technology: Object

func _init(data: State) -> void:
	battle = data

func _grant_officer_exp(u: Dictionary, amount: float, source: StringName = &"combat") -> void:
	if amount < 0.0:
		return
	var commander: Dictionary = _dep_command_groups._commander_for(u)
	var off: Dictionary = commander.get("officer", {})
	if off.is_empty():
		return
	var promoted := Progression.award(off, int(amount))
	_dep_officer_pool._sync_officer_to_pool(off)
	if promoted and int(commander.owner) == battle.player_owner and _effects != null:
		var message := str(Progression.data.levelUp.message)
		match source:
			&"delivery": message = "采集有功，晋升一级"
			&"construction": message = "建造有功，晋升一级"
			&"event": message = "晋升一级"
		_effects.feedback("%s：%s（%d级 · %s）" % [str(off.get("name","")),message,int(off.level),_dep_combat.officer_rank_name(off)])
		_effects.sound("play_id", [PROMOTION_SOUND_ID])
	if _effects != null:_effects.visual("update_panel", [])

# MED loading and order 14 both call 0045D810. 00442EB9 chooses the
# flagship body for a naval team, while 00442FD9 keeps the officer's HP.
func commander_type(member: Dictionary, officer: Dictionary) -> int:
	return FLAGSHIP if Roles.is_naval(int(member.unit)) else int(officer.get("heroType", -1))

func initialize_commander(commander: Dictionary, officer: Dictionary) -> void:
	_dep_entity_factory._attach_officer(commander, officer)
	UnitLifecycle.set_base_maxhp(commander, float(officer.get("hp", commander.base_maxhp)))
	UnitLifecycle.set_maxhp(commander, commander.base_maxhp)
	var reserve: Dictionary = officer.get("reserve", {})
	UnitLifecycle.set_hp(commander, float(reserve.get("hp", commander.base_maxhp)))
	if not reserve.is_empty():
		UnitLifecycle.set_mou(commander, float(reserve.mou))
		officer.erase("reserve")
	_dep_technology._apply_tech_bonuses(commander)

func _form_hero_unit(u: Dictionary, idx: int, actors = null) -> bool:
	if _dep_production._army_count(int(u.owner)) >= Balance.army_cap() or _dep_production._commander_count(int(u.owner)) >= Balance.commander_cap(): return false
	if u.is_building or not u.alive or u.die_t >= 0.0 or _dep_officer_pool.officer_in_use(idx): return false
	var o: Dictionary = _dep_officer_pool._officer_by_index(idx)
	if not _dep_officer_pool.can_deploy(o): return false
	var naval := Roles.is_naval(int(u.unit))
	if naval and not _nav.has_water: return false
	var hero_type := commander_type(u, o)
	var meta: Dictionary = battle.map_data.units.get(str(hero_type), {})
	if meta.is_empty() or _dep_entity_factory._sheet_ref_for(hero_type, int(u.owner)) == "": return false
	var members: Array = []
	for member in battle.selected if actors == null else actors:
		if Roles.is_naval(int(member.unit)) != naval: continue
		if member.alive and member.die_t < 0.0 and not member.is_building and member.owner == u.owner and member.get("officer", {}).is_empty() and int(member.get("group_officer", -1)) < 0:
			members.append(member)
			if members.size() == Balance.team_max_members(): break
	if members.is_empty(): return false
	var w := int(meta.get("w", 64))
	var h := int(meta.get("h", 64))
	var layer := 1 if naval else 0
	var first: Dictionary = members[0]
	var anchor_y := float(first.ay) if naval else float(first.ay) - battle.tile_hh * 2
	var want_cell := _nav.near_walkable(_nav.cell_of_px(first.ax, anchor_y), layer)
	var cell: Vector2i = _dep_spatial_index._free_unit_cell(want_cell, layer, -1, hero_type)
	if cell.x < 0: return false
	var anchor := _nav.anchor_of(cell.x, cell.y)
	var commander: Dictionary = _dep_entity_factory._make_unit({"unit": hero_type, "owner": int(u.owner), "A": cell.x, "B": cell.y,
		"px": anchor.x - w * 0.5, "py": anchor.y - h, "w": w, "h": h,
		"tail": [], "sheet": _dep_entity_factory._sheet_ref_for(hero_type, int(u.owner))}, false)
	initialize_commander(commander, o)
	commander.team_kind="worker" if members.any(func(member):return _dep_technology._is_harvester_unit(member)) else "combat"
	UnitLifecycle.append_to_units(battle, commander)
	if actors == null or battle.selected == actors: CommandState.replace_selection(battle, [commander])
	for member in members:
		member.group_officer = idx
	_dep_battle_simulation._place_unit(commander)
	return true

func _order_disband(actors = null) -> int:
	var selection_unchanged: bool = actors == null or battle.selected == actors
	var leaders: Array = []
	var members: Array = []
	var detached := 0
	for unit in battle.selected if actors == null else actors:
		if not battle.units.any(func(current): return is_same(current,unit)): continue
		if unit.alive and unit.die_t<0 and int(unit.owner)==battle.player_owner and unit.get("officer",{}).is_empty() and int(unit.get("group_officer",-1))>=0:
			members.append(unit)
		if unit.alive and unit.die_t<0 and not bool(unit.get("attached",false)) and unit.owner == battle.player_owner and not (unit.get("officer", {}) as Dictionary).is_empty():
			leaders.append(unit)
	for leader in leaders:
		var position := battle.units.find_custom(func(current): return int(current.uid)==int(leader.uid) and is_same(current,leader))
		if position < 0: continue
		# Unassign while the complete original team is still identifiable.
		_unassign_officer(leader)
		if battle.jimou_caster == leader:
			_dep_abilities._reset_jimou()
		UnitLifecycle.set_alive(leader, false)
		_dep_battle_simulation._free_unit_at(position)
	for member in members:
		if int(member.group_officer) >= 0:
			member.group_officer = -1
			detached += 1
		if member.state == "build": _dep_command_groups._cancel_unit_command(member)
	if selection_unchanged: CommandState.replace_selection(battle, [])
	if not leaders.is_empty():
		_effects.feedback("部队已解散（%d 队），成员保留，可重新组建" % leaders.size())
	if detached>0:_effects.feedback("%d 名成员已解除编组" % detached)
	return leaders.size()+detached

func _order_join(target: Dictionary, actors = null) -> int:
	var leader: Dictionary = target if not target.get("officer", {}).is_empty() else _dep_command_groups._commander_for(target)
	if leader.is_empty() or not bool(leader.get("alive", false)) or int(leader.owner) != battle.player_owner or leader.is_building:
		_effects.feedback("加入需要点击我方带将队伍")
		return 0
	var idx := int(leader.officer.index)
	var members: Array = battle.units.filter(func(u): return bool(u.alive) and u.die_t < 0 and int(u.owner) == battle.player_owner and int(u.get("group_officer", -1)) == idx)
	var room := Balance.team_max_members() - members.size()
	var count := 0
	for member in (battle.selected if actors == null else actors).duplicate():
		if room <= 0: break
		if not bool(member.alive) or member.is_building or member.die_t >= 0 or int(member.owner) != battle.player_owner or bool(member.get("attached", false)) or not member.get("officer", {}).is_empty() or int(member.get("group_officer", -1)) >= 0: continue
		var path: Array = _dep_interaction_paths._edge_interaction_path(member, leader)
		if path.is_empty(): continue
		_dep_command_groups._cancel_unit_command(member)
		member.state = "join"; member.join_target_uid = int(leader.uid)
		UnitPath.set_points(member, path); UnitPath.reset_cursor(member)
		count += 1; room -= 1
	_effects.feedback("已派出%d名成员加入队伍" % count if count > 0 else "队伍已满或无法靠近")
	return count

func _assign_officer_to(u: Dictionary, idx: int) -> bool:
	if u.is_building or not u.alive or u.die_t >= 0.0:
		print("组建：目标不是可指派的部队")
		return false
	if _dep_officer_pool.officer_in_use(idx) and not _dep_officer_pool._officer_held_only_by_selection(idx):
		print("组建：武将 %d 已被占用（原版 CTRL_GROUP_Create_Error）" % idx)
		return false
	if int(u.get("officer", {}).get("index", -1)) == idx: return true
	var o: Dictionary = _dep_officer_pool._officer_by_index(idx)
	if not _dep_officer_pool.can_deploy(o): return false
	# 只被选中部队持有 → 先从原持有者移出（原版 CTRL_GROUP_Sub），再指派
	for u2 in battle.units:
		if u2 == u or not u2.alive:
			continue
		var o2 = u2.get("officer", null)
		if (o2 is Dictionary) and int((o2 as Dictionary).get("index", -1)) == idx:
			_unassign_officer(u2)
	if int(u.get("officer", {}).get("index", -1)) >= 0 and int(u.officer.index) != idx:
		_unassign_officer(u)
	initialize_commander(u, o)
	print("组建：%s ← 「%s」%s 武力=%.0f 智力=%.0f HP=%.0f" % [

		str(u.get("name", "?")), str(o.get("name", "?")).replace(" ", ""),
		str(o.get("heroTypeName", "?")),
		float(o.get("might", 0)), float(o.get("intellect", 0)), float(u.get("hp", 0))])
	return true

func _unassign_officer(u: Dictionary, killed := false) -> void:
	var previous := int(u.get("officer", {}).get("index", -1))
	if previous >= 0:
		_dep_officer_pool.return_officer(u, killed)
		# Capture the team's identities before unlinking the officer. Death starts
		# here; _finish_death runs later, after the officer field is already empty.
		_dep_battle_simulation._clear_officer_control_groups(previous,int(u.owner),int(u.uid))
		for member in battle.units:
			if member.owner == u.owner and int(member.get("group_officer", -1)) == previous:
				member["group_officer"] = -1
	u["officer"] = {}
	u["officer_might"] = 0.0
	u["officer_intellect"] = 0.0

func _order_form_up(officer_index: int, actors = null) -> bool:
	var done := 0
	for u in (battle.selected if actors == null else actors).duplicate():
		if u.is_building or not u.alive:
			continue
		if _form_hero_unit(u, officer_index, actors):
			done += 1
			break          # 一个武将只带一支部队（占用位唯一）
	if done == 0:
		_effects.visual("feedback", ["组建失败"])
	else:
		_effects.visual("feedback", ["组建完成"])
		_auto_assign_new_team(officer_index)
	return done > 0

func _auto_assign_new_team(officer_index: int) -> void:
	var ids: Array = []
	for u in battle.units:
		if not bool(u.get("alive", false)) or u.die_t >= 0.0 or int(u.owner) != battle.player_owner: continue
		if int(u.get("officer", {}).get("index", -1)) == officer_index or int(u.get("group_officer", -1)) == officer_index:
			ids.append(int(u.uid))
	if ids.is_empty(): return
	for n in range(1, 10):
		var old: Array = battle.control_groups.get(n, [])
		if old.any(func(uid): return int(uid) in ids):
			for uid in ids:
				if not old.has(uid): old.append(uid)
			CommandState.set_control_groups_entry(battle, n, old)
			return
	for n in range(1, 10):
		if _dep_command_groups._group_units(n, true).is_empty():
			CommandState.set_control_groups_entry(battle, n, ids)
			return

func _process_officer_recovery() -> void:
	if battle.sim_tick % 100 != 0:
		return
	_dep_officer_pool.recover_reserves()
	for u in battle.units:
		if not bool(u.get("alive", false)) or u.die_t >= 0.0 or bool(u.is_building):
			continue
		var off: Dictionary = u.get("officer", {})
		if off.is_empty():
			continue
		# CB.EXE 45B447 checks the roster's deployed flag (442FCF), not the
		# unit's temporary inspiration status. Test the threshold before +5.
		var points := float(u.get("mou", 0.0))
		if points < 2.0 * float(off.get("intellect", 0.0)) + 15.0:
			UnitLifecycle.set_mou(u, points + 5.0)

func bind_dependencies(world: Object) -> void:
	_dep_abilities = world.abilities
	_dep_battle_simulation = world.battle_simulation
	_dep_combat = world.combat
	_dep_command_groups = world.command_groups
	_dep_entity_factory = world.entity_factory
	_dep_interaction_paths = world.interaction_paths
	_dep_movement = world.movement
	_dep_officer_pool = world.officer_pool
	_dep_production = world.production
	_dep_spatial_index = world.spatial_index
	_dep_technology = world.technology
	_effects = world.effects
	_nav = world.nav


func step_join(u: Dictionary, delta: float) -> void:
	var leader: Dictionary = {}
	for candidate in battle.units:
		if int(candidate.uid) == int(u.get("join_target_uid", -1)): leader = candidate; break
	if leader.is_empty() or not bool(leader.alive) or leader.die_t >= 0 or leader.get("officer", {}).is_empty() or int(leader.owner) != int(u.owner):
		_dep_command_groups._cancel_unit_command(u)
	elif _dep_interaction_paths._edge_cell_distance(u, leader) <= Config.EDGE_DISTANCE:
		var idx := int(leader.officer.index)
		var members: Array = battle.units.filter(func(member): return bool(member.alive) and member.die_t < 0 and int(member.owner) == int(u.owner) and int(member.get("group_officer", -1)) == idx)
		_dep_command_groups._cancel_unit_command(u)
		if members.size() < Balance.team_max_members():
			u.group_officer = idx
			_auto_assign_new_team(idx)
			_effects.feedback("已加入%s的队伍" % str(leader.officer.name).replace(" ", ""))
		else: _effects.feedback("该队伍已满15名成员")
	else:
		if u.path.is_empty(): UnitPath.set_points(u, _dep_interaction_paths._edge_interaction_path(u, leader)); UnitPath.reset_cursor(u)
		if u.path.is_empty(): _dep_command_groups._cancel_unit_command(u); _effects.feedback("无法靠近该队伍")
		else: _dep_movement._follow(u, delta)
