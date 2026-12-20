extends RefCounted
const Config = preload("res://simulation/definitions/battle_config.gd")
## Slot-order target selection from research/60-ai, independent of distance and view.
static func available(unit: Dictionary, player: int) -> bool:
	return int(unit.get("owner",-1)) == player and bool(unit.get("alive",false)) \
		and float(unit.get("hp",0)) > 0 and float(unit.get("die_t",-1)) < 0 \
		and not bool(unit.get("attached",false)) and int(unit.get("site_inside_uid",-1)) < 0

static func ordinary(unit: Dictionary) -> bool:
	var kind := int(unit.get("unit",-1))
	return kind >= 0 and kind not in [22,24,25,Config.FLAG_TYPE] and not unit.get("decor",false)

static func ordinary_attacker(unit: Dictionary) -> bool:
	return (unit.get("officer",{}) as Dictionary).is_empty() and int(unit.get("unit",-1)) in [32,34,36,37,38,39,40,41,42,43,44,45,46,48,49]

## 00464CA9 and 004651E9 use the same two passes for modes 0 and 4.
## Living buildings are eligible. A flag waits for the second pass.
static func field_target(units: Array, player: int) -> Dictionary:
	var flag: Dictionary = {}
	for candidate in units:
		if not available(candidate,player): continue
		if ordinary(candidate): return candidate
		if int(candidate.unit) == Config.FLAG_TYPE and flag.is_empty(): flag = candidate
	return flag

static func officer(units: Array, player: int, native_id: int) -> Dictionary:
	for target in units:
		if available(target, player) and int(target.get("officer",{}).get("index",-1))+1 == native_id:
			return target
	return {}

## 0046A850 reads the commander's DATA.EXP number at offset 0x150.
static func wulin_target(units: Array, player: int, rows: int) -> Dictionary:
	var reserve: Dictionary = {}
	for target in units:
		if not available(target,player) or int(target.unit) not in [31,33,35]: continue
		var id := int(target.get("officer",{}).get("index",-1))+1
		if id in [36,35,38]: return target
		if id > 0 and reserve.is_empty() and int(target.get("A",rows)) < rows / 2: reserve = target
	return reserve

static func select(units: Array, attacker: Dictionary, player: int, mission: int, rows: int) -> Dictionary:
	var hero := not (attacker.get("officer",{}) as Dictionary).is_empty()
	if hero:
		# FUN_00464B40：先找 class 6 的船坞（type 20），再找 class 7 的运输船（type 47）。
		# 陆战关玩家没有这两类目标时返回 1000 = 无目标，武将不会主动出击。
		for target in units:
			if available(target,player) and int(target.unit) == 20: return target
		for target in units:
			if available(target,player) and int(target.unit) == 47: return target
		return {}
	if mission == 14:
		return wulin_target(units,player,rows)
	return field_target(units, player)
