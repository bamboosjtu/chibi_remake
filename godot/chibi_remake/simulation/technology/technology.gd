extends Object
const CombatState = preload("res://simulation/combat/combat_state.gd")
const UnitLifecycle = preload("res://simulation/units/unit_lifecycle.gd")
const EffectsRuntime = preload("res://simulation/ports/battle_events.gd")
var _effects: EffectsRuntime
var _economy: RefCounted
const ClockRuntime = preload("res://simulation/core/battle_clock.gd")
var _clock: ClockRuntime
const Technology = preload("res://simulation/definitions/technology_rules.gd")
const TechState = preload("res://simulation/technology/technology_state.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
const Roles = preload("res://simulation/definitions/unit_roles.gd")
## technology: composed battle behavior.
const State = preload("res://simulation/state/battle_state.gd")
var battle: State
var research_sites := preload("res://simulation/technology/research_sites.gd").new()


func _init(data: State) -> void:
	battle = data

func _is_worker_unit(u: Dictionary) -> bool:
	return Roles.is_worker(int(u.get("unit", -1)))

func _is_harvester_unit(u: Dictionary) -> bool:
	return Roles.can_harvest(int(u.get("unit", -1)))

func _ai_side(owner: int) -> Dictionary:
	for i in range(battle.scenario_sides.size()):
		var sd: Dictionary = battle.scenario_sides[i]
		if int(sd.get("owner", -1)) == owner:
			return sd
	return {}

func ai_tech_gate(owner: int) -> int:
	var sd := _ai_side(owner)
	var init: Array = sd.get("init", [])
	return int(init[1]) if init.size() > 1 else 0

func production_level(owner: int) -> int:
	# CB.EXE 0x46C77B..46C80D：失去全部已建成帅帐时按零级生产。
	for u in battle.units:
		if int(u.owner) == owner and int(u.unit) in Config.HQ_TYPES and u.alive and u.die_t < 0 and not u.get("site", false):
			return clampi(int(_tech_for(owner).get("level", 0)), 0, int(Technology.limits().level))
	return 0

func dock_mask(owner: int) -> int:
	if owner != battle.player_owner:
		# 0x466500、0x466C90 只训练快船和运输船。后者检查人类玩家的升级字节。
		return 5 if production_level(battle.player_owner) >= 1 else 1
	return TechState.dock_mask(battle.player_tech, production_level(owner), battle.scenario_mission)

func tech_row(idx: int) -> Dictionary:
	if idx < 0 or idx >= Technology.table().size():
		return {}
	return Technology.table()[idx]

func tech_is_sell(idx: int) -> bool:
	# 12–17 是卖资源行（§11.3 尾注：不是经济研究）。
	return not tech_row(idx).is_empty() and tech_row(idx).has("sell")

func _tech_line_of(idx: int) -> String:
	for line in Technology.lines().keys():
		var ids: Array = Technology.lines()[line]
		if ids.has(idx):
			return str(line)
	return ""

func _tech_line_pos(idx: int) -> int:
	var line := _tech_line_of(idx)
	if line == "":
		return -1
	var ids: Array = Technology.lines()[line]
	return ids.find(idx)

func _tech_line_progress(line: String, owner := -1) -> int:
	var state := _tech_for(battle.player_owner if owner < 0 else owner)
	match line:
		"hq": return int(state.get("level", 0))
		"bow": return int(state.get("bow", 0))
		"weapon": return int(state.get("weapon", 0))
		"armor": return int(state.get("armor", 0))
		"catapult": return int(state.get("catapult", 0))
		"ship": return int(TechState.completed(state,20)) + int(TechState.completed(state,21)) + int(TechState.completed(state,22))
	return 0

func tech_is_completed(idx: int) -> bool:
	return TechState.completed(battle.player_tech, idx)

func tech_is_next(idx: int) -> bool:
	if tech_is_sell(idx): return true
	var line := _tech_line_of(idx)
	if line == "": return false
	if line == "ship": return tech_unlocked(idx)
	return _tech_line_pos(idx) == _tech_line_progress(line)

func tech_rows_for_building(bid: int) -> Array:
	var out: Array = []
	# 0x426E40 只启用满足前置的按钮。订单入口另行检查费用。
	for line in Technology.building_lines(bid):
		for idx in Technology.lines()[line]:
			if tech_unlocked(int(idx)): out.append(int(idx))
	return out

func tech_cost(idx: int) -> Dictionary:
	var row := tech_row(idx)
	var out := {"gold": 0.0, "wood": 0.0, "stone": 0.0, "food": 0.0}
	if row.is_empty():
		return out
	var v: Array = row.get("v", [])
	if tech_is_sell(idx):
		var kind := str(row.get("sell", ""))
		var amount := 0.0
		if kind == "wood" and v.size() > 1:
			amount = float(v[1])
		elif kind == "stone" and v.size() > 2:
			amount = float(v[2])
		elif kind == "food" and v.size() > 3:
			amount = float(v[3])
		if out.has(kind):
			out[kind] = amount
		return out
	out["gold"] = float(v[0]) if v.size() > 0 else 0.0
	out["wood"] = float(v[1]) if v.size() > 1 else 0.0
	out["stone"] = float(v[2]) if v.size() > 2 else 0.0
	out["food"] = float(v[3]) if v.size() > 3 else 0.0
	return out

func tech_gold_gain(idx: int) -> float:
	if not tech_is_sell(idx):
		return 0.0
	var v: Array = tech_row(idx).get("v", [])
	return float(v[0]) if v.size() > 0 else 0.0

func tech_cost_text(idx: int) -> String:
	var cost := tech_cost(idx)
	if tech_is_sell(idx):
		var kind := str(tech_row(idx).get("sell", ""))
		var label: String = str({"wood": "木", "stone": "铁", "food": "粮"}.get(kind, "?"))
		return "金+%.0f %s−%.0f" % [tech_gold_gain(idx), str(label), float(cost.get(kind, 0.0))]
	var keys: Array = ["gold", "food", "wood", "stone"]
	var names: Array = ["金", "粮", "木", "铁"]
	var parts: PackedStringArray = PackedStringArray()
	for i in range(keys.size()):
		var val := float(cost.get(keys[i], 0.0))
		if val > 0.0:
			parts.append("%s%.0f" % [str(names[i]), val])
	return " ".join(parts) if parts.size() > 0 else "免费"

func tech_effect_desc(idx: int) -> String:
	match idx:
		0, 1, 2: return "现有建筑生命值 +%d（箭楼除外），解锁更高生产档位" % Technology.hp_per_level()
		3, 4, 5: return "普通兵种各档射击加成：%s" % _tech_four_effects(idx)
		6, 7, 8: return "普通兵种各档近战加成：%s" % _tech_four_effects(idx)
		9, 10, 11: return "普通兵种各档防御加成：%s" % _tech_four_effects(idx)
		12, 13, 14, 15, 16, 17: return tech_cost_text(idx)
		18, 19: return "投石车攻击加成 +%d" % (int(tech_row(idx).v[4]))
		20: return "快船射击加成 +%d" % tech_row(idx).v[4]
		21: return "战船射击 +%d，连船防御 +%d" % [tech_row(idx).v[4], tech_row(idx).v[4]]
		22: return "快船防御 +%d，战船防御 +%d" % [tech_row(idx).v[4], tech_row(idx).v[5]]
	return ""

func _tech_four_effects(idx: int) -> String:
	var values: Array = Technology.table()[idx].v
	return "+%d / +%d / +%d / +%d" % [values[4],values[5],values[6],values[7]]

func tech_tip(idx: int) -> String:
	if tech_is_sell(idx):
		return "占用钱庄%dtick，开始扣除资源，完成获得金钱，取消返还75%%资源" % Technology.ticks()
	return "预计%.1f秒，费用开始即扣，完成时生效" % (Technology.ticks() * _clock.period())

func tech_block_reason(idx: int) -> String:
	var row := tech_row(idx)
	if row.is_empty(): return "无此科技"
	if tech_is_sell(idx): return ""
	if tech_is_completed(idx): return "「%s」已研发" % row.name
	var line := _tech_line_of(idx)
	if line == "": return "未知科技线"
	if line == "ship":
		var bit := 1 << (idx - 17)
		if (dock_mask(battle.player_owner) & bit) != 0: return ""
		if idx == 20: return "需二级大本营、弓术一级和兵器一级"
		if idx == 21: return "需三级大本营、弓术三级和兵器三级"
		return "需三级大本营，弓术和兵器同为二级或三级"
	var pos := _tech_line_pos(idx)
	var prog := _tech_line_progress(line)
	if pos > prog:
		var first_missing := tech_row(int(Technology.lines()[line][prog]))
		return "需先完成「%s」" % first_missing.name
	# 0x426E62..42728E 读取 BATTLE.EXP 关卡门槛和各类已建建筑标记。
	if line in ["hq", "bow", "weapon", "armor"] and ai_tech_gate(battle.player_owner) < pos + 2:
		return "本关尚未开放此项升级"
	match idx:
		0:
			if not _has_player_building([4, 5]): return "需先建成木材场"
			if not _has_player_building([2, 3]): return "需先建成武器库"
		1:
			if not _has_player_building([6, 7]): return "需先建成骑兵所"
			if not _has_player_building([8, 9]): return "需先建成车兵所"
		2:
			if int(battle.player_tech.get("bow", 0)) < 2: return "需弓术二级"
			if int(battle.player_tech.get("weapon", 0)) < 2: return "需兵器二级"
		3:
			if not _has_player_building([14, 15]): return "需先建成弓兵所"
		6, 7, 8, 9, 10, 11:
			if not _has_player_building([12, 13]): return "需先建成步兵所"
		18, 19:
			if production_level(battle.player_owner) < pos + 1: return "需升级大本营"
	return ""

func tech_unlocked(idx: int) -> bool:
	return tech_block_reason(idx) == ""

func _player_unit_count() -> int:
	return _combat_member_count(battle.player_owner)

func _combat_member_count(owner: int) -> int:
	var n := 0
	for u in battle.units:
		if u.get("attached",false): continue
		if bool(u.get("alive", false)) and u.die_t < 0 and not bool(u.is_building) and not _is_harvester_unit(u) and float(u.get("attack",0)) > 0 and u.get("officer", {}).is_empty() and int(u.get("owner", -1)) == owner:
			n += 1
	return n

func _has_player_building(ids: Array) -> bool:
	for u in battle.units:
		# 只算**建成**的建筑：工地（site=true）还没完工，不能当帅帐升级前置。
		if bool(u.get("alive", false)) and u.die_t < 0 and bool(u.is_building) and not bool(u.get("site", false)) \
				and int(u.get("owner", -1)) == battle.player_owner and ids.has(int(u.get("unit", -1))):
			return true
	return false

func _research_for_building(building: Dictionary) -> Dictionary:
	if building.is_empty(): return {}
	for job in battle.research_jobs:
		if int(job.buildingUid) == int(building.uid): return job
	return {}

func _selected_research_building(actors = null) -> Dictionary:
	var selected: Array = battle.selected if actors == null else actors
	for building in selected:
		if building is Dictionary and battle.units.any(func(u):return is_same(u,building)) and building.is_building and int(building.owner) == battle.player_owner:
			return building
	return {}

func cancel_destroyed_building(uid: int) -> void:
	battle.research_jobs = battle.research_jobs.filter(func(job): return int(job.buildingUid) != uid)
	for building in battle.units:
		if int(building.uid)==uid:
			research_sites.lost(building,battle.units,battle.player_owner,battle.player_tech)
			break

func _building_work_busy(building: Dictionary) -> bool:
	return bool(building.get("site",false)) or battle.trainings.any(func(tr):return is_same(tr.b,building)) or not _research_for_building(building).is_empty()

func _queue_research(owner: int, building: Dictionary, idx: int, ai_dispatch := false) -> bool:
	if idx < 0 or idx >= Technology.table().size() or building.is_empty(): return false
	if not battle.units.any(func(u):return is_same(u,building)) or not building.alive or building.die_t >= 0 or int(building.owner) != owner or not building.is_building or _building_work_busy(building): return false
	var line := _tech_line_of(idx)
	var lines: Array = Technology.building_lines(int(building.unit))
	if ai_dispatch and int(building.unit) in [4,5]: lines = ["bow"]
	if not lines.has(line): return false
	if owner == battle.player_owner:
		if not tech_unlocked(idx): return false
	elif line == "ship":
		if TechState.completed(_tech_for(owner), idx): return false
	elif not tech_is_sell(idx) and _tech_line_pos(idx) != _tech_line_progress(line,owner):
		return false
	if battle.research_jobs.any(func(job):return int(job.owner) == owner and int(job.tech) == idx and not tech_is_sell(idx)): return false
	var cost := tech_cost(idx)
	if not _economy.pay(owner,cost): return false
	battle.research_jobs.append({"buildingUid":int(building.uid),"owner":owner,"tech":idx,"t":0,"cost":cost})
	if building in battle.selected: _effects.visual("update_panel")
	return true

func _start_tech(idx: int, actors = null) -> bool:
	if battle.game_end != 0: return false
	var building := _selected_research_building(actors)
	if building.is_empty():
		_effects.feedback("先选中已建成的科技建筑"); return false
	if _building_work_busy(building):
		_effects.feedback("该建筑正在工作，请先取消或等待完成"); return false
	var reason := tech_block_reason(idx)
	if reason != "":
		_effects.feedback("无法研究：" + reason); return false
	if not _queue_research(battle.player_owner,building,idx):
		_effects.feedback("无法开始：检查建筑、前置研究及资源"); return false
	_effects.feedback("开始%s「%s」：%s" % ["出售" if tech_is_sell(idx) else "研究",str(tech_row(idx).get("name","?")),tech_cost_text(idx)])
	return true

func _process_tech(_delta: float) -> void:
	var by_uid := {}
	if not battle.research_jobs.is_empty():
		for unit in battle.units: by_uid[int(unit.uid)] = unit
	for i in range(battle.research_jobs.size()-1,-1,-1):
		var job: Dictionary = battle.research_jobs[i]
		var building: Dictionary = by_uid.get(int(job.buildingUid), {})
		if building.is_empty() or not building.alive or building.die_t >= 0 or int(building.owner) != int(job.owner):
			battle.research_jobs.remove_at(i); continue
		job.t = int(job.t) + 1
		if int(job.t) < Technology.ticks(): continue
		battle.research_jobs.remove_at(i)
		if tech_is_sell(int(job.tech)):
			var balance: Dictionary = _economy.balance(int(job.owner))
			balance.gold += tech_gold_gain(int(job.tech)); _economy.write(int(job.owner),balance)
		else: _apply_tech_effects(int(job.tech),int(job.owner),int(building.uid))
		if building in battle.selected: _effects.visual("update_panel")

func _tech_for(owner: int) -> Dictionary:
	if owner == battle.player_owner: return battle.player_tech
	if not battle.army_tech.has(owner): battle.army_tech[owner] = TechState.initial()
	return battle.army_tech[owner]

func _effect_levels(owner: int) -> Dictionary:
	var progress:=_tech_for(owner)
	return research_sites.effects(progress) if owner==battle.player_owner else progress

func _apply_tech_effects(idx: int, owner := -1, building_uid := -1) -> void:
	if owner < 0: owner = battle.player_owner
	if owner <= 0 or battle.scenario_sides.all(func(side): return int(side.owner) != owner): return
	var state := _tech_for(owner)
	if not TechState.complete(state, idx): return
	if owner==battle.player_owner and building_uid>=0:research_sites.finish(building_uid,idx)
	for unit in battle.units:
		if not unit.alive or unit.die_t >= 0 or int(unit.owner) != owner: continue
		# 0x422354..422496 只给现有建筑（类 1/2/5/6，除箭楼）加当前生命。
		if idx in [0, 1, 2] and unit.is_building and int(unit.unit) not in [18, 19, 21]:
			var increment := Technology.hp_per_level()
			var previous := maxf(float(unit.get("tech_hp_bonus", 0)), float(unit.maxhp) - float(unit.base_maxhp))
			var awards:=research_sites.hq_completions if owner==battle.player_owner else 0
			unit["tech_hp_bonus"] = minf(previous + increment, increment * maxi(awards,int(Technology.limits().level)))
			UnitLifecycle.set_hp(unit, float(unit.hp) + increment)
		_apply_tech_bonuses(unit)
	if owner == battle.player_owner: _effects.feedback("研究完成：%s" % str(tech_row(idx).get("name", "?")))
	print("TECH: owner%d completed %d 「%s」 %s" % [owner,idx,str(tech_row(idx).get("name", "?")),str(state)])

func _cancel_tech(actors = null) -> bool:
	var building := _selected_research_building(actors)
	var job := _research_for_building(building)
	if not job.is_empty():
		_economy.refund(int(job.owner),job.cost); battle.research_jobs.erase(job)
		if building in battle.selected: _effects.visual("update_panel")
		_effects.feedback("已取消研究，返还75%费用"); return true
	return false

func _display_research() -> Dictionary:
	var job := _research_for_building(_selected_research_building())
	return job

func tech_research_active() -> bool:
	return not _display_research().is_empty()

func tech_research_name() -> String:
	return str(tech_row(int(_display_research().get("tech",-1))).get("name",""))

func tech_research_remaining() -> int:
	var job := _display_research()
	return maxi(0,Technology.ticks()-int(job.get("t",0))) if not job.is_empty() else 0

func _is_water_unit(u: Dictionary) -> bool:
	return Roles.is_naval_technology(int(u.get("unit", -1)))

func _is_melee_unit(u: Dictionary) -> bool:
	if bool(u.get("is_building", false)) or _is_harvester_unit(u) or _is_water_unit(u):
		return false
	return Roles.is_melee_technology(int(u.get("unit", -1)))

func _apply_tech_bonuses(u: Dictionary) -> void:
	var owner := int(u.get("owner", -1))
	if owner <= 0: return
	var state := _effect_levels(owner)
	if not u.has("base_maxhp"):
		UnitLifecycle.set_base_maxhp(u, float(u.get("maxhp", 0.0)))
	var base_max := float(u.get("base_maxhp", 0.0))
	var level := int(state.get("level", 0))
	if bool(u.get("is_building", false)) and int(u.unit) < 27 and int(u.unit) not in [18, 19]:
		# 0x4254D0 与 0x42237A/3E7/454：三档都写入 400，当前生命不在此处重算。
		var bonus := Technology.hp_per_level() if level > 0 else 0.0
		UnitLifecycle.set_maxhp(u, base_max + bonus)
		# 兼容旧档中按等级累加的建筑上限，保留已存生命且不再额外加血。
		if float(u.hp) > float(u.maxhp):
			u["tech_hp_bonus"] = maxf(float(u.get("tech_hp_bonus", 0)), float(u.hp) - base_max)
	# 四列效果按兵种档位取值，武将计算器只使用武力与品级，不套普通兵种加成。
	CombatState.set_attack_bonus(u, 0.0)
	CombatState.set_attack_b_bonus(u, 0.0)
	CombatState.set_defence_bonus(u, 0.0)
	CombatState.set_defence_b_bonus(u, 0.0)
	if preload("res://simulation/definitions/combat_rules.gd").hero(u): return
	var category := _combat_tech_category(int(u.unit))
	if category >= 0:
		CombatState.set_attack_bonus(u, _combat_tech_value("weapon", 6, category, owner))
		CombatState.set_attack_b_bonus(u, _combat_tech_value("bow", 3, category, owner))
		CombatState.set_defence_bonus(u, _combat_tech_value("armor", 9, category, owner))
		CombatState.set_defence_b_bonus(u, u.defence_bonus)
	elif not _is_water_unit(u):
		# 425946 / 425C63 / 425F53 use column -1 for unranked types,
		# including buildings and workers. Eligibility still uses base stats.
		CombatState.set_attack_b_bonus(u, _catapult_tech_value(owner) if int(u.unit) == 34 else _combat_tech_value("weapon", 6, 3, owner))
		CombatState.set_defence_bonus(u, _combat_tech_value("bow", 3, 3, owner))
		CombatState.set_defence_b_bonus(u, _combat_tech_value("armor", 9, 3, owner))
	if _is_water_unit(u):
		# 水军专用研究位只替换B攻击与两种防御，A攻击仍走普通兵种档位。
		var fast := int(state.get("ship_atk", 0)) > 0
		var warship := TechState.warship_upgraded(state)
		var armored := int(state.get("ship_def", 0)) > 0
		match int(u.unit):
			46:
				CombatState.set_attack_b_bonus(u, float(Technology.table()[20].v[4]) if fast else 0.0)
				CombatState.set_defence_bonus(u, float(Technology.table()[22].v[4]) if armored else 0.0)
			48:
				CombatState.set_attack_b_bonus(u, float(Technology.table()[21].v[4]) if warship else 0.0)
				CombatState.set_defence_bonus(u, float(Technology.table()[22].v[5]) if armored else 0.0)
			49:
				# 4258CB / 425BD9 / 425EC9：连船B攻取投石车研究，防取战船研究。
				CombatState.set_attack_b_bonus(u, _catapult_tech_value(owner))
				CombatState.set_defence_bonus(u, float(Technology.table()[21].v[4]) if warship else 0.0)
		CombatState.set_defence_b_bonus(u, u.defence_bonus)

func _catapult_tech_value(owner := -1) -> float:
	if owner < 0: owner = battle.player_owner
	var level := clampi(int(_effect_levels(owner).get("catapult", 0)), 0, 2)
	return float(Technology.table()[17+level].v[4]) if level > 0 else 0.0

func _combat_tech_category(unit_id: int) -> int:
	return Roles.technology_category(unit_id)

func _combat_tech_value(key: String, first_row: int, category: int, owner := -1) -> float:
	if owner < 0: owner = battle.player_owner
	var level := clampi(int(_effect_levels(owner).get(key, 0)), 0, 3)
	if level == 0: return 0.0
	var raw := int(Technology.table()[first_row + level - 1].v[4 + category]) & 255
	return float(raw - 256 if raw >= 128 else raw)

func bind_dependencies(world: Object) -> void:
	_clock = world.clock
	_economy = world.economy
	_effects = world.effects
