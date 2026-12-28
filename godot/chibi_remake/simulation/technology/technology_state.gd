extends RefCounted
## Per-army research results. Scheduling and paid orders remain separate from effects.
const Technology = preload("res://simulation/definitions/technology_rules.gd")
const OfficerRules = preload("res://simulation/definitions/officer_grades.gd")
const Roles = preload("res://simulation/definitions/unit_roles.gd")
## 现有建筑多次升级时当前生命可超过修理上限。旧档也可能保留部队的额外生命。
## 存档与船内乘员按实际记录的奖励检验，重算科技不再追加这笔生命。
## 返回 -1 表示字段本身非法。
static func hp_ceiling(maximum: Variant, base: Variant, bonus: Variant, hq_completions := 0) -> float:
	if not (maximum is int or maximum is float) or not is_finite(float(maximum)) or float(maximum) < 0: return -1.0
	if not (base is int or base is float) or not is_finite(float(base)) or float(base) < 0: return -1.0
	if not (bonus is int or bonus is float) or not is_finite(float(bonus)) or float(bonus) < 0: return -1.0
	if float(bonus) > Technology.hp_per_level() * maxi(hq_completions,int(Technology.limits().level)): return -1.0
	return maxf(float(maximum), float(base) + float(bonus))

static func valid_hp(life: Variant, maximum: Variant, base: Variant, bonus: Variant, hq_completions := 0, record := {}) -> bool:
	if not (life is int or life is float) or not is_finite(float(life)) or float(life) < 0: return false
	var ceiling := hp_ceiling(maximum, base, bonus, hq_completions)
	if float(life) <= ceiling: return true
	# A reserve's last recovery pulse can exceed the officer's maximum by <10.
	return ceiling == OfficerRules.BODY_HP and base == maximum and bonus == 0 \
		and int(record.get("officerIndex", -1)) >= 0 and Roles.is_hero(int(record.get("unit", -1))) \
		and OfficerRules.valid_reserve_hp(float(life))

static func initial() -> Dictionary:
	# ship_war 在首次完成战船研究时写入，旧档未单列这项研究。
	return {"level":0, "bow":0, "weapon":0, "armor":0, "catapult":0, "ship_atk":0, "ship_def":0}

static func valid(value: Variant) -> bool:
	if not value is Dictionary: return false
	for key in value:
		if not Technology.limits().has(key): return false
		var number: Variant = value[key]
		if not (number is int or number is float): return false
		if key == "ship_atk" and number == 2 and not value.has("ship_war"): continue
		if not is_finite(float(number)) or float(number) != floorf(float(number)) or float(number) < 0 or float(number) > int(Technology.limits()[key]): return false
	return true

static func warship_upgraded(value: Dictionary) -> bool:
	# 旧档 ship_atk=2 同时表示快船和战船。光盘版为三个独立标志。
	return int(value.get("ship_war", 0)) == 1 or int(value.get("ship_atk", 0)) == 2

## 0x42743B 和面板 0x1174C 的实际按钮顺序。已完成的科技不重复收费。
static func dock_mask(value: Dictionary, tier: int, mission_id: int) -> int:
	var mask := 7 if tier >= 2 else (3 if tier == 1 else 1)
	var bow := int(value.get("bow", 0))
	var weapon := int(value.get("weapon", 0))
	if tier < 1 or bow < 1 or weapon < 1: return mask
	if int(value.get("ship_atk", 0)) == 0: mask |= 8
	if tier < 2 or bow != weapon or bow < 2: return mask
	if bow == 3 and not warship_upgraded(value): mask |= 16
	if int(value.get("ship_def", 0)) == 0:
		mask |= 32
	elif bow == 3:
		# 0x4274D1 在双三级且已有装甲时提前返回，双二级走另一分支。
		return mask
	if mission_id > 17: mask |= 64
	return mask

static func completed(value: Dictionary, index: int) -> bool:
	if index < 0 or index >= Technology.table().size(): return false
	var completion: Dictionary = Technology.table()[index].completion
	if completion.is_empty(): return false
	var key: String = completion.keys()[0]
	if key == "ship_war": return warship_upgraded(value)
	return int(value.get(key, 0)) >= int(completion[key])

## Completion is monotonic and idempotent, including replay after a save/restore.
static func complete(value: Dictionary, index: int) -> bool:
	if index < 0 or index >= Technology.table().size(): return false
	var completion: Dictionary = Technology.table()[index].completion
	if completion.is_empty() or completed(value, index): return false
	var key: String = completion.keys()[0]
	value[key] = int(completion[key])
	return true
