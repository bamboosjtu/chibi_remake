extends RefCounted
## Player gold and collection progress.

static func set_gold(battle: Object, value: Variant) -> void:
	battle.gold = value

static func set_gather_obj(unit: Dictionary, value: Variant) -> void:
	unit.gather_obj = value
	if value == null and float(unit.get("carry", 0)) == 0 and not unit.get("officer", {}).is_empty():
		unit.carry_kind = ""

static func set_gather_t(unit: Dictionary, value: Variant) -> void:
	unit.gather_t = value

static func set_gather_ticks(unit: Dictionary, value: Variant) -> void:
	unit.gather_ticks = value

static func set_delivery_ticks(unit: Dictionary, value: Variant) -> void:
	unit.delivery_ticks = value
