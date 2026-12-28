extends RefCounted
const Roles = preload("res://simulation/definitions/unit_roles.gd")
const Config = preload("res://simulation/definitions/battle_config.gd")
## Slot-order target selection from research/60-ai, independent of distance and view.
static func available(unit: Dictionary, player: int) -> bool:
	return int(unit.get("owner",-1)) == player and bool(unit.get("alive",false)) \
		and float(unit.get("hp",0)) > 0 and float(unit.get("die_t",-1)) < 0 \
		and not bool(unit.get("attached",false)) and int(unit.get("site_inside_uid",-1)) < 0

static func ordinary(unit: Dictionary) -> bool:
	var kind := int(unit.get("unit",-1))
	return kind >= 0 and kind not in [21,22,24,25,Config.FLAG_TYPE] and not unit.get("decor",false)

## 442FBA assigns the deployed class by team role. Class 12 leads workers,
## class 9 leads a land force, and class 13 is a flagship.
static func land_commander(unit: Dictionary) -> bool:
	var kind := int(unit.get("unit",-1))
	return Roles.is_hero(kind) and not Roles.is_naval(kind) and unit.get("team_kind","")!="worker"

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
		if not available(target,player) or not land_commander(target): continue
		var id := int(target.get("officer",{}).get("index",-1))+1
		if id in [36,35,38]: return target
		if id > 0 and reserve.is_empty() and int(target.get("A",rows)) < rows / 2: reserve = target
	return reserve

static func select(units: Array, attacker: Dictionary, player: int, mission: int, rows: int) -> Dictionary:
	# 47174F..471804: only classes 7 and 13 use the naval scan.
	if Roles.is_naval(int(attacker.unit)):
		if Roles.is_transport(int(attacker.unit)): return {}
		for target in units:
			if available(target,player) and int(target.unit) == 20: return target
		for target in units:
			if available(target,player) and int(target.unit) == 47: return target
		return {}
	if not Roles.has_mobile_hp_technology(int(attacker.unit)) and not land_commander(attacker): return {}
	if mission == 14:
		return wulin_target(units,player,rows)
	return field_target(units, player)
